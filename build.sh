#!/bin/zsh
set -eu
cd "${0:A:h}"
APP="${APP_OUTPUT:-$PWD/USB3 Viewer.app}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" .build/module-cache
xcrun swiftc -swift-version 5 -O -module-cache-path "$PWD/.build/module-cache" -target arm64-apple-macosx13.0 Sources/AudioCompressor.swift Sources/main.swift -o "$APP/Contents/MacOS/USB3Viewer" -framework AppKit -framework AVFoundation
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>USB3Viewer</string>
<key>CFBundleIdentifier</key><string>local.james.usb3viewer</string>
<key>CFBundleIconFile</key><string>USB3Viewer</string>
<key>CFBundleName</key><string>USB3 Viewer</string>
<key>CFBundleDisplayName</key><string>USB3 Viewer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.8.0</string>
<key>CFBundleVersion</key><string>11</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSCameraUsageDescription</key><string>Display live video from your selected USB capture device.</string>
<key>NSMicrophoneUsageDescription</key><string>Play live audio from your selected USB capture device through the Mac audio output.</string>
<key>NSCameraUseExternalDeviceType</key><true/>
</dict></plist>
PLIST
if [[ ! -f Assets/USB3Viewer.icns || Assets/USB3Viewer.png -nt Assets/USB3Viewer.icns ]]; then
    ./build-icon.sh
fi
cp Assets/USB3Viewer.icns "$APP/Contents/Resources/USB3Viewer.icns"
IDENTITY="${SIGNING_IDENTITY:--}"
if [[ "$IDENTITY" == "-" ]]; then
    codesign --force --sign - --identifier local.james.usb3viewer "$APP"
else
    codesign --force --sign "$IDENTITY" --options runtime --timestamp --entitlements entitlements.plist --identifier local.james.usb3viewer "$APP"
fi
codesign --verify --deep --strict "$APP"
print "Built: $APP"
