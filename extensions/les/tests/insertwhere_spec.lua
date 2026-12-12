-- SPDX-License-Identifier: MIT
local function install(options)
    local state = {alerts={},saved=options.previous}
    local env = setmetatable({
        programName = "Test", BundleResourceAssetsPath = "/app/assets",
        L = function(key) return key end,
        strJoinPaths = function(a,b) return a.."/"..b end,
        HSMakeQuery = function(_,question) return question == "insertwhere_query" or options.overwrite end,
        HSMakeAlert = function(_,message) state.alerts[#state.alerts+1] = message end,
        hs = {
            dialog = {chooseFileOrFolder=function()
                if not options.cancel then return {["1"]="/test/音楽 🎧"} end
            end},
            fs = {symlinkAttributes=function(path)
                if path == "/test/音楽 🎧/InsertWhere.amxd" and state.saved then return {mode="file"} end
            end},
        },
        ShellCopy = function(src,dst)
            state.destination=dst
            if src ~= "/app/assets/InsertWhere.amxd" or dst ~= "/test/音楽 🎧/InsertWhere.amxd" or options.fail then
                return false
            end
            state.saved = "new"
            return true
        end,
    },{__index=_G})
    assert(loadfile("extensions/les/lifecycle/reload.lua","t",env))()
    env.InstallInsertWhere()
    return state
end

describe("InsertWhere installation",function()
    it("writes to a file under the selected directory before reporting success",function()
        local state=install({})
        assert.are.equal("new", state.saved)
        assert.are.equal("insertwhere_success",state.alerts[2])
    end)
    it("preserves the previous copy and reports an error for a failed replacement",function()
        local state=install({fail=true,previous="old",overwrite=true})
        assert.are.equal("old",state.saved)
        assert.are.equal("insertwhere_failed",state.alerts[2])
    end)
    it("does nothing after cancelling the panel or refusing replacement",function()
        for _,options in ipairs({{cancel=true},{previous="old",overwrite=false}}) do
            local state=install(options)
            assert.is_nil(state.destination)
            assert.are.equal(options.previous,state.saved)
            assert.are.equal(1,#state.alerts)
        end
    end)
end)
