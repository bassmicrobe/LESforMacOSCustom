-- SPDX-License-Identifier: MIT

local function sandbox()
    local state = {front=true,finished=0}
    local function switch(_,callback)
        local item = {active=true, callback=callback}
        function item:start() self.active=true;return self end
        function item:stop() self.active=false end
        item.enable, item.disable = item.start, item.stop
        return item
    end
    local live = {pid=function() return 17 end}
    local function noop() end
    local watcher = {activated=1,deactivated=2,terminated=3,new=switch}
    local env = setmetatable({
        hs = {hotkey={bind=switch},application={watcher=watcher},
            keycodes={map={["0"]=29,["1"]=18,B=11,M=46,D=2,V=9,S=1,delete=51}},
            eventtap={new=switch,checkKeyboardModifiers=function()return {cmd=true,shift=true}end,
                event={types={keyDown=1,keyUp=2,leftMouseDown=3,leftMouseUp=4,rightMouseDown=5,rightMouseUp=6}}},
            window={focusedWindow=function()
                if state.front then return {application=function() return live end} end
            end},dockIcon=noop,timer={doAfter=function(_,fn)state.later=fn end}},
        getLiveHsAppObj=function()return live end,
        invalidateLiveAppCache=noop, getValidTitles=noop, coolfunc=noop,
        finishProjectTimer=function()state.finished=state.finished+1 end,
        clock=switch(), firstRightClick=switch(),modifierHandler=switch(),
        isHsAppObjLive=function(app) return app==live end,
        isLiveFocused=function() return state.front end,
        print=noop,stricttimevar=true,vstshortcuts=0,
    },{__index=_G})
    env._G = env
    function env.clock:running()return self.active end
    assert(loadfile("extensions/les/shortcuts/macros.lua","t",env))()
    assert(loadfile("extensions/les/lifecycle/appwatch.lua","t",env))()
    state.toggle=function()
        env.pausebutton.callback({getKeyCode=function()return 18 end,getType=function()return 1 end})
    end
    state.focus=function(front)
        state.front=front
        env.appwatch("Live",front and 1 or 2,live)
    end
    state.notify=function(event) env.appwatch("Live", event, live) end
    state.terminate=function(pid)
        state.front=false
        env.appwatch(nil,3,{pid=function()return pid end})
    end
    return env,state
end

local function pianoSandbox()
    local env, state = sandbox()
    env.pianorollmacro = 18
    env.nomacro = false
    env.hs.mouse = {absolutePosition = function() return {x=100,y=30} end}
    env.hs.eventtap.event.properties = {mouseEventClickState=1}
    state.posted = {}
    env.hs.eventtap.event.newMouseEvent = function(kind)
        return {setProperty=function(self) return self end,
            post=function(_, target)
                state.posted[#state.posted+1] = kind
                if not env.isHsAppObjLive(target) then state.untargeted = true end
            end}
    end
    assert(loadfile("extensions/les/shortcuts/piano.lua","t",env))()
    state.key = function(kind)
        env.modifierHandler.callback({getKeyCode=function() return 18 end, getType=function() return kind end})
    end
    state.click = function(down)
        env.keyhandlerevent.callback({getButtonState=function(_,n) return n==0 and down end})
    end
    return env, state
end

describe("piano click lifecycle", function()
    it("sends complete clicks only to the Live instance that owns the current gesture", function()
        local _, state = pianoSandbox()
        state.key(1)
        state.click(true)
        state.later()
        state.click(false)
        assert.are.same({3,4,3,4},state.posted)
        assert.is_nil(state.untargeted)
    end)

    it("releases a posted second down only to the original app on deactivation", function()
        local _, state = pianoSandbox()
        state.key(1)
        state.click(true)
        state.later()
        state.focus(false)
        assert.are.same({3,4,3,4},state.posted)
        assert.is_nil(state.untargeted)
    end)

    it("discards a delayed down event after a focus switch and lets a new gesture start", function()
        local env, state = pianoSandbox()
        state.key(1)
        state.click(true)
        local previous = state.later
        state.focus(false)
        state.focus(true)
        previous()
        assert.are.same({3,4}, state.posted)
        assert.is_false(env.keyhandlerevent.active)
        state.key(1)
        assert.is_true(env.keyhandlerevent.active)
        state.click(true)
        state.later()
        state.click(false)
        assert.are.same({3,4,3,4,3,4},state.posted)
    end)

    it("does not post an unmatched down after an early mouse release", function()
        local _, state = pianoSandbox()
        state.key(1)
        state.click(true)
        local delayed = state.later
        state.click(false)
        delayed()
        assert.are.same({3,4,3,4},state.posted)
    end)

    it("never posts a pending click into the new frontmost app before the watcher fires", function()
        local _, state = pianoSandbox()
        state.key(1)
        state.click(true)
        state.front=false
        state.later()
        assert.are.same({3,4},state.posted)
    end)

    it("cancels the old gesture when the trigger is disabled and restores only in Live", function()
        local env, state = pianoSandbox()
        state.key(1)
        state.click(true)
        env.nomacro=true
        env.refreshPianoShortcut()
        state.later()
        assert.are.same({3,4},state.posted)
        assert.is_false(env.modifierHandler.active)
        assert.is_false(env.keyhandlerevent.active)
        state.focus(false)
        env.nomacro=false
        env.refreshPianoShortcut()
        assert.is_false(env.modifierHandler.active)
        state.focus(true)
        assert.is_true(env.modifierHandler.active)
    end)
end)

describe("Live focus and termination",function()
    it("disables on deactivation even when the frontmost query is stale",function()
        local env,state = sandbox()
        state.notify(2)
        assert.is_false(env.threadsenabled)
        assert.is_false(env.clock.active)
        assert.is_false(env.pausebutton.active)
    end)
    it("discards a delayed activation after a subsequent deactivation",function()
        local env,state = sandbox()
        state.focus(false)
        state.notify(1)
        state.notify(2)
        state.front=true
        state.later()
        assert.is_false(env.threadsenabled)
        assert.is_false(env.pausebutton.active)
        state.notify(1)
        assert.is_true(env.threadsenabled)
    end)
    it("uses the previously verified PID when the bundle is unavailable after termination",function()
        local env,state = sandbox()
        state.terminate(99)
        assert.is_true(env.threadsenabled)
        assert.are.equal(0,state.finished)
        state.terminate(17)
        assert.is_false(env.threadsenabled)
        assert.is_false(env.clock.active)
        assert.is_false(env.pausebutton.active)
        assert.are.equal(1,state.finished)
    end)
    it("keeps watching while paused, preserves the pause across focus changes and tracks strict time",function()
        local env,state = sandbox()
        state.toggle()
        assert.is_false(env.threadsenabled)
        assert.is_true(env.appwatcher.active)
        state.focus(false)
        assert.is_false(env.clock.active)
        state.focus(true)
        assert.is_true(env.clock.active)
        assert.is_false(env.threadsenabled)
        state.toggle()
        assert.is_true(env.threadsenabled)
    end)
    it("does not let the pause key enable shortcuts in another app with strict time off",function()
        local env,state = sandbox()
        env.stricttimevar=false
        state.focus(false)
        assert.is_true(env.clock.active)
        state.toggle()
        assert.is_false(env.threadsenabled)
        assert.is_false(env.pausebutton.active)
    end)
end)
