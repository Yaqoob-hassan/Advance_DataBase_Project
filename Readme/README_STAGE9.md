# Part 9 — Database Security, Roles, Permissions and Transaction Isolation

## Purpose

Part 9 introduces role-based access control (RBAC), least-privilege grants and transaction-isolation demonstrations for the World Bank Contract Awards database. It builds on the `proc` and `insight` schemas and the Part 8 routines.

## Files added

- `db/75_security_roles.sql` — creates five `NOLOGIN` group roles and applies schema, table, column and routine privileges.
- `db/76_transaction_isolation_lab.sql` — explains and demonstrates `READ COMMITTED`, `REPEATABLE READ` and `SERIALIZABLE` using two sessions.
- `db/77_security_tests.sql` — checks expected privileges through PostgreSQL catalog functions without changing business data.
- `docs/SECURITY_RBAC_FLOW.mmd`, `.dot`, `.png` — role hierarchy and permission flow.

## Prerequisites

- PostgreSQL 16 or compatible.
- Parts 1–8 installed, including `proc`, `insight`, and Part 8 procedures/functions.
- Run the role setup as the database owner or a database administrator with permission to create roles and grant privileges.

## Install and test

From the project root:

```bash
make security
make security-test
make isolation-lab
```

Equivalent direct commands:

```bash
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/75_security_roles.sql
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/77_security_tests.sql
psql -X -v ON_ERROR_STOP=1 -d wb_awards -f db/76_transaction_isolation_lab.sql
```

`make database` is destructive and is not required. The Part 9 scripts do not drop, truncate, or rewrite project data. The security script creates database roles, changes privileges, and is safe to rerun. It does not create login accounts or assign passwords.

## Role design

| Group role | Intended responsibility | Access |
|---|---|---|
| `wb_readonly` | Dashboard/report consumer | SELECT on `insight` tables and views only |
| `wb_analyst` | Data analyst | SELECT on `proc` and `insight`; execute contract total helper |
| `wb_reviewer` | Review queue operator | Read data; update only `status`, `reviewer`, `taken_at` on `proc.review_case`; execute Part 8 review routines |
| `wb_award_editor` | Authorized award correction operator | Read data; update only `proc.award.share_usd`; execute controlled Part 8 update procedure |
| `wb_data_manager` | Trusted data operations role | DML on `proc` and `insight`; not a superuser and not schema owner |

All five are `NOLOGIN` group roles. A DBA must create individual login roles and grant the appropriate group role after verifying the person's responsibilities. Example (run manually by a DBA, replacing the login role):

```sql
CREATE ROLE analyst_user LOGIN;
GRANT wb_analyst TO analyst_user;
```

Do not place passwords in project SQL files or source control. Use your institution's approved secret-management method.

## Important security details

- `USAGE` on a schema allows name resolution; it does not itself grant table access.
- `wb_readonly` receives SELECT on `insight`, not the raw `landing` schema.
- The award editor receives column-level UPDATE only for `share_usd`; it cannot update `economy_id` or `source_line`.
- The award editor is not granted direct INSERT on `proc.award_version`. The Part 8 audit trigger inserts the previous value.
- The reviewer can update only the review status, assigned reviewer and timestamp columns; the reviewer cannot change priority or contract association.
- `wb_data_manager` has broad DML, so assign it sparingly. It is not a substitute for a DBA/superuser.
- Default privileges affect objects created by the role that executes `ALTER DEFAULT PRIVILEGES`; if multiple owner roles create future objects, configure defaults for each owner.
- Revoking `PUBLIC` access can affect other applications sharing this database. Review existing consumers before applying this security baseline in a shared/production database.

## Transaction isolation concepts

- **READ COMMITTED:** default PostgreSQL isolation. Each statement sees a snapshot of data committed before that statement begins.
- **REPEATABLE READ:** all statements in a transaction see a stable snapshot; later commits by other transactions are not visible within that snapshot.
- **SERIALIZABLE:** PostgreSQL detects certain read/write dependency patterns that could cause non-serializable outcomes. A transaction can abort with SQLSTATE `40001`; applications should retry the whole transaction.

Run the commented two-session examples in `db/76_transaction_isolation_lab.sql` using a disposable test database or disposable test rows. Do not perform demonstration writes against the authoritative project dataset.

## Viva preparation

1. **What is RBAC?** Permissions are assigned to roles, and users inherit permissions through role membership.
2. **Why NOLOGIN roles?** They are permission groups, not accounts used to authenticate.
3. **What is least privilege?** Give each role only the minimum access needed for its task.
4. **USAGE vs SELECT?** USAGE permits access to objects by name within a schema; SELECT permits reading rows from a table or view.
5. **Why column-level UPDATE?** It limits which attributes a role can modify, reducing accidental or unauthorized changes.
6. **READ COMMITTED vs REPEATABLE READ?** READ COMMITTED refreshes the snapshot per statement; REPEATABLE READ retains one transaction snapshot.
7. **What does SERIALIZABLE add?** It prevents serialization anomalies by aborting transactions when necessary; the application must retry.

## Verification status

The archive and SQL file structure are checked during packaging. Live PostgreSQL execution is not claimed unless the scripts have been run against your own server. Run `make security` and `make security-test`; share any PostgreSQL error output for precise correction.
