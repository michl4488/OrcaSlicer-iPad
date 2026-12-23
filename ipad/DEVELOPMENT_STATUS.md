# iPad Orca development status

## 0.0.3 · Engineering preview

The first device milestone (0.1.0) requires a signed launch on a physical iPad and loading and inspecting a model. An unsigned build alone does not qualify.

- Local checks cover Swift, C++ and the binary pyramid through the command-line client. Run `sh ipad/validation/check-core.sh` from the repository root.
- The Mac entry point is `sh ipad/check-mac.sh`. Record a successful Xcode build and a physical test separately.
- The engine currently computes sections and approximate wall centerlines. It cannot emit printable G-code.

## Next checks

1. Check the next macOS run for a completed unsigned Xcode build. Resolve build failures before testing on hardware.
2. Compare outer-to-inner spacing with the original PerimeterGenerator, including the wall sequence condition for precise_outer_wall.

## Wall flow checkpoint

The preview and JSON report now include estimated closed wall length and volume in millimeters and cubic millimeters. The port uses the original Flow::mm3_per_mm from the pinned OrcaSlicer source. It excludes infill, support, travel and material changes. Tests cover a cavity and first-layer width changes. An independent square-section calculation checks the exported length and volume at all 100 pyramid layers.

Precise Z height now uses Orca's layer adjustment. The flow calculation follows the actual layer thickness. Tests cover 1.94 and 2.06 mm models and the short-stack fallback at 0.64 mm.

## Build check · 2026-12-23

[Run 51193931503](https://github.com/michl4488/OrcaSlicer-iPad/actions/runs/51193931503) ended before checkout because GitHub could not allocate a macOS runner. Xcode compilation and physical device testing remain unverified.

On Linux, the project check verified all four app sources and the local SliceKit dependency. In temporary copies it rejected both an unlisted Swift file and a renamed package product. Swift syntax parsing, all 12 release tests, the 100-layer binary STL check and C bridge sanitizer checks passed.
