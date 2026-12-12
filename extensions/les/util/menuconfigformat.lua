-- SPDX-License-Identifier: MIT
-- One grammar for the editor, runtime and incremental scanner. Never expose
-- the template (comments, separators, slots and ancestry) to the WebView.
local M = {}
local MAX_DEPTH = 64

local function trim(line)
    if line:match("^%s") or line:match("%s$") then return line:match("^%s*(.-)%s*$") end
    return line
end

local function parseLines(nextLine, state, index, names)
    local categories, comments, root = {}, {}, {plugins = {}, slots = {}, children = {}, id = 0, depth = 0}
    local current, pendingName, hasReadme, structured = root, nil, false, false
    local owners = {}
    local function slot(kind, value)
        current.slots[#current.slots + 1] = {kind = kind, value = value}
    end
    local function folder(name, depth)
        if depth > MAX_DEPTH or depth > current.depth + 1 or name == "" then return nil end
        while current.depth >= depth do current = categories[current.parent] or root end
        -- Incremental scans append a header. Merge it only under the same parent.
        local child = current.children[name]
        if not child then
            child = {name = name, plugins = {}, id = #categories + 1, parent = current.id,
                     slots = {}, children = {}, depth = depth}
            categories[child.id] = child
            current.children[name] = child
            slot("folder", child)
        end
        return child
    end

    for _, line in nextLine, state, index do
        local t = trim(line)
        local first = t:byte(1)
        if not first then
            goto continue
        elseif first == string.byte(";") then
            if not names then comments[#comments + 1] = t; slot("comment", t) end
        elseif t == "End" or t:match("^End%s*;") then
            if pendingName then return nil end
        elseif t == "--" or t == "—" then
            if pendingName then return nil end
            structured = true
            if not names then slot("separator", t) end
        elseif #t == 6 and t:lower() == "readme" then
            if pendingName then return nil end
            hasReadme = true
        elseif t == ".." then
            if pendingName then return nil end
            structured = true
            current = categories[current.parent] or root
        elseif first == string.byte("/") then
            if pendingName then return nil end
            if t == "/nocategory" then
                current = root
            elseif not names then
                local prefix, label = t:match("^(/+)(.*)$")
                structured = structured or #prefix > 1
                current = folder(trim(label), #prefix)
                if not current then return nil end
            end
        elseif pendingName then
            if names then
                names[pendingName:lower()] = true
            else
                -- Strip only a complete outer pair. Keep search modifiers and
                -- retain the original spelling for the live runtime.
                local query = t:gsub('^"(.*)"$', '%1')
                local row = #owners + 1
                owners[row] = current.id
                current.plugins[#current.plugins + 1] = {name = pendingName, query = query, row = row}
                slot("row", {query = t, row = row})
            end
            pendingName = nil
        else
            if t:sub(1, 1) == '"' then return nil end
            pendingName = t
        end
        ::continue::
    end
    if pendingName then return nil end
    if names then return names end
    -- Return preorder even when a later scan extended a previous branch.
    local flat = {}
    local function visit(parent)
        for _, item in ipairs(parent.slots) do
            if item.kind == "folder" then
                flat[#flat + 1] = item.value
                visit(item.value)
            end
        end
    end
    visit(root)
    return {hasReadme = hasReadme, comments = comments, categories = flat, nocategory = root.plugins,
            layout = {root = root, byID = categories, owners = owners}, structured = structured}
end

function M.parse(text)
    local lines = (text .. "\n"):gmatch("()([^\n]*)\n")
    return parseLines(lines)
end

-- Scans already have the lines and only need display names.
function M.names(lines)
    local nextLine, state, index = ipairs(lines)
    return parseLines(nextLine, state, index, {})
end

-- Replay the trusted layout, filling each row and folder slot in edited order.
-- New plugins follow the final row of their category. New root folders are
-- placed before a trailing root divider or Readme.
function M.walk(data, layout, emit)
    local children = {[0] = {}}
    for _, cat in ipairs(data.categories) do
        local parent = layout and cat.parent or 0
        local group = children[parent]
        group[#group + 1] = cat
        if cat.id then children[cat.id] = {} end
    end

    local function visit(cat, original, depth)
        local plugins = cat and cat.plugins or data.nocategory
        local folders = children[cat and cat.id or 0]
        if cat and not cat.id then folders = {} end
        local row, folder = 1, 0
        local retained = {}
        for _, plugin in ipairs(plugins) do
            if original and plugin.row and layout.owners[plugin.row] == original.id then
                retained[plugin.row] = true
            end
        end
        local function nextRow(raw)
            emit("row", plugins[row], depth, raw)
            row = row + 1
        end
        local function nextFolder()
            folder = folder + 1
            local child = folders[folder]
            emit("open", child, depth + 1)
            visit(child, layout and layout.byID[child.id], depth + 1)
            emit("close", child, depth + 1)
        end
        local remaining = original and #original.plugins or 0
        local remainingFolders = 0
        if original then
            for _, item in ipairs(original.slots) do
                if item.kind == "folder" then remainingFolders = remainingFolders + 1 end
            end
            for _, item in ipairs(original.slots) do
                if item.kind == "folder" then
                    nextFolder()
                    remainingFolders = remainingFolders - 1
                    if remainingFolders == 0 then
                        while folder < #folders do nextFolder() end
                    end
                elseif item.kind == "row" then
                    -- A removed row leaves a gap; don't pull unrelated items
                    -- across separators or subfolders. Insert new rows in the
                    -- edited order around the remaining slots.
                    if retained[item.value.row] then
                        while plugins[row] and not retained[plugins[row].row] do nextRow() end
                        nextRow(item.value.query)
                    end
                    remaining = remaining - 1
                    if remaining == 0 then
                        while row <= #plugins do nextRow() end
                    end
                else
                    emit(item.kind, item.value, depth)
                end
            end
        end
        while folder < #folders do nextFolder() end
        while row <= #plugins do nextRow() end
    end
    visit(nil, layout and layout.root, 0)
end

function M.serialize(data, hasReadme, layout)
    local lines = {}
    local function add(value) lines[#lines + 1] = value end
    if not layout then
        for _, comment in ipairs(data.comments or {}) do add(comment) end
        add("")
    end
    local atRoot = false
    M.walk(data, layout, function(kind, value, depth)
        if kind == "open" then
            add(string.rep("/", depth) .. value.name)
            atRoot = false
        elseif kind == "close" then
            if depth > 1 then add("..") end
        elseif kind == "comment" then
            add(value)
        else
            if depth == 0 and not atRoot then add("/nocategory"); atRoot = true end
            if kind == "separator" then
                add(value)
            else
                add(value.name)
                add('"' .. value.query .. '"')
                add("")
            end
        end
    end)
    if hasReadme then add("Readme") end
    add("End")
    return table.concat(lines, "\n")
end

return M
