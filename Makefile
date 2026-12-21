DB ?= wb_awards
CSV ?= raw/contract_awards_in_investment_project_financing_since_fy_2020_12-15-2026.csv

.PHONY: database profile clean schema validate-schema etl reconcile

database:
	python3 db/count_csv.py "$(CSV)"
	psql -X -v ON_ERROR_STOP=1 -d postgres -c "SELECT 1" >/dev/null
	psql -X -v ON_ERROR_STOP=1 -d postgres -c "DROP DATABASE IF EXISTS $(DB) WITH (FORCE);"
	psql -X -v ON_ERROR_STOP=1 -d postgres -c "CREATE DATABASE $(DB);"
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/00_setup.sql
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/10_landing.sql
	python3 db/load_csv.py "$(CSV)" --database "$(DB)"
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/20_profile.sql

profile:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/20_profile.sql

clean:
	psql -X -v ON_ERROR_STOP=1 -d postgres -c "DROP DATABASE IF EXISTS $(DB) WITH (FORCE);"

.PHONY: schema
schema:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/30_relational_schema.sql

validate-schema: schema
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/40_validate_schema.sql

# Stage 4: transform landing rows into normalized proc tables and reconcile counts/totals.
etl: validate-schema
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/50_etl_normalize.sql
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/51_reconcile_etl.sql

reconcile:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/51_reconcile_etl.sql

# Stage 5: apply documented cleaning rules and verify that no source rows/values were lost.
.PHONY: cleaning reconcile-cleaning
cleaning: etl
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/52_cleaning_rules.sql
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/53_reconcile_cleaning.sql

reconcile-cleaning:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/53_reconcile_cleaning.sql

# Stage 6: read-only advanced analytical query library. Does not rebuild data.
.PHONY: queries
queries:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/70_questions.sql


# Stage 7: read-optimised insight layer, fiscal-year partitions and benchmarks.
.PHONY: performance benchmark
performance:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/71_performance_engineering.sql

benchmark:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/72_performance_benchmarks.sql

# Stage 8: audit trigger, stored procedures and transaction/concurrency tests.
.PHONY: routines part8-test
routines:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/73_triggers_routines.sql

part8-test:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/74_part8_tests.sql


# Stage 9: least-privilege roles, security checks and transaction-isolation lab.
.PHONY: security security-test isolation-lab
security:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/75_security_roles.sql

security-test:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/77_security_tests.sql

isolation-lab:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/76_transaction_isolation_lab.sql


# Stage 10: logical backup, archive verification and isolated restore drill.
.PHONY: backup verify-backup restore-drill recovery-validate
backup:
	DB=$(DB) BACKUP_DIR=$${BACKUP_DIR:-backups} ./scripts/backup_database.sh

verify-backup:
	@test -n "$(DUMP)" || (echo "Usage: make verify-backup DUMP=backups/file.dump" >&2; exit 2)
	./scripts/verify_backup.sh "$(DUMP)"

restore-drill:
	@test -n "$(DUMP)" || (echo "Usage: make restore-drill DUMP=backups/file.dump TARGET_DB=wb_awards_restore_test" >&2; exit 2)
	TARGET_DB=$${TARGET_DB:-wb_awards_restore_test} ./scripts/restore_database.sh "$(DUMP)"

recovery-validate:
	psql -X -v ON_ERROR_STOP=1 -d $(DB) -f db/78_recovery_validation.sql
