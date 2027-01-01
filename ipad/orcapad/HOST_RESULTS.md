# Offline Linux host measurements · 2026-12-26

**Diagnostic only. All 30 exports are blocked.** Every run raised 1000C001 for the A1 bed temperature (65 °C against the material profile’s 45 °C vitrification threshold). The pyramid also raised 10018003 and 1000C003 for traditional timelapse. The [original processor](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode/GCodeProcessor.cpp#L8447-L8466) checks the temperature directly. The [desktop explanation](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/Plater.cpp#L8562) refers to clogging in an enclosure. No warning was suppressed and no profile was changed to pass the test.

## Method

[Integration d99e26a5](https://github.com/michl4488/OrcaSlicer-iPad/tree/d99e26a58768017d33021a67261499d9a43b9ab4/ipad/orcapad), OrcaSlicer 2.5.4, ABI 45, oneTBB 2022.3.0. Linux x86-64 cloud host with two logical CPUs and 8 GiB, Clang 17, C++17, `-O2 -DNDEBUG`. Run the [host contracts and measurement setup](README.md#release-comparison) first.

```sh
python3 -B ipad/orcapad/benchmark.py --diagnose --repeat 3 --device "Linux x86-64 cloud, two logical CPUs, 8 GiB" --output ipad/.build/host-three
python3 -B ipad/orcapad/benchmark.py --compare ipad/.build/host-three/results.jsonl
```

Observed exit codes were 3 for measurement and 1 for comparison because of the critical warnings. Three fresh processes per model and mode, alternating order, each with an empty vendor cache. Serial uses one arena slot. Auto used two here. All timings are medians in seconds. Total covers process launch through exit. Slice covers the bridge call including configuration, validation, processing, export and cleanup. Core CPU is process CPU time divided by wall time during `Print::process()`. RSS is the maximum peak MiB across three runs. Preview reload is separate.

| Model | Mode | Total | Setup | Import | Slice | Apply | Print::process | Export | Core CPU | RSS |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Cube | serial | 7.016 | 6.322 | 0.004 | 0.113 | 0.005 | 0.031 | 0.078 | 1.000 | 1052 |
| Cube | auto | 6.037 | 5.371 | 0.004 | 0.282 | 0.006 | 0.165 | 0.066 | 1.127 | 1070 |
| Pyramid | serial | 8.180 | 7.242 | 0.005 | 0.209 | 0.005 | 0.067 | 0.137 | 0.996 | 1050 |
| Pyramid | auto | 5.898 | 5.079 | 0.003 | 0.349 | 0.006 | 0.229 | 0.106 | 1.253 | 1061 |
| Step | serial | 7.285 | 6.215 | 0.004 | 0.122 | 0.005 | 0.030 | 0.087 | 1.000 | 1050 |
| Step | auto | 6.014 | 5.074 | 0.004 | 0.266 | 0.006 | 0.190 | 0.070 | 1.135 | 1059 |
| Hollow | serial | 7.490 | 6.511 | 0.005 | 0.262 | 0.005 | 0.042 | 0.216 | 1.000 | 1052 |
| Hollow | auto | 6.175 | 5.199 | 0.003 | 0.350 | 0.005 | 0.208 | 0.151 | 1.157 | 1070 |
| Complex | serial | 18.579 | 6.794 | 0.534 | 10.309 | 0.077 | 5.675 | 3.955 | 0.999 | 1242 |
| Complex | auto | 12.045 | 4.934 | 0.441 | 5.939 | 0.070 | 3.363 | 2.433 | 1.896 | 1248 |

Phase medians need not sum to the median total. On this host automatic scheduling shortened processing of the 500,000-triangle model. The four small models spent longer in the processing phase with automatic scheduling. Setup dominated their total time. Recheck within a running app before changing any scheduling policy.

## Output comparison

Within each model all six runs matched on exported settings, layer heights, material length, normalized motion and command streams, preview layer and segment counts and preview volume.

| Model | Layers | Preview segments | Filament (mm) |
| --- | ---: | ---: | ---: |
| Cube | 100 | 44,699 | 1176.51 |
| Pyramid | 98 | 23,413 | 565.40 |
| Step | 100 | 36,450 | 1000.73 |
| Hollow | 100 | 45,563 | 1276.54 |
| Complex | 300 | 1,217,177 | 16744.72 |

This comparison covers the Linux bridge only. Desktop reference geometry, iPad performance, thermal behavior and physical print quality remain unverified.

## M1 iPad exports and Mac desktop controls

On 31 December 2026 the checker based on 823d4b86 compared the [original iPad exports](../DEVELOPMENT_STATUS.md#first-a1-print) with fresh independent [OrcaSlicer 2.5.4 for Mac](https://github.com/OrcaSlicer/OrcaSlicer/releases/tag/v2.5.4) CLI slices. The universal disk image matched the published SHA-256 and the app signature verified. The CLI ran on Apple silicon without network access. [A1Reference.py](tests/A1Reference.py) verified the same four STLs and three expanded profiles as the Linux capture. Each CLI invocation used one STL, the machine, process and filament JSON files, `--arrange 1 --slice 0` and a private data directory.

| Model | Layers | Filament (mm) | M73 updates, iPad / Mac CLI / Mac GUI | M204 differences from GUI |
| --- | ---: | ---: | ---: | ---: |
| Cube | 100 | 1176.51 | 88 / 89 / 89 | 279 |
| Pyramid | 98 | 565.34 | 82 / 83 / 82 | 301 |
| Step | 100 | 1000.73 | 89 / 89 / 88 | 343 |
| Hollow | 100 | 1276.54 | 90 / 90 / 91 | 506 |

The iPad and Mac CLI agreed exactly on heights, filament, normalized motion and all commands outside M73, M201 and M204. All layer notices were sequential. The CLI reduced X/Y and travel to 6000, emitted T12000 and reached S10000. Effective settings differed. The [Mac reference](tests/a1-mac-2.5.4.json) is separate from Linux. The iPad missed all four Linux motion digests and Pyramid differed by 0.06 mm of filament. Run `python3 -B tests/A1MotionChecks.py --mac Cube Cube.stl Cube.gcode.3mf` from this directory. The motion check cannot clear warnings.

For the independent 2.5.5 GUI comparison, pass both companion archives to [check_exports.py](check_exports.py) with `--desktop-version 2.5.5 --desktop-kind gui --check-templates` and add `--expect-timelapse` on Pyramid. All eight archives had matching checksums, byte-identical payloads and 1000C001. Both Pyramid archives preserved 10018003 and 1000C003. After aligning commands without M73, four startup T12000 and 1,425 shared S10000 commands corresponded to T9000 and S9000 on iPad. This accounts for every M204 difference via the [A1 acceleration guard](a1-acceleration.patch). The 46 G1 differences remain visible. Neither GUI nor CLI results authorize printing.

All three sets matched the pinned startup, shutdown and 398 layer scripts. No object XY violation was detected. Conditional parking, probe and heater behavior still require firmware review. The 65 °C bed exceeds the 45 °C threshold on all four models. All comparisons returned review.

## Independent A1 comparison on 2026-12-29

**Review required for all four pairs.** The [evidence](tests/a1-desktop-2.5.4.json) records input hashes, command groups, progress and warnings. This was an offline Linux x86-64 functional comparison. No performance or device claims follow from these runs.

- Ran the [official Ubuntu 24.04 x86-64 AppImage](https://github.com/OrcaSlicer/OrcaSlicer/releases/tag/v2.5.4) in a network-isolated environment after checking its published SHA-256. The release tag resolves to engine commit 74449c73. The bridge used measure.cpp with cached host objects and the staged GCode.cpp from 2bf39a6a. No full rebuild.
- Used identical STLs, the A1 0.4 preset, Textured PEI, Bambu PLA Basic, 0.20mm Standard, 15% Gyroid and no supports. The CLI loaded the expanded machine, process and filament JSON from the existing fixture set and arranged one STL per invocation. The host resolved the same profiles through the bridge at (128, 128). All five embedded machine templates matched the catalog on both sides.
- Recheck each pair with `python3 -B ipad/orcapad/check_exports.py --host HOST_FILE --desktop DESKTOP_FILE --check-templates`. Exit 1 preserves the review flags. The files are diagnostic only.

| Fixture | Layers | Filament on each side (mm) | Motion comparison | M73 progress updates, host / desktop |
| --- | ---: | ---: | --- | --- |
| Cube | 100 | 1176.51 | Exact | 88 / 89 |
| Pyramid | 98 | 565.40 | Exact | 82 / 83 |
| Hollow | 100 | 1276.54 | Exact | 90 / 90 |
| Step | 100 | 1000.73 | Eight differing moves | 89 / 89 |

All 398 layer notices per side were sequential. Layer heights matched. On Step, eight of 10,154 G0–G3 lines differed on the top surface of layer 50 (maximum 0.001 mm in X or Y and 0.00001 mm in E). Linking the original LayerRegion object instead of the staged one restored the desktop motion digest. Keep the modifier coverage fix pending a narrower regression check. No tolerance was applied to the comparison.

The [CLI printer-change check](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/OrcaSlicer.cpp#L3282-L3333) reduces X, Y and travel acceleration to 6000 using BBL/cli_config.json. The reference profile has 12000 for X/Y and 9000 for travel. The CLI emitted M201 X6000 Y6000 but also M204 T12000 and S10000. The bridge retained the profile M201 settings and capped shared and travel acceleration at 9000. Progress timing differs. The effective settings are not identical.

On Cube the 100 conditional blocks agreed after excluding M73 progress notices. X-48.2 is in the timelapse template. X261 Y250 and G39 S1 occur at layer three. G39.3 S1 occurs on the next 97 layers. These are template observations only. Firmware behavior remains unverified. All host cases raised 1000C001 (65 °C bed, 45 °C threshold). Pyramid also raised 10018003 and 1000C003. No printer connection or physical test.

### Single-region correction

Restrict the extra fill-boundary clipping from the #18530 backport to layers with multiple regions. On a single-region layer, the extra intersection and union changed contour rounding. Relinking just the corrected LayerRegion object into the cached Linux test harness restored all eight Step moves. The 47 geometry checks passed, including the modifier boundaries. All four corrected slices matched the recorded desktop motion and remaining command digests after separating M73, M201 and M204. Layer heights and filament totals still matched.

Run `python3 -B tests/A1MotionChecks.py Step Step.stl plate_1.gcode.blocked` from this directory with the corresponding fixture and host result. The test uses the original desktop digests in [the comparison record](tests/a1-desktop-2.5.4.json). It failed on the previous Step result and rejected a Cube STL supplied as Step. A match does not resolve acceleration, progress timing, conditional XY or thermal review. No export clearance or device result.

### A1 acceleration controls

The same Linux host and independent 2.5.4 CLI sliced the 20 mm Cube with temporary copies of the reference profiles. Both entries of each modified machine limit were set to 6000 mm/s². No original preset or exported command was edited.

| Machine limits set to 6000 | Process travel | Host / desktop M204 T | Peak shared S, host / desktop | M73 updates, host / desktop |
| --- | ---: | --- | --- | --- |
| X, Y, travel | 10000 | 6000 / 12000 | 6000 / 10000 | 90 / 89 |
| X, Y, travel, extruding | 10000 | 6000 / 6000 | 6000 / 10000 | 90 / 90 |
| X, Y, travel, extruding | 6000 | 6000 / 6000 | 6000 / 6000 | 90 / 90 |

The [desktop writer](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCodeWriter.cpp#L162-L166) clears travel limits for flavors without separate travel acceleration. In the middle control, the CLI emitted 278 M204 S10000 commands. The guarded bridge emitted none. Changing only process travel to 6000 removed all 278. In the last control all executable command digests agreed including M73, M201 and M204. Both outputs had 100 layers and used 1176.51 mm of filament. Other exported settings still differed.

Use `python3 -B tests/A1MotionChecks.py Cube Cube.stl plate_1.gcode.blocked --aligned-cube` for the last control. Both files passed. The middle control correctly failed for process travel on both sides and for the desktop command stream. The ordinary reference audit still flags changed machine limits, conditional XY and thermal review. This diagnostic profile cannot establish stock A1 parity.

### A1 conditional layer scripts

The pre-acceleration-fix host Cube, a retained sliced 3MF and its plain readback each matched 100 of 100 template blocks. Each contained 100 X-48.2 parks, one X261 Y250 position followed by G39 S1 on layer 3 and 97 G39.3 S1 commands from layer 4. The three normalized block streams matched after separating progress updates. The host Cube also matched the independent desktop motion and non-M73/M201/M204 digests. The older M204 and temperature findings remained visible.

[OrcaSlicer 2.5.4](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode.cpp#L3964-L3980) uses projected objects and the first-layer hull to select the detection-zone branch. The parser checks branch consistency without executing embedded scripts. Tests covered both branches and changed commands inside a sliced archive with the original embedded profile intact. This is source and file evidence only. The firmware's decision to execute these commands and actual travel beyond the printable area remain unverified.

### A1 material and cooling

The retained Linux Cube had 1154.76488 mm of positive layer XY extrusion, 9.871 mm on the startup calibration line and 11.871 mm in a second line under the extrude calibration flag. Together these round to the [2.5.4 footer](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode.cpp#L3264-L3290) of 1176.51 mm. The conditional line may be skipped. This check excludes stationary purge commands.

The file had 201 retractions and 200 restores, ending retracted by 0.8 mm. Split wipes reached 0.80001 mm within the accumulated five-decimal rounding interval. Part cooling was off during first-layer deposition, later reached PWM 255 and ended at zero. The separate archive and its plain readback agreed at 1177.36 mm with 212 retractions and 211 restores. These older files still flag M204, conditional movement and thermal review. No physical measurements.

### A1 startup and shutdown

Linux x86_64, 2026-12-30. The retained Cube, its earlier [material controls](#a1-material-and-cooling) and three new small diagnostics matched the 439 startup and 120 shutdown commands of the pinned machine templates. The new runs used the cached ABI 45 host library with the current GCode and LayerRegion objects. Source STL digests, layer counts, filament totals, ordered motions and commands outside M73/M201/M204 matched the [independent desktop capture](tests/a1-desktop-2.5.4.json). No fresh desktop or device build was used.

| Fixture | Matching layer blocks | Filament (mm) | Retractions / restores | Peak deposition PWM / final PWM |
| --- | ---: | ---: | ---: | ---: |
| Cube (retained) | 100 | 1176.51 | 201 / 200 | 255 / 0 |
| Pyramid | 98 | 565.40 | 187 / 186 | 255 / 0 |
| Step | 100 | 1000.73 | 203 / 202 | 255 / 0 |
| Hollow | 100 | 1276.54 | 343 / 342 | 255 / 0 |

All ended retracted. Both heaters had unconditional final-layer shutdown commands. The first-layer requests were 220 °C at the nozzle and 65 °C at the bed. The H parameter of M109 S220 H300 was checked separately from S. The conditional wait, conditional XY and calibration, 1000C001, and the known desktop acceleration differences still require review. The retained pre-fix Cube also preserves the original M204 violations. The fresh runs had no M204 limit findings.

Pyramid also raised 10018003 and 1000C003. The [pinned processor](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode/GCodeProcessor.cpp#L8505-L8515) emits both for unsupported traditional timelapse. The [bridge](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/Bridge/engine-cxx/orca_bridge.cpp#L8624-L8632) maps both levels to critical. Neither was suppressed. All test outputs remained diagnostic only.

### Desktop Pyramid archive on 2026-12-30

The [2.5.4 Ubuntu 24.04 x86-64 AppImage](https://github.com/OrcaSlicer/OrcaSlicer/releases/tag/v2.5.4) matched the published SHA-256 `aea86c5739040cec064a9e39b60ed3ac2eaa9e8955d2f5a72a2dc021cb91f594`. The extracted CLI ran in an isolated network namespace with temporary runtime libraries. Use the same expanded A1 inputs as above and add `--export-3mf Pyramid.gcode.3mf` to the single Pyramid slice. Its compressed plate matched the standalone desktop G-code byte for byte. The C++ archive reader recovered both the toolpath and the [original report](tests/DesktopPyramid.xml). No G-code is stored in this fixture.

The Linux host used the cached engine and bridge with the current staged GCode.cpp and the original single-region layer implementation. The host runner quarantined the result after all three critical warnings. Both outputs matched the [Pyramid motion reference](tests/a1-desktop-2.5.4.json) across 98 layers and 565.40 mm of filament. All five templates matched. The comparison still returned `review`.

| Diagnostic | Patched host | Desktop archive |
| --- | ---: | ---: |
| M204 T / peak S (mm/s²) | 9000 / 9000 | 12000 / 10000 |
| M73 updates | 82 | 83 |
| M73 layer notices | 98 | 98 |
| Warning codes | 1000C001, 10018003, 1000C003 | 1000C001, 10018003, 1000C003 |

M201, M204 and M73 differed. The older retained host file predates the A1 correction. It still requests T12000 and S10000. The corrected host stays within the 9000 travel limit. Conditional XY moves, heater and firmware behavior and thermal review remain open. The archive reports a blank printer ID and warning levels 3, 2 and 3. These levels use desktop archive semantics. Neither the XML nor the motion check grants export approval.

### Sliced plate readback

On 30 December 2026 the independent desktop CLI model inspection (`--info`) returned -6 for the retained host Cube and its own `--min-save` Pyramid. The full Pyramid with geometry returned 0. Both [desktop sliced-file export](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/Plater.cpp#L19703) and [CLI minimal export](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/OrcaSlicer.cpp#L8434-L8437) use SkipModel. Model inspection cannot verify a geometry-free toolpath archive.

The [reader comparison](tests/PlatePackageChecks.cpp) used the original pinned load_bbs_3mf and the iPad archive reader on Linux. Both extracted byte-identical copies of the respective standalone G-code. The toolpath reader indexed 100 layers and 44,012 segments on the retained host Cube. Both desktop Pyramid variants had identical layer indexes covering 98 layers and 23,413 segments. A mismatched standalone file and an existing destination were rejected. Actual desktop GUI opening and iPad rendering remain unverified.

### Pyramid X/Y control

On 30 December 2026 a temporary copy of the A1 0.4 nozzle preset used 6000 instead of 12000 for both entries of machine_max_acceleration_x and machine_max_acceleration_y. Travel stayed at 9000, extruding at 12000 and process travel at 10000. No catalog or G-code changes were made. The stock host emitted 82 progress updates. The control matched the desktop M201 and M73 command groups exactly, with 83 progress updates and 98 layer notices. Only M204 still differed among the command groups. Both host files retained identical guarded M204 output and all three warnings.

From this directory use `python3 -B tests/A1MotionChecks.py Pyramid ../Pyramid.stl HOST_FILE --pyramid-profile stock` or `--pyramid-profile xy-control` with the respective quarantined host file. Both passed. The retained pre-fix host file failed the stock check for M73 and M204. Testing stock output against the control also failed as expected. The X/Y control isolates the timing difference on this fixture. It does not justify replacing the stock limits or removing export review.

### A1 desktop profile and emitted limits

At the pinned 2.5.4 revision the [desktop Plater](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/Plater.cpp#L11458-L11462) and the [offline bridge](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/Bridge/engine-cxx/orca_bridge.cpp#L8924-L8939) both request the full print configuration with extruder expansion disabled. [PresetBundle](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/PresetBundle.cpp#L5744-L5752) applies the edited printer preset. The stock A1 normal-mode X/Y/travel settings are 12000/12000/9000 mm/s². The [CLI printer-change branch](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/OrcaSlicer.cpp#L3282-L3333) can reduce these to 6000/6000/6000. The source trace does not establish what a running desktop GUI wrote.

The offline comparison now reports `acceleration_mm_s2` for each input. A numeric signature describes the declared profile only. Initial values come from M201 X/Y and M204 T before the first movement or homing command. Peak shared S covers the entire file. A missing startup limit or a mismatch with the declaration requires review even if both files are identical. All four retained pre-fix files declared 9000 travel but emitted T12000 and reached S10000. No preset values or toolpaths were changed.

### Stock A1 slice and package regression, 2026-12-30

Linux x86-64, cached ABI 45 host library with staged bridge packaging, LayerRegion, GCode, GCodeProcessor, SeamPlacer and BeltTransform units. This is a focused integration test. The independent reference is the [recorded 2.5.4 Linux CLI run](tests/a1-desktop-2.5.4.json). No new GUI or iPad output was available.

```sh
# From ipad/orcapad with the existing Linux host prerequisites and archive
work=$(mktemp -d)
bash link-host.sh "$work/plate" --a1-package
python3 -B tests/A1Reference.py "$work/stock" --host-test "$work/plate"
```

All four STL and three expanded input profile hashes matched. All four fresh host exports matched desktop motion and command digests excluding M201, M204 and M73, layer counts and filament totals. The separate layer-height comparison is recorded above. The original profiles were unchanged.

| Model | Layers | Host / CLI M73 updates | Host sliced plate result |
| --- | ---: | ---: | --- |
| Cube | 100 | 88 / 89 | 44,699 segments |
| Pyramid | 98 | 82 / 83 | Withheld for 10018003 and 1000C003 |
| Step | 100 | 89 / 89 | 36,450 segments |
| Hollow | 100 | 90 / 90 | 45,562 segments |

- The patched host emitted M201 X12000 Y12000, M204 T9000 and peak S9000 mm/s² for all four. The [CLI reduction](#a1-desktop-profile-and-emitted-limits) changes the machine profile. The stock CLI writer also emits T12000 and S10000. Equal counts of M73 updates do not imply equal timestamps. Keep the existing guard. Capture independent GUI files with stock settings before drawing conclusions about the desktop UI.
- Startup including G29, shutdown and all 398 optional layer blocks matched the A1 templates. Conditional heater and filament state, firmware decisions, X−48.2 parking, X261 Y250 probing and G39 remain review items. No commands were sent.
- For the three packages, wrong-plate and wrong-length requests failed. Both the original 3MF loader and iPad reader returned the exact standalone bytes. The local archive checksum, layer ranges, outside flag and the single original level-3 thermal record were verified. Pyramid produced quarantined diagnostic G-code only. No local Pyramid package was authorized.
- [GCodeProcessor](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode/GCodeProcessor.cpp#L8451-L8466) checks the highest nonzero bed target against each used filament's nonzero vitrification setting, including equality. Bambu PLA Basic on Textured PEI requests 65 °C for the initial and subsequent layers and inherits 45 °C. All four reported 1000C001. [Plater](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/Plater.cpp#L8562-L8564) describes clog risk in an enclosure. [MainFrame](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/MainFrame.cpp#L2062-L2080) checks plate readiness separately. Preserve the warning and review the actual enclosure. This evidence does not establish print safety.

### Pyramid local export and readback after timelapse review

On 2026-12-30 the [local file fix](https://github.com/michl4488/OrcaSlicer-iPad/commit/f9e9e6ff94a35de589d32b41ada52afca13ce281) superseded the withheld Pyramid result above. [GCode.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode.cpp#L8241-L8246) flags the layer-end fallback for traditional timelapse on an i3 printer. [GCodeProcessor.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode/GCodeProcessor.cpp#L8505-L8515) emits two records for one surface-quality issue, including the A-series compatibility record. The bridge maps both to critical. Desktop checks plate readiness separately. The client now requires acknowledgement for this exact pair before saving either local format.

With the same cached Linux integration test as above, run `python3 -B tests/A1Reference.py "$work/pyramid" --host-test "$work/plate" --model Pyramid` after linking the updated harness. The real host run yielded 98 layers, 23,413 preview segments and 565.40 mm of filament. All lines except the generator header matched the previously quarantined host file. The stock motion regression and stale-job checks passed. The original 3MF importer and iPad reader returned byte-identical G-code. The three message, level and code tuples matched [DesktopPyramid.xml](tests/DesktopPyramid.xml) exactly (1000C001 level 3, 10018003 level 2, 1000C003 level 3). The host harness exercises the archive writer and readers. Verify the SwiftUI acknowledgement separately on the Simulator. Thermal and firmware review remain open.

### A1 command and archive review after the Pyramid fix

Read-only review of the four retained Linux host exports and their sliced archives against the recorded 2.5.4 CLI digests. Motion and commands excluding M73, M201 and M204 matched on each fixture. The single-plate checks recovered identical bytes and the expected warnings. No GUI or Simulator files were available.

| Model | Host / CLI M73 updates | Initial minutes on both | Host G0–G3 moves before P100 R0 | G29 X/Y origin and square side (mm) |
| --- | ---: | ---: | ---: | --- |
| Cube | 88 / 89 | 19 | 11984 | 116, 116 · 24 |
| Pyramid | 82 / 83 | 17 | 8071 | 116.05, 116.05 · 23.9 |
| Step | 89 / 89 | 19 | 10395 | 116, 116 · 24 |
| Hollow | 90 / 90 | 20 | 14115 | 116, 116 · 24 |

All four host streams started at 0% before motion and ended at 100% after the final move. The recorded CLI summary lacks individual update positions. Compare fresh files with [the Mac commands](../MAC_HANDOFF.md#close-008-offline) to locate the first change in section, move count, percent or estimated minutes. Equal counts cannot establish equal timing.

The inherited A1 normal limits matched the seven Swift and Python values. M201 X/Y/Z/E are 12000/12000/1500/5000 and M204 P/R/T are 12000/5000/9000 mm/s². Shared S uses the lower print and travel ceiling. Check both stock and declared values even when a modified profile agrees with its commands.

All 398 template blocks matched, including 398 conditional parks, four probe positions and 394 G39.3 commands. The [processor](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/libslic3r/GCode/GCodeProcessor.cpp#L6920-L6934) uses whole-degree S targets. All four files reached 65 °C against 45 °C with one 1000C001 record each. Separate R waits still require independent review. Calibration, heater, filament and off-bed branches depend on firmware. No execution or print safety is inferred.

### Sliced plate metadata and warning integrity

- [Pre-save check](https://github.com/michl4488/OrcaSlicer-iPad/commit/00c869ecc2a9416960ce54be65e4fd2418ea537f). [Linux CI](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52770041508) passed with the original desktop Pyramid XML and negative cases for warning identity, severity, bounds and plate count. The live iOS export sheet remains untested.
- [Bambu catalog lookup](https://github.com/michl4488/OrcaSlicer-iPad/commit/7fb64f1ed378d8229f8c3fb3f56208bd1186e80c). The staged lookup matched all 100 pinned entries in an isolated C++ test. Unknown, already translated and non-Bambu IDs passed through. The cached host library with the staged A1 objects reopened Cube, Step, Pyramid and Hollow. Compared with their previous outputs, only the tray ID changed among the inspected report fields. Raw G-code matched except for the generator line. For PLA Basic the report now uses GFA00 while the Orca profile keeps OFoiVqVM. [Linux CI](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52771734333) and [ShellCheck](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/52771734210) passed.
- [Layer assignments and weight](https://github.com/michl4488/OrcaSlicer-iPad/commit/4ad802498f0717204b6ebe9840315a89ae080fe6) follow [PartPlate.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/74449c731fb5ebcbb13dd950aa2016feef83a76c/src/slic3r/GUI/PartPlate.cpp#L8570-L8590). A separate bridge-only relink against the cached Linux engine (`link-host.sh --package`, Pyramid reference input) verified report serialization and readback, not the patched acceleration logic. The [desktop report](tests/DesktopPyramid.xml) matched slot 0 on layers 0–97, empty slots on 98–99, 1.71 g, plate bounds and all three warnings. Both readers recovered 98 layers and 23,413 preview segments were reported. Filament color, time prediction and printer model ID differed. No settings were adjusted.

For a fresh comparison use the [Mac procedure](../MAC_HANDOFF.md#close-008-offline). Check each raw file against its own archive. The comparator reports differing field names without printing private values. The final combined build, GUI comparison, conditional firmware decisions and print safety remain open.

### A1 acceleration and conditional motion · 1 January 2027

At `11711e70`, the 2.5.5 CLI controls in `OrcaPad-255-Review.SWAYEezI` were read with `inspect_input` and the A1 templates. The last row is a fresh macOS 2.5.5 GUI slice, checked directly in the exported text. Numbers are one-based file lines. L0 denotes startup. Each column gives the first relevant occurrence in the indicated section.

| Input | M204 T L0 | M109 S220 conditional L0 | Park L1 | M204 S10000 L2 | X261 Y250 / G39 S1 L3 |
|---|---:|---:|---:|---:|---:|
| Cube CLI | 754 | 944 | 1430 | 1600 | 1909 / 1911 |
| Step CLI | 754 | 944 | 1430 | 1601 | 1910 / 1912 |
| Hollow CLI | 754 | 944 | 1453 | 1698 | 2135 / 2137 |
| Pyramid CLI | 754 | 944 | 1430 | 1599 | 1909 / 1911 |
| Pyramid GUI | 766 | 956 | 1442 | 1610 | 1920 / 1922 |

The CLI reduced declared X, Y and travel to 6000 mm/s². GUI travel remained 9000. Both emitted T12000 at startup and shared S10000 during printing, above both travel ceilings. P12000 and R5000 match their separate limits. The CLI reduction alone cannot explain the GUI overrun. Firmware handling remains open.

The conditional timelapse park at X−48.2 and head detection at X261 exceed the nominal 0–256 mm plate. G39 leaves the resulting position unknown. These are script paths. Pyramid GUI leveling separately requests G29 A1 X116.05 Y116.05 I23.9 J23.9 at line 1262. Conditional nozzle waits and calibration require firmware review. M190 S65 at line 1256 exceeds the 45 °C material threshold and accounts for 1000C001. The four CLI audits also found a 65 °C S peak and no bed R target.

The GUI Standard preset emitted grid infill. The reference requires gyroid, so the strict reader stopped at `sparse_infill_pattern`. Keep the GUI result as a stock control. A matched comparison requires the same infill on both platforms.

### Pyramid iPad files and desktop comparison · 1 January 2027

The supplied iPad pair and the later Desktop 2.5.5 GUI pair each passed ZIP integrity, plate checksum and a byte-for-byte comparison of the standalone file with plate 1 in its archive. Each archive reports one plate within bounds and exactly these warnings: `1000C001` (3), `10018003` (2) and `1000C003` (3), with the expected message identifiers. The iPad plate payload is 408,580 bytes. Both use the A1 0.4 nozzle, Bambu PLA Basic, Textured PEI, 0.20mm Standard, Traditional timelapse and 98 matching layer heights. The later Desktop pair uses 15% Gyroid and the iPad pair uses 15% Grid. The strict comparison stops at the iPad infill setting. For the individual file audits, the checker was run with the expected infill set to the actual pattern of each file in memory.

| Check | iPad Grid | Desktop Gyroid |
|---|---|---|
| Startup travel acceleration, profile limit 9000 mm/s² | `T9000`, line 766, startup | `T12000`, line 767, startup |
| Peak shared acceleration, profile limit 9000 mm/s² | `S9000`, first at line 1610, layer 2 | `S10000`, first at line 1611, layer 2 |
| Separate print and retract acceleration | `P12000 R5000`, line 766 | `P12000 R5000`, line 767 |
| Conditional park and head detection | X−48.2 at line 1442, layer 1. X261 Y250 and `G39 S1` at 1920 and 1922, layer 3 | Same commands at 1443, 1921 and 1923 |
| Startup leveling and conditional nozzle wait | `G29 A1` at 1262. Conditional `M109 S220` at 956 | Same commands at 1263 and 957 |
| Bed target | `M190 S65` at 1256, with a 45 °C filament threshold and no R target | Same command at 1257, with the same threshold and no R target |

The iPad acceleration commands meet the declared travel ceiling, consistent with the staged A1 cap. The stock Desktop commands exceed it. The parks and head detection extend past the nominal plate, and the final position after `G39 S1` remains unknown. Firmware behavior in the conditional branches and the thermal review remain open. No printer connection or job was used.

### Pyramid iPad and desktop timelapse exports · 1 January 2027

The supplied `ipadPyramid.gcode` and `desktop.gcode` each match their own archive's `Metadata/plate_1.gcode` byte for byte. The two stored MD5 checksums match. Both files report OrcaSlicer 2.5.5, 98 layers and Traditional timelapse (`timelapse_type=0`). Both archives retain `10018003` (level 2), `1000C003` (level 3) and `1000C001` (level 3). The bed target is 65 °C in both files against the profiles' 45 °C threshold.

All 98 conditional timelapse blocks match after excluding comments and `M73` progress commands. Each includes the park at X−48.2 and `M971 S11 C11 O0`, gated by `timelapse_record_flag`. A physical recording and the printer's handling of conditional motion remain unverified.

The iPad emits `M204 P12000 R5000 T9000` at line 766 and first emits `M204 S9000` at line 1610. The desktop emits `M204 P12000 R5000 T12000` at line 767 and first emits `M204 S10000` at line 1611. Both profiles declare 9000 mm/s² for travel. The iPad uses 15% grid infill and reports 17m15s and 1.75 g. The desktop uses 15% gyroid and reports 17m14s and 1.71 g. This pair supports the timelapse comparison and has different infill toolpaths.

`check_exports.py` stops because the iPad footer reports two filament slots (`577.21, 0.00`) and the reader expects a single number. The archive, warning and timelapse results above come from a direct read-only comparison of the supplied files.

### Pyramid Gyroid comparison · 1 January 2027

The supplied `ipadPyramid-4` exports and the Desktop 2.5.5 GUI pair use 15% Gyroid and Traditional timelapse. The unmodified checker ran with both companion archives, `--expect-timelapse` and `--check-templates`. Both archives passed ZIP and plate checksum checks and contained byte-identical copies of their respective standalone files. Each report contains one plate within bounds and the expected warning records `1000C001` (3), `10018003` (2) and `1000C003` (3). Motion commands, all 98 layer heights, 565.34 mm of filament and all 98 template blocks matched.

The command differences are confined to `M73` (progress) and `M204` (acceleration). Both files emit 180 progress commands. The first progress difference is at update 4, after 37 moves on iPad and 36 on Desktop, at 9% and 15 minutes remaining in both files. Of 801 acceleration commands, the staged iPad cap changes startup `T12000` to `T9000` at line 767 and 300 shared updates from `S10000` to `S9000`, first at line 1611. Both keep `P12000 R5000`. The differing serialized setting names are `extruder_ams_count`, `extruder_nozzle_stats`, `wipe_tower_x` and `wipe_tower_y`. The prime tower is disabled in both files. The only differing plate report field is the prediction, 1035 s on iPad and 1034 s on Desktop.

The checker returned `review` (exit 1). The iPad requests travel and shared acceleration within the declared 9000 mm/s² ceiling. Desktop exceeds it. Both files still contain the conditional nozzle wait at line 957, the Timelapse park at line 1443 and head detection at lines 1921–1923. Both request 65 °C at the bed against the 45 °C filament threshold. Firmware behavior and the thermal review remain open.

### A1 Textured PEI profile check

The expanded `Bambu PLA Basic @BBL A1` preset from the pinned 2.5.5 catalog specifies 65 °C for both the first layer and subsequent layers on Textured PEI, and a 45 °C vitrification threshold. The Gyroid exports from iPad and Desktop serialize those same three values and contain a maximum bed S target of 65 °C with no bed R target. Both archives preserve `1000C001` at level 3. This accounts for the warning directly from the stock profile and the emitted commands. The physical response to the conditional Timelapse paths remains to be observed.
