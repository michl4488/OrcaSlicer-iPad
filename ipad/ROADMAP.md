# iPad Orca roadmap

**Current version · 0.0.3 — local preview**

**Next milestone · 0.1.0 — first successful print from an iPad-generated file**

Our goal is to take an STL from the Files app on an iPad, slice it locally and print it on a Bambu Lab A1. The entire slicing and export process must work offline.

## What works today

The prototype imports STL models and previews individual layers, walls, solid surfaces, internal bridges and Gyroid infill. It estimates material use and travel. **The app cannot yet export printable G-code.**

The [engineering log](DEVELOPMENT_STATUS.md) records local tests and open issues. The [desktop comparison](validation/DESKTOP.md) measures a cube, pyramid, step and hollow part against OrcaSlicer. Those measurements cover selected geometry and material estimates. Physical print quality remains unverified.

## Reference setup for 0.1.0

| Component | Target |
| --- | --- |
| App | Native iPadOS app on Apple silicon, tested on an M1 iPad Pro |
| Interface | Touch controls with OrcaSlicer's English menu structure and option names |
| Printer | Bambu Lab A1 with a 0.4 mm nozzle and Textured PEI Plate |
| Filament | Bambu PLA Basic, single color, no AMS |
| Process | 0.20mm Standard @BBL A1 with 15% Gyroid |
| Model | STL that can print without supports |
| Output | Printable `.gcode` exported locally to Files through the original C++ libslic3r pipeline in `ipad/engine/` |

## What remains before release

- [ ] Run a signed build on the reference iPad. Import an STL and inspect layers, travel and material estimates. Record the device, iPadOS version and build.
- [ ] Validate the remaining wall, bridge and fill differences against desktop OrcaSlicer, including partial top surfaces and narrow features.
- [ ] Complete extrusion, retraction, motion limits, cooling and A1 start and end sequences using the reference profiles.
- [ ] Export the file offline on the iPad. Compare the output with desktop OrcaSlicer and check the printer limits and machine commands before testing.
- [ ] Complete a physical A1 print using that file without slicing it again on a desktop. Document the model, settings, build and result.

Development builds remain in the 0.0.x series until the print succeeds. A signed launch is an intermediate checkpoint.

## Beyond 0.1

We aim to support FDM/FFF printers from multiple manufacturers through reusable printer, process and filament profiles. Future work includes supports, AMS Lite and multicolor printing, network transfers, Bambu Cloud sign-in and remote control. These features are outside the first print milestone.

## How to help

Start with the [build guide](README.md) and [next checks](DEVELOPMENT_STATUS.md#next-checks). For a geometry discrepancy, include a shareable model, profile settings, layer number and the corresponding desktop and iPad measurements.
