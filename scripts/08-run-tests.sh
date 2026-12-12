#!/usr/bin/env bash
# 08-run-tests.sh - run QGroundControl unit/integration tests with CTest (same command CI uses).
#
#   bash 08-run-tests.sh                       -> only the Flight Health tests
#   bash 08-run-tests.sh full                  -> all Unit + Integration tests, minus Flaky/Network
#   bash 08-run-tests.sh -R 'Settings|Vehicle' -> any ctest arguments
#   bash 08-run-tests.sh -L Unit               -> full Unit label (CI's gate)
#
# Tip: when calling from PowerShell/cmd, prefer "full" over spelling out -L "Unit|Integration";
# the '|' gets eaten by the outer shell.
set -uo pipefail
BUILD="${BUILD:-$HOME/qgc-dev/qgroundcontrol/build}"
JOBS="${JOBS:-8}"
cd "$BUILD" || exit 1
if [ $# -eq 0 ]; then
  set -- -R FlightHealth
elif [ "$1" = "full" ]; then
  shift
  set -- -L 'Unit|Integration' -LE 'Flaky|Network' -j "$JOBS" "$@"
fi
echo "ctest --output-on-failure --timeout 300 $*"
ctest --output-on-failure --timeout 300 "$@"
