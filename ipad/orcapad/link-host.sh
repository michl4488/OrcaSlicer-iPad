#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Reuse the archive, flags and link dependencies from OrcaPad's host contracts.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
bridge="$here/upstream/Bridge"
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
if [[ "${2:-}" == --stroke || "${2:-}" == --edits || "${2:-}" == --grid || "${2:-}" == --recipe || "${2:-}" == --package || "${2:-}" == --desktop-profiles || "${2:-}" == --desktop-fixes || "${2:-}" == --geometry || "${2:-}" == --output ]]; then
    test_source="$here/tests/PaintStrokeChecks.cpp"
    if [[ "$2" == --edits ]]; then test_source="$here/tests/ModelEditChecks.cpp"; fi
    # Link staged objects first so their unpatched archive members stay unused.
    stage="$(mktemp -d "${TMPDIR:-/tmp}/ipad-paint.XXXXXXXX")"
    trap 'rm -rf "$stage"' EXIT
    pin="$(git -C "$here" rev-parse HEAD:ipad/orcapad/upstream)"
    git -C "$here/upstream" archive "$pin" Bridge/engine-cxx | tar -xf - -C "$stage"
    (cd "$stage" && git apply --no-index --whitespace=error "$here/stroke.patch")
    if [[ "$2" == --stroke ]]; then
        (cd "$stage" && git apply --no-index --whitespace=error "$here/relabel.patch")
    fi
    if [[ "$2" == --recipe ]]; then
        test_source="$here/tests/RecipeChecks.cpp"
        (cd "$stage" && git apply --no-index --whitespace=error "$here/recipe-bridge.patch")
        (cd "$stage" && git apply --no-index --whitespace=error --include='Bridge/engine-cxx/*' "$here/restore-profiles.patch")
    fi
    engine_src=""
    extra=()
    if [[ "$2" == --desktop-profiles || "$2" == --desktop-fixes || "$2" == --geometry || "$2" == --output ]]; then
        test_source="$here/tests/DesktopProfileChecks.cpp"
        if [[ "$2" == --desktop-fixes ]]; then test_source="$here/tests/DesktopFixChecks.cpp"; fi
        if [[ "$2" == --geometry ]]; then test_source="$here/tests/GeometryChecks.cpp"; fi
        if [[ "$2" == --output ]]; then test_source="$here/tests/OutputChecks.cpp"; fi
        bash "$here/stage-engine.sh" "$stage"
        engine_src="$stage/upstream/orcaslicer/src"
        core="$engine_src/libslic3r"
        extra=("$core/Preset.cpp" "$core/PrintObject.cpp")
        if [[ "$2" != --desktop-profiles ]]; then
            extra+=("$core/LayerRegion.cpp" "$core/PerimeterGenerator.cpp" "$core/Arachne/SkeletalTrapezoidation.cpp")
        fi
        if [[ "$2" == --output || "$2" == --desktop-fixes ]]; then
            extra+=("$core/GCode.cpp" "$core/GCode/GCodeProcessor.cpp" "$core/GCode/SeamPlacer.cpp")
        fi
        cp "$here/PrinterPackage.hpp" "$here/BedAssets.hpp" "$here/DesktopProfiles.hpp" "$stage/Bridge/engine-cxx/"
        for patch in recipe-bridge restore-profiles desktop-import bed-bridge bed-export; do
            (cd "$stage" && git apply --no-index --whitespace=error --include='Bridge/engine-cxx/*' "$here/$patch.patch")
        done
    fi
    if [[ "$2" == --grid ]]; then
        test_source="$here/tests/GridChecks.cpp"
        (cd "$stage" && git apply --no-index --whitespace=error "$here/grid-bridge.patch")
        cp "$here/GridCopies.hpp" "$stage/Bridge/engine-cxx/"
    fi
    if [[ "$2" == --package ]]; then
        test_source="$here/tests/PlatePackageChecks.cpp"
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
        original="$here/upstream/upstream/orcaslicer/src"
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
