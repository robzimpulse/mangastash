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

python3 - "$work" "$NAVY" "${MARK_BBOX[@]}" <<'PY'
import sys

work, navy = sys.argv[1], sys.argv[2]
x0, y0, x1, y1 = map(float, sys.argv[3:7])
mark = open('mark.svg').read()
group = mark[mark.index('<g '):mark.rindex('</g>') + 4]
width, height = x1 - x0, y1 - y0

# Small-size fallback: the detailed mark turns to noise below ~32 px, so the
# favicon and the small Windows .ico entries use mark_small.svg instead.
small = open('mark_small.svg').read()
small_group = small[small.index('<g '):small.rindex('</g>') + 4]
open(f'{work}/icon_small.svg', 'w').write(
    '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" '
    'viewBox="0 0 2000 2000">\n'
    f'<rect width="2000" height="2000" fill="{navy}"/>\n'
    f'{small_group}\n</svg>\n',
)


def svg(size, scale, tx, ty):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" '
        f'viewBox="0 0 {size} {size}">\n'
        f'<g transform="translate({tx} {ty}) scale({scale})">\n{group}\n</g>\n</svg>\n'
    )


# Android adaptive foreground: the bbox diagonal fits the 66dp safe circle
# (Material guarantees 66 of the 108dp canvas is visible under any mask;
# on the API 35 Pixel launcher a 66%-of-canvas mark touches the circle edge).
size = 1024
scale = 66 / 108 * size / ((width ** 2 + height ** 2) ** 0.5)
open(f'{work}/adaptive_foreground.svg', 'w').write(
    svg(
        size,
        scale,
        size / 2 - scale * (x0 + width / 2),
        size / 2 - scale * (y0 + height / 2),
    ),
)

# Splash mark: the mark cropped to its bbox, 132 logical px at the 4x density
# flutter_native_splash expects. lib/screen/splash_screen.dart draws it at the
# same 132, so the mark does not move or resize between the two splashes.
MARK = 132 * 4
scale = MARK / max(width, height)
open(f'{work}/splash_mark.svg', 'w').write(
    svg(MARK, scale, -x0 * scale, -y0 * scale),
)

# Android 12+ splash: the same mark on the system's 288dp icon canvas (4x).
# The system masks it to a 192dp circle; a 132dp square's diagonal is 187dp.
size = 288 * 4
open(f'{work}/splash_android12.svg', 'w').write(
    svg(
        size,
        scale,
        size / 2 - scale * (x0 + width / 2),
        size / 2 - scale * (y0 + height / 2),
    ),
)
PY

rsvg-convert -w 1024 -h 1024 "$work/adaptive_foreground.svg" -o adaptive_foreground.png
rsvg-convert -w 528 -h 528 "$work/splash_mark.svg" -o splash_mark.png
rsvg-convert -w 1152 -h 1152 "$work/splash_android12.svg" -o splash_android12.png

# Small sizes: the favicon and the small Windows .ico entries. These files are
# also written by flutter_launcher_icons, so run this script after it.
rsvg-convert -w 1024 -h 1024 "$work/icon_small.svg" -o icon_small.png
rsvg-convert -w 16 -h 16 "$work/icon_small.svg" -o ../../web/favicon.png
rsvg-convert -w 256 -h 256 icon.svg -o "$work/icon_256.png"
for size in 16 32 48; do
  rsvg-convert -w "$size" -h "$size" "$work/icon_small.svg" -o "$work/icon_$size.png"
done
python3 - "$work" <<'PY'
import struct
import sys

work = sys.argv[1]
images = [(size, open(f'{work}/icon_{size}.png', 'rb').read()) for size in (16, 32, 48, 256)]
offset = 6 + 16 * len(images)
entries = b''
data = b''
for size, png in images:
    dimension = 0 if size == 256 else size
    entries += struct.pack('<BBBBHHII', dimension, dimension, 0, 0, 1, 32, len(png), offset)
    data += png
    offset += len(png)
ico = struct.pack('<HHH', 0, 1, len(images)) + entries + data
open('../../windows/runner/resources/app_icon.ico', 'wb').write(ico)
PY
