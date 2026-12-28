#!/usr/bin/env bash
# Build (optional), install TwinPad.app to /Applications, and register its LaunchAgent
# for Background Activity / Login Items launching with --background.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="TwinPad"
BUNDLE_ID="com.local.twinpad"
SRC_APP="${ROOT}/${APP_NAME}.app"
DEST_APP="/Applications/${APP_NAME}.app"
DEST_BIN="${DEST_APP}/Contents/MacOS/${APP_NAME}"
LAUNCH_AGENTS_DIR="${HOME}/Library/LaunchAgents"
PLIST_PATH="${LAUNCH_AGENTS_DIR}/${BUNDLE_ID}.plist"
LOG_DIR="${HOME}/Library/Logs/${APP_NAME}"
OUT_LOG="${LOG_DIR}/twinpad.out.log"
ERR_LOG="${LOG_DIR}/twinpad.err.log"
UID_NUM="$(id -u)"
DOMAIN_TARGET="gui/${UID_NUM}"
SERVICE_TARGET="${DOMAIN_TARGET}/${BUNDLE_ID}"

SKIP_BUILD=0
UNINSTALL=0

log() { printf '%s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

for arg in "$@"; do
  case "${arg}" in
    --skip-build) SKIP_BUILD=1 ;;
    --uninstall) UNINSTALL=1 ;;
    --help|-h)
      log "Usage: $(basename "$0") [--skip-build] [--uninstall]"
      log "  (default)      Build release TwinPad.app, install to /Applications, register & start LaunchAgent"
      log "  --skip-build   Skip Scripts/package_app.sh release and install existing ${SRC_APP}"
      log "  --uninstall    Unload/remove LaunchAgent and delete ${DEST_APP}"
      exit 0
      ;;
    *)
      fail "Unknown argument: ${arg}"
      ;;
  esac
done

stop_twinpad() {
  log "==> Stopping existing ${APP_NAME} LaunchAgent and processes (if any)"
  launchctl bootout "${SERVICE_TARGET}" 2>/dev/null || true

  # Wait briefly for launchd to release the service entry.
  for _ in {1..15}; do
    if ! launchctl print "${SERVICE_TARGET}" >/dev/null 2>&1; then
      break
    fi
    sleep 0.2
  done

  pkill -TERM -f "${APP_NAME}.app/Contents/MacOS/${APP_NAME}" 2>/dev/null || true
  pkill -TERM -x "${APP_NAME}" 2>/dev/null || true

  for _ in {1..15}; do
    if ! pgrep -f "${APP_NAME}.app/Contents/MacOS/${APP_NAME}" >/dev/null 2>&1 \
       && ! pgrep -x "${APP_NAME}" >/dev/null 2>&1; then
      break
    fi
    sleep 0.2
  done
}

if [[ "${UNINSTALL}" == "1" ]]; then
  stop_twinpad
  if [[ -f "${PLIST_PATH}" ]]; then
    rm -f "${PLIST_PATH}"
    log "==> Removed LaunchAgent plist: ${PLIST_PATH}"
  else
    log "==> LaunchAgent plist not present: ${PLIST_PATH}"
  fi
  if [[ -d "${DEST_APP}" ]]; then
    rm -rf "${DEST_APP}"
    log "==> Removed ${DEST_APP}"
  else
    log "==> ${DEST_APP} not present"
  fi
  log "==> Uninstall complete (profiles in ~/Library/Application Support/${APP_NAME} and logs in ${LOG_DIR} were kept)."
  exit 0
fi

if [[ "${SKIP_BUILD}" == "0" ]]; then
  log "==> Building and packaging ${APP_NAME}.app (release)"
  "${ROOT}/Scripts/package_app.sh" release
fi

[[ -d "${SRC_APP}" ]] || fail "Built app bundle not found at ${SRC_APP}"

stop_twinpad

log "==> Installing ${APP_NAME}.app to ${DEST_APP}"
rm -rf "${DEST_APP}"
cp -R "${SRC_APP}" "${DEST_APP}"
chmod -R u+w "${DEST_APP}"
xattr -cr "${DEST_APP}"
find "${DEST_APP}" -name '._*' -delete
find "${DEST_APP}" -name '.DS_Store' -delete

log "==> Verifying installed app signature"
codesign --verify --deep --strict "${DEST_APP}"
log "==> Installed signature verified cleanly"

log "==> Writing LaunchAgent plist to ${PLIST_PATH}"
mkdir -p "${LAUNCH_AGENTS_DIR}" "${LOG_DIR}"

cat > "${PLIST_PATH}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${BUNDLE_ID}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${DEST_BIN}</string>
        <string>--background</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>AssociatedBundleIdentifiers</key>
    <array>
        <string>${BUNDLE_ID}</string>
    </array>
    <key>StandardOutPath</key>
    <string>${OUT_LOG}</string>
    <key>StandardErrorPath</key>
    <string>${ERR_LOG}</string>
</dict>
</plist>
PLIST
chmod 644 "${PLIST_PATH}"
plutil -lint "${PLIST_PATH}"

log "==> Bootstrapping LaunchAgent (${SERVICE_TARGET})"
if ! BOOTSTRAP_ERR=$(launchctl bootstrap "${DOMAIN_TARGET}" "${PLIST_PATH}" 2>&1); then
  warn "launchctl bootstrap returned an error: ${BOOTSTRAP_ERR}"
  warn "Check System Settings -> General -> Login Items & Extensions -> Allow in the Background and enable TwinPad."
  warn "Inspect status with: launchctl print ${SERVICE_TARGET}  |  sfltool dumpbtm"
  exit 1
fi

log "==> LaunchAgent bootstrapped cleanly"

# Allow RunAtLoad process to launch in background and verify command line.
FOUND_PID=""
for _ in {1..20}; do
  FOUND_PID=$(pgrep -f "${DEST_BIN} --background" | head -n 1 || true)
  if [[ -n "${FOUND_PID}" ]]; then
    break
  fi
  sleep 0.25
done

if [[ -n "${FOUND_PID}" ]]; then
  log "OK: ${APP_NAME} running in background (PID ${FOUND_PID}):"
  ps -o pid,ppid,comm,args -p "${FOUND_PID}" || true
else
  warn "${APP_NAME} process with --background was not observed immediately."
  warn "If macOS requires Background Item approval, open System Settings -> General -> Login Items & Extensions -> Allow in the Background."
  warn "You can check status with: launchctl print ${SERVICE_TARGET}  and  sfltool dumpbtm"
fi

log "==> Note: If prompted by macOS, allow TwinPad under System Settings -> General -> Login Items & Extensions -> Allow in the Background."
log "==> Logs: ${OUT_LOG} and ${ERR_LOG}"
log "==> To inspect: launchctl print ${SERVICE_TARGET}"
log "==> To uninstall: ${ROOT}/Scripts/install_app.sh --uninstall"
