#!/usr/bin/env bash
#
# Clear Superset metadata for analytics database connections and datasets when
# sqlalchemy_uri / password were encrypted with a different SUPERSET_SECRET_KEY
# than the one in the environment (common after reusing a compose volume with a
# new .env). Chart builder 502 and "Invalid decryption key" in logs are the usual
# symptoms. Idempotent when there is nothing to clear.
#
# Used from bootstrap (before gunicorn) and manually:
#   docker exec <container> /opt/superset/repair-encrypted-database-metadata.sh
set -euo pipefail

DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-5432}"
DB_NAME="${DB_NAME:-superset}"
DB_USER="${DB_USER:-superset}"
DB_PASS="${DB_PASS:-superset}"

log() { echo "[repair-encrypted-database-metadata] $*"; }

# Prefer runuser so psql flags (e.g. -tAc) are not parsed as su options.
# Do not splice SQL into a double-quoted su -c string — COUNT(*) breaks that path.
psql_meta() {
  if [ "${PG_INTERNAL:-true}" = "true" ]; then
    if command -v runuser >/dev/null 2>&1; then
      runuser -u postgres -- psql -v ON_ERROR_STOP=1 -d "$DB_NAME" "$@"
    else
      # Fallback: single -c string only (no raw "$@").
      local args=()
      local a
      for a in "$@"; do
        args+=("$(printf '%q' "$a")")
      done
      su postgres -s /bin/bash -c "psql -v ON_ERROR_STOP=1 -d $(printf '%q' "$DB_NAME") ${args[*]}"
    fi
  else
    PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" \
      -d "${DB_NAME}" -v ON_ERROR_STOP=1 "$@"
  fi
}

db_exists() {
  if [ "${PG_INTERNAL:-true}" = "true" ]; then
    if command -v runuser >/dev/null 2>&1; then
      runuser -u postgres -- psql -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | grep -q 1
    else
      su postgres -c "psql -tAc \"SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'\"" | grep -q 1
    fi
  else
    PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d postgres -tAc \
      "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | grep -q 1
  fi
}

if ! db_exists; then
  log "metadata database ${DB_NAME} not found — nothing to do"
  exit 0
fi

conn_count="$(psql_meta -tAc "SELECT COUNT(*) FROM dbs" | tr -d '[:space:]')"
if [ "${conn_count:-0}" = "0" ]; then
  log "no database connections registered — nothing to clear"
  exit 0
fi

log "clearing ${conn_count} Superset database connection(s) and dataset registrations (Superset charts/dashboards are kept)"
psql_meta <<'SQL'
DELETE FROM rls_filter_tables WHERE table_id IN (SELECT id FROM tables);
DELETE FROM sql_metrics WHERE table_id IN (SELECT id FROM tables);
DELETE FROM table_columns WHERE table_id IN (SELECT id FROM tables);
DELETE FROM sqlatable_user WHERE table_id IN (SELECT id FROM tables);
UPDATE slices SET table_id = NULL WHERE table_id IS NOT NULL;
DELETE FROM tables;
DELETE FROM dbs;
SQL

log "done — the product API will re-provision database connections on start"