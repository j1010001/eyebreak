#!/bin/bash
# Builds EyeBreak-Installer.pkg: installs EyeBreak.app (universal, macOS 13+) into
# /Applications (needs an admin password), with welcome and finish pages.
set -euo pipefail
cd "$(dirname "$0")"

bash build.sh   # produces the universal, signed EyeBreak.app

echo "Packaging…"
WORK="$PWD/.installer-build"
rm -rf "$WORK"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/root" "$WORK/scripts"
ditto --norsrc --noextattr --noacl EyeBreak.app "$WORK/root/EyeBreak.app"

# Quit a running copy so the new version replaces it cleanly.
cat > "$WORK/scripts/preinstall" <<'SH'
#!/bin/sh
pkill -x EyeBreak || true
exit 0
SH
chmod 755 "$WORK/scripts/preinstall"

# Always install at the chosen location, never over another EyeBreak.app found elsewhere on the Mac.
pkgbuild --analyze --root "$WORK/root" "$WORK/components.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$WORK/components.plist"

COPYFILE_DISABLE=1 pkgbuild --root "$WORK/root" --component-plist "$WORK/components.plist" \
  --scripts "$WORK/scripts" --install-location /Applications \
  --identifier local.eyebreak.pkg --version 1.0 "$WORK/EyeBreak-component.pkg"

cat > "$WORK/distribution.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>EyeBreak</title>
  <welcome file="welcome.html" mime-type="text/html"/>
  <conclusion file="conclusion.html" mime-type="text/html"/>
  <options customize="never" hostArchitectures="arm64,x86_64"/>
  <domains enable_localSystem="true"/>
  <volume-check><allowed-os-versions><os-version min="13.0"/></allowed-os-versions></volume-check>
  <choices-outline><line choice="default"/></choices-outline>
  <choice id="default" title="EyeBreak"><pkg-ref id="local.eyebreak.pkg"/></choice>
  <pkg-ref id="local.eyebreak.pkg" version="1.0">EyeBreak-component.pkg</pkg-ref>
</installer-gui-script>
XML

productbuild --distribution "$WORK/distribution.xml" --resources installer \
  --package-path "$WORK" EyeBreak-Installer.pkg
echo "Done: EyeBreak-Installer.pkg"
