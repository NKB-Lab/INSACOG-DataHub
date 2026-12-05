#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

PORTALS_D_DIR="${1:-${PORTALS_D_DIR:-/etc/nginx/portals.d}}"
MAINTENANCE_DIR="${2:-${MAINTENANCE_DIR:-/var/www/maintenance}}"

ENV_FILE="${PROJECT_DIR}/.env"
if [[ -f "${ENV_FILE}" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "${ENV_FILE}"
  set +a
fi

HTTP_PORT="${HTTP_PORT:-8003}"
if [[ ! "${HTTP_PORT}" =~ ^[0-9]+$ ]]; then
  echo "ERROR: HTTP_PORT must be numeric (got '${HTTP_PORT}')" >&2
  exit 1
fi
export HTTP_PORT

SNIPPET_SRC="${PROJECT_DIR}/docker/nginx/host-nginx-snippet.conf"
MAINT_SRC="${PROJECT_DIR}/docker/nginx/maintenance.html"

CONF_DST="${PORTALS_D_DIR}/insacog-datahub.conf"
MAINT_DST="${MAINTENANCE_DIR}/insacog-datahub.html"

mkdir -p "${PORTALS_D_DIR}" "${MAINTENANCE_DIR}"

# Never leave symlinks or hard links at target paths
rm -f "${CONF_DST}" "${MAINT_DST}"

envsubst '${HTTP_PORT}' < "${SNIPPET_SRC}" > "${CONF_DST}"
cp "${MAINT_SRC}" "${MAINT_DST}"
chmod 0644 "${CONF_DST}" "${MAINT_DST}"

echo "Synced host Nginx snippet -> ${CONF_DST} (HTTP_PORT=${HTTP_PORT})"
echo "Synced maintenance page   -> ${MAINT_DST}"
