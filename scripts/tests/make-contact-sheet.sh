#!/usr/bin/env bash
# make-contact-sheet.sh - combine the end-to-end screenshots into one overview image
# (docs/screenshots/contact-sheet.png), labelled with each step name.
set -euo pipefail
cd "${1:-$(dirname "$0")/../../docs/screenshots}"
# Note: Ubuntu 24.04's ImageMagick 6.9.12 montage rejects -background here ("unable to open
# image '#202020'"), so the default background is used.
montage -pointsize 22 -label '%t' -tile 4x -geometry 800x450+6+6 \
  [01][0-9]*-*.png contact-sheet.png
# Close-up for the README: the strip + banner area (top centre of the 1600x900 shots) of four steps.
for f in 02-battery-warning 04-battery-crit 07-gps-lost 10-link-lost; do
  convert "$f.png" -crop 560x90+520+58 +repage "/tmp/strip-$f.png"
done
convert /tmp/strip-02-battery-warning.png /tmp/strip-04-battery-crit.png \
        /tmp/strip-07-gps-lost.png /tmp/strip-10-link-lost.png -append strip-closeup.png
rm -f /tmp/strip-*.png
ls -la contact-sheet.png strip-closeup.png
