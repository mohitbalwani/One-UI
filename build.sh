#!/bin/bash
# Builds "One UI.app" into ./build. Needs only the Swift command line tools.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="build/One UI.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/OneUI "$APP/Contents/MacOS/OneUI"

if [ ! -f Resources/AppIcon.icns ]; then
    swift Resources/make-icon.swift Resources
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>One UI</string>
    <key>CFBundleDisplayName</key><string>One UI</string>
    <key>CFBundleIdentifier</key><string>local.one-ui</string>
    <key>CFBundleExecutable</key><string>OneUI</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>One UI asks your terminal to bring the tab of a session to the front.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
