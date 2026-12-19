#!/usr/bin/env bash
#
# run-unexos — launch the unexos-api Go backend (supervisord program, prio 350).
#
# Waits for the two things the API needs before it can come up cleanly:
#   1. /run/unexos/db.done       — the `unexos` role + database exist
#   2. /run/superset/bootstrap.done — Superset metadata is migrated + the admin
#      user exists, so the API's on-boot "provision Superset" step can log in and
#      register this Postgres as a Superset database connection.
#
# Then it derives the API's environment from the container's env — the pieces that
# describe how to reach the in-container Superset and Postgres, plus the FloMorphic
# credential the installer wired in — and execs the binary.
set -euo pipefail

echo "[unexos-api] waiting for the unexos database..."
until [ -f /run/unexos/db.done ]; do sleep 2; done
echo "[unexos-api] waiting for the Superset bootstrap gate..."
until [ -f /run/superset/bootstrap.done ]; do sleep 2; done

# Everything below lives in ONE container, so the API reaches Postgres and
# Superset over loopback. Values the operator may set (secrets, FloMorphic wiring,
# the Superset admin) are read from the container env with sensible defaults.
UNEXOS_DB_USER="${UNEXOS_DB_USER:-unexos}"
UNEXOS_DB_PASS="${UNEXOS_DB_PASS:-unexos}"
UNEXOS_DB_NAME="${UNEXOS_DB_NAME:-unexos}"

export PORT="${UNEXOS_API_PORT:-8091}"
export DATABASE_URL="postgres://${UNEXOS_DB_USER}:${UNEXOS_DB_PASS}@127.0.0.1:5432/${UNEXOS_DB_NAME}?sslmode=disable"
export APP_SECRET_KEY="${UNEXOS_APP_SECRET:-dev-insecure-change-me}"
# The panel is same-origin (served by the same nginx as /api), so the browser
# makes no cross-origin request and CORS plays no part in the default setup. It
# matters only when the panel is served from somewhere else (a dev front, or a
# proxy on another host) — then an operator names that origin.
#
# "*" is not a usable value here: the session is an HttpOnly cookie, so the API
# sends Access-Control-Allow-Credentials, which the CORS spec forbids combining
# with a wildcard, and unexos-api refuses it at boot. A leftover "*" is dropped
# with a warning rather than crash-looping the appliance over a setting that the
# default single-origin deployment never uses.
if [ "${UNEXOS_CORS_ORIGINS:-}" = "*" ]; then
  echo "[unexos-api] ignoring UNEXOS_CORS_ORIGINS=*: a cookie session cannot use a wildcard origin, and the panel is same-origin anyway. To allow a cross-origin front, name its origin instead."
  UNEXOS_CORS_ORIGINS=""
fi
if [ -n "${UNEXOS_CORS_ORIGINS:-}" ]; then
  export CORS_ORIGINS="$UNEXOS_CORS_ORIGINS"
fi

# Built-in Superset, reached in-container over loopback. The admin here is the
# very same admin the base bootstrap created, so the backend self-configures the
# Superset connection with no one typing credentials in Settings.
export SUPERSET_URL="http://127.0.0.1:8088"
export SUPERSET_ADMIN_USER="${ADMIN_USER:-admin}"
export SUPERSET_ADMIN_PASS="${ADMIN_PASS:-admin}"

# Superset registers THIS Postgres as an analytics connection. Superset reaches it
# over the same loopback, as the unexos role.
export SUPERSET_DB_HOST="127.0.0.1"
export SUPERSET_DB_PORT="5432"
export SUPERSET_DB_DATABASE="${UNEXOS_DB_NAME}"
export SUPERSET_DB_USER="${UNEXOS_DB_USER}"
export SUPERSET_DB_PASSWORD="${UNEXOS_DB_PASS}"
export SUPERSET_DB_SSLMODE="disable"

# FloMorphic access — Unexos runs as a FloMorphic plugin. The installer captures
# these from the FloMorphic instance (its API URL + shared API_JWT_SECRET) and
# passes them through as container env. Left empty, the "Connect FloMorphic"
# action is simply unavailable until set.
export FLOMORPHIC_URL="${FLOMORPHIC_URL:-}"
export FLOMORPHIC_JWT_SECRET="${FLOMORPHIC_JWT_SECRET:-}"
export FLOMORPHIC_PANEL_URL="${FLOMORPHIC_PANEL_URL:-}"
export INFRA_HOST="${INFRA_HOST:-}"

export SUPERSET_DB_NAME="${SUPERSET_DB_NAME:-Unexos}"

if [ -n "${ARANGO_URL:-}" ]; then
  export ARANGO_URL ARANGO_DB="${ARANGO_DB:-unexos}" ARANGO_USER="${ARANGO_USER:-root}"
  export ARANGO_PASSWORD="${ARANGO_PASSWORD:-}"
fi

echo "[unexos-api] starting on :${PORT} (db=${UNEXOS_DB_NAME}, superset=loopback:8088, arango=${ARANGO_URL:-<unset>}, flomorphic=${FLOMORPHIC_URL:-<unset>})"
exec /opt/unexos/unexos-api
