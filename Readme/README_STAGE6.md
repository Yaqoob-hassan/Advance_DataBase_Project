# Part 6 — Advanced SQL Queries

## Objective

Part 6 adds a documented analytical query library to the Parts 1–5 PostgreSQL project. It contains 14 independent business questions using PostgreSQL 16 features. It does not modify or rebuild the normalized data.

## New file

- `db/70_questions.sql` — Q01–Q14 advanced analytical queries.

## Run

From the project root, after Parts 1–5 have completed successfully:

```bash
make queries
```

Or run directly:

```bash
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/70_questions.sql
```

The file contains independent SELECT statements. In pgAdmin, DBeaver or another SQL editor, select and execute one Q block at a time to study its output. The `make queries` command executes all blocks in sequence and prints all result sets.

**This target is read-only.** It does not run ETL, truncate tables, drop the database, or change any source or normalized records.

## Query index

| Query | Question | Main techniques |
|---|---|---|
| Q01 | Fiscal-year value, growth and cumulative total | `LAG`, window `SUM` |
| Q02 | Monthly value and 12-month moving average | Recursive CTE, `ROWS` window frame |
| Q03 | June / fiscal-year-end concentration | `FILTER`, window `AVG` |
| Q04 | No-competition awards by region | `GROUPING SETS`, `GROUPING` |
| Q05 | Procurement method hierarchy | Recursive CTE, explicit CASE classification |
| Q06 | Supplier economies winning abroad | Conditional filters, `RANK` |
| Q07 | Top foreign supplier economies by region | `DENSE_RANK`, `STRING_AGG` |
| Q08 | Joint-venture supplier network | Recursive graph traversal, arrays |
| Q09 | Economies in Pakistan and Bangladesh but not India | `INTERSECT`, `EXCEPT` |
| Q10 | Supplier concentration in large projects | Window shares, HHI |
| Q11 | Pakistan awards by sector and category | `ROLLUP`, `GROUPING` |
| Q12 | Effect of excluded unit-error amounts | Before/after comparison, `LAG` |
| Q13 | Repeated small purchases within 14 days | `LAG`, running `SUM`, gaps-and-islands |
| Q14 | Audit review prioritisation | Flags, scoring, `DENSE_RANK` |

## Important interpretation and assumptions

1. **Correct grain:** `proc.award` has one row per supplier participation in a contract. Count contracts with `COUNT(DISTINCT contract_no)`; do not count award rows as contracts.
2. **Trusted monetary totals:** queries exclude only flags whose `proc.flag_type.excluded` value is true. In this project, that is the `UNIT_ERROR` class. Other flags remain warnings and are not automatically excluded.
3. **Supplier economy:** the source records place of registration, not ultimate ownership, beneficial ownership or nationality. Foreign-award queries must be described accordingly.
4. **Q04 method definition:** this query treats `Direct Selection` and `UN Agencies (Direct)` as no-competition methods. The remaining methods are grouped as other/competitive for this screening view; validate the full method taxonomy before making a formal procurement-policy claim.
5. **Q05 method classes:** the CASE statement explicitly maps known source labels into four analytical classes. These are project-defined reporting classes, not official World Bank classifications. Unmatched labels fall into `Other arrangements`. Review this mapping with your instructor before presenting class totals.
6. **Q08 network:** two suppliers are connected when they appear on the same contract. The query starts at the highest-degree supplier and explores up to six hops. This measures co-award connectivity, not ownership or a proven business relationship.
7. **Q10 HHI:** the Herfindahl–Hirschman Index is calculated from each supplier's percentage share within a project. The thresholds shown are conventional screening bands; they are not a World Bank risk determination.
8. **Q13 small-purchase threshold:** USD 100,000 is an editable analytical threshold because the proposal specifies the 14-day gap but does not state a small-purchase cutoff. Change the predicate if the instructor specifies another value. A pattern is a screening signal, not proof of contract splitting.
9. **Q14 score:** weights are transparent, illustrative triage weights. The score prioritizes manual review; it does not establish wrongdoing.
10. **Data completeness:** FY2027 is partial because the source edition ends in December 2026. Do not compare it with complete fiscal years without noting this.

## Suggested viva preparation

For each query, be ready to explain:

- What one output row represents (the query's grain).
- Why the chosen join is required.
- Why `COUNT(DISTINCT contract_no)` is used where relevant.
- What the window partition and ordering mean.
- How NULL values and excluded flags affect the result.
- What the result can and cannot prove.

## Verification status

The script was authored against the actual Parts 1–5 table and column definitions. A live PostgreSQL 16 server was not available in the preparation environment, so successful execution and result values are **not yet verified**. Run `make queries` locally and report any PostgreSQL error verbatim before treating the outputs as validated.
