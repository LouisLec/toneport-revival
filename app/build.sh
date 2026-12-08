#!/bin/sh
set -eu
APP_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(dirname -- "$APP_DIR")
OUTPUT_DIR=${1:-"$ROOT_DIR/build/TonePort Revival.app"}
mkdir -p "$OUTPUT_DIR/Contents/MacOS"
xcrun clang -fobjc-arc -O2 -Wall -Wextra -Werror -mmacosx-version-min=13.0 \
  -framework Cocoa "$APP_DIR/main.m" "$APP_DIR/UX2Views.m" -o "$OUTPUT_DIR/Contents/MacOS/TonePort Revival"
mkdir -p "$OUTPUT_DIR/Contents/Resources"
for localization in "$APP_DIR"/Resources/*.lproj; do
    cp -R "$localization" "$OUTPUT_DIR/Contents/Resources/"
done
cp "$APP_DIR/Assets/ux2-front.png" "$APP_DIR/Assets/ux2-rear.png" "$OUTPUT_DIR/Contents/Resources/"
ICONSET="$ROOT_DIR/build/Revival.iconset"
mkdir -p "$ICONSET" "$OUTPUT_DIR/Contents/Resources"
xcrun clang -fobjc-arc -O2 -Wall -Wextra -Werror -framework Cocoa "$APP_DIR/icon.m" -o "$ROOT_DIR/build/render-icon"
"$ROOT_DIR/build/render-icon" "$ICONSET"
# ICNS supports PNG chunks directly; no GUI image-conversion service required.
python3 - "$ICONSET" "$OUTPUT_DIR/Contents/Resources/AppIcon.icns" <<'PYICON'
import pathlib, struct, sys
root = pathlib.Path(sys.argv[1])
chunks = []
for size, normal, retina in [(16,b'icp4',b'ic11'),(32,b'icp5',b'ic12'),
                             (128,b'ic07',b'ic13'),(256,b'ic08',b'ic14'),(512,b'ic09',b'ic10')]:
    for suffix, kind in [('',normal),('@2x',retina)]:
        png = (root / f'icon_{size}x{size}{suffix}.png').read_bytes()
        chunks.append(kind + struct.pack('>I',8+len(png)) + png)
payload = b''.join(chunks)
pathlib.Path(sys.argv[2]).write_bytes(b'icns'+struct.pack('>I',8+len(payload))+payload)
PYICON
cp "$APP_DIR/Info.plist" "$OUTPUT_DIR/Contents/Info.plist"
plutil -lint "$OUTPUT_DIR/Contents/Info.plist"
printf '%s\n' "Built: $OUTPUT_DIR (not installed)"
