#!/bin/bash
# Swift-against-emulator check: runs the REAL Firestore*/Storage repositories of the app (DEBUG build) against
# the Firebase emulators loaded with the REAL firestore.rules / storage.rules / firestore.indexes.json.
#
#   Tools/run-backend-selfcheck.sh
#
# Env (all optional):
#   SIM_NAME   simulator device name (default: e2e; created from iPhone 17 Pro / iOS 26.5 if missing)
#   DD         derivedData path (default: /private/tmp/e2e_dd)
#   FB_CONFIG  firebase config with the emulator ports (default: firebase.local.json; ports below must match it)
#   FS_PORT / AUTH_PORT / STORAGE_PORT (default 9181 / 10581 / 10681)
#   TIMEOUT    seconds to wait for the final line (default 300)
# Exit code: 0 = "BACKEND_SELF_CHECK: PASS", 1 = FAIL, 2 = timeout / setup problem.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
SIM_NAME="${SIM_NAME:-e2e}"
DD="${DD:-/private/tmp/e2e_dd}"
FB_CONFIG="${FB_CONFIG:-firebase.local.json}"
FS_PORT="${FS_PORT:-9181}"; AUTH_PORT="${AUTH_PORT:-10581}"; STORAGE_PORT="${STORAGE_PORT:-10681}"
TIMEOUT="${TIMEOUT:-300}"
LOG="${LOG:-/private/tmp/e2e_selfcheck.log}"
EXPECTED_ORDER_CALL_SITES=13   # `.order(by:` in Rematch/Core/{Repositories,Services}; bump together with BackendSelfCheck.compoundQueries

# Run a command with a timeout (macOS has no `timeout`). rc 124 on timeout.
run_to() {
  local secs=$1; shift
  "$@" & local pid=$!
  ( sleep "$secs"; kill -9 "$pid" 2>/dev/null ) & local watcher=$!
  wait "$pid" 2>/dev/null; local rc=$?
  kill "$watcher" 2>/dev/null; wait "$watcher" 2>/dev/null
  [ $rc -eq 137 ] && rc=124
  return $rc
}

sim_udid() { xcrun simctl list devices | grep -E "^\s+$SIM_NAME \(" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/'; }

if [ "${1:-}" != "--inner" ]; then
  # ---------- outer: guard, build, then run the inner part inside the emulators ----------
  sites=$(grep -o '\.order(by' Rematch/Core/Repositories/*.swift Rematch/Core/Services/*.swift | wc -l | tr -d ' ')
  if [ "$sites" != "$EXPECTED_ORDER_CALL_SITES" ]; then
    echo "BACKEND_CHECK index drift-guard: FAIL $sites .order(by:) call sites in repositories (expected $EXPECTED_ORDER_CALL_SITES): add the new query to BackendSelfCheck.compoundQueries + firestore.indexes.json, then bump EXPECTED_ORDER_CALL_SITES"
    exit 1
  fi
  echo "BACKEND_CHECK index drift-guard: PASS $sites .order(by:) call sites, as modeled"

  UDID="$(sim_udid)"
  if [ -z "$UDID" ]; then
    UDID="$(xcrun simctl create "$SIM_NAME" "iPhone 17 Pro" com.apple.CoreSimulator.SimRuntime.iOS-26-5)" || { echo "cannot create simulator"; exit 2; }
  fi
  echo "simulator $SIM_NAME $UDID"
  echo "=== build ==="
  xcodebuild -project Rematch.xcodeproj -scheme Rematch -destination "platform=iOS Simulator,id=$UDID" \
    -derivedDataPath "$DD" build > "$DD.build.log" 2>&1 || { tail -30 "$DD.build.log"; echo "BUILD FAILED"; exit 2; }
  grep -E "BUILD SUCCEEDED" "$DD.build.log"

  # The app reads GoogleService-Info.plist for its project id / bucket; the emulators must use the same project.
  PROJECT_ID="$(plutil -extract PROJECT_ID raw -o - Rematch/GoogleService-Info.plist 2>/dev/null)"
  [ -n "$PROJECT_ID" ] || { echo "no PROJECT_ID in GoogleService-Info.plist"; exit 2; }

  export SIM_NAME DD FB_CONFIG FS_PORT AUTH_PORT STORAGE_PORT TIMEOUT LOG UDID
  echo "=== emulators (firestore $FS_PORT, auth $AUTH_PORT, storage $STORAGE_PORT) ==="
  firebase emulators:exec --config "$FB_CONFIG" --project "$PROJECT_ID" --only firestore,storage,auth \
    "bash $ROOT/Tools/run-backend-selfcheck.sh --inner"
  exit $?
fi

# ---------- inner: runs while the emulators are up ----------
UDID="${UDID:-$(sim_udid)}"
APP="$(find "$DD/Build/Products" -maxdepth 2 -name Rematch.app -path '*iphonesimulator*' | head -1)"
[ -n "$APP" ] || { echo "Rematch.app not found under $DD"; exit 2; }
BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw -o - "$APP/Info.plist")"

run_to 60 xcrun simctl boot "$UDID" >/dev/null 2>&1   # already booted is fine
booted=""; for _ in $(seq 1 120); do
  if xcrun simctl list devices | grep -F "$UDID" | grep -q "(Booted)"; then booted=1; break; fi; sleep 2
done
[ -n "$booted" ] || { echo "simulator did not boot"; exit 2; }
run_to 60 xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1
run_to 120 xcrun simctl install "$UDID" "$APP" || { echo "install failed"; exit 2; }

: > "$LOG"
xcrun simctl launch --console --terminate-running-process "$UDID" "$BUNDLE_ID" \
  -useEmulator localhost -emulatorPorts "firestore=$FS_PORT,auth=$AUTH_PORT,storage=$STORAGE_PORT" \
  -indexesFile "$ROOT/firestore.indexes.json" -runBackendSelfCheck > "$LOG" 2>&1 &
APP_PID=$!

shown=0; deadline=$(( $(date +%s) + TIMEOUT )); verdict=""
while [ "$(date +%s)" -lt "$deadline" ]; do
  n=$(grep -c '^BACKEND_' "$LOG" 2>/dev/null); n=${n:-0}
  if [ "$n" -gt "$shown" ]; then grep '^BACKEND_' "$LOG" | sed -n "$((shown+1)),${n}p"; shown=$n; fi
  verdict=$(grep -E '^BACKEND_SELF_CHECK: (PASS|FAIL)' "$LOG" | tail -1)
  [ -n "$verdict" ] && break
  sleep 1
done
run_to 30 xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1
kill "$APP_PID" 2>/dev/null; wait "$APP_PID" 2>/dev/null
if [ -z "$verdict" ]; then echo "BACKEND_SELF_CHECK: FAIL (timeout after ${TIMEOUT}s; full log: $LOG)"; exit 2; fi
case "$verdict" in *PASS*) exit 0 ;; *) exit 1 ;; esac
