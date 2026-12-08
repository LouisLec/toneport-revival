# Hardware results from user-run commands

## USB probe

User-run `ux2-probe --open` succeeds on macOS 26.7.3: USB descriptors, device open
and close. Agent execution fails creating the user client with 0xe00002be.

## Needle command

`ux2-meters --raw 32 64`: request returns success, user reports no visible movement.
This does not validate needle control. At this stage the capture subsequently
reported USB configuration 0 (unconfigured). Whether that explains the stationary
needles has not been tested.

## Capture micro-01.wav

Stopped before initialization: active USB configuration was 0. No audio frames.
Fix implemented: activate configuration 1 when 0; read back to verify; enumerate
interfaces only afterward. Configuration 1 remains active after the test.

## Capture micro-02.wav

Verified by user log: configuration 1 activation, interface 0 opening, alt2,
OUT endpoint1/max180 and IN endpoint2/max188, time synchronization, enable,
microphone source selection, async source creation and bus-frame retrieval all
succeed. First reported IN frame has status 0xe00002e7 (`kIOReturnUnderrun`) and
actual length 0. The current program aborts on this immediately. WAV has 0 frames.

This is no received audio payload, not a received stream containing silent PCM.
Microphone phantom-power state cannot be inferred. Possible missing OUT stream or
startup delay is being investigated; neither is proven by this single packet.

## Next experimental version (not yet run on hardware)

Silent OUT and IN are scheduled on the same USB frames, with OUT submitted first.
OUT alternates 176/180-byte packets using an absolute 44.1kHz accumulator. Up to
500 initial empty IN packets are tolerated; empty packets after data begins fail
the capture. The run reserves 500 extra USB frames for startup and writes at most
the requested WAV duration from real samples, never padding gaps with invented
silence. Packet diagnostics are printed even if no valid capture is produced.
Offline cadence, startup/gap, packet packing and WAV checks pass.

## Capture micro-03.wav — first successful USB transport

User-run silent duplex test: 10,500 nonempty IN packets, zero empty packets and
zero IN/OUT packet or transfer errors. Payload 1,852,200 bytes over 10.5 seconds,
exactly 44,100 stereo PCM16 frames per second on average. Packet lengths begin
176,176,176,176,180,176,176,176 bytes. WAV is trimmed to requested 441,000 frames
(10 seconds). Configuration, interface, initialization and close all succeed.

Local file analysis: left peak -42.4 dBFS / RMS -60.3 dBFS, right peak -84.3 dBFS /
RMS -93.0 dBFS; no rail samples. Nonzero data is present, stronger on the left.
Audible microphone identification and phantom-power status remain unverified.
No device LED or needle observation has yet been reported for this test.

This verifies the short USB capture transport on this machine. It does not yet
verify sustained duplex operation, arbitrary output playback, metering, or a
Core Audio device. Silent OUT is now experimentally associated with successful
capture; the previous IN-only test failed at its first empty packet, so strict
hardware dependency is not proven independently of the changed startup handling.
