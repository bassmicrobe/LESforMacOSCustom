-- SPDX-License-Identifier: MIT
package.path = package.path .. ";extensions/les/?.lua"

local function fixture(cache)
    local writes = {}
    local env = setmetatable({
        MenuConfigFile = "menuconfig.ini",
        ScriptUserResourcesPath = "/test",
        ShellCreateDirectory = function() return true end,
        strJoinPaths = function(a,b) return a.."/"..b end,
        GetDataPath = function(name) return "/test/"..name end,
        ioIsFilePresent = function() return false end,
        io = {open=function(path)
            if path == "/test/menuconfig.ini" then return nil, "denied", 13 end
            return {
                read = function() return "fixture" end,
                write = function() return nil, "disk full" end,
                flush = function() return true end, close = function() return true end,
            }
        end},
        hs = {
            fs = {symlinkAttributes = function(path)
                if path == "/test/menuconfig.ini" then return {mode = "file"} end
            end},
            json = {decode=function() return cache end, encode=function() return "{}" end},
        },
        os = setmetatable({
            rename = function(_,to) writes[to] = true;return true end,
            remove = function() return true end,
        },{__index=os}),
        tableToFile = function(path) writes[path] = true;return true end,
    }, {__index=_G})
    return assert(loadfile("extensions/les/vst/scanner.lua","t",env))(), writes
end

describe("scanner persistence",function()
    it("falls back to an empty cache when the timestamp or plugin map is malformed",function()
        for _, cache in ipairs({
            {plugins={},scanned_at="today"}, {plugins={},scanned_at=math.huge},
            {plugins={false},scanned_at=1}, {plugins={test={}},scanned_at=1},
        }) do
            local scanner = fixture(cache)
            assert.are.same({plugins={},scanned_at=0}, scanner.loadCache())
        end
    end)
    it("reads a valid cache",function()
        local cache = {plugins={test={category="Utility",format="AU"}},scanned_at=1}
        local scanner = fixture(cache)
        assert.are.same(cache,scanner.loadCache())
    end)
    it("never publishes a partial cache after a write error",function()
        local scanner, writes = fixture({})
        assert.is_false(scanner.saveCache({}))
        assert.are.same({},writes)
    end)
    it("does not overwrite an unreadable existing menu without a backup",function()
        local scanner, writes = fixture({})
        assert.is_false(scanner.saveGeneratedMenuconfig({test={category="Utility",format="AU"}},123))
        assert.are.same({},writes)
    end)
end)
