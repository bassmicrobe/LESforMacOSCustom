--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

-----------------------------------------
--  Plugin Search UI (hs.chooser)      --
--  Category filter + sort by stats    --
-----------------------------------------

local pluginStats = require("tracking.pluginstats")

---@type hs.chooser|nil
local pluginChooser = nil
local chooserGeneration = 0

--- Current sort mode and category filter (persist across opens within session)
local currentSort = "name"         -- "name" | "frequency" | "recent" | "added"
local currentCategory = nil        -- nil = all, string = specific category

--- Recursively collect all plugin entries from the menu table.
--- Each entry has { text, subText, category, fn }.
---@param menuTable table
---@param category string  Human-readable breadcrumb
---@param results table
local function collectPlugins(menuTable, category, results)
    if type(menuTable) ~= "table" then return end
    for _, item in ipairs(menuTable) do
        if type(item) ~= "table" then goto continue end
        local title = item.title
        if title == nil or title == "-" then goto continue end

        if type(item.fn) == "function" then
            table.insert(results, {
                text     = title,
                subText  = (category ~= "" and category or L("chooser_plugin")),
                category = category,
                pluginID = #results + 1,
                fn       = item.fn,
            })
        elseif type(item.menu) == "table" then
            local subCat = (category ~= "") and (category .. " › " .. title) or title
            collectPlugins(item.menu, subCat, results)
        end
        ::continue::
    end
end

-- Lua character classes operate on bytes, so [^›] corrupts UTF-8 names
-- containing any byte of the separator. Split on the complete breadcrumb.
local function topCategory(category)
    local boundary = category:find(" › ", 1, true)
    return (boundary and category:sub(1, boundary - 1) or category):match("^%s*(.-)%s*$")
end

--- Extract unique top-level categories from choices.
---@param choices table
---@return table  Sorted list of category names
local function extractCategories(choices)
    local seen = {}
    local cats = {}
    for _, c in ipairs(choices) do
        local topCat = c.category
        if topCat ~= "" then
            -- Extract top-level category (before first " › ")
            local top = topCategory(topCat)
            if not seen[top] then
                seen[top] = true
                cats[#cats + 1] = top
            end
        end
    end
    table.sort(cats)
    return cats
end

--- Sort choices by the given mode using plugin stats.
---@param choices table
---@param sortMode string
---@param stats table  Stats snapshot for this open
---@return table  New sorted table
local function sortChoices(choices, sortMode, stats)
    local sorted = {}
    for i, c in ipairs(choices) do
        sorted[i] = c
    end

    if sortMode == "frequency" then
        table.sort(sorted, function(a, b)
            local sa = stats[a.text]
            local sb = stats[b.text]
            local ca = sa and sa.use_count or 0
            local cb = sb and sb.use_count or 0
            if ca ~= cb then return ca > cb end
            return a.text < b.text
        end)
    elseif sortMode == "recent" then
        table.sort(sorted, function(a, b)
            local sa = stats[a.text]
            local sb = stats[b.text]
            local la = sa and sa.last_used_at or 0
            local lb = sb and sb.last_used_at or 0
            if la ~= lb then return la > lb end
            return a.text < b.text
        end)
    elseif sortMode == "added" then
        table.sort(sorted, function(a, b)
            local sa = stats[a.text]
            local sb = stats[b.text]
            local aa = sa and sa.added_at or 0
            local ab = sb and sb.added_at or 0
            if aa ~= ab then return aa > ab end
            return a.text < b.text
        end)
    else
        -- "name" — alphabetical
        table.sort(sorted, function(a, b)
            return a.text < b.text
        end)
    end
    return sorted
end

--- Format subText with stats info for display.
---@param choice table
---@param stats table  All stats data
---@return string
local function formatSubText(choice, stats)
    local parts = {}
    parts[#parts + 1] = choice.subText or L("chooser_plugin")

    local s = stats[choice.text]
    if s then
        if s.use_count and s.use_count > 0 then
            parts[#parts + 1] = string.format(L("chooser_uses"), s.use_count)
        end
        if s.last_used_at and s.last_used_at > 0 then
            parts[#parts + 1] = L("chooser_last") .. os.date("%m/%d %H:%M", s.last_used_at)
        end
    end
    return table.concat(parts, "  |  ")
end

--- Build chooser-compatible choices from raw plugin list.
---@param allChoices table  Raw collected plugins
---@param catFilter string|nil  Category filter (nil = all)
---@param sortMode string  Sort mode
---@param stats table  Stats snapshot for this open
---@return table  Formatted choices for hs.chooser
local function buildChoices(allChoices, catFilter, sortMode, stats)
    -- Filter by category
    local filtered
    if catFilter then
        filtered = {}
        for _, c in ipairs(allChoices) do
            local topCat = topCategory(c.category)
            if topCat == catFilter then
                filtered[#filtered + 1] = c
            end
        end
    else
        filtered = allChoices
    end

    -- Sort
    local sorted = sortChoices(filtered, sortMode, stats)

    -- Format for hs.chooser with the same stats snapshot used by the sort.
    local result = {}
    for _, c in ipairs(sorted) do
        result[#result + 1] = {
            text    = c.text,
            subText = formatSubText(c, stats),
            pluginID = c.pluginID,
        }
    end
    return result
end

-- Keep one strong reference for all pages. Invalidate callbacks before
-- delete(), which may itself cause a cancellation callback.
local function replaceChooser(onChoice)
    chooserGeneration = chooserGeneration + 1
    local generation = chooserGeneration
    local previous = pluginChooser
    pluginChooser = nil
    if previous then previous:delete() end
    pluginChooser = hs.chooser.new(function(choice)
        if generation == chooserGeneration then onChoice(choice, generation) end
    end)
    return pluginChooser
end

--- Open the favorites manager chooser.
--- Displays all plugins with ★/☆ prefix; selecting one toggles its favorite state.
---@param allChoices table  Raw plugin list
local function openFavoritesChooser(allChoices)
    local function buildFavChoices()
        local favChoices = {}
        for _, c in ipairs(allChoices) do
            local isFav = pluginStats.isFavorite(c.text)
            favChoices[#favChoices + 1] = {
                text    = (isFav and "★ " or "☆ ") .. c.text,
                subText = isFav and L("chooser_favorited") or c.subText or L("chooser_plugin"),
                plugin  = c.text,
            }
        end
        table.sort(favChoices, function(a, b) return a.text < b.text end)
        return favChoices
    end

    local favChooser = replaceChooser(function(choice, generation)
        if choice == nil then
            openPluginChooser()
            return
        end
        local _, saveError = pluginStats.toggleFavorite(choice.plugin)
        if saveError then
            HSMakeAlert(programName, L("favorites_save_failed"), true, "warning")
        end
        -- Reopen with refreshed state
        hs.timer.doAfter(0.05, function()
            if generation ~= chooserGeneration or not pluginChooser then return end
            pluginChooser:choices(buildFavChoices())
            pluginChooser:show()
        end)
    end)
    favChooser:choices(buildFavChoices())
    favChooser:placeholderText(L("chooser_toggle_favorite"))
    favChooser:searchSubText(false)
    favChooser:rows(14)
    favChooser:width(55)
    favChooser:show()
end

--- Open the sort selection chooser.
local function openSortChooser()
    local sortOptions = {
        { text = L("chooser_name") .. " (A→Z)", subText = L("chooser_alpha"), mode = "name" },
        { text = L("chooser_frequency"), subText = L("chooser_frequent_first"), mode = "frequency" },
        { text = L("chooser_recent"), subText = L("chooser_recent_first"), mode = "recent" },
        { text = L("chooser_added"), subText = L("chooser_new_first"), mode = "added" },
    }

    local sortChooser = replaceChooser(function(choice)
        if choice == nil then
            -- User cancelled — reopen main chooser with current settings
            openPluginChooser()
            return
        end
        currentSort = choice.mode
        openPluginChooser()
    end)
    sortChooser:choices(sortOptions)
    sortChooser:placeholderText(L("chooser_sort_prompt"))
    sortChooser:rows(4)
    sortChooser:width(45)
    sortChooser:show()
end

--- Open the category filter chooser.
---@param allChoices table  Raw plugin list
local function openCategoryChooser(allChoices)
    local categories = extractCategories(allChoices)
    local catOptions = {
        { text = L("chooser_all"), subText = L("chooser_reset_category"), cat = nil },
    }
    for _, cat in ipairs(categories) do
        catOptions[#catOptions + 1] = { text = cat, subText = L("chooser_category"), cat = cat }
    end

    local catChooser = replaceChooser(function(choice)
        if choice == nil then
            openPluginChooser()
            return
        end
        currentCategory = choice.cat
        openPluginChooser()
    end)
    catChooser:choices(catOptions)
    catChooser:placeholderText(L("chooser_category_prompt"))
    catChooser:rows(math.min(#catOptions, 12))
    catChooser:width(45)
    catChooser:show()
end

--- Open a Spotlight-style plugin chooser.
--- Reads the global `menu` table built by buildPluginMenu().
--- Supports category filter and sort by usage stats.
function openPluginChooser()
    if menu == nil then
        hs.alert.show(L("chooser_not_loaded"))
        return
    end

    -- Collect all leaf (plugin) entries
    local allChoices = {}
    collectPlugins(menu, "", allChoices)

    if #allChoices == 0 then
        hs.alert.show(L("chooser_no_plugins"))
        return
    end

    replaceChooser(function(choice)
        if type(choice) ~= "table" then return end

        -- Handle special actions
        if choice.action == "sort" then
            openSortChooser()
            return
        elseif choice.action == "category" then
            openCategoryChooser(allChoices)
            return
        elseif choice.action == "favorites" then
            openFavoritesChooser(allChoices)
            return
        end

        -- loadPlugin() (rightclick.lua) now activates Live and polls for it to be
        -- frontmost before typing, so the chooser no longer needs to pre-activate
        -- or add fixed delays here — that duplicate work added ~150ms per
        -- selection and redundantly re-activated Live (#38).
        -- hs.chooser round-trips rows through NSObject. Functions cannot
        -- cross that bridge; keep actions in this opening's local snapshot.
        local entry = type(choice.pluginID) == "number" and allChoices[choice.pluginID]
        if entry then entry.fn() end
    end)

    -- Build action bar items at the top
    local statusParts = { L("chooser_sort_label") .. L("chooser_" .. currentSort) }
    if currentCategory then
        statusParts[#statusParts + 1] = L("chooser_category") .. ": " .. currentCategory
    end

    local favoriteNames = pluginStats.getFavorites()
    local favLabel = string.format(L("chooser_favorite_count"), #favoriteNames)

    local actionItems = {
        { text = L("chooser_sort"), subText = table.concat(statusParts, "  |  "), action = "sort" },
        { text = L("chooser_filter"), subText = currentCategory or L("chooser_all"), action = "category" },
        { text = L("chooser_favorites"), subText = favLabel, action = "favorites" },
    }

    -- Build favorite choices (shown above the main list)
    local stats = pluginStats.getAll()
    local favoriteChoices = {}
    local choicesByName = {}
    for _, choice in ipairs(allChoices) do
        if not choicesByName[choice.text] then choicesByName[choice.text] = choice end
    end
    for _, name in ipairs(favoriteNames) do
        local choice = choicesByName[name]
        if choice then
            favoriteChoices[#favoriteChoices + 1] = {
                text = "★ " .. choice.text, subText = formatSubText(choice, stats), pluginID = choice.pluginID,
            }
        end
    end

    -- Build main choices
    local mainChoices = buildChoices(allChoices, currentCategory, currentSort, stats)

    -- Combine: actions → favorites (if any) → all plugins
    local finalChoices = {}
    for _, a in ipairs(actionItems) do
        finalChoices[#finalChoices + 1] = a
    end
    if #favoriteChoices > 0 then
        for _, f in ipairs(favoriteChoices) do
            finalChoices[#finalChoices + 1] = f
        end
    end
    for _, c in ipairs(mainChoices) do
        finalChoices[#finalChoices + 1] = c
    end

    pluginChooser:choices(finalChoices)
    pluginChooser:placeholderText(L("chooser_search"))
    pluginChooser:searchSubText(true)
    pluginChooser:rows(14)
    pluginChooser:width(55)
    pluginChooser:show()
end
