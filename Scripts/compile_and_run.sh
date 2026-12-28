#!/usr/bin/env bash
# Gracefully stop running TwinPad instances, package TwinPad.app, and launch it.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME=${APP_NAME:-TwinPad}
APP_BUNDLE="${ROOT_DIR}/${APP_NAME}.app"
APP_PROCESS_PATTERN="${APP_NAME}.app/Contents/MacOS/${APP_NAME}"
DEBUG_PROCESS_PATTERN="${ROOT_DIR}/.build/debug/${APP_NAME}"
RELEASE_PROCESS_PATTERN="${ROOT_DIR}/.build/release/${APP_NAME}"
CONF="release"
RUN_TESTS=0

log() { printf '%s\n' "$*"; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

for arg in "$@"; do
  case "${arg}" in
    --test|-t) RUN_TESTS=1 ;;
    debug|release) CONF="${arg}" ;;
    --help|-h)
      log "Usage: $(basename "$0") [debug|release] [--test]"
      exit 0
      ;;
    *)
      fail "Unknown argument: ${arg}"
      ;;
  esac
done

log "==> Stopping existing ${APP_NAME} instances (if running)"
pkill -TERM -f "${APP_PROCESS_PATTERN}" 2>/dev/null || true
pkill -TERM -f "${DEBUG_PROCESS_PATTERN}" 2>/dev/null || true
pkill -TERM -f "${RELEASE_PROCESS_PATTERN}" 2>/dev/null || true
pkill -TERM -x "${APP_NAME}" 2>/dev/null || true

# Allow graceful shutdown (releasing any held keys and closing WebSocket listener).
for _ in {1..15}; do
  if ! pgrep -f "${APP_PROCESS_PATTERN}" >/dev/null 2>&1 \
     && ! pgrep -x "${APP_NAME}" >/dev/null 2>&1; then
    break
  fi
  sleep 0.2
done

if [[ "${RUN_TESTS}" == "1" ]]; then
  log "==> swift test"
  (cd "${ROOT_DIR}" && swift test)
fi

log "==> Packaging ${APP_NAME}.app (${CONF})"
SIGNING_MODE=adhoc "${ROOT_DIR}/Scripts/package_app.sh" "${CONF}"

log "==> Opening ${APP_BUNDLE}"
if ! open "${APP_BUNDLE}"; then
  log "WARN: open failed; launching binary directly."
  "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" >/dev/null 2>&1 &
  disown
fi

for _ in {1..15}; do
  if pgrep -f "${APP_PROCESS_PATTERN}" >/dev/null 2>&1; then
    log "OK: ${APP_NAME} is running."
    exit 0
  fi
  sleep 0.3
done

fail "App exited immediately. Check crash logs in Console.app (User Reports)."
