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
| Cube | 100 / 100 | 7827.08 / 7831.68 | 92 / 92 | 13023.37 / 13029.89 | 9 / 8 |
| Pyramid | 98 / 98 | 3829.26 / 3833.77 | 65 / 67 | 3598.59 / 4106.49 | 88 / 22 |
| Step | 100 / 100 | 6827.08 / 6831.68 | 92 / 92 | 9535.64 / 9579.96 | 15 / 13 |
| Hollow | 100 / 100 | 10658.40 / 10666.67 | 92 / 92 | 11606.23 / 11620.41 | 9 / 8 |

The script checks nonempty Z sets for all models. For the cube it also checks Gyroid layer membership, total length within 1% and the layer 50 sample within 0.002 mm. These thresholds guard this fixture only. Other differences are reported for investigation. The last two mobile pyramid sections contain contours only. The desktop cube has a single wall on layer 100 and an internal bridge on layer 96. The preview keeps both walls and does not classify bridges.

## Gyroid registration and connections

The app now uses the pinned grid alignment in object-centered coordinates. It applies the 15% infill-wall overlap and joins adjacent ends along the clipping boundary. At Z = 10 mm on the cube, the leftmost sparse path lies 0.348 mm from the left inner wall centerline in both outputs. At the vertical centerline, the five interior crossings have Y offsets of −7.615, −3.006, −0.627, 3.982 and 6.362 mm on desktop and −7.615, −3.006, −0.626, 3.982 and 6.362 mm in the preview.

| Cube implementation step | Total Gyroid length (mm) |
| --- | ---: |
| Previous preview at db42421a | 10171.95 |
| Centered grid | 10249.01 |
| Plus wall overlap | 10529.41 |
| Plus contour connections | 12730.28 |
| Plus limited end anchors | 13029.89 |
| Desktop 2.5.4 | 13023.37 |

To avoid masking differences between layers, sum the absolute Gyroid length differences at each Z and divide by the total desktop Gyroid length. Include missing layers as zero.

| Model | Absolute layer error / desktop length | Largest single-layer difference | Z (mm) |
| --- | ---: | ---: | ---: |
| Cube | 0.05% | 6.81 mm | 19.0 |
| Pyramid | 14.11% | 20.95 mm | 0.8 |
| Step | 0.47% | 14.90 mm | 9.2 |
| Hollow | 0.12% | 8.78 mm | 19.0 |

The pyramid preview has two extra sparse layers and 66 fewer layers with dense paths. Its total Gyroid length now exceeds the desktop length. Inspect the projected sloping shell and the transition to dense infill before tuning the wave generator. Agreement in length does not establish identical geometry, flow or print quality.

## Mobile travel regression

Run `sh ipad/validation/check-core.sh` to compare the order after boundary connections with the planned order on identical mobile paths. The distance includes the link from the last wall to the first wave and links between waves. It excludes wall-to-wall, inter-layer and machine moves.

| Model | Before travel planning (mm) | Planned order (mm) |
| --- | ---: | ---: |
| Cube | 1685.82 | 878.11 |
| Pyramid | 734.71 | 470.22 |

This measures a change in preview ordering. It does not predict printer time or compare travel against desktop Orca.
