#!/usr/bin/env bash
# 04-build-qgc.sh - configure (first time) and build QGroundControl.
#
# Same commands as upstream's `just configure` + `just build`, without requiring `just`.
#   BUILD_TYPE  Debug (default, includes unit tests) | Release
#   JOBS        parallel jobs (default: all cores)
#   RECONFIGURE=1  force a CMake re-configure
#
# Usage: bash scripts/04-build-qgc.sh
set -euo pipefail

SRC="${SRC:-$HOME/qgc-dev/qgroundcontrol}"
QT_DIR="${QT_DIR:-$HOME/Qt/6.11.1/gcc_64}"
BUILD_TYPE="${BUILD_TYPE:-Debug}"
BUILD_DIR="${BUILD_DIR:-$SRC/build}"
JOBS="${JOBS:-$(nproc)}"
VENV="${VENV:-$HOME/qgc-dev/.venv}"

# shellcheck disable=SC1091
[ -f "$VENV/bin/activate" ] && source "$VENV/bin/activate"
cd "$SRC"

# Ubuntu 22.04: default GCC 11 is too old for QGC 5.1; use gcc-12 (installed by 02) when present.
if [ -z "${CXX:-}" ] && [ "$(gcc -dumpversion | cut -d. -f1)" -lt 12 ] && command -v g++-12 >/dev/null; then
  export CC=gcc-12 CXX=g++-12
  echo ">> Using $CXX (default gcc is $(gcc -dumpversion))"
fi

if [ ! -f "$BUILD_DIR/CMakeCache.txt" ] || [ "${RECONFIGURE:-0}" = "1" ]; then
  echo ">> Configuring ($BUILD_TYPE, tests ON) with Qt at $QT_DIR"
  python3 ./tools/configure.py -B "$BUILD_DIR" -t "$BUILD_TYPE" --testing --qt-root "$QT_DIR"
fi

echo ">> Building with $JOBS jobs"
time cmake --build "$BUILD_DIR" --config "$BUILD_TYPE" --parallel "$JOBS"

BIN="$(find "$BUILD_DIR" -maxdepth 3 -type f -name QGroundControl -perm -u+x | head -1)"
echo ">> Built binary: ${BIN:-<not found>}"
echo ">> 04-build-qgc.sh done"
