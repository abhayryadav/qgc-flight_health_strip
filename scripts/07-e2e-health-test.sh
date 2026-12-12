#!/usr/bin/env bash
# 07-e2e-health-test.sh - end-to-end test of the Flight Health Strip against ArduPilot SITL.
#
# Runs everything in ONE session (WSL stops background processes when the launching wsl.exe
# exits): virtual display (Xvfb) -> SITL + link proxy -> QGroundControl -> fault steps with a
# screenshot after each step -> teardown. Evidence goes to <workspace>/docs/screenshots and
# <workspace>/logs (the workspace is the folder that holds this scripts/ folder).
#
# Usage: bash scripts/07-e2e-health-test.sh                         (headless, screenshots)
#        VISIBLE=1 bash scripts/07-e2e-health-test.sh               (on your own desktop / WSLg)
#        QGC_BIN=/path/to/QGroundControl bash scripts/07-e2e-health-test.sh   (test another QGC build)
set -uo pipefail

SRC="${SRC:-$HOME/qgc-dev/qgroundcontrol}"
VENV="${VENV:-$HOME/qgc-dev/.venv}"
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
WS="$(cd "$SCRIPTS/.." && pwd)"
OUT_SHOTS="${OUT_SHOTS:-$WS/docs/screenshots}"
OUT_LOGS="${OUT_LOGS:-$WS/logs}"
HOLD="${HOLD:-8}"                         # seconds to wait after each fault before the screenshot
QGC_BIN="${QGC_BIN:-$(find "$SRC/build" -maxdepth 3 -type f -name QGroundControl -perm -u+x 2>/dev/null | head -1)}"
[ -n "$QGC_BIN" ] || { echo "No QGroundControl binary found: build it first (scripts/build-on-ubuntu.sh) or set QGC_BIN"; exit 1; }

mkdir -p "$OUT_SHOTS" "$OUT_LOGS"
# shellcheck disable=SC1091
source "$VENV/bin/activate"

log() { echo "$(date +%H:%M:%S)  $*"; }

if [ "${VISIBLE:-0}" = "1" ]; then
  export DISPLAY="${DISPLAY:-:0}"
else
  export DISPLAY=:99
  Xvfb :99 -screen 0 1600x900x24 -nolisten tcp > "$OUT_LOGS/e2e-xvfb.log" 2>&1 &
  XVFB_PID=$!
  sleep 2
fi
export LIBGL_ALWAYS_SOFTWARE=1 QT_QPA_PLATFORM=xcb

cleanup() {
  log "teardown"
  [ -n "${QGC_PID:-}" ] && kill $(descendants "$QGC_PID") 2>/dev/null
  bash "$SCRIPTS/06-run-sitl.sh" stop >/dev/null 2>&1
  [ -n "${XVFB_PID:-}" ] && kill "$XVFB_PID" 2>/dev/null
}
trap cleanup EXIT

descendants() {   # a pid and all its children (the AppImage runtime starts QGC as a child process)
  local p; echo "$1"
  for p in $(ps -o pid= --ppid "$1" 2>/dev/null); do descendants "$p"; done
}

qgc_window() {   # the visible top-level window of the QGC process (search by name finds hidden ones)
  [ -n "${QGC_PID:-}" ] || return 0
  local p w
  for p in $(descendants "$QGC_PID"); do
    w="$(xdotool search --onlyvisible --pid "$p" 2>/dev/null | head -1)"
    [ -n "$w" ] && { echo "$w"; return 0; }
  done
}

# QGC's own "Vehicle Error" popup (critical STATUSTEXT, e.g. "EKF3 lane switch" after the GPS is
# switched off) sits top-centre over the strip until the operator clicks. Its closePolicy is
# CloseOnPressOutside, so a click on an empty part of the toolbar closes it - exactly what an
# operator would do - without opening the message drawer.
dismiss_qgc_popup() {
  local wid; wid="$(qgc_window)"
  [ -n "$wid" ] || return 0
  eval "$(xdotool getwindowgeometry --shell "$wid")"      # sets WIDTH / HEIGHT
  # Several clicks: after a GPS fault ArduPilot sends a burst of critical messages (EKF lane
  # switch, EKF variance, ...) and a new popup can open right after the previous one closed.
  for _ in 1 2 3; do
    xdotool mousemove --window "$wid" $(( WIDTH / 2 )) 20 click 1 2>/dev/null
    sleep 0.7
  done
  xdotool mousemove --window "$wid" $(( WIDTH / 2 )) $(( HEIGHT - 5 )) 2>/dev/null   # park the pointer
  sleep 0.3
}

shot() {
  [ "${DISMISS_POPUPS:-1}" = "1" ] && dismiss_qgc_popup
  import -display "$DISPLAY" -window root "$OUT_SHOTS/$1.png" 2>/dev/null && log "screenshot $1.png"
}

alert_count() { grep -c 'alert metric' "$OUT_LOGS/e2e-qgc.log"; }

# step <name> <description> <fault_inject args...>
# Waits up to HOLD seconds. If a new alert is logged, the screenshot is taken ~1 s later, while the
# banner is still up (Warning banners close themselves after 10 s). If no alert is logged (the
# duplicate step, recovery steps) the full HOLD passes, which is itself the "nothing fired" evidence.
step() {
  local name="$1" desc="$2"; shift 2
  local before waited=0
  before="$(alert_count)"
  log "STEP $name: $desc"
  python3 "$SCRIPTS/fault_inject.py" "$@" 2>&1 | sed 's/^/      /'
  while [ "$waited" -lt $(( HOLD * 2 )) ] && [ "$(alert_count)" -eq "$before" ]; do
    sleep 0.5; waited=$(( waited + 1 ))
  done
  if [ "$(alert_count)" -gt "$before" ]; then
    log "      new alert after ~$(( waited / 2 )) s"
    sleep 1
  fi
  shot "$name"
  log "      alerts raised so far: $(alert_count)"
}

log "QGC binary: $QGC_BIN"

# A brand-new QGC shows a modal "initial setup" prompt (units / vehicle type, prompt id 3) that
# would cover the Fly View in every screenshot. Pre-mark it as shown - only when no settings file
# exists yet, so an existing configuration is never touched.
for ini in "$HOME/.config/QGroundControl/QGroundControl.ini" \
           "$HOME/.config/QGroundControl/QGroundControl Daily.ini"; do
  if [ ! -e "$ini" ]; then
    mkdir -p "$(dirname "$ini")"
    printf '[General]\nfirstRunPromptIdsShown=3\n' > "$ini"
    log "seeded $ini (first-run prompt marked as shown)"
  fi
done

bash "$SCRIPTS/06-run-sitl.sh" start

# --logging enables our debug category so every raised alert is written to the console log.
# (Do not add --log-output: it echoes every message a second time on stderr, which makes each
# alert appear twice in this file.)
"$QGC_BIN" --logging:Vehicle.FlightHealth > "$OUT_LOGS/e2e-qgc.log" 2>&1 &
QGC_PID=$!
log "QGroundControl pid $QGC_PID; waiting for vehicle connection and parameter download"
sleep 10
if [ "${VISIBLE:-0}" != "1" ] && WID="$(qgc_window)" && [ -n "$WID" ]; then
  # No window manager on Xvfb: make the QGC window fill the virtual screen.
  xdotool windowmove "$WID" 0 0 windowsize "$WID" 1600 900 2>/dev/null && log "QGC window $WID resized to 1600x900"
fi
sleep $(( ${CONNECT_WAIT:-45} - 10 ))
shot "00-connected"

step 01-baseline        "reset everything"                        reset
step 02-battery-warning "battery 25%"                             battery 25
step 03-battery-dup     "battery 25% again (no duplicate)"        battery 25
step 04-battery-crit    "battery 10%"                             battery 10
step 05-battery-ok      "battery 100%"                            battery 100
step 06-gps-warning     "6 satellites"                            gps-sats 6
step 07-gps-lost        "GPS disabled"                            gps-off
step 08-gps-improving   "GPS enabled, still 6 sats (better: no alert)" gps-on
step 08b-gps-ok         "10 satellites"                           gps-sats 10
step 09-link-degraded   "40% packet loss"                         link-drop 40
step 10-link-lost       "link cut"                                link-cut
step 11-link-ok         "link restored"                           link-restore
sleep 5; shot "12-final"

log "alerts raised (from the QGC log):"
grep -E "alert metric" "$OUT_LOGS/e2e-qgc.log" | sed 's/^/      /' | tee "$OUT_LOGS/e2e-alerts.txt"
log "done"
