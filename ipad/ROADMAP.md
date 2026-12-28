# iPad Orca roadmap

**Current version · 0.0.7 (build 7) — cross-vendor profile selection verified on the host**

**Next print milestone · 0.1.0 — first successful print from an iPad-generated file**

Our goal is to take an STL from the Files app on an iPad, slice it locally and print it on a Bambu Lab A1. The entire slicing and export process must work offline.

## Version milestones

Each version number corresponds to the milestone below. Record verification in the [engineering log](DEVELOPMENT_STATUS.md). A successful build alone does not change the app version.

| Version | Milestone |
| --- | --- |
| 0.0.3 | Import an STL and preview geometric cross-sections in the prototype. |
| 0.0.4 | Integrate the OrcaSlicer engine into iPad Orca through the Swift/C++ bridge. |
| 0.0.5 | Build and link the original OrcaSlicer C++ engine for iPadOS arm64. |
| 0.0.6 | Slice locally with the original engine and browse the resulting toolpaths layer by layer. |
| 0.0.7 | Select and apply compatible printer, filament and process profiles across manufacturers. |
| 0.0.8 | Implement touch and Apple Pencil controls. Export G-code offline and validate it against desktop output and printer limits. |
| 0.0.9 | Install and launch the signed app on a physical iPad. Inspect a model in Metal and verify the workflow with touch and Apple Pencil. |
| 0.1.0 | Complete a physical print on the reference Bambu Lab A1 using G-code generated entirely on the iPad, without desktop re-slicing. |

## Desktop profile import

The [desktop package importer](orcapad/README.md#desktop-packages) now stages multiple files for review. Host tests cover A1 and MK4 round trips with generated archives. Embedded printer bed textures and models follow the reviewed printer selection. Printer packages support multiple compatible user filament and process presets, with optional artwork. Both the iPad bridge and the original OrcaSlicer importer accepted the A1 and MK4 packages on the host. Independent desktop exports, Metal appearance, Files and iCloud Drive validation remain open. The earlier single-file, legacy INI and vendor folder paths remain available.

- Check real OrcaSlicer desktop exports and reuse the original import routines for `.orca_printer`, `.orca_filament` and ZIP profile archives. Allow selecting multiple printer, filament and process presets in Files, including iCloud Drive.
- Preview the profiles and report missing dependencies or incompatible settings. For name conflicts, offer Skip, Rename or explicit Replace. Keep system presets intact and preserve user data on cancellation or failure.
- Test malformed archives, duplicates and missing parent presets. Import desktop examples from two manufacturers, restart, reselect the saved profiles and compare their effective settings with desktop OrcaSlicer.

## Existing prototype

The prototype imports STL models and previews individual layers, walls, solid surfaces, internal bridges and Gyroid infill. It estimates material use and travel. 

The [engineering log](DEVELOPMENT_STATUS.md) records local tests and open issues. The [desktop comparison](validation/DESKTOP.md) measures a cube, pyramid, step and hollow part against OrcaSlicer. Those measurements cover selected geometry and material estimates. Physical print quality remains unverified.

## OrcaPad integration

Our selected baseline is [bally199/OrcaPad at 7e5e564a](https://github.com/bally199/OrcaPad/tree/7e5e564a063a2d63226db25960a82c1b5247d181) from `dev/orca-2.5.3`, derived from [iSteeb/OrcaPad](https://github.com/iSteeb/OrcaPad). The [offline build](orcapad/README.md) applies a small client patch to a temporary copy. Its pinned engine is [OrcaSlicer 2.5.4](https://github.com/OrcaSlicer/OrcaSlicer/tree/74449c731fb5ebcbb13dd950aa2016feef83a76c) with bridge ABI 45. The branch name predates that engine update. No earlier pull requests need replaying.

Reuse the native SwiftUI client, Metal viewer, Swift/C++ bridge, OrcaSlicer engine and printer, filament and process profiles across manufacturers. The A1 is our first physical test printer. Keep OrcaSlicer’s English menus and adapt the [interface concept](docs/ui-preview.png) for fingers and Apple Pencil.

The [iPad workflow](../.github/workflows/ipad.yml) produced a [verified unsigned arm64 archive](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51905800954) with Xcode 26.6. The [0.0.5 archive](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51928048495) confirmed build 5. The [signed device check](orcapad/README.md#signing-and-device-checks) for 0.0.9 covers installation, launch and the Metal model view. Versions 0.0.6 through 0.0.8 can be verified with focused tests before hardware is available. Keep experimental plugins and network services outside this offline path.

Target one arm64 build for iPadOS 17 and later. Validate the M1 iPad Pro first, then A14 with 4 GB and A16 with 6 GB. These are test targets. Check narrow windows, landscape, portrait, Pencil, mouse, trackpad and keyboard. Measure memory pressure and thermal state before tuning preview caches and scheduler limits. Preserve geometry and print settings.

The [Release harness](orcapad/README.md#release-comparison) prepares all five models and the A1 settings. The [Linux host comparison](orcapad/HOST_RESULTS.md) covers all five models. Review the critical warnings, then compare the same inputs on desktop and physical iPad hardware. The [sanitizer findings](DEVELOPMENT_STATUS.md#2026-12-26--threadsanitizer-findings) need separate investigation. Keep the device launch independent of the full benchmark suite. Track remaining functionality against [PARITY.md](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/PARITY.md).

On a signed device, run the [touch, profile and preview checks](orcapad/README.md#touch-and-pencil-checks) and [check offline export](orcapad/README.md#offline-export-checks) independently of layer browsing. Verify local export and readback with [1000C001](orcapad/README.md#inspect-a-bed-temperature-warning) as the sole critical warning. Keep the temperature review open. Confirm that other critical warnings and stale results still prevent export. Validate a separate clean single-plate export against desktop commands and printer limits.

## Reference setup for 0.1.0

| Component | Target |
| --- | --- |
| App | Native iPadOS app on Apple silicon, tested on an M1 iPad Pro |
| Interface | Touch controls with OrcaSlicer's English menu structure and option names |
| Printer | Bambu Lab A1 with a 0.4 mm nozzle and Textured PEI Plate |
| Filament | Bambu PLA Basic, single color, no AMS |
| Process | 0.20mm Standard @BBL A1 with 15% Gyroid |
| Model | STL that can print without supports |
| Output | Printable `.gcode` exported locally to Files through the original C++ libslic3r pipeline |

## What remains before release

- [ ] Run a signed build on the reference iPad. Import an STL and inspect layers, travel and material estimates. Record the device, iPadOS version and build.
- [ ] Compare original engine output with desktop OrcaSlicer using matching profiles and the existing geometry fixtures.
- [ ] Verify extrusion, retraction, motion limits, cooling and A1 start and end sequences in the original exporter.
- [ ] Export the file offline on the iPad. Compare the output with desktop OrcaSlicer and check the printer limits and machine commands before testing.
- [ ] Obtain the user's confirmation of a successful A1 print from that file without desktop re-slicing. Development and validation must never connect to a printer or send a job.

Development builds remain in the 0.0.x series until the print succeeds. A signed launch is an intermediate checkpoint.

## Beyond 0.1

Future work includes supports, AMS Lite and multicolor printing, network transfers, Bambu Cloud sign-in and remote control. These features are outside the first print milestone.

## How to help

Start with the [build guide](orcapad/README.md) and [next checks](DEVELOPMENT_STATUS.md#next-checks). For a geometry discrepancy, include a shareable model, profile settings, layer number and the corresponding desktop and iPad measurements.
