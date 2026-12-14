#!/bin/sh
# Backend entrypoint: applies migrations (and optional seed) before starting the server.
set -e

if [ "${RUN_MIGRATIONS:-true}" = "true" ]; then
    echo "[entrypoint] Applying database migrations..."
    python src/manage.py migrate --noinput
fi

if [ "${SEED_DATABASE:-false}" = "true" ]; then
    echo "[entrypoint] Seeding demo data..."
    python src/manage.py seed
fi

echo "[entrypoint] Starting: $*"
exec "$@"
