#!/bin/sh
# Build the unsigned arm64 iPad client. No signing, upload or printer access.
set -eu
cd "$(dirname "$0")"
if [ "${1:-}" = "--prototype" ]; then
    # Retain the original preview for regression checks only.
    xcodebuild -version
    xcrun --sdk iphoneos --show-sdk-version
    sh validation/check-core.sh
    xcodebuild -project iPadOrca.xcodeproj -scheme iPadOrca -jobs 2 \
      -configuration Release -destination 'generic/platform=iOS' \
      CODE_SIGNING_ALLOWED=NO build
    exit 0
fi
mode=device
if [ "$#" -eq 1 ] && [ "$1" = "--screenshots" ]; then
    mode=screenshots
    shift
    [ "$(uname -m)" = arm64 ] || { echo "Simulator requires Apple silicon." >&2; exit 1; }
fi
[ "$#" -eq 0 ] || { echo "Usage: sh ipad/check-mac.sh [--prototype|--screenshots]" >&2; exit 2; }
[ "$(uname -s)" = Darwin ] || { echo "The device build requires macOS and Xcode." >&2; exit 1; }

# Only provision an ephemeral GitHub-hosted Mac in the existing fork workflow.
if [ "${GITHUB_ACTIONS:-}" = true ] && [ "${RUNNER_ENVIRONMENT:-}" = github-hosted ]; then
    : "${RUNNER_TEMP:?Missing temporary directory}"
    git submodule update --init --depth 1 -- orcapad/upstream
    git -C orcapad/upstream submodule update --init --depth 1 -- upstream/orcaslicer
    # Reuse the version selection and XcodeGen pin from OrcaPad's sideload build.
    selection=$(mktemp "$RUNNER_TEMP/ipad-xcode.XXXXXXXX")
    GITHUB_ENV="$selection" bash orcapad/upstream/.github/scripts/select-xcode.sh
    DEVELOPER_DIR=$(sed -n 's/^DEVELOPER_DIR=//p' "$selection" | tail -1)
    : "${DEVELOPER_DIR:?No Xcode selected}"
    export DEVELOPER_DIR
    # Keep the runner's installed tools instead of rebuilding newer versions.
    export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_UPGRADE=1
    brew install bash gmp mpfr cmake ninja
    version=2.46.0
    checksum=4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806
    curl -fsSL --retry 2 --retry-all-errors -o "$RUNNER_TEMP/xcodegen.zip" \
      "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip"
    echo "$checksum  $RUNNER_TEMP/xcodegen.zip" | shasum -a 256 -c -
    ditto -x -k "$RUNNER_TEMP/xcodegen.zip" "$RUNNER_TEMP"
    PATH="$RUNNER_TEMP/xcodegen/bin:$PATH"
    export PATH
fi
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
xcodegen --version
exec bash orcapad/build.sh "$mode"
