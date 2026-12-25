#!/bin/sh
# MacClean.app'i build/ altında oluşturur.
set -e
cd "$(dirname "$0")"
APP=build/MacClean.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# ARCHS="arm64 x86_64" ile iki işlemci için tek uygulama üretilir (release.sh böyle kullanır).
SLICES=
for ARCH in ${ARCHS:-$(uname -m)}; do
    swiftc -swift-version 5 -Osize -whole-module-optimization -target "$ARCH-apple-macos13.0" \
        Sources/*.swift -o "build/MacClean-$ARCH"
    SLICES="$SLICES build/MacClean-$ARCH"
done
lipo -create $SLICES -output "$APP/Contents/MacOS/MacClean"
rm -f $SLICES
strip -x "$APP/Contents/MacOS/MacClean"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>tech.curiosity.macclean</string>
<key>CFBundleName</key><string>MacClean</string>
<key>CFBundleExecutable</key><string>MacClean</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>${VERSION:-1.1.0}</string>
<key>CFBundleVersion</key><string>${VERSION:-1.1.0}</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>tr</string></array>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHumanReadableCopyright</key><string>© 2026 Can Göymen. MIT.</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
# Sabit imza sayesinde macOS, verilen izinleri yeni derlemelerde de hatırlar. Sertifika yoksa geçici imza.
SIGN_ID="${SIGN_ID:-Apple Development}"
security find-identity -v -p codesigning | grep -q "$SIGN_ID" || SIGN_ID=-
codesign --force --timestamp=none --sign "$SIGN_ID" "$APP"
echo "Hazır: $APP"
