#!/bin/bash
# Builds MangoFlicks.app into ./build.
#
#   ./scripts/build-app.sh                         build only
#   ./scripts/build-app.sh --install               build and copy to /Applications
#   ./scripts/build-app.sh --bundle-ffmpeg <dir>   put ffmpeg, ffprobe and AtomicParsley from <dir> inside the app
#                                                  (Contents/Resources/bin). Only static builds are allowed:
#                                                  the script refuses binaries that link non-system libraries.
#   ./scripts/build-app.sh --no-tools              build without the tools (the app then looks for Homebrew's)
#
# By default the tools made by ./scripts/build-tools.sh (build/tools/bin) are bundled when they exist.
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=0
FFMPEG_DIR=""
NO_TOOLS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --install) INSTALL=1 ;;
    --no-tools) NO_TOOLS=1 ;;
    --bundle-ffmpeg)
      shift
      [ $# -gt 0 ] || { echo "✗ --bundle-ffmpeg needs a folder that holds ffmpeg and ffprobe" >&2; exit 1; }
      FFMPEG_DIR="$1" ;;
    *) echo "✗ Unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

if [ -z "$FFMPEG_DIR" ] && [ "$NO_TOOLS" = 0 ] && [ -x build/tools/bin/ffmpeg ]; then
  FFMPEG_DIR="build/tools/bin"
fi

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
  echo "▸ Bundling tools from $FFMPEG_DIR…"
  mkdir -p "$APP/Contents/Resources/bin"
  for tool in ffmpeg ffprobe AtomicParsley; do
    [ -x "$FFMPEG_DIR/$tool" ] || continue
    if otool -L "$FFMPEG_DIR/$tool" | tail -n +2 | awk '{print $1}' | grep -qvE '^(/usr/lib/|/System/Library/)'; then
      echo "✗ $FFMPEG_DIR/$tool links libraries outside macOS" >&2; exit 1
    fi
    cp "$FFMPEG_DIR/$tool" "$APP/Contents/Resources/bin/$tool"
    chmod 755 "$APP/Contents/Resources/bin/$tool"
    strip -x "$APP/Contents/Resources/bin/$tool" 2>/dev/null || true
    codesign --force --sign - "$APP/Contents/Resources/bin/$tool"
  done
fi

# Licences and notices for the bundled tools (GPL and others).
cp THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/THIRD-PARTY-NOTICES.txt"
cp -R Resources/Licenses "$APP/Contents/Resources/Licenses"

echo "▸ Signing (ad-hoc)…"
# The built-in TMDb key: from $MANGOFLICKS_TMDB_KEY, or the git-ignored .tmdb-key file. Never committed.
TMDB_KEY="${MANGOFLICKS_TMDB_KEY:-}"
if [ -z "$TMDB_KEY" ] && [ -f .tmdb-key ]; then TMDB_KEY="$(tr -d '[:space:]' < .tmdb-key)"; fi
if [ -n "$TMDB_KEY" ]; then
  /usr/libexec/PlistBuddy -c "Add :MFBuiltInTMDbKey string $TMDB_KEY" "$APP/Contents/Info.plist" >/dev/null
  echo "▸ Built-in TMDb key added"
else
  echo "▸ No built-in TMDb key (set MANGOFLICKS_TMDB_KEY or write .tmdb-key); users add their own"
fi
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
  echo "⚠︎ Built without bundled tools. Run ./scripts/build-tools.sh first for a self-contained app."
fi
