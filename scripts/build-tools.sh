#!/usr/bin/env bash
# Builds static, self-contained ffmpeg, ffprobe and AtomicParsley from official source
# releases, for bundling inside MangoFlicks.app (Contents/Resources/bin).
#
#   ./scripts/build-tools.sh            # build into build/tools/bin
#   ./scripts/build-tools.sh --sources  # also pack the exact source tarballs used
#
# Needs: Xcode command line tools, plus `brew install cmake pkgconf meson ninja autoconf automake libtool`
# (build tools only; nothing from Homebrew ends up in the binaries).
# Output links only against macOS system libraries and frameworks.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Libtool can't cope with spaces in paths, so the work happens in a cache folder.
WORK="${MANGOFLICKS_TOOLS_WORK:-$HOME/Library/Caches/mangoflicks-tools}"
TARBALLS="$WORK/tarballs"
PREFIX="$WORK/prefix"
OUT="$ROOT/build/tools/bin"
JOBS="$(sysctl -n hw.ncpu)"
ARCH="arm64"

export MACOSX_DEPLOYMENT_TARGET=14.0
export CFLAGS="-arch $ARCH -O2 -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-arch $ARCH -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
# Only ever find our own static libraries, never Homebrew's.
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PATH="$PREFIX/bin:$PATH"

# name | version | url | sha256 (official project release archives)
SOURCES=(
  "ffmpeg|9.1|https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz|1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433"
  "x264|r3222-b35605ac|https://code.videolan.org/videolan/x264/-/archive/b35605ace3ddf7c1a5d67a2eb553f034aef41d55/x264-b35605ace3ddf7c1a5d67a2eb553f034aef41d55.tar.bz2|-"
  "x265|4.4|https://github.com/Multicorewareinc/x265/releases/download/4.4/x265_4.4.tar.gz|b33b181351b004994cc02a92b4d24f389c2d666caf5edb8a96a43422e0989aee"
  "zimg|3.0.6|https://github.com/sekrit-twc/zimg/archive/refs/tags/release-3.0.6.tar.gz|be89390f13a5c9b2388ce0f44a5e89364a20c1c57ce46d382b1fcc3967057577"
  "freetype|2.15.0|https://downloads.sourceforge.net/project/freetype/freetype2/2.15.0/freetype-2.15.0.tar.xz|93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5"
  "fribidi|1.0.18|https://github.com/fribidi/fribidi/releases/download/v1.0.18/fribidi-1.0.18.tar.xz|1de5e8073d035388b71d0b2d452b1da1f8caeea8a7702997b401fe1b6250727f"
  "harfbuzz|15.2.0|https://github.com/harfbuzz/harfbuzz/releases/download/15.2.0/harfbuzz-15.2.0.tar.xz|e2ec49090744383cdbe7df808c1cedaafba06a97be8dc4211fe546ba585f12cb"
  "libass|0.17.5|https://github.com/libass/libass/releases/download/0.17.5/libass-0.17.5.tar.xz|2dca25c0e0c837ddf00b52011b3f82cac1e4ddd3ad018227806b0c2288864acc"
  "atomicparsley|20240608.083822.1ed9031|https://github.com/wez/atomicparsley/archive/refs/tags/20240608.083822.1ed9031.tar.gz|5bc9ac931a637ced65543094fa02f50dde74daae6c8800a63805719d65e5145e"
)

mkdir -p "$TARBALLS" "$PREFIX" "$OUT"

fetch() { # name -> extracts into $WORK/src/<name>, echoes dir
  local line name ver url sum file dir
  for line in "${SOURCES[@]}"; do
    IFS='|' read -r name ver url sum <<<"$line"
    [ "$name" = "$1" ] || continue
    file="$TARBALLS/$(basename "$url")"
    [ "$name" = atomicparsley ] && file="$TARBALLS/atomicparsley-$ver.tar.gz"
    [ "$name" = zimg ] && file="$TARBALLS/zimg-$ver.tar.gz"
    if [ ! -s "$file" ]; then
      echo "↓ $name $ver" >&2
      curl -fL --retry 3 -o "$file.part" "$url" && mv "$file.part" "$file"
    fi
    if [ "$sum" != "-" ]; then
      echo "$sum  $file" | shasum -a 256 -c - >/dev/null || { echo "checksum mismatch: $file" >&2; exit 1; }
    fi
    dir="$WORK/src/$name"
    rm -rf "$dir"; mkdir -p "$dir"
    tar -xf "$file" -C "$dir" --strip-components 1
    echo "$dir"; return
  done
  echo "unknown source $1" >&2; exit 1
}

meson_build() { # srcdir, extra args...
  local src="$1"; shift
  meson setup "$src/_b" "$src" --prefix="$PREFIX" --libdir=lib --buildtype=release \
    --default-library=static "$@" >/dev/null
  ninja -C "$src/_b" install >/dev/null
}

step() { echo "▸ $*"; }

step zimg
d=$(fetch zimg); (cd "$d" && ./autogen.sh >/dev/null && ./configure --prefix="$PREFIX" --disable-shared --enable-static >/dev/null && make -j"$JOBS" install >/dev/null)

step freetype
d=$(fetch freetype); (cd "$d" && ./configure --prefix="$PREFIX" --disable-shared --enable-static \
  --with-zlib=no --with-bzip2=no --with-png=no --with-harfbuzz=no --with-brotli=no >/dev/null && make -j"$JOBS" install >/dev/null)

step fribidi
d=$(fetch fribidi); meson_build "$d" -Ddocs=false -Dtests=false -Dbin=false

step harfbuzz
d=$(fetch harfbuzz); meson_build "$d" -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled -Dcairo=disabled \
  -Dicu=disabled -Dtests=disabled -Ddocs=disabled -Dutilities=disabled -Dintrospection=disabled -Dchafa=disabled

step libass
d=$(fetch libass); (cd "$d" && ./configure --prefix="$PREFIX" --disable-shared --enable-static \
  --disable-fontconfig --enable-coretext --disable-require-system-font-provider --disable-libunibreak >/dev/null && make -j"$JOBS" install >/dev/null)

step x264
d=$(fetch x264); (cd "$d" && ./configure --prefix="$PREFIX" --enable-static --disable-cli --disable-opencl \
  --extra-cflags="$CFLAGS" --extra-ldflags="$LDFLAGS" >/dev/null && make -j"$JOBS" install >/dev/null)

step x265
d=$(fetch x265); cmake -S "$d/source" -B "$d/_b" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_OSX_ARCHITECTURES=$ARCH -DCMAKE_OSX_DEPLOYMENT_TARGET=$MACOSX_DEPLOYMENT_TARGET -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -DENABLE_SHARED=OFF -DENABLE_CLI=OFF >/dev/null
ninja -C "$d/_b" install >/dev/null

step ffmpeg
d=$(fetch ffmpeg); (cd "$d" && ./configure --prefix="$PREFIX" --arch=$ARCH --cc=clang \
  --pkg-config=pkg-config --pkg-config-flags=--static \
  --extra-cflags="$CFLAGS -I$PREFIX/include" --extra-ldflags="$LDFLAGS -L$PREFIX/lib" --extra-libs="-lc++" \
  --enable-gpl --enable-version3 --enable-static --disable-shared \
  --disable-autodetect --disable-network --disable-ffplay --disable-doc --disable-debug \
  --enable-videotoolbox --enable-audiotoolbox --enable-zlib --enable-bzlib --enable-iconv \
  --enable-libx264 --enable-libx265 --enable-libzimg \
  --enable-libass --enable-libfreetype --enable-libfribidi --enable-libharfbuzz >"$WORK/ffmpeg-configure.log" \
  && make -j"$JOBS" >/dev/null && make install >/dev/null)

step AtomicParsley
d=$(fetch atomicparsley); cmake -S "$d" -B "$d/_b" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES=$ARCH -DCMAKE_OSX_DEPLOYMENT_TARGET=$MACOSX_DEPLOYMENT_TARGET -DCMAKE_POLICY_VERSION_MINIMUM=3.5 >/dev/null
ninja -C "$d/_b" >/dev/null

cp "$PREFIX/bin/ffmpeg" "$PREFIX/bin/ffprobe" "$d/_b/AtomicParsley" "$OUT/"
strip -x "$OUT"/*

# Every binary must link only against the system.
for b in "$OUT"/*; do
  if otool -L "$b" | tail -n +2 | awk '{print $1}' | grep -vE '^(/usr/lib/|/System/)'; then
    echo "✗ $b links against a non-system library" >&2; exit 1
  fi
done

if [ "${1:-}" = "--sources" ]; then
  VER=$(defaults read "$ROOT/Resources/Info" CFBundleShortVersionString)
  tar -czf "$ROOT/build/MangoFlicks-$VER-third-party-sources.tar.gz" -C "$WORK" tarballs
  echo "✓ build/MangoFlicks-$VER-third-party-sources.tar.gz"
fi
ls -la "$OUT"
echo "✓ Static tools in build/tools/bin"
