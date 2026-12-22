#!/bin/sh
# Build the arm64 device app on a Mac with full Xcode. Does not install, sign,
# log into an Apple account or send a command to a printer.
set -eu
cd "$(dirname "$0")"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
swift test --package-path iPadOrca.swiftpm/Core -c release -j 2
swift run --package-path iPadOrca.swiftpm/Core -c release -j 2 iPadOrcaCheck "$PWD/Pyramid.stl"
xcodebuild -project iPadOrca.xcodeproj -scheme iPadOrca -jobs 2 \
  -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
