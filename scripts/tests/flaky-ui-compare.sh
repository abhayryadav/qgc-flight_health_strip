#!/usr/bin/env bash
# flaky-ui-compare.sh - run the MockLink-driven APM UI tests N times on the feature build and on the
# unmodified baseline build (made by 10-baseline-compare.sh), one at a time, and count failures.
# Used to check whether the intermittent "Giving up sending command after max retries:
# MAV_CMD_SET_MESSAGE_INTERVAL" failures are related to the Flight Health change.
#
#   bash flaky-ui-compare.sh [runs]     (default 3)
set -uo pipefail
RUNS="${1:-3}"
TESTS='^(APMVehicleConfigUITest|ToolbarIndicatorUITest|APMSensorsCalibrationUITest|APMFreshFlashUITest)$'
declare -A BUILDS=([feature]="$HOME/qgc-dev/qgroundcontrol/build" [baseline]="$HOME/qgc-dev/qgc-baseline/build")
declare -A FAILED=([feature]=0 [baseline]=0)

for run in $(seq 1 "$RUNS"); do
  for name in feature baseline; do          # interleaved so both builds see similar machine load
    out="$(cd "${BUILDS[$name]}" && ctest -R "$TESTS" -j 1 --timeout 300 2>&1)"
    echo "$out" | grep -E 'Test +#|tests passed' | sed "s/^/[$name #$run] /"
    n="$(echo "$out" | grep -c '\*\*\*Failed')"
    FAILED[$name]=$(( FAILED[$name] + n ))
  done
done

echo
echo "=== failed test executions (out of $RUNS runs x 4 tests = $(( RUNS * 4 )) per build)"
echo "feature : ${FAILED[feature]}"
echo "baseline: ${FAILED[baseline]}"
