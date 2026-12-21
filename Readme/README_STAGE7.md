# Part 7 — Views, Indexes and Performance Optimisation

## What this stage adds

- `insight.v_contract`: one row per contract with borrower, region, category, method and trusted-money flag.
- `insight.v_award_wide`: one row per supplier-contract award; project practices are aggregated to avoid join fan-out.
- `insight.award_fact`: rebuildable, denormalized analytical copy partitioned by fiscal year.
- `insight.mv_region_month`: materialized monthly totals by borrower and region.
- Targeted B-tree, partial, composite and GIN indexes.
- Repeatable `EXPLAIN (ANALYZE, BUFFERS)` exercises.

The normalized `proc` schema remains the source of truth. The `insight` schema is a read-optimised layer. The analytical copy is intentionally denormalized: it trades extra storage and refresh work for fewer joins in repeated reports.

## Folder contents

| File | Purpose |
|---|---|
| `db/71_performance_engineering.sql` | Creates views, partitions, analytical copy, indexes and materialized view |
| `db/72_performance_benchmarks.sql` | Runs six query-plan experiments |
| `README_STAGE7.md` | This guide |
| `docs/PERFORMANCE_FLOW.mmd` | Editable Mermaid flow |
| `docs/PERFORMANCE_FLOW.dot` | Graphviz source |
| `docs/PERFORMANCE_FLOW.png` | Rendered flow diagram |

## Prerequisites

1. PostgreSQL 16 (the SQL uses PostgreSQL features and syntax).
2. Parts 1–6 successfully completed.
3. A populated and cleaned `proc` schema, including `proc.contract_flag` and `proc.flag_type`.

## Run Part 7

From the project root:

```bash
make performance
```

Then run the benchmark queries:

```bash
make benchmark
```

Or run them directly:

```bash
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/72_performance_benchmarks.sql
```

In pgAdmin/DBeaver, open each file and execute the statements individually if you want to inspect one plan at a time.

## Important data-safety notes

- `make performance` does **not** drop the database, reload the CSV, truncate landing data, or rebuild normalized `proc` tables.
- It recreates only the derived contents of `insight.award_fact` (`TRUNCATE` + reload) and refreshes `insight.mv_region_month`.
- Do not manually edit `insight.award_fact`; it is a derived copy and will be replaced on the next performance build.
- After running a new ETL/cleaning load, run `make performance` again to refresh the analytical copy and materialized view.
- `make database` remains destructive: it drops and recreates the database. It is not part of Part 7.

## How to interpret the benchmark output

`EXPLAIN ANALYZE` executes the query and reports the actual execution time and actual row counts. `BUFFERS` reports buffer activity. Compare:

- `Execution Time` — actual elapsed execution time reported by PostgreSQL.
- `Planning Time` — time spent selecting a plan.
- `Seq Scan`, `Index Scan`, `Bitmap Index Scan` — access strategy selected by the planner.
- `actual rows` and `loops` — observed work, not estimates.
- `Buffers: shared hit/read` — data served from PostgreSQL shared buffers versus read into them.

An index being present does not guarantee that PostgreSQL will use it. A sequential scan may be cheaper for a query returning a large fraction of a table. Do not force index usage just to produce a faster-looking plan.

## Benchmark protocol for a fair comparison

1. Run `ANALYZE` (the build script already does this).
2. Run each benchmark at least five times.
3. Compare medians, not the single fastest run.
4. Keep hardware, PostgreSQL settings, query text and data version constant.
5. Record warm-cache and cold-cache tests separately if you have a controlled way to manage cache state.
6. Save the complete `EXPLAIN (ANALYZE, BUFFERS)` output with your report.

The SQL is prepared for PostgreSQL, but live execution has not been verified in this package. Runtime results depend on your machine and PostgreSQL configuration. No speed-up is claimed until you execute and measure it locally.

## Viva points

- A view stores a query definition; it does not normally store the result rows.
- A materialized view stores result rows and must be refreshed when its source data changes.
- B-tree indexes are suitable for equality, range and ordered lookups.
- GIN indexes support membership/search structures such as `tsvector` full-text search.
- Composite index column order matters; leading columns are especially important for matching predicates.
- Partial indexes store only rows matching their predicate and are useful when queries repeatedly target that subset.
- Partition pruning can avoid scanning irrelevant fiscal-year partitions.
- Denormalization can reduce joins but introduces storage cost and a refresh/consistency obligation.
- `EXPLAIN` estimates; `EXPLAIN ANALYZE` runs the statement and reports observed behaviour.

## Next stage

Part 8 — Triggers, Stored Procedures and Concurrency Control.
