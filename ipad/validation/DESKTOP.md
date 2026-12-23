# A1 desktop comparison

The reference was the official Linux x86-64 OrcaSlicer 2.5.4 AppImage. The mobile source and the shared profile inputs come from [70c9b161](https://github.com/OrcaSlicer/OrcaSlicer/tree/70c9b1616166ebc3c307f94859e8b5a7bdce2d16). These are different engine revisions. This check compares geometry with a desktop release and does not establish macOS or iPad binary equivalence.

From the fork root with Git history including that commit, Python 3.9+, Swift and a working desktop CLI, run the following.

    swift build --package-path ipad/iPadOrca.swiftpm/Core -c release --product iPadOrcaCheck
    python3 ipad/validation/desktop_compare.py /path/to/orca-slicer ipad/iPadOrca.swiftpm/Core/.build/release/iPadOrcaCheck

The script resolves the Bambu Lab A1 0.4 nozzle, 0.20mm Standard and Bambu PLA Basic presets, selects 15% Gyroid, classic Inner/Outer walls and Precise wall, and disables arc fitting. It checks the settings in the desktop export. Only the desktop CLI writes G-code, in a temporary directory. No printer connection is required. The step leaves half the cube at half height. The hollow cube has a centered square through-hole one third of its width.

## Measurements

Each pair lists desktop first and mobile second. Lengths are summed XY millimeters of model paths. The desktop reader tracks positive relative extrusion on linear XY moves inside the object. Desktop lengths can include joins and seam gaps affect wall lengths. Mobile lengths include closed wall loops and open fill lines. Both exclude travel. Dense layers include any bottom, top, solid or internal bridge paths and can also contain sparse infill.

| Model | Nonempty layers | Outer wall mm | Gyroid layers | Gyroid mm | Dense layers |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cube | 100 / 100 | 7827.08 / 7831.68 | 92 / 92 | 13023.37 / 10171.95 | 9 / 8 |
| Pyramid | 98 / 98 | 3829.26 / 3833.77 | 65 / 67 | 3598.59 / 2972.06 | 88 / 22 |
| Step | 100 / 100 | 6827.08 / 6831.68 | 92 / 92 | 9535.64 / 7050.80 | 15 / 13 |
| Hollow | 100 / 100 | 10658.40 / 10666.67 | 92 / 92 | 11606.23 / 7588.78 | 9 / 8 |

The script fails on mismatched nonempty Z sets. Other differences are reported for investigation. The last two mobile pyramid sections contain contours only. The desktop cube has a single wall on layer 100 and an internal bridge on layer 96. The preview keeps both walls and does not classify bridges.

At Z = 10 mm on the cube, the leftmost sparse path lies 0.348 mm from the left inner wall centerline on desktop and 1.246 mm in the preview. At the vertical centerline, the five interior Gyroid crossings have Y offsets of −7.615, −3.006, −0.627, 3.982 and 6.362 mm on desktop and −7.476, −4.149, −0.487, 2.840 and 6.501 mm in the preview. This sample shows different placement. It does not isolate the effects of phase, clipping or line connections.

## Mobile travel regression

Run `sh ipad/validation/check-core.sh` to compare the original clipping order with the planned order on identical mobile paths. The distance includes the link from the last wall to the first wave and links between waves. It excludes wall-to-wall, inter-layer and machine moves.

| Model | Original order (mm) | Planned order (mm) |
| --- | ---: | ---: |
| Cube | 10204.44 | 2506.70 |
| Pyramid | 3703.62 | 1184.31 |

This measures a change in preview ordering. It does not predict printer time or compare travel against desktop Orca.
