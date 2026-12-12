-- SPDX-License-Identifier: MIT
-- Preserve the entire original input before a repair could discard records.
-- Called only inside a writer's lock. The sidecar is never reused or pruned.
local writeAtomic = require("util.atomicfile")
local guard = require("util.fileguard")
local recovery = {}

function recovery.preserve(env, path, original)
    if not original then return true end
    local fs = env.hs and env.hs.fs
    if not fs or not fs.symlinkAttributes or not env.SetSecureFileMode then return false end
    local dest = path .. ".quarantine"
    if fs.symlinkAttributes(dest) then
        if not (env.hs.host and env.hs.host.uuid) then return false end
        dest = dest .. "." .. env.hs.host.uuid()
        if fs.symlinkAttributes(dest) then return false end
    end
    return writeAtomic(dest, original, env, env.SetSecureFileMode)
end

function recovery.edit(env, pathFor, dir, project, operation, ...)
    if not (env.hs.fs and env.hs.fs.lock) then return operation(project, ...) end
    if env.ShellCreateDirectory(dir()) == false then return false, "storage unavailable" end
    local args = table.pack(...)
    return guard(env, pathFor(project), function()
        return operation(project, table.unpack(args, 1, args.n))
    end)
end

return recovery
