#!/bin/sh
# Host checks or an unsigned static archive for a physical arm64 iPad.
set -eu
cd "$(dirname "$0")"
if [ "$#" -ne 2 ]; then
    echo "Usage: sh check.sh host|ipad /absolute/build/directory" >&2
    exit 2
fi
build=$2
case "$build" in /*) ;; *) echo "Use an absolute build directory" >&2; exit 2 ;; esac
case "$1" in
    host)
        cmake -S . -B "$build" -DCMAKE_BUILD_TYPE=Release
        clang -target arm64-apple-ios17.0 -std=c11 -ffreestanding -Wall -Werror \
            -I../iPadOrca.swiftpm/Core/Sources/OrcaCore/include -c abi.c -o "$build/abi-ios.o"
        cmake --build "$build" --config Release --parallel 2
        ctest --test-dir "$build" -C Release --output-on-failure --no-tests=error
        ;;
    ipad)
        sdk=$(xcrun --sdk iphoneos --show-sdk-path)
        cmake -S . -B "$build" -G Xcode -DCMAKE_SYSTEM_NAME=iOS \
            -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_SYSROOT="$sdk" \
            -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
            -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO
        cmake --build "$build" --target iPadOrcaEngine --config Release --parallel 2
        archive="$build/archive/libiPadOrcaEngine.a"
        xcrun lipo "$archive" -verify_arch arm64
        echo "Verified arm64 archive at $archive"
        ;;
    *) echo "Expected host or ipad" >&2; exit 2 ;;
esac
