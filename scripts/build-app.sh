#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT"

# macOS ties settings and permissions to this identifier. To use your own, create
# scripts/local.env (ignored by Git) with: BUNDLE_ID=com.yourname.shortcutlauncher
BUNDLE_ID="com.example.shortcutlauncher"
if [ -f "$ROOT/scripts/local.env" ]; then . "$ROOT/scripts/local.env"; fi

swift build -c release --product ShortcutApp
BIN_DIR="$(swift build -c release --show-bin-path)"
# Signed away from this folder: iCloud adds information to the files of Documents, and codesign refuses it.
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE:?}"' EXIT
APP="$STAGE/ShortcutApp.app"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ShortcutApp" "$APP/Contents/MacOS/ShortcutApp"
cp "$ROOT/Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/Assets/introduction.m4a" "$APP/Contents/Resources/introduction.m4a"
cp -R "$ROOT"/Resources/*.lproj "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>it</string>
        <string>es</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>ShortcutApp</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleName</key>
    <string>Shortcut Launcher</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.13.0</string>
    <key>CFBundleVersion</key>
    <string>17</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Shortcut Launcher reads the file selected in the Finder to convert it without asking you to choose it again, and empties the Trash when you ask.</string>
    <key>NSDocumentsFolderUsageDescription</key>
    <string>Shortcut Launcher shows your documents in the search, if you turned files on.</string>
    <key>NSDesktopFolderUsageDescription</key>
    <string>Shortcut Launcher shows the files on your desktop in the search, if you turned files on.</string>
    <key>NSDownloadsFolderUsageDescription</key>
    <string>Shortcut Launcher shows your downloads in the search, if you turned files on.</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

# macOS needs a complete signature to show the notifications of the app.
# The hardened runtime keeps the code of other programs out of the app, and out of the permissions
# given to it. It allows only what is written here: asking the Finder for the selected file, or to empty the Trash.
cat > "$STAGE/entitlements.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.automation.apple-events</key>
    <true/>
</dict>
</plist>
PLIST
xattr -cr "$APP"
strip -S -x "$APP/Contents/MacOS/ShortcutApp" 2>/dev/null
codesign --force --options runtime --entitlements "$STAGE/entitlements.plist" --sign - "$APP" 2>/dev/null

mkdir -p "$ROOT/dist"
rm -rf "${ROOT:?}/dist/ShortcutApp.app"
mv "$APP" "$ROOT/dist/ShortcutApp.app"

printf 'Created %s\n' "$ROOT/dist/ShortcutApp.app"
