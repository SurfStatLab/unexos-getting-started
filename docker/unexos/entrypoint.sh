#!/usr/bin/env bash
#
# unexos entrypoint (PID 1 for the product image).
#
# Thin wrapper over the base image's entrypoint: it only resets the unexos boot
# gate, then hands off to the base entrypoint, which prepares Postgres + TLS and
# execs supervisord. supervisord then starts the base programs AND the unexos
# programs (unexos-db + unexos-api) it picked up from /etc/supervisor/conf.d.
set -euo pipefail

RUN_DIR=/run/unexos
mkdir -p "$RUN_DIR"
# Fresh boot: force the unexos DB gate closed so unexos-api waits for it.
rm -f "$RUN_DIR/db.done"

exec /opt/superset/entrypoint.sh
