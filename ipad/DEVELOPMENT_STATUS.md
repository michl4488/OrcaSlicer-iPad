# iPad Orca development status

## 0.0.3 · Engineering preview

The first device milestone (0.1.0) requires a signed launch on a physical iPad and loading and inspecting a model. An unsigned build alone does not qualify.

- Local checks cover Swift, C++ and the binary pyramid through the command-line client. Run `sh ipad/validation/check-core.sh` from the repository root.
- The Mac entry point is `sh ipad/check-mac.sh`. Record a successful Xcode build and a physical test separately.
- The engine currently computes sections and approximate wall centerlines. It cannot emit printable G-code.

## Next checks

1. Inspect the first iPad-specific CI run. Resolve build failures before testing the app on hardware.
2. Port upstream flow calculations and validate against analytical test cases. Keep estimated wall metrics separate from a complete toolpath plan.

## Wall flow checkpoint

The preview and JSON report now include estimated closed wall length and volume in millimeters and cubic millimeters. The port uses the original Flow::mm3_per_mm from the pinned OrcaSlicer source. It excludes infill, support, travel and material changes. Ten Linux release tests passed, including a cavity and first-layer width changes. An independent square-section calculation checks the exported length and volume at all 100 pyramid layers.
