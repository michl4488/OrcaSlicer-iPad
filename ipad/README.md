# iPad Orca · Experimental community port

iPad Orca · Project Founder & Maintainer — **michael neumeier** · [Credits](AUTHORS.md)

**For iPad Orca 0.0.8 (build 10), [generate the signing project](orcapad/README.md#generate-the-signing-project) on a Mac.** This is the active SwiftUI client with OrcaSlicer 2.5.5. Run `bash ipad/orcapad/build.sh doctor` after initializing both submodules to check the Mac without compiling. See [Personal Team signing and device checks](orcapad/README.md#signing-and-device-checks). The earlier Xcode project, engine checks, desktop measurements and setup instructions below document the 0.0.3 prototype. Keep them for regression testing.

This is an independent AGPL v3 port. The desktop application remains unchanged.
[German setup](README.de.md) · [Prototype baseline](https://github.com/OrcaSlicer/OrcaSlicer/tree/70c9b1616166ebc3c307f94859e8b5a7bdce2d16)

## Release criteria and printer support

- 0.0.x covers experimental prototypes. The active offline build targets 0.0.8, build 10.
- [0.1.0](ROADMAP.md) requires offline G-code export and a successful physical print on a Bambu Lab A1 using Bambu PLA Basic. The first [A1 cube print](DEVELOPMENT_STATUS.md#first-a1-print) succeeded. Touch and Pencil checks remain open.

Aim for vendor-independent FDM/FFF support including custom printer profiles.
The A1 is the first reference machine. The prototype still hardcodes its
256 mm envelope. Move dimensions, firmware dialect and machine sequences
into profiles before adding other printers. Track offline export, network
transfer and monitoring separately for each model.

## First printing milestone

Slice a closed, support-free STL locally on an M1 iPad and save single-color
G-code to Files with networking disabled. Start with a Bambu Lab A1,
0.4 mm nozzle, textured PEI plate, Bambu PLA Basic and 0.20mm Standard.
No AMS changes, remote printing or Bambu Cloud account required.

**Historical prototype output** — iPad Orca 0.0.3 uses selected upstream
slicing functions and Clipper2. Wall centerlines are estimates. That prototype does not produce printable G-code. See the [host diagnostics](orcapad/HOST_RESULTS.md) for the current engine and its open warnings.

## Install and test the 0.0.3 prototype on an iPad

1. On a Mac, download and extract this repository. Keep the entire `ipad` directory together. Use a version of Xcode that supports the connected device. The deployment target is iPadOS 17 or later.
2. Open **iPadOrca.xcodeproj**. Xcode loads the local package from `iPadOrca.swiftpm/Core`. Swift Playgrounds is optional.
3. Under **Targets → iPadOrca → Signing & Capabilities**, select your team. For personal testing you can use a Personal Team. Replace `org.example.ipadorca` with your own unique bundle identifier.
4. Connect your iPad, trust the Mac and enable Developer Mode if prompted. Select the iPad as the run destination and press **Run** (⌘R).
5. In **Prepare**, tap **Load test pyramid**. Keep the A1 0.4 mm nozzle and **0.20mm Standard @BBL A1** selected. Tap **Slice plate**. Rotating the camera does not change model orientation.
6. In **Preview**, select layer 50 of 100. Expect a section height of 9.900 mm, a print height of 10.000 mm and an area of 102.010 mm². Toggle contours, wall centerlines and the cyan Gyroid lines independently. Use **Import → Import STL** to repeat the test with `Pyramid.stl`.

## Preview limits

Use a closed, consistently oriented binary or simple ASCII STL in millimeters. The ASCII reader expects complete solid blocks, finite facet normals and three vertices in each outer loop. The current limits are 32 MiB, 500,000 triangles and 256 mm per axis. The mesh must have two oppositely oriented faces per edge. There is no automatic mesh repair or collision check. The preview limits potential intersections to 100,000 per plane and 12 million overall, with up to 3 million output points.

The 29 A1 processes for four nozzle sizes supply layer heights, widths and wall counts. Sections use the midpoint of each layer relative to the model base. Print height is the upper boundary. Under **Quality → Precision**, enable **Precise Z height** to let Orca adjust the final layers where possible. It defaults to off. Estimated walls covers only the wall loops. Estimated material shows the volume of all generated paths for the selected layer and the whole model, including hidden features. The flow calculation uses each actual layer thickness. Very narrow sections may contain no wall. Supports, extrusion, 3MF, AMS and network printing remain outside this build.

**Quality → Precision → Precise wall** defaults to on. Under **Quality → Walls and surfaces → Walls printing order**, only **Inner/Outer** uses this adjustment. The setting affects the distance from the outer wall to the first inner wall in the preview. For two-wall presets, this menu also controls the wall order in the travel preview.

The A1 Standard shell preview applies up to 0.075 mm of elephant foot compensation on the first layer. Walls move inward and openings expand. Narrow webs limit the correction for their entire island. The original model outline and section area stay visible. This [restricted implementation](validation/DESKTOP.md#first-layer-compensation) skips diagonal or complex islands and wall-only previews.

For small isolated features, the classic wall preview can reduce the outer line width. It tests each island separately, subtracting its holes. The A1 0.20 mm Standard test pyramid uses a reduced outer line on layers 97 and 98. Layers 99 and 100 have contours only. This is the classic generator's narrow-loop rule with **Detect thin wall** off. Medial-axis lines and variable-width Arachne paths remain unsupported.

## Solid surfaces

Select **0.20mm Standard @BBL A1** with the 0.4 mm nozzle. **Strength → Top/bottom shells** shows the profile values. Import **Cube.stl** and slice the plate. On the 20 mm cube, layers 1–3 show the bottom in pink, 4–95 show Gyroid at the default 15%, 96 shows a red internal bridge and 97–100 show the top in green. Layer 95 adds a purple support rim. Layer 100 has a single outer wall. Tap the legend to hide or show lines. Setting sparse density to zero keeps the shells. When sparse fill is enabled, internal islands of 15 mm² or less merge into the purple solid regions before the half-spacing inset.

The preview uses Orca's original solid spacing adjustment and rounded rectangle flow. Its own clipping pass orders open lines across each island, alternating 45° and 135°. The A1 profile specifies Monotonic below and Monotonic line above. The bottom uses first-layer spacing and the profile’s 25% wall overlap. Internal and bottom strokes can join on the same straight contour edge. Around holes the preview groups adjacent rows by their unique overlapping neighbors and stops each run at a split or merge. Final top strokes stay separate. The single-wall rule applies only on the last plane of a multi-layer model. Partial ledges, full region chaining and gap fill remain open.

With Gyroid enabled, the preview identifies dense areas above sparse fill, adds a support rim where possible and draws bridge passes at 0.45 mm spacing. It estimates the direction from the underlying Gyroid using Orca's angle vote. The [desktop comparison](validation/DESKTOP.md#internal-bridges) measures a 1.3° direction difference on the lower step. Partial bridge ends can extend toward underlying Gyroid inside the connected fill region. The support rim and reach still differ from desktop. The 1 mm minimum roof thickness can add layers when Precise Z shortens the last layers. SliceKit callers opt in with `solidShells: true`.

## Sloped walls

Open **Pyramid.stl** and select layer 50. The purple solid band follows the slope around the cyan Gyroid core. The last mixed layer is 68. Layer 69 shows an internal bridge. Layers 70–88 have solid fill only between the walls. Layers 89–98 retain wall paths, and the last two sections contain contours only.

The A1 preview intersects neighboring fill areas using the wall thickness and overlap. It reserves a solid band under a sloping wall even at zero sparse density. A narrow, continuous band can use a single concentric path. The path explicitly returns to its first point. Compact tips use a minimum bead width estimate. The desktop variable-width generator, full bridge handling and exact seam placement remain outside this preview.

## Gyroid preview

For **0.20mm Standard @BBL A1** with the 0.4 mm nozzle, **Strength → Infill** offers the standard Gyroid pattern at 0–40% in five-point steps. The app and pyramid report use 15% initially. This preview overrides the desktop preset's Grid pattern without changing the preset files. Other processes remain wall-only. Set the density to zero to disable the preview. SliceKit callers opt in with `gyroidPercent`.

The preview uses the original analytic wave functions from [FillGyroid.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/Fill/FillGyroid.cpp). It aligns waves to a common grid centered on the model, with the A1 preset’s 15% infill-wall overlap. It reserves three lower layers and five upper layers by intersecting nearby sections, excludes sparse regions of 15 mm² or less and leaves holes empty. The pyramid shows Gyroid on layers 4–68. The offline HTML viewer reports wall-only volume.

Adjacent wave ends can join along the same contour. The mobile implementation follows corners and checks clearance from trimmed wave segments, with a 20 mm join limit and end anchors up to four line spacings. Large layers keep separate waves when the estimated search work exceeds the preview budget. This is a subset of [Orca’s boundary algorithm](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/Fill/FillBase.cpp#L1744-L2099). The 154-point comparison tests individual wave periods. Separate regressions check cube wall clearance and five crossings, as well as the pyramid shell and sparse transition. See the [desktop comparison](validation/DESKTOP.md) for measurements and remaining differences.

## Layer travel

Select **Preview → Travel** on a two-wall preset. White dashed lines connect the end of one path to the start of the next. The distance covers the whole layer even if some features are hidden. The same toggle is available in the offline HTML report. Try the cube at layer 50.

The plan excludes contours and preserves wall winding. With two walls, **Inner/Outer/Inner** uses inner first on layer one and outer first thereafter. Bottom lines can reverse, while top lines keep their direction. The preview groups paths by role across the layer. It does not choose seams or account for obstacles, island order, retraction, or moves between layers. Dashed lines may cross holes. They never add material.

For Gyroid the planner uses Orca’s [exact chaining routine](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/ShortestPath.cpp#L101-L139) in groups of up to eight, starting from the preceding path. It keeps the existing order above 64 paths or if the combined route would be longer. When the next wall is known, a second pass includes the cost of reaching that fixed entry. Up to eight waves use the original exact recurrence with a destination cost. For 9–64 waves the preview compares nearest-next routes from both ends. A candidate must beat the original combined travel and stay within the unplanned in-layer distance. The result is a preview, with no printable output.

## Standalone engine build

See the [C++ build and dependency notes](engine/README.md) for running the separate library tests and targeting a physical arm64 iPad from Xcode. This experiment requires the upstream sources in the fork. The app can still be opened from the self-contained iPad folder.

## Join the project

Run these commands from the ipad directory with Swift 5.9+ and C++17.

    swift test --package-path iPadOrca.swiftpm/Core -c release -j 2
    swift run --package-path iPadOrca.swiftpm/Core -c release iPadOrcaCheck Pyramid.stl

On macOS with full Xcode, run `sh check-mac.sh` for an unsigned device build.
Open iPadOrca.xcodeproj, choose your own signing team and bundle identifier,
then select Load test pyramid and Slice plate. Expect 100 layers and a
102.01 mm² section at layer 50. Report SDK, device, build configuration
and actual output. Remove personal identifiers, credentials and printer codes.

## Work packages and acceptance tests

1. Verify the arm64 device build and measure runtime and peak memory.
2. Build the upstream FDM pipeline without desktop UI dependencies.
   Track dependencies, licenses and iOS-specific changes. Keep patches isolated.
3. Resolve full printer, process and filament presets including inherited
   settings and start/end templates. Compare resolved settings to desktop.
4. Integrate classic walls, solid surfaces, sparse infill, travels, retraction
   and extrusion via the upstream G-code writer. Exclude unsupported features
   explicitly. Do not generate printer commands from preview paths.
5. Compare a 20 mm cube and a hollow test part against desktop exports from
   the same revision and profiles. Check bounds, extrusion mode, temperatures,
   speeds, layer sequence, material use and start/end commands. Investigate
   differences before a supervised A1 test print. Record the results.

Keep Bambu networking optional. No proprietary plugin binaries are included.
Please submit focused changes with tests to the community fork, not upstream
by default. This initial prototype and documentation were AI-assisted.

## Estimate model material

The iPad preview shows nominal material in mm³. Changing layer visibility does not change the estimate. The model total is calculated once from the per-role engine volumes during slicing.

The local checker prints a model estimate with volume in mm³ by path role and lists in-layer travel separately. The optional JSON file contains each layer’s `estimatedMaterial` and `motion`. The latter includes generated path lengths by role in mm and an optional incoming straight link from the preceding layer with material. Each link uses the actual print heights and counts once toward total travel. The checker omits homing, retractions, obstacle avoidance and Z hops. These distances cannot predict print time.

Supply a known filament diameter to include nominal filament length in mm. For example, run the following from the ipad directory for the 1.75 mm Bambu PLA Basic reference.

    swift run --package-path iPadOrca.swiftpm/Core -c release -j 2 iPadOrcaCheck --filament-diameter-mm 1.75 Cube.stl cube.json

Without a diameter the estimate reports `filamentDiameterMM` in `missingInputs` and omits filament length. The material calculation counts the generated paths only. It excludes travel, purge and printer-specific flow corrections. See the [desktop comparison](validation/DESKTOP.md#model-material) for calibrated reference measurements.

## Reproduce the offline report

Run from the ipad directory. The JSON output overwrites the specified file.

    swift run --package-path iPadOrca.swiftpm/Core -c release -j 2 iPadOrcaCheck Pyramid.stl pyramid.json
    swift run --package-path iPadOrca.swiftpm/Core -c release -j 2 iPadOrcaCheck Cube.stl cube.json
    python3 validation/report.py pyramid.json iPadOrca-Test.html cube.json

Open the report locally in a JavaScript-enabled browser. The report checks all 100 pyramid sections against A(z) = (20 − z)². The cube check also verifies shell layers, spacing and direction. Without JavaScript the combined report shows cube layer 100. The report script accepts the pyramid JSON and optional cube JSON. The CLI accepts other STL files. Run `sh validation/check-cpp.sh` for the C bridge and sanitizer checks.

## Contributions and licensing

Use English for public documentation, release notes, issues and pull requests so contributors can review changes across languages. Translations are welcome alongside the English original.

The modified port is licensed under GNU AGPL v3 (LICENSE.txt). The included Clipper2 sources by Angus Johnson use the Boost Software License 1.0 (LICENSE-Clipper2.txt). The geometry excerpts, A1 profiles and menus are included. To regenerate them, run `python3 vendor.py /path/to/OrcaSlicer` and `python3 menus.py /path/to/OrcaSlicer` using a separate clean checkout of the linked upstream baseline. Check the source ranges before upgrading.

## Build checks

Run `sh validation/check-core.sh` from the ipad directory on Linux or macOS with Swift, Python 3 and a C++17 compiler. This checks the Xcode target against the flat App directory, verifies local SliceKit references, parses the app sources, runs release tests and checks all 200 sections of the binary pyramid and cube. Type checking SwiftUI still requires Xcode. Set IPAD_BUILD_DIR to a dedicated scratch directory to reuse compiled objects.

On a Mac with full Xcode, `sh check-mac.sh` also builds an unsigned device app. The iPad Orca workflow runs this script on a standard Intel macOS host targeting arm64 iPad hardware. An independent Ubuntu job checks the core and project references even when no Mac is available. A successful build still requires a separate signed test on physical hardware before 0.1.0.
