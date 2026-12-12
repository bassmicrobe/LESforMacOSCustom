--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

require("globals.constants")
require("util.io")
local appidentity = require("util.appidentity")

require("hs.plist")

--- Identify if a given hs.application is an instance of Live
---
---@param hsAppObj userdata|nil  hs.application object
---@return boolean
function isHsAppObjLive(hsAppObj)
  -- Sanity check
  -- NOTE: Cannot actually check if arg is hs.application or not,
  --       userdata points to a region of memory and we don't have access to
  --       granular APIs to make a determination of what that memory region
  --       is supposed to represent
  if hsAppObj == nil or type(hsAppObj) ~= "userdata" then return false end
  local ok, bundleID = pcall(function() return hsAppObj:bundleID() end)
  return ok and appidentity.isLiveBundleID(bundleID)
end

---@return boolean
function isLiveFocused()
  local var = hs.window.focusedWindow()
  if var ~= nil then
    return isHsAppObjLive(var:application())
  end
  return false
end

local function majorVersion(value)
  if type(value) ~= "string" and type(value) ~= "number" then return nil end
  local digits = tostring(value):match("^(%d+)")
  if not digits then return nil end
  return math.tointeger(tonumber(digits))
end

---@param str string  Path to the Live application bundle
---@return number|nil  Major version number
function getLiveVersion(str)
  if type(str) ~= "string" or str:sub(1, 1) ~= "/" then return nil end
  local infoPlistPath = str .. "/Contents/Info.plist"
  if ioIsFilePresent(infoPlistPath) then
    local plist = hs.plist.read(infoPlistPath)
    if type(plist) == "table" then
      local version = majorVersion(plist.CFBundleShortVersionString)
        or majorVersion(plist.CFBundleVersion) or majorVersion(plist.CFBundleGetInfoString)
      if version then return version end
    end
  end
  return majorVersion(str:match("/Ableton Live (%d+)[^/]*%.app$"))
end

-- Search for a running, preferably in-focus, instance of Live
--
-- Uses the bundle identifier rather than the user-visible app name, which can
-- be shared by an unrelated process.
--
--- Results are memoized with a 2-second TTL to avoid expensive
--- hs.application.find() calls on every keystroke/timer tick.
---@type {app: userdata|nil, timestamp: number, TTL: number}
local liveAppCache = { app = nil, timestamp = 0, TTL = 2 }

---@return userdata|nil  hs.application object for Live, or nil
function getLiveHsAppObj()
  -- Return cached result if still valid. Note the timestamp>0 guard (instead of
  -- testing liveAppCache.app): this also memoizes a NEGATIVE result (Live not
  -- running) for the TTL, so a not-found state no longer re-runs the expensive
  -- hs.application.find() on every keystroke/timer tick. Focus changes call
  -- invalidateLiveAppCache() (timestamp=0), forcing a fresh lookup when needed.
  local now = hs.timer.secondsSinceEpoch()
  if liveAppCache.timestamp > 0 and (now - liveAppCache.timestamp) < liveAppCache.TTL then
    return liveAppCache.app
  end

  local focusedWin = hs.window.focusedWindow()
  local hsAppObj = focusedWin and focusedWin:application() or nil
  if hsAppObj == nil or isHsAppObjLive(hsAppObj) == false then
    hsAppObj = hs.application.find(targetBundle)
  end
  if hsAppObj ~= nil and isHsAppObjLive(hsAppObj) == false then
    hsAppObj = nil
  end

  -- Cache the result
  liveAppCache.app = hsAppObj
  liveAppCache.timestamp = now

  -- Reading/parsing Live's Info.plist (getLiveVersion) on every cache refresh
  -- purely for a debug line is wasteful; gate the whole diagnostic behind debug.
  if _G.enabledebug == 1 then
    if hsAppObj ~= nil then
      print(string.format("getLiveHsAppObj(): Found instance of Live %s", getLiveVersion(hsAppObj:path())))
    else
      print("getLiveHsAppObj(): Unable to find running Live instance")
    end
  end
  return hsAppObj
end

-- Invalidate the cache (called on app focus changes)
function invalidateLiveAppCache()
  liveAppCache.app = nil
  liveAppCache.timestamp = 0
end

-- Creates a table of strings consisting of valid Live menu entries
-- (these include children, which findMenuItem may not necessarily
-- include)
--
-- Use this function sparingly
--- Results are cached for the lifetime of the Live process. The application
--- watcher invalidates this when Live terminates, avoiding a synchronous full
--- AX menu traversal every time the user returns after an arbitrary TTL.
---@type {titles: table|nil}
local validTitlesCache = { titles = nil }

function getValidTitles()
  -- Return cached result if still valid
  if validTitlesCache.titles then return validTitlesCache.titles end

  local function fetchInnerTitle(val, otable)
    local title = val["AXTitle"]
    if val["AXChildren"] ~= nil or title == nil then
      for _key, _val in pairs(val) do
        if type(_val) == "table" then
          fetchInnerTitle(_val, otable)
        end
      end
    else
      if title ~= "" then
        table.insert(otable, title)
      end
    end
  end

  local app = getLiveHsAppObj()
  if app == nil then return {} end
  local menuTable = app:getMenuItems()
  if type(menuTable) ~= "table" then return {} end
  local titleTable = {}
  for key, val in pairs(menuTable) do
    if type(val) == "table" then
      fetchInnerTitle(val, titleTable)
    end
  end

  -- Cache the result
  validTitlesCache.titles = titleTable

  return titleTable
end

--- Invalidate the valid titles cache (called alongside Live app cache invalidation).
function invalidateValidTitlesCache()
  validTitlesCache.titles = nil
end

function getTipValue(input)
  if type(input) == "table" then
    -- Disregard everything except the last value
    local idx = 0
    for _ in pairs(input) do idx = idx + 1 end
    return input[idx]
  elseif type(input) == "string" then
    return input
  else
    return nil
  end
end

-- selectLiveMenuItem wraps around selectMenuItem and adds
-- validation logic, a menu entry will be selected by the following
-- order of preference before failing:
--
-- a) Explicit name match (fastest)
-- b) Closest valid title match using Lua's string.find (slow)
-- c) Closest match using RegEx after traversal through all menus (slowest, least accurate)
function _selectLiveMenuItem(menuItem)
  -- small sanity check as table is initialized by enablemacros()
  if gValidTitleTable == nil then return false end

  local hsobj = getLiveHsAppObj()
  if hsobj == nil then return false end
  if hsobj:findMenuItem(menuItem) ~= nil then
    return hsobj:selectMenuItem(menuItem) == true
  else
    local tipValue = strSanitize(getTipValue(menuItem))
    local tipLower = tipValue:lower()  -- hoist out of the loop

    -- Check through the valid entries table
    for _, val in pairs(gValidTitleTable) do
      -- Convert all to lowercase before checking
      if val:lower():find(tipLower) then
        if hsobj:findMenuItem(val) ~= nil then
          -- selectMenuItem _is_ case sensitive so we must
          -- pass the value as defined in the table
          return hsobj:selectMenuItem(val) == true
        end
      end
    end

    -- Can't match with valid entries table, we're really
    -- stuffed... this is a last attempt
    local pattern =
      -- encapsulate phrase into word search regex
      -- Note: selectMenuItem's regex processing is being done by
      --       Hammerspoon which in turn relies on NSPredicate, which
      --       means that we are _not_ using Lua's parser and not
      --       limited by it (also, that means the syntax is
      --       different)
      [[(.*)]] .. tipValue .. [[(.*)]]
    if hsobj:findMenuItem(pattern, true) ~= nil then
      return hsobj:selectMenuItem(pattern, true) == true
    end
  end

  -- Something has gone horribly wrong
  return false
end

function selectLiveMenuItem(menuItem)
  if _selectLiveMenuItem(menuItem) == false then
    local itemName = getTipValue(menuItem)
    print(string.format([[selectLiveMenuItem(): Menu item "%s" is unavailable or could not be selected]], itemName))
    hs.alert.show(string.format([[%s: メニュー項目 "%s" を選択できませんでした。Live の状態とメニューを確認してください。]], programName, itemName), 4)
    return false
  end
  return true
end
