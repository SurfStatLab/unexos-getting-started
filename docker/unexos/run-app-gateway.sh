#!/usr/bin/env bash
#
# run-app-gateway — launch inflow-app-gateway (supervisord program, prio 340).
#
# Co-located in the unexos appliance container; the panel reaches it same-origin
# via nginx at /app-gateway (prefix stripped before this process). Docs,
# playground, healthz, and /a/{slug}/ must be opened as /app-gateway/... on the
# panel origin — bare /playground hits the Vue SPA. FloMorphic wiring matches
# unexos-api (inflow_net).
set -euo pipefail

DATA_DIR=/var/lib/superset/app-gateway
mkdir -p "$DATA_DIR"

export LISTEN_ADDR=":${APP_GATEWAY_PORT:-8095}"
export DATABASE_PATH="${APP_GATEWAY_DATABASE_PATH:-$DATA_DIR/apps.db}"
export CORS_ORIGINS="${APP_GATEWAY_CORS_ORIGINS:-*}"

export FLOMORPHIC_URL="${FLOMORPHIC_URL:-}"
export FLOMORPHIC_JWT_SECRET="${FLOMORPHIC_JWT_SECRET:-}"
export FLOMORPHIC_HOOK_ALLOW_IP="${FLOMORPHIC_HOOK_ALLOW_IP:-127.0.0.1,::1}"
export HTTP_TIMEOUT_SEC="${APP_GATEWAY_HTTP_TIMEOUT_SEC:-20}"

echo "[app-gateway] starting on ${LISTEN_ADDR} (db=${DATABASE_PATH}, flomorphic=${FLOMORPHIC_URL:-<unset>})"
exec /opt/unexos/inflow-app-gateway