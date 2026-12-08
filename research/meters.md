# TonePort UX2 meters: static analysis of installed Line 6 extension

## Evidence and scope

Read-only analysis, 2026-12-08, of installed `Line6AudioUniversal.kext/Contents/MacOS/Line6AudioUniversal`, arm64e slice, version 1.0.0. Parent recorded binary SHA-256 `13decc79a845bb2a112b514668eba2d2b524383e551cac7aa3cba9311636c35e`.

Tools: Xcode `nm`, `c++filt`, `llvm-objdump --macho --arch=arm64e --disassemble`. The binary retains descriptive C++ symbols. This is disassembly plus manual interpretation, not recovered original source or automatic high-level decompilation. No hardware commands were issued by this analysis.

Focused evidence: [meters-focused-disassembly.txt](meters-focused-disassembly.txt). Full local artifact: [meters-disassembly-arm64e.txt](meters-disassembly-arm64e.txt). Demangled symbol inventory: [meters-symbols.txt](meters-symbols.txt).

All addresses below are static addresses in the arm64e Mach-O, not runtime addresses.

## Exact needle request

`L6MeterRenderMac::SetUSBMeters(unsigned char, unsigned char)` at `0x5dc9c` constructs an `IOUSBDevRequest` and calls `com_line6_kusbinterface::DeviceRequest` at `0x5dcd8`.

| USB setup field | Value |
|---|---|
| bmRequestType | `0x40` (vendor, device, host to device) |
| bRequest | `0x67` |
| wValue | `0x0601` |
| wIndex | `firstByte | (secondByte << 8)` |
| wLength | `0` |
| pData | NULL |

Evidence: `0x5dcb4–0x5dcbc` packs `0x06016740` at the request beginning; `0x5dcc0` inserts the second parameter into bits 8..15 of the first; `0x5dcc4` stores that halfword at request offset 4; subsequent stores zero length and data. Parameters are the two meter needle values; left/right assignment inferred from their calling order and must be visually checked on hardware.

This establishes a concrete meter command independent of the unverified `0x80c6` claim on OpenL6's page. Do not send that address as a needle command.

## Clip LED request

`L6MeterRenderMac::SetUXLED(unsigned char)` at `0x5dc40` builds the same request except `wValue=0x0201`, `wIndex=code`.

`UpdateNeedlesAndLEDs` (`0x4fbf4`) computes `code = 1 + leftClipBit + 2*rightClipBit`. It holds each detected clip flag for a counter initialized to 66 render calls (`0x4fc24`, `0x4fc38`). Thus codes 1..4 correspond to none/first/second/both clip flags in this caller. Physical LED identification remains a hardware check. Avoid confusing this with GuitarPort's different `SetGPLED` command encoding.

## Level-to-needle mapping

The host computes needle positions from two `_L6LvlMeterStruct` records, not by merely asking the UX2 to select a measured source. Each record appears to be 8 bytes: clip byte at offset 0, float level at offset 4. The float is used as dB in the following rendering function.

`L6MeterRenderMac::UpdateNeedlesAndLEDs` (`0x4fbf4–0x4fdc0`) is equivalent, for ordinary finite nonpositive dB values, to this per-channel mapping:

```text
q = -120 * powf(dB / -120, 0.7070000171661377)
if q > -40:
    raw = (q + 40) * (calMax - calMid) / 40 + calMid
else:
    raw = (q + 80) * calMid / 40
needle = truncate(clamp(raw, 0, calMax))
```

Constants are directly visible in instructions: `0xc2f00000` (-120), `0x3f34fdf4` (~0.707), `0xc2200000` (-40), `0x42200000` (40), `0x42a00000` (80). A new implementation should explicitly handle NaN, infinity and positive dB input rather than reproduce undefined edge behavior.

`SetCalibration` (`0x4fa3c`) accepts four bytes in order `firstMid, firstMax, secondMid, secondMax`. Constructor `L6MeterRenderMac::L6MeterRenderMac` at `0x5d57c` stores `0xff80ff80` at object offset `0x28`: fallback bytes are **128, 255, 128, 255**. It then derives slopes through `InitFloats`.

`com_line6_audio::GetUX2Calibration` (`0x153c8`) obtains actual unit calibration through `com_line6_driver_sharedxt`, a 12-byte transaction beginning `05 82 04`, and passes response bytes 3..6 to `SetCalibration` at `0x15548`. The underlying read protocol and error/fallback behavior have not been fully resolved here. Do not treat this transaction prefix as a complete USB setup packet or issue guessed EEPROM writes.

## Source selection happens on host

`L6KLevelMeterServer::SelectHWMeters(unsigned char,unsigned char)` (`0x60d2c`) checks each value is <=29 and stores indices at object offsets `0x100`, `0x101`. `UpdateMeters` (`0x60b40`) polls DSP/driver meters, then selects the two 8-byte records by these indices (`0x60bdc–0x60bec`) and invokes the rendering path.

Implication: our input/output meter choice can be implemented by selecting which PCM stream supplies levels, then periodically sending needle bytes. Exact correspondence of original indices 0..29 to software labels is not yet resolved and is not required for independent input/output metering.

`com_line6_driver_meter::timerFired` (`0x5ce40`) rearms a timer with argument 30000 at `0x5ced4`. The virtual method's unit has not been resolved; 30 ms is plausible if this is a microsecond setter but must not be presented as confirmed.

## Input selection corroboration

`com_line6_driver_ktpconfig::SelectInput` (`0x3a5d4`) creates a vendor request beginning `40 67 01 00 00 00 00 00`, then replaces byte 3 with a selector (`0x3a820`) before passing it to `ControlRequestWithBuffer` (`0x3a830`). Branches set selectors `8`, `9`, `10`, `11`, yielding `wValue` values `0x0801`, `0x0901`, `0x0a01`, `0x0b01`. These corroborate the Linux source-selection commands. It also calls additional sharedxt functions around this request; the proprietary full routing setup is more elaborate than a single selector. Mapping of its 15 UI input options is not yet decoded.

## Suggested validation sequence

1. Add an explicit opt-in meter diagnostic command using only `0x0601`, initially low positions, with return-to-zero cleanup.
2. Verify each physical needle independently to establish channel order.
3. Implement stream-derived levels with the default mapping above, keeping actual calibration acquisition a separate task.
4. Verify LEDs independently using codes 1..4; return to code 1 afterward.
5. Meter activity alone proves control transport only, not functioning audio streaming or correct Core Audio integration.

No firmware patching, binary modification, extension installation or security changes are needed for this meter-protocol experiment.
