# Stage 3 — Relationship and Schema Integrity Validation

This stage adds a repeatable PostgreSQL validation script for the Stage 2 relational model.
It does not load or clean CSV records; that is Stage 4/5 work.

## Files added

- `db/40_validate_schema.sql` — verifies the expected tables, primary keys, foreign keys,
  the composite key of `proc.award`, the supplier ID data type, generated fiscal year,
  and the ten explicitly named indexes. Results are stored in `ctl.schema_validation`.
- `README_STAGE3.md` — this guide.

## Important repair to Stage 2

While reviewing the supplied Stage 2 SQL before extending it, I found a syntax defect:
there was a trailing comma after the `ck_supplier_kind` constraint in the `proc.supplier`
`CREATE TABLE` statement. PostgreSQL rejects that statement. The bundled
`db/30_relational_schema.sql` has been corrected by removing that comma. No table design
or source data has been changed by this repair.

## Run instructions

From the project root, with PostgreSQL running and the Stage 1 database already created:

```bash
make validate-schema
```

This runs Stage 2 schema creation first, then Stage 3 validation. It does not drop the
`wb_awards` database. The Stage 1 command `make database` does drop and recreate it, so
avoid running that command if you need to preserve existing data.

You can inspect the results with:

```sql
SELECT * FROM ctl.schema_validation ORDER BY check_id;
```

If a check fails, the script raises an error and identifies `ctl.schema_validation` as the
place to inspect. The checks are metadata-level checks: they verify the schema definition,
not row-level ETL correctness. Row-level reconciliation becomes meaningful after Stage 4
loads the normalized tables.

## What is not claimed

The scripts have not been executed against a live PostgreSQL server in this environment.
The validation SQL is provided for PostgreSQL 15/16; run it locally and share any error
output if you want me to debug it against your installation.
