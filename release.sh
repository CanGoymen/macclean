#!/bin/sh
# Dağıtım için DMG üretir: iki işlemci mimarisi, Developer ID imzası, Apple onayı (notarization).
#   ./release.sh 1.0.0
# Onay için bir kez: xcrun notarytool store-credentials macclean
# Onaysız deneme:    SKIP_NOTARIZE=1 ./release.sh 1.0.0
set -e
cd "$(dirname "$0")"
export VERSION="${1:?sürüm numarası gerekli, ör. 1.0.0}"
PROFILE="${NOTARY_PROFILE:-macclean}"
APP=build/MacClean.app
DMG="build/MacClean-$VERSION.dmg"
ID=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')
[ -n "$ID" ] || { echo "Developer ID Application sertifikası bulunamadı"; exit 1; }

./test.sh
ARCHS="arm64 x86_64" SIGN_ID=- ./build.sh
codesign --force --options runtime --timestamp --sign "$ID" "$APP"

if [ -z "$SKIP_NOTARIZE" ]; then
    ditto -c -k --keepParent "$APP" build/MacClean.zip
    xcrun notarytool submit build/MacClean.zip --keychain-profile "$PROFILE" --wait
    rm build/MacClean.zip
    xcrun stapler staple "$APP"
fi

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/MacClean.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname MacClean -srcfolder "$STAGE" -format UDZO "$DMG"
codesign --timestamp --sign "$ID" "$DMG"
if [ -z "$SKIP_NOTARIZE" ]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature -v "$DMG"
fi
shasum -a 256 "$DMG"
