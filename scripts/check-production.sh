#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_DIR}"

FAILURES=0

pass() { printf '  [PASS] %s\n' "$1"; }
warn() { printf '  [WARN] %s\n' "$1"; }
fail() { printf '  [FAIL] %s\n' "$1"; FAILURES=$((FAILURES + 1)); }

echo "=== INSACOG DataHub Production Readiness Check ==="

# 1. .env checks
if [[ ! -f .env ]]; then
  fail ".env file is missing (copy .env.example to .env and set secrets)"
else
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
  pass ".env file present"

  if [[ -z "${SECRET_KEY:-}" || "${SECRET_KEY}" == *"CHANGE_ME"* ]]; then
    fail "SECRET_KEY is missing or still a placeholder"
  else
    pass "SECRET_KEY is configured"
  fi

  if [[ "${DEBUG:-False}" =~ ^([Tt]rue|1|yes)$ ]]; then
    fail "DEBUG is enabled (${DEBUG}); must be False in production"
  else
    pass "DEBUG is disabled (${DEBUG:-False})"
  fi

  if [[ "${ANUBIS_ED25519_PRIVATE_KEY_HEX:-}" =~ ^[0-9a-fA-F]{64}$ ]]; then
    pass "ANUBIS_ED25519_PRIVATE_KEY_HEX is valid 64-char hex"
  else
    fail "ANUBIS_ED25519_PRIVATE_KEY_HEX must be 64 hex characters"
  fi

  for flag in ANUBIS_COOKIE_SECURE ANUBIS_COOKIE_PARTITIONED COOKIE_SECURE; do
    val="${!flag:-}"
    if [[ "${val}" == "true" ]]; then
      pass "${flag}=true"
    else
      fail "${flag} should be 'true' for HTTPS production (got '${val}')"
    fi
  done
fi

HTTP_PORT="${HTTP_PORT:-8003}"
echo "Active HTTP_PORT: ${HTTP_PORT}"
echo "Reminder: run './scripts/sync-host-nginx.sh' (or 'pixi run infra-sync-portals') after changing HTTP_PORT."

# 2. Directory & file permissions check (never 777 / 666)
for dir in data data/nginx-cache data/nginx-logs data/db data/media; do
  if [[ -d "${dir}" ]]; then
    perms="$(stat -c '%a' "${dir}")"
    if [[ "${perms}" == "777" || $(( 8#${perms} & 2 )) -ne 0 ]]; then
      fail "Directory ${dir} has world-writable permissions (${perms}); expected 0755"
    else
      pass "Directory ${dir} permissions ok (${perms})"
    fi
  else
    fail "Required directory ${dir} does not exist"
  fi
done

if [[ -d .projectmem ]]; then
  pm_perms="$(stat -c '%a' .projectmem)"
  if [[ "${pm_perms}" != "755" ]]; then
    fail ".projectmem directory permissions are ${pm_perms} (expected 755)"
  else
    pass ".projectmem directory permissions ok (755)"
  fi
  bad_pm_files="$(find .projectmem -maxdepth 1 -type f ! -perm 0644 -printf '%f:%m ')"
  if [[ -n "${bad_pm_files}" ]]; then
    fail ".projectmem files must be 0644 (found: ${bad_pm_files})"
  else
    pass ".projectmem file permissions ok (0644)"
  fi
else
  warn ".projectmem directory not initialized yet"
fi

# 3. Docker Compose validation
if docker compose config -q >/dev/null 2>&1; then
  pass "docker compose config -q valid"
else
  fail "docker compose config -q failed"
fi

# 4. Container state & endpoint probes
RUNNING_COUNT="$(docker compose ps --status running -q 2>/dev/null | wc -l | tr -d ' ')"
if [[ "${RUNNING_COUNT}" -ge 6 ]]; then
  pass "All ${RUNNING_COUNT} services are running"
else
  fail "Expected at least 6 running services, found ${RUNNING_COUNT}"
fi

probe_code() {
  local path="$1"
  local expected="$2"
  local code
  code="$(curl -s -o /dev/null -w '%{http_code}' -H "X-Real-IP: 127.0.0.1" "http://127.0.0.1:${HTTP_PORT}${path}" || echo "000")"
  if [[ "${code}" == "${expected}" ]]; then
    pass "GET ${path} -> HTTP ${code}"
  else
    fail "GET ${path} -> HTTP ${code} (expected ${expected})"
  fi
}

probe_code "/insacog/health" "200"
probe_code "/insacog/api/health/" "200"
probe_code "/insacog/api/health/redis/" "200"
probe_code "/insacog/api/health/celery/" "200"
probe_code "/insacog/wsa/backend/" "403"
probe_code "/insacog/media/database/db.sqlite3" "403"

echo "=== Summary: ${FAILURES} failure(s) ==="
exit "${FAILURES}"
