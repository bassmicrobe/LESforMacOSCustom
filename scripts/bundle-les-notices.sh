#!/bin/bash
set -euo pipefail
cd "${SRCROOT:?}"
out="${BUILT_PRODUCTS_DIR:?}/${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}/Notices"
mkdir -p "$out"
files=(LICENSE CREDITS.md extensions/les/COPYING.txt extensions/les/AUTHORS.txt
       "Pods/Target Support Files/Pods-Hammerspoon/Pods-Hammerspoon-acknowledgements.markdown"
       Pods/*/LICENSE* extensions/*/LICENSE*)
for file in "${files[@]}"; do
    [[ -f "$file" && ! -L "$file" ]] || exit 1
    mkdir -p "$out/$(dirname "$file")"
    install -m 0644 "$file" "$out/$file"
done
sed -n '/^\* Copyright (C) .*Lua.org, PUC-Rio\./,/^\* SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE\./p' \
  LuaSkin/lua-5.4.7/src/lua.h | sed 's/^\* *//' > "$out/Lua.txt"
grep -q 'Permission is hereby granted' "$out/Lua.txt"
grep -q 'OTHER DEALINGS IN THE SOFTWARE' "$out/Lua.txt"
