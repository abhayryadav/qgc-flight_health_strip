#!/usr/bin/env bash
# 10-baseline-compare.sh - build the UNMODIFIED base commit in a separate git worktree and run the
# given tests there, to tell "fails because of the feature" apart from "fails on this machine anyway".
#
#   bash 10-baseline-compare.sh                       -> tests that failed in the full feature run
#   bash 10-baseline-compare.sh -R 'SomeTest|Other'   -> any ctest selection
#
# The feature working tree is not touched: the base is checked out (detached) at
# ~/qgc-dev/qgc-baseline and built into ~/qgc-dev/qgc-baseline/build. Remove afterwards with:
#   git -C ~/qgc-dev/qgroundcontrol worktree remove --force ~/qgc-dev/qgc-baseline
set -uo pipefail

REPO="${REPO:-$HOME/qgc-dev/qgroundcontrol}"
BASE_REF="${BASE_REF:-HEAD}"            # the commit the feature branch sits on (uncommitted work excluded)
WT="${WT:-$HOME/qgc-dev/qgc-baseline}"
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"

if [ ! -d "$WT" ]; then
  git -C "$REPO" worktree add --detach "$WT" "$BASE_REF" || exit 1
fi
echo ">> baseline worktree: $WT at $(git -C "$WT" rev-parse --short HEAD), $(git -C "$WT" status --short | wc -l) local changes"

SRC="$WT" bash "$SCRIPTS/04-build-qgc.sh" || exit 1

if [ $# -eq 0 ]; then
  set -- -R '^(BluetoothWorkerTest|SurveyComplexItemTest|RequestMessageTest|APMVehicleConfigUITest|ToolbarIndicatorUITest|APMSensorsCalibrationUITest|APMFreshFlashUITest)$' -j 1
fi
BUILD="$WT/build" bash "$SCRIPTS/08-run-tests.sh" "$@"
