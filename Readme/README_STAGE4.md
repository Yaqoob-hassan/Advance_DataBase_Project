# Stage 4 — ETL: landing table to normalized tables

## What this stage does

Stage 1 loads the CSV into `landing.award_line` without changing its source values. Stage 4 transforms those rows into the normalized tables in the `proc` schema.

The ETL script:

1. Stops if required keys, dates, amounts, or contract-level attributes are malformed or inconsistent.
2. Rebuilds the `proc` tables in a single transaction, preserving the raw landing table.
3. Loads regions and economies, categories, methods, practices, projects, suppliers, contracts, and awards.
4. Splits semicolon-separated practice labels into one project/practice relationship per row.
5. Preserves supplier spelling variants in `proc.supplier_spelling` and selects the most frequently published spelling as the display name.
6. Stores supplier economy on the award, because a supplier's published economy may vary between award records.
7. Retains all source lines through `proc.award.source_line`.
8. Seeds the flag vocabulary; actual flags are assigned during Stage 5 cleaning.

## Important precision decision

The uploaded CSV contains supplier contract amounts with up to **six decimal places**. The original Stage 2 domain definition used `numeric(16,2)`, which could round individual joint-venture shares and break exact reconciliation. The updated schema uses `proc.usd` as `numeric(24,6)`. Stage 4 also alters an existing `proc.usd` domain to that precision before loading.

## Run order

Prerequisites:
- PostgreSQL 16 server and `psql` installed and available on PATH.
- Stage 1 database exists and `landing.award_line` has been loaded.
- The Stage 2 schema scripts are present in `db/`.

From the project root:

```bash
make etl
```

This runs schema validation, then:

```bash
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/50_etl_normalize.sql
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/51_reconcile_etl.sql
```

If your database has a different name:

```bash
make etl DB=your_database_name
```

## Inspect the result

```sql
SELECT * FROM ctl.etl_run ORDER BY run_id DESC LIMIT 1;

SELECT check_id, expected, actual, ok
FROM ctl.reconcile
WHERE check_id LIKE 'ETL_%'
ORDER BY check_id;

SELECT
    (SELECT count(*) FROM landing.award_line) AS raw_lines,
    (SELECT count(*) FROM proc.award) AS normalized_awards,
    (SELECT count(*) FROM proc.contract) AS contracts,
    (SELECT count(*) FROM proc.supplier) AS suppliers,
    (SELECT count(*) FROM proc.project) AS projects;
```

## Expected source facts from the supplied CSV

These values were independently counted from the uploaded CSV in Python; they are not presented as results of a live PostgreSQL run:

- 302,567 logical CSV records
- 289,955 distinct contract numbers
- 193,750 distinct supplier IDs
- 3,190 distinct project IDs
- Published amount sum: USD 141,522,637,696.680000
- Maximum source amount scale: 6 decimal places

The SQL reconciliation script compares the actual PostgreSQL target counts and amount sum with the landing table. It raises an exception if any check fails.

## Design decisions and limitations

- `landing.award_line` is never modified by this stage.
- Missing supplier economy values and the literal text `null` are kept as NULL on the award; no country is inferred.
- Missing borrower codes remain NULL. The special code `NA` is retained as a real source code, not treated as missing.
- Procurement method whitespace is collapsed in the normalized reference table. Method hierarchy and class mapping are deferred to Stage 5.
- Practice labels are split into atomic rows. Alias-to-canonical-sector mapping is deferred to Stage 5; all original labels remain in `proc.practice_label`.
- The project display name is selected from the latest signing date. All original names remain available in the immutable landing table.
- The script is transactional and rebuilds `proc` tables. Do not run it while another user is writing to those tables.

## Execution status

The SQL was reviewed and the source facts above were independently checked. A live PostgreSQL server was not available in the authoring environment, so successful execution must be confirmed on your PostgreSQL installation. Do not describe the SQL as live-tested until `make etl` completes and every `ETL_%` reconciliation row has `ok = true`.
