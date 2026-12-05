#!/bin/sh
set -eu

# Sync baked static files into the shared volume on startup (read_only rootfs safe)
if [ -d /app/static_built ] && [ -d /app/static ] && [ -w /app/static ]; then
  cp -a /app/static_built/. /app/static/
fi

# Run migrations only for the web container (Daphne), avoiding races with Celery
case "${1:-}" in
  daphne*|*/daphne)
    mkdir -p /data/db
    python manage.py migrate --noinput
    ;;
esac

exec "$@"
