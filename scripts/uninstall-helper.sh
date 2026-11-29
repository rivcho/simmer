#!/bin/zsh
# Removes the helper. It restores the power adapter on shutdown. Run as root.
LABEL=dev.chargemanager.helper
launchctl bootout system/$LABEL 2>/dev/null
rm -f /Library/PrivilegedHelperTools/$LABEL /Library/LaunchDaemons/$LABEL.plist
echo "uninstalled"
