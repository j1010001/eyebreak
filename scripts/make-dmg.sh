#!/bin/bash
# Builds build/EyeBreak.dmg: EyeBreak.app, a shortcut to /Applications to drag it onto,
# and the Read Me from packaging/dmg-readme.txt.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build.sh

VERSION="$(plutil -extract CFBundleShortVersionString raw build/EyeBreak.app/Contents/Info.plist)"
echo "Making disk image (version $VERSION)…"
STAGE="build/.dmg-stage"
rm -rf "$STAGE" build/EyeBreak.dmg
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE"
ditto --norsrc --noextattr --noacl build/EyeBreak.app "$STAGE/EyeBreak.app"
ln -s /Applications "$STAGE/Applications"
cp packaging/dmg-readme.txt "$STAGE/Read Me.txt"

hdiutil create -volname "EyeBreak $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov build/EyeBreak.dmg
echo "Built build/EyeBreak.dmg"
(cd build && shasum -a 256 EyeBreak.dmg)
