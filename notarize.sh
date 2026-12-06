#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
APP="${1:?Usage: NOTARY_PROFILE=profile ./notarize.sh /path/to/signed.app}"
PROFILE="${NOTARY_PROFILE:?Set NOTARY_PROFILE to an existing notarytool Keychain profile}"
[[ "$APP" = /* ]] || APP="$PWD/$APP"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
mkdir -p dist
UPLOAD="$PWD/dist/USB3-Viewer-v${VERSION}-notary-upload.zip"
FINAL="$PWD/dist/USB3-Viewer-v${VERSION}-macOS-arm64.zip"
codesign --verify --deep --strict "$APP"
# Fail early for an ad-hoc or non-runtime build.
codesign -dvv "$APP" 2>&1 | /usr/bin/grep -q 'Authority=Developer ID Application:'
codesign -dvv "$APP" 2>&1 | /usr/bin/grep -q 'runtime'
ditto -c -k --sequesterRsrc --keepParent "$APP" "$UPLOAD"
xcrun notarytool submit "$UPLOAD" --keychain-profile "$PROFILE" --wait --output-format json > "dist/notary-result-${VERSION}.json"
python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); sys.exit(0 if r.get("status")=="Accepted" else 1)' "dist/notary-result-${VERSION}.json"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
codesign --verify --deep --strict "$APP"
spctl --assess --type execute --verbose=2 "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$FINAL"
(cd "${FINAL:h}" && shasum -a 256 "${FINAL:t}") > "$FINAL.sha256"
print "Notarized release: $FINAL"
