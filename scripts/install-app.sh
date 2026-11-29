#!/bin/zsh
# Builds and installs Simmer.app into /Applications, then relaunches it.
set -euo pipefail
cd "${0:A:h}/.."
./scripts/build-app.sh
pkill -f "Simmer.app/Contents/MacOS/Simmer" 2>/dev/null || true
# Previous name of this app.
pkill -f "ChargeManager.app/Contents/MacOS/ChargeManager" 2>/dev/null || true
sleep 1
rm -rf /Applications/Simmer.app /Applications/ChargeManager.app
ditto dist/Simmer.app /Applications/Simmer.app
open /Applications/Simmer.app
echo "Installed /Applications/Simmer.app"
