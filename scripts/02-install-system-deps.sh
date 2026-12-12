#!/usr/bin/env bash
# 02-install-system-deps.sh - install the apt packages needed to build QGroundControl and
# ArduPilot SITL on Ubuntu 24.04 (WSL2).
#
# MUST run as root. From Windows (no sudo password prompt needed):
#     wsl -d Ubuntu-24.04 -u root -- bash scripts/02-install-system-deps.sh
# or inside WSL:
#     sudo bash scripts/02-install-system-deps.sh
#
# The QGC package list is taken from QGC's own installer
# (tools/setup/install_dependencies/_packages.py) so it always matches upstream CI.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "This script must run as root (see header)." >&2; exit 1
fi

# The normal (non-root) user that owns ~/qgc-dev: the user who ran sudo, else 'a' (this project's WSL user).
TARGET_USER="${TARGET_USER:-${SUDO_USER:-a}}"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
SRC="${SRC:-$TARGET_HOME/qgc-dev/qgroundcontrol}"
[ -d "$SRC/tools/setup" ] || { echo "QGC source not found at $SRC - run scripts/01-clone-qgc.sh first." >&2; exit 1; }
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y software-properties-common gnupg2 ca-certificates python3
add-apt-repository -y universe
apt-get update

# 1) Exactly the packages QGC's installer would install (all categories for Debian).
QGC_PKGS="$(cd "$SRC" && python3 ./tools/setup/install_dependencies --platform debian --print-packages)"
echo ">> QGC package set: $QGC_PKGS"

# 2) Extras used by this project:
#    python3-venv/python3-dev  - venv for aqtinstall, pymavlink, MAVProxy, ArduPilot waf deps
#    imagemagick x11-apps      - screenshots of QGC running under Xvfb for the test report
#    xdotool                   - optional window automation during tests
#    libxml2-dev libxslt1-dev  - lxml (pymavlink/MAVProxy dependency) if no wheel is available
#    procps psmisc net-tools   - pgrep/killall/netstat used by the fault-injection scripts
EXTRA_PKGS="python3-venv python3-dev imagemagick x11-apps xdotool libxml2-dev libxslt1-dev procps psmisc net-tools"
# Ubuntu 22.04: its default GCC 11 cannot compile QGC 5.1 (C++20); GCC 12 is in 22.04's own archive.
# 04-build-qgc.sh uses gcc-12 automatically when the default compiler is older.
. /etc/os-release
[ "${VERSION_ID:-}" = "22.04" ] && EXTRA_PKGS="$EXTRA_PKGS gcc-12 g++-12"

# The list covers several Debian/Ubuntu releases; install only the names this release has
# (e.g. mold is missing on 22.04).
AVAIL=""
for p in $QGC_PKGS $EXTRA_PKGS; do
  if apt-cache show "$p" >/dev/null 2>&1; then AVAIL="$AVAIL $p"; else echo "   (not available here, skipped: $p)"; fi
done
# shellcheck disable=SC2086
apt-get install -y --no-install-recommends $AVAIL

# QGC needs the user to be in 'dialout' to open serial ports (harmless under WSL).
usermod -aG dialout "$TARGET_USER" || true
# ModemManager grabs serial autopilots; QGC docs recommend removing it.
apt-get remove -y modemmanager 2>/dev/null || true

echo ">> Versions:"
gcc --version | head -1; cmake --version | head -1; ninja --version
echo ">> 02-install-system-deps.sh done"
