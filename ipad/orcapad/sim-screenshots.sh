#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (c) 2026 OrcaPad contributors
# Adapted from Distribution/sim-screenshots.sh for iPad Orca's offline client.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${SCREENSHOT_DIR:?Missing screenshot directory}
fail() { echo "::error::$*" >&2; exit 1; }
limited() { perl -e 'alarm shift; exec @ARGV or die "exec: $!"' "$@"; }

if [ "$1" = prepare ]; then
    [[ "$out" = /* && ! -e "$out" ]] || fail "Use a new absolute screenshot directory"
    mkdir -p "$out"
    {
        echo "Commit $(git -C "$here" rev-parse HEAD)"
        echo "Host $(uname -m)"
        xcodebuild -version
        xcrun --sdk iphonesimulator --show-sdk-version
        echo "Fixture $(shasum -a 256 "$here/../Cube.stl" | cut -d ' ' -f1) Cube.stl"
    } > "$out/environment.txt"
    limited 90 xcrun simctl list -j runtimes | python3 -B "$here/simulator/evidence.py" select > "$out/simulator.txt"
    cat "$out/simulator.txt"
    exit 0
fi

[ "$1" = capture ] || fail "Expected prepare or capture"
stage=${2:?Missing staged offline client}
work=$stage/work/screens
mkdir -p "$work"
IFS=$'\t' read -r device runtime model os < "$out/simulator.txt"
echo "Testing $model on $os with $MARKETING_VERSION ($BUILD_NUMBER)" | tee -a "$out/environment.txt"
[ -d "$stage/Prebuilt/OrcaBridgeCore.xcframework/ios-arm64-simulator" ] || fail "Missing simulator slice"
cp "$here/../Cube.stl" "$out/Cube.stl"
xcodegen generate --spec "$stage/Distribution/project.yml" --project "$stage/Distribution"
if ! xcodebuild -project "$stage/Distribution/OrcaPad.xcodeproj" -scheme OrcaPadApp \
        -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath "$work/dd" ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
        DEVELOPMENT_TEAM="" PROVISIONING_PROFILE_SPECIFIER="" build-for-testing > "$work/build.log" 2>&1; then
    grep -m 8 -E 'error:|BUILD FAILED' "$work/build.log" || tail -8 "$work/build.log"
    fail "Simulator build-for-testing failed"
fi
runs=("$work/dd/Build/Products/"*.xctestrun)
[[ ${#runs[@]} = 1 && -f "${runs[0]}" ]] || fail "Expected one generated test plan"
udid=$(limited 90 xcrun simctl create "ipad-orca-$BUILD_NUMBER" "$device" "$runtime")
cleanup() {
    limited 45 xcrun simctl shutdown "$udid" || true
    limited 45 xcrun simctl delete "$udid" || true
}
trap cleanup EXIT
limited 180 xcrun simctl bootstatus "$udid" -b >/dev/null
export TEST_RUNNER_SHOTS_DIR="$out"
status=0
limited 1200 xcodebuild test-without-building -xctestrun "${runs[0]}" -destination "id=$udid" \
    -parallel-testing-enabled NO -only-testing:OrcaPadUITests/WorkflowTests \
    -resultBundlePath "$work/screens.xcresult" > "$work/tests.log" 2>&1 || status=$?
grep -m 15 -E "^Test Case .*(passed|failed|skipped)|: error:" "$work/tests.log" || true
python3 -B "$here/simulator/evidence.py" inventory "$out"
[ "$status" = 0 ] || fail "Offline XCUITest failed ($status)"
