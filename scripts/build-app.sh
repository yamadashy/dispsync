#!/bin/sh
# Builds dist/nits-sync.app. Installs nothing.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product NitsSyncApp
app="dist/nits-sync.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/NitsSyncApp" "$app/Contents/MacOS/nits-sync"
cp THIRD_PARTY_LICENSES "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.yamadashy.nits-sync</string>
    <key>CFBundleName</key><string>nits-sync</string>
    <key>CFBundleExecutable</key><string>nits-sync</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleDevelopmentRegion</key><string>ja</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "built $PWD/$app"
