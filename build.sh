#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
version=$(cat VERSION)
[[ "$version" =~ ^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$ ]]
out=$(mktemp -d "$PWD/GrooveBuild.XXXXXX")
app="$out/Groove.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Groove.html release.js "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Groove</string>
<key>CFBundleExecutable</key><string>Groove</string>
<key>CFBundleIdentifier</key><string>studio.sarthak.groove</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Groove reads track information and playback state from your selected music player.</string>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
xcrun swiftc -swift-version 5 -target arm64-apple-macosx13.0 -O main.swift Updates.swift -o "$app/Contents/MacOS/Groove"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
lipo "$app/Contents/MacOS/Groove" -verify_arch arm64
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
archive="Groove-$version-arm64.zip"
ditto -c -k --keepParent "$app" "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
shasum -a 256 -c "$archive.sha256"
echo "Built $app"
