# Stage 5 — Data Cleaning, Anomaly Flags and Reconciliation

## Objective

Stage 5 applies documented cleaning rules to the normalized PostgreSQL tables. It follows the project's core rule: **flag, do not delete**. The immutable `landing.award_line` table is never updated or deleted. Suspicious contract values remain available for audit; only the explicit `UNIT_ERROR` flag is marked as excluded from trusted monetary totals.

## New files

- `db/52_cleaning_rules.sql` — repeatable cleaning transformations, anomaly flags and `ctl.rule_log` entries.
- `db/53_reconcile_cleaning.sql` — post-cleaning checks stored in `ctl.reconcile`.

## Run

After Stage 4 has loaded and normalized the CSV:

```bash
make cleaning
```

This target runs Stage 4 first (rebuilds normalized tables), then applies Stage 5 and runs the cleaning reconciliation. If you only want to rerun the reconciliation without rebuilding data:

```bash
make reconcile-cleaning
```

**Warning:** `make cleaning` depends on `etl`, and the Stage 4 ETL truncates/rebuilds normalized tables. Do not run it if you have made manual changes to those tables that you need to preserve. It does not drop the database or reload the raw CSV.

## Main rules

| Rule | Treatment |
|---|---|
| R01 | Method whitespace is collapsed during Stage 4; Stage 5 logs the source count. |
| R02 | Four renamed practice labels map to canonical sectors; original labels remain in `proc.practice_label`. |
| R03 | Missing borrower codes are retained as NULL; no code is guessed. |
| R04 | `NA` is preserved as a valid text code. |
| R05 | Project display name comes from the latest signed contract; raw variants remain in landing. |
| R06–R07 | Semicolon practices are split and project-level practice information is shared across its source lines. |
| R08 | Most frequent supplier spelling is used; all spellings remain in `proc.supplier_spelling`. |
| R09 | Masked individual consultants remain anonymised. |
| R10 | Contract facts are stored once; each supplier participation remains an award. |
| R11 | Whitespace is collapsed in curated contract descriptions only. |
| R12 | Missing/`null` supplier economies remain NULL. |
| R13 | Six-decimal source amount precision is preserved; no rounding is applied. |
| R14 | Proposal-reviewed contracts 1811240 and 1806694 receive `UNIT_ERROR`; published amounts remain unchanged. |
| R15 | Contract totals at least 25 times the next-largest in-project contract receive `SIZE_JUMP`; not excluded. |
| R16 | Contract totals below USD 10 receive `TINY`; not excluded. |
| R17 | Matching contract signatures across different contract numbers receive `REPEATED`; not deleted. |
| R18 | Missing review types remain NULL and receive `NO_REVIEW`. |
| R19 | Suspected damaged description text receives `LOST_TEXT`; no text is guessed. |
| R20 | Credibility exceptions are deferred until a reviewed exception list is available; no economy is automatically labelled. |

The two `UNIT_ERROR` contract IDs are taken from the group's proposal's manual review. The script does not calculate a replacement USD amount or apply an exchange rate.

## Inspect the results

Transformation log:

```sql
SELECT rule, problem, action, rows_affected, why
FROM ctl.rule_log
WHERE rule LIKE 'R%'
ORDER BY rule;
```

Flag counts:

```sql
SELECT flag, count(*) AS flagged_contracts
FROM proc.contract_flag
GROUP BY flag
ORDER BY flag;
```

Reconciliation:

```sql
SELECT check_id, expected, actual, ok
FROM ctl.reconcile
WHERE check_id LIKE 'CLEAN_%'
ORDER BY check_id;
```

## Important interpretation

- A flag is a review signal, not proof of misconduct or fraud.
- `SIZE_JUMP`, `TINY`, `REPEATED`, `NO_REVIEW` and `LOST_TEXT` do not exclude award values from totals.
- `UNIT_ERROR` is excluded from trusted money totals by later analytical queries, but its source and normalized award rows remain present.
- Supplier registration economy is not necessarily supplier nationality or origin.
- The source CSV is treated as immutable evidence.

## Verification status

The scripts are authored for PostgreSQL 16, but they have not been executed against a live PostgreSQL server in this environment. The reconciliation script is designed to fail if its checks do not pass. Do not report successful execution until `make cleaning` completes locally and all `CLEAN_%` checks show `ok = true`.
