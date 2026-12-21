-- Stage 4: transform immutable landing rows into the normalized proc schema.
-- PostgreSQL 16. Run after 30_relational_schema.sql and after loading landing.award_line.
-- Re-runnable: target tables are emptied and rebuilt in one transaction.

BEGIN;

-- Preserve source precision: the CSV contains amounts with up to six decimal places.
-- PostgreSQL does not provide ALTER DOMAIN ... TYPE, so migrate dependent columns
-- through a temporary domain, then replace the old domain name.
CREATE DOMAIN proc.usd_v2 AS numeric(24,6) CHECK (VALUE >= 0);
ALTER TABLE proc.award
    ALTER COLUMN share_usd TYPE proc.usd_v2
    USING share_usd::numeric(24,6)::proc.usd_v2;
ALTER TABLE proc.project_limit
    ALTER COLUMN limit_usd TYPE proc.usd_v2
    USING limit_usd::numeric(24,6)::proc.usd_v2;
ALTER TABLE proc.award_version
    ALTER COLUMN share_usd TYPE proc.usd_v2
    USING share_usd::numeric(24,6)::proc.usd_v2;
DROP DOMAIN proc.usd;
ALTER DOMAIN proc.usd_v2 RENAME TO usd;

-- Refuse to load malformed or incomplete source data rather than silently dropping rows.
DO $$
DECLARE
    bad_rows bigint;
BEGIN
    IF to_regclass('landing.award_line') IS NULL THEN
        RAISE EXCEPTION 'landing.award_line does not exist. Run Stage 1 first.';
    END IF;

    SELECT count(*) INTO bad_rows
    FROM landing.award_line
    WHERE NULLIF(btrim(contract_no), '') IS NULL
       OR contract_no !~ '^[0-9]+$'
       OR NULLIF(btrim(project_id), '') IS NULL
       OR btrim(project_id) !~ '^P[0-9]{6}$'
       OR NULLIF(btrim(supplier_id), '') IS NULL
       OR NULLIF(btrim(signed_on), '') IS NULL
       OR btrim(signed_on) !~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}$'
       OR NULLIF(btrim(amount_usd), '') IS NULL
       OR btrim(amount_usd) !~ '^[0-9]+([.][0-9]+)?$';

    IF bad_rows > 0 THEN
        RAISE EXCEPTION 'Stage 4 stopped: % source rows have missing or malformed key/date/amount fields.', bad_rows;
    END IF;

    SELECT count(*) INTO bad_rows
    FROM (
        SELECT contract_no
        FROM landing.award_line
        GROUP BY contract_no
        HAVING count(DISTINCT project_id) > 1
            OR count(DISTINCT category) > 1
            OR count(DISTINCT regexp_replace(btrim(method), '[[:space:]]+', ' ', 'g')) > 1
            OR count(DISTINCT signed_on) > 1
            OR count(DISTINCT borrower) > 1
    ) AS inconsistent_contracts;

    IF bad_rows > 0 THEN
        RAISE EXCEPTION 'Stage 4 stopped: % contract numbers have conflicting contract-level attributes.', bad_rows;
    END IF;
END $$;

-- Clear every proc table in dependency-safe fashion. Landing and ctl data are preserved.
TRUNCATE TABLE
    proc.award_version,
    proc.contract_flag,
    proc.review_case,
    proc.project_limit,
    proc.award,
    proc.supplier_spelling,
    proc.contract,
    proc.project_practice,
    proc.supplier,
    proc.project,
    proc.practice_label,
    proc.practice,
    proc.method,
    proc.category,
    proc.economy,
    proc.region,
    proc.flag_type
RESTART IDENTITY;

-- 1. Regions (borrower geography is a separate reference entity).
INSERT INTO proc.region(name)
SELECT DISTINCT btrim(region)
FROM landing.award_line
WHERE NULLIF(btrim(region), '') IS NOT NULL
ORDER BY btrim(region);

-- 2. Economies: merge borrower and supplier appearances only when both the
-- published name and published code match. Missing codes remain NULL; no code
-- is guessed in this ETL stage. Borrower region is attached when available.
WITH economy_source AS (
    SELECT NULLIF(upper(btrim(borrower_code)), '') AS source_code,
           btrim(borrower) AS name,
           NULLIF(btrim(region), '') AS region_name
    FROM landing.award_line
    WHERE NULLIF(btrim(borrower), '') IS NOT NULL
    UNION ALL
    SELECT NULLIF(upper(btrim(supplier_code)), '') AS source_code,
           btrim(supplier_economy) AS name,
           NULL::text AS region_name
    FROM landing.award_line
    WHERE NULLIF(btrim(supplier_economy), '') IS NOT NULL
      AND lower(btrim(supplier_economy)) <> 'null'
), grouped AS (
    SELECT source_code, name, min(region_name) AS region_name
    FROM economy_source
    GROUP BY source_code, name
)
INSERT INTO proc.economy(source_code, name, kind, region_id)
SELECT g.source_code,
       g.name,
       CASE WHEN g.source_code IS NULL THEN 'other'
            WHEN g.source_code ~ '[0-9]' THEN 'regional_group'
            ELSE 'country' END,
       r.region_id
FROM grouped g
LEFT JOIN proc.region r ON r.name = g.region_name
ORDER BY g.name, g.source_code NULLS LAST;

-- 3. Procurement categories and methods. Method whitespace is normalised here;
-- alias/hierarchy classification is deferred to the cleaning stage.
INSERT INTO proc.category(name)
SELECT DISTINCT btrim(category)
FROM landing.award_line
WHERE NULLIF(btrim(category), '') IS NOT NULL
ORDER BY btrim(category);

INSERT INTO proc.method(name, parent_id, is_leaf)
SELECT DISTINCT regexp_replace(btrim(method), '[[:space:]]+', ' ', 'g'), NULL, true
FROM landing.award_line
WHERE NULLIF(btrim(method), '') IS NOT NULL
ORDER BY regexp_replace(btrim(method), '[[:space:]]+', ' ', 'g');

-- 4. Practices: split semicolon-delimited source values into one row per project/practice.
-- Original label aliases are preserved in practice_label; canonical sector merging is Stage 5.
WITH labels AS (
    SELECT DISTINCT btrim(part.practice_label) AS label
    FROM landing.award_line l
    CROSS JOIN LATERAL regexp_split_to_table(coalesce(l.practice, ''), ';') AS part(practice_label)
    WHERE NULLIF(btrim(part.practice_label), '') IS NOT NULL
)
INSERT INTO proc.practice(name)
SELECT label FROM labels ORDER BY label;

INSERT INTO proc.practice_label(label, practice_id)
SELECT p.name, p.practice_id
FROM proc.practice p;

-- 5. Projects: choose the name attached to the most recent signed contract.
-- All original rows and names remain untouched in landing.award_line.
WITH names AS (
    SELECT btrim(project_id) AS project_id,
           btrim(project_name) AS project_name,
           to_date(btrim(signed_on), 'MM/DD/YYYY') AS signed_date,
           count(*) AS occurrences
    FROM landing.award_line
    WHERE NULLIF(btrim(project_name), '') IS NOT NULL
    GROUP BY btrim(project_id), btrim(project_name), to_date(btrim(signed_on), 'MM/DD/YYYY')
), ranked AS (
    SELECT *, row_number() OVER (
        PARTITION BY project_id
        ORDER BY signed_date DESC, occurrences DESC, project_name
    ) AS rn
    FROM names
)
INSERT INTO proc.project(project_id, name)
SELECT project_id, project_name
FROM ranked
WHERE rn = 1
ORDER BY project_id;

WITH project_labels AS (
    SELECT DISTINCT btrim(project_id) AS project_id,
           btrim(part.practice_label) AS practice_label,
           row_number() OVER (
               PARTITION BY btrim(project_id)
               ORDER BY min(part.ordinality), btrim(part.practice_label)
           ) AS position
    FROM landing.award_line l
    CROSS JOIN LATERAL regexp_split_to_table(coalesce(l.practice, ''), ';')
        WITH ORDINALITY AS part(practice_label, ordinality)
    WHERE NULLIF(btrim(part.practice_label), '') IS NOT NULL
    GROUP BY btrim(project_id), btrim(part.practice_label)
)
INSERT INTO proc.project_practice(project_id, practice_id, position)
SELECT pl.project_id, p.practice_id, pl.position::smallint
FROM project_labels pl
JOIN proc.practice p ON p.name = pl.practice_label
ORDER BY pl.project_id, pl.position;

-- 6. Suppliers: canonical display name is the most frequent published spelling.
-- Every spelling and its frequency is retained in supplier_spelling.
WITH spelling_counts AS (
    SELECT btrim(supplier_id) AS supplier_id,
           btrim(supplier) AS spelling,
           count(*) AS lines
    FROM landing.award_line
    WHERE NULLIF(btrim(supplier_id), '') IS NOT NULL
      AND NULLIF(btrim(supplier), '') IS NOT NULL
    GROUP BY btrim(supplier_id), btrim(supplier)
), ranked AS (
    SELECT *, row_number() OVER (
        PARTITION BY supplier_id
        ORDER BY lines DESC, spelling
    ) AS rn
    FROM spelling_counts
)
INSERT INTO proc.supplier(supplier_id, name, kind)
SELECT supplier_id,
       spelling,
       CASE WHEN upper(spelling) = 'INDIVIDUAL CONSULTANT' THEN 'individual' ELSE 'company' END
FROM ranked
WHERE rn = 1
ORDER BY supplier_id;

INSERT INTO proc.supplier_spelling(supplier_id, spelling, lines)
SELECT btrim(supplier_id), btrim(supplier), count(*)::integer
FROM landing.award_line
WHERE NULLIF(btrim(supplier_id), '') IS NOT NULL
  AND NULLIF(btrim(supplier), '') IS NOT NULL
GROUP BY btrim(supplier_id), btrim(supplier);

-- 7. Contracts: one row per World Bank contract. Borrower is attached here,
-- not to project, because a project can have multiple borrower groupings.
WITH contract_rows AS (
    SELECT DISTINCT ON (btrim(contract_no))
           btrim(contract_no)::integer AS contract_no,
           btrim(project_id) AS project_id,
           btrim(borrower) AS borrower_name,
           NULLIF(upper(btrim(borrower_code)), '') AS borrower_code,
           btrim(category) AS category_name,
           regexp_replace(btrim(method), '[[:space:]]+', ' ', 'g') AS method_name,
           NULLIF(btrim(review), '') AS review_type,
           to_date(btrim(signed_on), 'MM/DD/YYYY') AS signed_on,
           coalesce(btrim(reference_no), '') AS borrower_reference,
           coalesce(btrim(description), '') AS description
    FROM landing.award_line
    ORDER BY btrim(contract_no), btrim(signed_on), btrim(supplier_id)
)
INSERT INTO proc.contract(
    contract_no, project_id, borrower_id, category_id, method_id,
    review_type, signed_on, borrower_reference, description
)
SELECT c.contract_no,
       c.project_id,
       e.economy_id,
       cat.category_id,
       m.method_id,
       c.review_type,
       c.signed_on,
       c.borrower_reference,
       c.description
FROM contract_rows c
JOIN proc.economy e
  ON e.name = c.borrower_name
 AND e.source_code IS NOT DISTINCT FROM c.borrower_code
JOIN proc.category cat ON cat.name = c.category_name
JOIN proc.method m ON m.name = c.method_name
ORDER BY c.contract_no;

-- 8. Awards: one row per contract/supplier pair. Economy is the supplier's
-- published place of registration on this award, not a permanent supplier fact.
-- Amounts retain six decimal places because the source includes fractional JV shares.
INSERT INTO proc.award(contract_no, supplier_id, economy_id, share_usd, source_line)
SELECT btrim(l.contract_no)::integer,
       btrim(l.supplier_id),
       e.economy_id,
       btrim(l.amount_usd)::numeric(24,6),
       l.source_line
FROM landing.award_line l
LEFT JOIN proc.economy e
  ON e.name = NULLIF(btrim(l.supplier_economy), '')
 AND e.source_code IS NOT DISTINCT FROM NULLIF(upper(btrim(l.supplier_code)), '')
ORDER BY l.source_line;

-- Flag vocabulary is seeded now; individual contract flags are assigned by Stage 5.
INSERT INTO proc.flag_type(flag, meaning, excluded) VALUES
 ('UNIT_ERROR', 'Amount appears to use an incorrect currency unit; exclude from money totals pending review.', true),
 ('SIZE_JUMP', 'Contract amount is unusually large relative to other contracts in its project.', false),
 ('TINY', 'Contract amount is below the configured small-value threshold.', false),
 ('REPEATED', 'Contract resembles another contract on selected attributes; may be a separate lot.', false),
 ('NO_REVIEW', 'Review type was not published.', false),
 ('LOST_TEXT', 'Description appears to contain damaged or missing characters.', false),
 ('ECONOMY_CREDIBILITY', 'Published supplier economy requires credibility review.', false)
ON CONFLICT (flag) DO NOTHING;

-- Record source-to-target ETL counts for auditability.
CREATE TABLE IF NOT EXISTS ctl.etl_run (
    run_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    started_at timestamptz NOT NULL DEFAULT now(),
    source_rows bigint NOT NULL,
    target_awards bigint NOT NULL,
    target_contracts bigint NOT NULL,
    target_suppliers bigint NOT NULL,
    target_projects bigint NOT NULL,
    status text NOT NULL CHECK (status IN ('success'))
);

INSERT INTO ctl.etl_run(source_rows, target_awards, target_contracts,
                        target_suppliers, target_projects, status)
SELECT (SELECT count(*) FROM landing.award_line),
       (SELECT count(*) FROM proc.award),
       (SELECT count(*) FROM proc.contract),
       (SELECT count(*) FROM proc.supplier),
       (SELECT count(*) FROM proc.project),
       'success';

COMMIT;

SELECT * FROM ctl.etl_run ORDER BY run_id DESC LIMIT 1;
