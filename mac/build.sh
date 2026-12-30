#!/bin/zsh
# Builds Jarvis.app and installs it into ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

# The product name people see and hear (menus, notifications, permission prompts). Change it here to rename the
# Mac app; Brand.name reads it from Info.plist. The bundle id, file names and signing identity stay the same (rule C9).
NAME="Jarvis"
APP=build/Jarvis.app
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

swiftc -O -target arm64-apple-macosx14.0 sources/**/*.swift -o "$APP/Contents/MacOS/Jarvis"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.jarvis</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>Jarvis</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>NSMicrophoneUsageDescription</key><string>$NAME uses the microphone only while you dictate a question.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>$NAME turns your speech into text so you can ask questions by voice.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>$NAME adds the to-dos you ask for to Apple Reminders and reads your open to-dos for your morning brief.</string>
  <key>NSRemindersUsageDescription</key><string>$NAME adds the to-dos you ask for to Apple Reminders and reads your open to-dos for your morning brief.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>$NAME adds the events you ask for to Apple Calendar and reads today's events for your morning brief.</string>
  <key>NSCalendarsUsageDescription</key><string>$NAME adds the events you ask for to Apple Calendar and reads today's events for your morning brief.</string>
  <key>NSAppleEventsUsageDescription</key><string>$NAME reads unread messages in Apple Mail, only when Mail is open, to mention the ones that matter in your morning brief.</string>
</dict>
</plist>
PLIST

# Sign with a fixed local identity so macOS keeps Accessibility / Screen Recording
# permissions across rebuilds. Falls back to ad-hoc signing if the identity is missing.
if security find-identity -p codesigning | grep -q "Jarvis Local Signing"; then
  codesign --force --sign "Jarvis Local Signing" "$APP"
else
  echo "warning: 'Jarvis Local Signing' identity not found; signing ad-hoc (permissions reset on each build)"
  codesign --force --sign - "$APP"
fi

mkdir -p ~/Applications
pkill -x Jarvis 2>/dev/null || true
rm -rf ~/Applications/Jarvis.app
cp -R "$APP" ~/Applications/
echo "Installed ~/Applications/Jarvis.app"
