-- SPDX-License-Identifier: MIT
-- The host creates and verifies a fresh Keychain item, never overwriting the
-- previous one. Only this item's opaque reference may be stored in the INI.
local credentials = {}

function credentials.validRef(ref)
    return type(ref) == "string" and #ref == 36
        and ref:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") ~= nil
end

function credentials.usable(key)
    return type(key) == "string" and #key > 0 and #key <= 1024
        and not key:find("[^!-~]") and key ~= "__CLEAR_OPENAIKEY__"
end

function credentials.values(settings)
    local slot = settings and settings.openaikeyref
    local ref = slot and slot.value or ""
    local old = settings and settings.openaikey
    local key = old and old.value
    return ref, credentials.usable(key) and key or nil
end

local function call(host, action, ref, secret, done)
    local responded = false
    local function reply(ok, value)
        if responded then return end
        responded = true
        done(ok == true, ok == true and value or nil)
    end
    if not host or type(host._lesOpenAIKey) ~= "function" then return reply(false) end
    local ok = pcall(host._lesOpenAIKey, action, ref, secret, reply)
    if not ok then
        if responded then error("Credential completion failed", 0) end
        reply(false)
    end
end

function credentials.resolve(host, settings, done)
    local ref, legacy = credentials.values(settings)
    if ref == "" then return done(legacy) end
    if not credentials.validRef(ref) then return done(nil) end
    call(host, "read", ref, nil, function(ok, key)
        done(ok and credentials.usable(key) and key or nil)
    end)
end

-- Commit uses the same settings revision captured when the form was opened.
-- A failed comparison/close discards only the newly staged item. Never hold
-- the settings lock while Keychain access waits on a user decision.
function credentials.save(host, oldRef, legacy, patch, migrate, commit, done)
    local key = patch.openaikey
    local remove = key == "未設定"
    if key == nil and migrate then key = legacy end
    if key == nil and not migrate then
        return done(commit(patch))
    end
    if not remove and not credentials.usable(key) then return done(false, "credential_failed") end

    local function finish(newRef)
        local safe = {openaikey="未設定", openaikeyref=newRef}
        for k, v in pairs(patch) do
            if k ~= "openaikey" and k ~= "openaikeyref" then safe[k] = v end
        end
        local saved, result = commit(safe)
        local cleanup = saved and oldRef or newRef
        if not credentials.validRef(cleanup) then return done(saved, result) end
        call(host, "delete", cleanup, nil, function(deleted)
            done(saved, result, not deleted)
        end)
    end

    if remove then return finish("") end
    call(host, "add", nil, key, function(ok, ref)
        if not ok or not credentials.validRef(ref) or ref == oldRef then
            return done(false, "credential_failed")
        end
        finish(ref)
    end)
end

return credentials
