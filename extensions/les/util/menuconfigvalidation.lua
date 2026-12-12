-- SPDX-License-Identifier: MIT
-- Validate the bridge payload before serializing the line-based menu format.

local M = {}

local function isArray(value)
    if type(value) ~= "table" then return false end
    local count = 0
    for key in pairs(value) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then return false end
        count = count + 1
    end
    return count == #value
end

local function isLine(value)
    return type(value) == "string" and utf8.len(value) ~= nil and value:match("%S") ~= nil
        and value:find("[%z\1-\31\127]") == nil
end

function M.isPluginName(name)
    return isLine(name) and not name:find('^%s*[/;"]') and not name:match("^%s*End%s*;")
        and not name:match("^%s*End%s*$") and not name:match("^%s*%.%.%s*$")
        and not name:match("^%s*%-%-") and not name:match("^%s*—%s*$")
        and not name:lower():match("^%s*readme%s*$")
end

function M.isCategoryName(name)
    return isLine(name) and not name:match("^%s*/") and not name:match("^%s*nocategory%s*$")
end

local function pluginsFrom(value, layout, seen)
    if not isArray(value) then return nil end
    local result = {}
    for _, plugin in ipairs(value) do
        if type(plugin) ~= "table" or not M.isPluginName(plugin.name) or not isLine(plugin.query) then return nil end
        local name = plugin.name:match("^%s*(.-)%s*$")
        local row = layout and plugin.row or nil
        if row then
            if not layout.owners[row] or seen[row] then return nil end
            seen[row] = true
        end
        result[#result + 1] = {name = name, query = plugin.query, row = row}
    end
    return result
end

---@param data any
---@param comments table
---@param layout table|nil Original template, never supplied by the WebView.
---@return table|nil
function M.normalize(data, comments, layout, flatten)
    if type(data) ~= "table" or not isArray(data.categories) then return nil end
    local seenRows = {}
    local uncategorized = pluginsFrom(data.nocategory, layout, seenRows)
    if not uncategorized then return nil end
    local categories, names, seen, stack = {}, {}, {}, {[0] = 0}
    local previousDepth = 0
    for _, category in ipairs(data.categories) do
        if type(category) ~= "table" or not M.isCategoryName(category.name) then return nil end
        local name = category.name:match("^%s*(.-)%s*$")
        -- Parentage is immutable; only reorder within a sibling group.
        local id = layout and category.id or nil
        local original = id and layout.byID[id]
        if id and (not original or seen[id]) then return nil end
        local parent, depth = 0, 1
        if original then
            parent, depth = original.parent, original.depth
            if depth > previousDepth + 1 or stack[depth - 1] ~= parent then return nil end
            seen[id] = true
        end
        previousDepth, stack[depth] = depth, id
        local group = flatten and 0 or parent
        names[group] = names[group] or {}
        if names[group][name] then return nil end
        local plugins = pluginsFrom(category.plugins, layout, seenRows)
        if not plugins then return nil end
        categories[#categories + 1] = {name = name, plugins = plugins, id = id, parent = layout and parent}
        names[group][name] = true
    end
    if layout then
        for id in ipairs(layout.byID) do if not seen[id] then return nil end end
        for id in ipairs(layout.owners) do if not seenRows[id] then return nil end end
    end
    return {comments = comments, categories = categories, nocategory = uncategorized}
end

return M
