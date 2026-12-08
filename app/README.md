# TonePort Revival — application macOS

Native AppKit / Objective-C settings app, bundle ID `io.toneport.revival.app`.
The application does not open USB or write settings files. The daemon owns
validation and persistence according to `include/PROTOCOL.md`.

## Build

```sh
./app/build.sh
# Optional alternate output bundle path:
./app/build.sh '/some/output/TonePort Revival.app'
```

Compiler flags: `-fobjc-arc -O2 -Wall -Wextra -Werror
-mmacosx-version-min=13.0 -framework Cocoa`.
Uses native libxpc supplied by macOS; no third-party dependencies.
The script creates `build/TonePort Revival.app`; it does not install or sign it.
The parent packaging flow is responsible for installation and signing.

## Behavior

- Startup and reconnect send only `op=status`. Source/meter settings are never
  written implicitly on launch.
- Status polls every second, one outstanding poll at a time.
- The user chooses microphone, instrument, line, or instrument+microphone;
  hardware needles can follow input/output or be turned off.
- Channel routing (`channelMode`) independently preserves stereo, duplicates channel
  1 or 2 to both sides, or swaps the channels. A native schematic shows the route.
  Duplication is labelled mono, not true stereo.
- A change sends only its changed key. All settings controls are disabled until its reply.
- Status replies received during a change cannot overwrite the user's selection.
  Monotonic request sequences discard older successful replies.
- On error controls revert to the last acknowledged settings. Connection failures
  explain that the installer is needed; polling reconnects automatically.
- Input meters use linear `inputPeakLeft/Right` converted to dB, clamped to -60..0;
  non-finite, zero, negative, and disconnected values display silence.
- Closing the window keeps the application alive. Cmd-Q quits; Cmd-0 or Dock
  reopen shows the window. Standard Hide and Minimize shortcuts are provided.
- Configuration audio et MIDI opens using Apple's application bundle ID.

## Validation performed

The app compiles under Xcode with all warnings treated as errors, and its plist
passes `plutil -lint`. Build output exists locally; it is **not installed**.
No live GUI, service, or hardware integration is claimed by this compile check.

## Integration checks to perform

1. Start without daemon: unavailable help appears, controls remain disabled,
   no settings writes occur.
   An older service without `channelMode` must disable routing and request an update.
2. Start daemon with non-default persisted settings: popups reflect those values.
3. Change one value: only that key reaches set-settings; UI confirms after reply.
4. Delay/fail a mutation: polling never overwrites its in-flight selection;
   failure restores acknowledged values.
5. Record a signal present on only one USB input: mono duplication must produce
   identical left/right samples; swap must exchange the two channels.
6. Disconnect/reconnect USB and relaunch the app: saved choices survive; peak
   display resets while disconnected and resumes when samples return.
7. Quit/reopen/hide/minimize/window-close and Audio MIDI Setup menu behavior.
