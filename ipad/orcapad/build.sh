#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# iPad Orca integration, 2026-12-26. See ../AUTHORS.md.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
pad="$here/upstream"
engine="$pad/upstream/orcaslicer"
pin=7e5e564a063a2d63226db25960a82c1b5247d181
core=74449c731fb5ebcbb13dd950aa2016feef83a76c
mode="${1:-check}"
fail() { echo "iPad Orca: $*" >&2; exit 1; }
case "$mode" in check|host|project|device) ;; *) fail "usage: bash $0 [check|host|project|device]" ;; esac

verify_checkout() {
    local parent="$1" path="$2" expected="$3"
    [ "$(git -C "$parent" rev-parse "HEAD:$path")" = "$expected" ] || fail "unexpected gitlink: $path"
    [ -e "$parent/$path/.git" ] || fail "initialize $path as described in README.md"
    [ "$(git -C "$parent/$path" rev-parse HEAD)" = "$expected" ] || fail "wrong checkout: $path"
    git -C "$parent/$path" diff --quiet HEAD -- || fail "modified dependency: $path"
}
verify_checkout "$root" ipad/orcapad/upstream "$pin"
verify_checkout "$pad" upstream/orcaslicer "$core"
grep -Fxq 'set(SoftFever_VERSION "2.5.4")' "$engine/version.inc" || fail "wrong engine version"
cmp "$root/LICENSE.txt" "$pad/LICENSE"
cmp "$pad/LICENSE" "$engine/LICENSE.txt"
echo "OrcaPad $pin / OrcaSlicer 2.5.4 $core"
if [ "$mode" = host ]; then
    [ "$(uname -s)" = Linux ] || fail "host contracts require Linux"
    export CXX="${CXX:-$(command -v clang++ || true)}"
    [ -x "$CXX" ] || fail "set CXX to the full path of clang++"
    exec bash "$pad/Bridge/build-host-tests.sh"
fi

out="$root/ipad/.build/orcapad"
mkdir -p "$out"
stage="$(mktemp -d "$out/client.XXXXXXXX")"
if [ "$mode" = check ]; then trap 'rm -rf "$stage"' EXIT; fi
# Use tracked client sources only. Never copy a checked-in engine archive.
git -C "$pad" archive "$pin" Sources Bridge Distribution Package.swift App-Info.plist LICENSE THIRD_PARTY.md |
    tar -xf - -C "$stage"
(
    cd "$stage"
    export GIT_CEILING_DIRECTORIES="$out"
    git apply --no-index --whitespace=error "$here/offline.patch"
    git apply --no-index --whitespace=error "$here/touch.patch"
    git apply --no-index --whitespace=error "$here/profiles.patch"
    git apply --no-index --whitespace=error "$here/pencil.patch"
    git apply --no-index --whitespace=error "$here/stroke.patch"
    cp "$here/PencilBrush.swift" "$here/PencilInput.swift" Sources/OrcaPad/Viewer/
    cp "$here/PresetFiles.swift" Sources/OrcaPad/Features/Prepare/
    cp "$here/TransformEntry.swift" Sources/OrcaPad/Features/Plate/
    cp "$here/CameraGesturePair.swift" Sources/OrcaPad/Viewer/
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
[ "$(uname -s)" = Darwin ] || fail "$mode requires macOS and Xcode"
for tool in brew xcodegen xcrun xcodebuild cmake ninja; do
    command -v "$tool" >/dev/null || fail "missing $tool"
done
case "$root" in *' '*) fail "the upstream object cache requires a path without spaces" ;; esac
export BUNDLE_ID="${BUNDLE_ID:-io.github.michl4488.iPadOrca}"
[[ "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || fail "invalid bundle identifier"
export BUILD_NUMBER=5 MARKETING_VERSION=0.0.5
ORCAPAD_SOURCE_REF="michl4488/OrcaSlicer-iPad+$(git -C "$root" rev-parse HEAD)"
export ORCAPAD_SOURCE_REF
git -C "$root" diff --quiet HEAD -- ipad/orcapad || fail "commit integration changes before archiving"
export RUNNER_TEMP="$stage/work" OUT_DIR="$stage/output"
export ORCAPAD_SLICES=device
brew_bash="$(brew --prefix)/bin/bash"
# Build the staged bridge with the pinned engine and the normal dependency cache.
mkdir -p "$stage/upstream" "$pad/Bridge/cache"
ln -s "$engine" "$stage/upstream/orcaslicer"
ln -s "$pad/Bridge/cache" "$stage/Bridge/cache"
# Populate the same cache build-core checks, before the lengthy OCCT build.
"$brew_bash" "$here/prefetch.sh" "$stage/Bridge/engine-sources.sh"
"$brew_bash" "$stage/Bridge/build-xcframework.sh" "$stage/Prebuilt"
slice="$stage/Prebuilt/OrcaBridgeCore.xcframework/ios-arm64"
cmp "$stage/Bridge/engine-cxx/orca_bridge.h" "$slice/Headers/orca_bridge.h" ||
    fail "packaged bridge header does not match the pinned source"
archive="$slice/libOrcaBridgeCore.a"
xcrun lipo "$archive" -verify_arch arm64
xcrun ar -t "$archive" > "$stage/members.txt"
grep -Fq 'oneTBB_src_tbb_task_dispatcher.cpp.o' "$stage/members.txt" || fail "missing oneTBB dispatcher"
if [ "$mode" = project ]; then
    bash "$stage/Distribution/build-sideload.sh" --project-only
else
    bash "$stage/Distribution/build-sideload.sh"
fi
echo "Generated project location: $stage/Distribution/OrcaPad.xcodeproj"
