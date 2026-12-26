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
