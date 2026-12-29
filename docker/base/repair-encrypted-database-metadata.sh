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

psql_cmd() {
  if [ "${PG_INTERNAL:-true}" = "true" ]; then
    su postgres -c "psql -v ON_ERROR_STOP=1 -d '${DB_NAME}' $*"
  else
    PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 "$@"
  fi
}

db_exists() {
  if [ "${PG_INTERNAL:-true}" = "true" ]; then
    su postgres -c "psql -tAc \"SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'\"" | grep -q 1
  else
    PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d postgres -tAc \
      "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | grep -q 1
  fi
}

if ! db_exists; then
  log "metadata database ${DB_NAME} not found — nothing to do"
  exit 0
fi

conn_count="$(psql_cmd -tAc 'SELECT COUNT(*) FROM dbs' | tr -d '[:space:]')"
if [ "${conn_count:-0}" = "0" ]; then
  log "no database connections registered — nothing to clear"
  exit 0
fi

log "clearing ${conn_count} Superset database connection(s) and dataset registrations (Superset charts/dashboards are kept)"
psql_cmd <<'SQL'
DELETE FROM rls_filter_tables WHERE table_id IN (SELECT id FROM tables);
DELETE FROM sql_metrics WHERE table_id IN (SELECT id FROM tables);
DELETE FROM table_columns WHERE table_id IN (SELECT id FROM tables);
DELETE FROM sqlatable_user WHERE table_id IN (SELECT id FROM tables);
UPDATE slices SET table_id = NULL WHERE table_id IS NOT NULL;
DELETE FROM tables;
DELETE FROM dbs;
SQL

log "done — the product API will re-provision database connections on start"