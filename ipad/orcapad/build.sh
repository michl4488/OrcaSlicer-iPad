#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# iPad Orca integration, 2026-12-26. See ../AUTHORS.md.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
pad="$here/upstream"
engine="$here/desktop"
pin=7e5e564a063a2d63226db25960a82c1b5247d181
core=3c88cf761ea11187b6b7fb48b2e0dd85ddf8a49a
mode="${1:-check}"
fail() { echo "iPad Orca: $*" >&2; exit 1; }
case "$mode" in check|host|doctor|project|simulator|device|screenshots) ;; *) fail "usage: bash $0 [check|host|doctor|project|simulator|device|screenshots]" ;; esac
export ORCAPAD_SLICES=device
if [ "$mode" = screenshots ] || [ "$mode" = simulator ]; then
    [ "$(uname -m)" = arm64 ] || fail "simulator requires an arm64 Mac"
    export ORCAPAD_SLICES=simulator
fi
if [ "$mode" = screenshots ]; then
    [ -n "${SCREENSHOT_DIR:-}" ] || fail "set SCREENSHOT_DIR to a new absolute path"
    bash "$here/sim-screenshots.sh" prepare
fi

verify_checkout() {
    local parent="$1" path="$2" expected="$3"
    [ "$(git -C "$parent" rev-parse "HEAD:$path")" = "$expected" ] || fail "unexpected gitlink: $path"
    [ -e "$parent/$path/.git" ] || fail "initialize $path as described in README.md"
    [ "$(git -C "$parent/$path" rev-parse HEAD)" = "$expected" ] || fail "wrong checkout: $path"
    git -C "$parent/$path" diff --quiet HEAD -- || fail "modified dependency: $path"
}
verify_checkout "$root" ipad/orcapad/upstream "$pin"
verify_checkout "$root" ipad/orcapad/desktop "$core"
grep -Fxq 'set(SoftFever_VERSION "2.5.5")' "$engine/version.inc" || fail "wrong engine version"
cmp "$root/LICENSE.txt" "$pad/LICENSE"
cmp "$pad/LICENSE" "$engine/LICENSE.txt"
echo "OrcaPad $pin / OrcaSlicer 2.5.5 $core"
if [ "$mode" = host ]; then
    [ "$(uname -s)" = Linux ] || fail "host contracts require Linux"
    export CXX="${CXX:-$(command -v clang++ || true)}"
    [ -x "$CXX" ] || fail "set CXX to the full path of clang++"
    # Keep host objects isolated by both source pins, including generated version headers.
    host="$root/ipad/.build/orcapad/host-$pin-$core"
    mkdir -p "$host/upstream" "$pad/Bridge/cache"
    git -C "$pad" archive "$pin" Bridge | tar -xf - -C "$host"
    ln -sfn "$engine" "$host/upstream/orcaslicer"
    ln -sfn "$pad/Bridge/cache" "$host/Bridge/cache"
    exec bash "$host/Bridge/build-host-tests.sh"
fi

# Check the same inputs before creating a staging directory or fetching dependencies.
if [ "$mode" != check ]; then
    [ "$(uname -s)" = Darwin ] || fail "$mode requires macOS and Xcode"
    for tool in brew xcodegen xcrun xcodebuild cmake ninja python3; do
        command -v "$tool" >/dev/null || fail "missing $tool"
    done
    case "$root" in *' '*) fail "the upstream object cache requires a path without spaces" ;; esac
    export BUNDLE_ID="${BUNDLE_ID:-io.github.michl4488.iPadOrca}"
    [[ "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || fail "invalid bundle identifier"
    export BUILD_NUMBER=12 MARKETING_VERSION=0.1.0
    ORCAPAD_SOURCE_REF="michl4488/OrcaSlicer-iPad+$(git -C "$root" rev-parse HEAD)"
    export ORCAPAD_SOURCE_REF
    git -C "$root" diff --quiet HEAD -- ipad/orcapad || fail "commit integration changes before project generation"
    brew_bash="$(brew --prefix)/bin/bash"
fi

if [ "$mode" = doctor ]; then
    if [ ! -x "$brew_bash" ] || ! "$brew_bash" -c '(( BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 3) ))'; then
        fail "install Homebrew Bash 4.3 or later (brew install bash)"
    fi
    gmp_header="${ORCAPAD_GMP_H:-$(brew --prefix gmp)/include/gmp.h}"
    mpfr_header="${ORCAPAD_MPFR_H:-$(brew --prefix mpfr)/include/mpfr.h}"
    { [ -f "$gmp_header" ] && [ -r "$gmp_header" ]; } || fail "missing gmp.h (brew install gmp)"
    { [ -f "$mpfr_header" ] && [ -r "$mpfr_header" ]; } || fail "missing mpfr.h (brew install mpfr)"
    python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))' || fail "select Python 3.10 or later"
    xcodebuild -version || fail "select full Xcode and complete first launch"
    sdk="$(xcrun --sdk iphoneos --show-sdk-path)" || fail "install the iOS SDK in Xcode"
    [ -d "$sdk" ] || fail "invalid iOS SDK path"
    for tool in clang++ swiftc; do
        xcrun --sdk iphoneos --find "$tool" >/dev/null || fail "missing $tool in the selected toolchain"
    done
    xcodegen --version || fail "check the XcodeGen installation"
    echo "iOS SDK $sdk"
    echo "iPad Orca $MARKETING_VERSION ($BUILD_NUMBER) · $BUNDLE_ID · $ORCAPAD_SOURCE_REF"
    echo "Local prerequisites found. Dependencies, compilation and signing remain untested."
    exit 0
fi

out="$root/ipad/.build/orcapad"
mkdir -p "$out"
stage="$(mktemp -d "$out/client.XXXXXXXX")"
if [ "$mode" = check ]; then trap 'rm -rf "$stage"' EXIT; fi
# Use tracked client sources only. Never copy a checked-in engine archive.
git -C "$pad" archive "$pin" Sources Bridge Distribution Package.swift App-Info.plist LICENSE THIRD_PARTY.md \
    ':(exclude)Sources/OrcaPad/Resources/system/**' |
    tar -xf - -C "$stage"
(
    cd "$stage"
    export GIT_CEILING_DIRECTORIES="$out"
    git apply --no-index --whitespace=error "$here/offline.patch"
    git apply --no-index --whitespace=error "$here/touch.patch"
    git apply --no-index --whitespace=error "$here/profiles.patch"
    git apply --no-index --whitespace=error "$here/pencil.patch"
    git apply --no-index --whitespace=error "$here/stroke.patch"
    git apply --no-index --whitespace=error "$here/workflow.patch"
    git apply --no-index --whitespace=error "$here/session.patch"
    git apply --no-index --whitespace=error "$here/measure.patch"
    git apply --no-index --whitespace=error "$here/thermal.patch"
    git apply --no-index --whitespace=error "$here/package.patch"
    git apply --no-index --whitespace=error "$here/open-plate.patch"
    git apply --no-index --whitespace=error "$here/compare.patch"
    git apply --no-index --whitespace=error "$here/grid-bridge.patch"
    git apply --no-index --whitespace=error "$here/grid-ui.patch"
    git apply --no-index --whitespace=error "$here/recipe-bridge.patch"
    git apply --no-index --whitespace=error "$here/recipe-ui.patch"
    git apply --no-index --whitespace=error "$here/relabel.patch"
    git apply --no-index --whitespace=error "$here/paint-change.patch"
    git apply --no-index --whitespace=error "$here/slice-info.patch"
    git apply --no-index --whitespace=error "$here/readback.patch"
    git apply --no-index --whitespace=error "$here/layer-playback.patch"
    git apply --no-index --whitespace=error "$here/restore-profiles.patch"
    git apply --no-index --whitespace=error "$here/profile-comparison.patch"
    git apply --no-index --whitespace=error "$here/desktop-import.patch"
    git apply --no-index --whitespace=error "$here/bed-bridge.patch"
    git apply --no-index --whitespace=error "$here/bed-viewer.patch"
    git apply --no-index --whitespace=error "$here/bed-export.patch"
    git apply --no-index --whitespace=error "$here/plate-rows.patch"
    git apply --no-index --whitespace=error "$here/bed-warning-display.patch"
    git apply --no-index --whitespace=error "$here/timelapse-review.patch"
    git apply --no-index --whitespace=error "$here/source-navigation.patch"
    git apply --no-index --whitespace=error "$here/project-save.patch"
    git apply --no-index --whitespace=error "$here/navigation.patch"
    git apply --no-index --whitespace=error "$here/workspace-menus.patch"
    git apply --no-index --whitespace=error "$here/preview-totals.patch"
    bash "$here/stage-profiles.sh" "$stage"
    bash "$here/stage-engine.sh" "$stage"
    python3 -B "$here/stage_settings.py" "$stage"
    # Replace the pinned upstream app icon in the disposable client stage.
    cp "$here/AppIcon.appiconset/AppIcon-1024.png" "$here/AppIcon.appiconset/AppIcon-1024-Dark.png" \
        Distribution/AppIcon.xcassets/AppIcon.appiconset/
    python3 - <<'PYTHON'
import json
import plistlib
from pathlib import Path

path = Path("App-Info.plist")
info = plistlib.loads(path.read_bytes())
uti = "ie.duz.orcapad.gcode"
info["CFBundleDocumentTypes"].append({
    "CFBundleTypeName": "G-code preview", "CFBundleTypeRole": "Viewer",
    "LSHandlerRank": "Alternate", "LSItemContentTypes": [uti],
})
info.setdefault("UTImportedTypeDeclarations", []).append({
    "UTTypeIdentifier": uti, "UTTypeDescription": "G-code toolpaths",
    "UTTypeConformsTo": ["public.data"],
    "UTTypeTagSpecification": {"public.filename-extension": ["gcode", "gco", "ngc", "g"]},
})
for suffix in ("printer", "filament"):
    info["UTImportedTypeDeclarations"].append({
        "UTTypeIdentifier": f"io.github.michl4488.orca-{suffix}",
        "UTTypeDescription": f"OrcaSlicer {suffix} presets",
        "UTTypeConformsTo": ["public.zip-archive"],
        "UTTypeTagSpecification": {"public.filename-extension": ["orca_" + suffix]},
    })
path.write_bytes(plistlib.dumps(info, sort_keys=False))

icon_path = Path("Distribution/AppIcon.xcassets/AppIcon.appiconset/Contents.json")
icons = json.loads(icon_path.read_text())
icons["images"].append({
    "appearances": [{"appearance": "luminosity", "value": "dark"}],
    "filename": "AppIcon-1024-Dark.png",
    "idiom": "universal", "platform": "ios", "size": "1024x1024",
})
icon_path.write_text(json.dumps(icons, indent=2) + "\n")
PYTHON
    python3 -B "$here/bambu_ids.py" Bridge/engine-cxx/BambuFilamentIDs.hpp
    cp "$here/PrinterPackage.hpp" "$here/BedAssets.hpp" "$here/DesktopProfiles.hpp" "$here/PlateArchive.hpp" "$here/GridCopies.hpp" Bridge/engine-cxx/
    cp "$here/PlateFiles.swift" Sources/OrcaPad/Services/
    cp "$here/DeviceCheck.swift" "$here/PlateWorkflow.swift" "$here/SessionRevision.swift" "$here/ProjectSaveSheet.swift" Sources/OrcaPad/App/
    cp "$here/GcodeNavigation.swift" "$here/PreviewInspection.swift" "$here/PreviewLayerJump.swift" "$here/PreviewMoves.swift" Sources/OrcaPad/Features/Preview/
    cp "$here/PaintChange.swift" "$here/PencilBrush.swift" "$here/PencilInput.swift" Sources/OrcaPad/Viewer/
    cp "$here/DesktopProfiles.swift" "$here/PresetFiles.swift" "$here/PresetCatalog.swift" Sources/OrcaPad/Features/Prepare/
    cp "$here/GridCopies.swift" "$here/TransformEntry.swift" "$here/RelativeTransform.swift" "$here/ObjectBrowser.swift" Sources/OrcaPad/Features/Plate/
    cp "$here/BedArtwork.swift" "$here/CameraGesturePair.swift" Sources/OrcaPad/Viewer/
    cp "$here/GcodeExport.swift" "$here/PreviewLoadQueue.swift" Sources/OrcaPad/Services/
    rm -rf Sources/OrcaPad/Resources/Plugins
    bash -n Distribution/build-sideload.sh
    python3 -B "$here/check.py" "$stage" "$pad"
    if [ "$(uname -s)" = Darwin ]; then
        xcrun --sdk macosx swiftc -swift-version 6 Sources/OrcaPad/Services/GcodeExport.swift \
            "$here/ExportChecks.swift" -o "$stage/export-checks"
        "$stage/export-checks"
    fi
)
if [ "$mode" = check ]; then exit 0; fi
export RUNNER_TEMP="$stage/work" OUT_DIR="$stage/output"
# Only local builds can opt into reuse. Never substitute a device library for Simulator.
fingerprint=""
if [ "${GITHUB_ACTIONS:-}" != true ]; then
    echo "Local stage: $stage"
    sdk=iphoneos
    if [ "$ORCAPAD_SLICES" = simulator ]; then sdk=iphonesimulator; fi
    xcode="$(xcodebuild -version)"
    sdk_build="$(xcrun --sdk "$sdk" --show-sdk-build-version)"
    compiler="$(xcrun --sdk "$sdk" clang++ --version)"
    tools="$xcode / $sdk_build / $compiler"
    fingerprint="$(python3 -B "$here/engine_reuse.py" key "$stage" "$ORCAPAD_SLICES" "$tools" "$pin" "$core" \
        "${ORCAPAD_GMP_H:-$(brew --prefix gmp)/include/gmp.h}" "${ORCAPAD_MPFR_H:-$(brew --prefix mpfr)/include/mpfr.h}")"
fi
if [ -n "$fingerprint" ] && [ -n "${IPAD_ORCA_REUSE_STAGE:-}" ]; then
    python3 -B "$here/engine_reuse.py" reuse "$stage" "$fingerprint" "$IPAD_ORCA_REUSE_STAGE"
    echo "Reused verified $ORCAPAD_SLICES XCFramework"
else
    # Build the staged bridge with the pinned engine and the normal dependency cache.
    mkdir -p "$pad/Bridge/cache"
    ln -s "$pad/Bridge/cache" "$stage/Bridge/cache"
    # Populate the same cache build-core checks, before the lengthy OCCT build.
    "$brew_bash" "$here/prefetch.sh" "$stage/Bridge/engine-sources.sh"
    "$brew_bash" "$stage/Bridge/build-xcframework.sh" "$stage/Prebuilt"
fi
slice="$stage/Prebuilt/OrcaBridgeCore.xcframework/ios-arm64"
if [ "$ORCAPAD_SLICES" = simulator ]; then slice="$slice-simulator"; fi
cmp "$stage/Bridge/engine-cxx/orca_bridge.h" "$slice/Headers/orca_bridge.h" ||
    fail "packaged bridge header does not match the pinned source"
archive="$slice/libOrcaBridgeCore.a"
xcrun lipo "$archive" -verify_arch arm64
xcrun ar -t "$archive" > "$stage/members.txt"
grep -Fq 'oneTBB_src_tbb_task_dispatcher.cpp.o' "$stage/members.txt" || fail "missing oneTBB dispatcher"
if [ -n "$fingerprint" ]; then
    python3 -B "$here/engine_reuse.py" record "$stage" "$fingerprint"
fi
if [ "$mode" = screenshots ]; then
    # Only this temporary simulator project gets the offline UI test target.
    mv "$stage/Distribution/UITests" "$stage/Distribution/OrcaPadTests"
    mkdir "$stage/Distribution/UITests"
    cp "$here/simulator/WorkflowTests.swift" "$stage/Distribution/UITests/"
    exec bash "$here/sim-screenshots.sh" capture "$stage"
elif [ "$mode" = project ] || [ "$mode" = simulator ]; then
    bash "$stage/Distribution/build-sideload.sh" --project-only
else
    bash "$stage/Distribution/build-sideload.sh"
fi
echo "Generated project location: $stage/Distribution/OrcaPad.xcodeproj"
