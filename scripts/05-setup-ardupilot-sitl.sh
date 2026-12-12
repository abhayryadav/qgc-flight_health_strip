#!/usr/bin/env bash
# 05-setup-ardupilot-sitl.sh - clone and build ArduPilot Copter SITL (Software-In-The-Loop)
# plus the Python tools (MAVProxy, pymavlink) used to drive and fault-inject the simulation.
#
# We deliberately do NOT run ArduPilot's install-prereqs-ubuntu.sh: it needs sudo, edits
# ~/.bashrc and installs far more than SITL requires. The compiler toolchain already came
# from 02-install-system-deps.sh; the Python deps go into the project venv.
#
# Usage: bash scripts/05-setup-ardupilot-sitl.sh
set -euo pipefail

AP_TAG="${AP_TAG:-Copter-4.7.3}"
WORKDIR="${WORKDIR:-$HOME/qgc-dev}"
AP="$WORKDIR/ardupilot"
VENV="${VENV:-$WORKDIR/.venv}"

[ -d "$VENV" ] || python3 -m venv "$VENV"
# shellcheck disable=SC1091
source "$VENV/bin/activate"
# empy must be 3.x for ArduPilot's code generators; pymavlink/MAVProxy for SITL control.
pip install --quiet --upgrade "empy==3.3.4" future pexpect ptyprocess pyserial \
    pymavlink MAVProxy dronecan lxml setuptools

if [ ! -d "$AP/.git" ]; then
  echo ">> Cloning ArduPilot $AP_TAG"
  git clone --branch "$AP_TAG" --depth 1 --recurse-submodules --shallow-submodules -j8 \
      https://github.com/ArduPilot/ardupilot.git "$AP"
fi
cd "$AP"
git config core.autocrlf false
git submodule update --init --recursive --depth 1 --jobs 8

echo ">> Building arducopter SITL"
./waf configure --board sitl
./waf copter -j"$(nproc)"

ls -la build/sitl/bin/
echo ">> 05-setup-ardupilot-sitl.sh done"
