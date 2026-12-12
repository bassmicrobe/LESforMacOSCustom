-- SPDX-License-Identifier: MIT
package.path = package.path .. ";extensions/les/?.lua"

local function harness(first)
    local dir = "/test/resources/time/"
    local state = {
        now = 1000, title = "Live [A]", writes = {}, alerts = {}, responses = {},
        files = {[dir .. "key_A_time.txt"] = first}, initialHours = {}, oldCallback = 0,
    }
    local function noop() end
    local window = {title=function() return state.title end}
    state.window = window
    local app = {mainWindow=function() return window end,activate=noop}
    local env = setmetatable({
        hs = {
            window = {filter = {windowTitleChanged="title",windowFocused="focus",new=function()
                return {subscribe=function(_,event,fn) if event=="focus" then state.onFocus=fn end end}
            end}},
            timer = {new=function()return {stop=noop,start=noop}end,secondsSinceEpoch=function()return state.now end},
            shutdownCallback = function() state.oldCallback = state.oldCallback + 1 end,
            alert = {show=function(message) state.alerts[#state.alerts+1] = message end},
            dialog = {blockAlert=function(...)
                state.alerts[#state.alerts+1] = {...}
                return table.remove(state.responses,1)
            end},
            axuielement={windowElement=function(win)
                assert.are.equal(window,win)
                return {attributeValue=function(_,attribute)
                    assert.are.equal("AXDocument",attribute)
                    return state.document
                end}
            end},
            hash={SHA256=function(value)
                local total=0
                for i=1,#value do total=(total*31+value:byte(i))%0xFFFFFFFF end
                return string.format("%064x",total)
            end},
        },
        io = {open=function(path)
            local value = state.files[path]
            if value == false then return nil,"unreadable",13 end
            if not value then return nil,"missing",2 end
            return {read=function() return value end, close=function()return true end}
        end},
        L = function(key) return key end, print = noop, getLiveHsAppObj = function() return app end,
        GetDataPath = function(path)return "/test/" .. path end, ScriptUserResourcesPath = "/test/resources",
        strJoinPaths = function(a,b)return a.."/"..b end, ShellCreateDirectory = function()return true end,
        ShellOverwriteFile = function(value,path)
            if state.denyWrite then return false end
            state.files[path] = tostring(value)
            state.writes[#state.writes+1] = path
            return true
        end,
        buildMenuBar = noop, isLiveFocused = function()return false end,
        StrictTimeModifier = "strict.txt", vstshortcuts = 0,
    },{__index=_G})
    env._G = env
    env.require = function(name)
        if name == "util.storagekey" then return {forProject=function(p) return "key_"..p end} end
        if name == "util.fileguard" or name == "tracking.projectidentity" then return require(name) end
        return {checkExport=noop, checkHourly=noop, onProjectChange=function(project)
            if project then state.initialHours[project] = env["timer_"..project] end
        end}
    end
    assert(loadfile("extensions/les/tracking/timer.lua","t",env))()
    env.coolfunc()
    return env,state,dir
end

describe("timer durable state",function()
    it("tracks two same-title saved sets separately and resumes the first after a late save",function()
        local env,state = harness(nil)
        state.title="Live [Set]"
        state.document="file:///Users/Test/One%20Folder/Set.als"
        env.coolfunc()
        env.timerfunc()
        assert.are.equal(1,env.timer_Set)
        env.timerfunc()
        state.denyWrite = true
        state.document="/Users/Test/Other/Set.als"
        state.onFocus()
        assert.are.equal(0,env.timer_Set)
        state.denyWrite = false
        env.timerfunc()
        state.document="/Users/Test/One Folder/Set.als"
        env.coolfunc()
        assert.are.equal(2,env.timer_Set)
        env.hs.shutdownCallback()
        assert.are.equal("Set",env.trackname)
        for _,path in ipairs(state.writes) do
            assert.is_nil(path:find("One Folder",1,true))
        end
    end)
    it("does not overwrite another writer's elapsed time or reset a changed duration",function()
        local env,state,dir = harness("75")
        state.files[dir.."key_A_time.txt"] = "104"
        env.timerfunc()
        assert.are.equal("105",state.files[dir.."key_A_time.txt"])
        assert.are.equal(105,env.timer_A)
        state.files[dir.."key_A_time.txt"] = "115"
        state.responses = {"btn_reset_time","btn_yes"}
        env.requesttime()
        assert.are.equal("115",state.files[dir.."key_A_time.txt"])
    end)
    it("uses a single window snapshot while Live's active window changes",function()
        local env,state = harness("500")
        local calls = 0
        env.getLiveHsAppObj = function()
            return {mainWindow=function()
                calls = calls + 1
                if calls == 1 then return {title=function() return "Live [B]" end} end
            end}
        end
        assert.is_true(env.coolfunc())
        assert.are.equal("B",env.trackname)
        assert.are.equal("500",state.files["/test/resources/time/key_A_time.txt"])
    end)

    it("does not activate VST shortcuts from other apps or while paused",function()
        local env = harness("60")
        env.vstshortcuts = 1
        local starts = 0
        env.undo = {enable=function(self) starts=starts+1; return self end}
        env.redo = env.undo
        env.hs.window.focusedWindow = function()
            return {title=function() return "Kick 2" end}
        end
        env.threadsenabled = false
        env.timerfunc()
        assert.are.equal(0, starts)
        env.threadsenabled = true
        env.isLiveFocused = function() return true end
        env.timerfunc()
        assert.are.equal(2, starts)
    end)

    it("creates disabled shortcuts and can toggle them without restarting or losing ordinary undo",function()
        local env,state = harness("60")
        env.threadsenabled = true
        local focused = true
        env.isLiveFocused = function() return focused end
        local win = {title=function() return "Kick 2/Drums" end}
        env.hs.window.focusedWindow = function() if focused then return win end end
        local function create(_, _, callback)
            return {callback = callback, enabled = false,
                enable=function(self) self.enabled=true; return self end,
                disable=function(self) self.enabled=false; return self end}
        end
        env.hs.hotkey = {new=create,bind=function(...) return create(...):enable() end}
        assert(loadfile("extensions/les/vst/shortcuts.lua","t",env))()
        assert.is_false(env.undo.enabled)
        assert.is_false(env.redo.enabled)
        env.vstshortcuts = 1
        env.timerfunc()
        assert.is_true(env.undo.enabled and env.redo.enabled)
        focused = false
        env.timerfunc()
        assert.is_false(env.undo.enabled or env.redo.enabled)
        focused = true
        env.timerfunc()
        assert.is_true(env.undo.enabled and env.redo.enabled)
        env.vstshortcuts = 0
        env.timerfunc()
        assert.is_false(env.undo.enabled or env.redo.enabled)
        assert.are.equal(64,env.timer_A)
        assert.are.equal(0,#state.alerts)
    end)

    it("releases both shortcuts after a partial registration and keeps tracking time",function()
        local env = harness("60")
        env.vstshortcuts, env.threadsenabled = 1, true
        env.isLiveFocused = function() return true end
        env.hs.window.focusedWindow = function() return {title=function()return "Kick 2" end} end
        local active = false
        env.undo = {enable=function(self) active=true;return self end, disable=function()active=false end}
        env.redo = {enable=function() return nil end, disable=function() end}
        env.timerfunc()
        assert.is_false(active)
        assert.are.equal(61,env.timer_A)
    end)

    it("flushes the latest tick on shutdown and chains an installed shutdown callback",function()
        local env,state,dir = harness("7205")
        env.timerfunc()
        env.timerfunc()
        env.hs.shutdownCallback()
        assert.are.equal("7207",state.files[dir.."key_A_time.txt"])
        assert.are.equal(7205,state.initialHours.A)
        assert.are.equal(1,state.oldCallback)
    end)

    it("does not publish zero or stale legacy values when a timer is unreadable or malformed",function()
        for _, value in ipairs({false,"","broken","1e999","-5","2.5"}) do
            local env,state,dir = harness(value)
            state.files[dir.."A_time.txt"] = "18"
            env.timerfunc()
            env.requesttime()
            state.title = "Live [B]"
            env.coolfunc()
            assert.are.equal(value,state.files[dir.."key_A_time.txt"])
            assert.are.equal(0,#state.writes)
            assert.is_true(#state.alerts > 0)
        end
    end)

    it("reads an old file only if the current one is absent and keeps that original",function()
        local env,state,dir = harness("10")
        state.files[dir.."B_time.txt"] = "45"
        state.title = "Live [B]"
        env.coolfunc()
        env.timerfunc()
        env.hs.shutdownCallback()
        assert.are.equal("46",state.files[dir.."key_B_time.txt"])
        assert.are.equal("45",state.files[dir.."B_time.txt"])
    end)

    it("does not reset the display counter or strict mode on failed writes",function()
        local env,state,dir = harness("75")
        state.denyWrite = true
        state.responses = {"btn_reset_time","btn_yes"}
        env.requesttime()
        assert.are.equal(75,env.timer_A)
        assert.are.equal("75",state.files[dir.."key_A_time.txt"])
        env.stricttimevar = false
        env.setstricttime()
        assert.is_false(env.stricttimevar)
        assert.is_true(#state.alerts > 2)
    end)

    it("persists an explicit reset without restoring the old value on shutdown",function()
        local env,state,dir = harness("75")
        state.responses = {"btn_reset_time","btn_yes"}
        env.requesttime()
        env.hs.shutdownCallback()
        assert.are.equal(0,env.timer_A)
        assert.are.equal("0",state.files[dir.."key_A_time.txt"])
    end)

    it("retains a failed project flush for retry without carrying its time into another project",function()
        local env,state,dir = harness("20")
        env.timerfunc()
        env.timerfunc()
        state.denyWrite = true
        state.title = "Live [B]"
        env.coolfunc()
        assert.are.equal(0,env.timer_B)
        state.denyWrite = false
        state.title = "Live [A]"
        env.coolfunc()
        assert.are.equal(22,env.timer_A)
        env.hs.shutdownCallback()
        assert.are.equal("22",state.files[dir.."key_A_time.txt"])
    end)
end)
