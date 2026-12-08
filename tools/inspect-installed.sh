#!/bin/sh
# Read-only inspection of the locally installed driver; no binary is copied.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
binary=/Library/Extensions/Line6AudioUniversal.kext/Contents/MacOS/Line6AudioUniversal
mkdir -p "$root/research"
test -r "$binary"
shasum -a 256 "$binary" > "$root/research/installed-binary.sha256"
xcrun nm -arch arm64e -C "$binary" > "$root/research/line6-arm64e-symbols.txt"
xcrun llvm-objdump --macho --arch=arm64e --disassemble --demangle "$binary" > "$root/research/line6-arm64e-disassembly.txt"
printf 'Inspection saved in %s/research\n' "$root"
