-- SPDX-License-Identifier: MIT
-- Stage each complete output beside the destination, so rename is on one volume.
-- The environment belongs to the caller (including I/O and mode policy).
local function regularFileOrMissing(fs, path)
    if not fs or type(fs.symlinkAttributes) ~= "function" then return true end
    local ok, attrs = pcall(fs.symlinkAttributes, path)
    return ok and (not attrs or (attrs.mode == "file" and (attrs.nlink or 1) == 1))
end

local function write(path, contents, env, secure)
    local fs = env.hs and env.hs.fs
    local host = env.hs and env.hs.host
    local suffix = host and host.uuid and ("." .. host.uuid()) or ""
    local temp = path .. suffix .. ".tmp"
    if not regularFileOrMissing(fs, path) or not regularFileOrMissing(fs, temp) then
        env.print("[file] refusing to replace a linked or non-regular file")
        return false
    end
    local file = env.io.open(temp, "w")
    if not file then
        env.print("[file] cannot open temporary file")
        return false
    end
    local function discard(stage)
        if not env.os.remove(temp) then env.print("[file] cannot remove incomplete temporary file") end
        env.print("[file] " .. stage .. " failed; keeping original")
        return false
    end
    local function stage()
        if secure and secure(temp) ~= true then return "permissions" end
        if type(contents) == "function" then
            if not contents(file) then return "write" end
        elseif not file:write(contents) then
            return "write"
        end
        if not file:flush() then return "flush" end
    end
    local ok, failure = pcall(stage)
    local closed = file:close()
    if not ok then return discard("staging") end
    if failure then return discard(failure) end
    if not closed then return discard("close") end
    if not env.os.rename(temp, path) then return discard("rename") end
    return true
end

return write
