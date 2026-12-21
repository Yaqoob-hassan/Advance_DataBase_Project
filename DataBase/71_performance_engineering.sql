/*
Part 7 — Performance Engineering (PostgreSQL 16)
Run after Parts 1–6: make performance

This script does NOT drop/rebuild the normalized proc or landing data.
It creates a read-optimised insight layer, refreshes its derived data, and adds
measured indexes. Re-running it rebuilds only insight.award_fact and refreshes
insight.mv_region_month.
*/

BEGIN;
CREATE SCHEMA IF NOT EXISTS insight;

-- Contract-level view: exactly one row per contract.
CREATE OR REPLACE VIEW insight.v_contract AS
SELECT c.contract_no, c.project_id, p.name AS project_name,
       c.borrower_id, be.name AS borrower, r.name AS region,
       c.category_id, cat.name AS category,
       c.method_id, m.name AS procurement_method,
       c.review_type, c.signed_on, c.fiscal_year,
       c.borrower_reference, c.description,
       EXISTS (
           SELECT 1
           FROM proc.contract_flag cf
           JOIN proc.flag_type ft USING (flag)
           WHERE cf.contract_no = c.contract_no AND ft.excluded
       ) AS has_excluded_flag
FROM proc.contract c
JOIN proc.project p USING (project_id)
JOIN proc.economy be ON be.economy_id = c.borrower_id
LEFT JOIN proc.region r USING (region_id)
JOIN proc.category cat USING (category_id)
JOIN proc.method m USING (method_id);

-- Award-level view: exactly one row per (contract_no, supplier_id).
-- Project practices are aggregated to prevent fan-out across multi-practice projects.
CREATE OR REPLACE VIEW insight.v_award_wide AS
SELECT c.contract_no, a.supplier_id, s.name AS supplier,
       s.kind AS supplier_kind, a.economy_id AS supplier_economy_id,
       se.name AS supplier_economy, se.kind AS supplier_economy_kind,
       c.project_id, p.name AS project_name,
       c.borrower_id, be.name AS borrower, r.name AS region,
       c.category_id, cat.name AS category,
       c.method_id, m.name AS procurement_method,
       c.review_type, c.signed_on, c.fiscal_year,
       c.description, a.share_usd,
       COALESCE(pr.practice_names, '') AS practice_names,
       EXISTS (
           SELECT 1 FROM proc.contract_flag cf
           JOIN proc.flag_type ft USING (flag)
           WHERE cf.contract_no = c.contract_no AND ft.excluded
       ) AS has_excluded_flag
FROM proc.award a
JOIN proc.contract c USING (contract_no)
JOIN proc.supplier s USING (supplier_id)
LEFT JOIN proc.economy se ON se.economy_id = a.economy_id
JOIN proc.project p USING (project_id)
JOIN proc.economy be ON be.economy_id = c.borrower_id
LEFT JOIN proc.region r ON r.region_id = be.region_id
JOIN proc.category cat USING (category_id)
JOIN proc.method m USING (method_id)
LEFT JOIN LATERAL (
    SELECT string_agg(DISTINCT ppn.name, '; ' ORDER BY ppn.name) AS practice_names
    FROM proc.project_practice ppx
    JOIN proc.practice ppn USING (practice_id)
    WHERE ppx.project_id = c.project_id
) pr ON true;

-- A denormalized, LIST-partitioned analytical copy. One row per supplier award.
-- The primary key includes the partition key as PostgreSQL requires.
CREATE TABLE IF NOT EXISTS insight.award_fact (
    fiscal_year smallint NOT NULL,
    contract_no integer NOT NULL,
    supplier_id text NOT NULL,
    signed_on date NOT NULL,
    borrower_id smallint NOT NULL,
    borrower text NOT NULL,
    region text,
    category text NOT NULL,
    procurement_method text NOT NULL,
    supplier text NOT NULL,
    supplier_economy text,
    supplier_economy_kind text,
    project_id char(7) NOT NULL,
    project_name text NOT NULL,
    practice_names text NOT NULL,
    review_type text,
    description text NOT NULL,
    share_usd numeric(24,6) NOT NULL,
    has_excluded_flag boolean NOT NULL,
    PRIMARY KEY (fiscal_year, contract_no, supplier_id)
) PARTITION BY LIST (fiscal_year);

-- Create one partition for every fiscal year in the normalized source plus a safe default.
DO $$
DECLARE y integer;
BEGIN
    FOR y IN SELECT DISTINCT fiscal_year FROM proc.contract ORDER BY fiscal_year LOOP
        EXECUTE format(
            'CREATE TABLE IF NOT EXISTS insight.award_fact_fy_%s PARTITION OF insight.award_fact FOR VALUES IN (%s)',
            y, y
        );
    END LOOP;
    EXECUTE 'CREATE TABLE IF NOT EXISTS insight.award_fact_other PARTITION OF insight.award_fact DEFAULT';
END $$;

TRUNCATE TABLE insight.award_fact;
INSERT INTO insight.award_fact (
    fiscal_year, contract_no, supplier_id, signed_on, borrower_id, borrower,
    region, category, procurement_method, supplier, supplier_economy,
    supplier_economy_kind, project_id, project_name, practice_names,
    review_type, description, share_usd, has_excluded_flag
)
SELECT fiscal_year, contract_no, supplier_id, signed_on, borrower_id, borrower,
       region, category, procurement_method, supplier, supplier_economy,
       supplier_economy_kind, project_id, project_name, practice_names,
       review_type, description, share_usd, has_excluded_flag
FROM insight.v_award_wide;

-- Targeted indexes: support observed filter/join patterns, not every column.
CREATE INDEX IF NOT EXISTS ix_contract_signed_on_stage7
    ON proc.contract (signed_on);
CREATE INDEX IF NOT EXISTS ix_fact_borrower_year
    ON insight.award_fact (borrower, fiscal_year);
CREATE INDEX IF NOT EXISTS ix_fact_supplier_economy_year
    ON insight.award_fact (supplier_economy, fiscal_year)
    WHERE supplier_economy IS NOT NULL;
CREATE INDEX IF NOT EXISTS ix_fact_method_year
    ON insight.award_fact (procurement_method, fiscal_year);
CREATE INDEX IF NOT EXISTS ix_fact_project
    ON insight.award_fact (project_id);
CREATE INDEX IF NOT EXISTS ix_fact_description_gin
    ON insight.award_fact USING GIN (to_tsvector('english', description));

-- Materialized monthly summary for repeated borrower/region/month reporting.
CREATE MATERIALIZED VIEW IF NOT EXISTS insight.mv_region_month AS
SELECT borrower, region,
       date_trunc('month', signed_on)::date AS month_start,
       COUNT(DISTINCT contract_no) AS contracts,
       SUM(share_usd)::numeric(24,6) AS published_usd,
       SUM(share_usd) FILTER (WHERE NOT has_excluded_flag)::numeric(24,6) AS trusted_usd
FROM insight.award_fact
GROUP BY borrower, region, date_trunc('month', signed_on)::date;

REFRESH MATERIALIZED VIEW insight.mv_region_month;
CREATE UNIQUE INDEX IF NOT EXISTS ux_mv_region_month
    ON insight.mv_region_month (borrower, region, month_start);
CREATE INDEX IF NOT EXISTS ix_mv_region_month_month
    ON insight.mv_region_month (month_start);

-- Refresh planner statistics after loading the analytical copy.
ANALYZE proc.contract;
ANALYZE proc.award;
ANALYZE insight.award_fact;
ANALYZE insight.mv_region_month;

COMMENT ON SCHEMA insight IS 'Read-optimised views and derived analytical data; proc remains the normalized source of truth';
COMMENT ON TABLE insight.award_fact IS 'Rebuildable one-row-per-supplier-award analytical copy, partitioned by fiscal year';
COMMENT ON MATERIALIZED VIEW insight.mv_region_month IS 'Monthly borrower/region award totals; refresh after each successful ETL/cleaning load';
COMMIT;

-- Sanity checks: counts should reconcile to the normalized source grain.
SELECT 'proc.award' AS source_object, COUNT(*) AS row_count FROM proc.award
UNION ALL
SELECT 'insight.award_fact', COUNT(*) FROM insight.award_fact;

SELECT fiscal_year, COUNT(*) AS award_rows,
       COUNT(DISTINCT contract_no) AS contracts,
       SUM(share_usd) FILTER (WHERE NOT has_excluded_flag)::numeric(24,6) AS trusted_usd
FROM insight.award_fact
GROUP BY fiscal_year
ORDER BY fiscal_year;
