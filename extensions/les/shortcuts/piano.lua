--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

--------------------------
--  Piano roll macros   --
--------------------------

-- this is a seperate eventtap event for the piano roll macro and contains all of the piano roll macro functionality.

local gesture
local event = hs.eventtap.event

local function mousePosition()
    local point = hs.mouse.absolutePosition()
    return {x = point.x, y = point.y}
end

local function sendClick(action, kind, point, count)
    event.newMouseEvent(kind, point):setProperty(event.properties.mouseEventClickState, count):post(action.app)
end

local function cancelGesture()
    local current = gesture
    gesture = nil
    _G.keyhandlervar = false
    keyhandlerevent:stop()
    if current and current.down then
        sendClick(current, event.types.leftMouseUp, current.point, 2)
    end
end

local function focusedLive()
    if not threadsenabled or not _G.keyhandlervar then return nil end
    local window = hs.window.focusedWindow()
    local app = window and window:application()
    if app and isHsAppObjLive(app) then return app end
end

local function secondDown(action)
    sendClick(action, event.types.leftMouseDown, action.point, 2)
    gesture = {app = action.app, point = action.point, down = true}
end

local keyHandler = function(e)
    local app = focusedLive()
    if not app or (gesture and gesture.app:pid() ~= app:pid()) then
        cancelGesture()
        return false
    end
    local pressed = e:getButtonState(0)
    if pressed and not gesture then
        local action = {app = app, point = mousePosition()}
        gesture = action
        sendClick(action, event.types.leftMouseDown, action.point, 1)
        sendClick(action, event.types.leftMouseUp, action.point, 1)
        -- Leave a gap for double-click recognition without blocking the event tap.
        hs.timer.doAfter(0.006, function()
            if gesture ~= action then return end
            local front = focusedLive()
            if not front or front:pid() ~= action.app:pid() then return cancelGesture() end
            secondDown(action)
        end)
    elseif not pressed and gesture then
        -- A rapid release may precede the timer. Complete the pair in order.
        local action = gesture
        if not action.down then secondDown(action) end
        gesture = nil
        sendClick(action, event.types.leftMouseUp, mousePosition(), 2)
        if _G.pressingshit == true then
            _G.shitvar = 1
        end
        if _G.shitvar == 1 and _G.pressingshit == false then
            _G.shitvar = 0
            _G.stampselect = nil
            return
        end
        if _G.stampselect ~= nil then
            _G.stampselect()
            if pressingshit == false then
                _G.stampselect = nil
                _G.shitvar = 0
            end
        end
    end
end

-- this is the hammerspoon equivalent of autohotkey's "getKeyState"
_G.keyhandlervar = false
_G.pressingshit = false

-- Pre-allocate the mouse event tap once and reuse it (avoids GC pressure
-- from creating/destroying an eventtap on every piano macro key press)
keyhandlerevent = hs.eventtap.new({hs.eventtap.event.types.leftMouseDown, hs.eventtap.event.types.leftMouseUp,
                                   hs.eventtap.event.types.rightMouseDown}, keyHandler)

-- Cache event type constants for the hot path
local keyDownType = hs.eventtap.event.types.keyDown
local keyUpType = hs.eventtap.event.types.keyUp
local flagsChangedType = hs.eventtap.event.types.flagsChanged

modifierHandler = hs.eventtap.new({keyDownType, keyUpType, flagsChangedType}, function(e)

    local eventtype = e:getType()

    -- keyDown / keyUp: modifier state cannot change here, so only do the
    -- piano keycode compare and return early (avoids getFlags()/iteration
    -- on every keystroke in this high-frequency hot path).
    if eventtype == keyDownType then
        if e:getKeyCode() == _G.pianorollmacro and not _G.keyhandlervar
            and threadsenabled and isLiveFocused() then
            _G.keyhandlervar = true
            keyhandlerevent:start()
        end
        return false
    elseif eventtype == keyUpType then
        if e:getKeyCode() == _G.pianorollmacro and _G.keyhandlervar == true then
            cancelGesture()
        end
        return false
    end

    -- flagsChanged only: detect the "shift alone" / "all released" transitions
    -- using constant-time flag field access instead of iterating the table.
    local f = e:getFlags()
    local onlyShift = f.shift and not (f.cmd or f.alt or f.ctrl or f.fn)

    if onlyShift and _G.pressingshit == false then
        _G.pressingshit = true
    elseif not next(f) and _G.pressingshit == true then
        _G.pressingshit = false
    end

    return false
end)

-- Called when focus is lost, or the configured key changes mid-gesture.
function _G.refreshPianoShortcut()
    cancelGesture()
    _G.pressingshit = false
    if threadsenabled and not _G.nomacro and isLiveFocused() then
        modifierHandler:start()
    else
        modifierHandler:stop()
    end
end
