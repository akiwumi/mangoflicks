#!/bin/zsh
# Builds dist/MangoFlicks.dmg from build/MangoFlicks.app: the background with title, credits and
# an arrow to Applications, the app, an Applications shortcut and "Read Me First.pdf".
# Needs: build/MangoFlicks.app (./scripts/build-app.sh), Google Chrome (prints the guide),
# and dmgbuild (pip install dmgbuild), found on PATH or in $DMGBUILD.
set -euo pipefail
cd "$(dirname "$0")/.."
APP=build/MangoFlicks.app
[[ -d $APP ]] || { echo "Build the app first: ./scripts/build-app.sh"; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" $APP/Contents/Info.plist)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

swift scripts/dmg/background.swift Resources/Splash.png "$VERSION" "$WORK" >/dev/null
tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" -out "$WORK/background.tiff" 2>/dev/null

python3 scripts/dmg/guide.py "$VERSION" >/dev/null
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --no-pdf-header-footer \
  --print-to-pdf="$WORK/Read Me First.pdf" "file://$PWD/docs/guide.html" 2>/dev/null

mkdir -p dist
rm -f dist/MangoFlicks.dmg
${DMGBUILD:-dmgbuild} -s scripts/dmg/settings.py \
  -D app="$PWD/$APP" -D guide="$WORK/Read Me First.pdf" -D background="$WORK/background.tiff" \
  "MangoFlicks" dist/MangoFlicks.dmg
echo "✓ dist/MangoFlicks.dmg ($VERSION)"
