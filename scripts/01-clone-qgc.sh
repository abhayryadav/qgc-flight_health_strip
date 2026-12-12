#!/usr/bin/env bash
# 01-clone-qgc.sh - clone QGroundControl (with submodules) into the WSL-native filesystem
# and create a feature branch for the Flight Health Strip.
#
# Why WSL-native (~/qgc-dev) and not /mnt/d?  Builds and git operations on /mnt/* go through
# the 9P file bridge and are 5-10x slower, and Windows CRLF handling can corrupt shell scripts.
# The deliverables (docs, scripts, feature sources, patch) are mirrored to D:\qgc.
#
# Usage: bash scripts/01-clone-qgc.sh
set -euo pipefail

QGC_BRANCH="${QGC_BRANCH:-Stable_V5.1}"
FEATURE_BRANCH="${FEATURE_BRANCH:-feature/flight-health-strip}"
WORKDIR="${WORKDIR:-$HOME/qgc-dev}"
SRC="$WORKDIR/qgroundcontrol"
# The upstream commit the feature was written, built and tested on. A new feature branch starts here
# (not at the moving tip of Stable_V5.1) so the patch below always applies.
BASE_COMMIT="${BASE_COMMIT:-8229b895661dbaedc5673ea0569e757db94d3db2}"
# On a new machine the Flight Health Strip changes are applied from the workspace's patch file.
# (In the original setup the branch already existed with the changes, so nothing is applied.)
PATCH="$(cd "$(dirname "$0")/.." && pwd)/patches/0001-feat-FlyView-flight-health-strip.patch"

mkdir -p "$WORKDIR"
if [ ! -d "$SRC/.git" ]; then
  echo ">> Cloning QGroundControl ($QGC_BRANCH) into $SRC"
  git clone --branch "$QGC_BRANCH" --recursive -j8 \
      https://github.com/mavlink/qgroundcontrol.git "$SRC"
else
  echo ">> $SRC already exists - updating"
  git -C "$SRC" fetch origin
  git -C "$SRC" submodule update --init --recursive --jobs=8
fi

cd "$SRC"
git config core.autocrlf false        # keep LF line endings regardless of Windows git config
if ! git rev-parse --verify -q "$FEATURE_BRANCH" >/dev/null; then
  git switch -c "$FEATURE_BRANCH" "$BASE_COMMIT"
  git submodule update --init --recursive --jobs=8
  if [ "${APPLY_PATCH:-1}" = "1" ] && [ -f "$PATCH" ]; then
    echo ">> Applying $PATCH"
    git apply "$PATCH"
    git add -N .        # mark the new files "intent to add" so `git diff` shows them (nothing is committed)
  fi
else
  git switch "$FEATURE_BRANCH"
fi

echo ">> Base commit:"
git log -1 --format='%H %ad %s' --date=short "origin/$QGC_BRANCH"
echo ">> Current branch: $(git branch --show-current)"
git submodule status | head -20
