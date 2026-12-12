#!/usr/bin/env bash
# 03-install-qt.sh - install the Qt version QGroundControl requires, using aqtinstall.
#
# The version and module list are read from QGC's .github/build-config.json, which is what
# upstream CI uses, so the local Qt always matches the branch being built.
# Installs to ~/Qt/<version>/gcc_64. Runs as the normal user (no root needed).
#
# Usage: bash scripts/03-install-qt.sh
set -euo pipefail

SRC="${SRC:-$HOME/qgc-dev/qgroundcontrol}"
VENV="${VENV:-$HOME/qgc-dev/.venv}"
QT_ROOT="${QT_ROOT:-$HOME/Qt}"

cd "$SRC"
QT_VERSION="$(python3 ./tools/setup/read_config.py --get qt.version)"
QT_MODULES="$(python3 ./tools/setup/read_config.py --get qt.modules)"
echo ">> Qt $QT_VERSION, modules: $QT_MODULES"

# Ubuntu 24.04 marks system Python as "externally managed" (PEP 668) -> use a venv.
[ -d "$VENV" ] || python3 -m venv "$VENV"
# shellcheck disable=SC1091
source "$VENV/bin/activate"
# cmake: QGC 5.1 needs CMake >= 3.25 (Ubuntu 22.04 ships 3.22); the venv copy is used by 04.
# tomli: QGC's Python bootstrap reads a .toml file; Python 3.10 (Ubuntu 22.04) has no built-in reader.
pip install --quiet --upgrade pip aqtinstall "cmake>=3.25,<4" tomli

if [ -x "$QT_ROOT/$QT_VERSION/gcc_64/bin/qmake" ]; then
  echo ">> Qt $QT_VERSION already installed at $QT_ROOT/$QT_VERSION/gcc_64"
else
  # shellcheck disable=SC2086
  aqt install-qt linux desktop "$QT_VERSION" linux_gcc_64 \
      --outputdir "$QT_ROOT" --modules $QT_MODULES
fi

"$QT_ROOT/$QT_VERSION/gcc_64/bin/qmake" -query QT_VERSION
echo ">> 03-install-qt.sh done"
