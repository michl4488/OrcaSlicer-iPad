#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Reuse the archive, flags and link dependencies from OrcaPad's host contracts.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
pin="$(git -C "$here" rev-parse HEAD:ipad/orcapad/upstream)"
core_pin="$(git -C "$here" rev-parse HEAD:ipad/orcapad/desktop)"
bridge="$here/../.build/orcapad/host-$pin-$core_pin/Bridge"
archive="$bridge/build-host/libengine-host.a"
output="${1:?expected a new absolute output path}"
[[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 && "$output" == /* && ! -e "$output" ]]
[[ -z "${ORCAPAD_HOST_SANITIZE:-}" ]] || { echo "Use a clean Release build" >&2; exit 1; }
[[ -s "$archive" && -x "$bridge/build-host/contract_tests" ]] || {
    echo "Run bash ipad/orcapad/build.sh host first" >&2
    exit 1
}
[[ "$(git -C "$bridge/cache/oneTBB" rev-parse HEAD)" == f1862f38f83568d96e814e469ab61f88336cc595 ]]
ar t "$archive" | grep -F 'oneTBB_src_tbb_task_dispatcher.cpp.o' >/dev/null
# Read only literal library switches from the pinned contract link command.
libs=()
while IFS= read -r lib; do
    libs+=("$lib")
done < <(sed -n '/^"[$]CXX".*"[$]HOST_ARCHIVE"/,/^file "[$]OUT"/p' "$bridge/build-host-tests.sh" |
         grep -oE -- '-l[A-Za-z0-9_]+')
[[ " ${libs[*]} " == *" -lTKXDESTEP "* && " ${libs[*]} " == *" -latomic "* ]]
if [[ "${2:-}" == --presets ]]; then
    "${CXX:-clang++}" -std=c++17 -O0 -I"$bridge/engine-cxx" \
        "$here/tests/PresetCompatibilityChecks.cpp" "$archive" "${libs[@]}" -o "$output"
    exit 0
fi
engine_test=false
case "${2:-}" in
    --stroke) test_source=PaintStrokeChecks ;;
    --edits) test_source=ModelEditChecks ;;
    --grid) test_source=GridChecks ;;
    --recipe) test_source=RecipeChecks ;;
    --package|--a1-package) test_source=PlatePackageChecks ;;
    --desktop-profiles) engine_test=true; test_source=DesktopProfileChecks ;;
    --desktop-fixes) engine_test=true; test_source=DesktopFixChecks ;;
    --geometry) engine_test=true; test_source=GeometryChecks ;;
    --output) engine_test=true; test_source=OutputChecks ;;
    --support) engine_test=true; test_source=SupportChecks ;;
    --overhang-import) test_source=OverhangImportChecks ;;
    --filament-library) test_source=FilamentLibraryChecks ;;
    --source-lines) test_source=SourceLineChecks ;;
    --plate-rows) test_source=PlateRowChecks ;;
    --editable-project) test_source=EditableProjectChecks ;;
    --belt-limits) engine_test=true; test_source=BeltLimitChecks ;;
    --belt) engine_test=true; test_source=BeltChecks ;;
    *) test_source="" ;;
esac
if [[ -n "$test_source" ]]; then
    test_source="$here/tests/$test_source.cpp"
    # Link staged objects first so their unpatched archive members stay unused.
    stage="$(mktemp -d "${TMPDIR:-/tmp}/ipad-paint.XXXXXXXX")"
    trap 'rm -rf "$stage"' EXIT
    git -C "$here/upstream" archive "$pin" Bridge/engine-cxx | tar -xf - -C "$stage"
    (cd "$stage" && git apply --no-index --whitespace=error "$here/stroke.patch")
    (cd "$stage" && git apply --no-index --whitespace=error "$here/plate-rows.patch")
    if [[ "$2" == --source-lines ]]; then
        (cd "$stage" && git apply --no-index --whitespace=error --include='Bridge/engine-cxx/*' "$here/source-navigation.patch")
    fi
    if [[ "$2" == --stroke ]]; then
        (cd "$stage" && git apply --no-index --whitespace=error "$here/relabel.patch")
    fi
    if [[ "$2" == --recipe ]]; then
        (cd "$stage" && git apply --no-index --whitespace=error "$here/recipe-bridge.patch")
        (cd "$stage" && git apply --no-index --whitespace=error --include='Bridge/engine-cxx/*' "$here/restore-profiles.patch")
    fi
    engine_src=""
    extra=()
    if [[ "$engine_test" == true ]]; then
        bash "$here/stage-engine.sh" "$stage"
        engine_src="$stage/upstream/orcaslicer/src"
        core="$engine_src/libslic3r"
        extra=("$core/Preset.cpp" "$core/PrintObject.cpp")
        if [[ "$2" != --desktop-profiles ]]; then
            extra+=("$core/LayerRegion.cpp" "$core/PerimeterGenerator.cpp" "$core/Arachne/SkeletalTrapezoidation.cpp")
        fi
        if [[ "$2" != --desktop-profiles && "$2" != --geometry ]]; then
            extra+=("$core/GCode.cpp" "$core/GCode/GCodeProcessor.cpp" "$core/GCode/SeamPlacer.cpp" "$core/BeltTransform.cpp")
        fi
        if [[ "$2" == --belt || "$2" == --belt-limits ]]; then
            extra+=("$core/BeltGCode.cpp" "$core/PrintObjectSlice.cpp")
        fi
    fi
    if [[ "$engine_test" == true || "$2" == --overhang-import ]]; then
        cp "$here/PrinterPackage.hpp" "$here/BedAssets.hpp" "$here/DesktopProfiles.hpp" "$stage/Bridge/engine-cxx/"
        for patch in recipe-bridge restore-profiles desktop-import bed-bridge bed-export; do
            (cd "$stage" && git apply --no-index --whitespace=error --include='Bridge/engine-cxx/*' "$here/$patch.patch")
        done
    fi
    if [[ "$2" == --grid ]]; then
        (cd "$stage" && git apply --no-index --whitespace=error "$here/grid-bridge.patch")
        cp "$here/GridCopies.hpp" "$stage/Bridge/engine-cxx/"
    fi
    if [[ "$2" == --a1-package ]]; then
        # Exercise the staged A1 writer and single-region correction together.
        # Keep the existing host archive for unchanged parts of the pipeline.
        bash "$here/stage-engine.sh" "$stage"
        engine_src="$stage/upstream/orcaslicer/src"
        core="$engine_src/libslic3r"
        extra=("$core/LayerRegion.cpp" "$core/GCode.cpp" "$core/GCode/GCodeProcessor.cpp"
               "$core/GCode/SeamPlacer.cpp" "$core/BeltTransform.cpp")
    fi
    if [[ "$2" == --package || "$2" == --a1-package ]]; then
        python3 -B "$here/bambu_ids.py" "$stage/Bridge/engine-cxx/BambuFilamentIDs.hpp"
        cp "$here/PlateArchive.hpp" "$stage/Bridge/engine-cxx/"
        for patch in thermal package open-plate recipe-bridge restore-profiles; do
            (cd "$stage" && git apply --no-index --whitespace=error --include='Bridge/engine-cxx/*' "$here/$patch.patch")
        done
    fi
    commands=("$bridge"/build-host/obj/*_Bridge_engine-cxx_orca_bridge.cpp.o.cmd)
    [[ ${#commands[@]} == 1 && -s "${commands[0]}" ]] || {
        echo "Expected the cached host bridge compiler flags" >&2
        exit 1
    }
    # The upstream cache stores whitespace-separated flags. Never execute it.
    read -ra cached <<< "$(cat "${commands[0]}")"
    flags=()
    for flag in "${cached[@]}"; do
        case "$flag" in -D*|-I*) flags+=("$flag") ;; esac
    done
    if [[ -n "$engine_src" ]]; then
        # Keep all includes in the same tree as the patched translation units.
        original="$(cd "$here/../.build/orcapad/host-$pin-$core_pin" && pwd)/upstream/orcaslicer/src"
        flags=("${flags[@]/"$original"/"$engine_src"}")
    fi
    src="$stage/Bridge/engine-cxx"
    "${CXX:-clang++}" -std=c++17 -O0 -Wno-deprecated-declarations -I"$src" "${flags[@]}" \
        "$src/orca_bridge.cpp" "$test_source" "${extra[@]}" "$archive" "${libs[@]}" -o "$output"
    exit 0
fi
"${CXX:-clang++}" -std=c++17 -O2 -DNDEBUG -D__TBB_RESUMABLE_TASKS=0 \
    -I"$bridge/engine-cxx" -I"$bridge/cache/oneTBB/include" \
    "$here/measure.cpp" "$archive" "${libs[@]}" -o "$output"
