# iPad Orca roadmap

**Current source · 0.1.0 (build 12) · OrcaSlicer 2.5.5**

The [signed arm64 build with Desktop 2.5.5](DEVELOPMENT_STATUS.md#008--build-10--desktop-255) passed on 31 December. The [M1 device check on build 11](DEVELOPMENT_STATUS.md#m1-device-check--pyramid-gyroid--build-11) confirmed the offline workflow and recorded travel and filament totals. [Build 12](DEVELOPMENT_STATUS.md#010--build-12) is the local 0.1.0 build.

**[First A1 print completed](DEVELOPMENT_STATUS.md#first-a1-print) · 30 December 2026**

The first local iPad export printed successfully on the reference A1. The 0.1.0 print criterion is met. The device workflow and validation checks below remain open before release.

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

## Desktop changes to evaluate

Review of 21–28 December 2026 through [bc5e6a34](https://github.com/OrcaSlicer/OrcaSlicer/commit/bc5e6a34875e5db9d1cdcadb273df85731326eb9). The [fork comparison](https://github.com/michl4488/OrcaSlicer-iPad/compare/62cbe00d1ace0c4bc27f5070ad908f78fe54a5b8...OrcaSlicer:bc5e6a34875e5db9d1cdcadb273df85731326eb9) covers 60 desktop commits. This review used the previous 2.5.4 engine. Check that engine and the staged client before applying any fix. See the [engineering log](DEVELOPMENT_STATUS.md) for host results and outstanding device checks.

### First pass before export validation

1. **Keep user profiles intact · host verified** [#17936](https://github.com/OrcaSlicer/OrcaSlicer/commit/ace809824fadcadf01fb5b440a3660b4d930f806). Load an invalid preset alongside a valid one, restart and verify the original JSON and info files survive byte for byte. Test failed imports and rollback. Check linked backup handling [#18509](https://github.com/OrcaSlicer/OrcaSlicer/commit/f4ad3afa9bd7c9a177681e2cc68174950eaef927) only if the app uses that path.
2. **Prevent a slicing crash · host verified** [#18279](https://github.com/OrcaSlicer/OrcaSlicer/commit/2d431a9606804cb17c07810ca33739a7c9acf27b). Exercise a raft with combined infill, 0.25 mm layers and a 0.20 mm combination limit. Check the boundary and a control without a raft.
3. **Check printed paths · host verified** [#18675](https://github.com/OrcaSlicer/OrcaSlicer/commit/07a536bc23763bc1cf8b17f714aa0ae3cb6399dc), [#18530](https://github.com/OrcaSlicer/OrcaSlicer/commit/c3dcbbfa9153b5770747e4c78291a113e12c2e76), [#18621](https://github.com/OrcaSlicer/OrcaSlicer/commit/8d1f7b8ea95c3294a77e7827cdf95d067dcf0cd8). Test solid infill against Arachne walls, top fill across modifiers and bridges between thin walls with extra overhang perimeters. Compare contours, gaps and overlaps against the upstream cases.
4. **Verify output and cooling · host verified** [#18658](https://github.com/OrcaSlicer/OrcaSlicer/commit/dce2cf81535b929d789e766c23a4addd155af958), [#18599](https://github.com/OrcaSlicer/OrcaSlicer/commit/15cba7c8e49d787b4c0f152519bd4d74741161b0), [#18593](https://github.com/OrcaSlicer/OrcaSlicer/commit/510c646234ca5705c13d3edae25a9eca82a0d21a). Check disabled M73 with multiple pauses, fan commands in both wall directions and staggered seams for each wall order. Keep the A1 reference as a control.
5. **Check packaged profiles · Mini 1 host verified** [#18555](https://github.com/OrcaSlicer/OrcaSlicer/commit/47d7c500b669b5899b10a5339d8a50df0db8160f). If the affected LulzBot Mini 1 preset ships, prioritize its end-of-print extrusion correction before validating that printer. Check actual extrusion mode offline. This older change is outside the 60-commit comparison.

### Follow-up by applicability

- **Host verified** Support regeneration after wall changes [#18618](https://github.com/OrcaSlicer/OrcaSlicer/commit/ee475e20f304b3e564055f381556124cd6728708) and bridge startup with a blocked log directory [#18367](https://github.com/OrcaSlicer/OrcaSlicer/commit/8c5d175da33bc92ed3635bf4fb3013746c5cc807). The desktop GUI file sink is absent from the offline client.
- **Host verified** Belt-printer plate offsets [#18602](https://github.com/OrcaSlicer/OrcaSlicer/commit/66d8fa2c51666c450dedd47b4f5ba9d31ee7f9b7) for fresh plate slices on both tilt axes.
- **Host verified** Belt-printer export boundaries [#17435](https://github.com/OrcaSlicer/OrcaSlicer/commit/ac2526893f68670b21a3017d86219627cf7d680f) for supported XY mappings and multi-row plate assignment in the bridge.
- **Not applicable to this pin** Native painted modifier links [#18078](https://github.com/OrcaSlicer/OrcaSlicer/commit/ac5d7452b9ae5d10a09339ec09934c8ad20192bb) require a newer model representation.
- **Bridge verified, UI pending** G-code navigation [#17171](https://github.com/OrcaSlicer/OrcaSlicer/commit/1d61570d4dd61b2260f0b564fa1885c902afe045) uses engine line IDs, the SwiftUI reader and Metal cursor.
- Check calibration paths [#18611](https://github.com/OrcaSlicer/OrcaSlicer/commit/a1659f14d620a77fa90492788ea9fba816c4b909) and [#18469](https://github.com/OrcaSlicer/OrcaSlicer/commit/fa640fa19fd0e7f86d113ae7685d8c3fb1cb9d47) when calibration work resumes.
- **Import guarded** Full-overhang speed [#18556](https://github.com/OrcaSlicer/OrcaSlicer/commit/a20ecef6567a87dbeff143cbc460660e27ece739) requires newer speed logic. Review skips unsupported overrides on the pinned engine. Revisit the process schema and toolpath speeds together when upgrading the engine.
- **Host verified** Generic POM [#18752](https://github.com/OrcaSlicer/OrcaSlicer/commit/bc5e6a34875e5db9d1cdcadb273df85731326eb9) uses the existing POM material type and system picker. Check the picker on iPad.

For each item, record applicability, source commit, focused test and outcome in the engineering log. Reproduce first, port only the necessary upstream change with attribution and verify it against the original failure. Track intentional differences from stock 2.5.5. Keep the engine pin, ABI and existing build schedule unless separately reviewed.

## Desktop profile import

The [desktop package importer](orcapad/README.md#desktop-packages) now stages multiple files for review. Host tests cover A1 and MK4 round trips with generated archives. Embedded printer bed textures and models follow the reviewed printer selection. Printer packages support multiple compatible user filament and process presets, with optional artwork. Both the iPad bridge and the original OrcaSlicer importer accepted the A1 and MK4 packages on the host. Independent desktop exports, Metal appearance, Files and iCloud Drive validation remain open. The earlier single-file, legacy INI and vendor folder paths remain available.

- Check real OrcaSlicer desktop exports and reuse the original import routines for `.orca_printer`, `.orca_filament` and ZIP profile archives. Allow selecting multiple printer, filament and process presets in Files, including iCloud Drive.
- Preview the profiles and report missing dependencies or incompatible settings. For name conflicts, offer Skip, Rename or explicit Replace. Keep system presets intact and preserve user data on cancellation or failure.
- Test malformed archives, duplicates and missing parent presets. Import desktop examples from two manufacturers, restart, reselect the saved profiles and compare their effective settings with desktop OrcaSlicer.

## Existing prototype

The prototype imports STL models and previews individual layers, walls, solid surfaces, internal bridges and Gyroid infill. It estimates material use and travel. 

The [engineering log](DEVELOPMENT_STATUS.md) records local tests and open issues. The [desktop comparison](validation/DESKTOP.md) measures a cube, pyramid, step and hollow part against OrcaSlicer. Those measurements cover selected geometry and material estimates. The [printed cube](DEVELOPMENT_STATUS.md#first-a1-print) used the active OrcaPad integration.

## OrcaPad integration

Our selected baseline is [bally199/OrcaPad at 7e5e564a](https://github.com/bally199/OrcaPad/tree/7e5e564a063a2d63226db25960a82c1b5247d181) from `dev/orca-2.5.3`, derived from [iSteeb/OrcaPad](https://github.com/iSteeb/OrcaPad). The [offline build](orcapad/README.md) applies a small client patch to a temporary copy. The separate engine pin is [OrcaSlicer 2.5.5](https://github.com/OrcaSlicer/OrcaSlicer/tree/3c88cf761ea11187b6b7fb48b2e0dd85ddf8a49a) with bridge ABI 45. The branch name predates that engine update. No earlier pull requests need replaying.

Reuse the native SwiftUI client, Metal viewer, Swift/C++ bridge, OrcaSlicer engine and printer, filament and process profiles across manufacturers. The A1 is our first physical test printer. Keep OrcaSlicer’s English menus and test the [Prepare view on iPad](docs/ui-preview.png) with fingers and Apple Pencil.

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

Start with the [Mac mini handoff](MAC_HANDOFF.md). The [stock A1 host test](orcapad/HOST_RESULTS.md#stock-a1-slice-and-package-regression-2026-12-30) confirmed all four motion references. The [Pyramid follow-up](orcapad/HOST_RESULTS.md#pyramid-local-export-and-readback-after-timelapse-review) completed the fourth host package round trip. See the [physical iPad and desktop GUI results](DEVELOPMENT_STATUS.md#first-a1-print) separately from the host tests.

- [x] Launch the signed app on the reference M1 iPad Pro and export locally.
- [x] Record the signed build 7 launch on the M1 iPad Pro (aeb4fd07, iPadOS 27.3.1).
- [x] Install the signed 2.5.5-based build 10 on the M1 and confirm the installed version.
- [x] Confirm the signed 2.5.5-based workflow on the M1 iPad. The [acceptance record](DEVELOPMENT_STATUS.md#m1-workflow-acceptance-record--1-january-2027) lists the available evidence for the source revision, Metal rendering, touch and Pencil edits, layers, travel and material estimates. The maintainer confirmed that device testing is complete for build 10.
- [x] Compare four iPad exports against the [independent Mac 2.5.4 CLI](orcapad/HOST_RESULTS.md#m1-ipad-exports-and-mac-desktop-controls). All 398 layers matched on motion, heights and filament. Stock CLI acceleration and progress still differ. The [emitted conditional XY scripts](orcapad/HOST_RESULTS.md#a1-conditional-layer-scripts) match the pinned Cube template. Firmware behavior and thermal review remain open.
- [ ] Record Timelapse on the next maintainer-operated A1 test print and document the observed result. The [M1 device check](DEVELOPMENT_STATUS.md#m1-device-check--pyramid-gyroid--build-11) confirms warning display and export gating. The [Desktop GUI comparison](orcapad/HOST_RESULTS.md#pyramid-gyroid-comparison--1-january-2027) covers local export, and the [profile check](orcapad/HOST_RESULTS.md#a1-textured-pei-profile-check) accounts for the shared bed warning.
- [x] Compare four iPad exports with the Mac GUI.
- [x] [Open four iPad sliced archives in Mac 2.5.4](DEVELOPMENT_STATUS.md#mac-desktop-readback-of-ipad-sliced-plates) and check the extracted G-code and profiles.
- [x] [Account for all 1,429 acceleration differences and verify the Mac GUI files](orcapad/HOST_RESULTS.md#m1-ipad-exports-and-mac-desktop-controls). All four iPad motion streams also matched the independent arm64 Mac 2.5.4 CLI.
- [x] Confirm a successful A1 print using the iPad export without desktop re-slicing.

Development and automated validation must never connect to a printer or send a job.

## Beyond 0.1

### Optional Orca Cloud preset sync

For 0.2.0, extend [OrcaPad’s native Swift sync](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/Sources/OrcaPad/App/AppEnvironment%2BCloud.swift). Use [Orca Mobile by angelo-hub](https://github.com/angelo-hub/orcaslicer/tree/27e37d759cad2987abee6a76a63b47e1e26c177b/mobile/apps/orca/lib/cloud) as a protocol and behavior reference. Keep SwiftUI, the existing C++ preset engine and the native iOS runtime. Local slicing, profile management and export must remain available without an account.

1. Verify service terms and desktop compatibility. Offer opt-in sign-in, Keychain session storage and separate local and per-account preset folders. Start with a manual sync preview.
2. Sync user printer, filament and process presets in both directions. After opt-in, sync on foreground and after saves or deletions. Keep a **Sync now** action and retry pending changes after reconnecting.
3. Ask before resolving conflicting edits or a deletion against a modified copy. Preserve local changes on incomplete responses, authentication failures and account switches. Test these cases with fixtures, then verify round trips with desktop OrcaSlicer using a dedicated test account.

### Other plans

Future work includes supports, AMS Lite and multicolor printing, network transfers, Bambu Cloud sign-in and remote control. These features are outside the first print milestone.

## How to help

Start with the [build guide](orcapad/README.md) and [next checks](DEVELOPMENT_STATUS.md#next-checks). For a geometry discrepancy, include a shareable model, profile settings, layer number and the corresponding desktop and iPad measurements.
