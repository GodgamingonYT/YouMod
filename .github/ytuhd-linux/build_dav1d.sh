#!/bin/bash
# Build dav1d as a static library for arm64 iOS, cross-compiled on Linux
# with the Theos toolchain. Linux counterpart of YTUHD's macOS script
# (which uses xcrun/sysctl and -arch). Output: vendor/dav1d_ios/libdav1d.a
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DAV1D_SRC="$SCRIPT_DIR/dav1d"
BUILD_DIR="$SCRIPT_DIR/dav1d_ios"

: "${THEOS:?THEOS is not set}"
SDK="$(ls -d "$THEOS"/sdks/iPhoneOS*.sdk | sort -V | tail -n 1)"
TC="$THEOS/toolchain/linux/iphone/bin"

CLANG="$TC/clang";     [ -x "$CLANG" ]   || CLANG="$(command -v clang)"
CLANGXX="$TC/clang++"; [ -x "$CLANGXX" ] || CLANGXX="$(command -v clang++)"
LLVM_AR="$TC/llvm-ar";       [ -x "$LLVM_AR" ]    || LLVM_AR="$(command -v llvm-ar || echo ar)"
LLVM_STRIP="$TC/llvm-strip"; [ -x "$LLVM_STRIP" ] || LLVM_STRIP="$(command -v llvm-strip || echo strip)"

MIN_IOS=11.0
TARGET="arm64-apple-ios$MIN_IOS"

mkdir -p "$BUILD_DIR"

CROSS_FILE="$BUILD_DIR/arm64-iPhoneOS.meson"
cat > "$CROSS_FILE" <<MESON
[binaries]
c      = ['$CLANG', '-target', '$TARGET', '-isysroot', '$SDK']
cpp    = ['$CLANGXX', '-target', '$TARGET', '-isysroot', '$SDK']
objc   = ['$CLANG', '-target', '$TARGET', '-isysroot', '$SDK']
objcpp = ['$CLANGXX', '-target', '$TARGET', '-isysroot', '$SDK']
ar     = '$LLVM_AR'
strip  = '$LLVM_STRIP'

[built-in options]
c_args        = ['-miphoneos-version-min=$MIN_IOS']
cpp_args      = ['-miphoneos-version-min=$MIN_IOS']
c_link_args   = ['-miphoneos-version-min=$MIN_IOS']
cpp_link_args = ['-miphoneos-version-min=$MIN_IOS']

[properties]
needs_exe_wrapper = true

[host_machine]
system     = 'darwin'
subsystem  = 'ios'
kernel     = 'xnu'
cpu_family = 'aarch64'
cpu        = 'aarch64'
endian     = 'little'
MESON

echo "==> Building dav1d for arm64 iOS (min $MIN_IOS, Linux cross-compile)"
echo "    SDK   : $SDK"
echo "    Output: $BUILD_DIR/libdav1d.a"

MESON_BUILD="$BUILD_DIR/meson_build"

meson setup "$MESON_BUILD" "$DAV1D_SRC" \
    --cross-file "$CROSS_FILE" \
    --default-library=static \
    --prefix="$BUILD_DIR/install" \
    -Denable_tools=false \
    -Denable_tests=false \
    -Denable_examples=false \
    -Dlogging=false \
    --wipe 2>/dev/null || \
meson setup "$MESON_BUILD" "$DAV1D_SRC" \
    --cross-file "$CROSS_FILE" \
    --default-library=static \
    --prefix="$BUILD_DIR/install" \
    -Denable_tools=false \
    -Denable_tests=false \
    -Denable_examples=false \
    -Dlogging=false

meson compile -C "$MESON_BUILD" -j"$(nproc)"
meson install -C "$MESON_BUILD" --no-rebuild

cp "$BUILD_DIR/install/lib/libdav1d.a" "$BUILD_DIR/libdav1d.a"

echo "==> Done: $BUILD_DIR/libdav1d.a"
