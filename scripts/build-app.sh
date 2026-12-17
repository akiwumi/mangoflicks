#!/bin/bash
# Builds MangoFlicks.app into ./build.
#
#   ./scripts/build-app.sh                         build only
#   ./scripts/build-app.sh --install               build and copy to /Applications
#   ./scripts/build-app.sh --bundle-ffmpeg <dir>   also put ffmpeg and ffprobe from <dir> inside the app
#                                                  (Contents/Resources/bin). Only static builds are allowed:
#                                                  the script refuses binaries that link non-system libraries.
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=0
FFMPEG_DIR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --install) INSTALL=1 ;;
    --bundle-ffmpeg)
      shift
      [ $# -gt 0 ] || { echo "✗ --bundle-ffmpeg needs a folder that holds ffmpeg and ffprobe" >&2; exit 1; }
      FFMPEG_DIR="$1" ;;
    *) echo "✗ Unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

# Check the tools to bundle before building, so a bad folder fails fast.
if [ -n "$FFMPEG_DIR" ]; then
  for tool in ffmpeg ffprobe; do
    bin="$FFMPEG_DIR/$tool"
    [ -x "$bin" ] || { echo "✗ $bin is missing or not executable" >&2; exit 1; }
    # Every linked library must come from macOS itself; Homebrew builds link dozens of dylibs.
    bad="$(otool -L "$bin" | tail -n +2 | awk '{print $1}' | grep -vE '^(/usr/lib/|/System/Library/)' || true)"
    if [ -n "$bad" ]; then
      echo "✗ $bin links libraries outside macOS, so it can't be bundled (use a static build):" >&2
      echo "$bad" | sed 's/^/    /' >&2
      exit 1
    fi
  done
fi

echo "▸ Compiling (release)…"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/MangoFlicks.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MangoFlicks" "$APP/Contents/MacOS/MangoFlicks"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/MangoFlicks.sdef "$APP/Contents/Resources/MangoFlicks.sdef"
cp Resources/Splash.png "$APP/Contents/Resources/Splash.png"

if [ -f Resources/AppIcon.png ]; then
  echo "▸ Making app icon…"
  ICONSET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z $size $size Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z $double $double Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
fi

if [ -n "$FFMPEG_DIR" ]; then
  echo "▸ Bundling ffmpeg and ffprobe from $FFMPEG_DIR…"
  mkdir -p "$APP/Contents/Resources/bin"
  for tool in ffmpeg ffprobe; do
    cp "$FFMPEG_DIR/$tool" "$APP/Contents/Resources/bin/$tool"
    chmod 755 "$APP/Contents/Resources/bin/$tool"
    codesign --force --sign - "$APP/Contents/Resources/bin/$tool"
  done
fi

echo "▸ Signing (ad-hoc)…"
xattr -cr "$APP"   # Finder metadata on copied files makes codesign refuse
codesign --force --deep --sign - "$APP"

if [ "$INSTALL" = 1 ]; then
  rm -rf /Applications/MangoFlicks.app
  cp -R "$APP" /Applications/
  echo "✓ Installed to /Applications/MangoFlicks.app"
else
  echo "✓ Built $APP  (run with: open \"$APP\")"
fi

if [ -z "$FFMPEG_DIR" ]; then
  command -v ffmpeg >/dev/null || echo "⚠︎ ffmpeg not found. Install it with: brew install ffmpeg atomicparsley (or rebuild with --bundle-ffmpeg <folder>)"
fi
