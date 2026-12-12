-- SPDX-License-Identifier: MIT
package.path = package.path .. ";extensions/les/?.lua"
local guard = require("util.fileguard")
local function fixture()
    local state = {locked = false, opens = 0, closes = 0}
    local fs = {
        symlinkAttributes = function() return state.attributes end,
        lock = function()
            if state.busy then return nil,"busy" end
            state.locked = true
            return true
        end,
    }
    local env = {hs={fs=fs}, print=function() end, io={open=function()
        state.opens = state.opens + 1
        return {close=function()
            state.closes = state.closes + 1
            state.locked = false
            return true
        end}
    end}}
    return env, state
end
describe("cooperative writer lock", function()
    it("rejects an overlapping change and keeps ownership until the operation finishes",function()
        local env, state = fixture()
        local calls = 0
        local function change() calls = calls+1 end
        local value, ignored, number = guard(env, "data", function()
            assert.is_true(state.locked)
            assert.is_false(guard(env, "data", change))
            assert.is_true(state.locked)
            return true, nil, 9
        end)
        assert.is_true(value)
        assert.is_nil(ignored)
        assert.are.equal(9,number)
        assert.are.equal(0,calls)
        assert.are.equal(1,state.closes)
        assert.is_false(state.locked)
    end)
    it("fails closed on a busy, linked or non-regular lock",function()
        local env,state = fixture()
        local calls = 0
        local function change() calls = calls+1 end
        state.busy = true
        assert.is_false(guard(env, "data", change))
        state.busy = false
        for _, attrs in ipairs({{mode="link"},{mode="file",nlink=2},{mode="directory"}}) do
            state.attributes = attrs
            assert.is_false(guard(env,"data",change))
        end
        assert.are.equal(0,calls)
        assert.are.equal(1,state.opens)
        assert.are.equal(1,state.closes)
    end)
    it("releases ownership even when staging throws",function()
        local env,state = fixture()
        assert.has_error(function() guard(env,"data",function() error("failed") end) end)
        assert.is_false(state.locked)
        assert.is_true(guard(env,"data",function() return true end))
    end)
end)
