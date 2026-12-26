# iPad Orca offline build

This is the active native build path. The earlier preview, tests and [UI concept](../docs/ui-preview.png) remain available for comparison. No prototype engine is linked here.

## Sources and local changes

- [bally199/OrcaPad](https://github.com/bally199/OrcaPad/tree/7e5e564a063a2d63226db25960a82c1b5247d181) at `7e5e564a063a2d63226db25960a82c1b5247d181` from `dev/orca-2.5.3`, derived from [iSteeb/OrcaPad](https://github.com/iSteeb/OrcaPad). Both development teams provided the technical foundation. The gitlink preserves their source and history.
- [OrcaSlicer](https://github.com/OrcaSlicer/OrcaSlicer/tree/74449c731fb5ebcbb13dd950aa2016feef83a76c) at `74449c731fb5ebcbb13dd950aa2016feef83a76c`. The actual version in this nested submodule is **2.5.4**. The parent provides bridge ABI 45.
- [offline.patch](offline.patch) records the changes of 2026-12-26. These cover iPad branding, credits, packaging, offline startup, Files and the Slice toolbar. No engine, slicing options, scheduler or profile data are patched. Treat later upstream changes as separate reviews.

## Prepare a clean checkout

Use a path without spaces. Run from the fork root at the exact commit shown in About after the plus sign. Fetching sources and dependencies needs internet access. Do not use a source ZIP that omits submodules.

```sh
git submodule update --init --depth 1 -- ipad/orcapad/upstream
git -C ipad/orcapad/upstream submodule update --init --depth 1 -- upstream/orcaslicer
bash ipad/orcapad/build.sh check
```

The check needs Bash, Git, tar and Python 3 for build tooling. It verifies both gitlinks and clean tracked sources, stages the Swift package, applies the patch, and checks configuration, source paths, credits resources and sample profiles. Build tooling runs outside the app.

## Linux host contracts

Use Linux x86-64, a recent clang++ on PATH, Bash 4.3+, Boost, Eigen, CGAL 6, GMP, MPFR and OpenCASCADE development files including data exchange. See upstream BUILDING.md and Bridge/build-host-tests.sh for exact include paths. The original host script fetches additional dependencies and builds incrementally.

```sh
bash ipad/orcapad/build.sh host
ORCAPAD_HOST_SANITIZE=thread bash ipad/orcapad/build.sh host
```

Keep sanitizer logs separate from release timings. These are upstream engine contracts, independent of Apple linking and UI tests.

## Unsigned device archive

Use a Mac with full Xcode selected, the iOS SDK, Homebrew Bash 4.3+, GMP, MPFR, CMake, Ninja and XcodeGen on PATH (upstream sideload.yml pins 2.46.0). Use a clean checkout for the first build. Keep the upstream Bridge caches for subsequent builds with the same toolchain.

```sh
bash ipad/orcapad/build.sh device
```

This reuses Bridge/build-xcframework.sh for the device slice and Distribution/build-sideload.sh for the Release archive. The wrapper checks the arm64 archive and oneTBB dispatcher member before linking. The package checks inspect the executable, iPad family, name, version, minimum OS, source reference and resources. No CI runner, secrets, signing or workflow dispatch are required.

The script prints the Xcode project path. The unsigned IPA goes under `ipad/.build/orcapad/client.*/output/`. The project and intermediate files stay in the same staging directory. The submodule sources remain intact. The optional `BUNDLE_ID` environment variable overrides the unsigned archive identifier.

## Signing and device checks

Open the generated Distribution/OrcaPad.xcodeproj in Xcode. Select the internal OrcaPadApp scheme, Automatic Signing and your own development team. Use an available bundle identifier in the app target (provisional default `io.github.michl4488.iPadOrca`). Select the paired iPad and run with a development signature. For a modified copy, commit changes to the integration patch in your checkout and rebuild to refresh the source reference.

Test **iPad Orca** offline, with network access disabled. Import a local STL, then check 3MF, pan, zoom, profile choice, Slice, cancel, re-slice, the layer range and local export. Use the [A1 settings](../ROADMAP.md#reference-setup-for-010) for file comparison only. Do not connect a printer or send a job. Record each step separately. An unsigned archive alone does not demonstrate installation.

The offline path removes plugin resources, skips the Python runtime and disables account restoration, device navigation and automatic profile checks. Dormant upstream adapter and network code remains. Runtime isolation still needs verification.

## Attribution and redistribution

Keep [AUTHORS.md](../AUTHORS.md), the [AGPL-3.0 text](../../LICENSE.txt), all existing notices, the in-app license bundle and both pinned repositories. Review upstream [THIRD_PARTY.md](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/THIRD_PARTY.md) and [COMPLIANCE.md](https://github.com/bally199/OrcaPad/blob/7e5e564a063a2d63226db25960a82c1b5247d181/COMPLIANCE.md) against the actual archive.

Before sharing a binary, verify asset and profile rights, inventory the linked components and notices, and provide matching complete source with build and installation instructions. Include the fork commit, both dependency trees, patches, modified oneTBB, header provenance, build inputs and any required relinking material for LGPL components including OCCT. A commit label alone is insufficient. Distribution review is open.
