#!/bin/bash
# Validate the actual built artifact. Run before signing off a release.
set -euo pipefail
cd "$(dirname "$0")/.."
app=${1:?absolute path to trusted LES app bundle}
res="$app/Contents/Resources"
notices="$res/Notices"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
codesign --verify --deep --strict "$app"
codesign --display --entitlements - --xml "$app" > "$tmp/entitlements.plist"
plutil -lint "$tmp/entitlements.plist"
if plutil -extract NSAppTransportSecurity.NSAllowsArbitraryLoads raw "$app/Contents/Info.plist" -o - 2>/dev/null | grep -qx true; then
    echo "Release has a global ATS exception" >&2
    exit 1
fi
plutil -convert xml1 "$tmp/entitlements.plist"
if grep -Eq '<key>com.apple.security.(cs.|get-task-allow|device.|personal-information.)' "$tmp/entitlements.plist"; then
    echo "Unexpected runtime exception or device entitlement" >&2
    exit 1
fi
grep -q '<key>com.apple.security.automation.apple-events</key>' "$tmp/entitlements.plist"
for file in LICENSE extensions/les/COPYING.txt extensions/les/AUTHORS.txt \
    "Pods/Target Support Files/Pods-Hammerspoon/Pods-Hammerspoon-acknowledgements.markdown" \
    CREDITS.md Pods/*/LICENSE* extensions/*/LICENSE*; do
    cmp "$file" "$notices/$file"
done
grep -q 'Permission is hereby granted' "$notices/Lua.txt"
cmp Podfile.lock Pods/Manifest.lock
shasum -a 256 -c docs/les-distribution.sha256
assets="$res/extensions/hs/les/assets"
for source in extensions/les/assets/*.{als,amxd,mp3,wav} "$assets"/*.{als,amxd,mp3,wav}; do
    file="extensions/les/assets/$(basename "$source")"
    grep -Fqx "$(shasum -a 256 "$file")" docs/les-distribution.sha256
    cmp "$file" "$assets/$(basename "$file")"
done
cmp extensions/ipc/ipc.lua "$res/extensions/hs/ipc.lua"
cmp extensions/ipc/cli/hs.man "$res/man/hs.man"
test ! -e "$res/extensions/hs/les/tests"
test ! -e "$res/extensions/hs/les/assets/watch_live_launch.sh"
cli="$app/Contents/Frameworks/hs/hs"
id=$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")
for arch in arm64 x86_64; do
    lipo "$app/Contents/MacOS/Live Enhancement Suite Custom" -verify_arch "$arch"
    strings -arch "$arch" "$cli" | grep -Fx "$id" >/dev/null
done
echo "LES bundle policy passed"
