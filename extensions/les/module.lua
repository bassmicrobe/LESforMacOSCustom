--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

require("globals.constants")
require("globals.filepaths")
require("helpers")
require("proccom")
require("settings")
require("util.io")

module = {
  -- TODO: migrate globals here
  ["macOSVersion"] = nil
}

function module.init(self)
  -- Step 0: Compulsory sanity check
  ---------------------------------------------------------------------
  if hs.processInfo["bundleID"] ~= programBundle then
    panicExit(string.format("initModule(): %s has incorrect bundleID %s", programName, programBundle))
  end

  -- Step 1: Setup Hammerspoon
  ---------------------------------------------------------------------

  -- Step 1.1: Set application-specific parameters
  hs.dockIcon(true)
  hs.menuIcon(false)
  hs.uploadCrashData(false)
  hs.openConsoleOnDockClick(true)
  hs.automaticallyCheckForUpdates(false)
  hs.application.enableSpotlightForNameSearches(false)

  -- Step 1.2: Close all residual Hammerspoon windows
  local selfApp = hs.application.find(programBundle)
  if selfApp == nil then
    panicExit(string.format("initModule(): %s has incorrect bundleID %s", programName, programBundle))
  else
    local selfWindows = selfApp:allWindows()
    if selfWindows ~= nil then
      for key, val in pairs(selfWindows) do
        val:close()
      end
    end
  end

  -- Step 2: Get values of globals that are unlikely to change
  ---------------------------------------------------------------------
  local version = hs.host and hs.host.operatingSystemVersion()
  local macOSVersion = version and tonumber(version.major)
  -- Compare only the major version, but keep the minor release for diagnostics
  -- and compatibility with scripts that read module.macOSVersion.
  local minor = version and tonumber(version.minor)
  local displayVersion = macOSVersion and minor and string.format("%d.%d", macOSVersion, minor)
  self.macOSVersion = tonumber(displayVersion) or macOSVersion

  -- Step 3: Give directions, but never reset the user's privacy decision.
  if not hs.accessibilityState() then
    local pane = macOSVersion and macOSVersion < 13 and
      "accessibility_system_preferences" or "accessibility_system_settings"
    HSMakeAlert(programName, string.format(L("accessibility_alert"), programName, L(pane)), true, "critical")
    if not os.execute("/usr/bin/open 'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility'") then
      print("[startup] Accessibility pane could not be opened; use the displayed instructions")
    end
    os.exit()
    return false
  end

  -- Step 4: Load settings
  ---------------------------------------------------------------------
  if settingsManager:init() == false then
    panicExit(L("settings_load_failed"))
    return false
  end
  if settingsManager:parse() == false then
    panicExit(L("settings_write_failed_alert"))
    return false
  end
  -- Map to values to global keys
  -- TODO: Get rid of this once all values are queried with getVal
  settingsManager:map()

  -- Step 5: Optional sanity checks
  ---------------------------------------------------------------------

  if _G.checksanity == 1 then
    local function checkVersion(name, minimum, maximum, detected, display)
      if detected and detected >= minimum and detected <= maximum then return true end
      local current = name .. " " .. (display or detected or L("version_unknown"))
      local message = string.format(L("version_fail"), programName, name .. " " .. minimum,
        name .. " " .. maximum, current, programBugTracker)
      HSMakeAlert(programName, message, true, "warning")
      return false
    end

    local function installedLiveVersion()
      local live = getLiveHsAppObj()
      if live then return getLiveVersion(live:path()) end
      -- Use Launch Services for renamed or non-Suite installations. Keep the
      -- conventional path fallback if the bundle has not been registered yet.
      local registered = getLiveVersion(hs.application.pathForBundleID(targetBundle))
      if registered then return registered end
      for major = targetMaxVersion, targetMinVersion, -1 do
        local path = string.format("/Applications/Ableton Live %d Suite.app/Contents/MacOS/Live", major)
        if ioIsFilePresent(path) then return major end
      end
      return nil
    end

    local osOK = checkVersion("macOS", programMinTarget, programMaxTarget, macOSVersion, displayVersion)
    local liveOK = checkVersion("Live", targetMinVersion, targetMaxVersion, installedLiveVersion())
    if (not osOK or not liveOK) and HSMakeQuery(programName, L("version_disable_query"), "critical")
      and not settingsManager:writeVal("checksanity", "0") then
      HSMakeAlert(programName, L("settings_write_failed_alert"), true, "warning")
    end
  end

  -- Step 6: First time setup
  ---------------------------------------------------------------------

  if not ioIsFilePresent(GetDataPath("resources/firstrun.txt")) then
    local strict = strJoinPaths(ScriptUserResourcesPath, StrictTimeModifier)
    local marker = strJoinPaths(ScriptUserResourcesPath, FirstRun)
    if not ShellCreateDirectory(ScriptUserResourcesPath)
      or not testmenuconfig(true)
      or (not ioIsFilePresent(strict) and not ShellCreateEmptyFile(strict))
      or not ShellCreateEmptyFile(marker) then
      panicExit(L("startup_files_failed"))
      return false
    end
  end

  -- LESmain already offers a backed-up jumpstart repair. A version marker
  -- mismatch must not override the user's decision to keep a custom init.lua.
  local path = strJoinPaths(ScriptUserResourcesPath, VersionFile)
  local file, _, err = io.open(path, "r")
  local current = file and file:read("*l")
  if (file and not file:close()) or (not file and err ~= 2) then
    print("[startup] could not read version marker; leaving it unchanged")
  elseif current ~= programVersion and not ShellOverwriteFile(programVersion, path) then
    print("[startup] could not update version marker")
  end
  return true
end
