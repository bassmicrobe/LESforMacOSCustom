--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

------------------------
--  Integrity checks  --
------------------------

-- Distinguish ENOENT from permission errors. Only fresh setup may install
-- the bundled default without asking; an existing menu is never reset here.
function testmenuconfig(firstRun)
    local path = GetDataPath(MenuConfigFile)
    local attrs = hs.fs.symlinkAttributes(path)
    if not attrs or attrs.mode == "file" then
        local file, _, err = io.open(path, "r")
        if file then
            if file:close() then return true end
        elseif err == 2 and not attrs then
            if not firstRun and not HSMakeQuery(programName, L("menuconfig_missing"), "critical") then
                return false
            end
            if not hs.fs.symlinkAttributes(path) and ShellCopy(GetBundleAssetsPath(MenuConfigFile), path) then
                return true
            end
            if not firstRun then HSMakeAlert(programName, L("scanner_menuconfig_save_failed"), true, "warning") end
            return false
        end
    end
    if not firstRun then HSMakeAlert(programName, L("menuconfig_read_failed"), true, "warning") end
    return false
end

-- this is what happens when you hit "readme" in the default plugin menu.

function readme()
    HSPlayAudioFile(strJoinPaths(BundleResourceAssetsPath, "readmejingle.wav"))
    HSMakeAlert(programName, L("readme_body"))
end

-------------------------------------
--  digesting the menuconfig file  --
-------------------------------------

-- Share the editor's grammar: category paths, not global display names, define
-- ownership. Assemble a fresh tree before replacing a working live menu.
function buildPluginMenu()
    local file = io.open(GetDataPath("menuconfig.ini"), "r")
    if not file then
        print("buildPluginMenu(): menuconfig.ini cannot be opened")
        return false
    end
    local input <close> = file
    local source = input:read("*a")
    if not input:close() or not source or not utf8.len(source) then return false end
    local format = require("util.menuconfigformat")
    local normalized = source:gsub("“", '"'):gsub("”", '"')
    local parsed = format.parse(normalized)
    if not parsed then
        print("buildPluginMenu(): check category depths and name/query pairs")
        return false
    end
    local root, registry, history, diagnostics = {}, {}, {}, {}
    local stack = {[0] = {entries = root, label = ""}}
    local function record(depth, label, first, second)
        local prefix = depth .. ", " .. label .. ", "
        diagnostics[#diagnostics + 1] = prefix .. first
        diagnostics[#diagnostics + 1] = prefix .. second
    end
    format.walk(parsed, parsed.layout, function(kind, value, depth, raw)
        if kind == "open" then
            local parent, entries = stack[depth - 1].entries, {}
            local label = string.rep("/", depth) .. value.name
            stack[depth] = {entries = entries, label = label}
            parent[#parent + 1] = {title = value.name, menu = entries}
            registry[value.name] = entries
            history[#history + 1] = value.name
            record(depth, label, "❗️", "❗️")
        elseif kind == "separator" then
            local entries = stack[depth].entries
            entries[#entries + 1] = {title = "-"}
            record(depth, stack[depth].label, "--", "--")
        elseif kind == "row" then
            local entries = stack[depth].entries
            entries[#entries + 1] = {title = value.name, fn = function() loadPlugin(raw) end}
            record(depth, stack[depth].label, value.name, raw)
        end
    end)
    menu, pluginArray = root, diagnostics
    _G._pluginCategories, _G.categoryhistory_list = registry, history
    if parsed.hasReadme then
        table.insert(menu, {
            title = L("plugin_readme"),
            fn = function()
                readme()
            end
        })
    end
    return true
end

function clearcategories()
    -- Clear all category tables from the dedicated registry.
    -- This prevents double entries from showing up after reloadLES() was executed.
    if _G._pluginCategories then
        for name, _ in pairs(_G._pluginCategories) do
            _G._pluginCategories[name] = nil
        end
    end
    _G.categoryhistory_list = nil
end

---------------------------------
--  Creating menubar contents  --
---------------------------------

-- Bundled Hammerspoon only loads Lua from the .app bundle; a broken/missing PNG there leaves no tray UI.
-- We mirror the PNG into ~/.les/resources/ once so users can fix the file without rebuilding, and we fall
-- back to an embedded ASCII image if every PNG path fails.

local LES_TRAY_ASCII_FALLBACK = "ASCII:"
    .. "..................\n"
    .. "..................\n"
    .. "...########.......\n"
    .. "...######.........\n"
    .. "...##.............\n"
    .. "...##.............\n"
    .. "...##.............\n"
    .. "...#######........\n"
    .. "..................\n"
    .. ".................."

local function lesTrayIconPathCandidates()
    local paths = {}
    if type(GetDataPath) == "function" then
        paths[#paths + 1] = GetDataPath("resources/osxTrayIcon.png")
    end
    if BundleResourcePath then
        paths[#paths + 1] = BundleResourcePath .. "/assets/osxTrayIcon.png"
    end
    local bp = hs.processInfo and hs.processInfo.bundlePath
    if bp then
        paths[#paths + 1] = bp .. "/Contents/Resources/extensions/hs/les/assets/osxTrayIcon.png"
    end
    return paths
end

local function tryMenubarIconFromPath(item, path)
    if not path or not item then
        return false
    end
    local img = hs.image and hs.image.imageFromPath(path)
    if img then
        -- Prefer template (menu bar tint / white in dark mode). Fall back to non-template if needed.
        if item:setIcon(img, true) or item:setIcon(img, false) then
            return true
        end
    end
    if item:setIcon(path, true) or item:setIcon(path, false) then
        return true
    end
    return false
end

local function ensureUserTrayIconMirror()
    if type(GetDataPath) ~= "function" or type(ShellCopy) ~= "function" or not ScriptUserResourcesPath then
        return
    end
    local destPath = GetDataPath("resources/osxTrayIcon.png")
    if ioIsFilePresent(destPath) then
        return
    end
    local srcPath = BundleResourcePath .. "/assets/osxTrayIcon.png"
    if not ioIsFilePresent(srcPath) then
        return
    end
    if not ShellCreateDirectory(ScriptUserResourcesPath) or not ShellCopy(srcPath, destPath) then
        print("[LES] could not install the local tray icon; using the bundled fallback")
    end
end

--- Apply PNG template icon or text "LES" to the main status item (never leave both unset).
---@param item hs.menubar|nil
---@return string status token for diagnostics
function applyLesMainMenubarAppearance(item)
    if item == nil then
        return "nil_item"
    end
    if _G.texticon == 1 then
        item:setIcon(nil)
        item:setTitle("LES")
        item:setTooltip(programName or "Live Enhancement Suite")
        return "texticon"
    end
    item:setTitle("")
    for _, path in ipairs(lesTrayIconPathCandidates()) do
        if ioIsFilePresent(path) then
            if tryMenubarIconFromPath(item, path) then
                item:setTooltip(programName or "Live Enhancement Suite")
                return "png_ok:" .. path
            end
        end
    end
    if item:setIcon(LES_TRAY_ASCII_FALLBACK, true) or item:setIcon(LES_TRAY_ASCII_FALLBACK, false) then
        item:setTooltip(programName or "Live Enhancement Suite")
        return "ascii_ok"
    end
    item:setIcon(nil)
    item:setTitle("LES")
    item:setTooltip(programName or "Live Enhancement Suite")
    return "text_fallback"
end

function buildMenuBar() -- this function makes the menu bar happen, the one that pops up when you click the icon in the top right.
    ensureUserTrayIconMirror()
    LESmenubar = LESmenubar or hs.menubar.new()
    if LESmenubar == nil then
        print("[LES] buildMenuBar: hs.menubar.new() returned nil (status item limit?). Quit Hammerspoon fully and retry.")
        return false
    end
    local okMenu, installed = pcall(function()
        return LESmenubar:setMenu(getMenuBar(_G.enabledebug == 1, _G.stricttimevar))
    end)
    if not okMenu or not installed then
        print("[LES] buildMenuBar: setMenu failed")
        return false
    end
    applyLesMainMenubarAppearance(LESmenubar)
    -- Re-assert a non-default menubar state (e.g. paused) after a rebuild;
    -- otherwise a reload while paused would silently revert to the normal icon (#55).
    if _G.lesMenubarState == "paused" and type(updateMenuBarState) == "function" then
        updateMenuBarState("paused")
    end
    return true
end

local function createPopup(entries, title)
    local item = hs.menubar.new(false)
    if not item then return nil end
    local ok, installed = pcall(function()
        return item:setMenu(entries) and item:setTitle(title)
    end)
    if ok and installed then return item end
    item:delete()
    return nil
end

function rebuildRcMenu()
    -- Do not publish only half a pair when a live editor refresh fails.
    local plugin = createPopup(menu, "LES")
    if not plugin then return false end
    local piano = createPopup(ShiftDoubleRightClickMenu, "Piano")
    if not piano then
        plugin:delete()
        return false
    end
    if pluginMenu then pluginMenu:delete() end
    if pianoMenu then pianoMenu:delete() end
    pluginMenu, pianoMenu = plugin, piano
    return true
end
