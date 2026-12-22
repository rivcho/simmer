#!/bin/zsh
# Builds Simmer.app (menu bar app) and simmerctl into ./dist
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release
BIN=$(swift build -c release --show-bin-path)
APP=dist/Simmer.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/SimmerApp" "$APP/Contents/MacOS/Simmer"
mkdir -p "$APP/Contents/Resources"
cp "$BIN/simmerd" "$APP/Contents/Resources/simmerd"
cp scripts/install-helper.sh scripts/uninstall-helper.sh "$APP/Contents/Resources/"
# App icon: drawn by the app's own SimmerGlyph code, so it always matches the menu bar icon.
ICONTMP=$(mktemp -d)
"$BIN/SimmerApp" --render-icon "$ICONTMP"
iconutil -c icns "$ICONTMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONTMP"
cp "$BIN/simmerctl" dist/simmerctl
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.simmer.app</string>
  <key>CFBundleName</key><string>Simmer</string>
  <key>CFBundleExecutable</key><string>Simmer</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
# Ad-hoc signature by default. release.sh passes a Developer ID in SIGN_ID: notarization needs the hardened runtime and a timestamp.
SIGN=(--force --sign "${SIGN_ID:--}")
if [[ "${SIGN_ID:--}" != "-" ]]; then SIGN+=(--options runtime --timestamp); fi
codesign "${SIGN[@]}" "$APP/Contents/Resources/simmerd"
codesign "${SIGN[@]}" "$APP" dist/simmerctl
echo "Built $APP"
