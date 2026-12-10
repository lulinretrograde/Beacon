#!/bin/sh
# Builds .build/Beacon.app from a release build of the beacon binary.
set -eu
cd "$(dirname "$0")/.."

VERSION="0.1.0"
APP=".build/Beacon.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/beacon"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/beacon"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Beacon</string>
  <key>CFBundleDisplayName</key><string>Beacon</string>
  <key>CFBundleIdentifier</key><string>dev.simon.beacon</string>
  <key>CFBundleExecutable</key><string>beacon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Beacon turns what you say into text when you press the dictation hotkey. The audio stays on this Mac.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null
echo "built $APP"
