#!/bin/sh
# Run in a clean temporary directory unless a scratch location was provided.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swift validation/check-project.swift
swiftc -frontend -parse iPadOrca.swiftpm/App/*.swift
core=iPadOrca.swiftpm/Core
build=${IPAD_BUILD_DIR:-"$tmp/build"}
"${CXX:-c++}" -std=c++17 -ffp-contract=off -I"$core/Sources/OrcaCore" validation/gyroid.cpp -o "$tmp/gyroid"
python3 validation/gyroid_reference.py --mobile "$tmp/gyroid" --check
swift test --package-path "$core" --scratch-path "$build" -c release -j 2
swift run --package-path "$core" --scratch-path "$build" -c release -j 2 iPadOrcaCheck "$PWD/Pyramid.stl" "$tmp/layers.json"
swift run --skip-build --package-path "$core" --scratch-path "$build" -c release iPadOrcaCheck --filament-diameter-mm 1.75 "$PWD/Cube.stl" "$tmp/cube.json"
python3 validation/report.py "$tmp/layers.json" "$tmp/report.html" "$tmp/cube.json"
echo "Verified 200 sections from the binary pyramid and cube."
