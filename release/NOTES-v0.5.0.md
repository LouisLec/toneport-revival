# TonePort Revival 0.5.0 — experimental prerelease

Independent, open-source macOS software for the original **Line 6 TonePort UX2** (USB `0e41:4142`). This is an experimental release for Apple Silicon, not an official Line 6 product.

The app remembers the selected input and channel routing. Choose **Mic 1** and duplicate the first channel to hear the same microphone in both left and right channels. This is dual mono: it does not create a spatial stereo recording from one microphone.

The interface follows the macOS language preference with French and English translations.

The native interface includes textured front and rear UX2 illustrations, live software level meters and highlighted selected inputs. Highlights show the selected routing, not cable detection. Physical gain, output and headphone knob positions are not readable. The +48 V state remains **unknown**: use the hardware switch and indicator; the app does not infer phantom power from audio or connection status.

## Installation and compatibility

Download `TonePort-Revival-0.5.0-arm64.pkg`. The installer adds the app, a background USB service and a Core Audio HAL plug-in. Installation needs administrator access and briefly restarts Core Audio. Existing saved settings are retained. The installer does not automatically uninstall the original Line 6 software.

The build deployment target is macOS 13; hardware testing has only been performed on macOS 26.7.3. Earlier macOS versions and Intel Macs are not validated. Building the native interface requires Xcode / SDK 26 or newer.

The package is **unsigned and not notarized**; executable components use local ad-hoc signatures, not Developer ID signatures. macOS may block installation. No Apple notarization or production support is claimed.

## Validation and limits

A ten-second stereo USB capture completed at 44.1 kHz without transfer errors on the development UX2. Automated source tests and package checks do not replace listening tests. Full end-to-end testing of this release's installed Core Audio paths, hardware playback and physical needle behavior remains necessary. Amplifier simulation and effects are not included.

The release includes `SHA256SUMS` and a source archive generated from the release commit. After downloading both archives and the checksum file into one directory, verify them with `shasum -a 256 -c SHA256SUMS`. Corresponding source is also installed under `/Library/Application Support/TonePort Revival/Source`.

The project is GPL-2.0-only except where otherwise indicated; see `LICENSE`, `LICENSES` and `NOTICE`. No original Line 6 driver, firmware, DSP model, private recording or disassembly is distributed. Line 6 and TonePort are trademarks of their respective owners; this project is independent and is not endorsed by them.

## Maintainer publication

Commit the release changes on `main`, run `make package`, then run `sh tools/publish-github.sh --check` to compare the packaged source with the commit and prepare checksummed artifacts. `sh tools/publish-github.sh --publish` explicitly publishes to the public personal repository `LouisLec/toneport-revival` as the `v0.5.0` prerelease. It requires the active `gh` account to be `LouisLec`, refuses mismatched remotes or tags, and never force-pushes or replaces release assets. GitHub CI builds artifacts without installing or publishing them. Homebrew distribution is not part of this release.
