#!/usr/bin/env bash
# 09-export-patch.sh - export the Flight Health Strip change as a patch and copy the new source
# files into this documentation folder (D:\qgc), so the work can be reviewed without WSL.
#
#   bash 09-export-patch.sh
#
# Output:
#   patches/0001-feat-FlyView-flight-health-strip.patch   (git diff against the Stable_V5.1 base)
#   patches/changed-files.txt                             (git status + diffstat)
#   src/...                                               (copies of the new/changed files)
#
# Nothing is committed: new files are marked "intent to add" (git add -N) so that `git diff`
# includes them.
set -euo pipefail
REPO="${REPO:-$HOME/qgc-dev/qgroundcontrol}"
OUT="${OUT:-$(cd "$(dirname "$0")/.." && pwd)}"      # the workspace (folder holding scripts/)
PATCH="$OUT/patches/0001-feat-FlyView-flight-health-strip.patch"

cd "$REPO"
mkdir -p "$OUT/patches"

# Make untracked feature files visible to git diff without staging their content.
git ls-files --others --exclude-standard -- src test | while read -r f; do
  git add -N -- "$f"
done

git diff HEAD > "$PATCH"
{
  echo "# branch: $(git branch --show-current)   base: $(git rev-parse --short HEAD)"
  echo
  git status --short
  echo
  git diff HEAD --stat
} > "$OUT/patches/changed-files.txt"

# Copy every changed/new file, keeping the repo-relative path.
rm -rf "$OUT/src"
git diff HEAD --name-only | while read -r f; do
  mkdir -p "$OUT/src/$(dirname "$f")"
  cp "$f" "$OUT/src/$f"
done

echo "patch : $PATCH ($(wc -l < "$PATCH") lines)"
echo "files :"
git diff HEAD --name-only | sed 's/^/  /'
