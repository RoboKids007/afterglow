#!/bin/zsh
# Builds Afterglow.app in this folder.
set -e
cd "${0:A:h}"
A=Afterglow.app/Contents
mkdir -p $A/MacOS
cat > $A/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.afterglow</string>
<key>CFBundleName</key><string>Afterglow</string>
<key>CFBundleExecutable</key><string>Afterglow</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Reads which song Spotify is playing so the right lyrics show.</string>
<key>NSAudioCaptureUsageDescription</key><string>Follows the beat of the music for the glowing border. Nothing is recorded.</string>
</dict></plist>
P
mkdir -p $A/Resources; rm -rf $A/Resources/Animations; cp -R Animations $A/Resources/
swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 Sources/*.swift -o $A/MacOS/Afterglow
codesign --force --sign - Afterglow.app
echo "Built $PWD/Afterglow.app"
