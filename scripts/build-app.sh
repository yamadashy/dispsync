#!/bin/sh
# Builds dist/dispsync.app. Installs nothing.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product DispsyncApp
# A copy may be running from dist/dispsync.app, so build beside it and swap by renaming.
app="dist/staging/dispsync.app"
rm -rf dist/staging
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/DispsyncApp" "$app/Contents/MacOS/dispsync"
cp LICENSE THIRD_PARTY_LICENSES "$app/Contents/Resources/"
cp Resources/icon/AppIcon.icns Resources/icon/MenuBarIcon.svg "$app/Contents/Resources/"
# Plain files in the main bundle, where the app looks. SwiftPM's resource bundles do not fit a .app.
cp -R Resources/*.lproj "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.yamadashy.dispsync</string>
    <key>CFBundleName</key><string>dispsync</string>
    <key>CFBundleExecutable</key><string>dispsync</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>ja</string></array>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [ -e dist/dispsync.app ]; then mv dist/dispsync.app "dist/previous-$(date +%Y%m%d-%H%M%S)-$$"; fi
mv "$app" dist/dispsync.app
rmdir dist/staging
# Delete replaced bundles, except one that a copy still runs from.
for old in dist/previous-*; do
    [ -e "$old" ] || continue
    if /usr/sbin/lsof -t "$old/Contents/MacOS/dispsync" >/dev/null 2>&1; then
        echo "kept $PWD/$old: a copy is still running from it"
    else
        rm -rf "$old"
    fi
done
echo "built $PWD/dist/dispsync.app"
