-- SPDX-License-Identifier: MIT
-- Keep the UI title and the private, per-set storage identity separate.
-- Never store or send the AX document URL, or use it as a filesystem path.
local guard = require("util.fileguard")
local writeAtomic = require("util.atomicfile")
local identity = {}

local function documentID(hs, window)
    local element = hs.axuielement.windowElement(window)
    local value = element and element:attributeValue("AXDocument")
    if type(value) ~= "string" then return nil end
    if value:sub(1, 7) == "file://" then
        local path = value:match("^file://(/.*)$") or value:match("^file://localhost(/.*)$")
        if not path or path:find("[?#]") or path:gsub("%%%x%x", ""):find("%%") then return nil end
        value = path:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
    end
    if value:sub(1, 1) ~= "/" or value:find("//", 1, true) or value:find("/%.%./")
        or value:find("/%./") or value:find("%c") or not utf8.len(value)
        or not value:lower():match("/[^/]+%.als$") then return nil end
    local digest = hs.hash.SHA256("les-document:" .. value)
    if type(digest) == "string" and #digest == 64 and digest:match("^%x+$") then
        return "set_" .. digest:lower()
    end
end

local function hasLegacy(env, key, name)
    local sanitized = name:gsub("[%p%c%s]", "_")
    for _, kind in ipairs({"time", "notes", "tracknotes"}) do
        local prefix = env.ScriptUserResourcesPath .. "/" .. kind .. "/"
        local suffix = kind == "time" and "_time.txt" or ".json"
        for _, candidate in ipairs({key, sanitized}) do
            if env.hs.fs.symlinkAttributes(prefix .. candidate .. suffix, "mode") == "file" then return true end
        end
    end
    return false
end

local function validId(id)
    return type(id) == "string" and #id == 68 and id:match("^set_[a-f0-9]+$") ~= nil
end

-- nil = missing; false = unreadable or invalid. Never reinterpret corrupt
-- content as a missing file or as a decision to start an empty project.
local function readMapping(env, path)
    local attr = env.hs.fs.symlinkAttributes(path)
    if attr and (attr.mode ~= "file" or attr.nlink ~= 1) then return false end
    local f, _, code = env.io.open(path, "r")
    if not f and code == 2 then return nil end
    if not f then return false end
    local content = f:read(69)
    if not f:close() or not validId(content) then return false end
    return content
end

-- Map a legacy title to at most one document, and never implicitly share
-- that title's time or notes with another same-named set.
local function chooseLegacy(env, name, id, key)
    if not (env.hs.fs and env.hs.fs.symlinkAttributes) or not hasLegacy(env, key, name) then return false end
    local dir = env.ScriptUserResourcesPath .. "/set-mappings/"
    local path = dir .. key .. ".origin"
    local decision = readMapping(env, path)
    if decision ~= nil then return decision == id, decision == false end
    local skip = dir .. id .. ".separate"
    local separate = readMapping(env, skip)
    if separate ~= nil then return false, separate ~= id end
    local english = env.L("locale_code") == "en"
    local title = english and "Link existing project data?" or "以前のプロジェクトデータを引き継ぎますか？"
    local prompt = english and "Use the older time and notes for “%s” in this Live Set? The originals will be kept."
        or "「%s」の旧データ（時間・メモ）をこの Live セットで使用しますか？ 元のファイルは残ります。"
    local yes = english and "Link" or "引き継ぐ"
    local no = english and "Keep Separate" or "分けて保存"
    local response = env.hs.dialog.blockAlert(title, string.format(prompt, name), no, yes)
    if response ~= yes and response ~= no then return false, true end
    if not env.ShellCreateDirectory(dir:sub(1, -2)) then return false, true end
    local saved = guard(env, path, function()
        local current = readMapping(env, path)
        if current ~= nil then return current == id and response == yes end
        if readMapping(env, skip) ~= nil then return false end
        return writeAtomic(response == yes and path or skip, id, env, env.SetSecureFileMode)
    end)
    if not saved then
        env.print("[LES] Cannot save project link. Originals kept.")
        env.hs.alert.show(env.L("timer_write_failed"))
    end
    return saved and response == yes, not saved
end

function identity.resolve(env, window, name, storageKey)
    if not name or name == "unsaved_project" or not env.hs.axuielement then return name end
    local ok, id = pcall(documentID, env.hs, window)
    if not ok or not id then return name end
    local previous = rawget(env._G, "_lesDocument")
    if previous and not previous.blocked and previous.id == id and previous.name == name then return previous end
    local inherit, blocked = chooseLegacy(env, name, id, storageKey.forProject(name))
    return {name = name, id = id, inherit = inherit, blocked = blocked}
end

function identity.current(env)
    local name = env._G.trackname or "unsaved_project"
    local current = rawget(env._G, "_lesDocument")
    if current and current.name == name then return current end
    return name
end

function identity.name(project)
    return type(project) == "table" and project.name or project
end

function identity.key(project, storageKey)
    if type(project) == "table" then
        if not validId(project.id) then error("invalid project storage identifier", 2) end
        return project.id
    end
    return storageKey.forProject(project)
end

-- Resolve only on ENOENT. Never hide an unreadable document behind a
-- fallback, and always write to the new, document-specific file.
function identity.open(env, project, pathFor, legacyPathFor)
    if type(project) == "table" and project.blocked then return nil, "project mapping unavailable" end
    local function open(path)
        local fs = env.hs.fs
        local attr = fs and fs.symlinkAttributes and fs.symlinkAttributes(path)
        if attr and (attr.mode ~= "file" or (attr.nlink or 1) ~= 1) then
            return nil, "linked or non-regular project file"
        end
        local file, _, code = env.io.open(path, "r")
        if not file and code ~= 2 then return nil, "unreadable project file" end
        return file, nil, path
    end
    if type(project) == "table" then
        local file, err, path = open(pathFor(project))
        if file or err or not project.inherit then return file, err, path end
    end
    local name = identity.name(project)
    local file, err, path = open(pathFor(name))
    if file or err then return file, err, path end
    return open(legacyPathFor(name))
end

return identity
