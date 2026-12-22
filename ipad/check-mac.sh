#!/bin/sh
# Build the arm64 device app on a Mac with full Xcode. Does not install, sign,
# log into an Apple account or send a command to a printer.
set -eu
cd "$(dirname "$0")"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
swift test --package-path Schicht.swiftpm/Core -c release -j 2
swift run --package-path Schicht.swiftpm/Core -c release -j 2 SchichtCheck "$PWD/Pyramide.stl"
xcodebuild -project Schicht.xcodeproj -scheme Schicht -jobs 2 \
  -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
