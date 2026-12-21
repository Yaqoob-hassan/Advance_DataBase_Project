/*
Part 6 — Advanced SQL Questions (PostgreSQL 16)
Run after Parts 1–5: psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/70_questions.sql

Read-only analytical queries. Each Q block is independent; run one block at a time
in pgAdmin / DBeaver / psql to inspect its result. Monetary totals use six decimals.
The trusted-money convention excludes only contracts carrying an excluded flag
(currently UNIT_ERROR). Other flags are review warnings, not automatic exclusions.
*/

-- Shared convention used in the queries:
-- trusted contract/award rows are selected with NOT EXISTS against flag_type.excluded.

/* Q01 — Value awarded per fiscal year, year-over-year growth and running total.
   Grain: one output row per fiscal year. */
WITH yearly AS (
    SELECT c.fiscal_year,
           COUNT(DISTINCT c.contract_no) AS contracts,
           SUM(a.share_usd)::numeric(24,6) AS trusted_usd
    FROM proc.contract c
    JOIN proc.award a USING (contract_no)
    WHERE NOT EXISTS (
        SELECT 1
        FROM proc.contract_flag cf
        JOIN proc.flag_type ft USING (flag)
        WHERE cf.contract_no = c.contract_no AND ft.excluded
    )
    GROUP BY c.fiscal_year
), trends AS (
    SELECT *,
           LAG(trusted_usd) OVER (ORDER BY fiscal_year) AS prior_year_usd,
           SUM(trusted_usd) OVER (
               ORDER BY fiscal_year ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
           ) AS cumulative_usd
    FROM yearly
)
SELECT fiscal_year, contracts, trusted_usd,
       trusted_usd - prior_year_usd AS change_usd,
       ROUND(100 * (trusted_usd / NULLIF(prior_year_usd, 0) - 1), 2) AS growth_pct,
       cumulative_usd
FROM trends
ORDER BY fiscal_year;

/* Q02 — Monthly awards, 12-month moving average and peak months.
   Recursive CTE creates a complete month calendar, including months with zero awards. */
WITH RECURSIVE bounds AS (
    SELECT date_trunc('month', MIN(signed_on))::date AS first_month,
           date_trunc('month', MAX(signed_on))::date AS last_month
    FROM proc.contract
), calendar(month_start) AS (
    SELECT first_month FROM bounds WHERE first_month IS NOT NULL
    UNION ALL
    SELECT (month_start + INTERVAL '1 month')::date
    FROM calendar, bounds
    WHERE month_start < last_month
), monthly AS (
    SELECT date_trunc('month', c.signed_on)::date AS month_start,
           SUM(a.share_usd)::numeric(24,6) AS trusted_usd,
           COUNT(DISTINCT c.contract_no) AS contracts
    FROM proc.contract c
    JOIN proc.award a USING (contract_no)
    WHERE NOT EXISTS (
        SELECT 1 FROM proc.contract_flag cf
        JOIN proc.flag_type ft USING (flag)
        WHERE cf.contract_no = c.contract_no AND ft.excluded
    )
    GROUP BY 1
), filled AS (
    SELECT cal.month_start,
           COALESCE(m.trusted_usd, 0)::numeric(24,6) AS trusted_usd,
           COALESCE(m.contracts, 0) AS contracts
    FROM calendar cal LEFT JOIN monthly m USING (month_start)
), smoothed AS (
    SELECT *,
           AVG(trusted_usd) OVER (
               ORDER BY month_start ROWS BETWEEN 11 PRECEDING AND CURRENT ROW
           ) AS moving_avg_12m
    FROM filled
)
SELECT month_start, contracts, trusted_usd, moving_avg_12m,
       RANK() OVER (ORDER BY trusted_usd DESC) AS month_value_rank
FROM smoothed
ORDER BY month_start;

/* Q03 — Is award value concentrated near the 30 June fiscal-year end?
   Compare June value with the average monthly value in the same fiscal year. */
WITH monthly AS (
    SELECT c.fiscal_year,
           date_trunc('month', c.signed_on)::date AS month_start,
           EXTRACT(MONTH FROM c.signed_on)::int AS calendar_month,
           SUM(a.share_usd)::numeric(24,6) AS trusted_usd,
           COUNT(DISTINCT c.contract_no) AS contracts
    FROM proc.contract c JOIN proc.award a USING (contract_no)
    WHERE NOT EXISTS (
        SELECT 1 FROM proc.contract_flag cf
        JOIN proc.flag_type ft USING (flag)
        WHERE cf.contract_no = c.contract_no AND ft.excluded
    )
    GROUP BY c.fiscal_year, date_trunc('month', c.signed_on)::date,
             EXTRACT(MONTH FROM c.signed_on)::int
), compared AS (
    SELECT *,
           AVG(trusted_usd) OVER (PARTITION BY fiscal_year) AS avg_month_usd,
           SUM(trusted_usd) FILTER (WHERE calendar_month = 6)
               OVER (PARTITION BY fiscal_year) AS june_usd
    FROM monthly
)
SELECT DISTINCT fiscal_year, june_usd, avg_month_usd,
       ROUND(june_usd / NULLIF(avg_month_usd, 0), 2) AS june_vs_monthly_average,
       SUM(contracts) FILTER (WHERE calendar_month = 6)
           OVER (PARTITION BY fiscal_year) AS june_contracts
FROM compared
ORDER BY fiscal_year;

/* Q04 — How much is awarded without competition, by borrower region and overall?
   The explicit method list is visible and editable; no method names are inferred. */
WITH contract_values AS (
    SELECT c.contract_no, r.name AS region,
           CASE WHEN m.name IN ('Direct Selection', 'UN Agencies (Direct)')
                THEN 'No competition' ELSE 'Other / competitive method' END AS competition_class,
           SUM(a.share_usd)::numeric(24,6) AS usd
    FROM proc.contract c
    JOIN proc.economy e ON e.economy_id = c.borrower_id
    LEFT JOIN proc.region r ON r.region_id = e.region_id
    JOIN proc.method m ON m.method_id = c.method_id
    JOIN proc.award a USING (contract_no)
    WHERE NOT EXISTS (
        SELECT 1 FROM proc.contract_flag cf
        JOIN proc.flag_type ft USING (flag)
        WHERE cf.contract_no = c.contract_no AND ft.excluded
    )
    GROUP BY c.contract_no, r.name, m.name
)
, grouped AS (
    SELECT region, competition_class, GROUPING(region) AS is_grand_total,
           COUNT(*) AS contracts, SUM(usd)::numeric(24,6) AS trusted_usd
    FROM contract_values
    GROUP BY GROUPING SETS ((region, competition_class), (competition_class))
)
SELECT CASE WHEN is_grand_total = 1 THEN 'ALL REGIONS'
                   ELSE COALESCE(region, 'REGION NOT MAPPED') END AS region,
       competition_class, contracts, trusted_usd,
       ROUND(100 * trusted_usd / NULLIF(
           SUM(trusted_usd) OVER (PARTITION BY is_grand_total), 0
       ), 2) AS pct_of_scope
FROM grouped
ORDER BY is_grand_total, region NULLS FIRST, competition_class;

/* Q05 — Procurement-method hierarchy: total → four analytical classes → method.
   This query builds a transparent reporting hierarchy without altering proc.method.
   Review the CASE map against local method labels before presenting classifications. */
WITH RECURSIVE method_class AS (
    SELECT m.method_id, m.name AS method_name,
           CASE
             WHEN m.name IN ('Request for Bids', 'Request for Proposals', 'E-Auctions')
               THEN 'Open or formal competition'
             WHEN m.name IN ('Request for Quotations', 'Individual Consultant Selection',
                             'Consultant Qualification  Selection',
                             'Consultant Qualification Selection',
                             'Quality And Cost-Based Selection', 'Least Cost Selection',
                             'Quality Based Selection', 'Fixed Budget Selection',
                             'Community Driven Development')
               THEN 'Simplified competition'
             WHEN m.name IN ('Direct Selection', 'UN Agencies (Direct)')
               THEN 'No competition'
             ELSE 'Other arrangements'
           END AS class_name
    FROM proc.method m
), leaf AS (
    SELECT mc.class_name, mc.method_name,
           COUNT(DISTINCT c.contract_no) AS contracts,
           SUM(a.share_usd)::numeric(24,6) AS usd
    FROM method_class mc
    JOIN proc.contract c ON c.method_id = mc.method_id
    JOIN proc.award a USING (contract_no)
    WHERE NOT EXISTS (
        SELECT 1 FROM proc.contract_flag cf
        JOIN proc.flag_type ft USING (flag)
        WHERE cf.contract_no = c.contract_no AND ft.excluded
    )
    GROUP BY mc.class_name, mc.method_name
), nodes AS (
    SELECT 'All methods'::text AS node, NULL::text AS parent, 0 AS depth
    UNION ALL
    SELECT DISTINCT class_name, 'All methods', 1 FROM leaf
    UNION ALL
    SELECT method_name, class_name, 2 FROM leaf
), walk AS (
    SELECT node, parent, depth, node AS path_label
    FROM nodes WHERE parent IS NULL
    UNION ALL
    SELECT n.node, n.parent, n.depth, w.path_label || ' > ' || n.node
    FROM nodes n JOIN walk w ON n.parent = w.node
), totals AS (
    SELECT node,
           SUM(l.contracts) AS contracts,
           SUM(l.usd)::numeric(24,6) AS usd
    FROM walk w
    LEFT JOIN leaf l ON l.method_name = w.node OR l.class_name = w.node
                      OR w.node = 'All methods'
    GROUP BY node
)
SELECT w.depth, w.path_label AS method_path,
       COALESCE(t.contracts, (SELECT COUNT(DISTINCT contract_no) FROM proc.contract)) AS contracts,
       t.usd,
       ROUND(t.usd / NULLIF(t.contracts, 0), 2) AS average_usd_per_contract
FROM walk w LEFT JOIN totals t USING (node)
ORDER BY w.path_label;

/* Q06 — Which supplier economies win the most outside their borrower economy?
   Registration economy is not the same as beneficial ownership or nationality. */
WITH by_supplier_economy AS (
    SELECT se.name AS supplier_economy,
           COUNT(DISTINCT c.contract_no) AS contracts,
           SUM(a.share_usd)::numeric(24,6) AS foreign_award_usd
    FROM proc.contract c
    JOIN proc.award a USING (contract_no)
    JOIN proc.economy borrower ON borrower.economy_id = c.borrower_id
    JOIN proc.economy se ON se.economy_id = a.economy_id
    WHERE borrower.kind = 'country' AND se.kind = 'country'
      AND borrower.source_code IS NOT NULL AND se.source_code IS NOT NULL
      AND borrower.source_code <> se.source_code
      AND NOT EXISTS (
          SELECT 1 FROM proc.contract_flag cf
          JOIN proc.flag_type ft USING (flag)
          WHERE cf.contract_no = c.contract_no AND ft.excluded
      )
    GROUP BY se.name
)
SELECT *,
       RANK() OVER (ORDER BY foreign_award_usd DESC) AS value_rank,
       ROUND(100 * foreign_award_usd / NULLIF(SUM(foreign_award_usd) OVER (), 0), 2)
           AS pct_of_foreign_awards
FROM by_supplier_economy
ORDER BY value_rank, supplier_economy;

/* Q07 — Three strongest foreign supplier economies in each borrowing region. */
WITH regional AS (
    SELECT r.name AS borrower_region, se.name AS supplier_economy,
           COUNT(DISTINCT c.contract_no) AS contracts,
           SUM(a.share_usd)::numeric(24,6) AS usd
    FROM proc.contract c
    JOIN proc.economy borrower ON borrower.economy_id = c.borrower_id
    JOIN proc.region r ON r.region_id = borrower.region_id
    JOIN proc.award a USING (contract_no)
    JOIN proc.economy se ON se.economy_id = a.economy_id
    WHERE borrower.kind = 'country' AND se.kind = 'country'
      AND borrower.source_code IS NOT NULL AND se.source_code IS NOT NULL
      AND borrower.source_code <> se.source_code
      AND NOT EXISTS (
          SELECT 1 FROM proc.contract_flag cf
          JOIN proc.flag_type ft USING (flag)
          WHERE cf.contract_no = c.contract_no AND ft.excluded
      )
    GROUP BY r.name, se.name
), ranked AS (
    SELECT *, DENSE_RANK() OVER (
        PARTITION BY borrower_region ORDER BY usd DESC
    ) AS economy_rank
    FROM regional
)
SELECT borrower_region, economy_rank,
       STRING_AGG(supplier_economy, ', ' ORDER BY supplier_economy) AS supplier_economies,
       SUM(contracts) AS summed_contract_participations,
       SUM(usd)::numeric(24,6) AS usd
FROM ranked
WHERE economy_rank <= 3
GROUP BY borrower_region, economy_rank
ORDER BY borrower_region, economy_rank;

/* Q08 — Joint-venture network reach from the most connected supplier.
   An edge exists when two supplier IDs participate in the same contract.
   Traversal is bounded to 6 hops and path-checked to prevent cycles. */
WITH RECURSIVE contract_suppliers AS (
    SELECT contract_no, supplier_id FROM proc.award
), edges AS (
    SELECT DISTINCT a.supplier_id AS from_supplier, b.supplier_id AS to_supplier
    FROM contract_suppliers a
    JOIN contract_suppliers b ON b.contract_no = a.contract_no
    WHERE a.supplier_id <> b.supplier_id
), degree AS (
    SELECT from_supplier AS supplier_id, COUNT(DISTINCT to_supplier) AS partners
    FROM edges GROUP BY from_supplier
), seed AS (
    SELECT supplier_id FROM degree ORDER BY partners DESC, supplier_id LIMIT 1
), walk AS (
    SELECT s.supplier_id AS root_supplier, s.supplier_id AS reached_supplier,
           ARRAY[s.supplier_id]::text[] AS path, 0 AS hops
    FROM seed s
    UNION ALL
    SELECT w.root_supplier, e.to_supplier,
           w.path || e.to_supplier, w.hops + 1
    FROM walk w JOIN edges e ON e.from_supplier = w.reached_supplier
    WHERE w.hops < 6 AND NOT e.to_supplier = ANY(w.path)
)
SELECT w.root_supplier, w.reached_supplier, w.hops,
       s.name AS supplier_name, cardinality(w.path) AS path_length
FROM walk w JOIN proc.supplier s ON s.supplier_id = w.reached_supplier
ORDER BY w.hops, w.reached_supplier;

/* Q09 — Supplier economies present in Pakistan and Bangladesh, but absent in India.
   INTERSECT identifies shared sets; EXCEPT removes economies also present in India. */
WITH pakistan AS (
    SELECT DISTINCT se.source_code
    FROM proc.contract c JOIN proc.economy b ON b.economy_id = c.borrower_id
    JOIN proc.award a USING (contract_no) JOIN proc.economy se ON se.economy_id = a.economy_id
    WHERE b.name = 'Pakistan' AND se.kind = 'country' AND se.source_code IS NOT NULL
), bangladesh AS (
    SELECT DISTINCT se.source_code
    FROM proc.contract c JOIN proc.economy b ON b.economy_id = c.borrower_id
    JOIN proc.award a USING (contract_no) JOIN proc.economy se ON se.economy_id = a.economy_id
    WHERE b.name = 'Bangladesh' AND se.kind = 'country' AND se.source_code IS NOT NULL
), india AS (
    SELECT DISTINCT se.source_code
    FROM proc.contract c JOIN proc.economy b ON b.economy_id = c.borrower_id
    JOIN proc.award a USING (contract_no) JOIN proc.economy se ON se.economy_id = a.economy_id
    WHERE b.name = 'India' AND se.kind = 'country' AND se.source_code IS NOT NULL
), target_codes AS (
    (SELECT source_code FROM pakistan INTERSECT SELECT source_code FROM bangladesh)
    EXCEPT SELECT source_code FROM india
)
SELECT DISTINCT e.source_code, e.name AS supplier_economy
FROM target_codes t JOIN proc.economy e ON e.source_code = t.source_code
WHERE e.kind = 'country'
ORDER BY supplier_economy;

/* Q10 — Supplier concentration in large projects: leading supplier share and HHI.
   HHI = sum of squared supplier percentage shares (0–10,000 scale). */
WITH project_supplier AS (
    SELECT c.project_id, p.name AS project_name, a.supplier_id,
           SUM(a.share_usd)::numeric(24,6) AS supplier_usd
    FROM proc.contract c JOIN proc.project p USING (project_id)
    JOIN proc.award a USING (contract_no)
    WHERE NOT EXISTS (
        SELECT 1 FROM proc.contract_flag cf
        JOIN proc.flag_type ft USING (flag)
        WHERE cf.contract_no = c.contract_no AND ft.excluded
    )
    GROUP BY c.project_id, p.name, a.supplier_id
), shares AS (
    SELECT *, SUM(supplier_usd) OVER (PARTITION BY project_id) AS project_usd,
           100 * supplier_usd / NULLIF(SUM(supplier_usd) OVER (PARTITION BY project_id), 0)
               AS supplier_pct
    FROM project_supplier
), concentration AS (
    SELECT project_id, MAX(project_name) AS project_name,
           MAX(project_usd) AS project_usd,
           MAX(supplier_pct) AS largest_supplier_pct,
           SUM(supplier_pct * supplier_pct) AS hhi
    FROM shares GROUP BY project_id
)
SELECT *,
       CASE WHEN hhi >= 2500 THEN 'High concentration'
            WHEN hhi >= 1500 THEN 'Moderate concentration'
            ELSE 'Lower concentration' END AS hhi_band
FROM concentration
WHERE project_usd >= 1000000
ORDER BY project_usd DESC;

/* Q11 — Pakistan: trusted money by sector and procurement category, with subtotals. */
WITH pakistan_awards AS (
    SELECT c.contract_no, c.category_id, a.share_usd,
           COALESCE(pr.name, 'Practice not published') AS sector
    FROM proc.contract c
    JOIN proc.economy b ON b.economy_id = c.borrower_id
    JOIN proc.award a USING (contract_no)
    LEFT JOIN proc.project_practice pp ON pp.project_id = c.project_id AND pp.position = 1
    LEFT JOIN proc.practice pr ON pr.practice_id = pp.practice_id
    WHERE b.name = 'Pakistan'
      AND NOT EXISTS (
          SELECT 1 FROM proc.contract_flag cf
          JOIN proc.flag_type ft USING (flag)
          WHERE cf.contract_no = c.contract_no AND ft.excluded
      )
)
SELECT CASE WHEN GROUPING(sector) = 1 THEN 'ALL SECTORS' ELSE sector END AS sector,
       CASE WHEN GROUPING(category_id) = 1 THEN 'ALL CATEGORIES' ELSE cat.name END AS category,
       COUNT(DISTINCT contract_no) AS contracts,
       SUM(share_usd)::numeric(24,6) AS trusted_usd
FROM pakistan_awards pa
JOIN proc.category cat ON cat.category_id = pa.category_id
GROUP BY ROLLUP(sector, category_id)
ORDER BY GROUPING(sector), sector, GROUPING(category_id), category;

/* Q12 — Pakistan: compare published and trusted yearly values.
   Published includes all flagged values; trusted excludes only flags marked excluded. */
WITH yearly AS (
    SELECT c.fiscal_year,
           SUM(a.share_usd)::numeric(24,6) AS published_usd,
           SUM(a.share_usd) FILTER (WHERE NOT EXISTS (
               SELECT 1 FROM proc.contract_flag cf
               JOIN proc.flag_type ft USING (flag)
               WHERE cf.contract_no = c.contract_no AND ft.excluded
           ))::numeric(24,6) AS trusted_usd
    FROM proc.contract c
    JOIN proc.economy b ON b.economy_id = c.borrower_id
    JOIN proc.award a USING (contract_no)
    WHERE b.name = 'Pakistan'
    GROUP BY c.fiscal_year
), trends AS (
    SELECT *,
           LAG(published_usd) OVER (ORDER BY fiscal_year) AS prior_published,
           LAG(trusted_usd) OVER (ORDER BY fiscal_year) AS prior_trusted
    FROM yearly
)
SELECT fiscal_year, published_usd, trusted_usd,
       published_usd - trusted_usd AS excluded_usd,
       ROUND(100 * (published_usd / NULLIF(trusted_usd, 0) - 1), 2) AS overstatement_pct,
       ROUND(100 * (published_usd / NULLIF(prior_published, 0) - 1), 2) AS published_growth_pct,
       ROUND(100 * (trusted_usd / NULLIF(prior_trusted, 0) - 1), 2) AS trusted_growth_pct
FROM trends ORDER BY fiscal_year;

/* Q13 — Runs of small purchases by project and supplier, with gaps <= 14 days.
   Threshold is explicitly set to USD 100,000 per contract; change it if your
   instructor defines 'small purchase' differently. This is a screening query,
   not evidence of procurement splitting or misconduct. */
WITH contract_supplier AS (
    SELECT c.contract_no, c.project_id, c.signed_on, a.supplier_id,
           SUM(a.share_usd)::numeric(24,6) AS supplier_usd
    FROM proc.contract c JOIN proc.award a USING (contract_no)
    WHERE NOT EXISTS (
        SELECT 1 FROM proc.contract_flag cf
        JOIN proc.flag_type ft USING (flag)
        WHERE cf.contract_no = c.contract_no AND ft.excluded
    )
    GROUP BY c.contract_no, c.project_id, c.signed_on, a.supplier_id
), small AS (
    SELECT * FROM contract_supplier WHERE supplier_usd <= 100000
), ordered AS (
    SELECT *, LAG(signed_on) OVER (
        PARTITION BY project_id, supplier_id ORDER BY signed_on, contract_no
    ) AS previous_date
    FROM small
), breaks AS (
    SELECT *, CASE WHEN previous_date IS NULL OR signed_on - previous_date > 14
                   THEN 1 ELSE 0 END AS starts_new_group
    FROM ordered
), islands AS (
    SELECT *, SUM(starts_new_group) OVER (
        PARTITION BY project_id, supplier_id ORDER BY signed_on, contract_no
        ROWS UNBOUNDED PRECEDING
    ) AS purchase_run
    FROM breaks
)
SELECT project_id, supplier_id, purchase_run,
       MIN(signed_on) AS run_start, MAX(signed_on) AS run_end,
       COUNT(DISTINCT contract_no) AS contracts_in_run,
       SUM(supplier_usd)::numeric(24,6) AS combined_usd,
       ARRAY_AGG(contract_no ORDER BY signed_on, contract_no) AS contract_numbers
FROM islands
GROUP BY project_id, supplier_id, purchase_run
HAVING COUNT(DISTINCT contract_no) >= 2
ORDER BY combined_usd DESC, contracts_in_run DESC;

/* Q14 — Audit triage: rank contracts for review using transparent signals.
   The score is a screening priority only; it is not a finding of wrongdoing. */
WITH contract_totals AS (
    SELECT c.contract_no, c.project_id, p.name AS project_name,
           b.name AS borrower, c.signed_on, c.fiscal_year,
           SUM(a.share_usd)::numeric(24,6) AS published_usd,
           COUNT(DISTINCT a.supplier_id) AS supplier_count,
           BOOL_OR(ft.excluded) AS has_excluded_flag,
           BOOL_OR(cf.flag = 'SIZE_JUMP') AS size_jump,
           BOOL_OR(cf.flag = 'REPEATED') AS repeated_signature,
           BOOL_OR(cf.flag = 'TINY') AS tiny_value,
           BOOL_OR(cf.flag = 'NO_REVIEW') AS missing_review
    FROM proc.contract c
    JOIN proc.project p USING (project_id)
    JOIN proc.economy b ON b.economy_id = c.borrower_id
    JOIN proc.award a USING (contract_no)
    LEFT JOIN proc.contract_flag cf USING (contract_no)
    LEFT JOIN proc.flag_type ft USING (flag)
    GROUP BY c.contract_no, c.project_id, p.name, b.name, c.signed_on, c.fiscal_year
), scored AS (
    SELECT *,
           (CASE WHEN has_excluded_flag THEN 100 ELSE 0 END
            + CASE WHEN published_usd >= 100000000 THEN 30 ELSE 0 END
            + CASE WHEN size_jump THEN 20 ELSE 0 END
            + CASE WHEN repeated_signature THEN 10 ELSE 0 END
            + CASE WHEN missing_review THEN 5 ELSE 0 END
            + CASE WHEN tiny_value THEN 5 ELSE 0 END) AS review_score
    FROM contract_totals
)
SELECT *,
       DENSE_RANK() OVER (ORDER BY review_score DESC, published_usd DESC) AS audit_priority
FROM scored
WHERE review_score > 0
ORDER BY audit_priority, contract_no;
