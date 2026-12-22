#!/bin/zsh
# Builds dist/Simmer-<version>.dmg, signed with your Developer ID and notarized by Apple, ready to share.
# Needs, once:
#   1. A "Developer ID Application" certificate in your keychain (Xcode → Settings → Accounts → Manage Certificates).
#   2. Notary credentials saved under the profile name "simmer" (or set NOTARY_PROFILE):
#        xcrun notarytool store-credentials simmer --apple-id <your Apple ID> --team-id <your Team ID>
#      It asks for an app-specific password (create one at account.apple.com → Sign-In and Security).
# If notarization fails: xcrun notarytool log <submission id> --keychain-profile simmer
set -euo pipefail
cd "${0:A:h}/.."

ID=$(security find-identity -v -p codesigning | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"' || true)
[[ -n "$ID" ]] || { echo "No \"Developer ID Application\" certificate in the keychain (see the top of this script)."; exit 1; }
PROFILE=${NOTARY_PROFILE:-simmer}

SIGN_ID="$ID" ./scripts/build-app.sh
codesign --verify --strict --deep dist/Simmer.app

VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' dist/Simmer.app/Contents/Info.plist)
DMG=dist/Simmer-$VERSION.dmg
STAGE=$(mktemp -d)
ditto dist/Simmer.app "$STAGE/Simmer.app"
ln -s /Applications "$STAGE/Applications"   # drag-to-install target
rm -f "$DMG"
hdiutil create -volname Simmer -srcfolder "$STAGE" -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
codesign --sign "$ID" --timestamp "$DMG"

xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "Ready to share: $DMG"
