#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DEST="$ROOT/build/TonePortRevival.driver"
mkdir -p "$DEST/Contents/MacOS"
xcrun clang -std=c11 -O2 -Wall -Wextra -Werror -fblocks -fvisibility=hidden \
  -mmacosx-version-min=13.0 -bundle "$ROOT/driver/UX2HAL.c" \
  -framework CoreAudio -framework CoreFoundation -o "$DEST/Contents/MacOS/TonePortRevival"
cp "$ROOT/driver/Info.plist" "$DEST/Contents/Info.plist"
plutil -lint "$DEST/Contents/Info.plist"
xcrun clang -std=c11 -O2 -Wall -Wextra -Werror -fblocks \
  "$ROOT/tests/haltest.c" -framework CoreAudio -framework CoreFoundation \
  -o "$ROOT/build/haltest"
xcrun clang -std=c11 -O2 -Wall -Wextra -Werror \
  "$ROOT/tests/hal_factory.c" -framework CoreAudio -framework CoreFoundation \
  -o "$ROOT/build/hal-factory-test"
"$ROOT/build/haltest"
"$ROOT/build/hal-factory-test" "$DEST/Contents/MacOS/TonePortRevival"
