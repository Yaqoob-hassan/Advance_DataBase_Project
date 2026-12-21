#!/usr/bin/env bash
# Restore a custom-format dump to a NEW database. Existing targets are refused.
# Usage: TARGET_DB=wb_awards_restore ./scripts/restore_database.sh backups/file.dump
set -Eeuo pipefail
DUMP_FILE="${1:?Usage: $0 path/to/database.dump}"
TARGET_DB="${TARGET_DB:-wb_awards_restore}"
[[ -f "$DUMP_FILE" ]] || { echo "ERROR: dump file not found: $DUMP_FILE" >&2; exit 1; }
command -v createdb >/dev/null || { echo "ERROR: createdb not found in PATH" >&2; exit 1; }
command -v dropdb >/dev/null || { echo "ERROR: dropdb not found in PATH" >&2; exit 1; }
command -v pg_restore >/dev/null || { echo "ERROR: pg_restore not found in PATH" >&2; exit 1; }

EXISTS="$(psql -X -A -t -d postgres -v target="$TARGET_DB" -c "SELECT 1 FROM pg_database WHERE datname = :'target'")"
if [[ "$EXISTS" == "1" ]]; then
  echo "ERROR: target database '$TARGET_DB' already exists. Choose a new TARGET_DB; this script never overwrites it." >&2
  exit 1
fi
createdb "$TARGET_DB"
if ! pg_restore --exit-on-error --verbose --dbname="$TARGET_DB" "$DUMP_FILE"; then
  echo "ERROR: restore failed. The newly created target '$TARGET_DB' may be incomplete; inspect it before removing it." >&2
  exit 1
fi
echo "Restore completed into new database: $TARGET_DB"
echo "Run the validation queries in README_STAGE10.md before switching applications."
