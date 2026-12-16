#!/bin/bash
# Builds build/EyeBreak.app: universal (Apple silicon + Intel), macOS 13+, ad-hoc signed.
# Requires Xcode or the Command Line Tools (`xcode-select --install`).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/EyeBreak.app"
WORK="build/.bin"
rm -rf "$APP" "$WORK"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$WORK"

for ARCH in arm64 x86_64; do
  echo "Compiling ($ARCH)…"
  TRIPLE="$ARCH-apple-macosx13.0"
  swift build -c release --triple "$TRIPLE"
  # Both triples share one output folder, so copy each binary out before the next build.
  cp "$(swift build -c release --triple "$TRIPLE" --show-bin-path)/EyeBreak" "$WORK/EyeBreak-$ARCH"
done
lipo -create "$WORK/EyeBreak-arm64" "$WORK/EyeBreak-x86_64" -output "$APP/Contents/MacOS/EyeBreak"
rm -rf "$WORK"

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "Signing (ad-hoc)…"
codesign --force --sign - "$APP"
echo "Built $APP"
