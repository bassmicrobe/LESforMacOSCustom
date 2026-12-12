-- SPDX-License-Identifier: MIT
local function run(options)
    local base = "/test/音楽 🎧"
    local state = {files = {}, opened = false, alerts = {}, killed = false, typed = false}
    if options.existing then state.files[base .. "/als.als"] = "user copy" end
    local live = {kill = function() state.killed = true end}
    local env = setmetatable({
        L = function(key) return key end,
        programName = "LES", ScriptUserResourcesPath = base, BundleResourceAssetsPath = "/assets",
        getLiveHsAppObj = function() return live end,
        HSMakeQuery = function() return not options.cancel end,
        astBlockingQuery = function() return not options.cancel end,
        HSMakeAlert = function(_,message) table.insert(state.alerts, message) end,
        strJoinPaths = function(a,b) return a.."/"..b end,
        ShellCreateDirectory = function() return true end,
        ShellCopy = function(src,dst)
            if options.failed then return false end
            state.files[dst] = src
            return true
        end,
        hs = {
            fs = {symlinkAttributes = function(path)
                if path == base.."/als Lessons" then return {mode = "directory"} end
                if state.files[path] then return {mode = "file"} end
            end},
            dialog = {textPrompt = function() return "btn_ok", "als" end},
            eventtap = {keyStroke = function() state.typed = true end},
            timer = {waitUntil = function() end},
        },
        os = {execute = function(command) state.opened = command return true end},
        strQuote = function(path) return "'"..path.."'" end,
    }, {__index = _G})
    assert(loadfile("extensions/les/lifecycle/reload.lua", "t", env))()
    env.cheatmenu()
    return state,base
end

describe("bundled lesson", function()
    it("opens a complete project without quitting Live or sending keystrokes",function()
        local s,root = run({})
        assert.is_false(s.killed)
        assert.is_false(s.typed)
        assert.are.equal("/assets/als Lessons/LessonsEN.txt",s.files[root.."/als Lessons/LessonsEN.txt"])
        assert.are.equal("/assets/als.als",s.files[root.."/als.als"])
        assert.are.equal("/usr/bin/open '"..root.."/als.als'",s.opened)
    end)
    it("does not replace a previously edited project",function()
        local s,root = run({existing=true})
        assert.are.equal("user copy",s.files[root.."/als.als"])
        assert.is_truthy(s.opened)
    end)
    it("does not open an incomplete project or continue on cancellation",function()
        local s = run({failed=true})
        assert.are.same({"sample_open_failed"},s.alerts)
        assert.is_false(s.opened)
        local cancelled = run({cancel=true})
        assert.is_false(cancelled.opened)
        assert.same({},cancelled.files)
    end)
end)
