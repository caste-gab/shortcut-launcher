#!/bin/sh
set -eu

app="${1:?Usage: sh Tests/AppBundleAutomationChecks/main.sh <ShortcutApp.app>}"
plist="$app/Contents/Info.plist"

if ! description="$(plutil -extract NSAppleEventsUsageDescription raw -o - "$plist" 2>/dev/null)"; then
    echo "FAIL: NSAppleEventsUsageDescription is missing from Info.plist"
    exit 1
fi

if [ -z "$description" ]; then
    echo "FAIL: NSAppleEventsUsageDescription is empty"
    exit 1
fi

echo "PASS: app bundle declares NSAppleEventsUsageDescription"
