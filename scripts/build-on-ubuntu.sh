#!/usr/bin/env bash
# build-on-ubuntu.sh - one command on a fresh Ubuntu 22.04 or 24.04 (x86_64): fetch QGroundControl,
# apply the Flight Health Strip patch from this folder, install what it needs, and build it.
#
#   bash scripts/build-on-ubuntu.sh            (asks for your sudo password for the apt step)
#
# Runs, in order:
#   01-clone-qgc.sh            git clone QGC Stable_V5.1 -> ~/qgc-dev/qgroundcontrol, branch at the
#                              tested commit 8229b8956, apply patches/0001-feat-FlyView-flight-health-strip.patch
#   02-install-system-deps.sh  apt packages QGC's own installer lists (+ gcc-12 on 22.04)   [sudo]
#   03-install-qt.sh           Qt 6.11.1 (+ CMake >= 3.25) into ~/Qt and ~/qgc-dev/.venv
#   04-build-qgc.sh            configure + build -> ~/qgc-dev/qgroundcontrol/build
# Downloads about 2 GB; takes 30-90 minutes depending on the PC and the connection.
set -euo pipefail
S="$(cd "$(dirname "$0")" && pwd)"

echo ">> [0/4] git and Python (needed by the next steps)"
sudo apt-get update -q
sudo apt-get install -y -q git python3 python3-venv python3-pip

echo ">> [1/4] fetch QGroundControl and apply the patch"
bash "$S/01-clone-qgc.sh"

echo ">> [2/4] system packages"
sudo bash "$S/02-install-system-deps.sh"

echo ">> [3/4] Qt"
bash "$S/03-install-qt.sh"

echo ">> [4/4] build"
bash "$S/04-build-qgc.sh"

BIN="$(find "$HOME/qgc-dev/qgroundcontrol/build" -maxdepth 3 -type f -name QGroundControl -perm -u+x | head -1)"
echo
echo ">> Done. Start QGroundControl with:"
echo "   $BIN"
echo "   Next: HOW-TO-RUN.md, step 3 (first start), then step 4 (ArduPilot SITL)."
