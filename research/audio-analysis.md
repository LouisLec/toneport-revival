# Installed Line 6 audio extension: static analysis

Inspected 2026-12-08, without loading/modifying the extension or issuing hardware I/O.
Binary: `/Library/Extensions/Line6AudioUniversal.kext/Contents/MacOS/Line6AudioUniversal`.
SHA-256: `13decc79a845bb2a112b514668eba2d2b524383e551cac7aa3cba9311636c35e`.
All addresses below are unslid **arm64e** addresses from `xcrun llvm-objdump --macho --arch=arm64e -d`.
This is disassembly/manual reconstruction, not recovered original C++ source.

## Confirmed initialization command

`com_line6_audio::SetupDeviceDependentConfiguration(L6DeviceFactory*)` at `0x13674`
constructs the 8 bytes `40 67 01 03 00 00 00 00` at `0x136e8–0x136f0` and passes
them to `com_line6_kusbinterface::ControlRequestWithBuffer` at `0x1373c`, conditional
on a device-factory feature byte (`+0x1e`).

The helper at `0x3e630` constructs a vendor/device OUT request:

| USB field | Value |
|---|---|
| bmRequestType | 0x40 (explicitly assigned by helper) |
| bRequest | 0x67 |
| wValue | 0x0301 |
| wIndex | 0 |
| wLength | 0 |

This independently agrees with the enable command in Linux `sound/usb/line6/toneport.c`.
It is **not** by itself a complete hardware startup sequence or proof of working audio.
The surrounding function also starts feature handling, creates a Brandi component,
and conditionally creates the meter subsystem. These must not be blindly copied
as requirements for a minimal audio-only implementation.

## USB transport helpers

- `NonDataControlRequest(unsigned char,unsigned short,unsigned short,unsigned short)`
  at `0x3e83c` explicitly sets bmRequestType=0x40; remaining arguments map to
  request/value/index/length, with null data pointer. Avoid nonzero length with no data.
- `SelectTransferSetting(bool)` at `0x3ea54` maintains a reference count and activates
  a stored alternate setting. `SetAltSetting(unsigned short)` at `0x3eb40` stores the
  selected alternate in an 8-bit field.
- `com_line6_driver_isoenginegp::SelectUSBInterface()` at `0x30de0` sends its stored
  alternative (engine offset `0xb60`) to `SetAltSetting`.
- `InitRetainPipe` at `0x23a44` searches isochronous pipes by direction. This supports
  matching pipe properties rather than assuming IOKit pipe indexes equal USB endpoints.

## GP engine format evidence

`com_line6_driver_isoenginegp::SetupEngineCharacteristics(unsigned,unsigned)` at
`0x2fbcc` defaults unspecified rate to 44100 (`0x2fc28`) and unspecified depth to
24 (`0x2fc1c`). The visible branch accepts depth 24; this finding must not be
misread as hardware lacking 16-bit support (the live descriptors and Linux show it).

| Requested engine rate | USB alternative | OUT packet sizes passed to setup | IN size | Evidence |
|---|---:|---:|---:|---|
| 44100 | 4 | 264 / 270 | 282 | `0x2fe2c–0x2feb4` |
| 48000 | 3 | 288 / 288 | 300 | `0x2fce0–0x2fd68` |
| 88200 | 4 | 264 / 270 | 282 | `0x2feb8–0x2ff50` |
| 96000 | 3 | 288 / 288 | 300 | `0x2fd8c–0x2fe28` |

The alternative is stored at `0x2ff60`. `SetupPipeDesc` at `0x254cc` stores the
parameters, including direction and bytes per stereo frame (6 in these calls).
The 88.2/96k branches retain 44.1/48k USB sizes and set factor/flag fields, strongly
indicating software conversion; complete SRC call-path validation is still needed.

For 44.1k/24-bit, 264=44 stereo frames ×6, 270=45×6. IN maximum 282 is **not** proof
that 12 bytes are a header: USB packet allowance can exceed typical audio payload.
Do not strip bytes on this evidence alone. Decode actual completed packet length.

## Cross-check against this user's live descriptors

User's successful probe returned interface 0, endpoints OUT 0x01 and IN 0x82:

| Alternate | OUT maximum | IN maximum |
|---|---:|---:|
| 0 | 0 | 0 |
| 1 | 192 | 200 |
| 2 | 180 | 188 |
| 3 | 288 | 300 |
| 4 | 270 | 282 |

All have isochronous attributes and interval 1. Interface 1 is separate footswitch
input (interrupt endpoint 0x87 on alternate 1), not the PCM capture endpoint.
The 24-bit table above exactly matches alternatives 3/4. Linux selects alternate 2
for 44.1k stereo S16; that remains the simplest initial capture target.

## Recommended implementation sequence

1. Use the already-tested userspace USB client; do not patch/load the old kext.
2. Select interface 0 alternate 2 and verify pipe direction/type/max packet size.
3. Use documented Linux initialization; the installed binary corroborates enable.
4. Queue capture with actual per-frame status/length accounting, save raw diagnostics
   and a short WAV; reject invalid lengths instead of treating errors as samples.
5. Only after a hardware capture succeeds, add playback/clock matching and Core Audio.
6. Add 24-bit alternatives 3/4 with hardware testing, then sample-rate conversion.

Unknowns: complete device-specific startup dependency ordering; meaning of all IN
payload bytes across alternatives; steady-state timing; exact compatibility of the
modern userspace isochronous API with this controller; system-wide HAL integration.
No audio transport was executed as part of this static analysis.

## Reproducibility

`audio-arm64-disassembly.txt` contains the disassembly used for the addresses above;
`audio-symbols.txt` and `audio-all-symbols.txt` hold filtered demangled symbols.
These are local analysis artifacts, not a distributable replacement driver.
Linux reference: https://github.com/torvalds/linux/blob/master/sound/usb/line6/toneport.c

## Follow-up: first empty IN packet and duplex startup

After the first real capture returned an empty IN frame, Linux startup was traced
through the current primary source (read 2026-12-08):

- [`toneport_startup`, toneport.c lines 225–228](https://github.com/torvalds/linux/blob/master/sound/usb/line6/toneport.c#L225)
  calls `line6_pcm_acquire` with monitor mode and start=true.
- [`line6_pcm_acquire`, pcm.c lines 301–324](https://github.com/torvalds/linux/blob/master/sound/usb/line6/pcm.c#L301)
  explicitly acquires both directions and starts playback (direction 0) before
  capture (direction 1).
- [`submit_audio_out_urb`, playback.c lines 165–175](https://github.com/torvalds/linux/blob/master/sound/usb/line6/playback.c#L165)
  uses the previous captured sample count if available. Otherwise a fractional
  rate accumulator produces 44/45 stereo frames per USB millisecond (176/180
  bytes in S16). Lines 235–238 zero-fill when no application playback is active,
  before optional software-monitor mixing.
- [`handle_audio_in`, capture.c lines 157–205](https://github.com/torvalds/linux/blob/master/sound/usb/line6/capture.c#L157)
  copies only positive-length payloads and normally resubmits after empty frames.
  It does not interpret an initial zero-length frame as an automatic fatal error.

**Conclusion:** silent duplex is much closer to the proven Linux startup than
IN-only capture. This does not establish a hardware requirement conclusively:
TonePort's capabilities lack the separate `LINE6_CAP_IN_NEEDS_OUT` flag, and that
flag is handled elsewhere for other devices. The actual duplex test remains needed.
For a bounded diagnostic, permit a documented initial empty warmup window, report
its duration, and fail on interior missing data instead of silently shortening
the WAV or presenting inserted silence as measured hardware samples.
