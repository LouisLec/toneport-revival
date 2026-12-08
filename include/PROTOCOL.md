# Local service protocol v1

Mach service: `io.toneport.revival.service`, global launchd daemon. XPC dictionary requests:

- `op=status` -> `ok` bool, `state` string, `message` string, `source` string,
  `meterSource` string, `connected` bool, `generation` uint64, `inputErrors`
  uint64, `outputUnderruns` uint64, `inputPeakLeft/Right` double.
- `op=set-settings`, optional `source` (`mic`, `instrument`, `line`, `inst-mic`),
  optional `meterSource` (`input`, `output`, `off`) -> status fields. Values
  validated and atomically persisted before success. Missing keys retain values.
- `op=attach` -> `ok`, `memory` XPC shared-memory object, `abi` uint64.

No arbitrary paths/commands accepted. Service accepts root/current console user
for UI operations and root/_coreaudiod for attach. HAL connection uses
XPC_CONNECTION_MACH_SERVICE_PRIVILEGED and Info.plist AudioServerPlugIn_MachServices.
All shared mappings remain alive until process exit; HAL connects off realtime thread.

Service state/settings persist at `/Library/Application Support/TonePort Revival/settings.json`.
Factory default mic/input. A persisted user choice always wins on next start/reconnect.
App does not overwrite settings on startup. Anonymous mmap is passed over XPC.

Shared ABI: UX2Shared.h. 44100 Hz stereo Float32 rings, absolute frame stamps.
USB engine input frame timeline starts at 0 initially, then advances monotonically
by at least two ring capacities on reconnect, so old callback frames never match
new audio. Never memset live ring storage. Hardware
clock published with seqlock clock_seq, clock_frame exclusive and mach clock_host.
HAL must silence missing/stale frames; no allocation, locks, XPC in DoIOOperation.
HAL gets timing from shared clock pair and handles reconnect generation.
Output timeline is shared absolute frame units; engine implementation documents
its pipeline offset. Default input device remains present but reports alive=false
when the physical USB device is disconnected. System default is never changed.
