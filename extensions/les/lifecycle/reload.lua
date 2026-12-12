--  SPDX-License-Identifier: MIT
--
--  Copyright (c) 2019-2023 LESforMacOS authors, see AUTHORS.txt
--  for a list
--
--  Distributed under the MIT software license, see the accompanying
--  file COPYING.txt or visit https://opensource.org/license/mit/

----------------------------
--  Cheats and eastereggs --
----------------------------

-- Let Live mediate changes to an open project. Never close it or synthesize
-- a response to a save dialog. Reuse an existing sample without replacing it.
local function prepareSample()
    local lessons = "als Lessons"
    local folder = strJoinPaths(ScriptUserResourcesPath, lessons)
    if not ShellCreateDirectory(folder) then return false end
    local dir = hs.fs.symlinkAttributes(folder)
    if not dir or dir.mode ~= "directory" then return false end
    local function ensure(relative)
        local path = strJoinPaths(ScriptUserResourcesPath, relative)
        local existing = hs.fs.symlinkAttributes(path)
        if existing then return existing.mode == "file" end
        return ShellCopy(strJoinPaths(BundleResourceAssetsPath, relative), path)
    end
    if not ensure(strJoinPaths(lessons, "LessonsEN.txt")) or not ensure("als.als") then return false end
    local project = strJoinPaths(ScriptUserResourcesPath, "als.als")
    return os.execute("/usr/bin/open " .. strQuote(project)) == true
end

function cheatmenu()
    local button, enteredcheat = hs.dialog.textPrompt(
        L("cheat_title"),
        L("cheat_prompt"),
        "",
        L("btn_ok"),
        L("btn_cancel")
    )
    enteredcheat = enteredcheat or ""  -- textPrompt can return nil for the value
    enteredcheat = enteredcheat:gsub([[.*(.*)%(%"]], "%1")
    enteredcheat = enteredcheat:gsub([[(.*)%".*]], "%1")
    enteredcheat = enteredcheat:lower()
    if button == L("btn_cancel") then
        return false
    elseif button == L("btn_ok") then
        if enteredcheat == "" then
            return false
        elseif enteredcheat == "gaster" then
            os.exit()
        elseif enteredcheat == "collab bro" or enteredcheat == "als" or enteredcheat == "adg" then
            if not HSMakeQuery(programName, L("sample_open_query")) then return false end
            if prepareSample() then return true end
            HSMakeAlert(programName, L("sample_open_failed"), true, "warning")
            return false

        elseif enteredcheat == "303" or enteredcheat == "sylenth" then
            HSPlayAudioFile(strJoinPaths(BundleResourceAssetsPath, "arp303.mp3"), "thank you for trying this demo")

        elseif enteredcheat == "image line" or enteredcheat == "fl studio" then
            HSPlayAudioFile(strJoinPaths(BundleResourceAssetsPath, "flstudio.mp3"))

        elseif enteredcheat == "ghost" or enteredcheat == "ilwag" or enteredcheat == "lvghst" then
            HSPlayAudioFile(strJoinPaths(BundleResourceAssetsPath, "lvghst.mp3"))

        elseif enteredcheat == "live enhancement sweet" or enteredcheat == "les" or enteredcheat == "sweet" then
            HSPlayAudioFile(strJoinPaths(BundleResourceAssetsPath, "LES_vox.wav"))

        elseif enteredcheat == "yo twitter" or enteredcheat == "twitter" then
            HSPlayAudioFile(strJoinPaths(BundleResourceAssetsPath, "yotwitter.mp3"))
            hs.osascript.applescript([[open location "https://twitter.com/aevitunes"
      open location "https://twitter.com/sylvianyeah"
      open location "https://twitter.com/DylanTallchief"
      open location "https://twitter.com/nyteout"
      open location "https://twitter.com/InvertedSilence"
      open location "https://twitter.com/FalseProdigyUS"
      open location "https://twitter.com/DirectOfficial"]])

        elseif enteredcheat == "owo" or enteredcheat == "uwu" or enteredcheat == "what's this" or enteredcheat == "what" then
            HSMakeAlert(programName, [[owowowowoowoowowowoo what's this????????? ^^ nya?]])

        elseif enteredcheat == "subscribe to dylan tallchief" or enteredcheat == "#dylongang" or enteredcheat ==
            "dylan tallchief" or enteredcheat == "dylantallchief" then
            hs.osascript.applescript([[open location "https://www.youtube.com/c/DylanTallchief?sub_confirmation=1"]])
        end
    end
end

function cheats()
    -- This is the function for the cheats menu. I didn't recreate all of the cheets from the windows version, but I did recreate some of them.
    -- it needs to be up here, because it's used in the reloadLES() routine. Functions need to be declared before they're used.

    if _G.enabledebug == 1 then
        -- Stop the previous tap before replacing it; cheats() runs on every
        -- reloadLES(), so without this each debug reload leaked an eventtap (#47).
        if dingodango then dingodango:stop() end
        local down1, down2 = false, true
        local press1, press2
        -- this "dingodango" thing keeps track of the user doubletapping both shift keys. cheatmenu() is run when you do.
        dingodango = hs.eventtap.new({hs.eventtap.event.types.flagsChanged, hs.eventtap.event.types.keyDown},
            function(e)
                local flag = e:rawFlags()
                if flag == 131334 and down1 == false and down2 == true then
                    print("doubleshift press 1")
                    press1 = hs.timer.secondsSinceEpoch()
                    down1 = true
                    down2 = false
                    if press2 ~= nil then
                        if (press1 - press2) < 0.2 then
                            cheatmenu()
                        end
                    end
                elseif flag == 131334 and down1 == true and down2 == false then
                    print("doubleshift press 2")
                    press2 = hs.timer.secondsSinceEpoch()
                    down1 = false
                    down2 = true
                    if (press2 - press1) < 0.2 then
                        cheatmenu()
                    end
                end
            end):start()
    else
        if dingodango then
            dingodango:stop()
        end
    end
end

-----------------
--  Reloading  --
-----------------

local WATCH_LABEL = "org.les.watch.live"

local function updateWatchAgent(enabled)
    local directory = os.getenv("HOME") .. "/Library/LaunchAgents"
    local path = directory .. "/" .. WATCH_LABEL .. ".plist"
    local attrs = hs.fs.symlinkAttributes(path)
    if attrs and (attrs.mode ~= "file" or (attrs.nlink or 1) ~= 1) then return false end
    if not attrs and not enabled then return true end
    local existing = attrs and hs.plist.read(path)
    local args = type(existing) == "table" and existing.ProgramArguments
    if attrs then
        if type(args) ~= "table" or #args ~= 2 or existing.Label ~= WATCH_LABEL then return false end
        if type(args[1]) ~= "string" or type(args[2]) ~= "string" then return false end
        local function owned(app)
            return app and (app == BundlePath or app:match("/Live Enhancement Suite Custom%.app$"))
        end
        local old = args[1] == "/bin/bash" and owned(args[2]:match("^(/.*%.app)/Contents/Resources/extensions/hs/les/assets/watch_live_launch%.sh$"))
        local current = args[2] == "--watch-live" and owned(args[1]:match("^(/.*%.app)/Contents/Frameworks/hs/hs$"))
        if not old and not current then return false end
    end
    local function loaded()
        return os.execute("/bin/launchctl list " .. WATCH_LABEL .. " >/dev/null 2>&1") == true
    end
    local function stop()
        if not loaded() then return true end
        return os.execute("/bin/launchctl unload " .. strQuote(path)) == true and not loaded()
    end
    if not enabled then
        return stop() and os.remove(path) == true
    end
    local executable = BundlePath .. "/Contents/Frameworks/hs/hs"
    local matches = type(args) == "table" and args[1] == executable and args[2] == "--watch-live"
        and existing.Label == WATCH_LABEL and existing.KeepAlive == true and existing.RunAtLoad == true
        and not existing.StandardOutPath and not existing.StandardErrorPath
    if matches and loaded() then return true end
    if not matches then
        local content = hs.plist.writeString({
            Label = WATCH_LABEL, ProgramArguments = {executable, "--watch-live"},
            RunAtLoad = true, KeepAlive = true,
        })
        if type(content) ~= "string" or not ShellCreateDirectory(directory) then return false end
        -- Never replace the file while launchd could still be running its
        -- previous command. On a failed load the next reload retries the new one.
        if attrs and not stop() then return false end
        if not ShellOverwriteFile(content, path) then return false end
    end
    return os.execute("/bin/launchctl load " .. strQuote(path)) == true and loaded()
end

local function tryMenuStep(name, step)
    local ok, result = pcall(step)
    if ok and result ~= false then return true end
    print("[LES] menu update failed: " .. name)
    return false
end

function reloadLES()
    -- this function is the heart of the program, reloadLES() (re)builds all of the user configuration.
    -- this is nescesary because restarting hammerspoon is frustratingly slow compared to restarting ahk; so instead I'm manually clearing and rewriting everything when you hit "reload".
    -- reloadLES() is also run a single time on startup to build everything for the first time, standardizing the routine.
    -- all of the functions used here are explained in detail up above.

    -- Do not destroy the working menus or apply startup preferences until the
    -- settings file has been read and initialized successfully.
    if settingsManager:init() == false then
        print("reloadLES(): settings initialization failed; keeping current menus")
        return false, "settings"
    end
    if testmenuconfig() == false then return false end
    if settingsManager:parse() == false then return false, "preferences" end
    settingsManager:map()
    if type(resetVstWindowState) == "function" then resetVstWindowState() end
    if type(_G.refreshPianoShortcut) == "function" then _G.refreshPianoShortcut() end
    -- rebuildRcMenu releases the old pair only after both replacements exist.
    clearcategories()
    -- Guard buildPluginMenu so one malformed menuconfig line cannot abort
    -- the rest of reloadLES() (menu bar, startup daemon, watch agent, etc.).
    local okBuild = tryMenuStep("buildPluginMenu", buildPluginMenu)
    local okBar = tryMenuStep("buildMenuBar", buildMenuBar)
    local okRc = okBuild and tryMenuStep("rebuildRcMenu", rebuildRcMenu)
    -- hs.autoLaunch manages this bundle directly. The legacy LaunchAgent
    -- referred to a different, non-Custom bundle and is not a second login item.
    local wanted = _G.addtostartup == 1
    local loginOK = hs.autoLaunch() == wanted or hs.autoLaunch(wanted) == wanted
    local watchOK = updateWatchAgent(_G.launchwithlive == 1)
    cheats()
    if not loginOK or not watchOK then
        print("[startup] could not apply login item or Live watcher")
        return false, "startup"
    end
    if not okBar or not okRc then return false, "menu" end
    return true
end

function quickreload()
    if testmenuconfig() == false then return false end
    -- this quickreload function is used by the dynamicreload feature. The function is executed right before opening the plugin menu, causing the contents to refresh automatically.
    -- it's shorter, smaller, and thus lighter than the full fat reloadLES() function (which became kind of bloaty over time).
    clearcategories()
    return tryMenuStep("buildPluginMenu", buildPluginMenu)
        and tryMenuStep("rebuildRcMenu", rebuildRcMenu)
end

function InstallInsertWhere()
    if HSMakeQuery(programName, L("insertwhere_query")) == true then
        HSMakeAlert(programName, L("insertwhere_location_alert"), true)
        local extractLocation = hs.dialog.chooseFileOrFolder(L("insertwhere_folder_dialog"),
            "~/Music/Ableton", false, true, false)
        if not extractLocation then return end
        local directory = extractLocation["1"]
        local name = "InsertWhere.amxd"
        if type(directory) ~= "string" or directory:sub(1, 1) ~= "/" then
            return HSMakeAlert(programName, L("insertwhere_failed"), true, "warning")
        end
        local destination = strJoinPaths(directory, name)
        if hs.fs.symlinkAttributes(destination) and not HSMakeQuery(programName, L("insertwhere_replace")) then return end
        if not ShellCopy(strJoinPaths(BundleResourceAssetsPath, name), destination) then
            return HSMakeAlert(programName, L("insertwhere_failed"), true, "warning")
        end
        HSMakeAlert(programName, L("insertwhere_success"), true)
    end
end
