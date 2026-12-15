#!/bin/bash
# Builds EyeBreak.dmg: EyeBreak.app, a shortcut to /Applications to drag it onto, and a Read Me.
set -euo pipefail
cd "$(dirname "$0")"

bash build.sh   # produces the universal, signed EyeBreak.app

echo "Making disk image…"
STAGE="$PWD/.dmg-build"
rm -rf "$STAGE" EyeBreak.dmg
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE"
ditto --norsrc --noextattr --noacl EyeBreak.app "$STAGE/EyeBreak.app"
ln -s /Applications "$STAGE/Applications"
cp installer/dmg-readme.txt "$STAGE/Read Me.txt"

hdiutil create -volname "EyeBreak" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov EyeBreak.dmg
echo "Done: EyeBreak.dmg"
