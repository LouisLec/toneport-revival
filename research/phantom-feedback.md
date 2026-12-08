# TonePort UX2 front-panel feedback investigation

Investigated 2026-12-08. Read-only inspection; no USB requests or hardware experiments performed for this investigation.

## Result

No supported UX2 USB readback for the physical +48 V switch or physical knob positions has been established. The UI must show **48 V: unknown — check the physical switch/LED** rather than an illuminated indicator inferred from the microphone selection. This is a limit of the evidence, not proof that undiscovered firmware telemetry is impossible.

The selected input can be represented graphically from the application's source/routing configuration. A selected socket is not a detected cable, and a requested configuration is not proof of hardware application while disconnected.

## Evidence

- The [Linux TonePort driver](https://raw.githubusercontent.com/torvalds/linux/master/sound/usb/line6/toneport.c) exposes source selection and software monitor volume; no phantom or knob-state readback. Its source getter returns cached software state. Its LED control applies to GuitarPort/TonePort GX, not the UX2 phantom indicator.
- The [official GearBox manual](https://l6c-acdn2.line6.net/data/6/0a060b316ac34f0593bf82135/application/pdf/GearBox%203.7%20User%20Manual%20%20%28%20Rev%20C%20%29.pdf) describes the UX2 physical phantom switch. The [vendor phantom-power article](https://kb.line6.com/pod-studio-toneport-phantom-power-explained) describes power on the XLR inputs, without documenting USB state feedback.
- Existing locally archived original-driver symbols (`audio-all-symbols.txt`, `line6-arm64e-symbols.txt`) and ARM64 disassembly yielded no `phantom` or `48V` symbols. Symbol absence alone does not establish hardware impossibility.
- In the archived disassembly, `com_line6_driver_ktpconfig::GetInputSelection` at `0x3a910` simply copies the object byte at offset `0x130` to its output and returns zero. This is cached selection, not a physical-switch readback.
- Generic `L6FeatureHandlerBase::GetHWInput` at `0x4688c` and `0xb7900` returns the constant `0x80000005` without USB access. A separately implemented `L6FeatureHandlerUX8::GetHWInput` belongs to UX8; it is not evidence that the original UX2 supports the same telemetry.
- The startup status read (`0x12`) in our engine is used to wait for initialization readiness. It has not been identified as a phantom-state register and must not be interpreted as one.
- Audio activity or silence cannot establish phantom state: source type, microphone requirements, gain, cabling and routing all affect audio independently.

## Front-panel input highlighting

| Capture source | Safe physical-source indication |
| --- | --- |
| Microphone | Mic inputs; Mic 1 for the Mic 1-to-both route, Mic 2 for the Mic 2-to-both route, both for the stereo pair |
| Instrument | Instrument NORM/PAD group; no evidence of socket occupancy detection |
| Line | Rear line-input group, with selected channel if the route specifies it |
| Inst & Mic | Instrument group plus **Mic 1**, not both microphone sockets |

The [official GearBox MIDI controllers guide](https://line6.com/media/support/toneporthelp/GearBox3_MIDI_Controllers.pdf), page 8, explicitly calls the mixed source **Inst & Mic 1**. The precise raw USB left/right channel assignment for this mixed source was not independently established here; do not make a per-channel socket claim for it without further evidence.

The user's reported Mic 1 appearing on the left and the earlier local microphone capture support the microphone pair's existing Mic 1/left, Mic 2/right UI mapping. This is not a new loopback validation of both sockets. Normal and pad are alternative instrument input sockets, not independently selectable USB sources in the known source table.

## Future research boundary

A real 48 V indicator would require a documented/read-only UX2 status field and an observed correlation with the physical switch, with microphone/cabling controlled. No candidate register is supported strongly enough to add polling now. Retain the unknown state until such evidence exists; do not substitute a manual checkbox or signal-strength heuristic for hardware feedback.
