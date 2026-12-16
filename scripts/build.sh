#!/bin/bash
# Builds build/EyeBreak.app: universal (Apple silicon + Intel), macOS 13+, ad-hoc signed.
# Requires Xcode or the Command Line Tools (`xcode-select --install`).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/EyeBreak.app"

# Version from the latest git tag: v1.2.3 -> 1.2.3. Builds after the tag or with uncommitted
# changes say so, e.g. 1.2.3-4-gabc1234 or 1.2.3-dirty. With no tag yet: 0.0.0-dev+<commit>.
DESCRIBE="$(git describe --tags --match 'v[0-9]*' --dirty 2>/dev/null || true)"
if [[ -n "$DESCRIBE" ]]; then
  VERSION="${DESCRIBE#v}"
  SHORT="${VERSION%%-*}"
else
  SHORT="0.0.0"
  VERSION="0.0.0-dev+$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
  git diff --quiet HEAD 2>/dev/null || VERSION="$VERSION-dirty"
fi
# macOS needs a plain number version, and the installer embeds it in XML, so reject anything else.
if ! [[ "$SHORT" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
  echo "error: tag '$DESCRIBE' doesn't give a version like 1.2 or 1.2.3; tag the release as v1.2 or v1.2.3." >&2
  exit 1
fi
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 0)"
echo "Version $VERSION (build $BUILD_NUMBER)"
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
plutil -replace CFBundleShortVersionString -string "$SHORT" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist"
plutil -replace EyeBreakVersion -string "$VERSION" "$APP/Contents/Info.plist"   # shown in the menu
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "Signing (ad-hoc)…"
codesign --force --sign - "$APP"
echo "Built $APP ($VERSION)"
