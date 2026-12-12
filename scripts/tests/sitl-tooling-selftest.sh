#!/usr/bin/env bash
# sitl-tooling-selftest.sh - check that SITL starts and every fault injection works, without QGC.
# Each fault is applied and then read back from SITL's own telemetry.
#
# Usage: bash scripts/tests/sitl-tooling-selftest.sh
set -uo pipefail
S="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$HOME/qgc-dev/.venv/bin/activate"
trap 'bash "$S/06-run-sitl.sh" stop' EXIT

bash "$S/06-run-sitl.sh" start
sleep 15                                  # EKF / GPS settle
fi_() { echo "\$ fault_inject.py $*"; python3 "$S/fault_inject.py" "$@"; }

fi_ status
fi_ battery 25;   sleep 2; fi_ status
fi_ battery 10;   sleep 2; fi_ status
fi_ gps-sats 6;   sleep 3; fi_ status
fi_ gps-off;      sleep 5; fi_ status
fi_ gps-on;       fi_ gps-sats 10; sleep 8; fi_ status
fi_ link-drop 40; sleep 1; cat /tmp/qgc_link_drop
fi_ reset;        sleep 2; fi_ status
echo "--- proxy log"; cat "$HOME/qgc-dev/sitl-run/proxy.log"
