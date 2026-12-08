# UX2 physical knob position feedback

Checked 2026-12-08 against the known implementation and current Linux driver:
https://raw.githubusercontent.com/torvalds/linux/master/sound/usb/line6/toneport.c

No position readback was identified for Mic1 Gain, Mic2 Gain, Output or Phones.
The Linux mixer controls expose capture source and software monitor volume;
monitor_get returns cached volume_monitor, not the physical Phones position.
This absence is not proof against an undocumented firmware command. We have
not captured USB traffic while turning knobs under the official driver or
traced the hardware circuit. Do not claim that readback is absolutely impossible.

The current app illustrates physical knobs without claiming their position.
Live illustrated needles and bar meters use measured digital input peaks.
Input amplitude cannot independently identify the physical preamp gain: it also
varies with source loudness/distance. No inferred/fabricated knob motion added.
