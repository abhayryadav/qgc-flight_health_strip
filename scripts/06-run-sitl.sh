#!/usr/bin/env bash
# 06-run-sitl.sh - start / stop ArduPilot Copter SITL wired to QGroundControl through the
# controllable link proxy.
#
#   SITL SERIAL0 --udp--> sitl_link_proxy.py :14560 --udp--> QGroundControl :14550 (auto-connect)
#   SITL SERIAL1  tcp:5762  <-- fault_inject.py (independent of the QGC link)
#
# Usage: bash scripts/06-run-sitl.sh start|stop|status
set -euo pipefail

AP="${AP:-$HOME/qgc-dev/ardupilot}"
VENV="${VENV:-$HOME/qgc-dev/.venv}"
RUN="${RUN:-$HOME/qgc-dev/sitl-run}"
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
HOME_LOC="${HOME_LOC:--35.363261,149.165230,584,353}"   # ArduPilot's standard CMAC test field

start() {
  mkdir -p "$RUN"
  if [ -f "$RUN/sitl.pid" ] && kill -0 "$(cat "$RUN/sitl.pid")" 2>/dev/null; then
    echo "SITL already running (pid $(cat "$RUN/sitl.pid"))"; return 0
  fi
  # shellcheck disable=SC1091
  source "$VENV/bin/activate"

  # stdin from /dev/null: a background job that touches the terminal gets SIGTTIN and freezes.
  nohup python3 "$SCRIPTS/sitl_link_proxy.py" > "$RUN/proxy.log" 2>&1 < /dev/null &
  echo $! > "$RUN/proxy.pid"

  cd "$RUN"   # eeprom.bin and logs are written to the working directory
  # ArduPilot SITL exits as soon as its parent process dies (AP_HAL_SITL/SITL_State.cpp), so it
  # runs under a wrapper shell that stays alive; the trailing 'echo' stops bash exec-ing SITL.
  # Killing the wrapper (see stop) therefore also ends SITL.
  nohup bash -c '"$@"; echo "SITL exited with status $?"' sitl-wrapper \
      "$AP/build/sitl/bin/arducopter" \
      --model + --speedup 1 -I0 --home "$HOME_LOC" \
      --defaults "$AP/Tools/autotest/default_params/copter.parm" \
      --serial0 udpclient:127.0.0.1:14560 \
      --serial1 tcp:5762 \
      > "$RUN/sitl.log" 2>&1 < /dev/null &
  echo $! > "$RUN/sitl.pid"
  sleep 3
  status
}

stop() {
  for p in sitl proxy; do
    if [ -f "$RUN/$p.pid" ]; then
      kill "$(cat "$RUN/$p.pid")" 2>/dev/null || true
      rm -f "$RUN/$p.pid"
    fi
  done
  echo "stopped"
}

status() {
  for p in sitl proxy; do
    if [ -f "$RUN/$p.pid" ] && kill -0 "$(cat "$RUN/$p.pid")" 2>/dev/null; then
      echo "$p: running (pid $(cat "$RUN/$p.pid"))"
    else
      echo "$p: not running"
    fi
  done
  tail -n 3 "$RUN/sitl.log" 2>/dev/null || true
}

case "${1:-}" in
  start) start ;;
  stop) stop ;;
  status) status ;;
  *) echo "usage: $0 start|stop|status"; exit 2 ;;
esac
