#!/bin/zsh
# Builds ChargeManager.app (menu bar app) and chargectl into ./dist
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release
BIN=$(swift build -c release --show-bin-path)
APP=dist/ChargeManager.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/ChargeManagerApp" "$APP/Contents/MacOS/ChargeManager"
mkdir -p "$APP/Contents/Resources"
cp "$BIN/chargemanagerd" "$APP/Contents/Resources/chargemanagerd"
cp scripts/install-helper.sh scripts/uninstall-helper.sh "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp "$BIN/chargectl" dist/chargectl
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.chargemanager.app</string>
  <key>CFBundleName</key><string>ChargeManager</string>
  <key>CFBundleExecutable</key><string>ChargeManager</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP/Contents/Resources/chargemanagerd"
codesign --force --sign - "$APP" dist/chargectl
echo "Built $APP"
