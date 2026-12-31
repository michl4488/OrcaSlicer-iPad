# iPad Orca on the Mac mini M4

**0.0.8 (build 9)** · [Handoff code 4ad80249](https://github.com/michl4488/OrcaSlicer-iPad/commit/4ad802498f0717204b6ebe9840315a89ae080fe6) · [A1 evidence](orcapad/HOST_RESULTS.md#stock-a1-slice-and-package-regression-2026-12-30) · [Roadmap](ROADMAP.md)

Work on current `main`. Record `git rev-parse HEAD` for every comparison. The Linux bridge matched the recorded desktop CLI motion on all four fixtures. All four host archives reopened byte for byte after the [Pyramid fix](orcapad/HOST_RESULTS.md#pyramid-local-export-and-readback-after-timelapse-review). The [first A1 print and four Mac GUI comparisons](DEVELOPMENT_STATUS.md#first-a1-print) are recorded. The [Mac controls](orcapad/HOST_RESULTS.md#m1-ipad-exports-and-mac-desktop-controls) cover 2.5.4 CLI and 2.5.5 GUI. **0.0.9 needs a confirmed physical Metal, touch and Pencil check.** The [unsigned device job](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52664820336/job/162982662481) covered an older commit. The Simulator job was cancelled before runner allocation. See the [sliced plate comparison](orcapad/HOST_RESULTS.md#sliced-plate-metadata-and-warning-integrity) for the latest Linux evidence. The local Simulator workflow still needs verification.

## First session

Use native arm64 Terminal and a writable APFS SSD with a stable path **without spaces**. Install full Xcode, finish first launch, then install iOS platform support and an iOS Simulator runtime with an iPad device in Xcode Settings → Components. Use the iOS 26 SDK (the client calls `scrollEdgeEffectHidden`), Swift 6 and Xcode 26 or newer. Xcode 26.0 requires macOS 15.6 or newer. Prefer macOS 26 with a compatible stable Xcode supporting the actual iPadOS version. The app deployment target is iPadOS 17.0.

Install [Homebrew](https://brew.sh/) if absent. Adjust the mount and Xcode paths. Keep this environment in the shell that runs the scripts. A GUI-launched Codex session may need the exports again.

```bash
export SSD=/Volumes/OrcaSSD
# Confirm the SSD is mounted at this path before continuing.
ls -ld "$SSD"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
eval "$(/opt/homebrew/bin/brew shellenv)"
export HOMEBREW_CACHE="$SSD/Cache/Homebrew"
export ORCAPAD_JOBS=2
export ORCAPAD_OCCT_CACHE="$SSD/Cache/OCCT/$(xcodebuild -version | tail -1 | tr -d ' ')"
export TMPDIR="$SSD/Temp/"
mkdir -p "$HOMEBREW_CACHE" "$ORCAPAD_OCCT_CACHE" "$TMPDIR" "$SSD/DerivedData" "$SSD/Work" "$SSD/Checks"
brew install bash gmp mpfr cmake ninja python xcodegen
export PATH="$(brew --prefix)/bin:$PATH"
uname -m
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
xcrun --sdk iphonesimulator --show-sdk-version
xcrun simctl list devices available
```

Use Homebrew Bash ≥4.3, Python ≥3.10 and XcodeGen (CI uses 2.46.0). Apple tools provide Git, Clang, Swift, Metal and the SDKs. The scripts use standard macOS curl, tar, unzip, Perl, shasum and PlistBuddy. No Python packages, xtool or separate TBB install are required. The initial fetch needs internet access. The scripts provision Boost 1.90, CGAL 6.2.1, Eigen 3.4, cereal, Expat, oneTBB 2022.3, Draco, libnoise, NLopt and OCCT 8.0.1. See [dependency pins](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/Bridge/engine-sources.sh). Keep `Bridge/cache` inside the SSD checkout. OCCT uses separate platform caches. Use two compiler jobs initially on 16 GB.

```bash
cd "$SSD/Work"
# Clone once. For an existing checkout, inspect status before any update.
git clone --branch main --single-branch https://github.com/michl4488/OrcaSlicer-iPad.git
cd OrcaSlicer-iPad
git status -sb
git log -2 --oneline
git submodule sync --recursive
git submodule update --init --depth 1 -- ipad/orcapad/upstream
git -C ipad/orcapad/upstream submodule update --init --depth 1 -- upstream/orcaslicer
git submodule status --recursive
export BUNDLE_ID=io.github.michl4488.ipadorca.local
bash ipad/orcapad/build.sh doctor
bash ipad/orcapad/build.sh check
```

Stop on a dirty or conflicting checkout. Expect OrcaPad `7e5e564a` and nested OrcaSlicer 2.5.4 `74449c73` (ABI 45). Replace the sample bundle ID with a unique, stable ID for your account. Set **Xcode → Settings → Locations → Derived Data → Custom** to the SSD's `DerivedData` directory. The old `ipad/iPadOrca.xcodeproj` and SwiftPM prototype are historical.

## Build only the needed destination

1. Run `bash ipad/orcapad/build.sh simulator`. This stages the patched client, fetches dependencies, builds OCCT and the arm64 Simulator XCFramework, checks the header, archive and oneTBB, then runs XcodeGen. Open the **printed** `Distribution/OrcaPad.xcodeproj`. Select **OrcaPadApp** and an iPad Simulator. Run with ⌘R. No signing is needed. Verify Metal and import the actual STL via Files. Keep the printed `Local stage` path.
2. Keep the generated project for incremental Xcode runs. Edit tracked files under `ipad/orcapad`. Generated `ipad/.build/orcapad/client.*` trees are disposable. Commit reviewed integration edits before generating a fresh project. For Swift-only changes, use the previous trusted stage in this checkout as shown below. This also lets the optional screenshot test use the existing Simulator engine.
3. Reuse verifies the staged engine and bridge, pins, SDK, compiler, host headers, destination and framework contents. A mismatch stops the command. Investigate before rebuilding without the variable. Use separate stages for device and Simulator. Stages created before the offline Bambu ID lookup lack the generated bridge header and need a fresh framework for the selected destination. Never reuse an unknown binary or the upstream prebuilt archive.

```bash
# Replace the example with the absolute Local stage directory, without /Distribution.
SIM_STAGE="$PWD/ipad/.build/orcapad/client.REPLACE"
IPAD_ORCA_REUSE_STAGE="$SIM_STAGE" bash ipad/orcapad/build.sh simulator
# Optional XCUITest capture in a temporary Simulator, using a fresh output folder.
SCREENSHOT_DIR="$SSD/Shots/$(date +%Y%m%d-%H%M%S)" IPAD_ORCA_REUSE_STAGE="$SIM_STAGE" \
  bash ipad/orcapad/build.sh screenshots
```

## Repeat the 0.0.8 offline checks

Install the independent [OrcaSlicer 2.5.4 desktop release](https://github.com/OrcaSlicer/OrcaSlicer/releases/tag/v2.5.4). Keep networking and printer plugins off. From the repository root, create a **new** evidence folder.

```bash
export RUN="$SSD/Checks/$(date +%Y%m%d-%H%M%S)"
python3 -B ipad/orcapad/tests/A1Reference.py "$RUN"
mkdir "$RUN/gui" "$RUN/simulator"
```

- In each app import Cube, Pyramid, Step and Hollow separately from this folder. Use stock **Bambu Lab A1 0.4 nozzle**, **Textured PEI Plate**, **Bambu PLA Basic @BBL A1**, **0.20mm Standard @BBL A1**, 15% Gyroid, one slot, supports and prime tower off. Center at X128 Y128, original scale and orientation. Leave timelapse and limits unchanged. Use the JSON files only for CLI controls. Use the same filenames. Record versions, profile revisions and every warning.
- Check touch transforms, camera gestures, support painting and blocking, seam, color, variable layers, undo, pressure fallback and tool selection. With a wide brush, lift after a short final drag. Check the endpoint, a stationary tap, cancellation and single-step undo. Reset edits before the reference slice. Inspect real layers and compare the UI with [the M1 iPad Pro screenshot](docs/ui-preview.png). Physical pressure and double-tap belong to 0.0.9.
- Save eligible raw and sliced files from **one slice** via File → Export. Reopen both from Files. Check layer navigation, times, material and warning records. Test cancellation and stale-slice rejection. Keep 1000C001 visible (65 °C bed versus 45 °C threshold). On Pyramid verify both 10018003 and 1000C003 are visible and saving requires explicit acknowledgement of the surface risk. Reopen the sheet to check the acknowledgement resets. Test both formats. The comparison below requires both timelapse records for Pyramid. In the desktop GUI also save the sliced archive from the same slice as `gui/<model>.gcode.3mf` when available. Keep separate exports from separate slices in different folders. Any unrelated critical warning must still block export. Compare each available pair using matching base names.

```bash
for m in Cube Pyramid Step Hollow; do
  extra=()
  if [ "$m" = Pyramid ]; then extra+=(--expect-timelapse); fi
  if [ -f "$RUN/gui/$m.gcode.3mf" ]; then
    extra+=(--desktop-package "$RUN/gui/$m.gcode.3mf")
  fi
  comparison_exit=0
  python3 -B ipad/orcapad/check_exports.py --check-templates "${extra[@]}" \
    --simulator "$RUN/simulator/$m.gcode" --local-package "$RUN/simulator/$m.gcode.3mf" \
    --desktop "$RUN/gui/$m.gcode" --desktop-kind gui > "$RUN/$m.json" || comparison_exit=$?
  printf '%s comparison exit %s\n' "$m" "$comparison_exit"
done
```

Exit 1 means review, 2 means invalid input. Each companion archive must contain its own byte-identical standalone file and checksum. If the desktop application rewrites the file on export, preserve the failed pair and compare the two archives directly with `--simulator` and `--desktop` without the companion options. Inspect `changed_plate_fields` for differences in warnings, printer, filament, weight and timing. A null result means the report pair is unavailable. Verify Bambu PLA Basic uses `GFA00` in the sliced report and `OFoiVqVM` in the Orca profile. Even 0 does not certify print safety. Inspect changed settings, motion, M201 X/Y (12000), M204 travel/shared (≤9000), `first_progress_difference` (M73 update, layer, prior moves and estimated minutes), `object_xy.level_area_mm` (G29), conditional X−48.2 and X261 Y250, G39 and heater/filament branches. Check `bed_warning.expected_1000C001` against the plate report. An R wait can trigger thermal review independently of the S target. The desktop **CLI** can reduce limits to 6000 while emitting T12000/S10000. Never tune profiles to force a match. Keep GUI, CLI, Linux, Simulator and device evidence separate. Advance only after documenting and resolving differences per the roadmap.

## 0.0.9 on the M1 iPad

Run `bash ipad/orcapad/build.sh project` once for the device slice. Use the printed project and **OrcaPadApp** scheme. Add your Apple Account in Xcode Settings → Accounts. Connect and trust the iPad, enable Developer Mode, then select **Automatically manage signing** and your **Personal Team** in Signing & Capabilities. Provisioning needs Apple access. Keep credentials and profiles out of Git. Run, stop debugging and relaunch from the Home Screen. Free profiles typically require renewal after seven days. Verify Metal, model import, touch and real Pencil input. Record the commit, OS, Xcode, version and outcome. No printer connection or print job. A user-confirmed A1 print is reserved for 0.1.0.

## First local Codex task

> Work only on main. Check status and the latest commits for concurrent work. Read this handoff and the current development status. Run doctor and check, then use an existing matching Simulator stage or generate it once. Resolve the first Xcode blocker. Compare Cube against desktop 2.5.4 GUI, verify its sliced archive, then cover the other three fixtures. Preserve warnings. Record reproducible evidence, unresolved limits and the next step. Do not start CI manually or change the schedule.
