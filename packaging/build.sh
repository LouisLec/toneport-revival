#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
make release-check
STAGE="$ROOT/build/package-root"
# This path is always internal to this build, never an install destination.
rm -rf "$STAGE"
mkdir -p "$STAGE/Applications" "$STAGE/Library/Audio/Plug-Ins/HAL" "$STAGE/Library/LaunchDaemons" "$STAGE/Library/Application Support/TonePort Revival/Source"
cp -R 'build/TonePort Revival.app' "$STAGE/Applications/"
cp -R build/TonePortRevival.driver "$STAGE/Library/Audio/Plug-Ins/HAL/"
cp build/toneport-service "$STAGE/Library/Application Support/TonePort Revival/"
cp packaging/uninstall.sh "$STAGE/Library/Application Support/TonePort Revival/"
cp packaging/io.toneport.revival.service.plist "$STAGE/Library/LaunchDaemons/"
# Include corresponding source, never recordings, local disassembly or credentials.
for dir in src service driver app include tests tools packaging LICENSES; do
  cp -R "$dir" "$STAGE/Library/Application Support/TonePort Revival/Source/"
done
cp Makefile LICENSE NOTICE README.md "$STAGE/Library/Application Support/TonePort Revival/Source/"
find "$STAGE" -name __pycache__ -type d -prune -exec rm -rf {} +
chmod 755 packaging/scripts/preinstall packaging/scripts/postinstall
pkgbuild --analyze --root "$STAGE" build/package-components.plist
python3 - <<'PY'
import plistlib
path='build/package-components.plist'
with open(path,'rb') as f: data=plistlib.load(f)
# Source directories contain example Info.plist files, not installable bundles.
data=[item for item in data if '/Source/' not in item.get('RootRelativeBundlePath','')]
def fix(items):
    for item in items:
        item['BundleIsRelocatable']=False
        if 'ChildBundles' in item: fix(item['ChildBundles'])
fix(data)
with open(path,'wb') as f: plistlib.dump(data,f)
PY
pkgbuild --root "$STAGE" --ownership recommended --component-plist build/package-components.plist \
  --scripts packaging/scripts --identifier io.toneport.revival.installer --version 0.4.0 \
  --install-location / 'build/TonePort-Revival.pkg'
pkgutil --check-signature 'build/TonePort-Revival.pkg' || true
printf '%s\n' "Built local installer: $ROOT/build/TonePort-Revival.pkg"
