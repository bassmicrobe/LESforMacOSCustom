--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

------------------------------
--  App lifecycle management --
------------------------------

function disablemacros() -- this function stops all of the eventtap events, causing the shortcuts to be disabled.
    threadsenabled = false
    if type(_G.cancelPendingPluginLoad) == "function" then _G.cancelPendingPluginLoad() end
    if type(_G.cancelPendingSaveAs) == "function" then _G.cancelPendingSaveAs() end
    if dingodango then
        dingodango:stop()
    end
    directshyper:disable()
    buplicate:disable()
    _G.quickmacro:stop()
    firstRightClick:stop()

    if type(resetVstWindowState) == "function" then resetVstWindowState() end

    if type(_G.refreshPianoShortcut) == "function" then
        _G.refreshPianoShortcut()
    else
        if keyhandlerevent then keyhandlerevent:stop() end
        modifierHandler:stop()
    end

    -- Update menubar icon to reflect inactive state
    if updateMenuBarState then updateMenuBarState("inactive") end
end

function enablemacros() -- this function enables all of the eventtap events, causing the shortcuts to be enabled.
    threadsenabled = true
    if _G.enabledebug == 1 then
        dingodango:start()
    end
    directshyper:enable()
    buplicate:enable()
    _G.quickmacro:start()
    firstRightClick:start()

    if _G.nomacro == false then
        modifierHandler:start()
    end

    -- Currently setting it as a global because it holds up the main
    -- thread for a bit and we don't want to recalculate.
    --
    -- This table may be invalid if the user switches between Live versions,
    -- however unlikely that may be.
    _G.gValidTitleTable = getValidTitles()

    -- Update menubar icon and show HUD to reflect active state
    if updateMenuBarState then updateMenuBarState("active") end
    if showStatusHUD      then showStatusHUD("active") end
end

-- After termination hs.application is only guaranteed to expose its PID.
-- Remember a PID only while the bundle identity can still be verified.
local livePID
local activation
local function syncFocus(focused)
    if focused then
        local app = getLiveHsAppObj()
        if app then livePID = app:pid() end
        if _G.macrosPaused then
            if updateMenuBarState then updateMenuBarState("paused") end
        elseif not threadsenabled then
            enablemacros()
        end
        clock:start()
        _G.pausebutton:start()
        coolfunc()
    else
        if threadsenabled then disablemacros() end
        _G.pausebutton:stop()
        if _G.stricttimevar then clock:stop() end
    end
end

function appwatch(_name, event, app)
    local watcher = hs.application.watcher
    if event == watcher.terminated then
        if not livePID or not app or app:pid() ~= livePID then return end
        activation = nil
        livePID = nil
        invalidateLiveAppCache()
        if type(invalidateValidTitlesCache) == "function" then invalidateValidTitlesCache() end
        clock:stop()
        _G.pausebutton:stop()
        disablemacros()
        _G.macrosPaused = false
        finishProjectTimer()
        return
    end
    if not isHsAppObjLive(app) then return end
    invalidateLiveAppCache()
    if event ~= watcher.activated and event ~= watcher.deactivated then return end

    if event == watcher.deactivated then
        -- The OS frontmost query can still refer to the outgoing window.
        activation = nil
        syncFocus(false)
        return
    end
    livePID = app:pid()
    local token = {}
    activation = token
    local focused = isLiveFocused()
    syncFocus(focused)
    if not focused then
        -- Focus sometimes arrives after activation. Ignore superseded events.
        hs.timer.doAfter(0.12, function()
            if activation == token and isLiveFocused() then syncFocus(true) end
        end)
    end
end

disablemacros()
_G.macrosPaused = false
local running = getLiveHsAppObj()
if running then livePID = running:pid() end
appwatcher = hs.application.watcher.new(appwatch):start()
syncFocus(isLiveFocused())

hs.dockIcon(false) -- removes the hammerspoon icon from the dock
if console then
    console:close()
end -- attempting to close the console one more time, just in case.
