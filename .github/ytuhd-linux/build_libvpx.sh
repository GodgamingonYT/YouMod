#!/bin/bash
# Build libvpx as a static library for arm64 iOS, cross-compiled on Linux
# with the Theos toolchain. Linux counterpart of YTUHD's macOS script.
#
# libvpx's configure calls xcrun/xcodebuild itself for darwin targets
# (to locate clang/ar/as/strip and probe SDK/Xcode versions), so this
# script puts fake xcrun/xcodebuild shims on PATH that answer with the
# Theos SDK and toolchain. (--enable-external-build is NOT usable here:
# in that mode libvpx's Makefile has no libvpx.a rule at all.)
# Output: vendor/libvpx_ios/libvpx.a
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
LD64="$TC/ld64.lld";           [ -x "$LD64" ]        || LD64="$(command -v ld64.lld || echo ld64.lld)"

MIN_IOS=11.0
TARGET="arm64-apple-ios$MIN_IOS"

echo "==> Building libvpx for arm64-darwin-gcc (Linux cross-compile)"
echo "    SDK   : $SDK"
echo "    CC    : $REAL_CLANG"
echo "    Output: $BUILD_DIR/libvpx.a"

mkdir -p "$BUILD_DIR/fakebin"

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

cat > "$BUILD_DIR/as-shim" <<EOF
#!/bin/bash
exec "$BUILD_DIR/clang-shim" -c "\$@"
EOF
chmod +x "$BUILD_DIR/as-shim"

# Fake xcrun: answer libvpx configure's --find/--show-sdk-path queries
# with the Theos toolchain.
cat > "$BUILD_DIR/fakebin/xcrun" <<EOF
#!/bin/bash
mode=""
tool=""
while [ \$# -gt 0 ]; do
    case "\$1" in
        --sdk) shift 2 ;;
        --find) mode=find; tool="\$2"; shift 2 ;;
        --show-sdk-path) mode=path; shift ;;
        --show-sdk-version) mode=version; shift ;;
        *) shift ;;
    esac
done
case "\$mode" in
    path) echo "$SDK" ;;
    version) echo "16.5" ;;
    find)
        case "\$tool" in
            clang) echo "$BUILD_DIR/clang-shim" ;;
            clang++) echo "$BUILD_DIR/clangxx-shim" ;;
            ar) echo "$LLVM_AR" ;;
            as) echo "$BUILD_DIR/as-shim" ;;
            strip) echo "$LLVM_STRIP" ;;
            ld) echo "$LD64" ;;
            *) command -v "\$tool" || echo "\$tool" ;;
        esac
        ;;
esac
EOF
chmod +x "$BUILD_DIR/fakebin/xcrun"

# Fake xcodebuild: configure probes the Xcode version (NEON gate needs
# >= 6.3; bitcode flags are added only when Xcode < 16).
cat > "$BUILD_DIR/fakebin/xcodebuild" <<EOF
#!/bin/bash
case "\$*" in
    *"-version Path"*) echo "$SDK" ;;
    *"-version"*) printf "Xcode 16.0\nBuild version 16A242d\n" ;;
    *) echo "$SDK" ;;
esac
EOF
chmod +x "$BUILD_DIR/fakebin/xcodebuild"

export PATH="$BUILD_DIR/fakebin:$PATH"

cd "$BUILD_DIR"

CC="$BUILD_DIR/clang-shim" \
CXX="$BUILD_DIR/clangxx-shim" \
AR="$LLVM_AR" RANLIB="$LLVM_RANLIB" STRIP="$LLVM_STRIP" NM="$LLVM_NM" \
"$LIBVPX_SRC/configure" \
    --target=arm64-darwin-gcc \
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
