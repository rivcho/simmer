#!/bin/zsh
# Installs the Simmer helper as a root LaunchDaemon. Run as root.
# usage: install-helper.sh <path-to-simmerd>
set -euo pipefail
SRC="$1"
LABEL=dev.simmer.helper
BIN=/Library/PrivilegedHelperTools/$LABEL
PLIST=/Library/LaunchDaemons/$LABEL.plist
DIR="/Library/Application Support/Simmer"

launchctl bootout system/$LABEL 2>/dev/null || true

# Migrate from the app's previous name (ChargeManager): stop and remove the old helper
# (it restores the power adapter on exit), and keep its settings and battery history.
OLD_LABEL=dev.chargemanager.helper
OLD_DIR="/Library/Application Support/ChargeManager"
if launchctl print system/$OLD_LABEL >/dev/null 2>&1 || [[ -e /Library/LaunchDaemons/$OLD_LABEL.plist ]]; then
  launchctl bootout system/$OLD_LABEL 2>/dev/null || true
  rm -f /Library/PrivilegedHelperTools/$OLD_LABEL /Library/LaunchDaemons/$OLD_LABEL.plist /var/log/chargemanager.log
fi
if [[ -d "$OLD_DIR" && ! -e "$DIR" ]]; then
  mv "$OLD_DIR" "$DIR"
fi
install -d -m 755 -o root -g wheel /Library/PrivilegedHelperTools
install -m 755 -o root -g wheel "$SRC" "$BIN"
install -d -m 775 -o root -g admin "$DIR"    # admins may edit settings; nobody else
[[ -f "$DIR/config.json" ]] || { echo '{}' > "$DIR/config.json"; chown root:admin "$DIR/config.json"; chmod 664 "$DIR/config.json"; }

cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$BIN</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/var/log/simmer.log</string>
  <key>StandardErrorPath</key><string>/var/log/simmer.log</string>
</dict></plist>
PLIST
chown root:wheel "$PLIST"; chmod 644 "$PLIST"
launchctl bootstrap system "$PLIST"
echo "installed"
