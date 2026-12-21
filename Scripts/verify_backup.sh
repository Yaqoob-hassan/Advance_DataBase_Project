#!/usr/bin/env bash
# Verify checksum and read the PostgreSQL archive table of contents.
# Usage: ./scripts/verify_backup.sh backups/wb_awards_YYYYMMDDTHHMMSSZ.dump
set -Eeuo pipefail
DUMP_FILE="${1:?Usage: $0 path/to/database.dump}"
[[ -f "$DUMP_FILE" ]] || { echo "ERROR: backup file not found: $DUMP_FILE" >&2; exit 1; }
command -v pg_restore >/dev/null || { echo "ERROR: pg_restore not found in PATH" >&2; exit 1; }
if [[ -f "${DUMP_FILE}.sha256" ]]; then
  (cd "$(dirname "$DUMP_FILE")" && sha256sum --check "$(basename "$DUMP_FILE").sha256")
else
  echo "WARNING: checksum file not found; archive structure will still be checked." >&2
fi
pg_restore --list "$DUMP_FILE" >/dev/null
echo "Backup archive is readable. This does not prove a full restore will succeed."
