-- SPDX-License-Identifier: MIT
-- F_SETLK is nonblocking and process-scoped. Lock a stable sidecar, not the
-- data inode replaced by rename. Never unlink it: another process may already
-- hold it open. Closing the descriptor (including on process exit) releases it.
local active = {}

local function acquire(env, fs, path)
    local sidecar = path .. ".lock"
    if fs.symlinkAttributes then
        local attr = fs.symlinkAttributes(sidecar)
        if attr and (attr.mode ~= "file" or (attr.nlink or 1) ~= 1) then return nil end
    end
    return env.io.open(sidecar, "a")
end

return function(env, path, operation)
    local fs = env.hs and env.hs.fs
    if not fs or not fs.lock then return operation() end -- standalone Lua harness
    if active[path] then return false, "busy" end
    local file = acquire(env, fs, path)
    if not file then return false, "busy" end
    active[path] = true
    local result = table.pack(pcall(function()
        if not fs.lock(file, "w") then return false, "busy" end
        return operation()
    end))
    active[path] = nil
    if not file:close() then env.print("[file] failed to close lock file") end
    if not result[1] then error(result[2], 0) end
    return table.unpack(result, 2, result.n)
end
