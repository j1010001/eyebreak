#!/bin/bash
# Builds build/EyeBreak-Installer.pkg: installs EyeBreak.app into /Applications
# (needs an admin password), with the welcome and finish pages from packaging/installer.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build.sh

VERSION="$(plutil -extract CFBundleShortVersionString raw build/EyeBreak.app/Contents/Info.plist)"
echo "Packaging version $VERSION…"
WORK="build/.installer-work"
rm -rf "$WORK"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/root" "$WORK/scripts"
ditto --norsrc --noextattr --noacl build/EyeBreak.app "$WORK/root/EyeBreak.app"

# Quit the installing user's running copy so the new version replaces it cleanly. The script runs
# as root, so limit it to the user at the screen rather than every account on the Mac.
cat > "$WORK/scripts/preinstall" <<'SH'
#!/bin/sh
CONSOLE_USER="$(stat -f %Su /dev/console)"
if [ -n "$CONSOLE_USER" ] && [ "$CONSOLE_USER" != "root" ]; then
  pkill -x -u "$CONSOLE_USER" EyeBreak || true
fi
exit 0
SH
chmod 755 "$WORK/scripts/preinstall"

# Always install into /Applications, never over another EyeBreak.app found elsewhere on the Mac.
pkgbuild --analyze --root "$WORK/root" "$WORK/components.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$WORK/components.plist"

COPYFILE_DISABLE=1 pkgbuild --root "$WORK/root" --component-plist "$WORK/components.plist" \
  --scripts "$WORK/scripts" --install-location /Applications \
  --identifier io.github.j1010001.eyebreak.pkg --version "$VERSION" "$WORK/EyeBreak-component.pkg"

cat > "$WORK/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>EyeBreak $VERSION</title>
  <welcome file="welcome.html" mime-type="text/html"/>
  <conclusion file="conclusion.html" mime-type="text/html"/>
  <options customize="never" hostArchitectures="arm64,x86_64"/>
  <domains enable_localSystem="true"/>
  <volume-check><allowed-os-versions><os-version min="13.0"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="default"/></choices-outline>
  <choice id="default" title="EyeBreak"><pkg-ref id="io.github.j1010001.eyebreak.pkg"/></choice>
  <pkg-ref id="io.github.j1010001.eyebreak.pkg" version="$VERSION">EyeBreak-component.pkg</pkg-ref>
</installer-gui-script>
XML

productbuild --distribution "$WORK/distribution.xml" --resources packaging/installer \
  --package-path "$WORK" build/EyeBreak-Installer.pkg
echo "Built build/EyeBreak-Installer.pkg"
(cd build && shasum -a 256 EyeBreak-Installer.pkg)
