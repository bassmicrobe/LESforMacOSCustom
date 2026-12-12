--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

----------------------------------
--  VST shortcuts as hs.hotkey  --
----------------------------------

-- Define the shortcuts once, even if the user started with VST support off.
-- Registration is owned by the focused-window check in tracking/timer.lua.
local function clickKickButton(divisor)
    if vstshortcuts ~= 1 or not threadsenabled or not isLiveFocused() then return end
    local window = hs.window.focusedWindow()
    local title = window and window:title()
    if not title or (title:match("^([^/]+)") or ""):lower() ~= "kick 2" then return end
    local app = window:application()
    if not app or not app:isFrontmost() then return end
    local frame = window:frame()
    local y = titlebarheight() + 85
    if not frame or frame.w <= 0 or y >= frame.h then return end
    local point = {x = frame.x + frame.w / divisor, y = frame.y + y}
    local event = hs.eventtap.event
    local function send(kind)
        event.newMouseEvent(kind, point):setProperty(event.properties.mouseEventButtonNumber, 2):post(app)
    end
    -- Keep the 12ms interval without hs.eventtap.middleClick's main-thread sleep.
    send(event.types.otherMouseDown)
    hs.timer.doAfter(0.012, function() send(event.types.otherMouseUp) end)
end

undo = hs.hotkey.new({"cmd"}, "z", function() clickKickButton(3.40) end)
redo = hs.hotkey.new({"cmd", "shift"}, "z", function() clickKickButton(3.19) end)
