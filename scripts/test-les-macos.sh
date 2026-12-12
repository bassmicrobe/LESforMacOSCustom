#!/bin/bash
# Local fixtures only. No launchctl, Keychain access or real app launch.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:?--standalone or absolute DerivedData path}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cc=(xcrun clang -fobjc-arc -fmodules)
appkit=(-framework AppKit '-DLES_HOST_BUNDLE_ID="org.les.Live-Enhancement-Suite-Custom"')
test_program() {
    local name=$1
    shift
    "${cc[@]}" "$@" "scripts/test-les-$name.m" -o "$tmp/$name"
    "$tmp/$name"
}
test_program watcher "${appkit[@]}"
test_program cli "${appkit[@]}" -ledit
test_program files -framework Foundation -I Hammerspoon Hammerspoon/MJFileUtils.m
test_program keychain -framework Foundation -framework Security
if [[ "$mode" == --standalone ]]; then
    exit 0
fi

products="$mode/Build/Products/Release"
intents="$mode/Build/Intermediates.noindex/Hammerspoon.build/Release/Hammerspoon.build/DerivedSources/IntentDefinitionGenerated/Intents"
app="$products/Live Enhancement Suite Custom.app"
bash scripts/verify-les-bundle.sh "$app"
lua=(-F "$products" -framework Foundation -framework LuaSkin -Wl,-rpath,"$products")
test_program intent "${lua[@]}" -framework Intents -I Hammerspoon -I "$intents" \
    Hammerspoon/HSExecuteLuaIntentHandler.m "$intents/HSExecuteLuaIntent.m"
test_program chooser "${lua[@]}" -framework Cocoa -I extensions/chooser extensions/chooser/HSChooser.m
"${cc[@]}" "${lua[@]}" scripts/test-les-runtime.m -o "$tmp/runtime"
"$tmp/runtime" "$app" extensions/les/assets/menuconfig.ini
