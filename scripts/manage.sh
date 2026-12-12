#!/usr/bin/env bash
set -euo pipefail

# INSACOG DataHub container lifecycle helper.
# Auto-detects Docker, Podman, or podman-docker, enables podman.socket when
# needed, resolves APP_UID/APP_GID, and applies docker-compose.podman.yml
# automatically on rootless Podman.
#
# Usage:
#   ./scripts/manage.sh up [--dev] [--build] [--force-recreate]
#   ./scripts/manage.sh down [--dev]
#   ./scripts/manage.sh restart [--dev]
#   ./scripts/manage.sh status [--dev]
#   ./scripts/manage.sh logs [--dev] [service]
#   ./scripts/manage.sh validate [--dev]
#   ./scripts/manage.sh sync [PORTALS_D_DIR] [MAINTENANCE_DIR]
#   ./scripts/manage.sh check

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE_BASE="$ROOT_DIR/docker-compose.yml"
COMPOSE_DEV="$ROOT_DIR/docker-compose.dev.yml"
COMPOSE_PODMAN="$ROOT_DIR/docker-compose.podman.yml"
ENV_FILE="$ROOT_DIR/.env"
ENV_EXAMPLE="$ROOT_DIR/.env.example"

RUNTIME=""
CONTAINER_CLI=""
IS_ROOTLESS_PODMAN=false
DEV_MODE=false
COMPOSE_CMD=()
COMPOSE_ARGS=()
REMAINING_ARGS=()

read_env_var() {
  local key="$1"
  local file="$2"
  [[ -f "$file" ]] || return 0
  awk -F= -v k="$key" '
    $0 ~ "^[[:space:]]*" k "=" {
      sub("^[[:space:]]*" k "=", "", $0)
      gsub(/^[[:space:]]*"?|"?[[:space:]]*$/, "", $0)
      val = $0
    }
    END { print val }
  ' "$file"
}

detect_runtime() {
  local env_src="$ENV_FILE"
  [[ -f "$env_src" ]] || env_src="$ENV_EXAMPLE"
  local forced="${CONTAINER_RUNTIME:-$(read_env_var CONTAINER_RUNTIME "$env_src")}"

  if [[ "$forced" == "podman" ]]; then
    if ! command -v podman >/dev/null 2>&1; then
      echo "Error: CONTAINER_RUNTIME=podman set, but 'podman' was not found in PATH." >&2
      exit 1
    fi
    RUNTIME="podman"
    CONTAINER_CLI="podman"
  elif [[ "$forced" == "docker" ]]; then
    if ! command -v docker >/dev/null 2>&1; then
      echo "Error: CONTAINER_RUNTIME=docker set, but 'docker' was not found in PATH." >&2
      exit 1
    fi
    RUNTIME="docker"
    CONTAINER_CLI="docker"
  elif [[ "${DOCKER_HOST:-}" == *podman* ]] && command -v podman >/dev/null 2>&1; then
    RUNTIME="podman"
    CONTAINER_CLI="podman"
  elif command -v docker >/dev/null 2>&1; then
    if docker --version 2>&1 | grep -qi "podman"; then
      RUNTIME="podman"
      CONTAINER_CLI="$(command -v podman >/dev/null 2>&1 && echo podman || echo docker)"
    elif command -v podman >/dev/null 2>&1 && [[ ! -S /var/run/docker.sock ]]; then
      RUNTIME="podman"
      CONTAINER_CLI="podman"
    elif docker info 2>&1 | grep -qi "podman"; then
      RUNTIME="podman"
      CONTAINER_CLI="$(command -v podman >/dev/null 2>&1 && echo podman || echo docker)"
    else
      RUNTIME="docker"
      CONTAINER_CLI="docker"
    fi
  elif command -v podman >/dev/null 2>&1; then
    RUNTIME="podman"
    CONTAINER_CLI="podman"
  else
    echo "Error: neither 'docker' nor 'podman' was found in PATH." >&2
    exit 1
  fi

  if [[ "$RUNTIME" == "podman" && "$(id -u)" -ne 0 ]]; then
    IS_ROOTLESS_PODMAN=true
  else
    IS_ROOTLESS_PODMAN=false
  fi
}

ensure_podman_socket() {
  local sock
  if [[ "$IS_ROOTLESS_PODMAN" == true ]]; then
    sock="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/podman/podman.sock"
    if [[ ! -S "$sock" ]] && command -v systemctl >/dev/null 2>&1; then
      echo "Enabling rootless Podman socket (podman.socket)..."
      systemctl --user enable --now podman.socket >/dev/null 2>&1 || true
    fi
  else
    sock="/run/podman/podman.sock"
    if [[ ! -S "$sock" ]] && command -v systemctl >/dev/null 2>&1; then
      echo "Enabling system Podman socket (podman.socket)..."
      systemctl enable --now podman.socket >/dev/null 2>&1 || true
    fi
  fi

  if [[ ! -S "$sock" ]]; then
    echo "Error: Podman socket not found at $sock." >&2
    if [[ "$IS_ROOTLESS_PODMAN" == true ]]; then
      echo "Run: systemctl --user enable --now podman.socket" >&2
    else
      echo "Run: sudo systemctl enable --now podman.socket" >&2
    fi
    exit 1
  fi

  export DOCKER_HOST="unix://${sock}"
}

find_docker_compose_v2() {
  local candidate
  for candidate in \
    /usr/libexec/docker/cli-plugins/docker-compose \
    /usr/local/lib/docker/cli-plugins/docker-compose \
    /usr/lib/docker/cli-plugins/docker-compose \
    "$(command -v docker-compose 2>/dev/null || true)"; do
    [[ -n "$candidate" && -x "$candidate" ]] || continue
    if "$candidate" version 2>&1 | grep -qiE "Docker Compose version v?2\."; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

detect_compose() {
  if [[ "$RUNTIME" == "docker" ]]; then
    if docker compose version >/dev/null 2>&1; then
      COMPOSE_CMD=(docker compose)
      return 0
    fi
    local dc_v2
    if dc_v2="$(find_docker_compose_v2)"; then
      COMPOSE_CMD=("$dc_v2")
      return 0
    fi
    echo "Error: Docker Compose v2 is required." >&2
    exit 1
  fi

  local dc_v2
  if dc_v2="$(find_docker_compose_v2)"; then
    ensure_podman_socket
    COMPOSE_CMD=("$dc_v2")
    return 0
  fi

  if podman compose version 2>&1 | grep -qiE "Docker Compose version v?2\."; then
    ensure_podman_socket
    COMPOSE_CMD=(podman compose)
    return 0
  fi

  echo "Error: Docker Compose v2 is required when running on Podman." >&2
  echo "Install it with: sudo apt update && sudo apt install -y docker-compose-v2" >&2
  exit 1
}

init_compose_args() {
  local env_src="$ENV_FILE"
  [[ -f "$env_src" ]] || env_src="$ENV_EXAMPLE"

  COMPOSE_ARGS=(--env-file "$env_src" -f "$COMPOSE_BASE")
  if [[ "$DEV_MODE" == true && -f "$COMPOSE_DEV" ]]; then
    COMPOSE_ARGS+=(-f "$COMPOSE_DEV")
  fi
  if [[ "$IS_ROOTLESS_PODMAN" == true && -f "$COMPOSE_PODMAN" ]]; then
    COMPOSE_ARGS+=(-f "$COMPOSE_PODMAN")
  fi

  local uid gid
  uid="${APP_UID:-$(read_env_var APP_UID "$env_src")}"
  gid="${APP_GID:-$(read_env_var APP_GID "$env_src")}"
  if [[ -z "$uid" || "$uid" == "0" ]]; then
    uid="$(id -u)"
  fi
  if [[ -z "$gid" || "$gid" == "0" ]]; then
    gid="$(id -g)"
  fi
  export APP_UID="$uid"
  export APP_GID="$gid"
}

run_compose() {
  "${COMPOSE_CMD[@]}" "${COMPOSE_ARGS[@]}" "$@"
}

ensure_dirs() {
  mkdir -p \
    "$ROOT_DIR/data/db" \
    "$ROOT_DIR/data/media" \
    "$ROOT_DIR/data/nginx-cache" \
    "$ROOT_DIR/data/nginx-logs"
  chmod 755 \
    "$ROOT_DIR/data" \
    "$ROOT_DIR/data/db" \
    "$ROOT_DIR/data/media" \
    "$ROOT_DIR/data/nginx-cache" \
    "$ROOT_DIR/data/nginx-logs" 2>/dev/null || true
}

cmd="${1:-help}"
shift || true

for arg in "$@"; do
  if [[ "$arg" == "--dev" ]]; then
    DEV_MODE=true
  else
    REMAINING_ARGS+=("$arg")
  fi
done
set -- ${REMAINING_ARGS[@]+"${REMAINING_ARGS[@]}"}

case "$cmd" in
  up)
    detect_runtime
    detect_compose
    init_compose_args
    ensure_dirs
    echo "Runtime: $RUNTIME (rootless_podman=$IS_ROOTLESS_PODMAN, dev=$DEV_MODE, APP_UID=$APP_UID, APP_GID=$APP_GID)"
    run_compose up -d "$@"
    ;;
  down)
    detect_runtime
    detect_compose
    init_compose_args
    run_compose down "$@"
    ;;
  restart)
    detect_runtime
    detect_compose
    init_compose_args
    ensure_dirs
    echo "Runtime: $RUNTIME (rootless_podman=$IS_ROOTLESS_PODMAN, dev=$DEV_MODE, APP_UID=$APP_UID, APP_GID=$APP_GID)"
    run_compose up -d --force-recreate "$@"
    ;;
  status)
    detect_runtime
    detect_compose
    init_compose_args
    echo "Runtime: $RUNTIME (rootless_podman=$IS_ROOTLESS_PODMAN, dev=$DEV_MODE)"
    run_compose ps -a
    ;;
  logs)
    detect_runtime
    detect_compose
    init_compose_args
    run_compose logs -f --tail 100 "$@"
    ;;
  validate)
    detect_runtime
    detect_compose
    init_compose_args
    run_compose config -q
    echo "Compose config valid (runtime=$RUNTIME, rootless_podman=$IS_ROOTLESS_PODMAN, dev=$DEV_MODE)."
    ;;
  sync)
    exec "$ROOT_DIR/scripts/sync-host-nginx.sh" "$@"
    ;;
  check)
    exec "$ROOT_DIR/scripts/check-production.sh" "$@"
    ;;
  help|-h|--help)
    sed -n '3,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    ;;
  *)
    echo "Unknown command: $cmd" >&2
    echo "Run: ./scripts/manage.sh help" >&2
    exit 1
    ;;
esac
