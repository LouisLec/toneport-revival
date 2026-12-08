# Local retirement of the original Line 6 driver

Inventory checked on 2026-12-08. This operation is separate from the TonePort
Revival installer. It never removes the replacement service or its settings.

## Exact official components

- `/Library/Extensions/Line6AudioUniversal.kext` — audio driver, package version 1.0.0.
- `/Library/Audio/MIDI Drivers/Line6MIDIUniversal.plugin` — MIDI driver, version 1.0.0.
- `/Library/PreferencePanes/Line6AudioMIDI.prefPane` — preference pane, version 3.72.

Receipt IDs: `com.line6.driver.toneport.pkg`, `com.line6.driver.midi.pkg`, and
`com.line6.application.l6audiomidiprefpane.package`. The toneport receipt reports
`tmp` as its installation location; the actual extension above was inventoried
rather than assuming the receipt-relative directory was the live location.
A bounded search of Applications, Application Support, LaunchDaemons,
LaunchAgents and HAL found no additional Line6-named component to retire.
No presets, licenses, recordings or unrelated audio products are targeted.

## Completed local backup

`/Users/louislec/toneport-revival-local-backups/line6-official-20261208-154404`

Approximately 2.1 MB. Contains three compressed ditto CPIO archives, the receipt
BOM/plist files, package information, and `manifest.json`. Every archive was
extracted into a temporary directory and compared against the original: file
SHA-256, path set, object type, modes, link targets and every original extended
attribute. macOS adds a provenance xattr during extraction; this new attribute is
allowed but original attributes must remain identical. Original uid/gid, flags
and nanosecond modification times are recorded as well. Ditto is requested to
preserve resource forks, extended attributes and ACLs. Unprivileged test
extraction cannot restore root ownership; it does not change archive metadata.

The backup is outside Git and must never be published: it contains proprietary
Line 6 binaries. No active original component has yet been removed.

## Commands

Read-only inventory and proposed action:

```sh
/Users/louislec/toneport-revival/tools/legacy-line6.sh --status
/Users/louislec/toneport-revival/tools/legacy-line6.sh --dry-run
```

Administrator retirement (must be executed by the user outside the agent's
restricted environment):

```sh
sudo /Users/louislec/toneport-revival/tools/legacy-line6.sh --remove
```

Before the first move, this creates and verifies a second backup in the
root-owned `/Library/Application Support/TonePort Revival/Legacy Backup`.
Then it moves the three exact original bundles into that directory's
`Originals` subdirectory, retaining their filesystem metadata. No recursive
system deletion occurs. It refuses to overwrite an existing backup. It leaves
package receipts in place to make restoration straightforward.

Restart macOS afterwards: moving an extension out of `/Library/Extensions`
does not guarantee an already-loaded/cached extension has stopped. The script
never unloads a live driver, rebuilds kernel collections, reboots the Mac, or
changes security settings.

Restoration uses only the fixed allowlist, validates the original manifests,
and refuses to replace an already-installed component:

```sh
sudo /Users/louislec/toneport-revival/tools/legacy-line6.sh --restore
```

Restart macOS afterwards. Verified archives remain available. If a move was
interrupted, the restoration operation handles the moved components and leaves
already-present originals untouched. A damaged or modified original is not
silently restored; retained archives permit manual recovery.

## Checks performed

- Shell syntax validation.
- Read-only `--status` and `--dry-run`.
- Actual backup, extraction and manifest comparisons for all three bundles.
- `--remove` as a normal user rejected before any filesystem mutation.
- No root removal or restoration was executed by the agent.
