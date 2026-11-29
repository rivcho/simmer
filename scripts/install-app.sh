#!/bin/zsh
# Builds and installs ChargeManager.app into /Applications, then relaunches it.
set -euo pipefail
cd "${0:A:h}/.."
./scripts/build-app.sh
pkill -f "ChargeManager.app/Contents/MacOS/ChargeManager" 2>/dev/null || true
sleep 1
rm -rf /Applications/ChargeManager.app
ditto dist/ChargeManager.app /Applications/ChargeManager.app
open /Applications/ChargeManager.app
echo "Installed /Applications/ChargeManager.app"
