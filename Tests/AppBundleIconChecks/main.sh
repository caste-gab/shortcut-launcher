#!/bin/sh
set -eu

app="${1:?Usage: sh Tests/AppBundleIconChecks/main.sh <ShortcutApp.app>}"
plist="$app/Contents/Info.plist"

if ! icon_file="$(plutil -extract CFBundleIconFile raw -o - "$plist")"; then
    echo "FAIL: CFBundleIconFile is missing from Info.plist"
    exit 1
fi

if [ "$icon_file" != "AppIcon" ]; then
    echo "FAIL: CFBundleIconFile is '$icon_file', expected AppIcon (without extension)"
    exit 1
fi

icon_path="$app/Contents/Resources/$icon_file.icns"
if [ ! -s "$icon_path" ]; then
    echo "FAIL: $icon_path is missing or empty"
    exit 1
fi

if ! file -b "$icon_path" | grep -q "Mac OS X icon"; then
    echo "FAIL: $icon_path is not a valid .icns file"
    exit 1
fi

echo "PASS: app bundle resolves AppIcon.icns from CFBundleIconFile=AppIcon"
