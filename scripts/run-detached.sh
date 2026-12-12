#!/usr/bin/env bash
# run-detached.sh - start a long job (e.g. the QGC build) fully detached inside WSL so it survives
# the launching terminal closing. Output + exit status go to <workspace>/logs/<log-name>.log and a
# marker file <workspace>/logs/<log-name>.done is written when it finishes.
#
# Usage: bash scripts/run-detached.sh <log-name> <script> [args...]
set -euo pipefail
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
LOG_DIR="$(cd "$SCRIPTS/.." && pwd)/logs"
name="$1"; shift
mkdir -p "$LOG_DIR"
rm -f "$LOG_DIR/$name.done"
setsid nohup bash -c '
  name="$1" scripts="$2" logs="$3"; shift 3
  bash "$scripts/run-logged.sh" "$name" "$@" >/dev/null 2>&1
  echo $? > "$logs/$name.done"
' run-detached "$name" "$SCRIPTS" "$LOG_DIR" "$@" >/dev/null 2>&1 < /dev/null &
echo "started '$name' (pid $!)"
