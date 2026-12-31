# iPad Orca offline build

This is the active native build path. The [Prepare screenshot](../docs/ui-preview.png) shows this client on an M1 iPad Pro. No prototype engine is linked here.

## Sources and local changes

- [bally199/OrcaPad](https://github.com/bally199/OrcaPad/tree/7e5e564a063a2d63226db25960a82c1b5247d181) at `7e5e564a063a2d63226db25960a82c1b5247d181` from `dev/orca-2.5.3`, derived from [iSteeb/OrcaPad](https://github.com/iSteeb/OrcaPad). Both development teams provided the technical foundation. The gitlink preserves their source and history.
- [OrcaSlicer 2.5.5](https://github.com/OrcaSlicer/OrcaSlicer/tree/3c88cf761ea11187b6b7fb48b2e0dd85ddf8a49a) at `3c88cf761ea11187b6b7fb48b2e0dd85ddf8a49a`. The sibling `desktop` submodule supplies the engine, dependencies, Bambu identifiers and system profiles. OrcaPad supplies bridge ABI 45. Its nested 2.5.4 checkout is unused.
- [offline.patch](offline.patch) records changes on 2026-12-26 and 2026-12-27. These cover iPad branding, credits, packaging, offline startup, Files, the Slice toolbar, warnings in Preview and the [device checklist](DeviceCheck.swift) in About. No engine, slicing options, scheduler or profile data are patched. Treat later upstream changes as separate reviews.
- [touch.patch](touch.patch) applies after the offline patch. Changes on 2026-12-26 and 2026-12-27 adapt the existing Metal gestures, transform panels, preset chooser and layer controls. [TransformEntry.swift](TransformEntry.swift) uses OrcaPad’s finite decimal parser for model edits. [CameraGesturePair.swift](CameraGesturePair.swift) limits simultaneous gestures to camera pan and zoom. [GcodeExport.swift](GcodeExport.swift) checks the slice before presenting Files.
- [profiles.patch](profiles.patch) and [PresetFiles.swift](PresetFiles.swift) add shared preset commands, Files access and slice invalidation for plate type and filament slot changes (2026-12-27).
- [pencil.patch](pencil.patch), [PencilInput.swift](PencilInput.swift) and [PencilBrush.swift](PencilBrush.swift) connect the existing paint and variable layer height tools to Pencil input (2026-12-27). The tool panel also uses the existing OrcaPad fill and triangle selection modes. The upstream checkout remains pinned.
- [stroke.patch](stroke.patch) adds an iPad Orca batch entry point to the staged ABI 45 bridge (2026-12-27). Its shared sphere painter uses the original TriangleSelector and native undo history. The device build packages the matching header and library. Both dependency checkouts keep their original tracked sources.
- [workflow.patch](workflow.patch) and [session.patch](session.patch) adapt the original client on 2026-12-27. They connect plate actions, preview requests, document identity and session recovery. Apply them last in the order used by [build.sh](build.sh).
- [measure.patch](measure.patch) and [thermal.patch](thermal.patch) follow the session patch (2026-12-28). They connect instance measurements to the original transform command, add read-only inspection of bed commands and forward desktop plate checks for local export.
- [package.patch](package.patch) follows the thermal patch (2026-12-28). The completed plate job retains the summary and thumbnail for the original OrcaSlicer 3MF writer. The bridge checks the embedded G-code against the reviewed source in bounded chunks.
- [bambu_ids.py](bambu_ids.py) stages the [original ID table](https://github.com/OrcaSlicer/OrcaSlicer/blob/3c88cf761ea11187b6b7fb48b2e0dd85ddf8a49a/resources/printers/bambu_filament_ids.json) from the pinned OrcaSlicer source. It follows [Plater.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/Plater.cpp#L20686-L20709) and [BBLPrinterAgent.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/Utils/BBLPrinterAgent.cpp#L226-L236) for Bambu sliced plate metadata. Unknown IDs and other vendors pass through unchanged. No agent or connection is needed.

## Prepare a clean checkout

Use a path without spaces. Run from the fork root at the exact commit shown in About after the plus sign. Fetching sources and dependencies needs internet access. Do not use a source ZIP that omits submodules.

```sh
git submodule update --init --depth 1 -- ipad/orcapad/upstream ipad/orcapad/desktop
bash ipad/orcapad/build.sh check
```

The check needs Bash, Git, tar and Python 3.10+ for build tooling. It verifies both gitlinks and clean tracked sources, stages the Swift package, applies the integration patches, and checks configuration, source paths, credits resources and sample profiles. It compares every staged profile JSON path and byte against the pinned engine tree. Only the POM catalog additions are allowed, with exact before and after digests. This checks packaging, not runtime inheritance. The check verifies ABI 45 on both sides of the bridge. On macOS it uses Xcode to parse the staged Swift sources for arm64 iOS 17 before the engine build. Linux runs the same syntax check when Swift 6's `swift-frontend` is on PATH. A parse does not type-check imports or link the app. Build tooling runs outside the app.

## Linux host contracts

Use Linux x86-64, a recent clang++ on PATH, Bash 4.3+, Boost, Eigen, CGAL 6, GMP, MPFR and OpenCASCADE development files including data exchange. See upstream BUILDING.md and Bridge/build-host-tests.sh for exact include paths. The original host script fetches additional dependencies and builds incrementally.

```sh
bash ipad/orcapad/build.sh host
ORCAPAD_HOST_SANITIZE=thread bash ipad/orcapad/build.sh host
```

Keep sanitizer logs separate from release timings. These are upstream engine contracts, independent of Apple linking and UI tests.

### Desktop regressions

The [engine stage](stage-engine.sh) exports Desktop 2.5.5 from the pinned commit. It includes the preset, raft, Arachne, M73, support and belt fixes listed below. The [geometry](geometry-fixes.patch), [output](output-fixes.patch) and [A1 acceleration](a1-acceleration.patch) changes still apply to disposable copies. The [profile stage](stage-profiles.sh) includes the Mini 1 correction directly from Desktop. The [settings stage](stage_settings.py) reads the changed extruder height, retraction limits and belt tooltip from PrintConfig.cpp and regenerates the Prepare layout from Tab.cpp. Both submodules stay clean. The following contributions and adaptations are covered by AGPL-3.0.

- [#17936 by colintrachte and Kris Austin](https://github.com/OrcaSlicer/OrcaSlicer/commit/ace809824fadcadf01fb5b440a3660b4d930f806) keeps invalid preset files and excludes partial loads. The 2.5.4 scan has a different commit loop.
- [#18279 by thereprocase and raistlin7447](https://github.com/OrcaSlicer/OrcaSlicer/commit/2d431a9606804cb17c07810ca33739a7c9acf27b) guards the first object layer above a raft.
- [#18555 by j2043](https://github.com/OrcaSlicer/OrcaSlicer/commit/47d7c500b669b5899b10a5339d8a50df0db8160f) supplies the Mini 1 end sequence included in Desktop 2.5.5.
- [#18675 by ZimengXiong](https://github.com/OrcaSlicer/OrcaSlicer/commit/07a536bc23763bc1cf8b17f714aa0ae3cb6399dc) keeps the orientation of even Arachne wall lines so neighboring holes stay clear.
- [#18530 by kisslorand](https://github.com/OrcaSlicer/OrcaSlicer/commit/c3dcbbfa9153b5770747e4c78291a113e12c2e76) filters exposed tops before distributing them to modifier regions. Pass the fill boundary only on multi-region layers and retain the global spiral mode guard. Single-region layers use the original desktop closing operation. This pin has no per-range spiral mode.
- [#18621 by RF47 and andrewleek](https://github.com/OrcaSlicer/OrcaSlicer/commit/8d1f7b8ea95c3294a77e7827cdf95d067dcf0cd8) considers anchors under the walls of the same island before adding overhang perimeters.
- [#18658 by raistlin7447](https://github.com/OrcaSlicer/OrcaSlicer/commit/dce2cf81535b929d789e766c23a4addd155af958) honors disabled M73 for fractional countdowns before pauses.
- [#18599 by valerii-bokhan](https://github.com/OrcaSlicer/OrcaSlicer/commit/15cba7c8e49d787b4c0f152519bd4d74741161b0) uses the outgoing segment's support for fan changes and excludes the final point from arc splitting.
- [#18593 by ianalexis](https://github.com/OrcaSlicer/OrcaSlicer/commit/510c646234ca5705c13d3edae25a9eca82a0d21a) staggers starts according to wall order and direction. The iPad adaptation keeps the history local to each perimeter pass, skips deferred walls during lookahead and uses the [desktop outer wall predicate](https://github.com/OrcaSlicer/OrcaSlicer/blob/510c646234ca5705c13d3edae25a9eca82a0d21a/src/libslic3r/ExtrusionEntity.hpp#L569).
- [#18618 by valerii-bokhan](https://github.com/OrcaSlicer/OrcaSlicer/commit/ee475e20f304b3e564055f381556124cd6728708) regenerates wall-dependent supports and travel lift overhangs in reused prints. [SupportChecks.cpp](tests/SupportChecks.cpp) adapts the upstream tests and also exercises the bridge with a freshly imported STL, edited wall count and a file blocking the desktop log path.
- [#18556 by aiden0rchad](https://github.com/OrcaSlicer/OrcaSlicer/commit/a20ecef6567a87dbeff143cbc460660e27ece739) adds separate 100% overhang speed in newer desktop code. The pinned engine removes this setting during legacy conversion. Desktop import marks profiles with explicit process or filament overrides as skipped. Skip dependent profiles in that package to import independent ones. Keep the source for use with a compatible engine. Standalone preset JSON reports the same limitation. Zero and unset entries retain the pinned defaults.
- [#18752 by ianalexis](https://github.com/OrcaSlicer/OrcaSlicer/commit/bc5e6a34875e5db9d1cdcadb273df85731326eb9) adds [Generic POM @System](pom.patch) and its non-selectable POM base to the bundled Orca Filament Library. The pinned library version is unchanged. Find it under **Filament → System** by searching for POM. A catalog match does not establish printer or material suitability. Check manufacturer requirements before using any generic preset.
- [#18602 by raistlin7447](https://github.com/OrcaSlicer/OrcaSlicer/commit/66d8fa2c51666c450dedd47b4f5ba9d31ee7f9b7) applies the belt transform in plate coordinates for both XY and layer Z. [BeltChecks.cpp](tests/BeltChecks.cpp) uses the bundled IdeaFormer IR3 V2 and compares the first and fourth plates through the bridge. The desktop invalidation of a reused Print on plate moves is unnecessary because the bridge creates a new Print per plate slice.
- [#17435 by HanifKoh](https://github.com/OrcaSlicer/OrcaSlicer/commit/ac2526893f68670b21a3017d86219627cf7d680f) opens the travel edge in the export check only for infinite belts. An invalid axis mapping keeps all limits. The stock IR3 V2 maps belt travel to G-code Z, so its XY check stays closed. [BeltLimitChecks.cpp](tests/BeltLimitChecks.cpp) exercises ten edge selections and twelve strip exports with XY travel, reversals, finite beds and lateral violations.
- [Plate assignment](plate-rows.patch) keeps locked pins first. When an oversized part overlaps multiple plates, the bridge prefers the one containing its bounding-box center. Ordinary models and gaps retain the first intersection. [PlateRowChecks.cpp](tests/PlateRowChecks.cpp) uses the IR3 V2 bed dimensions without slicing a three-meter part.

[GeometryChecks.cpp](tests/GeometryChecks.cpp) adapts the upstream regression fixtures to the cached Linux host engine. Use the same compiler and libraries as the host contracts. The geometry check links five staged translation units first. The desktop, support and output checks also link the three G-code units and BeltTransform.cpp. [OutputChecks.cpp](tests/OutputChecks.cpp) exercises the processor, cooling and seam regressions with local exports. The A1 control reports the known critical warning separately and rejects unexpected critical warnings. It does not authorize printing or change the app export policy.

```bash
work=$(mktemp -d)
bash ipad/orcapad/link-host.sh "$work/geometry" --geometry
"$work/geometry"
bash ipad/orcapad/link-host.sh "$work/fixes" --desktop-fixes
bash ipad/orcapad/tests/desktop-fixes.sh "$work/fixes"
bash ipad/orcapad/link-host.sh "$work/output" --output
bash ipad/orcapad/tests/output.sh "$work/output"
bash ipad/orcapad/link-host.sh "$work/support" --support
bash ipad/orcapad/tests/output.sh "$work/support"
bash ipad/orcapad/link-host.sh "$work/belt" --belt
bash ipad/orcapad/tests/output.sh "$work/belt"
bash ipad/orcapad/link-host.sh "$work/limits" --belt-limits
mkdir "$work/strips"
"$work/limits" "$work/strips"
bash ipad/orcapad/link-host.sh "$work/library" --filament-library
bash ipad/orcapad/tests/filament-library.sh "$work/library"
bash ipad/orcapad/link-host.sh "$work/overhang" --overhang-import
bash ipad/orcapad/tests/filament-library.sh "$work/overhang"
bash ipad/orcapad/link-host.sh "$work/rows" --plate-rows
"$work/rows"
bash ipad/orcapad/link-host.sh "$work/project" --editable-project
bash ipad/orcapad/tests/filament-library.sh "$work/project"
```

### Editable 3MF interchange

After linking the project check above, run `bash ipad/orcapad/tests/project-interchange.sh "$work/project" /path/to/orca-slicer` on Linux with a trusted offline OrcaSlicer 2.5.5 CLI or wrapper. The harness uses temporary profile directories. It asks the desktop writer to re-save both the original two-plate project and the bridge edit without arranging or orienting the models. The host checks both files against fresh engine state, including placement, volume bounds and painted triangles. This does not test the desktop GUI or an iPad installation.

### Pencil stroke regression

With the existing Linux host archive and dependencies available, run the focused check below. Use the same compiler and library paths as the host contracts. The helper links a temporary copy of the patched bridge against the cached engine. It does not rebuild the engine or change the upstream archive.

```sh
work=$(mktemp -d)
bash ipad/orcapad/link-host.sh "$work/paint-test" --stroke
"$work/paint-test"
```

[PaintStrokeChecks.cpp](tests/PaintStrokeChecks.cpp) uses an in-memory cube to check history counts, rejected and empty edits, layer isolation, erasing, the 128-point limit and triangle coordinates against the single-point API. The fill cases cover a two-triangle top face, a single facet, a boundary between filament colors, erasing and undo/redo. These checks cover Linux bridge behavior only.

## Nightly simulator evidence

On a scheduled build with relevant changes, the independent macOS arm64 job builds only the simulator slice of the patched client. It uses the pinned OrcaPad simulator workflow and UI tests adapted for offline use. Only the staged test target changes. The job never starts a print service. Pushes and pull requests skip the simulator. To capture separately after an archive succeeds, run **iPad Orca** on **main** with **screenshots_only** enabled. This runs the Linux checks and Simulator without repeating the device build. Manual runs default to the device archive. For a manual capture, **simulator_host** also offers macOS 15 if macOS 26 has no available Apple silicon runner. Nightly captures stay on macOS 26.

Open the **Offline iPad Simulator screenshots** job summary for the capture outcome and artifact link. The artifact name includes the commit and run attempt. The PNGs, simulator model and runtime, Xcode, Metal device, observed layer change and image inventory are retained for 14 days. Partial uploads can contain just diagnostics. Verify the inventory and inspect the UI before drawing conclusions. An unavailable ARM runner, missing runtime, Metal failure or UI test failure does not gate the device archive. Simulator evidence cannot establish 0.0.9.

### Check printer changes without slicing

On Linux with the cached host archive and link dependencies, run [PresetCompatibilityChecks.cpp](tests/PresetCompatibilityChecks.cpp) against the pinned profile data. This exercises the bridge independently of the Swift UI. Use a fresh temporary data folder for the vendor caches.

```bash
work=$(mktemp -d)
res="$PWD/ipad/orcapad/desktop/resources"
bash ipad/orcapad/link-host.sh "$work/selection" --presets
mkdir -p "$work/data/system" "$work/data/user/default"
ln -s "$res"/profiles/{BBL,Prusa,OrcaFilamentLibrary}{,.json} "$work/data/system/"
"$work/selection" "$res" "$work/data"
```

The check selects the saved A1 combination, switches to a Prusa MK4 and returns to the A1. At each step it requires the corresponding PLA and 0.20 mm Standard profiles to be compatible and the other printer’s pair to be incompatible.

The following checks reuse the same cache and resources for saved settings and grid placement.

```bash
bash ipad/orcapad/link-host.sh "$work/recipe" --recipe
"$work/recipe" "$res" "$work/data"
bash ipad/orcapad/link-host.sh "$work/grid" --grid
"$work/grid" "$res" "$work/data"
```

### Check model edits without slicing

Use **Grid copies…** from the canvas context menu or Objects. Choose rows, columns, gaps and directions, or center the grid on the current plate. The original counts as one cell. Check up to 100 positions, including a rotated part, a locked plate and another part in the way. Clearance checks use bounding boxes. Allow additional room for brims, supports and printhead travel.

Using the same `work` data folder and `res` directory as the printer check, link [ModelEditChecks.cpp](tests/ModelEditChecks.cpp) with the staged bridge and existing Linux host archive.

```bash
bash ipad/orcapad/link-host.sh "$work/edits" --edits
"$work/edits" "$res" "$work/data"
```

The test uses the A1 reference presets and an in-memory 20 mm cube. It checks a 2 mm band at half height, uniform reset, complete undo and redo of the edited profile, a two-axis offset and 125% uniform scaling. The staged [bridge patch](stroke.patch) captures the previous profile before writing computed, manual and reset values. The slicing algorithms are unchanged.

### Check a sliced plate archive

Use the same cached Linux engine archive, compiler paths and resources as the printer check. The helper links the patched bridge and [plate package test](tests/PlatePackageChecks.cpp) with the existing engine. This small offline fixture generates diagnostic files in the new temporary directory. Do not send them to a printer.

```sh
work=$(mktemp -d)
res="$PWD/ipad/orcapad/desktop/resources"
mkdir -p "$work/data/system" "$work/data/user/default"
ln -s "$res"/profiles/{BBL,Prusa,OrcaFilamentLibrary}{,.json} "$work/data/system/"
bash ipad/orcapad/link-host.sh "$work/package" --package
"$work/package" "$res" "$work/data" "$work" "$PWD/ipad/Cube.stl"
```

The check rotates and moves the repository STL on plate 2. A taller object remains on plate 1. It applies the A1 reference settings, slices once, rejects a wrong plate and byte count, then reads the archive through the original importer and the iPad reader. Both must recover the same bytes. The preview must contain 100 navigable layers with plate-relative extrusion coordinates. Omit the STL argument in a fresh directory for the original 8 mm shape test.

For a trusted single-plate fixture generated locally by desktop 2.5.4, use the same linked test in read-only comparison mode. Supply the original standalone G-code, a new output directory and the expected layer count. This example uses the reference Pyramid. It checks both the original importer and the iPad archive reader against the original bytes, then checks the preview index. Never use untrusted archives for this engine test.

```bash
"$work/package" --read-plate "$res" "$work/Pyramid.gcode.3mf" "$work/plate_1.gcode" "$work/readback" 98
```

See the [desktop archive results](HOST_RESULTS.md#sliced-plate-readback) for the distinction between the CLI model inspector and the sliced plate importer.

## Local Simulator and engine reuse

On Apple silicon, `bash ipad/orcapad/build.sh simulator` generates an interactive Simulator project using the same offline client. Choose an iPad Simulator in Xcode. Use `project` for hardware. Both print a fresh local stage. For Swift-only changes, set `IPAD_ORCA_REUSE_STAGE` for one command to the absolute path of a previously built, trusted local stage for the same destination. A source, header, toolchain, slice or framework mismatch stops reuse. Omit the variable to build a new slice. CI never uses this option.

## Generate the signing project

Use a Mac with full Xcode selected, the iOS SDK, Homebrew Bash 4.3+, GMP, MPFR, CMake, Ninja and XcodeGen on PATH (upstream sideload.yml pins 2.46.0). Use a clean checkout for the first build. Keep the upstream Bridge caches for subsequent builds with the same toolchain.

After initializing both submodules in [Prepare a clean checkout](#prepare-a-clean-checkout), run this preflight from the fork root. Replace the example identifier with your own unique reverse DNS name. Keep it in the same terminal for project generation.

```sh
export BUNDLE_ID=org.example.myipad.iPadOrca
bash ipad/orcapad/build.sh doctor
```

The preflight reads the pins, engine version, licenses, tracked changes, bundle ID, Homebrew Bash, GMP and MPFR headers, Python, Xcode selection, iOS SDK, compiler paths and build tool availability. It prints the planned app version, build and source reference. It stops before staging, dependency downloads, compilation or signing. A pass leaves provisioning, dependency compatibility and the device untested.

- If the SDK is missing, open full Xcode, finish first launch, install iOS platform support and select that Xcode under **Settings → Locations → Command Line Tools**.
- Install missing tools with Homebrew as needed, for example `brew install bash gmp mpfr cmake ninja xcodegen`. If using custom header paths, export `ORCAPAD_GMP_H` and `ORCAPAD_MPFR_H` as absolute paths to the respective files.

When ready for the full engine build, run the following in the same terminal.

```sh
bash ipad/orcapad/build.sh project
```

This builds the device XCFramework, records the source commit and generates the Xcode project. It skips the unsigned archive and IPA packaging. Open the printed project path and follow [Signing and device checks](#signing-and-device-checks). Each invocation creates a new staging directory. Keep that directory intact while using Xcode.

The version and build number come from `build.sh` for both modes. To use your own bundle identifier, set `BUNDLE_ID` before running the command. The generated app and UI test targets share that identifier prefix. Xcode handles development signing locally.

## Unsigned device archive

Sign in to GitHub and open [iPad Orca Actions](https://github.com/michl4488/OrcaSlicer-iPad/actions/workflows/ipad.yml). Choose a run on `main` with a successful **Unsigned iPad build** and look under **Artifacts** for `ipad-unsigned-<commit>-<attempt>`. The updated workflow retains the IPA and `SHA256SUMS` for 14 days. Earlier runs and simulator-only jobs have no IPA download.

Extract the ZIP and run `shasum -a 256 -c SHA256SUMS` in the extracted folder. The experimental IPA requires signing before installation. To run from source with a Personal Team, [generate the project](#generate-the-signing-project) and follow the [device instructions](#signing-and-device-checks).

For the same project plus a Release archive, use this command instead.

```sh
bash ipad/orcapad/build.sh device
```

This reuses Bridge/build-xcframework.sh for the device slice and Distribution/build-sideload.sh for the Release archive. Do not use the upstream checkout's prebuilt framework. Its packaged header specifies ABI 42. The wrapper builds a new archive and checks its packaged header against the pinned source, the arm64 slice and the oneTBB dispatcher member before linking. The package checks inspect the executable, iPad family, name, version, minimum OS, source reference and resources. No CI runner, secrets, signing or workflow dispatch are required.

The script prints the Xcode project path. The unsigned IPA goes under `ipad/.build/orcapad/client.*/output/`. The project and intermediate files stay in the same staging directory. The submodule sources remain intact. The archive checks use the same project settings that Xcode uses for a local run.

## Release comparison

Use Python 3.10+ and a clean checkout. The four original fixtures come from ipad/validation/desktop_compare.py. The fifth is a 60 mm tall fluted solid with 500,000 triangles. The fixture reader expands only the pinned BBL test inputs for the desktop CLI, including all five machine G-code templates. In the app and host client, OrcaPad's native preset engine resolves its own catalog. Both paths request one filament, Textured PEI, 15% Gyroid, no support and no prime tower. No printer or AMS is involved.

```sh
python3 -B ipad/orcapad/test_benchmark.py
python3 -B ipad/orcapad/benchmark.py --prepare-only --output ipad/.build/fixtures
```

Use a new output directory per invocation. Prepare-only produces STL files, CLI settings and a SHA-256 manifest. Share the same files for physical device tests. A desktop run requires a trusted local Release CLI built from the approved original OrcaSlicer source. Record its build flags and revision separately. The runner records the binary hash and checks the exported version. It cannot infer build flags from that version.

```sh
# Linux x86-64, after the host contracts above have passed
python3 -B ipad/orcapad/benchmark.py --diagnose --device "Linux host hardware" --repeat 3 --output ipad/.build/host
# Original desktop CLI, separately on the reference Mac
python3 -B ipad/orcapad/benchmark.py --diagnose --desktop "$ORCA_CLI" --device "MacBook Air M1 8 GB" --repeat 3 --output ipad/.build/mac
# After collecting both reports locally
python3 -B ipad/orcapad/benchmark.py --compare ipad/.build/host/results.jsonl ipad/.build/mac/results.jsonl
```

For a first smoke run add `--model Cube --repeat 1`. The host driver reuses the upstream Release archive and linker libraries. It alternates a one-slot task arena and oneTBB limit of one with the unmodified scheduler default in separate processes. Both controls are required because the original engine initializes thread locales with a barrier sized to the current arena. Each run starts with a separate empty vendor cache. The serial limit applies to TBB only. Actual process CPU time divided by wall time measures average occupied CPU cores, independent of the configured ceiling. It does not distinguish P and E cores.

Compare process launch through exit, including import and G-code export. Host-only phases isolate setup, import and the slice/export call. The two synchronous bridge markers surrounding `Print::process()` split that call into `apply_validate_s`, `print_process_s` and `export_finalize_s`. The harness checks their sum and reports process CPU seconds per wall second for the middle interval when available. The final interval includes export, reporting and cleanup. Desktop includes CLI startup and arrangement. The host then loads the exported file through ABI 45 and checks preview segment coverage in a separate, untimed process. Keep logs, JSONL, generated files and input manifests together. A failed parse, critical bridge warning or missing archive stops the default run. The examples use `--diagnose` to finish collecting metrics after a critical host warning or a temperature flag. The harness exits 3 if either occurs. Host logs preserve the actual bridge warnings. Affected host files and all desktop comparison files stay quarantined as `.gcode.blocked`.

For the single-filament A1 fixture, the harness records the highest M140 or M190 S value and the exported vitrification threshold. It requests review at the lower of the declared threshold and 45 °C for the pinned PLA Basic fixture, independently of CLI exit status. This check covers the pinned template's command format only. It does not claim that the desktop UI displayed a warning. Record that observation separately. The comparison also fails on any such row. Do not use diagnostic files for printing. Compare only complete matching runs. The comparison flags differences in inputs, exported configuration, layer heights, filament and ordered motion and command streams. Differences require inspection and do not by themselves establish a geometry defect. Matching streams do not certify print quality.

This runner produces Linux host and original desktop measurements only. Device instrumentation, thermal and memory-pressure checks, sanitizer triage and physical validation remain separate. Keep all generated G-code offline.

## Signing and device checks

### Install with a free Personal Team

1. On the Mac, sign in with your Apple Account in **Xcode → Settings → Accounts**. A free Personal Team supports testing on your own device. Xcode needs network access for provisioning. Keep account details, certificates and signing profiles out of Git.
2. Connect the unlocked iPad to the Mac, trust the computer and let Xcode finish pairing in **Window → Devices and Simulators**. On the iPad, enable **Settings → Privacy & Security → Developer Mode**, restart and confirm when prompted.
3. Open the generated `Distribution/OrcaPad.xcodeproj` at the path printed by [project mode](#generate-the-signing-project). The separate `iPadOrca.xcodeproj` is the old prototype. In the generated **OrcaPadApp** target, select **Signing & Capabilities → Automatically manage signing** and your **Personal Team**.
4. Choose the **OrcaPadApp** scheme and the physical iPad as the run destination. Select **Product → Run**. If iPadOS requests developer trust, verify your own account in **Settings → General → VPN & Device Management**. Stop the Xcode session and open **iPad Orca** again from the Home Screen.
5. Keep the same team and bundle ID for subsequent installs. Free provisioning typically expires after seven days. Use **Run** again to renew. For source changes, commit the integration edits and regenerate the project to refresh its source reference.

If registration fails, check the team and use a unique bundle ID in the app target. Keep the same `BUNDLE_ID` for future project generation. If the device is unavailable, check pairing, Developer Mode and Xcode support for its iPadOS version. Record the first error and the Xcode and iPadOS versions without credentials or device identifiers.

### Record a device test

For a current single-plate slice, change the upper layer in Preview. Enable **Travel** and inspect the non-extruding paths. Open **Summary** and check the whole preview's travel distance, filament length and mass. Travel adds the 3D lengths of travel segments, excluding wipes and extrusion. Filament comes from the engine's per-tool usage. Missing density on a used tool makes the total mass unavailable. Build 11 adds these values and two manual checks to **Device check**. On build 10 record the visible values separately. After each save, select **Verify saved file…** and choose the matching copy in Files. **Preview verified copy** opens the identical private snapshot. The workflow and device checklist track plain and archived files separately for this job. Successful readback and navigation only enable the relevant manual observations. They never record a pass automatically.

After provisioning, test offline. Keep printer connections and print jobs disabled. After the model check, open **File → About iPad Orca → Device check**. Mark only what you observed. A GPU name and the scene triangle count alone cannot establish that rendering worked. Simulator sessions cannot record physical passes.

Use **Copy report** before leaving the screen or changing the scene. Paste into a local note within ten minutes and add the iPad model, test fixture and any failure steps manually. The form lists memory, active logical CPUs, thermal state and Low Power Mode as session context. These values do not measure slicing performance. A current slice adds the engine's byte count, estimated print time, warning totals and export eligibility. Record Pencil, pointer, keyboard, offline slicing, layer navigation and Files checks separately. Leave untested accessories blank. Filtering observations never trims the copied report. Reset clears all observations after confirmation. A new scene, settings revision, slice or change to export eligibility also resets the checklist, as does leaving the view. The copy stays on the local clipboard until it expires or is replaced. The app sends no report and changes no version.

Run all four steps on a physical iPad for **0.0.9**. Steps 2–4 repeat the earlier functional checks on hardware.

1. Copy [Cube.stl](../Cube.stl) to Files. Confirm installation, launch the signed app from the iPad, choose **Import model** on Home and open the STL. Check that the 20 mm cube appears on the plate and responds to rotation and zoom in the Metal viewer. Record each result separately.
2. **0.0.6** — Use the [A1 settings](../ROADMAP.md#reference-setup-for-010) and tap **Slice plate**. Check the automatic switch to Preview and browse the first, middle and last layers. Open the warnings, compare with [host diagnostics](HOST_RESULTS.md), then dismiss the sheet. Confirm that re-slicing refreshes the preview and that opening an unrelated G-code file clears the previous slice warnings. Test cancellation separately.
3. **0.0.7** — Check 3MF import and select compatible printer, filament and process combinations from at least two manufacturers. Record the applied nozzle, bed, inherited settings and selected names after reloading.
4. **0.0.8** — Follow the [offline export checks](#offline-export-checks) with touch and Pencil. An unsigned archive alone does not demonstrate installation.

## Plate workflow

Open **File → Plate workflow…** or press **Shift-Command-R**. Import an STL and reopen the workflow. Compare printable and excluded instances with **Objects**. An instance outside every plate must not count toward the active plate. Choose the active plate, review the printer, process, filament slots and plate type, then use **Slice plate**.

After slicing, open a different G-code file in Preview. Switching tabs should keep that file. **Show sliced layers** in the workflow should restore the current local job. Blocking errors must remain visible and prevent export. Check the [timelapse review](#review-traditional-timelapse) separately. Use **Export G-code…** only for an eligible single plate. Replacing the project or changing a setting should mark the old preview stale, even if the new project has the same revision number.

Use **File → Save project…** with a name such as `Cabinet.v2`. Check that Files shows `Cabinet.v2.3mf` in Projects. Save again with **Save a Copy** and verify that both files open independently. Cancel **Replace…** once, then confirm replacement of the intended file. Opening a different project or starting a new one should clear the old Share target. Compare both saved projects in desktop OrcaSlicer before relying on interchange.

With interval autosave enabled, change only a process setting and verify that the next idle interval updates the backup. A failed write must leave the previous snapshot available. If startup cannot open a snapshot, use **Session recovery** in the workflow to save a copy under **On My iPad** for inspection. Recovery copies may be incomplete and are kept in private app storage.

## Set up profile lists

In Prepare, open the printer menu and choose **Setup wizard**. Check the system printers and filaments to list. **Checked only** reviews the current selection. Clear the selection in either category to make all its system presets available again. User and project profiles stay available. Only **Apply** saves these choices.

The printer checklist controls visibility. To change the active printer, use the printer selector in Prepare. In Setup, **Add compatible filaments** uses the engine flags for that active configuration across all vendors, including profiles outside the current search. This adds to the checked set and leaves earlier checks intact.

On the iPad, restore the A1 combination, select a Prusa MK4, then return to the A1. Check both filament and process lists after each change. Test the wizard with just one category checked and verify that **Cancel** preserves the previous lists.

### Find a preset

The printer, filament and process lists accept multiple search terms in any order. Each term can match the vendor or the profile name. Try `Prusa 0,4mm MK4` or `standard A1 0.20`. Both decimal separators work for numeric search terms. The search uses profile labels. The engine determines compatibility.

Use quotes for an ordered phrase and a leading minus to exclude a word or phrase. Try `"Bambu Lab A1" -mini 0,40mm`. An explicit mm suffix matches a complete numeric size in the label, including `0.4 nozzle`, `HF0.4` and dual-size labels. It does not verify installed hardware.

Use **All presets** to filter by favorites, recent selections or origin. Combine that filter with **All vendors** to narrow results to one manufacturer. The count reflects the current filters. **Reset filters** clears the search, scope and vendor, and restores the default compatibility filter. A star changes only the favorite status.

**Recently used** keeps up to eight confirmed system or user selections per preset kind on this device. The list includes choices for additional filament slots. It excludes project and external presets, canceled switches and temporary selections made by the comparison tool. Installation, compatibility, search and vendor filters still apply. In **Recently used**, swipe left and choose **Remove from recent** to forget one entry. To forget a category, open the list menu and choose **Clear recent list** to clear just that kind. This leaves favorites and the active configuration intact.

On the iPad, edit the active preset and tap its selected row again. The edit should remain. Cancel a switch to another preset, then complete a switch and inspect **Recently used**. Change printer, check hidden incompatible entries, compare profiles and restart. Confirm the order, favorite stars and current selection.

### Compare installed profiles

Open **Resolved configuration** in Prepare or Preset sets. Choose **Use as comparison reference**, switch to another printer or set, then reopen the panel and select **Compare**. Filter by option name or either value. Turn off **Differences only** to include matching settings. The reference stays in memory until cleared or the session ends. The list includes inherited print settings and excludes connection details and macros.

The app checks stored combinations against engine compatibility on startup, folder changes and set selection. Missing or incompatible profiles cannot replace the active set during selection. The host recipe test verifies A1 and MK4 profile names, build volume, temperatures, plate type and process settings after loading fresh bundles.

## Offline preset files

### Desktop packages

Use **File → Import → Import desktop presets…** for one or more exported user profiles. Choose JSON, ZIP, `.orca_printer` or `.orca_filament` in Files. File coordination reads the selected snapshots, including provider-backed URLs. Allow up to 32 files, 16 MiB per archive, 2 MiB per profile, 128 profiles and a 32 MiB batch budget. The importer reads JSON in memory without unpacking arbitrary files. For printer packages, check the **Bed texture** (PNG or SVG) and **Bed model** (STL) entries before importing. The manifest must associate files with a listed printer. Files follow renames and skipped profiles publish nothing. Loose desktop paths are ignored. Save or replace the printer and its embedded assets together. Identical files are shared after a byte comparison. The review retains up to 32 MiB of bed files, with 16 MiB per file, 2 MiB per SVG, 32 megapixels per PNG and 300,000 triangles per STL.

Select the printer to see its bed in Prepare and Preview. **Bed Shape** can replace or remove either file. A new pick keeps other printers' same-named files intact. Artwork is a display layer only. It never becomes a scene object or changes the printable area. If a custom STL extends above the bed surface, the viewer lowers the entire model without rescaling it so it cannot hide the first layer. SVG display uses the original [NanoSVG rasterizer](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/deps_src/nanosvg/nanosvgrast.h) by Mikko Mononen under the zlib license.

After a printer change, check the new texture orientation and alignment against the grid even if the two print volumes match. Look below the bed, toggle grid lines and inspect the first layer in Preview.

Review the profile type, source file, parent and declared printer restrictions. Name conflicts start at **Skip**. Use **Rename** to keep both or explicitly **Replace** an inactive local user profile. Active, system and dependent parent profiles cannot be replaced. Save edits first. **Review** checks duplicate targets and dependencies. **Import** runs OrcaSlicer's `PresetBundle::import_json_presets` on staged copies before publishing user presets to the default offline folder. The app keeps the current selection. Reselect the imported profiles and use [Compare installed profiles](#compare-installed-profiles) to check inherited values before slicing.

To share a saved local user printer, use **File → Export → Export printer package…**. Review the compatible saved user filament and process profiles. All are selected initially. Toggle individual profiles or deselect an entire category. Include any user parent of a selected filament or process. Save pending edits first. The package holds up to 128 profiles including the printer. System profiles stay on the receiving installation. Make sure the required parents are installed there. Check custom G-code before sharing.

Choose **Export**, then **Share printer package**. Files → Exports contains a unique folder with `Printer.orca_printer`. Custom bed artwork is optional. If the printer uses it, both the original files and their desktop manifest mappings are included. Missing or unsupported artwork prevents export. For import, choose **Import desktop presets…**, review all three profile types, resolve conflicts and confirm. When importing multiple packages, each file has a number. Renaming a bundled preset updates matching inheritance, compatibility and default references within that file first. The active selection stays unchanged.

For a focused Linux check, reuse the cached engine and the resource path from [Check printer changes](#check-printer-changes-without-slicing). Use a fresh test directory without real user profiles.

```bash
work=$(mktemp -d)
res="$PWD/ipad/orcapad/desktop/resources"
mkdir -p "$work/data/system" "$work/data/user/default"
ln -s "$res"/profiles/{BBL,Prusa,OrcaFilamentLibrary}{,.json} "$work/data/system/"
bash ipad/orcapad/link-host.sh "$work/import" --desktop-profiles
"$work/import" "$res" "$work/data"
```

The host test uses engine-written process presets and generated desktop-format archives. Verify separate exports from desktop OrcaSlicer 2.5.5 on iPad. Include an iCloud-only file, cancel before confirmation, test a name conflict, restart and compare both manufacturers. The test does not cover interruption by a process crash during file publication.

### Saved sets and individual files

Under **File → Import → Preset sets…**, save the three installed profiles for one filament slot. Enable **Include plate, infill, supports and prime tower** to capture plate type, sparse infill density and pattern, and the two switches. Other edits must be saved or discarded first. Old sets still use the printer’s remembered plate. Verify that an unsupported plate or incompatible profile leaves the active set intact. After applying a set, check the working process and plate before slicing.

Use **File → Import** or **Presets and configs** in Prepare. Save edited settings before importing. The app asks before replacing unsaved settings with a standalone preset or INI.

- For a single profile, choose **Import preset…** and select its JSON file. Use **Import INI…** for legacy configurations.
- For a vendor bundle, choose **Import config bundle folder…**. Select the parent folder containing both `Vendor.json` and `Vendor/` with its original subfolders. For example, select `system` for `system/Prusa.json` and `system/Prusa/`. Search for a vendor if several pairs are present. Review the counts and search entries by name or path. Filters only narrow the preview. Restore unavailable files before using **Import vendor**. The app checks relative paths, file availability and index changes again before import. It does not compare the contents of individual profile files. The original engine reads the bundle and resolves its profiles.
- Save imported session presets as user presets to keep them. **File → Export → Export current presets…** writes to the app's Exports folder, even with an empty plate. Use the share action to copy the result elsewhere.

Run `python3 -B ipad/orcapad/test_benchmark.py -k preset_files -v` with Swift 6 to check folder discovery. On iPad, test with the sidebar collapsed, cancel a replacement and verify that edits survive. Import a trusted bundle outside the app container, then save, reopen and check the inherited settings. After slicing, change the plate type or a filament slot. Confirm that G-code export stays disabled until a fresh successful slice passes all warning checks.

## Navigate the preview

Tap the plate report beside the archive name to inspect estimated time, weight, filament usage, bounds and warning codes. A comparison reference has its own report. Missing, damaged or ambiguous reports are marked unavailable. These details come from the file and cannot authorize an export.

Open plain G-code or a **.gcode.3mf** from Files or **Preview → Open**. For a multi-plate archive, select a plate, switch plates from the file bar, then tap **Last slice**. Check that the project and profiles are unchanged. The reader limits archives to 2 GiB and each toolpath to 512 MiB. It verifies the extracted plate CRC and checks the MD5 sidecar when present. These integrity checks do not establish print safety.

In Preview, tap **Layer** or press **Command-L**. Choose **First**, **Middle** or **Last** on the current plate, or enter a one-based layer number in the displayed range. For a combined slice, use **Plates** to switch plates. Layer numbers follow the combined slider. After selecting a plate, both slider handles, keyboard arrows and VoiceOver steps stay on that plate. Choose **Plates → All plates** to restore the full slider.

Under **Visible range**, enter **From layer** and **Through layer** using the displayed plate limits, then tap **Show range**. Both endpoints are included. Equal numbers show one layer. **Show whole plate** selects the current plate from its first layer through the last move. Both commands leave one-layer mode. A reversed or out-of-plate interval cannot be applied.

Select **Height (mm)** to find the nearest actual print Z. Enter a dot or comma decimal and check the suggested layer before tapping **Go**. The search compares heights to 0.001 mm and chooses the first occurrence on a tie, including sequential prints where Z restarts. It rejects heights outside the displayed precision of the plate’s range. Enable **Last match** for the last equally close layer. **Relative layers** accepts signed offsets. **Elapsed minutes** and **Estimated time (%)** locate the first layer reaching that estimated time on this plate, using the engine’s layer durations. No time jump is available without timing data.

Use **Use visible layers** or center a fixed number of layers on the current layer. Previous and Next group shift the draft by its width, overlapping at the plate edges to preserve the count. **Inspect range** totals full layers and moves regardless of visibility filters, adds estimated time and offers jumps to the slowest and busiest layers. Editing the endpoints clears those results. **Show range** applies the draft.

Opening the panel stops playback. A jump uses the existing layer controls and respects one-layer mode.

On the iPad, test the shortcuts on a cube, a variable-height slice and two plates with overlapping Z values. On the second plate, step five layers across each boundary with Shift and the arrow keys. Drag both handles to the ends, switch plates while in one-layer mode and return to the full stack. Confirm that invalid input and Cancel leave the visible layers unchanged. Re-slice and check that the previous input disappears.

Choose **Playback → Layers on plate** to play the active plate from the current layer. At the end, Play returns to the opposite edge. Use **One layer mode** for individual cross-sections or turn it off to build the stack from the plate. Switch back to **Moves in layer** for the move range controls.

Open **Playback** to choose 0.5×, 1× or 2×, reverse direction or show every move. Speeds control the visual update rate. They do not simulate printer timing. Use **Set start here** and **Set end here** at two positions on one layer. The toolbar now shows **Range**. Press Space to play or pause and Command-Left or Command-Right to seek either boundary. **Use whole layer**, switching layers or restoring a bookmark clears the playback range.

Tap the **moves** counter or press **Command-J** to inspect the top visible layer. **Start** sets the draft position to zero, before its first move. **End** selects its final segment. Enter a move number or choose a move type, then tap **Previous** or **Next**. For **Extrusion**, narrow the search to a line type such as **Outer wall**. Search stops at the layer boundary. The move count includes travel and markers, so the move number can differ from a G-code line number.

The 25%, 50% and 75% buttons select the nearest move by count. **Visible moves only** respects the current display filters. At an actual move, **Search only T…** restricts both directions to its tool. Return to all tools to remove the restriction. These controls affect search without changing the displayed toolpath.

For **Extrusion**, select a measure such as Flow or Layer Height. Set either or both inclusive limits. Dot and comma decimals are accepted. Previous and Next start beside the current cursor. **Lowest** and **Highest** scan just this layer, respect the same filters and select the first tied result. Changing the measure clears both limits. Check a range with no matching segments, then compare the result with the corresponding legend.

Inspect the calculated segment length, coordinate changes, move time and layer duration. Compare requested and calculated speed and flow, line height, nozzle temperature, fan, pressure advance, acceleration and jerk with the desktop preview. Values come from the engine. A zero can indicate unavailable data. Point markers have no travel length or speed readout.

Review the selected tool, end position and available line details. **Go** applies the position to the existing move slider. **Cancel** leaves it unchanged. The search also finds hidden moves and warns when a preview filter hides the result. To see the marker, enable the corresponding toolbar filter or line type.

On the iPad, start playback and open the move counter. Check that playback stops. Search backward from **End** for a seam, then forward from **Start** for an outer wall. Test a layer without a tool change. Compare the endpoint with the tool marker, toggle visibility, try **Cancel** and check that switching files clears the draft.

### Compare toolpaths

An offset at a command can result from extra progress updates. **Compare by layer** checks Z values in marker order, counts missing and different values across the entire file and identifies the first affected layer even beyond the displayed sections. Equal Z values alone do not establish equal toolpaths.

Choose **Compare** on a single plate and select a plain or packaged reference. Inspect mismatched or missing settings, then choose **Compare by layer**. Sections align by Z marker order. The report keeps the first 100 changed sections and counts all differences. A jump requires matching preview and marker counts and matching local Z. Check a changed startup command, an extra move on one layer and a reference with fewer layers. Command differences alone cannot establish geometric equivalence.

- In the Preview toolbar, open **Line type → Show only** and choose a role such as **Outer wall** or **Support**. You can also press and hold a line in the **Line Type** legend, use a secondary click or choose the VoiceOver action. A normal tap still toggles just that row. **Show all line types** clears the extrusion filter. Travel, markers and the color scheme have independent controls.
- Tap **Bookmarks** or press **Command-B**. Enter an optional name and tap **Add bookmark**. Reopen the list and tap a position to restore its plate selection, layer range, one-layer mode, move, scheme and visibility filters. The camera stays in place. Swipe to delete a position or tap **Edit**. Bookmarks belong to the current preview session and clear when another toolpath loads.

- Use the pencil beside a saved position to rename it or replace its position with the current view. The replacement keeps the bookmark in place and rejects duplicate positions. Use **Edit** to reorder bookmarks.

On the iPad, isolate a wall, scrub halfway through a layer and save a bookmark. Change plates, enable one-layer mode, show all line types and save another position. Switch between them and check the visible paths, move count and lower slider handle after leaving one-layer mode. Re-slice and verify that the list is empty. Neither operation changes the G-code.

Open the moves counter and choose **Measure toolpaths…**. Select a whole layer or an inclusive range starting at move 1 or later. Compare extrusion distances by tool and line type. Tap a peak to jump to the corresponding move. Hidden paths contribute to totals without changing visibility. Distances use preview centerlines and exclude bead width.

## Navigate G-code in Preview

Open **G-code** or press **C**. Scroll with a finger or pointer, page with the arrows, or enter a file line and tap **Go** to browse without moving the toolhead. The current line button returns to the move. Tap a row to reveal its path type and jump to the last segment of that command. A comment uses the previous command or the first command if none precedes it. Combined files keep each lookup inside its plate. Long lines wrap. Hold a row to copy it.

The [OrcaSlicer #17171](https://github.com/OrcaSlicer/OrcaSlicer/commit/1d61570d4dd61b2260f0b564fa1885c902afe045) adaptation credits Noisyfox, yw4z and raistlin7447. The patched OrcaPad reader seeks 200-line pages using sparse offsets. The ABI 45 extension passes a separate UInt32 per segment from GCodeProcessor without changing the segment layout. The reference test reads an existing OrcaSlicer export for its configuration and writes only a short local parser fixture.

```bash
work=$(mktemp -d)
bash ipad/orcapad/link-host.sh "$work/source" --source-lines
"$work/source" "$reference_gcode" "$work/lines.gcode"
```

On iPad, page past line 200, jump to a hidden travel, select a comment and scrub the layer slider. Verify the line follows the slider. In a combined preview, repeat on the second plate and reopen the window after switching files.

## Rapid preview changes

Run `python3 -B ipad/orcapad/test_benchmark.py -k preview_load_queue -v` with Swift 6 on PATH to exercise the [preview queue](PreviewLoadQueue.swift) in isolation. The test uses the Swift interpreter. A skipped test means the interpreter was unavailable.

On the iPad, start loading a large toolpath, then slice a small, visibly different model while Preview is still loading. Return to Preview and compare the file name, layer count, colors, warnings and export availability with the newest slice. Repeat with a combined plate preview, then explicitly open a local G-code file. Returning to the tab must preserve that file until a new slice arrives. An older read failure must never replace a newer result. Check that the next valid file loads after an error.

## Pencil tools

In support, seam or color painting, tap the two arrows beside the eraser. Use **Replace**, **Swap** or **Erase** on the current part or all printable parts. Inspect linked instances and verify that Undo restores the original boundaries on every affected part. Other paint layers should stay unchanged.

In **Brushes → Pencil stroke** or the Pencil radius menu, try a straight line and each angle guide. Drag across one part and lift. The dashed guide follows the screen plane. The last active pressure sets one radius for the line. Check undo, erasing and all three paint layers. A missed surface sample or an overlong line must leave the entire stroke unapplied. Fill tools still use taps. Select **Freehand** to return to continuous pressure changes.

Select the model in Prepare. On multipart models, use the part menu above the brush controls. Only printable parts are listed. Without a part selection, the brush targets the first printable part. Clear checks the original part, paint layer and document revision again when confirmed. Turn on **Pencil** and open **Brushes**. Drag a finger to orbit and use Apple Pencil to edit. A pointer can apply individual marks.

| Tool | How to use it |
| --- | --- |
| Paint supports / Support blocker | Draw an enforcer or blocker. Enable support in Process and choose the appropriate support type before slicing. Painting preserves the selected process settings. |
| Seam painting | Mark preferred or blocked seam areas. Inspect actual seam positions after slicing. |
| Color painting | Add the required filaments first. Choose a numbered swatch in the scrolling palette. Colors follow the configured slots, up to 32. |
| Variable layer height | Tap or drag on the height strip beside the model. Release at the target height to commit the adjusted band. Choose Increase, Decrease, Reset to base or Smooth. |
| Eraser | Erase using the current tool on the active layer. The trash button asks before clearing the layer on the selected part. |

Choose **Brush**, **Smart fill**, **Bucket fill** or **Triangle** in the paint panel. In narrow windows tap the current tool name to open the menu. The selected tool also controls the eraser.

- **Smart fill** follows neighboring faces up to the chosen angle. Start at 30°, adjust from 1° to 90° or tap the reset arrow. This tool can cross color boundaries.
- **Bucket fill** follows connected, coplanar faces with the same paint state. Use it to change one region without replacing the neighboring color.
- **Triangle** changes just the touched facet, including a subtriangle created during painting.

Tap once to apply a fill or a triangle edit. The dot shows the initial contact. Moving the Pencil more than eight screen points from the start cancels the tap, even if it returns before lifting. Undo and Redo act on one edit at a time.

For **Brush**, the radius slider sets the maximum in millimetres. With pressure enabled, a light touch starts near one quarter of that value, with a 0.5 mm minimum. Without a pressure reading the selected radius applies. Disable pressure for fixed-size marks. The temporary trace shows the sampled points. Lift the tip to submit the stroke and inspect the resulting engine annotations.

On the model, compare the temporary Pencil trace with the painted faces after lifting. Enforcers use green, blockers use red, multicolor marks use the selected filament and the eraser uses gray. During a brush stroke, **R** shows the last sampled radius in millimetres. Check that the indicator stays inside the canvas in Split View and disappears on lift or cancellation.

**Lift soon** counts down the remaining samples when 16 or fewer are available. Lift the tip to commit the stroke and start another one. The limit is 128 marks or 256 surface tests, including misses. Lifting at **Lift now** commits the complete stroke. If the tip moves far enough for another sample, recording stops. Lift to choose **Apply recorded part** or **Discard**. The first option submits only the recorded marks as a single undoable edit. Discard preserves the model and undo history. This also covers a fast movement that consumes the remaining samples before the warning appears. A cancelled gesture or a stroke with no surface hits submits nothing.

To check the limit, use a small brush on a large face. Keep moving past **Lift now**. First discard and check that Redo is still available after a previous undo. Repeat, apply the recorded part and undo once. Check that the marks stop at the recorded endpoint.

Select **Brush** and set a 6 mm radius. Switch to the eraser, set 0.5 mm and toggle back using the eraser button or Pencil double-tap. The brush should still read 6 mm. Each layer remembers its eraser setting for this session. To follow the brush size again, open the radius menu while erasing and choose **Match brush radius**.

With pressure enabled, choose **Brushes → Pressure response** or open the radius menu in Pencil mode. Each paint layer remembers its response during the session. **Standard** keeps the original response. **Light** reaches a wider radius with less force. **Firm** gives finer marks at the same pressure. At 8 mm and half pressure, check the displayed radii of 6.50, 5.00 and 3.50 mm for Light, Standard and Firm. Switch layers and back, then disable pressure to check fixed width.

On iPad, draw a fast L-shaped stroke on one face and vary pressure around the turn. The brush follows intermediate Pencil positions reported by UIKit and keeps the existing limit of 128 marks per stroke. Check that the corner follows the tip and that Undo removes the entire stroke. In a fill tool, drag more than 8 points away and return before lifting. The fill should cancel even if the excursion happens between screen updates.

Tap the radius or angle value for quick presets. The sliders still allow intermediate values. The layer menu remembers the tool, radius, angle and last drawing state separately for supports, seams, color and fuzzy skin during the session. Returning to a layer restores its drawing state. An unavailable color slot falls back to T1. The dedicated support commands still choose enforcer or blocker explicitly.

While painting, use 1–9 to choose an available swatch. Left and Right cycle all available swatches and keep the current selection visible. Up and Down cycle tool types. Check that the object stays in place and its extruder assignment stays unchanged. Outside painting, the original number and arrow shortcuts apply.

Use **Option-X** or **Brushes → Previous color or state** to return to the last ink on this layer, **Option-E** to toggle the eraser and **Option-B** for the previous tool. **[** and **]** adjust the active radius by 0.5 mm or Smart fill by 1°. Hold Option for 2 mm or 10°. Check these bindings on the attached keyboard layout.

On a supported Pencil with double-tap enabled, use **Brushes → Pencil double-tap**. The default switches between painting and erasing. **Previous paint tool** alternates between the last two tools used on that layer. **Previous paint color or state** swaps the last two inks on the active layer. **Off** disables the shortcut. With the shortcut enabled, Variable layer height alternates Increase and Decrease. From a different tool it opens the painter. The on-screen controls also work without double-tap.

Each completed stroke that changes the model uses one entry in the 64-step undo history. Tap Undo once to remove the entire stroke or Redo to restore it. An invalid sample rejects the entire stroke. Erasing an already empty area preserves Redo. If a gesture exceeds 128 brush samples or 256 hit tests, use a larger brush or split the stroke. Volume annotations are shared by instances of the same model.

Run `python3 -B ipad/orcapad/test_benchmark.py -k pencil_brush -v` with Swift 6 for the input rules. On iPad, test each tool with an off-center model and a rotated second instance. Confirm that finger orbit and canceled strokes leave annotations untouched. Check brush pressure, toolbar and barrel switching, erasing and a slot beyond T4. Paint two distinct lines, undo just the last one and restore it with Redo. Repeat with the eraser and confirm that a cancelled stroke preserves Redo. Change layers without moving the model, save and reopen the project, then inspect a fresh offline slice. Record the device, Pencil model and observed results.

For the fill tools use a cube with two triangles per side. At 30°, tap the top using Smart fill and verify that the sides stay clear. On a clean color layer, paint one triangle with T1 and bucket-fill the other with T2. Erase T2 and verify that T1 remains. Drag across the face in Triangle mode and verify that releasing leaves no mark. Repeat with the compact menu and with a pointer.

### Adjust at an exact height

In **Variable layer height**, choose the action, strength and band width. Tap **Z…** to specify the center in millimetres or percent of object height. Review the band limits, then tap **Apply**. The strip and numeric editor use the same engine adjustment. Changes apply to the object and all its instances. The first adjustment on a uniform object can create a separate undo step for the initial profile. Reset asks for confirmation.

Test **Increase** at 50% on a 20 mm cube with a 2 mm band. Compare the result with a strip edit at 10 mm. Undo, redo, reset and undo the reset. Change printer, instance and object while editing. Verify that an earlier draft or unfinished strip gesture cannot affect the new selection.

## Finding objects

Open **Objects** and search for words in an object name, part name or volume role. Combine plate, visibility, instance status and object features. Sorting by triangle count compares object meshes before instance duplication. Hidden objects can still print. Check the printable flag separately.

Test a model with printable and excluded instances on different plates. **Select matches** and **Choose instance** should target only matching instances. Swipe deletion and the trash button are unavailable for partial instance matches. Reset filters before using Select all or Delete all. Other object settings apply to the entire object.

## Touch and Pencil checks

In Prepare, open **Edit** or **View** beside **File**. With compact actions both menus move inside **File**. **Edit → Pencil edits only** uses the same setting as the Pencil button. Check that changing either control updates the other. Choose **View → Top** and **Default View**, then toggle gridlines, labels, perspective and the 3D navigator. Check that the eye menu and the canvas reflect each change. These view commands apply only to Prepare.

When a Swift 6 interpreter is available, the staged source check runs [numeric input tests](tests/TransformEntryChecks.swift) with the original CalibrationNumber parser. Use the same STL and record actual results for each input device. Start in full screen, then repeat in portrait and a narrow window. Keep printer connections disabled.

| Area | Steps | Expected result |
| --- | --- | --- |
| Navigation | Change between Prepare and Preview in light and dark mode. Resize the window. | File and Slice remain reachable. Tabs scroll on compact widths. Settings scroll under the preset blocks or together with them in short windows. |
| Camera | Orbit over empty space, pan and pinch together, then double-tap with a finger. | Both Metal views pan and zoom together and can frame the scene. Model dimensions stay unchanged. |
| Pencil | Enable **Pencil** on the plate. Drag a finger across the model, edit with Pencil and try a pointer. Turn the option off. | The finger orbits while Pencil and pointer can manipulate. A second Pencil tap does not frame the scene. Finger editing returns when disabled. |
| Transform | Select an object and tap the active tool again. Nudge X by 0.1 mm, rotate Z by 5°, then resize a 20 mm cube by 105% from its original size. Undo each step. | The selected axis changes. A uniform resize gives a 21 mm edge. Interrupting a drag rolls back its preview. Check grouped moves and auto-drop separately. |
| Position | In **Move by**, snap an off-grid instance to 5 mm X spacing with a 1 mm origin. Then use **Move point to point** with X from 2 to 7, leaving Y and Z blank. | The snapped X is 1 + 5n mm. The second transform adds 5 mm to X. Undo each operation separately. |
| Resize | In **Scale by**, match a 20 mm feature to 25 mm. Undo. Set independent local dimensions on two axes and leave the third blank. | The first edit scales uniformly by 1.25. The second changes only the requested axes. An invalid target must prevent the entire edit. |
| Move by | Select one instance. Open **Move by** in Move. Enter X `12,5`, Y `-2.25` and leave Z blank. Check the new coordinates, apply and undo. | X and Y change together and undo in one step. Z is editable only with **Keep floating**. A zero offset disables Apply. |
| Direction | In **Move by**, choose inches and **Distance and angle**. Enter 1 at 90°, reverse, apply and undo. Switch input units. | Y changes by −25.4 mm, X and Z stay fixed. Changing units clears pending length fields. |
| Fit | Try **Set longest side** and **Fit inside dimensions** with a 40 × 20 × 10 mm part. Limit Y to 15 mm. Then try a larger box with **Shrink only**. | The limiting axis is Y at 75% and the local dimensions become 30 × 15 × 7.5 mm. A larger box cannot enlarge the model while shrinking only. Check rotated bed clearance separately. |
| Scale bounds | With Uniform off, set X to 100% and Y to 9,900%. Enable Uniform and try X at 110%. | The out-of-range change is rejected for all axes in one operation. |
| Scale by | Start with a 20 mm cube. Use **Scale by** in Scale at 125%, then undo. Try both inch conversions in sequence on a small object. | Local size becomes 25 mm. All axes keep their proportions. Opposite conversions restore the original size within rounding. Cancel leaves the model unchanged. |
| Numeric entry | Expand Move, edit X with `12,5`, switch to Scale and enter `105.5` percent. Open Rotate in a narrow window. Enter `−12,5` and press Return. Try `NaN`, `1e308` and a mixed separator. | The panel stays expanded between transform tools. Valid inputs apply once. Invalid angles disable Apply and leave the model and undo history unchanged. The angle and step controls fit on separate rows. |
| Selection | Type an angle for one object, select a different instance before applying, then return. Focus and leave an untouched rounded field. | A pending angle never transfers to another instance. Untouched fields preserve model precision. |
| Profiles | Star a printer, filament and process. Search by vendor. Switch nozzle, change plate, then restart. | Starring never selects a preset. Favorites follow compatibility and search, with separate identities by kind, source, vendor and name. Project-only entries stay temporary. Check the restored selection and unsaved-edit prompt. |
| Layers | Drag both handles past each other. Toggle one layer, step with the arrows, then leave single-layer mode. Re-slice while in single-layer mode. | The grabbed handle stays active. The lower limit is restored where possible. The new single-layer preview shows only its top layer. |
| Toolpaths | Play, pause, scrub, step by one move, change layers and leave Preview. Toggle a line type in the legend. | Playback follows existing segments and stops on manual navigation or exit. Color and visibility affect only the preview. Playback speed is illustrative. Compare estimated time and filament with Summary. |

## Scale to measurement

In Measure, pick an edge on a rotated second copy of a 20 mm cube. Check that the mark follows that copy. Choose **Scale to measurement…**, select the edge, enter 1 inch and check the local dimensions before applying. For an unscaled cube each side should become 25.4 mm. Verify that only this copy changed, that the old slice is stale and that Undo restores the copy in one step.

Try two features and a circular opening on a uniformly scaled instance. Check the distance and diameter against desktop measurements. Stretch one axis and repeat. Only an edge should remain available for scaling. Raw mesh values are labelled separately. Changing copies must reset the pick pair. Check placement before slicing again.

## Offline export checks

- For the [December Mac GUI files](../DEVELOPMENT_STATUS.md#first-a1-print) add `--desktop-kind gui --local-version 2.5.4` when comparing with an export from build 9 or earlier. Both inputs default to 2.5.5. For archived Desktop 2.5.4 controls also set `--desktop-version 2.5.4`. A version difference always requires review. For a disabled tower, the checker accepts the [writer's fixed three-decimal plate coordinate followed by its serialized scalar](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode.cpp#L8410-L8417) and compares the full scalar. This does not relax command or archive checks.
- Expand **A1 XY paths** to inspect straight moves and G17 I/J arcs inside object markers. Review conditional parking and probe moves separately. Each issue shows its first line and layer per script type, with a command excerpt for motion issues. The offline report lists those positions under `object_xy.conditional_paths`. **Show layer in Preview** requires a matching local layer count and Z height. The 256 mm centerline check cannot confirm firmware behavior, nozzle clearance or print safety.
- Expand **A1 print progress (M73)** to compare layer notices, progress update counts, initial estimates and final readings. Review the first reported line for each issue. Different update counts alone do not prove a geometry difference.
- For the A1 with legacy Marlin output, expand **A1 acceleration (mm/s²)** in the comparison. Review M201 X/Y and M204 P/T startup values against their profile values and the highest shared M204 S. Check the indicated source lines. These readings cannot authorize export.
- In **Export G-code**, use **Compare with desktop G-code…** with a plain file or a plate from a sliced 3MF. Check commands, layer markers and settings as in [Preview](#compare-toolpaths).
- After **Save to Files…**, tap **Verify saved file…** and select the exported copy again under **On My iPad**. This second check requires every byte to match. Test a truncated copy and a same-size edit. Only a complete match should appear as a verified copy in Device check. The tester still records the manual observation separately.
- To compare existing A1 files off-device, run `python3 -B ipad/orcapad/check_exports.py --ipad ipad.gcode.3mf --desktop desktop.gcode`. Both sides accept plain G-code or sliced 3MF. Supply `--ipad-plate 2` or `--desktop-plate 3` for multi-plate inputs using the actual archive numbers. The tool reads the selected member without writing files. Use the same model, transforms, settings and pinned 2.5.5 engine on both systems.
- Use `--host` in place of `--ipad` for a Linux bridge file. Add `--check-templates` with the pinned OrcaPad checkout to compare all five embedded machine templates. Missing or changed entries require review. The report lists keys only. See the [independent comparison](HOST_RESULTS.md#independent-a1-comparison-on-2026-12-29).
- With `--check-templates`, `machine_sequences` checks startup and shutdown against the pinned A1 0.4 mm templates for PLA Basic, Textured PEI and the 0.20 mm Standard by-layer fixture. It checks ordered commands including purge, all fan shutoffs, heater shutoffs and motor release. It uses fixed substitutions from the desktop control and the layer height and center from the export. It checks the G29 rectangle against the bed, without reconstructing the model footprint. The full command digest still compares the actual coordinates. No file-supplied expressions are executed. A mismatch reports a line and command index without printing user scripts.
- With `--check-templates`, `layer_scripts` checks the emitted A1 timelapse and head-wrap sequences against the [pinned template](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/Sources/OrcaPad/Resources/system/BBL/machine/Bambu%20Lab%20A1%200.4%20nozzle%20template%20time_lapse_gcode.json). It expects one block per layer for normal by-layer prints. The check covers firmware guards, the Z lift, consistent in-range Y center, parking, the third-layer probe and the optional later G39.3 branch. It cannot infer the object projection or firmware decisions. M73 progress updates are audited separately. `conditional_firmware_review` remains set even when both files match.
- `heater_audit` reports unconditional bed and nozzle targets at layer one, the highest nozzle S/R request and final-layer shutoff commands. The A1 M109 H parameter is separate from the requested temperature. Conditional commands cannot establish shutdown. Unexpected heating, profile threshold changes and malformed commands require review. These are command checks, not sensor readings.
- `material_audit` separates positive XY extrusion in layers, startup lines and conditional startup lines. It checks relative E mode, accumulated wipe and stationary retractions, restores, stationary E feed rates and footer length with rounding at the exported precision. It checks M106/M107 channel and PWM syntax, first-layer part cooling during deposition and the final part fan state. Conditional material totals require review. The calculation excludes stationary purges and does not measure actual filament consumption or fan speed.
- `changed_command_groups` separates M73, M201, M204 and remaining commands. The complete stream still determines equality, including interleaving. Normal-mode M73 checks cover one-based layer notices, progress from 0 to 100 and non-increasing remaining minutes. M73.2 is a separate command. Lower limits declared in the file trigger additional peak checks.
- In the JSON result, `first_different_layer` compares Z heights. `first_different_section` independently locates the first mismatch in normalized commands and tracked motion commands. Section 0 covers startup. Section 1 begins at the first Z_HEIGHT marker, and the final section includes shutdown. A missing stream key means that stream matched. Sections are relative to each file's markers, not physical collision checks.
- Inspect each input's `limit_issues` even if both files agree. The A1 normal-mode check compares declared volume, exclusion list, layer Z markers and axis limits with the pinned machine. It reports the first offending line per M201/M203/M204 parameter, including startup (section 0). Missing limits and unrecognized parameter syntax require review. For Bambu Lab A1 with legacy Marlin, [the staged engine patch](a1-acceleration.patch) caps generated M204 T and shared S updates at the lower positive normal-mode print and travel ceiling. This can reduce shared print acceleration and change progress timing. The original P and R limits, presets and user scripts are preserved. The comparator reports excessive S and T values even in desktop output. The object XY audit checks straight moves and G17 I/J arc extrema within OrcaSlicer object comments against the 256 mm square. It starts at the first known position. Missing markers, unsupported geometry and excursions require review. The first line and layer for each motion issue appear in `limit_issues`. A `script_` prefix identifies moves in SKIPPABLE blocks, without assuming whether the firmware executes them. Counts include those blocks. This is a centerline check only. It excludes unmarked startup and shutdown, extrusion width, tool offsets and mechanical collisions.
- Exit 0 means matching normalized commands, motion, layer heights, material and settings without a detected review flag. Exit 1 requests review for differences, thermal flags, recorded warnings, missing archive reports or uncertain plate bounds. Exit 2 indicates invalid inputs. A match does not establish safety. Review the original warnings and printer limits separately.

The generated G-code stays in temporary app storage for Preview. Save a copy to **On My iPad** explicitly before leaving the session. Older files already in Documents are untouched.

- With the default display settings and 1000C001 as the only critical warning, check Prepare, Preview, the plate workflow and File → Export. The warning and its ID must stay visible during review. Save the current single plate and verify the copy. Do not change the reference settings.
- Repeat with a blocking warning such as a toolpath conflict, alone and alongside 1000C001 and the traditional timelapse pair. Export must stay blocked. Check that the layers remain visible and no new file appears in Files.
- On a separate warning-free single plate, open **Export G-code**. Check the plate number, byte count, estimated time and slice presets. Review any warnings on other eligible slices. Enter a file name without path separators. Confirm the displayed name ends in a single .gcode extension.
- Choose **Save to Files…**. The app checks a private copy against the source in blocks of up to 64 KiB and rechecks the job before opening Files. Cancel once and retry. A successful picker callback means Files accepted the copy. It does not certify the saved G-code or the print. Compare the file size, layers, commands, temperatures and motion limits against the desktop reference. No printer connection is needed.
- Change a model or preset, switch plates, and repeat while slicing. An old preview must never export a different job. Check an uncommitted field edit as well. Re-slice before exporting.
- Slice all plates for preview only. Both local G-code formats require a current single-plate result.

### Export a sliced 3MF

After slicing one plate, use **File → Export → Plate sliced file (.gcode.3mf)…** or select **Sliced 3MF** in the **Export G-code** review. Check the source plate, presets and warning list, then choose **Save to Files…**. The archive contains one plate numbered 1, even when the source plate has another index. Before handing the archive to Files, the app checks that the plate report declares valid bounds and preserves the processor warnings in order, including the original severity levels. It uses the existing toolpaths without slicing again. Choose **Generic 3MF** for model geometry.

On the iPad, test the second plate of a multi-plate project. Confirm both formats become unavailable after a preset change or a blocking warning. Reopen the saved archive via **Verify saved file…** and compare it with the exported snapshot. Open the same file in desktop OrcaSlicer and check the layer count, filament and bed settings. Compare the same plate in iPad Orca with the desktop export.

The offline path removes plugin resources, skips the Python runtime and disables account restoration, device navigation and automatic profile checks. Dormant upstream adapter and network code remains. Runtime isolation still needs verification.

<a id="inspect-a-blocked-slice"></a>

### Review traditional timelapse

When an imported report says **No code recorded**, review the original message and severity. Recognized bed and traditional timelapse messages still show guidance. Missing codes are never inferred for a local export. See [desktop readback](../DEVELOPMENT_STATUS.md#mac-desktop-readback-of-ipad-sliced-plates).

On i3 printers, the [layer-end fallback](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode.cpp#L8241-L8246) can insert a snapshot after the last extrusion when no earlier insertion point was found. The [desktop send dialog](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/SelectMachine.cpp#L2870-L2880) shows one notice if timelapse is enabled. The [local export check](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/MainFrame.cpp#L2062-L2080) checks plate readiness separately. This comparison is based on source.

In Prepare or Preview, use **Review Timelapse…** on the Pyramid warning. Both 10018003 and 1000C003 should appear under one explanation even when 1000C001 is hidden. The [processor](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode/GCodeProcessor.cpp#L8505-L8515) adds the second record for older A-series firmware. ABI 45 maps both levels to critical. Local export recognizes exactly one of each with the expected G-code source, identifier and empty detail. Unpaired, duplicated or unexpected critical records still block saving.

Open **File → Export** for the current single plate. Confirm that **Save to Files…** stays disabled until you acknowledge the risk of surface marks. Cancel and reopen to check that the acknowledgement expires. Test both G-code and sliced 3MF. Inspect the saved plate for 1000C001, 10018003 and 1000C003. When checking the stock Pyramid with `check_exports.py`, use `--expect-timelapse` with `--local-package` to require both timelapse records and their original levels. Acknowledgement does not change the process, enable a printer or remove any warning.

**Review Timelapse…** is optional. The sheet uses the existing process editor and never changes a setting on open. [Smooth requires a prime tower on every layer](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/Tab.cpp#L2361-L2389). Check the space and material cost before changing the process. Verify that an edit makes the old slice stale and that both export formats stay blocked until a fresh eligible slice exists. Leave the reference process unchanged for desktop comparisons.

For an imported sliced 3MF, inspect **Recorded warnings** on each plate. The [original writer](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/Format/bbs_3mf.cpp#L8955-L8957) stores the processor's message, level and code together. The archive report explains the traditional timelapse pair once and retains every original entry. This view cannot edit a sliced file. The offline comparator reports only the recognized IDs in `timelapse_codes` and counts all entries in `warning_count`. A warning outside an identifiable plate makes the report unusable.

### Inspect a bed temperature warning

OrcaSlicer 2.5.4 records [1000C001 as a level 3 warning](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode/GCodeProcessor.cpp#L8452-L8466). The [desktop export menu](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/MainFrame.cpp#L3168-L3170) uses [can_export_gcode](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/MainFrame.cpp#L2062-L2080) and [plate readiness](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/PartPlate.hpp#L675-L682). This warning alone does not invalidate the plate. The [local file path](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/Plater.cpp#L19533-L19608) checks for slicing errors and invalid state.

For local files only, iPad Orca recognizes the exact ABI 45 combination of G-code source, `bed_temperature_too_high_than_filament` and `1000C001`. The bridge forwards the original processor’s out-of-bounds flag, printer limit errors (including area, height and print weight), and filament/plate conflicts as independent export blockers. Device check retains the raw critical count. A successful export does not certify the temperature settings or qualify the slice for a print. The host benchmark and desktop comparison still flag thermal findings for review.

In **Inspect bed temperatures…**, turn on **Don’t show this warning again** to hide 1000C001 for every locally sliced profile on this iPad. Restore it under **Preferences → General → Hide bed temperature warning (1000C001)** by switching that option off. Test a new slice after relaunch. Other warnings and export blockers must remain visible. Manual inspection, device diagnostics and archived reports keep the original information.

With a single plate flagged 1000C001, open **Inspect bed temperatures…** in Prepare, the plate workflow and the Preview warning sheet. Compare the first, highest and last numeric S targets and line numbers with the same desktop output. M190 R has a separate series. A final S0 must not erase the earlier peak. Check one-based filament labels against the engine warning indices plus one. Missing profile entries should show Unknown. Switch plates or change a preset and confirm that the previous result is unavailable. Confirm that stale results cannot be exported. No printer connection is needed.

## Attribution and redistribution

Keep [AUTHORS.md](../AUTHORS.md), the [AGPL-3.0 text](../../LICENSE.txt), all existing notices, the in-app license bundle and both pinned repositories. Review upstream [THIRD_PARTY.md](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/THIRD_PARTY.md) and [COMPLIANCE.md](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/COMPLIANCE.md) against the actual archive.

Before sharing a binary, verify asset and profile rights, inventory the linked components and notices, and provide matching complete source with build and installation instructions. Include the fork commit, both dependency trees, patches, modified oneTBB, header provenance, build inputs and any required relinking material for LGPL components including OCCT. A commit label alone is insufficient. Distribution review is open.
