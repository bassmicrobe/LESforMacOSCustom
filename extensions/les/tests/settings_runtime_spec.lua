-- SPDX-License-Identifier: MIT

local function reloadHarness(initResult)
    local events = {}
    local function record(name)
        return function() events[#events + 1] = name end
    end
    local pluginMenu = { delete = record("delete plugin menu") }
    local pianoMenu = { delete = record("delete piano menu") }
    local environment = setmetatable({
        _G = { addtostartup = 0, launchwithlive = 0 },
        pluginMenu = pluginMenu,
        pianoMenu = pianoMenu,
        BundleResourcePath = "/test/LES",
        BundlePath = "/Applications/Live Enhancement Suite Custom.app",
        settingsManager = {
            init = function() events[#events + 1] = "init"; return initResult end,
            parse = record("parse"),
            map = record("map"),
        },
        clearcategories = record("clear categories"),
        testmenuconfig = record("validate menu"),
        buildPluginMenu = record("build plugin menu"),
        buildMenuBar = record("build menu bar"),
        rebuildRcMenu = record("rebuild right click menu"),
        strQuote = function(value) return value end,
        hs = { autoLaunch = function() record("auto launch")(); return false end,
               fs = {symlinkAttributes = function() return nil end} },
        os = { getenv = function() return "/test/home" end, execute = record("launchctl"), remove = record("remove") },
        print = function() end,
    }, { __index = _G })
    assert(loadfile("extensions/les/lifecycle/reload.lua", "t", environment))()
    environment.cheats = record("cheats")
    return environment, events, pluginMenu, pianoMenu
end

describe("settings runtime failure boundaries", function()
    it("keeps the current language and warns when a menu preference cannot be saved", function()
        local env, events = reloadHarness(true)
        env.L = function(key) return key end
        env._G.uiLanguage = "ja"
        env.settingsManager.writeVal = function() return false end
        env.HSMakeAlert = function(_, message) events[#events + 1] = message end
        assert(loadfile("extensions/les/menus/bar.lua", "t", env))()
        for _, entry in ipairs(env.getMenuBar()) do
            if entry.title == "menu_language" then entry.fn() end
        end
        assert.are.equal("ja", env._G.uiLanguage)
        assert.are.same({"settings_write_failed_alert"}, events)
    end)

    it("keeps running menus intact and skips all apply side effects when settings cannot load", function()
        local environment, events, pluginMenu, pianoMenu = reloadHarness(false)
        assert.is_false(environment.reloadLES())
        assert.are.same({ "init" }, events)
        assert.are.equal(pluginMenu, environment.pluginMenu)
        assert.are.equal(pianoMenu, environment.pianoMenu)
    end)

    it("keeps the current menus when an initial preference write fails on reload", function()
        local env, events, plugin, piano = reloadHarness(true)
        env.settingsManager.parse = function() return false end
        assert.is_false(env.reloadLES())
        assert.are.equal(plugin, env.pluginMenu)
        assert.are.equal(piano, env.pianoMenu)
        assert.are.same({"init","validate menu"}, events)
    end)

    it("applies settings without destroying old popups before their replacements are ready", function()
        local environment, events = reloadHarness(true)
        assert.is_not_false(environment.reloadLES())
        assert.are.same({
            "init", "validate menu", "parse", "map", "clear categories",
            "build plugin menu", "build menu bar", "rebuild right click menu",
            "auto launch", "cheats",
        }, events)
    end)

    it("preserves live menus on both reload paths if menu restoration cannot finish", function()
        local env, events, pluginMenu, pianoMenu = reloadHarness(true)
        env.testmenuconfig = function() return false end
        assert.is_false(env.reloadLES())
        assert.is_false(env.quickreload())
        assert.are.same({ "init" }, events)
        assert.are.equal(pluginMenu, env.pluginMenu)
        assert.are.equal(pianoMenu, env.pianoMenu)
    end)

    for _, step in ipairs({"buildPluginMenu", "buildMenuBar", "rebuildRcMenu"}) do
        it("does not report full runtime application when " .. step .. " refuses the update", function()
            local env, _, plugin, piano = reloadHarness(true)
            env[step] = function() return false end
            local ok, reason = env.reloadLES()
            assert.is_false(ok)
            assert.are.equal("menu", reason)
            if step ~= "buildMenuBar" then
                assert.are.equal(plugin, env.pluginMenu)
                assert.are.equal(piano, env.pianoMenu)
                assert.is_false(env.quickreload())
                assert.are.equal(plugin, env.pluginMenu)
                assert.are.equal(piano, env.pianoMenu)
            end
        end)
    end

    it("reports an unaccepted login preference instead of reporting full success", function()
        local env = reloadHarness(true)
        env._G.addtostartup = 1
        local ok, reason = env.reloadLES()
        assert.is_false(ok)
        assert.are.equal("startup", reason)
    end)

    it("does not register a watcher when the LaunchAgent file cannot be saved", function()
        local env = reloadHarness(true)
        env._G.launchwithlive = 1
        env.hs.plist = {writeString=function()return "<plist/>" end}
        env.ShellCreateDirectory = function()return true end
        env.ShellOverwriteFile = function()return false end
        env.io = {open=function()return nil, "denied", 13 end}
        local ran = false
        env.os.execute = function() ran = true;return true end
        local ok, reason = env.reloadLES()
        assert.is_false(ok)
        assert.are.equal("startup", reason)
        assert.is_false(ran)
    end)

    it("refuses to replace or delete an unrelated LaunchAgent at the same path", function()
        local env = reloadHarness(true)
        env.hs.fs.symlinkAttributes = function() return {mode = "file"} end
        env.hs.plist = {read = function()
            return {Label = "org.les.watch.live", ProgramArguments = {"/bin/other"}}
        end}
        local removed = false
        env.os.remove = function() removed = true; return true end
        assert.is_false(env.reloadLES())
        assert.is_false(removed)
    end)

    it("leaves a different app's helper and the old file intact on failed migration", function()
        local env = reloadHarness(true)
        local existing = {Label="org.les.watch.live",ProgramArguments={"/Applications/Other.app/Contents/Frameworks/hs/hs","--watch-live"}}
        env.hs.fs.symlinkAttributes = function() return {mode="file"} end
        env.hs.plist = {read=function() return existing end,writeString=function() return "new" end}
        local changed = false
        env.os.remove = function() changed=true; return true end
        env.ShellCreateDirectory = function() return true end
        env.ShellOverwriteFile = function() changed=true; return true end
        env.os.execute = function(cmd) return cmd:match(" list ") ~= nil end
        assert.is_false(env.reloadLES())
        assert.is_false(changed)
        existing.ProgramArguments = {"/bin/bash",env.BundlePath.."/Contents/Resources/extensions/hs/les/assets/watch_live_launch.sh"}
        env._G.launchwithlive = 1
        assert.is_false(env.reloadLES())
        assert.is_false(changed)
    end)

    it("migrates only the LES watcher and keeps a running matching agent intact", function()
        local env = reloadHarness(true)
        env.BundleResourcePath = "/test/日本語 & LES"
        local payload, loaded, loads = {Label="org.les.watch.live",RunAtLoad=true,KeepAlive=true,
            ProgramArguments={"/bin/bash",env.BundlePath.."/Contents/Resources/extensions/hs/les/assets/watch_live_launch.sh"}}, true, 0
        local pending
        env.hs.fs.symlinkAttributes = function() if payload then return {mode="file"} end end
        env.hs.plist = {
            writeString = function(t) pending=t; return t.Label end,
            read = function() return payload end,
        }
        env.ShellCreateDirectory = function() return true end
        env.ShellOverwriteFile = function()
            payload = pending
            return true
        end
        env.os.execute = function(command)
            assert.matches("org.les.watch.live",command,1,true)
            if command:match(" list ") then return loaded end
            if command:match(" unload ") then loaded = false; return true end
            assert.matches(" load ",command)
            loads,loaded = loads+1,true
            return true
        end
        env.os.remove = function() payload=nil;return true end
        env._G.launchwithlive = 1
        assert.is_true(env.reloadLES())
        assert.is_true(loaded)
        assert.same({env.BundlePath.."/Contents/Frameworks/hs/hs","--watch-live"},payload.ProgramArguments)
        assert.is_nil(payload.StartInterval)
        assert.is_nil(payload.StandardOutPath)
        assert.is_true(env.reloadLES())
        assert.are.equal(1,loads)
        env.BundlePath = "/test/日本語 & LES/Live Enhancement Suite Custom.app"
        assert.is_true(env.reloadLES())
        assert.are.equal(2,loads)
        assert.are.equal(env.BundlePath.."/Contents/Frameworks/hs/hs",payload.ProgramArguments[1])
        env._G.launchwithlive = 0
        assert.is_true(env.reloadLES())
        assert.is_false(loaded)
        assert.is_nil(payload)
    end)

    it("reports startup settings failure before parsing or mapping incomplete configuration", function()
        local events = {}
        local function noop() end
        local environment = setmetatable({
            require = function() return {} end,
            programName = "LES Test",
            programBundle = "test.les",
            L = function(key) return key end,
            ShellExec = function() return { stdout = "26.0" } end,
            panicExit = function(reason) events[#events + 1] = reason end,
            settingsManager = {
                init = function() return false end,
                parse = function() events[#events + 1] = "parse" end,
                map = function() events[#events + 1] = "map" end,
            },
            hs = {
                processInfo = { bundleID = "test.les" },
                dockIcon = noop, menuIcon = noop, uploadCrashData = noop, openConsoleOnDockClick = noop,
                automaticallyCheckForUpdates = noop, accessibilityState = function() return true end,
                application = {
                    enableSpotlightForNameSearches = noop,
                    find = function() return { allWindows = function() return {} end } end,
                },
            },
        }, { __index = _G })
        assert(loadfile("extensions/les/module.lua", "t", environment))()
        assert.is_false(environment.module:init())
        assert.are.same({ "settings_load_failed" }, events)
    end)
end)
