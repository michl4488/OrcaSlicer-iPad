# iPad Orca development status

## 0.1.0 · Build 12

The local release build uses OrcaSlicer 2.5.5 and includes the explicit grey disabled state for Save to Files in the Timelapse review. The [A1 profile check](orcapad/HOST_RESULTS.md#a1-textured-pei-profile-check) confirmed that both Pyramid exports use the pinned filament profile's bed targets and reproduce its warning threshold. The next maintainer-operated A1 test print will include a Timelapse recording. The first A1 print ran with Timelapse disabled.

## 0.0.8 · Build 11

Preview Summary and [Device check](orcapad/README.md#record-a-device-test) share the travel distance, filament length and mass. Travel uses the existing segment pass. The report admits only the current local single-plate job. An external file or different job cannot unlock the manual observations. Tests cover missing density on a used tool, unused tools, invalid coordinates, stale jobs, external previews and the difference between displaying a value and confirming it on hardware.

## 0.0.8 · Build 10 · Desktop 2.5.5

The [2.5.5 integration](https://github.com/michl4488/OrcaSlicer-iPad/commit/40efe39d8c3bb679b7834cfe6d2dd4fd89264abb) uses [OrcaSlicer 3c88cf76](https://github.com/OrcaSlicer/OrcaSlicer/tree/3c88cf761ea11187b6b7fb48b2e0dd85ddf8a49a) for the device, simulator and Linux host sources. OrcaPad stays at 7e5e564a with bridge ABI 45. The desktop catalog contains 15,641 JSON files. The staged app has 15,643 including the two POM profiles. The expanded reference A1 machine, process and filament settings are unchanged. The [build guide](orcapad/README.md#desktop-regressions) lists the retained iPad changes.

On 31 December 2026 the [signed device build](https://github.com/michl4488/OrcaSlicer-iPad/commit/2bd5d50225c967ecab2dc05230b41423db37e614) passed with Xcode 27.3 for arm64 iOS 17. The previous XCFramework failed the fingerprint check as expected. The incremental build reused 274 verified external dependency objects and compiled 225 objects, including the complete slicer and bridge source selection. A subsequent project generation verified the new framework against the final source inputs. The Release app passed signature, source revision, device family, 2.5.5 version, A1 limits, settings and packaged catalog checks.

All 58 offline tests, 684 export cases and 129 Swift syntax checks passed. The Prepare settings now follow the 2.5.5 extruder height and retraction bounds and belt guidance. The layout extractor found 378 process, 120 filament and 132 machine options.

Prior device results below describe the previous engine. On 31 December the M1 iPad Pro was updated from build 9 to the signed build 10. The device reported 0.0.8 (10) after installation. At that point, physical launch, Metal, touch, Pencil, new on-device slices and a matched Desktop 2.5.5 comparison were pending.

### M1 workflow acceptance record · 1 January 2027

The maintainer confirmed the signed 2.5.5 workflow on the M1 iPad Pro. The local installation log records 0.0.8 (10) on 31 December 2026. The signed app's metadata identifies [revision `2bd5d502`](https://github.com/michl4488/OrcaSlicer-iPad/commit/2bd5d50225c967ecab2dc05230b41423db37e614). The [build script at that revision](https://github.com/michl4488/OrcaSlicer-iPad/blob/2bd5d50225c967ecab2dc05230b41423db37e614/ipad/orcapad/build.sh) sets build 10, embeds the build checkout's source revision and verifies the Desktop 2.5.5 pin `3c88cf76`. The workflow test date, iPadOS version and source revision displayed in About during the run are not documented. The available Build 10 checklist records the expected About values and test steps.

| Device observation | Recorded result |
| --- | --- |
| Visible model rendered with Metal | Confirmed by the maintainer |
| Touch editing and camera gestures | Confirmed by the maintainer |
| Manual Apple Pencil editing | The maintainer successfully painted seams and colors on 0.0.8 (build 10). |
| Two-color slicing | The maintainer successfully sliced with tools `T0` and `T1` on 0.0.8 (build 10). |
| Model and profile for the locally sliced plate | Not documented |
| Layer count | Not documented |
| Observed layer change on the locally sliced plate | Confirmed by the maintainer |
| Visible travel moves on the same plate | Confirmed by the maintainer |
| Travel distance (m) | Not documented |
| Filament length (m) | Not documented |
| Filament mass (g) | Not documented |

Build 10 preview totals require separate notes. The in-app report includes the totals starting with build 11.

The maintainer's preflight report is headed 0.0.7 (build 7). It describes the four earlier M1 exports, the Mac comparison across 398 layers and the [first A1 print on 30 December](#first-a1-print). It also describes a successful Pencil test whose app build and tools are unspecified, and records the physical menu bar check as pending. The table above reflects the maintainer's separate confirmation of the signed 2.5.5 workflow. The Desktop 2.5.5 readback below records the Mac display of a historical export.

### Pyramid in Desktop 2.5.5

On 1 January 2027, at `11711e70` (desktop source pin `3c88cf76`, upstream `7e5e564a`), the network-isolated macOS arm64 Desktop 2.5.5 app sliced a copy of `ipad/Pyramid.stl` on one plate with a copied A1 0.4 configuration, Bambu PLA Basic, Textured PEI, 0.20mm Standard and Traditional (0). Preview showed 98 layers, 19.60 mm, 41.82 m travel, 0.58 m / 1.75 g and 17m13s. No timelapse notice was visible in the inspected preview. Both local exports succeeded. The standalone G-code matched the archived plate byte for byte. Slice metadata retained 10018003 (2), 1000C003 (3) and 1000C001 (3). The [stock grid result](orcapad/HOST_RESULTS.md#a1-acceleration-and-conditional-motion--1-january-2027) differs from the gyroid fixture.

The pinned processor emits both timelapse records. SelectMachine groups them when timelapse is enabled. The send dialog remains unverified. Five offline tests passed, including 684 export policy cases. On the connected M1, builds 10 and 11 were listed. Neither app exposed a Pyramid export pair in Documents. Prepare and Preview review, hidden bed warning, cancellation and reopening, re-slicing after edits and both signed-app exports remain unverified.

The maintainer subsequently reported completing the iPad test and supplied `ipadPyramid-3.gcode` and `ipadPyramid-3.gcode.3mf`. The two exports contain byte-identical plate G-code, with a valid archive and plate checksum. The archive retains all three warnings at their original levels. The G-code identifies OrcaSlicer 2.5.5 and uses Traditional timelapse, 98 layers and 15% Grid. The plate report records 0.58 m, 1.75 g and 17m15s. The app build and revision and the individual Prepare, Preview and export confirmation observations remain unrecorded. The [file and A1 limit checks](orcapad/HOST_RESULTS.md#pyramid-ipad-files-and-desktop-comparison--1-january-2027) distinguish this export from the Gyroid reference.

The maintainer then supplied `ipadPyramid-4.gcode` and `ipadPyramid-4.gcode.3mf` with 15% Gyroid. The [strict Gyroid comparison](orcapad/HOST_RESULTS.md#pyramid-gyroid-comparison--1-january-2027) found matching motion commands, all 98 layer heights and 565.34 mm of filament (1.71 g in each plate report). Both local G-code files match their own archives byte for byte, and both reports preserve all three warning codes and levels. The iPad estimate is 17m15s and the Desktop estimate is 17m14s. The live UI observations and conditional firmware review remain open.

A later iPad Pyramid export pair was supplied with a separate macOS 2.5.5 pair. Both iPad formats are available, and the archive contains a byte-identical copy of the standalone G-code. The [file comparison](orcapad/HOST_RESULTS.md#pyramid-ipad-and-desktop-timelapse-exports--1-january-2027) verifies the warning records and conditional shutter commands. The app build, review interactions and printer execution remain unverified.

The network-isolated Mac app opened a copy of the archived 2.5.4 iPad Pyramid without the setup wizard. Preview displayed the A1 0.4 preset, 98 layers at 19.60 mm, 0.57 m, 1.71 g, 17 min 15 s and 41.61 m of travel. The G-code window showed the conditional timelapse block from line 18590 and X−48.2 on line 18598. The last layer comment says 98/100. The visible slider ends at 98. No timelapse notice was visible in Preview. The original archive still contains 1000C001, 10018003 and 1000C003. The [send dialog](https://github.com/OrcaSlicer/OrcaSlicer/blob/3c88cf761ea11187b6b7fb48b2e0dd85ddf8a49a/src/slic3r/GUI/SelectMachine.cpp#L2867-L2885) remains source-only evidence. No printer connection or send action was used. This checks historical readback only.

#### M1 device check · Pyramid Gyroid · Build 11

The maintainer supplied a device report captured at `2027-01-01T13:30:02Z`. The app reports iPad Orca 0.0.8 (build 11), source revision `6e8f61ed3ab796271230d5257c7a0fd0aabdb69d`, iPadOS 27.3.1 (24C101) and Apple M1 GPU. The current G-code size (463,826 bytes), 98 layers and 1.71 g agree with the supplied Gyroid export and its plate report. The live preview records 41.49 m travel, 0.57 m filament and an estimated time of 1035.9 s. The report shows three critical warnings and requires review of `1000C001` and timelapse for a local copy.

The copied checklist records nine passes for signed installation, Home Screen launch, STL import and Metal display, rotation and zoom, Pencil painting, mouse or trackpad, keyboard shortcut, offline slicing and layer navigation. The maintainer additionally marked travel inspection, Summary filament usage and saving and verifying both file formats in Files as passed. The copied app snapshot still shows four untested items and `No verified copy` for both formats. The [independent archive comparison](orcapad/HOST_RESULTS.md#pyramid-gyroid-comparison--1-january-2027) confirms the supplied files are intact and byte-identical to their respective archive payloads.

The maintainer confirmed that the app displays both Timelapse codes together with the bed warning hidden. The warning appears under Others in the Prepare settings and directly below the tab bar in Preview. Both the bed-temperature and Timelapse reviews blocked local export before confirmation. The maintainer cleared the bed-temperature block, successfully sliced again after changing the process, and confirmed that cancelling and reopening the export review reactivates the block. The maintainer observed a black Save to Files button before acknowledgement and a blue button after acknowledgement. The export review now assigns a system grey fill to the disabled button and a system blue fill to the enabled button, with the acknowledgement requirement shown next to it. The updated grey state awaits an iPad check.

The [first A1 print](#first-a1-print) records firmware `01.09.00.00`. The open printer question is how that firmware handles the conditional commands found in the Pyramid files, alongside the separate thermal review. The Desktop GUI comparison covers local export. The send dialog belongs to printer transfer and is outside this offline acceptance.

## 0.0.8 · Build 9

The [signed build 8 source](https://github.com/michl4488/OrcaSlicer-iPad/commit/1d888913dfe064d3c1e75a031485fa6e4c132788) passed the Xcode 27.3 device build and signature check. The M1 iPad still had build 7 installed on 31 December. The next physical check must include Metal, touch, Pencil and both Pyramid warning views.

### Mac desktop readback of iPad sliced plates

On 31 December 2026, the network-isolated [Mac desktop 2.5.4](orcapad/HOST_RESULTS.md#m1-ipad-exports-and-mac-desktop-controls) opened copies of the four original iPad `.gcode.3mf` files in separate data directories. For Cube, Step, Hollow and Pyramid, the GUI logged successful selection of the embedded A1, PLA Basic and Standard profiles and mapped plate 1. Its extracted G-code matched the corresponding standalone iPad export byte for byte (100, 100, 100 and 98 layers). Only Pyramid was checked visually. Preview showed 98 layers, 1.71 g and 17m 15s. The setup wizard obscured part of the window. No send dialog or printer connection was used.

The [desktop importer](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/Format/bbs_3mf.cpp#L4937-L4952) reads warning messages and levels but does not restore the code. The [writer](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/Format/bbs_3mf.cpp#L8955-L8957) writes the stored code. Imported archives with an empty or absent code now retain the bed and traditional timelapse explanations for recognized messages and levels. [Swift checks](orcapad/tests/PlateFileChecks.swift) simulate missing codes in the desktop fixture. The original codes stay absent, local report verification still rejects incomplete records and unknown messages remain visible. Confirm the warning presentation on hardware.

## 0.0.8 · Build 8

[Independent Mac comparisons](orcapad/HOST_RESULTS.md#m1-ipad-exports-and-mac-desktop-controls) verified offline output from the M1 iPad on four models. The 2.5.4 motion and material checks passed across 398 layers. The A1 guard held travel and shared acceleration to 9000 mm/s². M73 counts differ. All eight companion archives passed readback with their warnings intact. Thermal and conditional firmware reviews remain open.

On macOS, 18 focused comparison and limit tests and nine Swift checks passed. They covered Pencil pressure, spacing, lift and cancellation, touch transforms, plate state, device observations and preview navigation. The staged export checks include 684 policy cases. These functional checks support 0.0.8. The [workspace menus](orcapad/workspace-menus.patch) reuse OrcaPad's camera presets and editor operations. Confirm Metal rendering, gestures and actual Pencil input on a signed M1 iPad before 0.0.9. The first A1 print is already documented below.

### Workspace navigation

The signed Release device build at 809cdeba passed on Xcode 27.3 with the verified device engine. The revised simulator test source type-checked against the iOS SDK. No simulator capture or installation of build 8 was performed.

The Swift comparison found a layer marker offset at command 835 on Cube even though every Z value matched. Compare by layer now counts differing or missing Z values independently of command order and the 100-row display cap. The Swift reader confirmed all 398 heights against the independent Mac 2.5.4 exports. Regression cases cover extra M73 commands, a missing layer and a first difference at layer 101.

The [SwiftUI bar](orcapad/navigation.patch) keeps File on the left and moves Home into File. Prepare and Preview switch pages. Project opens Plate workflow and Calibration opens the existing tests. Device and Print plate stay disabled offline. Import opens the model picker, Slice plate keeps its multi-plate menu and the question mark opens tips. Narrow windows switch to icons and then a second, scrollable row.

All 56 offline tests and the staged source checks passed on Linux, including syntax checks for 129 Swift files. Run [testWorkspaceBar](orcapad/simulator/WorkflowTests.swift) on the iPad Simulator. Check light and dark appearance, Split View, touch and Pencil on a signed build. The earlier device screenshot predates these changes.

## First A1 print

On 30 December 2026 the maintainer reported the first completed print from iPad Orca. The signed app ran on an 11-inch M1 iPad Pro and exported the cube locally. The maintainer copied the file to an SD card and printed it on a Bambu Lab A1 running firmware `01.09.00.00` without desktop re-slicing.

- The 20.00 mm cube measured **19.95 mm** (−0.05 mm, −0.25%). The filament had no shrinkage calibration. A single measurement cannot establish accuracy across axes or identify the cause of the difference.
- The setup used a 0.4 mm nozzle, Textured PEI Plate, Bambu PLA Basic, `0.20mm Standard @BBL A1`, 15% Gyroid, one color, no supports and no prime tower. The cube had 100 layers and an estimated mass of 3.57 g.
- The device and Mac GUI exports used OrcaSlicer 2.5.4 and 2.5.5 respectively. Each of the eight sliced 3MFs passed ZIP integrity checks and contained the same G-code bytes as its standalone export. Only the cube was physically tested.

| Model | Layers | G0–G3 commands | iPad estimate | Mac estimate |
| --- | ---: | ---: | ---: | ---: |
| Cube | 100 | 11,984 | 19m 42s | 19m 40s |
| Pyramid | 98 | 8,076 | 17m 15s | 17m 14s |
| Step | 100 | 10,399 | 19m 32s | 19m 30s |
| Hollow | 100 | 14,115 | 20m 40s | 20m 38s |

Across 398 layers, geometry and requested feed rates matched. The files differed in progress reporting, 1,429 acceleration commands and 46 internal solid infill extrusion values (each 0.00001 mm lower on iPad). Both platforms reported bed warning `1000C001`. The cube used 220 °C nozzle and 65 °C bed targets. Keep the warning visible and review machine limits separately for each setup.

The [strict checker](orcapad/check_exports.py) now verifies both representations of the disabled tower coordinate (`18.085` and `18.0853`). [Mac controls](orcapad/HOST_RESULTS.md#m1-ipad-exports-and-mac-desktop-controls) cover all eight original files and their archives. A separate local install record confirms aeb4fd07 launched on the M1 iPad Pro running iPadOS 27.3.1. The export headers alone cannot identify the installed commit.

## 0.0.7 · Build 7

[Device build 52486033340](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52486033340) reached Swift compilation after the OCCT fix. Xcode selected the async Metal library API in BedArtwork. The loader now awaits it and discards stale results and errors after a bed change. Swift parsing and source checks passed locally. [Run 52508720531](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52508720531) passed the Linux checks and built the unsigned arm64 app with Xcode on 4800c84e. That unsigned build did not test installation or rendering.

[Host checks](orcapad/README.md#check-printer-changes-without-slicing) applied Bambu Lab A1 and Prusa MK4 combinations through the patched bridge. Fresh preset bundles returned the expected three profile names, 0.4 mm nozzle, 0.20 mm layer height, plate, print volume and inherited temperatures. Rejected combinations preserved the resolved configuration. The [comparison panel](orcapad/README.md#compare-installed-profiles) reads the same engine settings. [Linux regressions](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52283373544) cover option filtering and differences. Swift syntax and C header checks targeted arm64 iOS 17. Xcode compilation and iPad interaction remain unverified.

[Manual capture 52528422712](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52528422712) passed Linux checks but GitHub cancelled the job before allocating a macOS 26 arm64 runner. No Xcode or UI test ran. Manual captures can also request macOS 15 arm64.

The next relevant scheduled run has an independent arm64 Simulator job. Check its capture step and [artifact](orcapad/README.md#nightly-simulator-evidence) even if the device job passes. Compare simulator captures with [the physical iPad screenshot](docs/ui-preview.png) before recording UI findings. Local checks covered runtime selection, missing or invalid captures, shell and Swift syntax and the unchanged archive trigger. No simulator has run here.

[Desktop profile import](orcapad/README.md#desktop-packages) now reviews multiple selections and runs the original JSON importer in a staged bundle. Linux bridge checks covered A1 and MK4 profiles, inherited settings, filament flow, replacement, protected profiles, duplicate names, invalid archives, missing parents and rollback after a sidecar collision. The test reopened fresh preset bundles. [All 31 Linux checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52296523106) passed, including Swift conflict and dependency planning. It used engine-generated and constructed inputs, with no independent desktop app or iCloud test. Next compare real desktop packages after restarting the app. A follow-up Linux check used OrcaSlicer's printer asset writer for SVG, PNG and STL. It verified byte preservation, model sharing, SVG rasterization, triangle conversion and rollback. The resulting A1 and MK4 `.orca_printer` exports were reopened by the pinned original `PresetBundle::import_presets` in separate Linux host folders. Both stored the original texture and model bytes and preserved the parent profile reference. Missing artwork blocked export. [Viewer and profile regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52302728585) passed. Next verify the Metal display, Files sharing and independent desktop app interchange on Apple hardware.

[Printer packages](orcapad/README.md#desktop-packages) now support selecting compatible saved user filament and process profiles. The host test exported two of each with one printer for both A1 and MK4. The original importer verified inheritance, flow and infill. The patched importer reopened renamed profiles after restart and rolled back the batch on a process file conflict. Additional checks covered partial selection, optional artwork, incompatible profiles and unsaved edits. Next verify multi-file review, export and sharing on iPad.

[Desktop regressions](orcapad/README.md#desktop-regressions) on 2026-12-28 used the pinned 2.5.4 sources, the staged offline bridge and cached Linux engine objects. No Apple build or device validation was performed.

- **#17936** The original scan deleted both malformed JSON and its sidecar. With the backport the invalid profile stayed unlisted and all four files of the broken and valid pairs survived two reloads and rejected imports byte for byte. A1 and MK4 package rollback checks passed. **#18509** targets the desktop directory backup. The active migration uses a separate ZIP backup, so the directory change was skipped.
- **#18279** A bounds-checked copy reproduced index underflow on the first object layer. The staged fix passed 20 layers per case with 0.25 mm layers, two raft layers at 0.20 and 0.25 mm limits, and a no-raft control. Internal infill remained single-layer with no unexpected voids.
- **#18555** The shipped Mini 1 profile starts with M82 but the offline slice switches to M83 before the end sequence. The original E5 prime was present. The corrected file retains the park move without end extrusion. All 14,949 staged JSON paths were checked, with only the reviewed end setting changed.

[Geometry regressions](orcapad/tests/GeometryChecks.cpp) on 2026-12-28 used the same Linux archive with the affected translation units linked first. The pinned engine with the preceding fixes passed 30 of 48 cases. After the three backports all 47 contour, fill and bridge cases plus the separate wall overlap test passed. The staged engine files matched the tested sources. Apple compilation and device checks remain open.

- **#18675** The Arachne inner contour now excludes all three hole centers and retains the solid quadrant.
- **#18530** Seven failures cleared across eleven cases. Curved modifier boundaries preserve top lines, a 0.15 mm strip without top shells stays clear and less than 1 mm of the tested inner wall centerline intersects top extrusion.
- **#18621** Ten failures cleared across 36 Classic and Arachne cases. Spans over thin walls produced more than 100 mm of bridge paths per test deck. Unsupported ledges and corners remained unbridged.

[Output regressions](orcapad/tests/OutputChecks.cpp) on 2026-12-28 used the cached Linux host engine with the staged fixes. Six of 29 cases passed before the changes, all 29 after. The final suite also checked seam starts in exported moves.

- **#18658** Disabling M73 now removes both stray M73 C0.01 lines while retaining all three M601 pauses. With M73 enabled the command stream was unchanged.
- **#18599** Fan values matched at 31 positions in both wall directions. Supported ends and the overhang reached 20% and 100% respectively. The arc fixture retained curved moves.
- **#18593** Twenty failing seam cases cleared. Across both generators, three wall orders, two directions and internal reversal on/off, exported starts on two layers matched placement within 0.01 mm.
- **A1 control** The 20 mm cube produced 100 layers with all 16,586 commands unchanged. Only the timestamp differed. Critical warning 1000C001 persisted. This compares two host runs, with no independent desktop or physical validation.

[Support and startup checks](orcapad/tests/SupportChecks.cpp) on 2026-12-28 passed 4 of 17 cases before the backport and all 17 afterwards on Linux.

- [#18618](https://github.com/OrcaSlicer/OrcaSlicer/commit/ee475e20f304b3e564055f381556124cd6728708) reproduced in the pinned incremental engine. All five edited prints now match fresh support paths. Seven dependency controls, two travel lift and two enforced-layer cases passed. The current bridge creates a fresh Print per slice and already passed its control. Changing the imported pillar model from two to four walls changed A1 tree support extrusion commands from 2,615 to 2,678 and matched a fresh import. Critical warning 1000C001 remains visible.
- [#18367](https://github.com/OrcaSlicer/OrcaSlicer/commit/8c5d175da33bc92ed3635bf4fb3013746c5cc807) concerns the wxWidgets startup and Boost file sink. Neither is linked by the offline app. With a sentinel file occupying the log directory, resource setup, preset loading and all three slices succeeded and preserved the file. No desktop logging code was imported. Physical app launch remains unverified.

[Belt plate coordinates](orcapad/tests/BeltChecks.cpp) on 2026-12-28 reproduced [#18602](https://github.com/OrcaSlicer/OrcaSlicer/commit/66d8fa2c51666c450dedd47b4f5ba9d31ee7f9b7) through the Linux bridge. An 8 mm cube at the same local position on plates 1 and 4 triggered a critical area check only on plate 4. With the two plate-local coordinate fixes the check passed on both plates. The stock IdeaFormer IR3 V2 case went from 3394.11 mm maximum deviation to zero across 1,586 G1 moves. The alternate Y tilt went from 424.265 mm to 0.001 mm across 1,388 moves, below the upstream 0.01 mm tolerance. Plate 1 commands stayed unchanged in both cases. Warning 1000C001 persisted. No physical print or Apple build was performed.

**1000C001** The A1 cube contains M140 S65 and M190 S65. Both Textured PEI settings are 65 °C for Bambu PLA Basic and the inherited threshold is 45 °C. Six Linux GCodeProcessor cases confirmed the whole-degree comparison including equality, disabled thresholds and separate R waits. Bed review now compares the file peak with each flagged slot and its plate settings. No temperatures, warning levels or export rules changed. Swift syntax was checked locally. Device review remains open.

[Belt boundaries](orcapad/tests/BeltLimitChecks.cpp) on 2026-12-28 reproduced four false area errors in twelve small Linux exports. After the targeted #17435 backport, all ten edge selections and twelve exports passed, including finite beds, reversed axes and closed sides. The IR3 V2 maps belt travel to Z and retains both XY checks. [Bridge snapshots](orcapad/tests/PlateRowChecks.cpp) reproduced a 3 m strip on plate 4 being assigned to plate 2. The patched bridge kept it on plate 4 and passed column, selection, lock, gap and off-bed controls. The strip used the IR3 V2 dimensions and was not sliced. The host checks reused cached engine objects.

The [1000C001 display preference](orcapad/README.md#inspect-a-bed-temperature-warning) defaults to showing the warning. It applies to local slices across profiles. Prepare, Preview, the plate workflow, export and new status counts use the same setting. Engine reports and export eligibility remain unchanged. The staged Swift files passed syntax and integration checks. Verify the toggle, sheet dismissal, relaunch and restore on iPad.

[Source navigation](orcapad/README.md#navigate-g-code-in-preview) on 2026-12-29 extends the 200-line reader to the whole file. The staged bridge linked against the cached Linux engine reproduced the line IDs of six commands with CRLF, comments, a blank line and no final newline. A single command produced three vertices. Navigation targets its endpoint. Null, undersized and oversized buffers were rejected. Patch staging, Swift syntax and wiring checks passed. Apple compilation, touch, pointer, multi-plate rendering and slider follow remain unverified.

[Modifier painting #18078](https://github.com/OrcaSlicer/OrcaSlicer/commit/ac5d7452b9ae5d10a09339ec09934c8ad20192bb) changes desktop wx selection and deletion of linked painted modifiers. The pinned ModelVolume lacks painted_modifier_host and is_painted_modifier(). The offline bridge uses facet annotations for support, seam and color. No matching deletion path exists to patch.

[Generic POM](orcapad/tests/FilamentLibraryChecks.cpp) was absent from the pinned library. With [#18752](https://github.com/OrcaSlicer/OrcaSlicer/commit/bc5e6a34875e5db9d1cdcadb273df85731326eb9), the Linux bridge reported one selectable system entry on A1 and MK4 and no selectable base. Effective values included a 1.75 mm diameter, flow ratio 1, density 1.42 and a 4 mm³/s volumetric limit. Both PLA configurations restored exactly. The schema already lists POM. The staging check rejected a modified temperature. No printing or device validation.

[Scheduled build 52444360280](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52444360280) lacked the OCCT seam patch. The Simulator job was cancelled. [b293de0c](https://github.com/michl4488/OrcaSlicer-iPad/commit/b293de0c1367a525a80fe9c3c52517e9b2f9c3b0) includes both inputs in the staged engine. Check the next scheduled build and captures.

[Full-overhang speed #18556](orcapad/tests/OverhangImportChecks.cpp) requires newer engine and schema changes. Both Linux bridge import paths dropped an explicit 12% override on 2.5.4. Desktop review now skips incompatible presets, and standalone preset JSON fails with an explanation. Host checks passed for neutral values, per-nozzle arrays, filament overrides, batch rollback and replacement protection. No change to slicing speeds. Vendor bundles, INI and 3MF are outside this check. The profile comparison now requires the POM additions only for the app catalog. The small test fixture and all 14,951 staged JSON files passed.

The export comparator locates command and motion differences separately using per-layer prefix hashes. Six focused tests passed, including multi-plate input and numbered moves. A 100-layer A1 host export matched its own plate readback and correctly retained thermal review (65 °C vs 45 °C). A changed move in a temporary copy was located in section 50. This is a comparator control only.

A1 reference limits are checked against the inherited normal-mode profile at staging. Eleven focused tests passed. The same 100-layer host file in plain and sliced 3MF form triggered thermal review and M204 T12000 on line 767 against the 9000 mm/s² travel setting. Pinned libslic3r GCode.cpp uses the 12000 print acceleration for legacy Marlin travel. No commands were modified. Check this discrepancy against independent desktop output and confirm firmware semantics before judging suitability. XY toolpath bounds remain open.

[A1 acceleration correction](orcapad/a1-acceleration.patch) on the staged legacy Marlin path reduced T12000 and S10000 to 9000 on the A1 control. The comparator caught both original violations and neither in the updated output. All 30 cached-engine Linux output cases and three Python checks passed. Only M204 and M73 commands differed on the 100-layer cube (1176.51 mm filament). Warning 1000C001 remains active. Custom scripts are unchanged. Xcode, independent desktop comparison and physical firmware behavior remain unverified.

The A1 XY audit covered 100 object blocks, 10,008 moves and 4,327 arcs in the same pre-acceleration-fix host export and its 3MF copy. Both retained review for the old M204 values, thermal risk, a conditional timelapse excursion (line 1444) and an unsupported G39 command (line 1886). No excursion was detected in marked object moves outside those scripts. Eleven focused tests passed. Verify the conditional scripts against the desktop template and firmware documentation. This does not certify printer safety.

[Independent desktop 2.5.4 comparison](orcapad/HOST_RESULTS.md#independent-a1-comparison-on-2026-12-29) covered four small fixtures. All layer heights and material totals matched. Three motion digests matched exactly. Step differed on eight layer-50 moves. The original LayerRegion object removed the difference in a control run. M73 sequences passed. The CLI applies lower X/Y and travel limits but exceeds its own travel setting in M204. All four comparisons still require review, including conditional script movements and 1000C001.

The [single-region correction](orcapad/HOST_RESULTS.md#single-region-correction) restored exact motion matches on all four fixtures while retaining all 47 geometry checks. The regression test detected the original Step mismatch and rejected a different STL.

[A1 acceleration controls](orcapad/HOST_RESULTS.md#a1-acceleration-controls) isolated the excess desktop S commands to process travel. Matching machine and process limits at 6000 gave identical Cube command streams including progress timing. This is a diagnostic control only. Keep the A1 guard and 1000C001 review.

[A1 layer scripts](orcapad/HOST_RESULTS.md#a1-conditional-layer-scripts) matched the pinned template on all 100 sections of the retained host Cube, a sliced archive and its plain readback. Focused checks detected changed guards, motion, timing and missing blocks. Manufacturer documentation and physical firmware behavior remain unverified. Keep conditional movements under review.

[A1 extrusion and cooling](orcapad/HOST_RESULTS.md#a1-material-and-cooling) matched the retained Cube footer and archive readback. Focused offline checks caught malformed fan commands, first-layer and shutdown errors, invalid E mode, excess retractions and missing restores. Conditional calibration material remains under review.

The offline A1 heater audit found first-layer targets of 220 °C and 65 °C and unconditional heater shutoffs on the last layer in the retained Cube, sliced archive and plain readback. A conditional nozzle wait and the 45 °C PLA Basic threshold still require review. Seventeen focused tests passed, including missing shutoffs and an inflated temperature threshold.

[Startup and shutdown](orcapad/HOST_RESULTS.md#a1-startup-and-shutdown) matched the pinned A1 templates across four fixtures and 398 layer blocks. The three fresh Linux diagnostics matched recorded desktop motion and material. Tests caught altered purge, park, fan, heater and motor commands. No firmware or physical behavior was tested.

[Traditional timelapse](orcapad/README.md#review-traditional-timelapse) now groups the two critical Pyramid codes for display and opens the three relevant process settings through the original editor. Both local exports retain the original blockers. The pinned desktop send dialog groups the message separately from plate readiness. Staged patch, schema and arm64 Swift parsing checks passed. Swift runtime tests require the full toolchain. Running UI behavior is unverified.

The [timelapse editor checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52641433472) passed on GitHub. Sliced 3MF reports now recognize the two original timelapse levels per plate and keep all warning records. Five offline tests covered synthetic multi-plate data, invalid ownership and command review. The retained Cube archive matched its plain readback with 1000C001 and no timelapse warning. The Pyramid pair was tested with fixtures, not a desktop-generated Pyramid archive.

The [editable project regression](orcapad/tests/EditableProjectChecks.cpp) passed with the cached Linux engine and the staged plate assignment bridge. Two fresh opens preserved the second plate lock and settings, two filament slots, process and object edits, a modifier, variable heights and four paint channels. A modifier edit survived undo, redo, a failed open and recovery. This checks the bridge in both directions. Independent desktop and iPad interchange remain open.

[Manual project saves](orcapad/README.md#plate-workflow) now stage the original 3MF writer output, preserve dotted names, offer numbered copies and require confirmation before replacing an existing file. Successful project changes clear the previous Share target. Staged patch integration and arm64 Swift parsing passed. Verify Files, replacement, cancellation and sharing in the running app.

The [editable interchange harness](orcapad/README.md#editable-3mf-interchange) passed on 30 December with the verified Ubuntu x86-64 OrcaSlicer 2.5.4 AppImage binary running without network access. The desktop writer split the project into separate model files. Fresh Linux bridge sessions recovered both plate assignments, profile names, filament slots, transforms, bounds, height profile and all four paint channels. The modifier changed from 63% to 42% and survived the second desktop save. This covers the CLI and host bridge only.

The [desktop Pyramid archive](orcapad/HOST_RESULTS.md#desktop-pyramid-archive-on-2026-12-30) passed the C++ reader and motion regression. The patched host stayed at M204 T/S ≤9000 and quarantined the output. Both sides recorded 1000C001, 10018003 and 1000C003. The real XML fixture kept the comparator in review even with identical test commands. Archive details now handle an empty printer ID, first-layer time, support and timelapse mode. Swift parsing passed.

The [archive checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52659996603) passed. [Sliced plate readback](orcapad/HOST_RESULTS.md#sliced-plate-readback) recovered the host Cube and both desktop Pyramid variants through the original importer and the iPad reader. CLI model inspection returned -6 on both geometry-free files. Use the actual Preview workflow for GUI validation.

The [Pyramid X/Y control](orcapad/HOST_RESULTS.md#pyramid-xy-control) reproduced desktop M201 and all M73 updates while preserving the M204 guard. Stock and diagnostic regression checks passed. The pre-fix file and a mislabelled profile failed as expected.

The [A1 profile trace](orcapad/HOST_RESULTS.md#a1-desktop-profile-and-emitted-limits) distinguishes the GUI preset path from CLI reductions. The comparator now flags late and mismatched initial limits. Nine targeted tests, pinned profile checks and four pre-fix controls passed. A live GUI export is still needed.

The [offline checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52666995526) passed. Preview and export comparisons now show A1 startup values, peak shared acceleration, source lines and profile discrepancies during the existing streaming scan. Conflicting declarations fail the comparison. The view does not change export eligibility. Swift 6 parsing passed. Device behavior remains open.

The [unsigned device job](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52664820336/job/162982662481) succeeded for d36a9d49. GitHub cancelled the separate Simulator job before allocating an arm64 runner. No screenshots were produced. Later changes still need Xcode verification.

The streaming A1 comparison now checks M73 layer notices, initial and final values, malformed fields and progress regressions. Both the Swift and Python checks flag partial layer notices when the profile disables percentage updates. Two Python checks and Swift 6 parsing passed. No export rule changed.

The [M73 checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52678356355) passed. After optional parking moves the offline A1 XY audit keeps only coordinates shared by the executed and skipped paths. Three targeted tests passed. All 398 layer templates still matched in the retained pre-fix Cube, Pyramid, Step and Hollow exports. Conditional XY and firmware warnings remain active.

The [offline XY checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52678735987) passed. The streaming A1 comparison now reports the first object and conditional XY issues per category, including G17 arc extrema and uncertain moves after firmware branches. Preview navigation requires matching local layer counts and Z. Swift 6 syntax passed for the host and iOS 17. The [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52720845849) passed. Live UI behavior awaits verification. No export rule changed.

The audit now keeps disputed coordinate modes unknown until explicitly reset and separates timelapse and head wrap detection findings. Four targeted Python tests and Swift syntax checks passed. In all four retained pre-fix exports the reported lines matched X-48.2 on layer 1, X261 Y250 and G39 S1 on layer 3. These are conditional script commands. Their execution remains unknown.

The [last Linux checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52721205873) passed. The [stock A1 host regression](orcapad/HOST_RESULTS.md#stock-a1-slice-and-package-regression-2026-12-30) confirmed all four motion references and the 9000 mm/s² shared and travel cap. Three local archives preserved the exact bytes and 1000C001. Pyramid remained blocked for timelapse. Five focused comparator tests passed, including altered bytes and lost warning metadata. The CLI now accepts a distinct Simulator label, declared desktop source and optional local archive check.

The [A1 regression commit passed Linux CI](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52734913856). Local Simulator project generation and optional XCFramework reuse are available for the M4 handoff. Shell syntax, the non-arm64 rejection, source fingerprinting and a fixture test for reuse, changes and corruption passed. The staged integration check covered 14,951 JSON files and parsed 129 Swift sources for iOS 17, including touch and Pencil wiring. Xcode generation, Apple linking and UI behavior are unverified.

The [Linux checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52735353434) and [ShellCheck](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52735353536) passed for b57c490a. Next follow the [Mac mini handoff](MAC_HANDOFF.md) and compare the Simulator Cube with an independent 2.5.4 GUI export before the other fixtures. Keep live UI checks, conditional XY and thermal review open. Physical installation, Metal and Pencil validation remain scheduled for 0.0.9.

[Pyramid export](orcapad/HOST_RESULTS.md#pyramid-local-export-and-readback-after-timelapse-review) now requires confirmation of the exact traditional timelapse pair for a local copy. No engine settings or warning records changed. Both archive readers recovered the original 98-layer file, including all three warning records in the plate report. Four archive tests, staged Swift syntax and source checks, and the [Linux regressions](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52745037534) passed. Next use the Simulator to check that both formats require confirmation, cancellation resets the review and a changed plate stays blocked. Keep 0.0.7 until the desktop GUI and remaining 0.0.8 checks are documented.

The [four retained A1 pairs](orcapad/HOST_RESULTS.md#a1-command-and-archive-review-after-the-pyramid-fix) passed the stricter single-plate checks. The app now compares seven acceleration fields against both stock and file limits and flags unexpected homing or leveling. The offline comparator separates S targets from R waits and locates shifted M73 updates. Freehand Pencil lift now samples the last partial interval. [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52765400529) passed. Keep 0.0.7 (7). Next run the [Mac checks](MAC_HANDOFF.md#close-008-offline) with a real Simulator and desktop GUI, starting with Cube. Confirm Pencil endpoints, offline save and readback. Firmware branches remain unresolved.

[Sliced plate checks](orcapad/HOST_RESULTS.md#sliced-plate-metadata-and-warning-integrity) now cover the live warning list, Bambu tray IDs, layer assignments and weight. All four host packages passed the ID check. A separate Pyramid metadata test matched the original layer ranges, 1.71 g and all three warnings. Staged Swift syntax and source checks passed. Keep 0.0.7 (7). Next generate a fresh Simulator stage on the Mac because the bridge changed. Compare Cube first, then the other three pairs using [both companion archives](MAC_HANDOFF.md#close-008-offline). Resolve differences in color, prediction and printer model ID with actual GUI files.

## 0.0.6 · Build 6

The pinned Linux engine sliced a rotated Cube.stl on plate 2 with the A1 reference settings. [PlatePackageChecks](orcapad/tests/PlatePackageChecks.cpp) verified 100 contiguous layers and 44,012 segments after archive readback. [Swift regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52282515362) replayed the captured index in both directions, as stacks and single layers, including a restricted range. They covered every layer and the segment bounds used by Metal. No GPU or physical iPad was involved.

Next, verify saved profile compatibility across vendors. Xcode compilation, signing and interactive device checks remain open.

## 0.0.5 · Build 5

The [verified arm64 archive](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51905800954) demonstrated Swift/C++ integration (0.0.4) and device linking (0.0.5) under the previous version number. The [Xcode 26.6 job on e322f5fb](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51928048495/job/160550475180) verified the unsigned 0.0.5 (5) archive with iOS 17.0 minimum. The separate geometry prototype stays at 0.0.3.

- The archive command previously masked 0.0.3 (3) defaults in the generated project. XcodeGen now uses the same environment values for local signing and the unsigned archive. [Project mode](orcapad/README.md#generate-the-signing-project) stops after generating the project.
- Preview now reuses the existing Prepare warning list for the loaded slice job. The warning sheet retains G-code warning IDs for comparison with the offline logs. The original severity, engine and profile data are unchanged.
- Local Linux checks passed for the staged patch, all 106 Swift files (syntax), 14,949 profile files and seven regression tests. A shell test with a substitute generator checked the project-only path and two sets of version and bundle inputs. Actual Xcode validation is separate.
- The [Mac job on 214025f8](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51968398442) failed to resolve github.com while fetching cereal after compiling OCCT. Linux passed. Device and project builds now run the pinned dependency fetch before OCCT with up to two retries for transient network failures. The local cache passed. Shell fixtures verified cache success, network recovery, persistent DNS failure, bad pin, checksum failure and cancellation.
- [Both jobs passed on a7b23eb9](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51982190700). The [Mac log](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51982190700/job/160720989260) confirms dependency prefetch, an unsigned Xcode 26.6 arm64 archive and the generated project's 0.0.5 (5), iOS 17.0 minimum, bundle ID and source commit. The existing CMake installation and a busy Metal toolchain mount were logged during the successful build. CI did not upload an IPA.
- Follow the [revised milestones](ROADMAP.md#version-milestones). Verify local slicing and layer navigation for 0.0.6, cross-vendor profiles for 0.0.7 and input controls and offline export for 0.0.8. Dated entries below retain their original numbering.
- For the device test, [generate the signing project](orcapad/README.md#generate-the-signing-project) on a Mac and [test installation, launch and STL viewing](orcapad/README.md#signing-and-device-checks) on a physical iPad for 0.0.9. Signed device results, interactive layer navigation and warning sheet behavior remain unverified.

## 2026-12-28 · Second-plate STL round trip

- The [Linux fixture](orcapad/README.md#check-a-sliced-plate-archive) used the cached engine and the A1 reference settings. It imported Cube.stl on plate 2, rotated it 30°, shifted it 7 mm and sliced only that plate. The original importer and iPad archive reader recovered all 588,298 G-code bytes. The processor reopened 100 layers and 44,012 segments. The separate 28 mm cube on plate 1 was absent.
- The [archive comparison](orcapad/README.md#offline-export-checks) found no differences against its own source. The result remains under review for 1000C001, a 65 °C bed target and a 45 °C filament threshold. This was a file round trip, with no independent desktop run or printer validation.
- Preview now reads per-plate warning codes and estimates. [Device check](orcapad/README.md#record-a-device-test) requires observed layer changes and separate byte matches before the tester can confirm the corresponding checks. Staged Swift syntax and [29 Linux regressions](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52270289602) passed. Next, verify Xcode compilation and the signed Metal launch, then repeat with Files and an independent 2.5.4 desktop export. Version remains 0.0.5 (5).

## 2026-12-28 · Offline editing and toolpath review

- The [unsigned Xcode job](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52211483740/job/161456658722) stopped at PreviewMoves.swift line 698. The [fix](https://github.com/michl4488/OrcaSlicer-iPad/commit/2a6ab578b67c370a1c1a4906b4f3130e11f2d19d) uses ViewBuilder for the move and estimate sections. Staged Swift syntax and targeted integration checks passed. Xcode confirmation is pending.
- [Archive preview and comparison](orcapad/README.md#compare-toolpaths) now support individual plates. Host checks covered an exported archive, corrupt data, sparse and duplicate plate IDs, settings differences and resynchronization at layer boundaries.
- [Grid copies](orcapad/README.md#check-model-edits-without-slicing), [preset sets](orcapad/README.md#offline-preset-files) and [paint changes](orcapad/README.md#pencil-tools) passed targeted bridge tests with the cached Linux engine. These covered transformed spacing, collisions, undo, A1 and MK4 settings, rejected switches, split facets and multipart swaps. [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52247492418) passed 26 tests.
- Next, verify the automatic archive, then sign and launch on iPad. Inspect a rotated STL in Metal, edit paint, slice locally, open the move inspector, export both formats and compare the reopened toolpaths. No physical evidence for 0.0.6 yet.

## 2026-12-28 · Sliced 3MF export

- [Current plate export](https://github.com/michl4488/OrcaSlicer-iPad/commit/105eb2ebdb3b7c0e3cfe29327ba38f5e357341d9) packages the reviewed G-code, original slice summary, warnings and available thumbnail using OrcaSlicer's writer. Both formats use the same export checks and saved-file verification.
- [Linux regressions](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52197314100) passed all 25 tests. The [cached-engine check](orcapad/README.md#check-a-sliced-plate-archive) reopened the 8 mm A1 cube as one plate with 40 layers and 6,242 segments. The 164,771 embedded bytes matched the source. ZIP integrity, G-code checksum, thumbnail, PLA slot and 1000C001 retention passed. The offline fixture did not involve a printer.
- Next, [verify Files and desktop preview](orcapad/README.md#export-a-sliced-3mf) on a signed iPad, including a non-first plate. Swift syntax passed on the staged changes. Xcode compilation and physical use remain open at 0.0.5 (5).

## 2026-12-28 · Local export with 1000C001

- [Local file export](https://github.com/michl4488/OrcaSlicer-iPad/commit/a946f58d70e5b8c6ce1e358728689dbe973b0855) follows the [pinned desktop checks](orcapad/README.md#inspect-a-bed-temperature-warning) for the bed warning. Review keeps the original message, ID and temperature details. Other critical warnings still block the copy, including mixed results. Engine severity, profiles, host diagnostics and generated commands are unchanged.
- [The bridge](https://github.com/michl4488/OrcaSlicer-iPad/commit/4bc7731bc6c20939f74ed0abe977caf8e99d8772) now reports the processor’s toolpath, machine limit and filament/plate failures independently. All eight combinations with 1000C001 passed an isolated C++ fixture. The staged C++ bridge and changed Swift sources passed syntax checks. The export tests use [one-byte truncation](https://github.com/michl4488/OrcaSlicer-iPad/commit/98c3123ade8baf13df3a17e09f039ced937b6958) for both small and multi-block files.
- [Linux checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52195566699) passed all 25 tests, including 420 export cases and byte verification of a synthetic 65 °C / 45 °C fixture. The machine limit message also covers the [print weight flag](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode.cpp#L3089-L3091).
- Next, on a signed iPad, save a single plate with only 1000C001, reopen the copy for byte verification and compare it with desktop output. Verify the mixed-warning and stale-result blocks. No new build, physical test or print is claimed. Version remains 0.0.5 (5).

## 2026-12-28 · Measurement scaling and bed warning diagnosis

- [Scale to measurement](https://github.com/michl4488/OrcaSlicer-iPad/commit/9ecbcb9b3da91d7a90fd077afc3149bf7bc4dbca) uses the picked copy, its transform and the current measurement session. Edges remain usable under nonuniform scaling. Distances and diameters require uniform scale.
- [Inspect bed temperatures](https://github.com/michl4488/OrcaSlicer-iPad/commit/51fbae2f91d54dba68116cfee7e1721c12af94e2) reads the current single-plate file on demand. It separates S and R targets and looks up the flagged filament slots in the embedded settings. The original 1000C001 warning remains unresolved and blocks export.
- Both [measurement](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52192839148) and [temperature](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52193331961) Linux runs passed 25 tests each. The changed Swift sources also passed syntax checks with both patches applied. No device build or physical test was run.
- Next, verify [copy selection and Undo](orcapad/README.md#scale-to-measurement) and [compare the flagged output](orcapad/README.md#inspect-a-blocked-slice) on the first signed installation. Version 0.0.5 (5) remains current pending physical launch and Metal model display.

## 2026-12-27 · Plate workflow and session recovery

- [Plate workflow](https://github.com/michl4488/OrcaSlicer-iPad/commit/ee2d1e2516f00ca012be2c5567f0b2c9c1c2b02c) connects model import, engine plate assignments, profile review, slicing, explicit preview restoration and guarded export. A normal tab change preserves externally opened G-code.
- [Session protection](https://github.com/michl4488/OrcaSlicer-iPad/commit/aa5ec7d97c5aba2046e4de5524d64bcb61bede1f) checks document identity as well as revision and preset state. Failed preset readback invalidates older exports. Autosave tracks profile changes and replaces a backup only after the engine writes a nonempty file. Failed restores remain available as private recovery copies.
- The workspace resumed at 54c58116. Seven patches applied to the pinned client. Changed Swift sources passed arm64 iOS 17 syntax checks. Twelve simulated omissions were detected. [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52182708841) passed 25 tests including simulated write failures. No Xcode build, hardware verification or printer connection.
- Still 0.0.5 (5). Next, verify a signed launch with an STL visible in Metal and exercise the [plate workflow](orcapad/README.md#plate-workflow) across two projects, including stale export blocking and recovery. Critical warning 1000C001 remains open.

## 2026-12-27 · Offline editing, inspection and export verification

- [Model transforms](https://github.com/michl4488/OrcaSlicer-iPad/commit/afcefa887c9d9ee0c48e7ea3c400123f98304925) reuse the single-instance command for grid positioning, point registration, scaling from a measured feature and independent local dimensions. [Guided Pencil strokes](https://github.com/michl4488/OrcaSlicer-iPad/commit/1b26ddcda14048332e78a464464ad29df69d8025) sample the selected surface on lift and discard incomplete lines. [Toolpath measurements](https://github.com/michl4488/OrcaSlicer-iPad/commit/d9e7c85ce9a354085655637ebec740e7c6a046bd) use engine segments for range totals, tool and line type breakdowns and navigation to peaks.
- [Saved preset sets](https://github.com/michl4488/OrcaSlicer-iPad/commit/7ba2148edef7fc2dc56f6d49946eef904d1a19c7) restore three installed profiles through the original engine. The first implementation requires one filament slot and no pending changes. Check the active bed separately.
- [Desktop comparison](https://github.com/michl4488/OrcaSlicer-iPad/commit/ca21465fc23fc0ee36d31475e43029be428d5bbe) reports command and layer marker differences in Export. [Files readback](https://github.com/michl4488/OrcaSlicer-iPad/commit/875b1e20c8620cd5801482d6333de4004fc91ba6) compares the reselected file byte for byte with the submitted snapshot. The [A1 file audit](https://github.com/michl4488/OrcaSlicer-iPad/commit/0c7063f035c4551d19a783c189c0d569f53cab9e) checks two existing exports without slicing. The audit preserves fractional bed peaks and flags thermal concerns. It cannot certify machine limits or clear the outstanding 1000C001 warning.
- [Linux checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52162025443) passed 23 tests and parsed the Swift sources. The cloud executor failed to start. GitHub provided the repository and test runner. Patch context was checked separately against the pinned PlateTabView, PresetStore and AppEnvironment sources. No Xcode build, hardware results or real A1 comparison in this batch.
- Still 0.0.5 (5). Next, check the signed launch and Metal model on iPad. Run the [offline export checks](orcapad/README.md#offline-export-checks) on a warning-free plate and compare existing files against the desktop reference. Keep blocked slices local and review their original warnings.

## 2026-12-27 · Object selection, layer navigation, vendor review and device observations

- Steps 1–14 in [object selection](https://github.com/michl4488/OrcaSlicer-iPad/commit/a39699ca3fc37c9561561ec7e479ef058824c90f) add name and part/role searches, current plate and unassigned filters, visibility, printability, selection, part/modifier and custom setting filters, sorting, counts and reset, selection of matches, individual instance picking and deletion guards for partial results.
- Steps 15–26 in [Preview](https://github.com/michl4488/OrcaSlicer-iPad/commit/c284db97123f61692167085922f1ea01ceecd3d3) support relative, minute and percentage jumps, last Z matches, plate bounds, visible range selection, centering and paging layer groups, layer and move counts, estimated duration, slowest layer and most moves.
- Steps 27–38 in [vendor review](https://github.com/michl4488/OrcaSlicer-iPad/commit/a354a59e22d8af7d1718164378557020e570ca87) add vendor search, single-vendor confirmation, metadata, group counts, name/path search, category filtering, entry details, malformed index handling, path and link checks, unavailable file filtering, a second availability check and rejection of changed indexes. The original engine still resolves inheritance. Individual file contents are not compared.
- Steps 39–50 in [Device check](https://github.com/michl4488/OrcaSlicer-iPad/commit/94f44807060b5b1d0601c3331d8ed20ed4ea0d06) record memory, active and total logical CPUs, thermal state, power mode, scene counts, slice freshness, bytes and estimated print time, warnings and export eligibility. Manual accessory and offline workflow observations have their own checks. Progress filters preserve the complete report. Reset requires confirmation and context changes clear stale answers.
- Six staged app sources passed Swift syntax checks for arm64 iOS 17. Four simulated omissions failed the corresponding source checks as expected. The local Swift interpreter was unavailable. [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52152730179) ran 21 tests successfully, including Swift checks for all four groups.
- Still 0.0.5 (5). No full build or physical test in this batch. Next, verify signed launch and Metal rendering on iPad, then check filtered selection across plates, preview time jumps and a vendor folder with a missing file. No printer connection is needed.

## 2026-12-27 · Model dimensions, move measurements and G-code copies

- Steps 1–8 in [model editing](https://github.com/michl4488/OrcaSlicer-iPad/commit/fbb6d33f96ffcf58073d246b08e5ea2083c593be) cover inch input, direction reversal, distance and angle, longest-side sizing, fitting local dimensions, shrink-only operation, limiting-axis feedback and scale validation across all axes. Rotation and plate clearance still need separate inspection. [Linux checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52144615035).
- Steps 9–17 in [move inspection](https://github.com/michl4488/OrcaSlicer-iPad/commit/e13ddbab3bd37af1d2fbcbe4efff0554c7467d18) add coordinate changes, segment length, move and layer timing, speed comparison, extrusion geometry and flow, temperature and fan, motion settings, inclusive bounds and filtered minimum/maximum search. The values come from the toolpath and engine estimates. [Linux checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52144829898).
- Steps 18–25 in [local export](https://github.com/michl4488/OrcaSlicer-iPad/commit/f2261ad7ee000626fb50e23f7cb1760063e4b03f) add plate and file review, preset review, warning display, editable file names, an isolated temporary copy, byte comparison in 64 KiB blocks, a second job check before Files and separate success and cancellation handling. The full critical-warning gate remains active. A verified private copy does not establish print safety. [Linux checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52145108495/job/161242802132).
- All five patches applied together. Five changed app sources passed Swift syntax checks for arm64 iOS 17. Source checks rejected 19 simulated omissions. The local Swift interpreter was unavailable. No full build or physical test ran.
- Keep 0.0.5 (5) pending signed installation, launch and a visible model in Metal. Next check a rotated model, compare the move readings with the desktop preview and [test export](orcapad/README.md#offline-export-checks) on iPad. Verify cancellation, saved bytes and the 1000C001 block without connecting a printer.

## 2026-12-27 · Painting, toolpath inspection and preset search

- Steps 1–8 in [painting](https://github.com/michl4488/OrcaSlicer-iPad/commit/7e59574157528edcfc3bf4151ae79eecc718eff9) cover number-key swatch selection, horizontal swatch cycling, vertical tool cycling, automatic swatch scrolling, previous ink with Pencil or keyboard, eraser and previous-tool shortcuts, radius increments and Smart fill angle increments. In paint mode the digits and arrows no longer reassign extruders or move the object. [Linux checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52138200274).
- Steps 9–14 in [Preview](https://github.com/michl4488/OrcaSlicer-iPad/commit/effda3bfc4cb6969b5ff03e9f59fa0bf5a4a0b53) add speed selection, reverse playback, an every-move option, start and end markers, keyboard play/pause and boundary jumps. The range applies to one layer and resets on layer or preview changes. Playback does not simulate print timing.
- Steps 15–20 add percentage jumps, visible-only search, tool-specific search and bookmark renaming, replacement and reordering. [Linux checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52138520670/job/161221720639).
- Steps 21–25 in [presets](https://github.com/michl4488/OrcaSlicer-iPad/commit/06c965dc571520df6e2efb72609d4497afea2920) add quoted phrases, exclusions, exact mm label matching, filtered counts with reset and single-entry history removal. Checking the pinned machine labels exposed high-flow and dual-size spellings such as `HF0.4` and `0.4+0.6`. Compatibility still comes from the engine. [Linux checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52138734132/job/161222392610).
- All five patches applied together. Eight changed Swift sources passed arm64 iOS 17 syntax checks. Integration checks rejected 19 deliberate omissions in memory. The local Swift interpreter was unavailable. No full build or physical test ran.
- Keep 0.0.5 (5) pending signed installation, launch and a visible model in Metal. Next verify [painting](orcapad/README.md#pencil-tools) with a hardware keyboard and Pencil, compare forward and reverse endpoints on a sliced layer, then check recent removal and nozzle filters on iPad.

## 2026-12-27 · Eraser size and long strokes

- [Eraser and stroke changes](https://github.com/michl4488/OrcaSlicer-iPad/commit/a684f7aaba04844cb5c98de32d8f6b7a2d334971) let each layer remember an independent eraser radius. **Match brush radius** restores the default link. The toolbar and Pencil shortcut use the same settings.
- A stroke at exactly 128 marks or 256 surface tests still submits normally. An extra sample stops recording. On lift, choose **Apply recorded part** or **Discard**. The first choice rechecks the target and preset revision before submitting one bounded edit. Cancellation and empty strokes submit nothing.
- All five patches applied. Five staged Swift sources passed arm64 iOS 17 syntax checks. The integration checks rejected nine simulated omissions. The local Swift interpreter was unavailable. [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52133307967/job/161205002069).
- No full build or physical test ran. Keep 0.0.5 (5) pending signed installation, launch and a visible model in Metal. Next [verify](orcapad/README.md#pencil-tools) double-tap size changes, discard with Redo available and single-step undo after accepting a partial stroke on iPad.

## 2026-12-27 · Pencil trace and stroke feedback

- [Live Pencil feedback](https://github.com/michl4488/OrcaSlicer-iPad/commit/52b0de90c5df1a440dd43191a168640fc0c80501) shares the Metal paint palette with the in-progress trace, including the selected filament. The eraser stays gray.
- The brush shows its last sampled radius in mm. At 16 remaining samples it switches to a countdown based on both the 128-mark and 256-hit-test limits. A fast stroke can exhaust the allowance within one UIKit event. Exceeding either limit still cancels the stroke.
- All five patches applied. Three staged Swift sources passed arm64 iOS 17 syntax checks. The integration checks rejected seven simulated omissions. [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52131197122/job/161198232136). The local Swift interpreter was unavailable. No full build or physical test ran.
- Keep 0.0.5 (5) pending signed installation, launch and a visible model in Metal. Next [check Pencil feedback](orcapad/README.md#pencil-tools) at the canvas edges in Split View. Compare the trace and painted faces, lift during the warning, undo and confirm that cancellation clears the indicator.

## 2026-12-27 · Pencil pressure and fast strokes

- [Pressure response and stroke input](https://github.com/michl4488/OrcaSlicer-iPad/commit/87d3ecfd57455eb5130ed6bf8ff52109a3b9b1e7) add Light and Firm alongside the original Standard response. Each paint layer remembers its choice. The menu shows radius at half pressure. The existing fixed radius remains available.
- The recognizer now follows intermediate UIKit samples in order, uses the final touch once and stops on cancellation. Fill tools also check intermediate movement against the tap tolerance. Hit testing, the stroke limit and the single undo command remain in place.
- All five patches applied. Four staged Swift sources passed syntax checks for arm64 iOS 17. Source checks rejected six simulated omissions. The local Swift interpreter was unavailable. [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52125582821/job/161180241153).
- No full build or physical test ran. Version 0.0.5 (5) awaits signed installation, launch and a visible model in Metal. Next check [Pencil input](orcapad/README.md#pencil-tools) on the iPad with a fast corner, a cancelled fill, layer switching and single-step undo.

## 2026-12-27 · Pencil tools, layer heights and relative transforms

- [Painting](https://github.com/michl4488/OrcaSlicer-iPad/commit/2baafbba6b2ee6426a187f5d219296061143a0ae) remembers settings separately for supports, seams and colors. Choose the double-tap action, target a printable part before painting or clearing, and select radius or fill angle presets. [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52118242111/job/161156794168).
- [Variable layer height](https://github.com/michl4488/OrcaSlicer-iPad/commit/3c9e95c8dc12704ed6d27bc1a584609862eca8b7) accepts a band center in mm or percent. Changes to the selection, document revision or preset configuration invalidate stale edits. The [Linux bridge test](orcapad/README.md#check-model-edits-without-slicing) initially failed at `profile undo`. Capturing the previous profile before writing or clearing it fixed the failure. [Regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52118925351).
- [Move by and Scale by](https://github.com/michl4488/OrcaSlicer-iPad/commit/8effe0c6107eab5992a3b3b82410e69874b5ae5b) preview coordinates or local dimensions for one instance. Apply a multi-axis offset or proportional resize in one edit. Scaling includes both inch conversions. [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52119350937/job/161160387567).
- The staged bridge linked against the cached Linux host archive. A 20 mm cube passed the 2 mm band edit at Z = 10 mm, profile undo, redo and reset, XY movement, 125% scaling and undo. All five patches applied together. Changed Swift sources passed syntax checks. Source checks detected 12 deliberate omissions in memory. The local Swift interpreter was unavailable.
- No full build or physical test ran. Keep 0.0.5 (5) pending signed installation, launch and a visible model in Metal. Next run the [device checks](orcapad/README.md#touch-and-pencil-checks) on a multipart model, switch tools and parts, then verify band placement, selection changes and single-step undo.

## 2026-12-27 · Profile compatibility, setup, search and history

- [Compatibility and Setup](https://github.com/michl4488/OrcaSlicer-iPad/commit/4516d34c4fbd76a936abd705d1d75dda59450fbb) read filament and process flags after restoring or switching presets. Setup filters printers and filaments independently. Adding compatible filaments uses the active engine configuration. [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52116862577) and [Shellcheck](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52116862556) passed.
- The [focused Linux bridge test](orcapad/README.md#check-printer-changes-without-slicing) linked the existing host archive. Selecting the A1 combination, switching to the Prusa MK4 and returning to the A1 produced the expected compatibility flags for both PLA and Standard profile pairs. No slicing or printer access was involved.
- [Search and history](https://github.com/michl4488/OrcaSlicer-iPad/commit/2823cfdcf3e6a179cbfaf294850b68a0150c5fc1) support vendor, origin, favorites and multiple search terms. History retains up to eight confirmed system or user selections per kind. Tapping the active preset leaves edits intact. [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52117141444/job/161153275791).
- All five patches applied. The three changed Swift sources passed syntax checks for arm64 iOS 17. Source checks caught nine deliberate omissions and a simulated stale filament read.
- Next [test the wizard](orcapad/README.md#set-up-profile-lists) and [profile selectors](orcapad/README.md#find-a-preset) on the signed iPad, including canceled switches, additional slots and restart. No full build or physical test ran here. Version 0.0.5 (5) awaits the signed installation, launch and Metal model check for 0.0.6.

## 2026-12-27 · Inspect and compare preview ranges

- [Plate selection and exact layer intervals](https://github.com/michl4488/OrcaSlicer-iPad/commit/9f2807fb252ca61ac7d33ad7c7ab3711ed137fb9) keep the slider and step controls inside a selected plate and accept inclusive layer ranges. [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52115009110).
- [Line type isolation and session bookmarks](https://github.com/michl4488/OrcaSlicer-iPad/commit/46beb1c10d80dbeffb07199509d21167ebb781fc) reuse the preview store. Restoration checks the toolpath identity and bounds before applying the plate, layer range, move and visibility settings. Bookmarks hold no mesh or path buffers. [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52115293050/job/161147368965) and [Shellcheck](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52115293064) passed.
- All five patches applied. The three changed Swift views passed syntax checks for arm64 iOS 17. Integration checks detected eight deliberate omissions and incorrect restoration order. New regression cases cover nonzero plate offsets, invalid intervals, step limits, line type isolation and stale positions.
- Next [compare two positions on a signed iPad](orcapad/README.md#compare-toolpaths), including one-layer mode, VoiceOver controls and a second plate. No full build or physical test ran here. Version 0.0.5 (5) remains current pending signed installation, launch and Metal model display for 0.0.6.

## 2026-12-27 · Layer and move navigation

- [Jump to layer](https://github.com/michl4488/OrcaSlicer-iPad/commit/e98ed21a78e45cef53e3f072ef116328e00cc9e0) offers the first, middle and last layer, direct entry and nearest print Z on the active plate. The search uses the loaded engine heights, including variable spacing and repeated Z values. [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52113241232) and [Shellcheck](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52113241169) passed.
- [Jump to move](https://github.com/michl4488/OrcaSlicer-iPad/commit/9db8eb21b4e7391ca72403efa8ec80e97925b00e) searches the top visible layer in either direction by move type and optional extrusion role. Only Go changes the scrubber position. The panel reports hidden moves and preserves the current filters. [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52113548045) and [Shellcheck](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52113548010) passed.
- All five patches applied. The changed Swift views passed syntax checks for arm64 iOS 17. Source checks covered all ten pinned move types and six visibility settings. Seven deliberate omissions were detected. The new Swift regression cases cover plate boundaries, repeated heights, invalid numbers, searches at both ends of a layer and segment offsets.
- Next [test the navigation controls](orcapad/README.md#navigate-the-preview) with a fresh local slice on the signed iPad. Check the first, middle and last layers, seam positions, visibility and keyboard shortcuts. No full build or physical test ran here. Version 0.0.5 (5) awaits the signed installation, launch and Metal model check for 0.0.6.

## 2026-12-27 · Mac preflight and first device report

- [Mac preflight](https://github.com/michl4488/OrcaSlicer-iPad/commit/74fb90865656c16aa861db9d306a722b56f00af3) checks local prerequisites before staging. Seven simulated cases passed on Linux, covering success, invalid bundle ID, missing GMP or MPFR headers, unavailable iOS SDK, unusable Homebrew Bash and missing Ninja. None created a build directory.
- [Device check](https://github.com/michl4488/OrcaSlicer-iPad/commit/9d2c13471e873a3f3b67e165f07edba8beaf0498) separates runtime details from manual observations in About. All five patches applied. The two changed app files passed Swift 6 syntax checks for arm64 iOS 17. Five deliberate integration omissions were detected. [Linux regression checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52101630137) and [Shellcheck](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52101630165) passed.
- Next run [doctor on the Mac](orcapad/README.md#generate-the-signing-project), then use [Personal Team signing](orcapad/README.md#install-with-a-free-personal-team) and [record the cube test](orcapad/README.md#record-a-device-test) on the iPad. No Xcode build, signing, physical launch, rendering or clipboard test ran here. Version 0.0.5 (5) remains current until the physical 0.0.6 criteria are confirmed.

## 2026-12-27 · Smart fill, Bucket fill and Triangle

- [The paint panel](https://github.com/michl4488/OrcaSlicer-iPad/commit/43c5dce97b0461e5d1ca412a7fb3341a3a2dc6d3) routes single taps to the existing OrcaPad fill command. The tool and angle are fixed for the contact. Moving the Pencil beyond eight screen points cancels a fill. Narrow windows use a menu. Pressure and radius remain brush settings.
- A focused Linux test reused the cached engine and staged bridge object. On a cube, 30° Smart fill covered the top and stopped at the sides. Triangle changed one facet. Bucket fill and bucket erase preserved the neighboring color. Layer isolation and fill undo/redo passed. All five patches applied, four changed Swift sources and the input tests passed syntax checks, and seven deliberate omissions failed the integration checks. [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52093733257/job/161078327569).
- Next verify the [compact tool menu, tap cancellation and fill results](orcapad/README.md#pencil-tools) on the signed iPad. No full build or physical input test ran here. The version remains 0.0.5 (5) pending the 0.0.6 installation, launch and Metal model check.

## 2026-12-27 · Undo and redo complete Pencil strokes

- The [staged bridge extension](orcapad/stroke.patch) applies all brush samples to one native TriangleSelector and commits a changed stroke once. A failed hit discards the pending selection. The original C API for individual spheres remains available. The app allows 128 brush samples or 256 hit tests per stroke.
- [Linux stroke checks](orcapad/README.md#pencil-stroke-regression) passed against the cached host engine with only the bridge and test compiled. A three-point stroke and a 128-point stroke each advanced the revision and history once. Undo restored the previous geometry. Redo restored the complete short stroke. Misses, invalid samples and empty erasing preserved redo. Support, seam and color layers matched the single-point geometry on the test cube. Eraser undo restored the color layer.
- Five staged patches, Swift 6 syntax for the changed sources, the arm64 iOS 17 C header and the staged dependency paths passed targeted checks. No full build or physical test ran. Version stays at 0.0.5 (5) pending the signed installation, launch and Metal model check for 0.0.6.
- [Push checks for 726128b2](https://github.com/michl4488/OrcaSlicer-iPad/commit/726128b22f72de2103a16a94443c79dcdf27265a) passed the Linux regression suite. ShellCheck flagged two literal shell expressions and an export that masked Git failures. The follow-up separates the assignment, passes the fetch script to a child shell and matches literal linker variables. Local fixtures verified all 27 link flags, fetch success and failure, and source reference export and failure.
- Next check the packaged extension in Xcode and verify [Pencil Undo and Redo](orcapad/README.md#pencil-tools) on the iPad. Dense-mesh interaction latency and memory use remain unmeasured.

## 2026-12-27 · Pencil painting and layer heights

- [Pencil tools](https://github.com/michl4488/OrcaSlicer-iPad/commit/a361b5016a3a1719882613d6984b5cf72c077052) route pressure-sensitive strokes to the original support, blocker, seam and multi-filament painters. The existing variable layer height strip is available from Brushes. Barrel double-tap switches between paint and erase or between increasing and decreasing height. The Metal overlay uses a vertex buffer, selected instance coordinates and configured filament colors.
- All four patches applied to the pinned sources. Seven changed Swift sources and the input tests passed syntax checks. Eight intentional omissions failed their source checks. [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52089089867/job/161063335639), including the Swift brush input test path. No full build or physical input test ran in this session.
- The bridge stores one undo step per changed dab. The app rejects strokes beyond 48 dabs or 96 hit tests before submission. A failure during submission can leave partial changes. Single-step undo for a complete stroke remains open.
- Next verify the signed 0.0.6 installation and Metal model view, then perform the [Pencil checks](orcapad/README.md#pencil-tools). Device pressure, double-tap, frame rate, annotation alignment and sliced output still require validation. Version stays at 0.0.5 (5).

## 2026-12-27 · Numeric model editing

- Move, Scale and Rotate use the existing OrcaPad decimal parser. Numeric entry accepts decimal commas, points and a pasted minus sign. Invalid angles and overflowing conversions are blocked before individual or group rotation. The fields retain model precision when left untouched.
- Switching transform tools keeps an expanded panel open. Angle entry and stepping use separate rows. Selection changes reset the editor and queued panel actions verify their target.
- The new source check failed on the previous input path and passed after applying the three integration patches. Linux Swift 6 syntax checks passed for the touched iOS sources and the combined test script. Six deliberately removed safeguards were detected. The local Swift frontend lacks interpreter support, so [runtime tests](orcapad/tests/TransformEntryChecks.swift) with the original parser remain pending. No full build or device test ran in this session.
- Next verify signed installation, launch and Metal viewing for 0.0.6. Run the [numeric entry and selection checks](orcapad/README.md#touch-and-pencil-checks) with touch, Pencil and a hardware keyboard, including narrow windows.

## 2026-12-27 · Offline preset files

- [File and Prepare](https://github.com/michl4488/OrcaSlicer-iPad/commit/e931345245ea28fc5ef3fe07cc2ace28afd2c3ee) share the preset import and export controls. Standalone JSON imports use the existing sandbox copy helper. Vendor imports keep access to the selected parent folder while the original reader opens the index and its sibling files.
- Plate type and filament slot changes invalidate previous G-code. Both slice commands reject an in-progress preset change. Critical warning handling, including the open A1 warning `1000C001`, remains unchanged.
- [Linux regression checks passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52037933882/job/160899668615). The new Swift test covers single and multiple vendors, missing pairs, hidden entries, symlinks and nested folders. Locally, all three patches applied and 21 staged Swift sources passed syntax checks for arm64 iOS 17. The source checks caught seven deliberate omissions. All 4,604 machine, filament and process references checked across BBL, Prusa and Creality point to existing files.
- Xcode compilation of these changes and runtime checks remain open. Next run the [Files and preset checks](orcapad/README.md#offline-preset-files) on a signed iPad, including inherited values after reload and export after a slot change. Version 0.0.6 still requires installation, launch and Metal model viewing on physical hardware.

## 2026-12-26 · Rapid preview changes

- The previous loader could silently drop a new slice during a read and mark the job as consumed. [Preview loading](https://github.com/michl4488/OrcaSlicer-iPad/commit/941b21e5b6576017fd54cfdfee46931b8d01c919) now serializes the original readers, retains only the newest waiting request and discards superseded successes and failures. The store clears the previous geometry and identity when replacement starts. A delayed color lookup must still match the active job.
- Both patches applied and reversed cleanly. The Linux preflight parsed 109 Swift sources and matched 14,949 profiles. The local Swift interpreter was unavailable. The [first CI test](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52017362603) assumed five events across two scenarios with six events. The revised test checks each sequence independently. [All ten tests passed on a0368d06](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52017496280/job/160833843134), including the Swift queue test. The push workflow skipped the unsigned archive.
- Next verify the nightly archive and [rapid preview changes](orcapad/README.md#rapid-preview-changes) on a signed iPad. No new physical evidence for 0.0.6.

## 2026-12-26 · Touch controls and preview navigation

- [First touch checkpoint](https://github.com/michl4488/OrcaSlicer-iPad/commit/29b8cc44b0c1b13325be52ced2fefdbcab4b5541) exposes Move, Rotate and Scale near Add. Optional Pencil editing keeps finger drags on the camera. Both Metal canvases support combined pan and zoom. Interrupted transforms discard their transient preview.
- The system appearance is the default for new installations. The sidebar adapts to short windows. Favorites use the filtered printer, filament and process lists and retain the original selection and unsaved-edit paths.
- Preview has a scrollable left legend, right layer controls, move stepping and bounded playback. The track retains its initial handle. One-layer mode survives reload. The time readout uses a per-layer cache without changing the toolpath or engine.
- Linux preflight passed for both patches, 108 Swift files (syntax only), 14,949 profile files and nine Python tests. Twelve isolated omissions in scratch copies were detected by source checks. The earlier archive job covers the export commit only. Next check the nightly archive, then [verify touch and Pencil behavior](orcapad/README.md#touch-and-pencil-checks) after signed installation. No device evidence for 0.0.6.
- Race triage matched 340 read/write reports in MeshSplitImpl and 11 write/write reports in ConflictChecker to code addressed by [upstream #17388](https://github.com/OrcaSlicer/OrcaSlicer/commit/8f7fe7b54be74effac0cad498dbeb4c604940c57). These counts include repeats. No fix has been applied. An isolated sanitizer comparison remains open.

## 2026-12-26 · Offline export and 1000C001

- Rechecked all 30 retained Linux outputs against their recorded fingerprints and bridge logs. Each A1 file reached 65 °C with a 45 °C vitrification threshold and a critical 1000C001. The [processor](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode/GCodeProcessor.cpp#L6920-L6934) retains the maximum M140/M190 S value across shutdown. Its warning test includes equality and has no enclosure check. The [CLI](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/OrcaSlicer.cpp#L521-L527) writes result.json only on Linux. The harness now flags thermal review separately from measured process exit codes. No desktop run or device observation yet.
- The original app wrote unreviewed G-code into Files-visible Documents and shared it in two views. Preview now uses private temporary storage. The Files picker copies only a current single plate after committing pending edits, checking all critical warnings and matching the engine byte count. Sliced 3MF actions are withheld pending equivalent warning handling. No change to the pins, scheduler, warning severity or profiles.
- Local checks passed for 107 staged Swift files (syntax), 14,949 profile files and nine Python tests including CLI fixtures. Next verify the Mac export tests, archive and [device behavior](orcapad/README.md#offline-export-checks). No reference print clearance.

## 2026-12-26 · Unsigned iPad archive verified

- [Both jobs passed at 1efd9eff](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51905800954). The [Mac log](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51905800954/job/160479487272) shows Xcode 26.6 built the device library from 499 objects before the OCCT merge, linked the app and completed the Release archive. The checks verified arm64, iPad family, iOS 17.0 minimum, bundle ID `io.github.michl4488.iPadOrca`, version 0.0.3 (3), source identity and packaged resources. The temporary unsigned IPA was 32,689,541 bytes. CI did not upload it. Linux regressions also passed.
- **Next device check** — follow the [Mac build and signing instructions](orcapad/README.md#unsigned-device-archive). A local Mac with Xcode, a development team and the paired M1 iPad are required. Verify launch, Files import, Metal navigation, printer and filament selection, slicing, cancellation, re-slicing and actual layer navigation offline. No signing, installation or physical validation has been performed here.
- **Open engineering work** — compare the [blocked host exports](orcapad/HOST_RESULTS.md) with the original desktop reference. Preserve warning visibility and verify the path from a critical slice warning to the preview before print validation. Investigate the sanitizer reports below without changing the approved engine pin.

## 2026-12-26 · ThreadSanitizer findings

- A separate Linux build used the same host contract script with `ORCAPAD_HOST_SANITIZE=thread`, Clang 17, line tables and the Swift toolchain's dispatch and Blocks runtimes. The 142,996 functional checks passed, but the process exited 66 with **394 data race reports**. Counts include repeats and do not identify 394 distinct bugs. No reports were suppressed.
- Of the top source locations, 340 were in [MeshSplitImpl.hpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/MeshSplitImpl.hpp#L247-L279) where a worker reads its edge slot and another can write the opposite face. Eleven were in [ConflictChecker.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode/ConflictChecker.cpp#L289-L302) where parallel iterations write the same flag. The remaining locations were Eigen I/O (15), Orient (10), STEP (7), oneTBB (5), libnest2d (3) and GCode.hpp (3). A reported location alone does not establish the root cause.
- Two focused runs linked the measurement client to the instrumented archive and used the A1 cube with existing vendor caches. Each mode completed once without a sanitizer report. Both exports matched the corresponding Release checks and both remained blocked by 1000C001. This does not clear the full-suite findings. Sanitizer runs are excluded from all performance results.

## 2026-12-26 · First linked Linux host run

- Built the original Release host archive and linked ABI 45 with Clang 17 on Linux x86-64 (two CPUs, 8 GiB). All 142,996 upstream contract checks passed. This excludes ThreadSanitizer, Apple linking and hardware tests.
- Reproduced a serial-only stall. The barrier in OrcaSlicer Thread.cpp uses the current arena size even when global_control allows only one thread. The measurement driver now enters a one-slot arena for serial tests, passes an explicit output directory and isolates vendor caches per run. No changes to the original engine or automatic concurrency.
- A diagnostic run of all five models in each mode produced matching settings, layer heights, material, motions and commands. ABI 45 read back all ten previews. The cube had 100 layers and 44,699 segments. The 500,000-triangle fixture had 300 layers and 1,217,177 segments.
- **Print validation blocked.** All ten runs reported 1000C001. The pinned A1 settings specify a 65 °C plate and 45 °C filament vitrification threshold. GCodeProcessor checks the threshold directly. Desktop Plater.cpp describes a risk of clogging in an enclosed environment. The pyramid also reported the two traditional timelapse compatibility codes 10018003 and 1000C003. Keep the profiles and bridge severity unchanged. Compare the desktop reference and review the warnings before any print validation.
- [Thirty cold-cache Release measurements](orcapad/HOST_RESULTS.md) completed with matching output per model. All were blocked by the original warnings. Median processing of the complex model took 5.675 s with one slot and 3.363 s with automatic scheduling on this host. Small-model processing was slower with automatic scheduling. No tuning decision follows from the host alone.

## 2026-12-26 · Unsigned build host

[The second arm64 job](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51903909016/job/160473495188) also expired before runner acquisition. GitHub cited arm64 capacity constraints. Linux regression checks passed. Use the standard hosted `macos-26-intel` image in the same workflow. The device target remains `arm64-apple-ios17.0` with the iPhoneOS SDK. Neither the host architecture nor this unsigned build provides device performance evidence. Check runner acquisition, archive and app link separately.

## 2026-12-26 · Profile integrity and host instrumentation

- The staged resources match all 14,949 JSON files in the approved engine profile tree byte for byte. Its catalogs list 1,483 machines, 9,131 filaments and 3,799 processes, including inherited entries. These counts do not establish the number of selectable profiles.
- Six Linux harness tests passed, including altered and misplaced profile files and inconsistent phase boundaries. Clang 17 compiled the updated measurement client against the pinned bridge and scheduler headers. The new process interval uses the existing ABI 45 markers around the original `Print::process()`. No change to engine or scheduling.
- To reproduce the Linux dependency setup with Clang, use OpenCASCADE 7.6 development libraries, GMP and MPFR. Run `bash ipad/orcapad/upstream/Bridge/tools/fetch-host-headers.sh`, then set `ORCAPAD_HOST_EXTRA_INCLUDES` to the absolute Bridge/cache/host-headers directory and its eigen3 subdirectory, separated by a colon. Use `ORCAPAD_OCCT_INCLUDE` for a nonstandard OpenCASCADE include directory. This uses the same Boost, Eigen and CGAL headers as the Mac build.

## 2026-12-26 · Pinned checkout and device preflight

- [Mac job on 7f94f17f](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51877666583/job/160389388000) was cancelled before runner acquisition. GitHub reported arm64 capacity constraints. Linux regression checks passed. No Apple compiler or device result yet.
- Verified both full checkouts against the gitlinks below. The bally199 branch tip still matched 7e5e564a. On Linux, Swift 6.1.2 parsed all 106 staged sources for arm64 iOS 17. The new preflight rejected a mismatched Swift ABI and a syntax error in temporary copies. The upstream source architecture audit passed with `ORCAPAD_XCFRAMEWORK=none`. The committed upstream archive fails its header check (ABI 42 versus 45). The device path now checks the rebuilt header before linking.
- The pinned parity checker counted 122 done, 22 partial, 10 missing, one deferred and nine inapplicable features (86% by its formula). Its Markdown freshness check failed. These are upstream manifest claims, not tested iPad Orca coverage.
- All four benchmark harness tests passed and all five inputs were generated. The pinned desktop dependency recipe uses oneTBB 2021.5.0. OrcaPad compiles 32 scheduler units from 2022.3.0 with resumable tasks disabled. An isolated Linux Release probe with that source list observed one concurrent task under the serial limit and two by default on this host. No slicing timings follow from that probe. Upstream reports sanitizer findings in libnest2d, face neighbors, ConflictChecker and Orient. Reproduction remains open.
- Next verify the Linux host contracts and run the cube comparison. Keep the first unsigned Xcode archive and signed M1 launch separate.

## 2026-12-26 · Offline integration · 0.0.3 build 3

[Build instructions](orcapad/README.md) · [Roadmap](ROADMAP.md)

- Verified the bally199/OrcaPad gitlink to OrcaSlicer 74449c73, version.inc **2.5.4**, and bridge header ABI 45. The approved parent remains 7e5e564a on dev/orca-2.5.3. Reuse the existing SwiftUI, Metal, migration, preview and libslic3r paths. The original prototype is retained separately.
- The compact toolbar previously switched to Print after a slice. Keep Slice available after completion, preserve cancellation and the job-ID transition to Preview, and omit device and plugin entry points. Keep the original filament migration and backup logic. Runtime behavior is unverified.
- Local Linux checks passed on selected pinned files. Applied the patch to eleven files and compared the results byte for byte, parsed the plist and project YAML, checked shell syntax and compiled a C11 ABI assertion. Matched three A1 presets and two other machines (Prusa and Creality) to their catalogs and parent names. These checks do not resolve inheritance or run Swift.
- A temporary nested Git fixture with local test IDs exercised staging and rejected a wrong gitlink and dirty dependency. The source check also rejected a missing AGPL file. Direct GitHub cloning was unavailable in this environment. No full checkout, host contracts, XCFramework, app link, unsigned IPA, signing, installation, device run or reference print was verified. Prior CI results concern the prototype.

## 2026-12-26 · Offline Release comparison tooling

- Added [reproducible inputs and measurement commands](orcapad/README.md#release-comparison). The A1 fixture now checks the parent chains and five machine templates. The process inherits grid and an enabled prime tower, so the benchmark explicitly selects 15% Gyroid and disables supports and the tower.
- Linux checks on selected pinned sources passed. Four offline tests covered fixture sizes, edge pairing, signed volumes, the 500,000-triangle STL hash, invalid exports and measurement drift. Two input preparations, including a nested Git fixture with local test IDs, produced byte-identical models and CLI settings.
- Compiled the C++17 measurement client to an object with GCC, -O2 and -DNDEBUG against the original bridge header and pinned oneTBB headers with the upstream resumable-task guard. No engine was linked or run. The parser tests use synthetic text only. No timing, CPU, memory, G-code quality or device results are claimed.

## 2026-12-26 · Device build entry point

The existing iPad workflow invokes `sh ipad/check-mac.sh` for the pinned arm64 device archive. On the fork's hosted Mac it initializes only the two required submodules and uses the upstream Xcode selection script and checksum-pinned XcodeGen. Local Macs use the [documented prerequisites](orcapad/README.md). No signing, installation, upload or printer access is part of this check. Record the Actions result separately. A queued job is not a successful build.

## Next checks

1. Reproduce Linux contracts and the unsigned macOS device build. This Linux environment lacks clang++, host development headers, Xcode and Apple SDKs. Validate signing and launch independently on an M1 iPad Pro. Check offline Files import, Metal manipulation, profile selection and migration, repeated Slice and layer scrubbing.
2. On the first reproduced engine build, verify the linked scheduler and observe concurrent work. The bridge compiles 32 oneTBB 2022.3.0 units with resumable tasks disabled and retains an allocator shim. The desktop TBB recipe references 2021.5.0. Verify the actual macOS ARM64 dependency and iPad build viability before changing anything. Reproduce upstream TSan findings involving libnest2d vertex caches, face neighbors, ConflictChecker and Orient separately from timing.
3. Run the new host and desktop harness on identical cube, pyramid, step, hollow and approximately 500k-triangle STL inputs. Record hashes, resolved presets, settings, timing boundaries, versions, device, repetitions, wall and phase times, CPU concurrency, peak memory, layers, material and geometry. Separate sequential, parallel and original desktop results by host, Mac and iPad. No performance numbers yet.
4. Check local G-code against the [reference setup](ROADMAP.md#reference-setup-for-010), including nozzle, plate, 15% Gyroid and disabled supports. Audit export, profile interchange, support, multicolor, variable layers, editing, cutting and painting in stages. Review network code offline only.

## Earlier prototype results

The remaining entries cover the original preview. Its regression checks are `sh ipad/validation/check-core.sh` and `sh ipad/check-mac.sh --prototype`.

## Package I · Native A1 input validation

- Added unmodified libslic3r/LocalesUtils.cpp and the repository fast_float headers to the standalone archive when available. Added numeric round-trip and malformed input tests.
- Converted the resolved A1 subset to typed C++ inputs, including printer height limits, Gyroid fraction, PLA flow constraints, material temperature bounds and both Textured PEI stages. The test passes settings as arguments without machine scripts.
- A clean host Release build and subsequent CTest run passed upstream_modules, pyramid_bridge, profile_numbers and a1_reference. The latter rejects 15 invalid cases in Python and 15 in C++. The arm64 freestanding C header check passed.
- The current sparse CI checkout omits fast_float. Linux passed on 46c8ebbb without testing these additions. The Mac job was queued at review. [Build requirements](engine/README.md#a1-reference-inputs) explain optional coverage. Python still resolves inheritance. Native DynamicPrintConfig, full Print processing and app integration remain open.

## Package H · Offline A1 profile reference

- Checked inherited preset identity and cycles, machine dimensions, process and filament compatibility, plate temperatures, nozzle temperatures and volumetric limits. The previous desktop export selected Cool Plate. The reference now explicitly selects Textured PEI Plate at 65 °C for both stages with one PLA Basic profile, 220 °C nozzle, 15% Gyroid, no supports and no prime tower.
- Passed `python3 ipad/engine/check-a1-profile.py` with 15 negative cases. OrcaSlicer 2.5.4 confirmed the settings on all four desktop fixtures with unchanged dense errors. Only the offline desktop comparator generates temporary exports.
- Linux passed on cbdaccbf. The Mac job was cancelled without a compiler diagnostic. The Python reference still needs native configuration loading. No AMS or network operation is involved.

## Package G · First-layer elephant foot compensation

- Pinned the A1 Standard no-raft value and imported the width-to-offset rule from ElephantFootCompensation.cpp. All 17 generated files match a fresh extraction at 70c9b161.
- Applied one conservative inset per orthogonal island, including holes. Protected narrow webs and tiny islands. The original contour and area are preserved while walls, bottom fill, path length and volume follow the new geometry.
- [Desktop checks](validation/DESKTOP.md#first-layer-compensation) cover both wall roles and both axes on layers 1 and 2. Maximum coordinate difference across four fixtures was 0.0003 mm. Diagonal contours and islands over 128 simplified edges remain uncompensated. Desktop local width sampling is still open.
- Passed 47 Swift Release tests, 154 Gyroid points, 200 analytical sections, 200 offline views, two host CTests, the arm64 C header check, C++ sanitizers and four desktop comparisons. The preceding [Linux job passed](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51542425119). Xcode and signed device checks remain separate.

## Package F · Dense fill around openings

- Applied first-layer overlap and half-spacing. Added short bottom turns and adapted the exclusive-neighbor rule from FillRectilinear.cpp to split dense strokes into bands around holes.
- Kept turns on individual straight edges, including hole edges and full bridges. Checked every segment against two staggered openings, separate islands and the hollow square. Exposed final top lines remain independent.
- [Desktop measurements](validation/DESKTOP.md#dense-paths) now check turns by layer. Absolute dense layer error fell from 7.34% to 1.02% on the hollow part and from 1.32% to 0.78% on the cube. Hollow total travel fell from 9227 to 7235 mm compared with package E. Material includes the new turns.
- Passed 44 Release tests, 154 Gyroid points, 200 analytical sections, 200 offline views, two host CTests, the arm64 C header check, C++ sanitizers and four OrcaSlicer 2.5.4 comparisons. First-layer compensation, full contour chaining and signed device testing remain open.

## Package E · Layer entry and Gyroid ordering

Both jobs passed on e0209939 in [run 51507039275](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51507039275).

- Measured aligned seam offsets and direct layer links against desktop. Read the next wall entry in the selected sequence without copying the next layer.
- Adapted the pinned exact solver with a final link cost. Added upstream nearest-next and chain travel for 9–64 waves, compared forward and backward routes and guarded the combined 3D distance including Precise Z.
- [Four-model comparison](validation/DESKTOP.md#aligned-wall-entries) preserved material lengths and reduced combined travel by 2.016 mm on the cube and 158.327 mm on the hollow part. In-layer travel alone increased. The pyramid uses a different aligned corner.
- Passed 43 Release tests, 154 Gyroid points, 200 analytical sections and offline views, two host CTests, the arm64 C header check and the desktop comparison. Device verification remains open.

## Package D · Motion and material preview

- Added straight links from the final material exit to the next layer entry at actual print Z. Skipped empty layers and tested vertical moves, open paths, closed loops and Precise Z.
- Separated material length by role, in-layer travel and layer changes in the checker. Verified unchanged material lengths across [four fixtures](validation/DESKTOP.md#local-motion-estimates). The cube has 99 changes covering 2061.599 mm. The pyramid has 97 covering 848.349 mm.
- Enforced A1 fill width and nozzle height limits at the C boundary. The ASCII STL reader now rejects incomplete facets and misgrouped vertex triples.
- Computed total material once during slicing. The English preview shows estimated layer and model volumes including hidden paths. All 29 wall-only presets match the sum of their layer wall volumes.
- Local checks passed for 41 Release tests, 154 Gyroid points, 200 analytical sections, two host CTests, C++ sanitizers and the four-model desktop comparison. The project and Swift syntax checks passed. Verify the material row in Xcode and on iPad. No machine timing or collision checks.

## Package C · Bridge reach and dense paths

Both jobs passed for 30f853de in [run 51477957748](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51477957748). The iPad build was unsigned.

- Adapted lower Gyroid anchoring and clipped the reach to the contiguous inset. The step's left endpoint gap fell from 2.357 to 0.746 mm. Extended rows cross underlying Gyroid and avoid same-layer intersections in the test.
- Ordered final top strokes, added short straight-edge extrusion turns on simple internal regions and kept split rows separate across holes. Hollow in-layer travel fell from 13256 to 8205 mm.
- Added [per-layer dense length checks](validation/DESKTOP.md#dense-paths) against OrcaSlicer 2.5.4. Absolute errors range from 1.32% to 7.34%. Full boundary chaining, partial ledge walls and matching support rims remain open.
- Local Release checks passed for 37 Swift tests, 154 Gyroid points, 200 analytic sections, two host CTests, C++ sanitizers, 200 HTML views and four desktop fixtures. Xcode and physical testing remain separate.


## Package B · Material totals and reference checks · 0.0.3

1. Verified the pinned A1 nozzle, process widths, layer heights and Bambu PLA Basic diameter. Missing diameter leaves length unknown. Invalid CLI inputs are rejected.
2. Precise Z already passes the actual layer height to Flow. A 3.94 mm cube ends with 0.188 mm layers. The last wall and roof volumes match independent calculations.
3. At 0.200 and 0.212 mm layer heights, the thick round bridge retains a 0.4 mm diameter and a cross section of 0.125664 mm².
4. Tests cover implicit wall closure, explicit solid ring returns and open bridge segments without closing them.
5. The checker sums nominal role volumes over the model. Optional filament length uses the supplied diameter. Travel stays separate.
6. The [four-model comparison](validation/DESKTOP.md#model-material) measures 1.20–3.56% less model filament than OrcaSlicer 2.5.4 after applying the reference flow ratio. The desktop file residual is excluded.

Local Linux Release checks passed for 37 Swift tests, 154 Gyroid points and 200 analytical sections. Missing profile fields and five invalid diameter arguments were checked separately. All 398 nonempty heights and all five bridge direction checks passed. Next, address the short bridge anchors and the partial top boundary together. No signed iPad launch or printable output.

## Package A · Stepped roofs, travel and material · 0.0.3

The [Apple job for 6b46793d](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51446790505/job/158977865828) passed all 32 Swift tests and built the unsigned app and static archive. Only the lipo argument order failed. The archive now precedes `-verify_arch arm64`. The [follow-up Mac build for 4f6470fe](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51477227096/job/159080775530) passed the unsigned app build, engine archive and arm64 verification.

1. Added [support rim and bridge bounds](validation/DESKTOP.md#step-support-and-partial-roof) on layers 45–47, including a check for spurious bridges.
2. Captured the partial roof reference. The second wall on layer 50 still spans the ledge. Changing that closed loop needs a corresponding fill boundary.
3. Reordered disjoint wall loops using the original chain solver. Two test gaps together reduced travel from 239.14 to 161.23 mm. Nested loops retain the old order.
4. Reused the pinned Flow::mm3_per_mm for normal and round internal bridge sections.
5. Added per-layer nominal cubic millimeters by role to SliceKit and the JSON checker. Missing filament diameter leaves length unavailable.
6. Checked independent bead areas, zero and 15% Gyroid cubes and travel-only gaps. Linux Release passed 34 Swift tests, 154 Gyroid points, 200 analytical sections, both CTest cases and the arm64 iOS C interface compile. All 398 nonempty heights and the five bridge angle tolerances passed against desktop 2.5.4.

## Apple geometry imports · 0.0.3

The [macOS job for 5a145826](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51435753676/job/158939969959) reached Xcode 26.6 but stopped during Swift package compilation at the CGPoint equality check in Toolpath.swift. SliceKit, the command-line checker and tests now explicitly import CoreGraphics where available. Linux Release checks passed for 32 Swift tests, 154 Gyroid reference points and 200 analytical sections. A new travel test covers both coincident and separated path endpoints. The Apple build still needs confirmation.

## Stepped roofs and travel checks · 0.0.3

The [lower step comparison](validation/DESKTOP.md#internal-bridges) now measures 54.4° against 53.1° in OrcaSlicer 2.5.4. Projecting the continuing wall next to the ledge reduced the error from 72.1° to 1.3°. The other four directions still agree to 0.1° and all 398 nonempty layer heights match. Bridge endpoints and support rims still differ. The new 2° comparison rejects the previous step output.

Local Release checks passed for 31 Swift tests, 154 Gyroid reference points, 200 analytical sections, both CTest cases, the arm64 iOS C interface compile and C++ sanitizers. A two-island test with a through-hole verifies path preservation and one travel move per gap.

In [run 51415027950](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51415027950), Linux passed. GitHub could not assign a hosted Mac to the unsigned job. No build steps ran. The next Mac check is `sh ipad/check-mac.sh` with full Xcode, followed by `sh ipad/engine/check.sh ipad "$(mktemp -d)"`. A signed iPad launch remains unverified.

## Internal bridges and the final wall · 0.0.3

The A1 Standard preview adds a support rim, red internal bridge paths and a single outer wall on the final plane of multi-layer models. The [Linux desktop comparison](validation/DESKTOP.md#internal-bridges) matches 398 nonempty layer heights and all five bridge heights across four models. Four dominant directions agree to 0.1°. The lower step measures 125.2° in the preview and 53.1° on desktop. Bridge anchoring and path lengths still differ.

Local checks passed for 29 Swift Release tests, 154 Gyroid reference points, 200 analytical sections, both CTest cases, the arm64 iOS C interface compile and C++ address and undefined behavior sanitizers. The offline viewer passed control checks on 200 layer views. SwiftUI passed parsing only. Xcode and signed device tests are pending. No mobile G-code output.

## Sloped solid regions · 0.0.3

The A1 preview now projects neighboring fill surfaces under sloping walls and merges small sparse regions into the solid band. The [desktop comparison](validation/DESKTOP.md#pyramid-shell) matches all 65 pyramid Gyroid layers and all 88 layers containing dense paths. Total Gyroid length differs by −0.14% from OrcaSlicer 2.5.4 on Linux. Dense path length is still 4.54% shorter. Narrow rings and compact tips use approximate centerlines.

Local Release checks passed for 27 Swift tests, 154 Gyroid reference points, 200 analytical sections, both CTest cases, the arm64 iOS C interface compile and C++ address and undefined behavior sanitizers. Regression tests cover the first layer of thin parts, mixed layers, zero sparse density, separate islands and the last dense layer. All 398 nonempty layer heights still match across four desktop exports. Xcode compilation and a signed iPad launch remain pending. The app produces no G-code.

## Gyroid placement and contour connections · 0.0.3

The model-centered grid, A1 wall overlap, contour joins and limited anchors reduced the cube’s total Gyroid length difference from about 22% to 0.05%. At Z = 10 mm, the 0.348 mm left wall clearance matches and the five sampled crossings agree within 0.001 mm after rounding. The [four-model comparison](validation/DESKTOP.md) still shows excess sparse fill on the pyramid (+14.11% in length). The mobile connector uses a bounded search and does not implement every desktop connection rule.

Local checks passed for 25 Swift tests, 154 reference points, synthetic contour and clearance tests, 200 analytical sections, both CTest cases, the arm64 iOS C interface compile and C++ address and undefined behavior sanitizers. The offline viewer controls passed on 200 layer views. The 398 nonempty layer heights still match desktop OrcaSlicer 2.5.4 on Linux. Xcode and signed device testing remain pending. No mobile G-code output.

## Desktop comparison and layer travel · 0.0.3

The [offline A1 comparison](validation/DESKTOP.md) matched the heights of all 398 nonempty layers across four models. It exposed differences in Gyroid placement and length, top walls and dense fill. The preview now uses the original exact chaining routine for small groups of reversible Gyroid lines. **Travel** displays straight links between paths on two-wall presets. It does not perform collision avoidance or generate G-code.

Local Release checks passed for 24 Swift tests, 200 analytical sections, 154 Gyroid points, both CTest cases, the arm64 iOS C interface compile and C++ address and undefined behavior sanitizers. The offline viewer controls were exercised on 200 layer views. The SwiftUI sources passed parsing only. Xcode compilation and a signed iPad launch remain pending.

## Solid shell preview · 0.0.3

The A1 0.4 mm Standard preview uses [Orca’s solid spacing adjustment](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/Fill/FillBase.cpp#L408-L424) with a mobile projection and clipping pass. It distinguishes bottom, top and internal solid lines. It reserves three bottom layers and at least five top layers with a 1 mm minimum. The mobile pass outputs open segments. Full desktop monotonic chaining and equivalence remain unverified.

Local checks passed for 21 Swift tests, both CTest cases, 154 Gyroid reference points, the C bridge sanitizers and 200 analytical section checks. The new cube fixture shows bottom on layers 1–3 and top on 96–100. Tests cover a through-hole, a step, short stacks, reduced layer heights and zero sparse density. Xcode and physical device checks remain pending.

## Gyroid preview · 2026-12-23

The mobile core uses the pinned analytic wave routines with lightweight vector types. It clips open lines to a conservative interior for A1 0.4 mm Standard at 0.20 mm. The UI starts at 15% and caps density at 40% for this preview. Holes, local shell exclusions, minimum area, invalid inputs, density and unchanged wall totals have regression coverage. All 154 reference points, 18 local release tests, two CTest cases, the C bridge sanitizers and the 100-layer pyramid check passed. The test pyramid contains sparse lines on layers 4 through 70. Solid fill, line connections, extrusion ordering and desktop path equivalence remain open.

## Classic inner walls · 2026-12-23

The geometry pass now shrinks and re-expands the previous wall as in [PerimeterGenerator.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/PerimeterGenerator.cpp#L1692-L1697). Half-clearance is rounded once to avoid a one-unit shift on the Clipper grid. At 0.20 mm Standard, the A1 second wall requires about 1.534 mm of section width with Precise wall enabled. Six boundary cases check first and later layers, both spacing modes, length and volume. All 16 release tests and the 100-layer analytical check passed locally.

## Gyroid reference · 2026-12-23

The [reference generator](validation/gyroid_reference.py) produced identical output with GCC and Clang using Eigen 5.0.1 and the pinned original functions. Five cases cover 15% and 30% density, with 154 sample points. See [reproduction instructions](engine/README.md#reproduce-the-gyroid-reference). The fixture is independent of the mobile implementation.

## Standalone engine · 2026-12-23

[Linux CI](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51304262644/job/158486817801) passed at ebfb70b1. The separate CMake archive now builds two whole Orca modules, repository Clipper2 and the existing mobile geometry pass. The local Linux Release build passed both CTest cases, 15 Swift tests and the 100-layer analytical check. A freestanding C caller compiled to a Mach-O arm64 object for iOS 17. This validates the C layout only. The app still uses SwiftPM.

[The previous device build](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51298835146/job/158468398109) could not acquire a hosted macOS runner. The iPhoneOS library build, app link and signed launch are pending.

## Small classic loops · 2026-12-23

The preview applies the [classic smaller-width rule](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/PerimeterGenerator.cpp#L1640-L1659) per island, including holes. The profile generator checks that all bundled presets select the classic generator with thin-wall detection disabled. At 0.20 mm layer height, an A1 0.42 mm outer line can shrink to about 0.37852 mm for small features. This is a geometry preview. A desktop export comparison remains open.

All 15 local release tests passed, including width and area cutoffs and an island nested in a hole. All 100 binary STL layers passed the analytical checks. The C bridge passed AddressSanitizer and UndefinedBehaviorSanitizer checks. On layer 98 the 0.50 mm square has a single wall measuring 0.48592 mm around its centerline.

[Independent Linux checks](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51298306752/job/158466636917) passed at 431f8ea5. The separate Xcode job now targets arm64 iPad hardware from an Intel macOS host. A successful Xcode build and signed launch are still required.

## Classic wall spacing · 2026-12-23

The preview follows [PerimeterGenerator.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/PerimeterGenerator.cpp#L1513-L1518) for the first gap. With the A1 0.20 mm Standard process, Precise wall and Inner/Outer give a 0.435 mm centerline gap on layer two. The other five combinations of sequence and toggle give 0.392079 mm. Further inner walls retain normal flow spacing. The preview does not plan print order.

All 13 Linux release tests passed, including spacing across 29 A1 presets. The 100-layer STL report and C bridge sanitizer checks passed. Layer 50 now estimates 73.96 mm of walls and 5.789 mm³ of wall material. [The previous macOS job](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51226882207) was cancelled. Device compilation remains unverified.

## Wall flow checkpoint

The preview and JSON report now include estimated closed wall length and volume in millimeters and cubic millimeters. The port uses the original Flow::mm3_per_mm from the pinned OrcaSlicer source. It excludes infill, support, travel and material changes. Tests cover a cavity and first-layer width changes. An independent square-section calculation checks the exported length and volume at all 100 pyramid layers.

Precise Z height now uses Orca's layer adjustment. The flow calculation follows the actual layer thickness. Tests cover 1.94 and 2.06 mm models and the short-stack fallback at 0.64 mm.

## Build check · 2026-12-23

[Run 51193931503](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51193931503) ended before checkout because GitHub could not allocate a macOS runner. Xcode compilation and physical device testing remain unverified.

On Linux, the project check verified all four app sources and the local SliceKit dependency. In temporary copies it rejected both an unlisted Swift file and a renamed package product. Swift syntax parsing, all 12 release tests, the 100-layer binary STL check and C bridge sanitizer checks passed.
