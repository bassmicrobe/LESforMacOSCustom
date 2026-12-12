-- SPDX-License-Identifier: MIT
package.path = package.path .. ";extensions/les/?.lua"

local function harness()
    local choosers = {}
    local reads, loaded = 0, 0
    local alerts = {}
    local stats = {
        getAll = function() reads = reads + 1 return {} end,
        getFavorites = function() return {"Synth"} end,
        isFavorite = function() return false end,
        toggleFavorite = function() return false, "write failed" end,
    }
    local env = setmetatable({
        menu = {{title = "音源 › 鍵盤", menu = {{title = "Synth", fn = function() loaded = loaded + 1 end}}}},
        hs = {
            timer = {doAfter = function(_, callback) callback() end},
            chooser = {new = function(callback)
                local chooser = {callback = callback}
                function chooser:choices(value) self.items = value return self end
                function chooser:delete() self.deleted=true;return self end
                function chooser:placeholderText() return self end
                function chooser:searchSubText() return self end
                function chooser:rows() return self end
                function chooser:width() return self end
                function chooser:show() self.shows=(self.shows or 0)+1;return self end
                choosers[#choosers + 1] = chooser
                return chooser
            end},
        },
        L = function(key) return key end,
        HSMakeAlert = function(_, message) alerts[#alerts + 1] = message end,
        require = function(name)
            if name == "tracking.pluginstats" then return stats end
            return require(name)
        end,
    }, {__index = _G})
    assert(loadfile("extensions/les/menus/chooser.lua", "t", env))()
    return {env = env, choosers = choosers, alerts = alerts,
        reads = function() return reads end, loaded = function() return loaded end}
end

describe("plugin chooser", function()
    it("does not reopen the old favorites panel or commit a stale filter after another search", function()
        local state = harness()
        local delayed
        state.env.hs.timer.doAfter=function(_,fn) delayed=fn end
        state.env.openPluginChooser()
        state.choosers[1].callback(state.choosers[1].items[3])
        local favorites = state.choosers[2]
        favorites.callback(favorites.items[1])
        state.env.openPluginChooser()
        delayed()
        assert.is_true(favorites.deleted)
        assert.are.equal(1,favorites.shows)
        local current = state.choosers[3]
        current.callback(current.items[2])
        local categories = state.choosers[4]
        state.env.openPluginChooser()
        categories.callback(categories.items[2])
        assert.are.equal(5,#state.choosers)
    end)

    it("uses only plain chooser data and resolves favorites, sorted results and duplicate names by row", function()
        local state = harness()
        local selected = {}
        local function leaf(name, query)
            return {title=name,fn=function() selected[#selected+1]=query end}
        end
        state.env.menu = {
            {title="VST3",menu={leaf("Synth","Synth vst3"),leaf("Alpha","Alpha")}},
            {title="AU",menu={leaf("Synth","Synth au")}},
        }
        state.env.openPluginChooser()
        local chooser = state.choosers[1]
        for _, row in ipairs(chooser.items) do
            for _, value in pairs(row) do
                assert.is_truthy(({number=true,string=true,boolean=true})[type(value)])
            end
        end
        chooser.callback(chooser.items[4])
        chooser.callback(chooser.items[5])
        for _, row in ipairs(chooser.items) do
            if row.subText=="AU" then chooser.callback(row) end
        end
        assert.same({"Synth vst3","Alpha","Synth au"}, selected)
    end)

    it("ignores callbacks from retired choosers and never executes a function from returned data", function()
        local state = harness()
        state.env.openPluginChooser()
        local old = state.choosers[1]
        state.env.openPluginChooser()
        old.callback(old.items[4])
        local current = state.choosers[2]
        current.callback({fn=function() error("unexpected callback") end})
        current.callback(nil)
        assert.are.equal(0,state.loaded())
        current.callback(current.items[5])
        assert.are.equal(1,state.loaded())
    end)

    it("uses English for search actions, category and sort dialogs in English mode",function()
        local state = harness()
        local locale = require("util.locale")
        state.env.L = function(key) return locale.translate(key,"en") end
        state.env.openPluginChooser()
        local chooser = state.choosers[1]
        assert.matches("Sort",chooser.items[1].text,1,true)
        assert.matches("Favorites",chooser.items[3].text,1,true)
        chooser.callback(chooser.items[1])
        assert.matches("Name",state.choosers[2].items[1].text,1,true)
        state.choosers[2].callback(nil)
        local reopened = state.choosers[3]
        reopened.callback(reopened.items[2])
        assert.matches("Show All",state.choosers[4].items[1].text,1,true)
    end)

    it("reports favorite save failures and keeps the persisted favorite state", function()
        local state = harness()
        state.env.openPluginChooser()
        state.choosers[1].callback(state.choosers[1].items[3])
        local favorites = state.choosers[2]
        favorites.callback(favorites.items[1])
        assert.same({"favorites_save_failed"}, state.alerts)
        assert.are.equal("☆ Synth", favorites.items[1].text)
    end)

    it("keeps Japanese category names intact and filters the matching plugins", function()
        local state = harness()
        state.env.openPluginChooser()
        local chooser = state.choosers[1]
        chooser.callback(chooser.items[2])
        local categories = state.choosers[2]
        assert.are.equal("音源", categories.items[2].text)
        categories.callback(categories.items[2])
        local filtered = state.choosers[3]
        assert.are.equal("Synth", filtered.items[#filtered.items].text)
        filtered.callback(filtered.items[#filtered.items])
        assert.are.equal(1, state.loaded())
    end)

    it("uses one stats snapshot for sorting, favorites and subtitles per open", function()
        local state = harness()
        state.env.openPluginChooser()
        assert.are.equal(1, state.reads())
        assert.are.equal("★ Synth", state.choosers[1].items[4].text)
    end)
end)
