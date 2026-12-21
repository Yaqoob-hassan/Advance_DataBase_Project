#!/usr/bin/env bash
# Create a PostgreSQL custom-format backup plus a globals/roles export.
# Usage: DB=wb_awards BACKUP_DIR=backups ./scripts/backup_database.sh
set -Eeuo pipefail

DB_NAME="${DB:-wb_awards}"
BACKUP_DIR="${BACKUP_DIR:-backups}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$BACKUP_DIR"
command -v pg_dump >/dev/null || { echo "ERROR: pg_dump not found in PATH" >&2; exit 1; }
command -v pg_dumpall >/dev/null || { echo "ERROR: pg_dumpall not found in PATH" >&2; exit 1; }
command -v pg_restore >/dev/null || { echo "ERROR: pg_restore not found in PATH" >&2; exit 1; }

DB_FILE="$BACKUP_DIR/${DB_NAME}_${STAMP}.dump"
GLOBALS_FILE="$BACKUP_DIR/${DB_NAME}_globals_${STAMP}.sql"
TEMP_FILE="${DB_FILE}.partial"
trap 'rm -f "$TEMP_FILE"' EXIT

pg_dump -X --format=custom --verbose --file="$TEMP_FILE" --dbname="$DB_NAME"
mv "$TEMP_FILE" "$DB_FILE"
pg_dumpall --globals-only --file="$GLOBALS_FILE"
pg_restore --list "$DB_FILE" >/dev/null
(cd "$BACKUP_DIR" && sha256sum "$(basename "$DB_FILE")" "$(basename "$GLOBALS_FILE")" > "$(basename "$DB_FILE").sha256")

echo "Backup completed."
echo "Database: $DB_NAME"
echo "Dump: $DB_FILE"
echo "Globals: $GLOBALS_FILE"
echo "Checksums: ${DB_FILE}.sha256"
echo "Store a copy outside this machine; a local backup is not disaster recovery."
