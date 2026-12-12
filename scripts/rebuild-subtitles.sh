#!/bin/bash
# Maintainers only. SwiftPM uses the checked-in archive, including offline.
set -euo pipefail
[[ $(uname -m) == arm64 && $(uname -s) == Darwin ]] || { echo "Run on Apple Silicon." >&2; exit 1; }
root=$(cd "$(dirname "$0")/.." && pwd)
vendor="$root/Vendor"
mkdir -p "$root/.build"
work=$(mktemp -d "$root/.build/subtitles.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
if [[ -n ${FRIBIDI_SOURCE:-} ]]; then
    cp -R "$FRIBIDI_SOURCE" "$work/fribidi-1.0.18"
fi
cd "$work"

unpack() {
    local url=$1 hash=$2 file=${1##*/}
    if [[ -f $url ]]; then
        cp "$url" "$file"
    else
        curl -fLSs --retry 3 "$url" -o "$file"
    fi
    echo "$hash  $file" | shasum -a 256 --check
    tar -xf "$file"
}

if [[ -z ${FRIBIDI_SOURCE:-} ]]; then
    unpack "$vendor/fribidi-1.0.18.tar.xz" \
        1de5e8073d035388b71d0b2d452b1da1f8caeea8a7702997b401fe1b6250727f
fi
unpack https://downloads.sourceforge.net/project/freetype/freetype2/2.15.0/freetype-2.15.0.tar.xz \
    93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5
unpack https://github.com/harfbuzz/harfbuzz/releases/download/15.1.0/harfbuzz-15.1.0.tar.xz \
    0fc7c565443a5f4be7da65ac5ee5bd737d9b158dc908708b7689a0a5796b0c8d
unpack https://github.com/adah1972/libunibreak/releases/download/libunibreak_8_0/libunibreak-8.0.tar.gz \
    9c4fad6e517338a098373acc9f35579ae2c325e6446666fb9ac2666ba15ceba4
unpack https://github.com/libass/libass/releases/download/0.17.5/libass-0.17.5.tar.xz \
    2dca25c0e0c837ddf00b52011b3f82cac1e4ddd3ad018227806b0c2288864acc

prefix="$work/install"
export MACOSX_DEPLOYMENT_TARGET=14.0 ZERO_AR_DATE=1
export CC=clang CXX=clang++ CFLAGS="-O2 -g0" CXXFLAGS="-O2 -g0"
export PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig" PKG_CONFIG_PATH=
configure() {
    ./configure --prefix="$prefix" --disable-shared --enable-static "$@"
}
build() (
    cd "$1"
    shift
    configure "$@"
    make -j8
    make install
)

# Only the FriBidi library is needed. Skip the CLI and its man page generator.
(cd fribidi-1.0.18 && configure --disable-debug && make -C lib -j8 install && make install-pkgconfigDATA)
build libunibreak-8.0
# New SDKs detect libhvf. It isn't part of the macOS 14 SDK.
ac_cv_header_hvf_Scaler_h=no build freetype-2.15.0 --with-zlib=yes --with-bzip2=yes \
    --without-harfbuzz --without-png --without-brotli
cmake -S harfbuzz-15.1.0 -B hb -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DHB_HAVE_CORETEXT=OFF -DHB_BUILD_SUBSET=OFF \
    -DHB_BUILD_RASTER=OFF -DHB_BUILD_VECTOR=OFF -DHB_BUILD_GPU=OFF -DBUILD_SHARED_LIBS=OFF
cmake --build hb --parallel 8
cmake --install hb
build libass-0.17.5 --disable-fontconfig --enable-coretext --enable-libunibreak --enable-asm

# Keep FreeType, HarfBuzz and the other dependencies private to this object.
xcrun ld -r -arch arm64 -platform_version macos 14.0 "$(xcrun --show-sdk-version)" \
    -all_load "$prefix"/lib/lib{ass,harfbuzz,fribidi,unibreak,freetype}.a \
    -exported_symbol '_ass_*' -o subtitles.o
xcrun libtool -static -o libCLibass.a subtitles.o
cp -R "$prefix/include/ass" Headers
echo 'module CLibass [system] { header "ass.h" export * }' > Headers/module.modulemap
xcodebuild -create-xcframework -library libCLibass.a -headers Headers -output CLibass.xcframework

mkdir -p "$vendor/Licenses"
cp libass-0.17.5/COPYING "$vendor/Licenses/libass.txt"
cp fribidi-1.0.18/COPYING "$vendor/Licenses/FriBidi.txt"
cp freetype-2.15.0/docs/FTL.TXT "$vendor/Licenses/FreeType.txt"
cp harfbuzz-15.1.0/COPYING "$vendor/Licenses/HarfBuzz.txt"
cp libunibreak-8.0/LICENCE "$vendor/Licenses/libunibreak.txt"
rm -rf "$vendor/CLibass.xcframework"
mv CLibass.xcframework "$vendor/"
