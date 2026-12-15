#!/bin/bash
# Builds EyeBreak.app next to this script.
# Requires Xcode Command Line Tools (run `xcode-select --install` once if needed).
set -euo pipefail
cd "$(dirname "$0")"

APP="EyeBreak.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # regenerate with icon/make-icon.swift

# Universal binary (Apple silicon + Intel) that runs on macOS 13+, matching LSMinimumSystemVersion.
WORK=".build-tmp"
rm -rf "$WORK"; mkdir -p "$WORK"
for ARCH in arm64 x86_64; do
  echo "Compiling ($ARCH)…"
  swiftc -O -swift-version 5 -target "$ARCH-apple-macos13.0" \
    -framework AppKit -framework UserNotifications -framework ServiceManagement \
    -o "$WORK/EyeBreak-$ARCH" EyeBreak.swift
done
lipo -create "$WORK/EyeBreak-arm64" "$WORK/EyeBreak-x86_64" -output "$APP/Contents/MacOS/EyeBreak"
rm -rf "$WORK"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.eyebreak</string>
  <key>CFBundleName</key><string>EyeBreak</string>
  <key>CFBundleDisplayName</key><string>EyeBreak</string>
  <key>CFBundleExecutable</key><string>EyeBreak</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

echo "Signing (ad-hoc)…"
codesign --force --sign - "$APP"

echo "Built $APP."
