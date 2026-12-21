/*
Part 7 — Repeatable query-plan and timing exercises.
Run after: make performance
Use PostgreSQL 16. Each EXPLAIN ANALYZE executes the SELECT and reports actual
runtime, row counts, buffers (when BUFFERS is enabled), and the chosen plan.
Timings vary with hardware, cache state, concurrency, and PostgreSQL settings.
*/

-- T1: Full-text search on contract descriptions (existing proc GIN index).
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT contract_no, signed_on, description
FROM proc.contract
WHERE words @@ plainto_tsquery('english', 'solar energy');

-- T2: Narrow date range; ix_contract_signed_on_stage7 is the candidate B-tree.
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT COUNT(*)
FROM proc.contract
WHERE signed_on >= DATE '2023-03-01'
  AND signed_on <  DATE '2023-04-01';

-- T3: Repeated monthly regional summary; materialized view avoids a large join/aggregation.
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT borrower, region, month_start, contracts, trusted_usd
FROM insight.mv_region_month
WHERE borrower = 'Pakistan'
ORDER BY month_start;

-- T4: Compare a normalized join with the denormalized analytical fact.
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT r.name AS region, SUM(a.share_usd) AS trusted_usd
FROM proc.contract c
JOIN proc.award a USING (contract_no)
JOIN proc.economy e ON e.economy_id = c.borrower_id
LEFT JOIN proc.region r ON r.region_id = e.region_id
WHERE c.fiscal_year = 2024
  AND NOT EXISTS (
      SELECT 1 FROM proc.contract_flag cf
      JOIN proc.flag_type ft USING (flag)
      WHERE cf.contract_no = c.contract_no AND ft.excluded
  )
GROUP BY r.name;

EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT region, SUM(share_usd) AS trusted_usd
FROM insight.award_fact
WHERE fiscal_year = 2024 AND NOT has_excluded_flag
GROUP BY region;

-- T5: Supplier economy analysis using the matching composite/partial index.
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT supplier_economy, COUNT(DISTINCT contract_no) AS contracts,
       SUM(share_usd) AS published_usd
FROM insight.award_fact
WHERE supplier_economy = 'China'
GROUP BY supplier_economy;

-- T6: Latest contract per project. DISTINCT ON avoids a correlated re-sort per row.
EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT DISTINCT ON (project_id)
       project_id, contract_no, signed_on, project_name
FROM insight.award_fact
ORDER BY project_id, signed_on DESC, contract_no DESC;

-- Record environment details alongside benchmark results.
SELECT version() AS postgres_version,
       current_setting('shared_buffers') AS shared_buffers,
       current_setting('work_mem') AS work_mem,
       current_setting('max_parallel_workers_per_gather') AS parallel_workers_per_gather;
