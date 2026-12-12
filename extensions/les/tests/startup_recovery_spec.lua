-- SPDX-License-Identifier: MIT
-- Exercise the real startup and restore paths without touching TCC or a user home.
package.path = package.path .. ";extensions/les/?.lua"

local function sandbox(options)
    local files = {
        ["/data/resources/version.txt"] = options.version or "dill",
        ["/data/resources/strict.txt"] = "existing",
        ["/data/init.lua"] = "user script",
        ["/data/menuconfig.ini"] = options.menu,
        ["/app/assets/menuconfig.ini"] = "default menu",
        ["/app/jumpstart.lua"] = "bundled script",
    }
    local actions, alerts = {}, {}
    local function noop() end
    local function record(s) actions[#actions + 1] = s end
    local function join(a,b) return a .. "/" .. b end
    local function open(path)
        if options.denied and path == "/data/menuconfig.ini" then return nil, "unreadable", 13 end
        if not files[path] then return nil, "missing", 2 end
        return {close = function() return true end, read = function() return files[path] end,
                lines = function() return files[path]:gmatch("[^\n]+") end}
    end
    local env = setmetatable({
        _G = {checksanity=0}, require = require, print = noop, programName = "Test",
        programBundle = "test.les", programVersion = "dill", ScriptUserPath = "/data",
        BundleResourcePath = "/app", ScriptUserResourcesPath = "/data/resources",
        VersionFile = "version.txt", StrictTimeModifier = "strict.txt", FirstRun = "firstrun.txt",
        MenuConfigFile = "menuconfig.ini", PATH_DELIMITER = "/", strJoinPaths = join,
        GetDataPath = function(p) return join("/data",p) end,
        GetBundleAssetsPath = function(p) return join("/app/assets",p) end,
        strQuote = function(s) return s end,
        L = function(k) return k == "accessibility_alert" and "%s: %s" or k end,
        HSMakeAlert = function(_, text) alerts[#alerts+1] = text end,
        HSMakeQuery = function() return not options.cancel end,
        panicExit = function(text) alerts[#alerts+1] = text end,
        io = {open=open, close=function(f) return f:close() end},
        ioIsFilePresent = function(p) return open(p) ~= nil end,
        ShellExec = function(cmd) record(cmd);return {stdout = "12.6.8"} end,
        ShellCopy = function(from, to)
            if not files[from] or options.copyFails then return false end
            if to:sub(-1) == "/" then to = to .. from:match("[^/]+$") end
            files[to] = files[from]
            return true
        end,
        ShellCreateDirectory = function() return true end,
        ShellCreateEmptyFile = function(path) files[path] = "";return true end,
        ShellOverwriteFile = function(data,path) files[path] = data;return true end,
        os = {execute = record, exit = function() record("exit") end},
        hs = { processInfo = {bundleID="test.les"}, dockIcon=noop,menuIcon=noop, uploadCrashData=noop,
            openConsoleOnDockClick=noop, automaticallyCheckForUpdates=noop, reload=function() record("reload") end,
            host = {operatingSystemVersion=function() return {major=options.major,minor=6} end},
            fs = {symlinkAttributes=function(p) if files[p] then return {mode="file"} end end},
            osascript = {applescript=record},accessibilityState=function() return not options.noAccess end,
            application={enableSpotlightForNameSearches=noop,find=function()return {allWindows=noop}end}},
        settingsManager={init=function()return true end,parse=noop,map=noop},
    }, {__index=_G})
    env.require = function(name)
        if name:match("^util%.") then return require(name) end
        return {}
    end
    assert(loadfile("extensions/les/menus/plugin.lua","t",env))()
    assert(loadfile("extensions/les/module.lua","t",env))()
    return env, files, actions, alerts
end

describe("startup and menu recovery", function()
    it("does not mark first run complete or apply a retained login opt-in after a failed opt-out", function()
        local env, files, _, alerts = sandbox({cancel=true, menu="customized"})
        env.require = function(name) if name == "util.backupname" then return require(name) end end
        assert(loadfile("extensions/les/settings.lua","t",env))()
        env.settingsManager.init = function() return true end
        env.settingsManager.addtostartup.value = 1
        env.settingsManager.pianorollmacro.value = "1"
        env.hs.keycodes = {map={["1"]=18}}
        env.settingsManager.writeVal = function(_, key, value)
            assert.are.equal("addtostartup", key)
            assert.are.equal("0", value)
            return false
        end
        assert.is_false(env.module:init())
        assert.is_nil(files["/data/resources/firstrun.txt"])
        assert.is_nil(env._G.addtostartup)
        assert.are.equal("settings_write_failed_alert", alerts[1])
    end)

    it("keeps an unknown shortcut disabled after repeated loads and never opens the raw settings", function()
        local env, files, actions, alerts = sandbox({})
        files["/data/resources/firstrun.txt"] = ""
        env.ShellNSOpen = function() actions[#actions+1]="open" end
        env.hs.keycodes = {map={["1"]=18}}
        assert(loadfile("extensions/les/settings.lua","t",env))()
        for _ = 1, 2 do
            env.settingsManager.pianorollmacro.value = "unknown"
            env.settingsManager:parse()
            env.settingsManager:map()
            assert.is_true(env._G.nomacro)
            assert.is_nil(env._G.pianorollmacro)
        end
        assert.are.same({},actions)
        assert.are.same({"settings_pianoroll_error"},alerts)
        env.settingsManager.pianorollmacro.value = "1"
        env.settingsManager:parse()
        env.settingsManager:map()
        assert.is_false(env._G.nomacro)
        assert.are.equal(18,env._G.pianorollmacro)
    end)

    it("retains a restored menu, strict flag and a user script after a version change", function()
        local env, files, actions = sandbox({menu="customized", version="earlier"})
        env.module:init()
        assert.are.equal("customized",files["/data/menuconfig.ini"])
        assert.are.equal("user script",files["/data/init.lua"])
        assert.are.equal("existing",files["/data/resources/strict.txt"])
        assert.are.equal("dill",files["/data/resources/version.txt"])
        assert.are.equal("",files["/data/resources/firstrun.txt"])
        assert.are.same({},actions)
    end)

    it("installs the asset when genuinely missing and repeats safely", function()
        local env, files = sandbox({})
        env.module:init()
        assert.are.equal("default menu",files["/data/menuconfig.ini"])
        files["/data/menuconfig.ini"] = "edited"
        env.module:init()
        assert.are.equal("edited",files["/data/menuconfig.ini"])
    end)

    it("does not mark an incomplete first run as successful", function()
        local env, files = sandbox({copyFails=true})
        assert.is_false(env.module:init())
        assert.is_nil(files["/data/resources/firstrun.txt"])
    end)

    it("does not overwrite unreadable configuration", function()
        local env, files = sandbox({denied=true,menu="customized"})
        assert.is_false(env.module:init())
        assert.are.equal("customized",files["/data/menuconfig.ini"])
        assert.is_nil(files["/data/resources/firstrun.txt"])
    end)

    it("restores from assets, not the root of the extension", function()
        local env, files = sandbox({})
        assert.is_true(env.testmenuconfig())
        assert.are.equal("default menu",files["/data/menuconfig.ini"])
    end)

    it("can cancel restoration without terminating LES", function()
        local env, files, actions = sandbox({cancel=true})
        assert.is_false(env.testmenuconfig())
        assert.are.same({},actions)
        assert.is_nil(files["/data/menuconfig.ini"])
    end)

    for _, version in ipairs({12,13,27}) do
        it("guides macOS "..version.." users without resetting an Accessibility denial", function()
            local env, _, actions, alerts = sandbox({noAccess=true,major=version})
            env.module:init()
            assert.is_nil(table.concat(actions," "):find("tccutil",1,true))
            assert.are.equal("Test: accessibility_system_" .. (version==12 and "preferences" or "settings"),alerts[1])
            assert.are.equal("exit",actions[#actions])
        end)
    end
end)

describe("startup compatibility checks", function()
    local function start(major, options)
        local env, _, _, alerts = sandbox({major=major, menu="customized"})
        assert(loadfile("extensions/les/globals/constants.lua","t",env))()
        assert(loadfile("extensions/les/proccom.lua","t",env))()
        env.hs.processInfo.bundleID = env.programBundle
        env._G.checksanity = 1
        local locale = require("util.locale")
        env.L = function(k) return locale.translate(k, options.language or "ja") end
        local path = options.path or "/Fixture/Music.app"
        env.getLiveHsAppObj = function()
            if not options.stopped then return {path=function() return path end} end
        end
        env.hs.application.pathForBundleID = function(bundle)
            assert.are.equal("com.ableton.live",bundle)
            return path
        end
        local present = env.ioIsFilePresent
        env.ioIsFilePresent = function(p) return p == path.."/Contents/Info.plist" or present(p) end
        env.hs.plist = {read=function(p)
            assert.are.equal(path.."/Contents/Info.plist", p)
            return {CFBundleShortVersionString=options.version, CFBundleVersion=options.build}
        end}
        local queries, writes = 0, 0
        env.HSMakeQuery = function() queries=queries+1; return options.accept == true end
        env.settingsManager.writeVal = function() writes=writes+1; return false end
        assert.is_true(env.module:init())
        return alerts, queries, writes
    end

    it("does not ask to disable checks on the published platform boundaries", function()
        for _, versions in ipairs({{12,"9.7"},{26,"11.2"},{27,"12.4.7"}}) do
            local alerts, queries, writes = start(versions[1], {version=versions[2]})
            assert.are.same({},alerts)
            assert.are.equal(0, queries)
            assert.are.equal(0, writes)
        end
    end)

    it("warns on out-of-range systems without doubling the OS label or changing preferences", function()
        for _, major in ipairs({11,28}) do
            local alerts, queries, writes = start(major, {version="12.4"})
            assert.are.equal(1,#alerts)
            assert.matches("macOS "..major, alerts[1], 1, true)
            assert.is_nil(alerts[1]:find("macOS macOS", 1, true))
            assert.are.equal(1, queries)
            assert.are.equal(0, writes)
        end
    end)

    it("reports the Live version and the Custom issue tracker in both languages", function()
        for _, language in ipairs({"ja","en"}) do
            local alerts, queries = start(26, {version="13.0",language=language})
            assert.are.equal(1,#alerts)
            assert.matches("Live 13",alerts[1],1,true)
            assert.matches("bassmicrobe/LESforMacOSCustom/issues",alerts[1],1,true)
            assert.is_nil(alerts[1]:find("macOS Live",1,true))
            assert.are.equal(1, queries)
        end
    end)

    it("recognizes a registered, non-running Live outside the Suite directory", function()
        local alerts = start(26, {stopped=true,version="12.4.7"})
        assert.are.same({},alerts)
    end)

    it("handles malformed version metadata without aborting initialization", function()
        local alerts = start(26, {version="unknown",build=12})
        assert.are.same({}, alerts)
        local unknown = start(26, {version=false})
        assert.are.equal(1, #unknown)
        assert.matches("不明", unknown[1], 1, true)
    end)

    it("reports a failed preference write when disabling version alerts", function()
        local alerts, _, writes = start(28, {version="12",accept=true})
        assert.are.equal(1, writes)
        assert.are.equal(2,#alerts)
        assert.matches("書き込めません",alerts[2],1,true)
    end)
end)
