#!/usr/bin/env bash
#
# unexos-db — one-shot (run once per boot by supervisord, priority 150).
#
# The unexos backend keeps its own state (native charts, dashboards, settings,
# governance/analytics tables) in a `unexos` database next to Superset's `superset`
# database in the same internal Postgres. The backend CREATEs its tables on boot,
# but it cannot create its own role/database — so do that here first.
#
# Internal Postgres only. When an external/shared Postgres is configured
# (PG_INTERNAL=false, set by the base entrypoint) the role + database are expected
# to already exist (the deploy init SQL creates them), so this is a no-op gate.
set -uo pipefail

RUN_DIR=/run/unexos
mkdir -p "$RUN_DIR"

DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-5432}"
UNEXOS_DB_USER="${UNEXOS_DB_USER:-unexos}"
UNEXOS_DB_PASS="${UNEXOS_DB_PASS:-unexos}"
UNEXOS_DB_NAME="${UNEXOS_DB_NAME:-unexos}"

log() { echo "[unexos-db] $*"; }

log "waiting for Postgres at ${DB_HOST}:${DB_PORT}..."
until pg_isready -q -h "$DB_HOST" -p "$DB_PORT"; do sleep 2; done

if [ "${PG_INTERNAL:-true}" = "true" ]; then
    if ! su postgres -c "psql -tAc \"SELECT 1 FROM pg_roles WHERE rolname='${UNEXOS_DB_USER}'\"" | grep -q 1; then
        log "creating role ${UNEXOS_DB_USER}"
        su postgres -c "psql -c \"CREATE ROLE \\\"${UNEXOS_DB_USER}\\\" LOGIN PASSWORD '${UNEXOS_DB_PASS}'\""
    else
        # Keep the password in sync with the env in case it changed between boots.
        su postgres -c "psql -c \"ALTER ROLE \\\"${UNEXOS_DB_USER}\\\" LOGIN PASSWORD '${UNEXOS_DB_PASS}'\"" || true
    fi
    if ! su postgres -c "psql -tAc \"SELECT 1 FROM pg_database WHERE datname='${UNEXOS_DB_NAME}'\"" | grep -q 1; then
        log "creating database ${UNEXOS_DB_NAME}"
        su postgres -c "createdb -O '${UNEXOS_DB_USER}' '${UNEXOS_DB_NAME}'"
    fi
else
    log "external Postgres — expecting database '${UNEXOS_DB_NAME}' + role '${UNEXOS_DB_USER}' to already exist"
fi

touch "$RUN_DIR/db.done"
log "done — unexos database ready"
