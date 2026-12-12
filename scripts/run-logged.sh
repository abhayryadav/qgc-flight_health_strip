#!/usr/bin/env bash
# run-logged.sh - run one of the numbered setup scripts and capture its full output plus the
# real exit status in <workspace>/logs/<name>.log (used to produce the logs referenced in the docs).
#
# Usage: bash scripts/run-logged.sh <log-name> <script> [args...]
set -uo pipefail
LOG_DIR="$(cd "$(dirname "$0")/.." && pwd)/logs"
name="$1"; shift
mkdir -p "$LOG_DIR"
{
  echo "### $(date -Is) running: $*"
  "$@"
  rc=$?
  echo "### $(date -Is) exit status: $rc"
} > "$LOG_DIR/$name.log" 2>&1
tail -n 15 "$LOG_DIR/$name.log"
exit "${rc:-1}"
