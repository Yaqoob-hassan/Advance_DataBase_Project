# Part 10 — Backup, Recovery, Disaster Recovery and Final Integration

## 1. Objective

This stage adds an operational backup/recovery workflow for the `wb_awards` PostgreSQL database. It also provides a restore drill and post-restore validation. The scripts do not modify the normalized business data during backup. Restore always targets a new database and refuses to overwrite an existing database.

## 2. Files added

- `scripts/backup_database.sh` — creates a PostgreSQL custom-format database dump and a separate globals/roles export.
- `scripts/verify_backup.sh` — checks the checksum (when available) and reads the archive table of contents.
- `scripts/restore_database.sh` — restores a dump into a newly created database; existing targets are refused.
- `db/78_recovery_validation.sql` — read-only checks for the restored project.
- `docs/BACKUP_RECOVERY_FLOW.mmd`, `.dot`, `.png` — backup and restore workflow diagram.

## 3. Prerequisites

- PostgreSQL client utilities installed: `pg_dump`, `pg_dumpall`, `pg_restore`, `psql`, `createdb`.
- A PostgreSQL account with sufficient privileges to dump the project database and create a restore-test database.
- The project database should be in a consistent, accessible state.
- Ensure the destination has enough free disk space. Keep backups outside the project folder for real operational use.

## 4. Create a backup

From the project root:

```bash
DB=wb_awards BACKUP_DIR=backups ./scripts/backup_database.sh
```

The script produces:

- `wb_awards_<UTC timestamp>.dump` — custom-format dump of the database.
- `wb_awards_globals_<UTC timestamp>.sql` — cluster-level roles and global objects export.
- `<dump>.sha256` — SHA-256 checksums.

The custom dump includes database objects and data, but does not by itself include cluster-wide role definitions. Keep the globals export protected because it may reveal role names and privileged configuration. Do not commit real backups or secrets to a public Git repository.

## 5. Verify a backup

```bash
./scripts/verify_backup.sh backups/wb_awards_YYYYMMDDTHHMMSSZ.dump
```

A successful archive listing and checksum check are useful integrity checks, but they do not prove that the database can be fully restored. A restore drill is the stronger test.

## 6. Restore drill — do not overwrite production

Choose a new test database name:

```bash
TARGET_DB=wb_awards_restore_test ./scripts/restore_database.sh backups/wb_awards_YYYYMMDDTHHMMSSZ.dump
```

The script refuses to restore if that database name already exists. It does not drop an existing database. If a restore fails, the newly created target may be incomplete; inspect it before deciding whether to remove it.

Run the read-only validation:

```bash
psql -X -v ON_ERROR_STOP=1 -d wb_awards_restore_test -f db/78_recovery_validation.sql
```

Compare the row counts and `ctl.reconcile` results with the source database. Also run the existing reconciliation scripts as appropriate:

```bash
psql -X -v ON_ERROR_STOP=1 -d wb_awards_restore_test -f db/51_reconcile_etl.sql
psql -X -v ON_ERROR_STOP=1 -d wb_awards_restore_test -f db/53_reconcile_cleaning.sql
```

Some reconciliation scripts may update their control tables with fresh check timestamps/results; they are intended to validate the restored dataset, not to repair it.

## 7. Restore globals and roles

The globals file is separate from the database dump. Review it before applying it to another PostgreSQL cluster:

```bash
less backups/wb_awards_globals_YYYYMMDDTHHMMSSZ.sql
```

When required, a cluster administrator can restore global objects with:

```bash
psql -X -d postgres -f backups/wb_awards_globals_YYYYMMDDTHHMMSSZ.sql
```

Do not blindly apply a globals export to a shared or production cluster: it may create or alter roles and other cluster-wide objects. For an isolated recovery environment, apply only after review and with an appropriately privileged administrator.

## 8. Backup strategy and disaster recovery

A practical student-project policy (adjust to institutional requirements):

- Take a full logical backup before schema migrations, cleaning runs, or major ETL reloads.
- Take scheduled backups according to the acceptable data-loss window (Recovery Point Objective, RPO).
- Store at least one encrypted copy off the development machine.
- Restrict access to backup files; database dumps can contain all project data.
- Retain multiple dated backups and periodically remove expired copies under a documented retention policy.
- Perform restore drills and record the restore duration (Recovery Time Objective, RTO).
- Keep the PostgreSQL version, extension requirements, role/global exports, and restore instructions with the recovery documentation.

This project uses logical backups. It does not configure continuous archiving, WAL shipping, point-in-time recovery (PITR), streaming replication, or automated cloud backup. Those require additional infrastructure and operational configuration.

## 9. Important distinctions for viva

- **Backup:** a copy of data and database objects for recovery.
- **Recovery:** restoring a usable database from a backup.
- **RPO:** maximum acceptable amount of data loss measured in time.
- **RTO:** target time to restore service after an incident.
- **Logical backup:** exports SQL/database objects and data, portable across compatible PostgreSQL environments.
- **Physical backup:** copies PostgreSQL cluster files and generally requires compatible PostgreSQL setup and careful consistency procedures.
- **WAL:** Write-Ahead Log; records changes needed for crash recovery and, with archived WAL plus a base backup, PITR.
- **Restore drill:** a test restore into an isolated target, followed by validation.

## 10. Final project integration checklist

1. Confirm the raw CSV is the intended source file and record its checksum.
2. Run Parts 1–5 in order on the intended database.
3. Confirm ETL and cleaning reconciliation checks pass.
4. Run Part 6 analytical queries.
5. Run Part 7 performance engineering after ETL/cleaning changes.
6. Run Part 8 routines and transaction-safe tests.
7. Apply Part 9 roles as database owner/administrator, then test using separate login accounts in a controlled environment.
8. Create a Part 10 backup and verify it.
9. Restore to a new test database and compare row counts and reconciliation results.
10. Record PostgreSQL version, test date, backup filename, restore duration, and any warnings in the project report.

## 11. Data safety

- `make database` is destructive: it drops and recreates the configured database. Do not use it for routine testing or backup.
- `make cleaning` reruns ETL/cleaning and can replace normalized data. Back up first.
- `make backup` creates backup artifacts; it does not modify database rows.
- `make verify-backup` checks an archive; it does not restore it.
- `make restore-drill` creates a new database and refuses to overwrite an existing target.

## 12. Limitations and verification

The scripts were statically reviewed and shell syntax-checked in the packaging environment. A live PostgreSQL backup/restore could not be executed here because PostgreSQL client/server access was unavailable. Run the workflow in your PostgreSQL environment and retain the restore validation output as evidence for your report.
