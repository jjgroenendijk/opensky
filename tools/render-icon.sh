#!/bin/sh
# Render the AppIcon PNGs from the SVG logo (needs librsvg: brew install librsvg).
#
# The iPhone icon fills its square, because iOS rounds the corners itself.
#
# Usage: tools/render-icon.sh SVG ICON_DIR PHONE_ICON_DIR
set -eu

command -v rsvg-convert >/dev/null || { echo "[ERROR] rsvg-convert not found: brew install librsvg" >&2; exit 1; }
for size in 16 32 64 128 256 512 1024; do
    rsvg-convert -w "$size" -h "$size" "$1" -o "$2/icon_$size.png"
done
# The mark's tile sits at 100..924 of the 1024 canvas; the black background fills the rest.
rsvg-convert -w 1024 -h 1024 --background-color '#000000' "$1" -o "$3/icon_1024.png"
echo "[ OK ] $2 and $3"
