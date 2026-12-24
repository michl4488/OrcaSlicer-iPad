# A1 desktop comparison

The reference was the official Linux x86-64 OrcaSlicer 2.5.4 AppImage. The mobile source and the shared profile inputs come from [70c9b161](https://github.com/OrcaSlicer/OrcaSlicer/tree/70c9b1616166ebc3c307f94859e8b5a7bdce2d16). These are different engine revisions. This check compares geometry with a desktop release and does not establish macOS or iPad binary equivalence.

From the fork root with Git history including that commit, Python 3.9+, Swift and a working desktop CLI, run the following.

    swift build --package-path ipad/iPadOrca.swiftpm/Core -c release --product iPadOrcaCheck
    python3 ipad/validation/desktop_compare.py /path/to/orca-slicer ipad/iPadOrca.swiftpm/Core/.build/release/iPadOrcaCheck

The script resolves the Bambu Lab A1 0.4 nozzle, 0.20mm Standard and Bambu PLA Basic presets, selects Textured PEI Plate, one filament, no supports or prime tower, 15% Gyroid, classic Inner/Outer walls and Precise wall, and disables arc fitting. It checks the settings in the desktop export. Only the desktop CLI writes G-code, in a temporary directory. No printer connection is required. The step leaves half the cube at half height. The hollow cube has a centered square through-hole one third of its width.

## Measurements

Each pair lists desktop first and mobile second. Lengths are summed XY millimeters of model paths. The desktop reader tracks positive relative extrusion on linear XY moves inside the object. Desktop lengths can include joins and seam gaps affect wall lengths. Mobile lengths include closed wall loops and explicit fill polylines. Both exclude travel. Dense layers include any bottom, top, solid or internal bridge paths and can also contain sparse infill.

| Model | Nonempty layers | Outer wall mm | Gyroid layers | Gyroid mm | Dense layers |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cube | 100 / 100 | 7827.08 / 7831.08 | 92 / 92 | 13023.37 / 13023.08 | 9 / 9 |
| Pyramid | 98 / 98 | 3829.26 / 3833.17 | 65 / 65 | 3598.59 / 3593.70 | 88 / 88 |
| Step | 100 / 100 | 6827.08 / 6831.08 | 92 / 92 | 9535.64 / 9544.86 | 15 / 15 |
| Hollow | 100 / 100 | 10658.40 / 10666.67 | 92 / 92 | 11606.23 / 11611.62 | 9 / 9 |

The script checks the Z sets for nonempty layers, inner walls and internal bridges on all models. For the cube it also checks Gyroid layer membership, total length within 1% and the layer 50 sample within 0.002 mm. These thresholds guard this fixture only. Other differences are reported for investigation. The last two mobile pyramid sections contain contours only. Both cube outputs have a single wall on layer 100 and an internal bridge on layer 96.

## First-layer compensation

The pinned A1 Standard process specifies 0.075 mm of elephant foot compensation with no raft. The desktop export confirms one active layer. The mobile shell preview uses the [upstream distance rule](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/ElephantFootCompensation.cpp#L565-L599) with first-layer external width plus spacing as the minimum web width. A 0.90 mm web receives no inset. A 1.00 mm web permits about 0.02146 mm per side. The full inset applies at 1.12 mm on a sufficiently large island.

The comparison checks the X and Y coordinates of long straight wall segments on layers 1 and 2, including both sides of the through hole. The cube moves from 0.250 and 0.750 mm to 0.325 and 0.825 mm on the first layer. The second layer retains 0.210 and 0.645 mm. Maximum absolute differences at four decimal places are 0.0000 mm for the cube, pyramid and step and 0.0003 mm for the hollow part. The test limit is 0.001 mm. These numbers reflect exported coordinates only.

The preview uses one conservative clearance per axis-aligned island, including holes. Desktop computes a spatially varying correction. Tiny components, diagonal edges and islands above 128 simplified edges retain their original section. Model area and contour display remain uncompensated.

## Dense paths

The regression measure sums the absolute dense length difference at each Z and divides by total desktop dense length. This prevents one layer from compensating for another. It includes bridge strokes and extrusion turns once.

| Model | Desktop mm | Preview mm | Absolute layer error | Test limit |
| --- | ---: | ---: | ---: | ---: |
| Cube | 7015.43 | 6968.61 | 0.75% | 1% |
| Pyramid | 5646.35 | 5553.75 | 2.87% | 3.5% |
| Step | 7104.86 | 6911.95 | 2.77% | 3.5% |
| Hollow | 5697.21 | 5650.60 | 0.91% | 1.5% |

The first layer uses the half-spacing inset after 25% wall overlap. The cube bottom turns are 1.168 mm inside the model in both outputs, rounded to 0.001 mm.

The preview adapts the [unique neighbor rule](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/Fill/FillRectilinear.cpp#L1925-L1939) to ordered intervals. Rows split into bands at holes. A material turn must stay on one straight contour edge within two pitches. A change in fragment count or ambiguous overlap ends the band. Islands above 128 edges or 8192 strokes skip band formation. Extended bridge strokes and final top lines stay separate. Curved turns and full desktop region ordering remain open.

For the two square fixtures the checker measures axis-aligned desktop turns on layers 1–3 and 96–99. The mobile checker sums the corresponding explicit links. The cube measures 246.78 / 244.12 mm and the hollow part 358.91 / 351.62 mm. The check bounds each layer independently. These axis-aligned measurements apply only to these fixtures. The hollow bridge alone measures 603.87 / 598.07 mm including the diagonal strokes.

## Internal bridges

For each bridge height the script reports the most frequent direction of segments longer than 1 mm, rounded to 0.1° and measured modulo 180°. Short connectors are excluded from this direction sample. The comparison fails when the angular difference exceeds 2° on any of these five bridges. This regression threshold applies to these fixtures only.

| Model | Layer | Z (mm) | Desktop | Preview |
| --- | ---: | ---: | ---: | ---: |
| Cube | 96 | 19.2 | 124.1° | 124.1° |
| Pyramid | 69 | 13.8 | 90.0° | 90.0° |
| Step | 46 | 9.2 | 53.1° | 54.4° |
| Step | 96 | 19.2 | 123.4° | 123.4° |
| Hollow | 96 | 19.2 | 126.1° | 126.1° |

The preview reuses the [angle vote](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/PrintObject.cpp#L3666-L3704) and bridge flow spacing. The mobile pass clips strokes before joining compatible neighbors and uses a bounded search for nearby Gyroid segments. It falls back to the shorter axis of the bounding box when support samples are unavailable or the search budget runs out. At the lower ledge the preview now projects the continuing wall footprint onto the adjacent roof before classifying sparse fill. This changes which Gyroid segments vote on the direction. At Z = 9.2 mm the angular difference fell from 72.1° at a0e2973a to 1.3°. The desktop bridge still reaches farther into the sparse area. The total bridge path length across both step bridges is 755.43 mm in the preview and 808.66 mm on desktop. The cube also has shorter bridge paths (752.67 mm versus 753.93 mm on desktop). Matching directions do not establish matching endpoints or anchoring.

## Gyroid registration and connections

The app now uses the pinned grid alignment in object-centered coordinates. It applies the 15% infill-wall overlap and joins adjacent ends along the clipping boundary. At Z = 10 mm on the cube, the leftmost sparse path lies 0.348 mm from the left inner wall centerline in both outputs. At the vertical centerline, the five interior crossings have Y offsets of −7.615, −3.006, −0.627, 3.982 and 6.362 mm on desktop and −7.615, −3.006, −0.626, 3.982 and 6.362 mm in the preview.

| Cube implementation step | Total Gyroid length (mm) |
| --- | ---: |
| Previous preview at db42421a | 10171.95 |
| Centered grid | 10249.01 |
| Plus wall overlap | 10529.41 |
| Plus contour connections | 12730.28 |
| Plus limited end anchors | 13029.89 |
| Plus bridge support rim | 13023.08 |
| Desktop 2.5.4 | 13023.37 |

To avoid masking differences between layers, sum the absolute Gyroid length differences at each Z and divide by the total desktop Gyroid length. Include missing layers as zero.

| Model | Absolute layer error / desktop length | Largest single-layer difference | Z (mm) |
| --- | ---: | ---: | ---: |
| Cube | <0.01% | 0.01 mm | 4.6 |
| Pyramid | 0.18% | 2.31 mm | 4.4 |
| Step | 0.11% | 8.44 mm | 9.2 |
| Hollow | 0.05% | 1.90 mm | 4.4 |

## Pyramid shell

The mobile pass adapts the [vertical shell intersection](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/PrintObject.cpp#L2775-L2855) and [opening and closing distances](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/PrintObject.cpp#L3054-L3095) using Clipper2. It models the fill surfaces of four layers above and two below the current layer at standard height. A shortened roof can require more layers. Raw contours still determine exposed top and bottom areas. Sparse area testing precedes the final line-spacing inset.

On layer 4 at Z = 0.8 mm, the minimum inset from the model edge is 1.059 mm for the solid band and 1.472 mm for Gyroid in both outputs, rounded to 0.001 mm. Layers 4–68 have both features. Layer 69 is the first fully dense layer above this range, and 88 is the last layer with dense paths. The script checks the sparse and dense Z sets, both layer 4 insets within 0.003 mm, and summed absolute Gyroid length differences within 1% of the desktop length.

| Pyramid measurement | Desktop | Before (5c4ea8f2) | Current |
| --- | ---: | ---: | ---: |
| Gyroid layers | 65 | 67 | 65 |
| Layers with dense paths | 88 | 22 | 88 |
| Gyroid length (mm) | 3598.59 | 4106.49 | 3593.70 |
| Dense path length (mm) | 5646.35 | 2473.31 | 5553.75 |

The signed total Gyroid difference is −0.14%. The layer-wise absolute measure above is 0.18%. Dense path length remains about 1.64% short. The mobile preview approximates a narrow ring with one centerline and uses a two-bead fit check on compact tips. It does not reproduce desktop variable line widths or seam trimming. Matching layer membership does not establish print quality.

## Mobile travel regression

Run `sh ipad/validation/check-core.sh` to compare the order after boundary connections with the planned order on identical mobile paths. The distance includes the link from the preceding wall or solid ring to the first wave and links between waves. It excludes wall-to-wall, inter-layer and machine moves.

| Model | Before travel planning (mm) | Planned order (mm) |
| --- | ---: | ---: |
| Cube | 1684.82 | 1446.10 |
| Pyramid | 668.62 | 579.98 |

This measures a change in preview ordering. It does not predict printer time or compare travel against desktop Orca.

## Step support and partial roof

The step comparison aligns the 20 mm square by its outer wall. X bounds in mm show the reach of model paths. Overlap in X alone does not establish a physical intersection.

| Layer and role | Desktop | Preview |
| --- | ---: | ---: |
| 45 support rim | 6.854–18.992 | 9.131–18.992 |
| 46 internal bridge | 6.999–18.985 | 7.745–18.985 |
| 46 Gyroid | 0.993–8.325 | 0.993–8.928 |
| 47 Gyroid | 0.993–8.928 | 0.993–8.928 |

The bounded adaptation of PrintObject.cpp lines 3773–3798 targets the first lower Gyroid crossing plus one strand of overlap. It clips each extension to the connected inset region and removes its footprint from same-layer Gyroid. The left bridge endpoint still falls 0.746 mm short of the reference. The desktop right inner wall changes from X = 19.355 on layer 49 to 9.376 on layer 50. The preview keeps X = 19.355 on both. The pinned PerimeterGenerator::split_exposed_surfaces changes the inner region and the top fill together. Removing a wall segment alone would leave an incorrect closing chord in the current closed-loop representation.

## Model material

The checker validates the resolved A1 0.4 mm nozzle and 0.20 mm Standard settings from the pinned profiles. First-layer walls and fill use 0.50 mm. The outer wall, solid fill and top use 0.42 mm, and the inner wall and Gyroid use 0.45 mm. Narrow outer walls retain their adjusted width. The thick internal bridge uses a 0.40 mm circular strand at unit bridge flow. These assumptions follow [LayerRegion.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/LayerRegion.cpp#L58-L85) and [Flow.cpp](https://github.com/OrcaSlicer/OrcaSlicer/blob/70c9b1616166ebc3c307f94859e8b5a7bdce2d16/src/libslic3r/Flow.cpp#L226-L238).

| Model | Preview volume (mm³) | Nominal filament (mm) | In-layer travel (mm) | Desktop model filament (mm) | Adjusted preview (mm) | Difference |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Cube | 2830.65 | 1176.85 | 1714.19 | 1154.88 | 1153.31 | −0.14% |
| Pyramid | 1300.65 | 540.75 | 1162.63 | 543.70 | 529.93 | −2.53% |
| Step | 2388.13 | 992.87 | 1599.24 | 979.09 | 973.01 | −0.62% |
| Hollow | 3077.32 | 1279.40 | 6342.03 | 1254.87 | 1253.81 | −0.08% |

Nominal filament length divides path volume by the area of 1.75 mm filament. Only the comparison applies the Bambu PLA Basic flow ratio of 0.98. Desktop model filament sums positive relative extrusion on nonzero linear XY model moves. The file total exceeds that sum by about 30 mm in each export. This residual includes contributions outside the measurement and remains separate. It does not measure a specific machine operation. The travel column measures XY links inside layers only and contributes zero material.

A regression check rejects a difference over 5% for any of these four fixtures. This is a local comparison threshold. It does not certify physical filament consumption or print quality.


## Local motion estimates

The checker verifies that the planned material distance matches the original geometry on every layer. It counts closed walls once and follows explicit infill polylines, including turns. Travel includes straight XY links within layers and straight 3D links between consecutive material-bearing layers. The pyramid ends with two contour-only layers. The last material exit stays on layer 98. No machine start, end, retraction, obstacle avoidance or Z hop is modeled.

| Model | Material paths (mm) | Changes | Straight layer changes (mm) | All travel (mm) |
| --- | ---: | ---: | ---: | ---: |
| Cube | 35230.493 | 99 | 1490.863 | 3205.051 |
| Pyramid | 16478.857 | 97 | 676.931 | 1839.556 |
| Step | 29715.617 | 99 | 1634.537 | 3233.781 |
| Hollow | 38488.886 | 99 | 893.055 | 7235.087 |

These numbers describe the preview route only. Material path distance is the length traced by the nozzle and differs from filament length.

## Aligned wall entries

This controlled comparison holds the material paths fixed at 32b34dea to isolate ordering. The current model totals above include subsequent changes to dense paths.

OrcaSlicer 2.5.4 selects the upper right corner of the cube and upper left of the pyramid in XY. The preview starts both in the upper right. Layers 2–80 have matching absolute corner offsets within 0.002 mm. The test excludes the first layer and the narrow pyramid tip. The preview preserves wall starts and winding. Desktop seam scoring and seam gaps are still outside the preview.

The reference link connects the last positive model XY extrusion to the next first one at the recorded print heights. This is a straight chord, excluding machine moves. The preview compares the current Gyroid order with one that also considers the next wall. The combined route includes in-layer travel. The test rejects increases over the e0209939 baseline on the same four fixtures.

| Model | Desktop links (mm) | Preview links before (mm) | Preview links after (mm) | Combined before (mm) | Combined after (mm) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cube | 2137.024 | 2061.599 | 1490.447 | 3239.910 | 3237.894 |
| Pyramid | 1014.829 | 848.349 | 676.852 | 1874.098 | 1872.716 |
| Step | 1915.010 | 1943.429 | 1634.121 | 3272.394 | 3266.624 |
| Hollow | 965.212 | 1180.477 | 893.146 | 9385.748 | 9227.421 |

Most of the apparent gain on the cube moves travel into the layer. Its net reduction is 2.016 mm.
