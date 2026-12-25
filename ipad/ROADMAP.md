# iPad Orca roadmap

**Current version · 0.0.3 — local preview**

**Next milestone · 0.1.0 — first successful print from an iPad-generated file**

Our goal is to take an STL from the Files app on an iPad, slice it locally and print it on a Bambu Lab A1. The entire slicing and export process must work offline.

## What works today

The prototype imports STL models and previews individual layers, walls, solid surfaces, internal bridges and Gyroid infill. It estimates material use and travel. **The app cannot yet export printable G-code.**

The [engineering log](DEVELOPMENT_STATUS.md) records local tests and open issues. The [desktop comparison](validation/DESKTOP.md) measures a cube, pyramid, step and hollow part against OrcaSlicer. Those measurements cover selected geometry and material estimates. Physical print quality remains unverified.

## OrcaPad integration

Our selected baseline is [bally199/OrcaPad at 7e5e564a](https://github.com/bally199/OrcaPad/tree/7e5e564a063a2d63226db25960a82c1b5247d181) from `dev/orca-2.5.3`, derived from [iSteeb/OrcaPad](https://github.com/iSteeb/OrcaPad). Integration is pending. Preserve both projects’ attribution, license notices and source history.

Reuse the native SwiftUI client, Metal viewer, Swift/C++ bridge, OrcaSlicer engine and printer, filament and process profiles across manufacturers. The A1 is our first physical test printer. Keep OrcaSlicer’s English menus and adapt the [interface concept](docs/ui-preview.png) for fingers and Apple Pencil.

The first device checkpoint is a signed app that imports an STL, displays it in 3D, selects compatible profiles and shows layers from local engine output. Keep experimental plugins and network services outside this offline path.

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
- [ ] Complete a physical A1 print using that file without slicing it again on a desktop. Document the model, settings, build and result.

Development builds remain in the 0.0.x series until the print succeeds. A signed launch is an intermediate checkpoint.

## Beyond 0.1

Future work includes supports, AMS Lite and multicolor printing, network transfers, Bambu Cloud sign-in and remote control. These features are outside the first print milestone.

## How to help

Start with the [build guide](README.md) and [next checks](DEVELOPMENT_STATUS.md#next-checks). For a geometry discrepancy, include a shareable model, profile settings, layer number and the corresponding desktop and iPad measurements.
