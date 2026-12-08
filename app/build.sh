#!/bin/sh
set -eu
APP_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(dirname -- "$APP_DIR")
OUTPUT_DIR=${1:-"$ROOT_DIR/build/TonePort Revival.app"}
mkdir -p "$OUTPUT_DIR/Contents/MacOS"
xcrun clang -fobjc-arc -O2 -Wall -Wextra -Werror -mmacosx-version-min=13.0 \
  -framework Cocoa "$APP_DIR/main.m" -o "$OUTPUT_DIR/Contents/MacOS/TonePort Revival"
cp "$APP_DIR/Info.plist" "$OUTPUT_DIR/Contents/Info.plist"
plutil -lint "$OUTPUT_DIR/Contents/Info.plist"
printf '%s\n' "Built: $OUTPUT_DIR (not installed)"
