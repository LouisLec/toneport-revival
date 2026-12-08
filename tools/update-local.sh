#!/bin/sh
# One administrator operation for this local migration, explicitly requested by the user.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if [ "$(id -u)" != 0 ]; then
    printf '%s\n' "Administrator rights required. Run: sudo /bin/sh '$ROOT/tools/update-local.sh'"
    exit 1
fi
PKG="$ROOT/build/TonePort-Revival.pkg"
CONTROL="$ROOT/build/ux2-control"
[ -f "$PKG" ] && [ -x "$CONTROL" ] || { echo 'Build the current package with make package first.' >&2; exit 1; }
echo 'Installing the current local TonePort Revival package (brief audio interruption)…'
/usr/sbin/installer -pkg "$PKG" -target /
# First install successfully; only then retire the previous vendor software.
if [ -e /Library/Extensions/Line6AudioUniversal.kext ] || \
   [ -e '/Library/Audio/MIDI Drivers/Line6MIDIUniversal.plugin' ] || \
   [ -e /Library/PreferencePanes/Line6AudioMIDI.prefPane ]; then
    /bin/sh "$ROOT/tools/legacy-line6.sh" --remove
else
    echo 'The official Line 6 components are already outside the active locations.'
fi
attempt=0
until "$CONTROL" --mic1-dual; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 3 ]; then
        echo "Update completed but microphone routing is NOT confirmed. Retry: $CONTROL --mic1-dual" >&2
        exit 1
    fi
    sleep 1
done
printf '%s\n' 'Migration completed. Reopen TonePort Revival from Applications.' \
    'Microphone channel 1 is saved on both left and right. Listen to confirm the physical signal.' \
    'Restart macOS when convenient to clear any cached official extension; no restart was forced.'
