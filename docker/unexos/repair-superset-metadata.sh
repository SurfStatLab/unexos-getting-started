#!/usr/bin/env bash
# Back-compat wrapper — repair lives in the base image.
set -euo pipefail
exec /opt/superset/repair-encrypted-database-metadata.sh