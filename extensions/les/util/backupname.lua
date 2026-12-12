-- SPDX-License-Identifier: MIT
-- Keep the existing numeric suffix format and ordering, including for
-- consecutive saves inside one second. Never replace an existing backup.
local MAX_CANDIDATES = 64
return function(seconds, makePath, fs)
    local start = math.floor(seconds)
    for offset = 0, MAX_CANDIDATES - 1 do
        local path, name = makePath(start + offset)
        if not fs or type(fs.symlinkAttributes) ~= "function" then return path, name end
        local ok, attrs, _, code = pcall(fs.symlinkAttributes, path)
        if not ok or (not attrs and code and code ~= 2) then return nil end
        if not attrs then return path, name end
    end
    return nil
end
