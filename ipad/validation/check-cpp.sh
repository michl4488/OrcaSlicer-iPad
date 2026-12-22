#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
core=iPadOrca.swiftpm/Core/Sources/OrcaCore
out=$(mktemp -d)
trap 'rm -f "$out/check"; rmdir "$out"' EXIT
"${CXX:-c++}" -std=c++17 -ffp-contract=off -fno-omit-frame-pointer -fsanitize=address,undefined -fno-sanitize-recover=all -I"$core" -I"$core/include" "$core"/clipper2/*.cpp "$core/Slice.cpp" validation/bridge.cpp -o "$out/check"
"$out/check"
echo "C bridge checks passed."
