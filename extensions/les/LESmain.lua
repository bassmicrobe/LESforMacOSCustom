--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

-- Compatibility code used to upgrade LES's jumpstart routine if we're upgrading from
-- older versions. To be retained for a maximum of two releases, after which it should
-- be removed. We will not be including any modules defined by LES so we're going to be
-- pretending the routines we defined don't exist.

require("util.locale")
local migration = require("util.migration")

-- CODE START
local homePath = os.getenv("HOME") or ""
local userInitPath = homePath .. "/.les/init.lua"
local bundledInitPath = hs.processInfo["bundlePath"] .. "/Contents/Resources/extensions/hs/les/jumpstart.lua"

local function setOwnerOnly(path)
  local task = hs.task.new("/bin/chmod", nil, {"600", path})
  if not task or not task:start() then return false end
  while task:isRunning() do hs.timer.usleep(1000) end
  return task:terminationStatus() == 0
end

local function shouldMigrate()
  local fileHdl = io.open(userInitPath, "r")
  if fileHdl ~= nil then
      fileHdl:close()
      local differs, comparisonError = migration.filesDiffer(userInitPath, bundledInitPath)
      if differs == nil then
        print("Unable to compare startup files: " .. tostring(comparisonError))
        return false
      end
      return differs
  else
      return false
  end
end

if shouldMigrate() == true then
  if
  hs.dialog.blockAlert(
    "Live Enhancement Suite",
    L("jumpstart_mismatch"),
    L("btn_yes"),
    L("btn_no")
  ) == L("btn_yes")
  then
    -- User has accepted repair
    local repaired, repairError = migration.repair(userInitPath, bundledInitPath, setOwnerOnly)
    if repaired then
      -- Repair has succeeded
      hs.dialog.blockAlert("Live Enhancement Suite", L("jumpstart_success"), L("btn_ok"), "")
      os.exit()
    else
      -- Repair has failed
      print("Startup repair failed: " .. tostring(repairError))
      hs.dialog.blockAlert("Live Enhancement Suite", L("jumpstart_failure"), L("btn_ok"), "")
      os.exit()
    end
  else
    -- User has refused repair, prompt for application exit
    if hs.dialog.blockAlert("Live Enhancement Suite", L("jumpstart_continue_warning"), L("btn_yes"), L("btn_no")) == L("btn_yes") then
      -- User has chosen to exit
      os.exit()
    end
    -- User has chosen to continue despite warnings, unsupported
  end
end

-- CODE END

---------------------------------
--  Core module initialization --
---------------------------------

require("module")
require("helpers")
require("menus.bar")
require("menus.keys.menu")
require("globals.constants")
require("globals.filepaths")
require("proccom")
require("util.io")
require("menus.plugin")
require("ui.hud")
require("menus.chooser")
require("menus.settingsgui")
require("menus.menuconfiggui")
require("tracking.projectnotes")
require("tracking.tracknotes")
require("tracking.notifications")
require("ui.cheatsheet")
require("ai.openai")
require("ai.chat")
require("ai.recommend")
require("ai.namegen")

if module:init() == false then return end

---------------------------
--  Stock menu contents  --
---------------------------

local filepath = GetDataPath("resources/strict.txt")
local f = io.open(filepath, "r")
if f ~= nil then
    io.close(f)
    _G.stricttimevar = true
else
    _G.stricttimevar = false
end

-----------------------------------------------
--  Split modules: menus, lifecycle, reload  --
-----------------------------------------------

require("lifecycle.reload")

local applied, failedStep = reloadLES()
if failedStep == "startup" then
  HSMakeAlert(programName, L("startup_preferences_failed"), true, "warning")
elseif failedStep == "menu" then
  HSMakeAlert(programName, L("menu_refresh_failed"), true, "warning")
elseif failedStep == "settings" then
  HSMakeAlert(programName, L("settings_load_failed"), true, "warning")
  return
elseif failedStep == "preferences" then
  HSMakeAlert(programName, L("settings_write_failed_alert"), true, "warning")
  return
elseif applied == false then
  return
end

---------------------------------------------
--  Split modules: shortcuts, VST, macros  --
---------------------------------------------

require("shortcuts.macros")
require("shortcuts.rightclick")
require("vst.shortcuts")
require("shortcuts.piano")

---------------------------------------------
--  Split modules: tracking, app lifecycle --
---------------------------------------------

require("tracking.timer")
require("lifecycle.appwatch")
