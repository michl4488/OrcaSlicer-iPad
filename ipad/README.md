# OrcaSlicer for iPad · Experimental community port

This is an independent AGPL v3 port. The desktop application remains unchanged.
[German setup](README.de.md) · [Upstream baseline](https://github.com/OrcaSlicer/OrcaSlicer/tree/70c9b1616166ebc3c307f94859e8b5a7bdce2d16)

## Release criteria and printer support

- 0.0.x covers experimental prototypes. Current version 0.0.3, build 3.
- 0.1.0 requires a verified native launch on a physical iPad and a usable
  Prepare screen with a model that can be loaded and inspected. Record the
  device, OS and build tested. No export or printer connection is required.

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

**Current output is geometry only.** Schicht 0.0.3 uses selected upstream
slicing functions and Clipper2. Wall centerlines are estimates. No printable
G-code exists yet. The SwiftUI device build still needs verification.

## Join the project

Run these commands from the ipad directory with Swift 5.9+ and C++17.

    swift test --package-path Schicht.swiftpm/Core -c release -j 2
    swift run --package-path Schicht.swiftpm/Core -c release SchichtCheck Pyramide.stl

On macOS with full Xcode, run `sh check-mac.sh` for an unsigned device build.
Open Schicht.xcodeproj, choose your own signing team and bundle identifier,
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
