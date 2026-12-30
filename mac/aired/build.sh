#!/bin/sh
set -eu
cd "$(dirname "$0")"
scratch="$HOME/Library/Caches/persutils/aired"
swift test --scratch-path "$scratch"
swift build -c release --scratch-path "$scratch"
binary="$(swift build -c release --scratch-path "$scratch" --show-bin-path)/Aired"
app="/Applications/Aired.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp tmdb.svg "$app/Contents/Resources/"
cp "$binary" "$app/Contents/MacOS/Aired"
iconset="$scratch/AppIcon.iconset"
rm -rf "$iconset"
mkdir -p "$iconset"
swift icon.swift "$iconset"
iconutil -c icns -o "$app/Contents/Resources/AppIcon.icns" "$iconset"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Aired</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.github.persutils.aired</string>
    <key>CFBundleName</key>
    <string>Aired</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>27.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
