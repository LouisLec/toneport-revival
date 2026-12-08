# TonePort UX2 Revival Core Audio plug-in

`UX2HAL.c` implements the AudioServerPlugIn interface from the local Apple SDK.
`Info.plist` declares the CFPlugIn factory and the service's global Mach name.
There are no third-party library dependencies and no calls to the Core Audio
client HAL API from inside the plug-in.

Build and run the offline contract tests:

```sh
./driver/build.sh
```

Outputs: `build/TonePortRevival.driver`, `build/haltest`, `build/hal-factory-test`.
The script does **not** install the bundle or restart audio services. The parent
packaging workflow performs local signing/installation separately.

## Audio contract

- Stable device UID `io.toneport.revival.ux2`, box UID `io.toneport.revival.box`.
- Visible name: **TonePort UX2 Revival**.
- Acquired box, one device, one input stream and one output stream.
- Stereo interleaved Float32, 44100 Hz; USB conversion remains in the service.
- Fixed nominal callback size/zero timestamp period 512 frames.
- Input safety offset 1024 frames; output safety offset 4096 frames, deliberately
  larger than the engine's 64 ms USB queue. These are conservative prototype
  settings, not a low-latency claim.
- `ReadInput` indexes the input ring by the HAL input sample timestamp. It does
  not consume a shared cursor: multiple clients reading the same sample time get
  the same samples. Missing/stale stamps return silence.
- `WriteMix` accepts the already mixed HAL output using its output sample
  timestamp, sanitizes nonfinite values, and clamps to [-1,1]. It must not be used
  as a per-client mixing path. The advertised operation is WriteMix, not ProcessMix.
- Clock mapping comes from the hardware frame/host pair in shared memory. The
  bounded seqlock reader does not spin indefinitely. Zero timestamps are rounded
  down to 512-frame boundaries using the nominal rate for interpolation.
- Generation plus mapping serial forms the timestamp seed. Hardware reconnects
  use monotonically increasing ring indices (see `include/PROTOCOL.md`).

## IPC and real-time restrictions

A serial dispatch queue makes XPC attach requests, retries after service errors,
validates ABI/magic/capacity/rate/size/lock-free atomics, and polls connection status.
The anonymous mapping is received with XPC shared memory, not a filesystem name.
Published mappings stay alive until process exit so real-time callbacks cannot
access unmapped storage during reconnection. Old mappings are not republished.

`DoIOOperation`, `BeginIOOperation`, `EndIOOperation`, and `GetZeroTimeStamp` do not
allocate, acquire mutexes, send XPC, call the host, or perform file/USB I/O.
StartIO/StopIO maintain bounded per-client bookkeeping under a non-real-time mutex.
The device stays in the object tree while disconnected and reports alive=false;
notifications are delivered outside real-time audio callbacks. The plug-in does
not change the system default input/output.

## Validation performed

The harness verifies property existence, scopes, elements, sizes, UID translation,
class-filtered object enumeration, immutable format/rate rejection, reference
interface discovery, input duplication across clients, missing-frame silence,
output sanitization, stale ring stamp rejection, disconnect behavior, repeated
StartIO/StopIO, clock seqlock retry bounds, and generation seed changes.
A separate executable `dlopen`s the actual bundle, finds `UX2HALFactory`, queries
its driver interface and enumerates its device.

These tests **do not establish** successful loading by coreaudiod, XPC access from
its sandbox, microphone permission behavior in apps, audio playback/capture in
real apps, clock stability under sustained load, or audible signal quality. Those
remain integration/hardware tests. Initial offsets prioritize reliability over
interactive guitar-monitor latency.

Reference: Apple's local `CoreAudio.framework/Headers/AudioServerPlugIn.h` and
`AudioHardwareBase.h`, plus https://developer.apple.com/documentation/coreaudio/creating-an-audio-server-driver-plug-in.
The same in-process harness also passed an AddressSanitizer/UndefinedBehaviorSanitizer build (leak detection disabled for Core Foundation process globals).
