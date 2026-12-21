# Part 8 — Triggers, Stored Procedures and Concurrency Control

## Purpose

Part 8 adds database-side business logic to the World Bank Contract Awards project. It demonstrates audit automation, controlled updates, work-queue claiming, row-level locking and transaction-safe testing.

## Files added

- `db/73_triggers_routines.sql` — creates the audit trigger, award-update procedure, review-case claim function, review completion procedure and contract total helper.
- `db/74_part8_tests.sql` — smoke tests the award update and audit trigger inside a transaction that is rolled back.
- `docs/TRANSACTION_CONCURRENCY_FLOW.mmd`, `.dot`, `.png` — workflow diagram.

## Prerequisites

- PostgreSQL 16 or compatible.
- Parts 1–5 completed, with `proc.award`, `proc.award_version`, and `proc.review_case` present.
- Source data loaded into the normalized `proc` schema before running the smoke test.

## Run

From the project root:

```bash
make routines
make part8-test
```

Or run directly:

```bash
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/73_triggers_routines.sql
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/74_part8_tests.sql
```

The routines setup is additive: it creates/replaces functions and procedures and recreates only the named trigger. It does not truncate, drop, or reload business tables. The smoke test temporarily updates one award and then rolls back the entire transaction, including the audit snapshot.

## What each component does

### 1. Audit trigger

`trg_award_share_audit` fires before an update to `proc.award.share_usd`, but only if the amount actually changes. It inserts the old amount into the existing `proc.award_version` table. The trigger reads the change reason from the transaction-local setting `app.change_reason`. If someone updates the amount directly without using the procedure, the audit row records a fallback reason.

The audit table stores the *previous* value, not a full duplicate of the new row. The live value remains in `proc.award`.

### 2. Controlled update procedure

```sql
CALL proc.update_award_share(
  1811240, 'SUPPLIER_ID', 125000.000000,
  'Correction supported by source documentation'
);
```

Replace the example identifiers and amount with a real award key and a justified value. The procedure locks the award row using `SELECT ... FOR UPDATE`, validates the reason, sets the transaction-local reason and updates the amount. The trigger creates the audit snapshot automatically. Do not use this illustrative correction against production data without verified evidence and authorization.

### 3. Concurrent review workers

Each worker can claim one available case:

```sql
BEGIN;
SELECT * FROM proc.claim_next_review_case('Reviewer A');
COMMIT;
```

A second worker can run the same function concurrently with a different reviewer name. `FOR UPDATE SKIP LOCKED` makes the second worker skip a row already locked by the first transaction and claim another available case. If no open case is available, the function returns zero rows.

Complete a case assigned to that reviewer:

```sql
CALL proc.close_review_case(123, 'Reviewer A', 'closed');
```

The procedure only updates a case that is `in_progress` and assigned to the supplied reviewer. The final status can be `closed` or `rejected`.

### 4. Contract award total

```sql
SELECT proc.contract_award_total(1811240);
```

This returns the sum of supplier participation amounts currently recorded for the contract. It does not apply the separate `UNIT_ERROR` exclusion logic; use the project's trusted-total analytical queries for publication-quality totals.

## Concurrency demonstration (two sessions)

Open two terminal windows connected to the same database.

**Session A**

```sql
BEGIN;
SELECT * FROM proc.review_case WHERE status = 'open'
ORDER BY priority DESC, case_id
LIMIT 1 FOR UPDATE;
-- Keep this transaction open briefly.
```

**Session B**

```sql
BEGIN;
SELECT * FROM proc.review_case WHERE status = 'open'
ORDER BY priority DESC, case_id
LIMIT 1 FOR UPDATE SKIP LOCKED;
COMMIT;
```

Session B skips the row locked by Session A and can select another open case. Finish Session A with `COMMIT;` or `ROLLBACK;`. This is a teaching demonstration; for application workers, use `proc.claim_next_review_case` so selection and assignment occur atomically.

## Important transaction concepts

- `BEGIN` starts a transaction; `COMMIT` makes its changes durable; `ROLLBACK` discards them.
- `SELECT ... FOR UPDATE` obtains a row-level lock until transaction end.
- `SKIP LOCKED` avoids waiting for rows already locked by another worker, useful for queue processing.
- PostgreSQL's default `READ COMMITTED` isolation gives each statement a fresh committed snapshot. Stronger isolation may raise serialization failures that applications must retry.
- A row lock protects the selected row; it does not replace validation, authorization, or audit policy.

## Safety notes

- `make database` is destructive: it drops and recreates the database. Do not run it merely to install Part 8.
- `make routines` is safe to rerun and does not alter existing award/review rows.
- `make part8-test` ends with `ROLLBACK`; do not remove that statement when using the test on real project data.
- The update procedure changes live data when called and must only be used with an evidence-backed reason and appropriate permissions.
- This package has not been live-executed against your local PostgreSQL instance. Run the commands above and share any error output for correction.
