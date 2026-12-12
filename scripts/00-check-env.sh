#!/usr/bin/env bash
# 00-check-env.sh - print a snapshot of the WSL environment relevant to the QGC build.
# Usage (from Windows):  wsl -d Ubuntu-24.04 -- bash scripts/00-check-env.sh
set -u
echo "== OS ==";        grep PRETTY_NAME /etc/os-release
echo "== User ==";      whoami
echo "== CPU/RAM ==";   nproc; free -h | head -2
echo "== Disk ==";      df -h "$HOME" | tail -1
echo "== sudo ==";      if sudo -n true 2>/dev/null; then echo "passwordless sudo: yes"; else echo "passwordless sudo: no"; fi
echo "== Display (WSLg) =="; echo "DISPLAY=${DISPLAY:-<unset>} WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-<unset>}"; ls /mnt/wslg 2>/dev/null | head -5
echo "== Tools =="
for t in git cmake ninja gcc g++ python3 pip3 ccache; do
  printf '%-8s %s\n' "$t" "$(command -v $t || echo MISSING)"
done
echo "== Qt =="; ls -d "$HOME"/Qt/6.* 2>/dev/null || echo "no Qt under ~/Qt"
