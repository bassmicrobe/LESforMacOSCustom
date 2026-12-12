-- SPDX-License-Identifier: MIT
-- Scan persistence shares one validation policy and one category ordering
-- for full and incremental menus. Each scanner uses its own host services.
local CACHE_FILE = "plugin_cache.json"
local writeAtomic = require("util.atomicfile")
local menuFormat = require("util.menuconfigformat")
local validation = require("util.menuconfigvalidation")
local backupName = require("util.backupname")
local guard = require("util.fileguard")

local function validPlugins(plugins)
    if type(plugins) ~= "table" then return false end
    for name, info in pairs(plugins) do
        if not validation.isPluginName(name) or type(info) ~= "table" or type(info.format) ~= "string"
            or not validation.isCategoryName(info.category) then
            return false
        end
    end
    return true
end

-- ── Preferred category order for menuconfig.ini generation ─────────────
local CATEGORY_ORDER = {
    "Instruments", "Synthesizer", "Sampler", "Generator",
    "Compressor", "EQ", "Reverb", "Delay", "Distortion",
    "Modulation", "Pitch", "Mastering", "Utility",
    "MIDI Effect", "Effects",
}

return function(env)
    local _ENV = env
    local scanner = {}
    -- ═══════════════════════════════════════════════════════════════════════
    --  Cache: stores scan results to enable incremental diff scanning
    -- ═══════════════════════════════════════════════════════════════════════

    ---@return string
    local function cacheFilePath()
        return strJoinPaths(ScriptUserResourcesPath, CACHE_FILE)
    end

    --- Load cached scan data from disk.
    --- Returns { plugins = { [name] = { category, format } }, scanned_at = timestamp }
    ---@return table
    function scanner.loadCache()
        local path = cacheFilePath()
        local f = io.open(path, "r")
        if not f then return { plugins = {}, scanned_at = 0 } end
        local raw = f:read("*a")
        if not f:close() or not raw or raw == "" then return { plugins = {}, scanned_at = 0 } end
        local ok, data = pcall(hs.json.decode, raw)
        if ok and type(data) == "table" and type(data.scanned_at) == "number"
            and data.scanned_at >= 0 and data.scanned_at < math.huge and validPlugins(data.plugins) then
            return data
        end
        return { plugins = {}, scanned_at = 0 }
    end

    --- Save scan cache to disk.
    ---@param data table
    function scanner.saveCache(data)
        ShellCreateDirectory(ScriptUserResourcesPath)
        local path = cacheFilePath()
        -- Guard + atomic write, and DON'T fail silently: a swallowed write error
        -- left scanned_at unpersisted, degrading every subsequent run to a full rescan.
        local ok, json = pcall(hs.json.encode, data, true)
        if not ok or type(json) ~= "string" then
            print("[LES][scanner] saveCache: JSON encode failed; cache not written")
            return false
        end
        return writeAtomic(path, json, _ENV)
    end

    -- ═══════════════════════════════════════════════════════════════════════
    --  menuconfig.ini generation and merging
    -- ═══════════════════════════════════════════════════════════════════════

    --- Group a flat plugin map by category.
    ---@param plugins table<string, table>
    ---@return table<string, table[]>
    local function groupByCategory(plugins)
        local categorized = {}
        for name, info in pairs(plugins) do
            local cat = info.category
            if not categorized[cat] then categorized[cat] = {} end
            table.insert(categorized[cat], { name = name, format = info.format })
        end
        for _, list in pairs(categorized) do
            table.sort(list, function(a, b) return a.name < b.name end)
        end
        return categorized
    end


    local function appendGroups(categorized, add)
        local used = {}
        for _, cat in ipairs(CATEGORY_ORDER) do
            local list = categorized[cat]
            if list and #list > 0 then
                used[cat] = true
                add("/" .. cat)
                for _, p in ipairs(list) do
                    add(p.name)
                    add('"' .. p.name .. '"')
                    add("")
                end
            end
        end

        -- Remaining categories
        local remaining = {}
        for cat, _ in pairs(categorized) do
            if not used[cat] then remaining[#remaining + 1] = cat end
        end
        table.sort(remaining)
        for _, cat in ipairs(remaining) do
            local list = categorized[cat]
            if list and #list > 0 then
                add("/" .. cat)
                for _, p in ipairs(list) do
                    add(p.name)
                    add('"' .. p.name .. '"')
                    add("")
                end
            end
        end
    end

    --- Generate a full menuconfig.ini string from a plugin map.
    ---@param plugins table<string, table>
    ---@return string
    function scanner.generateMenuconfig(plugins)
        local categorized = groupByCategory(plugins)
        local lines = {}
        local function add(line) lines[#lines + 1] = line end

        add("; Auto-generated by LES Plugin Scanner")
        add("; " .. os.date("%Y-%m-%d %H:%M:%S"))
        add("; Feel free to edit, rearrange, or add plugins manually")
        add("")
        appendGroups(categorized, add)


        add("")
        add(";V DONT REMOVE THIS OR THE PROGRAM WILL NOT WORK V")
        add("End")
        return table.concat(lines, "\n")
    end

    --- Append new plugins to existing menuconfig.ini (before the End marker).
    --- Only adds plugins not already present. Groups by category.
    ---@param newPlugins table<string, table>  { [name] = { category, format } }
    ---@return number|nil count Count of plugins actually appended, or nil on persistence failure
    ---@return string|nil errorMessage
    local function appendToMenuconfig(newPlugins)
        if not validPlugins(newPlugins) then return nil, "invalid plugin metadata" end
        local menuLines = {}
        local readCallOK, readResult = pcall(fileToTable, GetDataPath(MenuConfigFile), menuLines)
        if not readCallOK or readResult ~= true then return nil, "menuconfig read failed" end
        local existing = menuFormat.names(menuLines)
        if not existing then return nil, "invalid menuconfig" end

        -- Filter out plugins already in menuconfig
        local toAdd = {}
        for name, info in pairs(newPlugins) do
            if not existing[name:lower()] then
                toAdd[name] = info
            end
        end

        -- Count
        local count = 0
        for _ in pairs(toAdd) do count = count + 1 end
        if count == 0 then return 0 end

        -- Find the "End" marker line index
        local endIdx = nil
        for i = #menuLines, 1, -1 do
            if menuLines[i] and (menuLines[i]:match("^%s*End%s*$") or menuLines[i]:match("^%s*End%s*;")) then
                endIdx = i
                break
            end
        end
        if not endIdx then
            return nil, "menuconfig End marker missing"
        end

        -- Build insertion lines grouped by category
        local categorized = groupByCategory(toAdd)
        local insertLines = {}
        local function add(line) insertLines[#insertLines + 1] = line end

        add("")
        add("; ── New plugins detected " .. os.date("%Y-%m-%d %H:%M") .. " ──")
        appendGroups(categorized, add)

        add("/nocategory")

        -- Build once instead of shifting all prior insertions for every new line.
        -- Preserve both the original prefix and any comments after the End marker.
        local mergedLines = {}
        for i = 1, endIdx - 1 do mergedLines[#mergedLines + 1] = menuLines[i] end
        for _, line in ipairs(insertLines) do mergedLines[#mergedLines + 1] = line end
        for i = endIdx, #menuLines do mergedLines[#mergedLines + 1] = menuLines[i] end

        local writeCallOK, persisted = pcall(tableToFile, GetDataPath(MenuConfigFile), mergedLines)
        if not writeCallOK or persisted ~= true then
            return nil, "menuconfig write failed"
        end
        return count
    end

    function scanner.appendToMenuconfig(newPlugins)
        local count, err = guard(_ENV, GetDataPath(MenuConfigFile), function()
            return appendToMenuconfig(newPlugins)
        end)
        return count or nil, err
    end

    --- Back up and atomically replace menuconfig.ini with a generated configuration.
    ---@param plugins table<string, table>
    ---@param timestamp number|nil
    ---@return boolean ok
    ---@return string|nil errorMessage
    ---@return string|nil backupFilename
    local function saveGeneratedMenuconfig(plugins, timestamp)
        local path = GetDataPath(MenuConfigFile)
        local backupFilename = nil
        local backupTimestamp = math.floor(tonumber(timestamp) or hs.timer.secondsSinceEpoch())
        if not validPlugins(plugins) then return false, "invalid plugin metadata" end
        local hasExistingFile = type(ioIsFilePresent) == "function" and ioIsFilePresent(path)
        if not hasExistingFile and hs.fs and hs.fs.symlinkAttributes and hs.fs.symlinkAttributes(path) then
            return false, "menuconfig backup unavailable"
        end

        if hasExistingFile then
            local backupPath, name = backupName(backupTimestamp, function(stamp)
                local file = string.format("menuconfig_%d.ini", stamp)
                return GetDataPath(file), file
            end, hs.fs)
            backupFilename = name
            if not backupPath or type(ShellCopy) ~= "function" or ShellCopy(path, backupPath, true) ~= true then
                return false, "menuconfig backup failed"
            end
        end

        local content = scanner.generateMenuconfig(plugins)
        local lines = {}
        for line in (content .. "\n"):gmatch("(.-)\n") do
            lines[#lines + 1] = line
        end
        local writeCallOK, persisted = pcall(tableToFile, path, lines)
        if not writeCallOK or persisted ~= true then
            return false, "menuconfig write failed"
        end

        return true, nil, backupFilename
    end

    function scanner.saveGeneratedMenuconfig(plugins, timestamp)
        return guard(_ENV, GetDataPath(MenuConfigFile), function()
            return saveGeneratedMenuconfig(plugins, timestamp)
        end)
    end

    return scanner
end
