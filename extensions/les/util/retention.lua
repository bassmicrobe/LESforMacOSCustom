-- SPDX-License-Identifier: MIT
-- No destructive pruning. Stop writing after all debug slots are occupied.
local guard = require("util.fileguard")
local retention = {}
local MAX_BYTES, MAX_ARCHIVES = 1024 * 1024, 2
local KEEP_RECENT, KEEP_SECONDS = 10, 30 * 24 * 60 * 60
local warned = false

local function rotate(env, path)
    local fs = env.hs.fs
    if not env.SetSecureFileMode(path) then return false end
    for slot = 1, MAX_ARCHIVES do
        local target = path .. "." .. slot
        if not fs.symlinkAttributes(target) then
            return env.os.rename(path, target) == true
        end
    end
    return false
end

local function append(env, path, line)
    local attr = env.hs.fs.symlinkAttributes(path)
    if attr and (attr.mode ~= "file" or attr.nlink ~= 1) then return false end
    if attr and attr.size + #line > MAX_BYTES and not rotate(env, path) then return false end
    local f = env.io.open(path, "a")
    if not f then return false end
    local written = env.SetSecureFileMode(path) and f:write(line)
    return f:close() and written ~= nil and written ~= false
end

function retention.debug(env, source, message)
    if env._G.enabledebug ~= 1 then return false end
    if not (env.hs.fs and env.hs.fs.symlinkAttributes and env.SetSecureFileMode) then return false end
    local path = env.ScriptUserPath .. "/debug.log"
    local line = env.os.date("[%H:%M:%S]") .. "[" .. source .. "] " .. tostring(message):gsub("%c", " ") .. "\n"
    local ok = #line <= MAX_BYTES and guard(env, path, function() return append(env, path, line) end)
    if not ok and not warned then
        env.print("[LES] Debug log paused. Check permissions and archive debug.log, .1 or .2 manually.")
    end
    warned = not ok
    return ok
end

function retention.reviewCount(env, now)
    local fs = env.hs.fs
    if not (env.ScriptUserPath and fs and fs.dir and fs.symlinkAttributes) then return 0 end
    local timestamps = {}
    for name in fs.dir(env.ScriptUserPath) do
        local timestamp = tonumber(name:match("^menuconfig_(%d+)%.ini$"))
        if timestamp and timestamp <= now then
            local attr = fs.symlinkAttributes(env.ScriptUserPath .. "/" .. name)
            if attr and attr.mode == "file" and attr.nlink == 1 then timestamps[#timestamps + 1] = timestamp end
        end
    end
    table.sort(timestamps)
    local count = 0
    for index = 1, #timestamps - KEEP_RECENT do
        if timestamps[index] < now - KEEP_SECONDS then count = count + 1 end
    end
    return count
end

return retention
