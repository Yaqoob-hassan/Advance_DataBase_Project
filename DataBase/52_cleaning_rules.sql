-- Stage 5: documented, repeatable cleaning and anomaly flagging.
-- PostgreSQL 16. Run only after Stage 4 ETL has completed successfully.
-- Principle: never rewrite landing.award_line and never delete suspicious awards.

BEGIN;

-- Stage-specific log entries are replaced on rerun; earlier stage logs are retained.
DELETE FROM ctl.rule_log WHERE rule LIKE 'R%';
DELETE FROM proc.contract_flag
WHERE flag IN ('UNIT_ERROR','SIZE_JUMP','TINY','REPEATED','NO_REVIEW','LOST_TEXT');

-- R01: procurement-method whitespace was collapsed during Stage 4 before distinct
-- method rows were created. Record the actual number of source rows affected.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R01',
       'Repeated whitespace in procurement method labels',
       'Collapsed runs of whitespace to one space during Stage 4 method loading.',
       count(*) FILTER (WHERE method <> regexp_replace(btrim(method), '[[:space:]]+', ' ', 'g')),
       'Prevents formatting-only variants from becoming separate method values.'
FROM landing.award_line;

-- R02: canonicalise the four known renamed practice labels while preserving each
-- original label in proc.practice_label. Rebuild the project/practice bridge so
-- that two aliases mapping to the same sector cannot create duplicate links.
CREATE TEMP TABLE stage5_practice_map ON COMMIT DROP AS
SELECT label,
       CASE label
         WHEN 'Energy and Mineral' THEN 'Energy & Extractives'
         WHEN 'Industry & Trade/Ser' THEN 'Industry, Trade'
         WHEN 'Social Sustain' THEN 'Social Protection'
         WHEN 'Water/Sanit/Waste' THEN 'Water, Sanitation'
         ELSE label
       END AS canonical_name
FROM proc.practice_label;

INSERT INTO proc.practice(name)
SELECT DISTINCT canonical_name
FROM stage5_practice_map
ON CONFLICT (name) DO NOTHING;

CREATE TEMP TABLE stage5_project_practice ON COMMIT DROP AS
SELECT pp.project_id,
       p_canonical.practice_id,
       min(pp.position)::smallint AS first_position
FROM proc.project_practice pp
JOIN proc.practice_label pl ON pl.practice_id = pp.practice_id
JOIN stage5_practice_map pm ON pm.label = pl.label
JOIN proc.practice p_canonical ON p_canonical.name = pm.canonical_name
GROUP BY pp.project_id, p_canonical.practice_id;

DELETE FROM proc.project_practice;
INSERT INTO proc.project_practice(project_id, practice_id, position)
SELECT project_id,
       practice_id,
       row_number() OVER (PARTITION BY project_id ORDER BY first_position, practice_id)::smallint
FROM stage5_project_practice;

UPDATE proc.practice_label pl
SET practice_id = canonical.practice_id
FROM stage5_practice_map pm
JOIN proc.practice canonical ON canonical.name = pm.canonical_name
WHERE pl.label = pm.label;

DELETE FROM proc.practice p
WHERE NOT EXISTS (
    SELECT 1 FROM proc.practice_label pl WHERE pl.practice_id = p.practice_id
)
AND NOT EXISTS (
    SELECT 1 FROM proc.project_practice pp WHERE pp.practice_id = p.practice_id
);

INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R02',
       'Four historical practice labels represent renamed sectors.',
       'Mapped source labels to canonical practice rows; original labels remain in proc.practice_label.',
       count(*) FILTER (WHERE label <> canonical_name),
       'Keeps sector trends consistent across label changes without losing the published wording.'
FROM stage5_practice_map;

-- Replace the alias-label count above with the number of source records that
-- actually used one of the renamed labels (the log's unit is source rows).
UPDATE ctl.rule_log
SET rows_affected = (
    SELECT count(*)
    FROM landing.award_line l
    WHERE EXISTS (
        SELECT 1
        FROM regexp_split_to_table(coalesce(l.practice, ''), ';') AS x(label)
        WHERE btrim(x.label) IN ('Energy and Mineral', 'Industry & Trade/Ser',
                                 'Social Sustain', 'Water/Sanit/Waste')
    )
)
WHERE rule = 'R02';

-- R03: no automatic country-code backfill is performed here. The source can
-- contain multiple economies with similar names; a verified alias table is
-- required before changing a missing code. Preserve the NULL and log it.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R03',
       'Borrower economy code is missing in the source for some rows.',
       'Kept the missing code NULL; no code was guessed.',
       count(*) FILTER (WHERE NULLIF(btrim(borrower_code), '') IS NULL),
       'A code is only backfilled when a deterministic, reviewed name/code mapping exists.'
FROM landing.award_line;

-- R04: source code NA is a valid two-letter code, not a missing-value token.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R04',
       'The literal country code NA can be misread by import tools as missing.',
       'Preserved source fields as text; NA is not converted to NULL.',
       count(*) FILTER (WHERE upper(btrim(supplier_code)) = 'NA'
                          OR upper(btrim(borrower_code)) = 'NA'),
       'Prevents a valid country code from being corrupted by automatic NA parsing.'
FROM landing.award_line;

-- R05: the project name chosen in Stage 4 is the name on its latest signed
-- contract. All source variants remain in immutable landing.award_line.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R05',
       'A project identifier can have multiple published names.',
       'Used the latest signed contract name in proc.project; retained all variants in landing.',
       count(*)
FROM (
    SELECT project_id
    FROM landing.award_line
    GROUP BY project_id
    HAVING count(DISTINCT btrim(project_name)) > 1
) x;

-- R06: semicolon-separated practices are split into project_practice rows in Stage 4.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R06',
       'Multiple practices are packed into one source field.',
       'Split practice labels into one project/practice row, preserving lead-sector order.',
       count(*) FILTER (WHERE position(';' IN practice) > 0),
       'Implements first normal form and supports sector-level analysis.'
FROM landing.award_line;

-- R07: where a project has a known practice on another source row, fill missing
-- project/practice bridge links from the project-wide published list.
-- Stage 4 creates the bridge from all source rows, so no additional mutation is needed.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R07',
       'Some source lines omit practice although another line for the same project publishes it.',
       'Used the project-wide practice list; bridge rows are built from all source rows in Stage 4.',
       count(*) FILTER (WHERE NULLIF(btrim(practice), '') IS NULL),
       'Practice is a project attribute, not an award-line attribute.'
FROM landing.award_line;

-- R08: supplier display name is the most frequent published spelling. All spellings
-- and their frequencies are preserved in proc.supplier_spelling.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R08',
       'Supplier identifiers can appear with multiple name spellings.',
       'Selected the most frequent spelling for proc.supplier and retained all spellings.',
       count(*)
FROM (
    SELECT supplier_id
    FROM landing.award_line
    GROUP BY supplier_id
    HAVING count(DISTINCT btrim(supplier)) > 1
) x;

-- R09: preserve the publisher's anonymised individual-consultant label and ID.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R09',
       'Individual consultants are represented by a masked publisher label.',
       'Classified the supplier as individual; did not attempt re-identification.',
       count(*) FILTER (WHERE upper(btrim(supplier)) = 'INDIVIDUAL CONSULTANT'),
       'Respects the source publisher’s masking of individuals.'
FROM landing.award_line;

-- R10: repeated contract-level facts are represented once in proc.contract;
-- supplier participation remains one row per source line in proc.award.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R10',
       'Contract attributes repeat on each supplier line, including joint ventures.',
       'Stored one contract row and one award row per contract/supplier pair.',
       count(*) - count(DISTINCT btrim(contract_no)),
       'Prevents supplier lines from being miscounted as distinct contracts.'
FROM landing.award_line;

-- R11: collapse line breaks, tabs and repeated whitespace in descriptions only
-- in the curated contract table. The original description remains in landing.
WITH cleaned AS (
    SELECT DISTINCT ON (btrim(contract_no))
           btrim(contract_no)::integer AS contract_no,
           regexp_replace(btrim(description), '[[:space:]]+', ' ', 'g') AS description_clean
    FROM landing.award_line
    ORDER BY btrim(contract_no), source_line
)
UPDATE proc.contract c
SET description = cleaned.description_clean
FROM cleaned
WHERE c.contract_no = cleaned.contract_no
  AND c.description IS DISTINCT FROM cleaned.description_clean;

INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R11',
       'Descriptions contain embedded line breaks, tabs or repeated whitespace.',
       'Collapsed whitespace in proc.contract.description; immutable landing values were not changed.',
       count(*) FILTER (WHERE description ~ '[[:space:]]{2,}'),
       'Improves full-text search and consistent exports without modifying source evidence.'
FROM landing.award_line;

-- R12: missing and literal 'null' supplier economies stay NULL on proc.award.
-- No country is inferred from supplier name.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R12',
       'Supplier economy is blank or the literal word null.',
       'Stored economy_id as NULL on the award; reported as not published.',
       count(*) FILTER (WHERE NULLIF(btrim(supplier_economy), '') IS NULL
                          OR lower(btrim(supplier_economy)) = 'null'),
       'Avoids inventing a supplier registration economy.'
FROM landing.award_line;

-- R13: source precision is preserved to six decimal places. No rounding is applied.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R13',
       'Source award shares can contain fractional cents.',
       'Preserved values at NUMERIC(24,6); no rounding transformation applied.',
       count(*) FILTER (WHERE amount_usd ~ '^[0-9]+[.][0-9]{3,}$'),
       'Avoids changing joint-venture allocations or reconciliation totals.'
FROM landing.award_line;

-- R14: proposal-reviewed unit anomalies. Keep published amounts but exclude these
-- contract IDs from trusted monetary totals through the excluded flag type.
INSERT INTO proc.contract_flag(contract_no, flag, note)
SELECT DISTINCT c.contract_no, 'UNIT_ERROR',
       'Published amount appears to be in local currency rather than USD; preserve source amount and exclude from money totals pending authoritative correction.'
FROM proc.contract c
WHERE c.contract_no IN (1811240, 1806694);

INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R14',
       'Two manually reviewed contracts have implausible amounts relative to the purchased goods/works and project context.',
       'Added UNIT_ERROR flags; retained the published amounts and contract/award rows.',
       count(DISTINCT contract_no),
       'No exchange-rate conversion is guessed; the authoritative corrected USD amount is not present in the source.'
FROM proc.contract_flag WHERE flag = 'UNIT_ERROR';

-- R15: flag a contract if its total award value is at least 25 times the next
-- largest contract in the same project. Size alone is not proof of an error.
WITH contract_values AS (
    SELECT c.contract_no, c.project_id, sum(a.share_usd)::numeric(24,6) AS total_usd
    FROM proc.contract c JOIN proc.award a USING (contract_no)
    GROUP BY c.contract_no, c.project_id
), ranked AS (
    SELECT *,
           row_number() OVER (PARTITION BY project_id ORDER BY total_usd DESC, contract_no) AS project_rank,
           lead(total_usd) OVER (PARTITION BY project_id ORDER BY total_usd DESC, contract_no) AS next_value
    FROM contract_values
)
INSERT INTO proc.contract_flag(contract_no, flag, note)
SELECT contract_no, 'SIZE_JUMP',
       'Contract total is at least 25 times the next-largest contract in this project; review context before excluding.'
FROM ranked
WHERE project_rank = 1
  AND next_value > 0
  AND total_usd >= 25 * next_value;

INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R15',
       'A contract total is at least 25 times the next-largest contract in its project.',
       'Flagged for human review; amount remains included in totals unless separately UNIT_ERROR flagged.',
       count(*),
       'Large contracts can be legitimate dams, emergency works or large supply packages.'
FROM proc.contract_flag WHERE flag = 'SIZE_JUMP';

-- R16: tiny award totals under USD 10 are retained and flagged, not deleted.
WITH totals AS (
    SELECT contract_no, sum(share_usd)::numeric(24,6) AS total_usd
    FROM proc.award GROUP BY contract_no
)
INSERT INTO proc.contract_flag(contract_no, flag, note)
SELECT contract_no, 'TINY', 'Total award value is below USD 10; retained and flagged for review.'
FROM totals WHERE total_usd < 10;

INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R16', 'Contract award totals below USD 10.',
       'Added TINY flag; kept the amount and contract.', count(*),
       'May represent placeholders or unit issues, but small value alone does not justify deletion.'
FROM proc.contract_flag WHERE flag = 'TINY';

-- R17: repeated signature across different contract numbers. All matching
-- contracts are flagged; this does not imply fraud or duplicate payment.
WITH signatures AS (
    SELECT c.contract_no, c.project_id, c.borrower_reference, c.signed_on,
           a.supplier_id, a.share_usd,
           count(*) OVER (PARTITION BY c.project_id, c.borrower_reference,
                          c.signed_on, a.supplier_id, a.share_usd) AS signature_count
    FROM proc.contract c JOIN proc.award a USING (contract_no)
)
INSERT INTO proc.contract_flag(contract_no, flag, note)
SELECT DISTINCT contract_no, 'REPEATED',
       'Same project, borrower reference, signing date, supplier and award amount occur under multiple contract numbers; may be separate lots.'
FROM signatures WHERE signature_count > 1;

INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R17', 'Repeated contract signature across different contract numbers.',
       'Flagged all matching contracts for review; retained all records.', count(*),
       'Similar lots can be legitimate and have distinct World Bank contract numbers.'
FROM proc.contract_flag WHERE flag = 'REPEATED';

-- R18: review type is not inferable when missing.
INSERT INTO proc.contract_flag(contract_no, flag, note)
SELECT contract_no, 'NO_REVIEW', 'Review type was not published; left NULL rather than inferred.'
FROM proc.contract WHERE review_type IS NULL;

INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R18', 'Review type is not published.',
       'Added NO_REVIEW flag; review_type remains NULL.', count(*),
       'Prior/Post review status cannot be derived reliably from other columns.'
FROM proc.contract_flag WHERE flag = 'NO_REVIEW';

-- R19: flag suspicious question-mark substitutions without attempting to restore
-- missing characters. Text is left as it was curated in Stage 4.
INSERT INTO proc.contract_flag(contract_no, flag, note)
SELECT DISTINCT contract_no, 'LOST_TEXT',
       'Description contains question-mark substitutions that may indicate lost characters; original source text is preserved in landing.'
FROM proc.contract
WHERE description ~ '[[:alnum:]]\?[[:alnum:]]|\?{2,}';

INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
SELECT 'R19', 'Description contains likely character-loss markers.',
       'Added LOST_TEXT flag; did not guess or reconstruct missing letters.', count(*),
       'Only the publisher can authoritatively restore missing text.'
FROM proc.contract_flag WHERE flag = 'LOST_TEXT';

-- R20: supplier-economy credibility exceptions require a reviewed source-code/name
-- exception list. Do not automatically mark economies or infer sanctions status.
INSERT INTO ctl.rule_log(rule, problem, action, rows_affected, why)
VALUES ('R20',
        'A small number of supplier-economy assignments require external credibility review.',
        'Deferred automated credibility changes; published economy values remain unchanged and credible defaults are retained.',
        0,
        'A reviewed exception list and authoritative evidence are required before changing proc.economy.credible.');

COMMIT;

-- Human-readable summary for the operator.
SELECT rule, problem, action, rows_affected, why, logged_at
FROM ctl.rule_log
WHERE rule LIKE 'R%'
ORDER BY rule;

SELECT flag, count(*) AS flagged_contracts
FROM proc.contract_flag
GROUP BY flag
ORDER BY flag;
