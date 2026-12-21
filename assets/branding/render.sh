#!/usr/bin/env bash
# Renders every brand PNG from the committed vector sources.
#
# Usage: ./render.sh
# Requires: rsvg-convert (brew install librsvg) and python3.
set -euo pipefail
cd "$(dirname "$0")"

# Brand colours, sampled from source.jpg (dominant interior colours:
# navy from the background, cyan from the mark).
NAVY='#0B1527'
CYAN='#01DEF9'

# Bounding box of the traced mark inside mark.svg's 2000x2000 viewBox
# (x0 y0 x1 y1), measured with `potrace --tight` on the same trace.
# Re-measure if mark.svg changes.
MARK_BBOX=(400.18 400.37 1600.02 1599.08)

# Full-bleed square icons: the launcher icon and the Linux window icon.
rsvg-convert -w 1024 -h 1024 icon.svg -o icon.png
rsvg-convert -w 512 -h 512 icon.svg -o icon_linux.png
rsvg-convert -w 1024 -h 1024 icon_macos.svg -o icon_macos.png

# The adaptive-foreground and splash images are re-framed crops of the mark,
# so compose their wrapper SVGs from mark.svg in a temp dir first.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

python3 - "$work" "${MARK_BBOX[@]}" <<'PY'
import sys

work, x0, y0, x1, y1 = sys.argv[1], *map(float, sys.argv[2:6])
mark = open('mark.svg').read()
group = mark[mark.index('<g '):mark.rindex('</g>') + 4]
width, height = x1 - x0, y1 - y0


def svg(size, scale, tx, ty):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" '
        f'viewBox="0 0 {size} {size}">\n'
        f'<g transform="translate({tx} {ty}) scale({scale})">\n{group}\n</g>\n</svg>\n'
    )


# Android adaptive foreground: the bbox diagonal fits the centre 66% circle.
size = 1024
scale = 0.66 * size / ((width ** 2 + height ** 2) ** 0.5)
open(f'{work}/adaptive_foreground.svg', 'w').write(
    svg(
        size,
        scale,
        size / 2 - scale * (x0 + width / 2),
        size / 2 - scale * (y0 + height / 2),
    ),
)

# Splash mark: the mark cropped to its bbox, longest side 768.
size = 768
scale = size / max(width, height)
open(f'{work}/splash_mark.svg', 'w').write(
    svg(size, scale, -x0 * scale, -y0 * scale),
)
PY

rsvg-convert -w 1024 -h 1024 "$work/adaptive_foreground.svg" -o adaptive_foreground.png
rsvg-convert -w 768 -h 768 "$work/splash_mark.svg" -o splash_mark.png
