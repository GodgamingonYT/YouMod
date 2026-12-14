#!/bin/bash
# Build libvpx as a static library for arm64 iOS, cross-compiled on Linux
# with the Theos toolchain. Linux counterpart of YTUHD's macOS script
# (which uses xcrun/sysctl). Output: vendor/libvpx_ios/libvpx.a
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LIBVPX_SRC="$SCRIPT_DIR/libvpx"
BUILD_DIR="$SCRIPT_DIR/libvpx_ios"

: "${THEOS:?THEOS is not set}"
SDK="$(ls -d "$THEOS"/sdks/iPhoneOS*.sdk | sort -V | tail -n 1)"
TC="$THEOS/toolchain/linux/iphone/bin"

REAL_CLANG="$TC/clang";     [ -x "$REAL_CLANG" ]   || REAL_CLANG="$(command -v clang)"
REAL_CLANGXX="$TC/clang++"; [ -x "$REAL_CLANGXX" ] || REAL_CLANGXX="$(command -v clang++)"
LLVM_AR="$TC/llvm-ar";         [ -x "$LLVM_AR" ]     || LLVM_AR="$(command -v llvm-ar || echo ar)"
LLVM_RANLIB="$TC/llvm-ranlib"; [ -x "$LLVM_RANLIB" ] || LLVM_RANLIB="$(command -v llvm-ranlib || echo ranlib)"
LLVM_STRIP="$TC/llvm-strip";   [ -x "$LLVM_STRIP" ]  || LLVM_STRIP="$(command -v llvm-strip || echo strip)"
LLVM_NM="$TC/llvm-nm";         [ -x "$LLVM_NM" ]     || LLVM_NM="$(command -v llvm-nm || echo nm)"

MIN_IOS=11.0
TARGET="arm64-apple-ios$MIN_IOS"

echo "==> Building libvpx for arm64-darwin-gcc (Linux cross-compile)"
echo "    SDK   : $SDK"
echo "    CC    : $REAL_CLANG"
echo "    Output: $BUILD_DIR/libvpx.a"

mkdir -p "$BUILD_DIR"

# libvpx's darwin target injects "-arch arm64" into CFLAGS/LDFLAGS/ASFLAGS.
# Linux clang wants a target triple instead, so wrap clang in a shim that
# drops -arch and injects -target/-isysroot.
make_shim() {
    local out="$1" real="$2"
    cat > "$out" <<EOF
#!/bin/bash
args=()
skip=0
for a in "\$@"; do
    if [ \$skip = 1 ]; then skip=0; continue; fi
    case "\$a" in
        -arch) skip=1 ;;
        -arch=*) ;;
        *) args+=("\$a") ;;
    esac
done
exec "$real" -target $TARGET -isysroot "$SDK" "\${args[@]}"
EOF
    chmod +x "$out"
}
make_shim "$BUILD_DIR/clang-shim" "$REAL_CLANG"
make_shim "$BUILD_DIR/clangxx-shim" "$REAL_CLANGXX"

cd "$BUILD_DIR"

# --enable-external-build: libvpx's darwin toolchain setup otherwise calls
# xcrun/xcodebuild itself (configure.sh) to locate clang/ar/as and probe the
# SDK/Xcode versions, which cannot work on Linux. In external-build mode it
# takes CC/CXX/AS/AR/... from the environment and skips those probes.
CC="$BUILD_DIR/clang-shim" \
CXX="$BUILD_DIR/clangxx-shim" \
AS="$BUILD_DIR/clang-shim -c" \
AR="$LLVM_AR" RANLIB="$LLVM_RANLIB" STRIP="$LLVM_STRIP" NM="$LLVM_NM" \
"$LIBVPX_SRC/configure" \
    --target=arm64-darwin-gcc \
    --enable-external-build \
    --disable-examples \
    --disable-tools \
    --disable-docs \
    --disable-unit-tests \
    --disable-vp8 \
    --disable-vp9-encoder \
    --enable-vp9-decoder \
    --extra-cflags="-miphoneos-version-min=$MIN_IOS"

make -j"$(nproc)" libvpx.a

echo "==> Done: $BUILD_DIR/libvpx.a"
