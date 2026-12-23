#!/bin/sh
# Builds MekaMode.app next to this script.
set -e
cd "$(dirname "$0")"
swift build -c release --product MekaMode
A=MekaMode.app/Contents
mkdir -p $A/MacOS $A/Resources
cp brain.py $A/Resources/
cp "$(swift build -c release --show-bin-path)/MekaMode" $A/MacOS/MekaMode
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.meka.mode</string>
<key>CFBundleName</key><string>LARPdive</string>
<key>CFBundleExecutable</key><string>MekaMode</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSCameraUsageDescription</key><string>LARPdive reads your hand signals. Pictures are never saved or sent anywhere.</string>
<key>NSDocumentsFolderUsageDescription</key><string>LARPdive reads what Superwhisper wrote down, so it can do what you say.</string>
<key>NSCameraReactionEffectGesturesEnabledDefault</key><false/>
</dict></plist>
P
# shortcut: signed by name only, so permissions survive rebuilds but another app could borrow the name; use a real certificate before sharing it
codesign --force --sign - --identifier com.meka.mode -r='designated => identifier "com.meka.mode"' MekaMode.app
