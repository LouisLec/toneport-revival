#!/bin/sh
set -eu
if [ "$(id -u)" != 0 ]; then
  echo 'Run with sudo to remove TonePort Revival. Saved settings are retained.' >&2
  exit 1
fi
/bin/launchctl bootout system/io.toneport.revival.service 2>/dev/null || true
/bin/rm -f /Library/LaunchDaemons/io.toneport.revival.service.plist
/bin/rm -rf '/Library/Audio/Plug-Ins/HAL/TonePortRevival.driver' '/Applications/TonePort Revival.app'
/bin/rm -f '/Library/Application Support/TonePort Revival/toneport-service'
/bin/rm -rf '/Library/Application Support/TonePort Revival/Source'
/usr/sbin/pkgutil --forget io.toneport.revival.installer >/dev/null 2>&1 || true
/usr/bin/killall coreaudiod 2>/dev/null || true
printf '%s\n' 'TonePort Revival removed. Preferences and the official Line 6 driver were retained.'
