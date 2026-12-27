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

# Without the hardened runtime any program could load its own code in the app, and use its permissions.
if ! codesign -dv "$app" 2>&1 | grep -q "flags=.*runtime"; then
    echo "FAIL: the app is not signed with the hardened runtime"
    exit 1
fi
echo "PASS: other programs cannot load code in the app"

entitlements="$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -o - - 2>/dev/null || true)"
if [ "$entitlements" != '{"com.apple.security.automation.apple-events":true}' ]; then
    echo "FAIL: the app must have the entitlement for the selection of the Finder, and no other: $entitlements"
    exit 1
fi
echo "PASS: the only entitlement is the one for the selection of the Finder"
