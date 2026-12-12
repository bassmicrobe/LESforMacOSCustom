--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

------------------------------
--  Timers and time tracking --
------------------------------

local notifs = require("tracking.notifications")
local storageKey = require("util.storagekey")
local identity = require("tracking.projectidentity")
local guard = require("util.fileguard")

local AUTOSAVE_INTERVAL = 60 -- seconds between periodic disk flushes
local lastAutosave = 0

local function timerFilePath(name)
    return GetDataPath("resources/time/" .. identity.key(name, storageKey) .. "_time.txt")
end

local function legacyTimerFilePath(name)
    local legacyName = (name or "unsaved_project"):gsub("[%p%c%s]", "_")
    return GetDataPath("resources/time/" .. legacyName .. "_time.txt")
end

local pending, baseline = {}, {}
local currentProject
local ENOENT = 2

local function warn(key)
    print("[timer] " .. key)
    hs.alert.show(L(key))
end

local function diskSeconds(project)
    local file, err = identity.open(_ENV, project, timerFilePath, legacyTimerFilePath)
    if err then return nil end
    if not file then return 0 end
    local raw = file:read("*a")
    local seconds = raw and math.tointeger(raw)
    if not file:close() or not seconds or seconds < 0 or seconds == math.maxinteger then return nil end
    return seconds
end

local function persist(project, seconds, reset)
    if not ShellCreateDirectory(strJoinPaths(ScriptUserResourcesPath, "time")) then return false end
    local path = timerFilePath(project)
    return guard(_ENV, path, function()
        local current = diskSeconds(project)
        local previous = baseline[path]
        if not previous or not current or (reset and current ~= previous) then return false end
        local delta = seconds - previous
        if not reset and (delta < 0 or delta >= math.maxinteger - current) then return false end
        local merged = reset and 0 or current + delta
        if not ShellOverwriteFile(merged, path) then return false end
        baseline[path] = merged
        return true, merged
    end)
end

local function flush(name, quiet)
    local seconds = _G["timer_" .. name]
    if seconds == nil then return end -- Failed reads must never turn into zero writes.
    local path = timerFilePath(currentProject)
    local ok, merged = persist(currentProject, seconds)
    if ok then
        pending[path] = nil
        _G["timer_" .. name] = merged
    else
        if quiet then print("[timer] shutdown save failed")
        elseif not pending[path] then warn("timer_write_failed") end
        pending[path] = {project = currentProject, seconds = seconds}
    end
end

local function leaveProject()
    flush(trackname)
    local path = timerFilePath(currentProject)
    if not pending[path] then baseline[path] = nil end
    _G["timer_" .. trackname] = nil
end

local function loadTimerFromDisk(project)
    local path = timerFilePath(project)
    if pending[path] then return pending[path].seconds end
    baseline[path] = diskSeconds(project)
    return baseline[path]
end

local previousShutdown = hs.shutdownCallback
hs.shutdownCallback = function()
    if trackname then flush(trackname, true) end
    for _, record in pairs(pending) do
        if record.project ~= currentProject and not persist(record.project, record.seconds) then print("[timer] pending save failed") end
    end
    if previousShutdown then previousShutdown() end
end

local function projectNameFromWindowTitle(title)
    if type(title) ~= "string" then return "unsaved_project" end
    local projectName = title:match(".*%[([^%]]+)%]")
    if not projectName then return "unsaved_project" end
    projectName = projectName:match("^%s*(.-)%s*$")
    if projectName == "" then return "unsaved_project" end
    return projectName
end

function setstricttime() -- this function manages the check box in the menu
    local path = strJoinPaths(ScriptUserResourcesPath, StrictTimeModifier)
    if _G.stricttimevar then
        local removed, _, err = os.remove(path)
        if not removed and err ~= ENOENT then return warn("timer_write_failed") end
        _G.stricttimevar = false
        if getLiveHsAppObj() then clock:start() end
    else
        if not ShellOverwriteFile("beta 9", path) then return warn("timer_write_failed") end
        _G.stricttimevar = true
        if not isLiveFocused() then clock:stop() end
    end
    buildMenuBar()
end

function finishProjectTimer()
    if not trackname then return end
    leaveProject()
    trackname = nil
    currentProject, _G._lesDocument = nil, nil
    notifs.onProjectChange(nil)
end

function coolfunc(_hswindow, _appname, _straw) -- function that handles saving and loading of project times in ~/.les/resources/time/
    local appname = getLiveHsAppObj() -- getting new track title
    local nextTrackName = nil
    local window = appname and appname:mainWindow()
    if window then
        local mainwindowname = window:title()
        -- Export / render detection: notify before updating trackname
        notifs.checkExport(type(mainwindowname) == "string" and mainwindowname or "")
        nextTrackName = projectNameFromWindowTitle(mainwindowname)
    end

    local nextProject = identity.resolve(_ENV, window, nextTrackName, storageKey)
    if nextTrackName == trackname and currentProject == nextProject then return trackname ~= nil end
    if trackname then leaveProject() end
    trackname = nextTrackName
    currentProject = nextProject
    _G._lesDocument = type(nextProject) == "table" and nextProject or nil
    if trackname then
        local value = loadTimerFromDisk(currentProject)
        _G["timer_" .. trackname] = value
        if not value then warn("timer_read_failed") end
    end
    -- Initialize hourly notifications from the restored value, not from zero.
    notifs.onProjectChange(trackname)
    return trackname ~= nil
end
windowfilter = hs.window.filter.new({'Live'}, nil)
windowfilter:subscribe(hs.window.filter.windowTitleChanged, coolfunc) -- if the title of the active window changes, execute this function again.
-- Switching to another set need not change the title.
if hs.window.filter.windowFocused then windowfilter:subscribe(hs.window.filter.windowFocused, coolfunc) end

local vstWindowState = {enabled = false}

function resetVstWindowState()
    if vstWindowState.enabled then
        undo:disable()
        redo:disable()
    end
    vstWindowState = {enabled = false}
end

-- Throttle the coolfunc() fallback in timerfunc(). windowfilter + appwatch
-- already drive trackname updates, so polling coolfunc() every second when
-- trackname is nil is wasteful (each call may hit hs.application.find).
local lastCoolAttempt = 0
local COOL_RETRY_INTERVAL = 3

local function updateVstWindow()
    local focused = vstshortcuts == 1 and threadsenabled and isLiveFocused() and hs.window.focusedWindow()
    local title = focused and focused:title() or nil
    if title == vstWindowState.lastTitle then return end
    local kick = title and (title:match("^([^/]+)") or ""):lower() == "kick 2"
    if not kick then return resetVstWindowState() end
    if not vstWindowState.enabled and not (undo:enable() and redo:enable()) then
        undo:disable()
        redo:disable()
        print("[LES] VST shortcuts unavailable; leaving both disabled")
        vstWindowState = {enabled = false, lastTitle = title}
        return
    end
    vstWindowState = {enabled = true, lastTitle = title}
end

function timerfunc()
    -- Losing the window should release Cmd-Z, not interrupt time tracking.
    updateVstWindow()

    -- Track time counting
    local now = hs.timer.secondsSinceEpoch()
    if trackname == nil then
        -- Throttled retry: only re-resolve the active project every few seconds.
        if (now - lastCoolAttempt) >= COOL_RETRY_INTERVAL then
            lastCoolAttempt = now
            coolfunc()
        end
    end
    if trackname and _G["timer_" .. trackname] ~= nil then
        local key = "timer_" .. trackname
        _G[key] = _G[key] + 1
        if (now - lastAutosave) >= AUTOSAVE_INTERVAL then
            lastAutosave = now
            flush(trackname)
        end
    end

    -- Hourly session time notification
    notifs.checkHourly()
end
clock = hs.timer.new(1, timerfunc)

function requesttime() -- this is the function for when someone checks the current project time. Formatting the seconds into hours/minutes/seconds and presenting it in a nice dialog box.
    local currenttime
    local response

    if trackname == nil then
        hs.dialog.blockAlert(L("timer_no_project_title"), L("timer_no_project_detail"), L("btn_ok"))
        return
    end

    local project = trackname
    local initialProject = currentProject
    local totalSeconds = _G["timer_" .. project]
    if not totalSeconds then return warn("timer_read_failed") end
    if totalSeconds <= 0 then
        currenttime = L("timer_zero")
    else
        local hours = math.floor(totalSeconds / 3600)
        local mins = math.floor((totalSeconds % 3600) / 60)
        local secs = math.floor(totalSeconds % 60)
        currenttime = string.format(L("timer_format"), hours, mins, secs)
    end

    print(currenttime)

    if trackname == "unsaved_project" then
        response = hs.dialog.blockAlert(L("timer_unsaved_project"), currenttime, L("btn_ok"), L("btn_reset_time"),
            "NSCriticalAlertStyle")
    else
        response = hs.dialog.blockAlert(string.format(L("timer_project"), trackname), currenttime, L("btn_ok"),
            L("btn_reset_time"), "NSCriticalAlertStyle")
    end

    if response == L("btn_reset_time") then
        response = hs.dialog.blockAlert(L("timer_reset_title"), L("timer_reset_detail"), L("btn_no"), L("btn_yes"),
            "NSCriticalAlertStyle")
        if response == L("btn_yes") and currentProject == initialProject then
            if persist(currentProject, 0, true) then
                _G["timer_" .. project] = 0
                pending[timerFilePath(currentProject)] = nil
                notifs.onProjectChange(project)
            else
                warn("timer_write_failed")
            end
        end
    end

    -- Focus Live again when closing the dialog box
    local hsAppObj = getLiveHsAppObj()
    if hsAppObj ~= nil then
      hsAppObj:activate()
    end
end
