#!/bin/sh
# Builds dist/Dispsync.app. Installs nothing.
# DISPSYNC_VERSION sets the version, such as 0.2.0.
# DISPSYNC_LYREN, the path of lyr, puts the engine in Lyren into the app too. See lyren/README.md.
set -eu
version="${DISPSYNC_VERSION-0.1.1}"
# The first pattern also rejects line breaks, which grep would treat as separate lines.
case "$version" in *[!0-9.]*) valid=no ;; *) valid=yes ;; esac
if [ "$valid" = no ] || ! printf '%s\n' "$version" | grep -Eqx '(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}'; then
    echo "DISPSYNC_VERSION must be three numbers such as 0.1.0" >&2
    exit 1
fi
lyr="${DISPSYNC_LYREN:+$(realpath "$DISPSYNC_LYREN")}"
cd "$(dirname "$0")/.."
swift build --package-path swift -c release --product DispsyncApp
# A copy may be running from dist/Dispsync.app, so build beside it and swap by renaming.
app="dist/staging/Dispsync.app"
rm -rf dist/staging
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build --package-path swift -c release --show-bin-path)/DispsyncApp" "$app/Contents/MacOS/dispsync"
cp LICENSE THIRD_PARTY_LICENSES "$app/Contents/Resources/"
cp swift/Resources/icon/AppIcon.icns swift/Resources/icon/MenuBarIcon.svg "$app/Contents/Resources/"
# Plain files in the main bundle, where the app looks. SwiftPM's resource bundles do not fit a .app.
cp -R swift/Resources/*.lproj "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.yamadashy.dispsync</string>
    <key>CFBundleName</key><string>Dispsync</string>
    <key>CFBundleExecutable</key><string>dispsync</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>ja</string></array>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
if [ -n "$lyr" ]; then
    (cd lyren && LYREN_LD="$PWD/native/ld.sh" "$lyr" build //app:sync --profile dev)
    engine="$app/Contents/MacOS/dispsync-sync"
    cp lyren/.work/dev/app/sync "$engine"
    chmod 755 "$engine"
    # Before the app, whose signature covers it.
    codesign --force --sign - --identifier io.github.yamadashy.dispsync.sync "$engine"
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [ -e dist/Dispsync.app ]; then mv dist/Dispsync.app "dist/previous-$(date +%Y%m%d-%H%M%S)-$$"; fi
mv "$app" dist/Dispsync.app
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
echo "built $PWD/dist/Dispsync.app"
