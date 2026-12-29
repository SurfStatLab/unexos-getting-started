#!/usr/bin/env bash
#
# Reset Superset's encrypted database connection metadata when SUPERSET_SECRET_KEY
# was changed but the persistent volume was kept. Symptom: chart builder 502,
# docker logs show "Invalid decryption key" on superset provisioning.
#
# Safe to run inside the unexos container (supervisord keeps running). After
# this, re-save Superset settings in the panel or restart unexos-api so provisioning
# recreates the Unexos connection and datasets.
set -euo pipefail

DB_NAME="${DB_NAME:-superset}"

log() { echo "[repair-superset-metadata] $*"; }

if ! su postgres -c "psql -tAc \"SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'\"" | grep -q 1; then
  log "metadata database ${DB_NAME} not found — nothing to do"
  exit 0
fi

log "clearing Superset database connections and dataset registrations (charts/dashboards in Superset are kept)"
su postgres -c "psql -v ON_ERROR_STOP=1 -d '${DB_NAME}'" <<'SQL'
DELETE FROM rls_filter_tables WHERE table_id IN (SELECT id FROM tables);
DELETE FROM sql_metrics WHERE table_id IN (SELECT id FROM tables);
DELETE FROM table_columns WHERE table_id IN (SELECT id FROM tables);
DELETE FROM sqlatable_user WHERE table_id IN (SELECT id FROM tables);
UPDATE slices SET table_id = NULL WHERE table_id IS NOT NULL;
DELETE FROM tables;
DELETE FROM dbs;
SQL

log "done — restart unexos-api or open Settings → Superset → Save to re-provision"