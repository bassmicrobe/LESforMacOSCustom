--  SPDX-License-Identifier: MIT

local SOURCE_PATH = "extensions/les/menus/menuconfiggui.lua"
local FIXTURE_DIR = "/tmp/les_menuconfiggui_lifecycle_tests"
local FIXTURE_PATH = FIXTURE_DIR .. "/menuconfig.ini"
package.path = package.path .. ";extensions/les/?.lua"

local function writeFixture(content)
    assert(os.execute("mkdir -p " .. FIXTURE_DIR))
    local file = assert(io.open(FIXTURE_PATH, "w"))
    assert(file:write(content or '/Effects\nDelay\n"Delay"\n\nEnd\n'))
    assert(file:close())
end

local function readFixture()
    local file = assert(io.open(FIXTURE_PATH, "r"))
    local content = assert(file:read("*a"))
    assert(file:close())
    return content
end

local function createHarness(options)
    options = options or {}
    writeFixture(options.content)
    local alerts = {}

    local scheduled = {}
    local webviews = {}
    local userContentCallbacks = {}
    local liveBuildCalls = 0
    local liveRefreshCalls = 0
    local scanCallbacks = {}
    local directoryState = {}
    local iterated = false

    local decodedMessage = options.message or {
        action = "save",
        data = {
            categories = {
                { name = "Effects", plugins = { { name = "Delay", query = "Delay" } } },
            },
            nocategory = {},
        },
    }

    local hsMock = {
        fs = options.fs or {dir = function()
            return function(state)
                assert.are.equal(directoryState, state)
                iterated = true
                return nil
            end, directoryState
        end},
        json = {
            decode = function()
                if options.decodeError then error("Invalid JSON") end
                return decodedMessage
            end,
        },
        screen = {
            mainScreen = function()
                return { frame = function() return { x = 0, y = 0, w = 1440, h = 900 } end }
            end,
        },
        timer = {
            secondsSinceEpoch = function() return 123 end,
            doAfter = function(delay, callback)
                scheduled[#scheduled + 1] = { delay = delay, callback = callback }
                return scheduled[#scheduled]
            end,
        },
        webview = {
            usercontent = {
                new = function()
                    local userContent = {}
                    function userContent:setCallback(callback)
                        userContentCallbacks[#userContentCallbacks + 1] = callback
                        return self
                    end
                    return userContent
                end,
            },
        },
    }

    hsMock.webview.new = function()
        local nativeWindow = { focusCount = 0 }
        function nativeWindow:focus()
            self.focusCount = self.focusCount + 1
            return true
        end

        local webview = {
            bringCount = 0,
            deleted = false,
            evaluatedScripts = {},
            nativeWindow = nativeWindow,
        }
        local function chain() return webview end
        webview.deleteOnClose = chain
        webview.windowStyle = chain
        function webview:windowTitle(value) self.title = value return self end
        webview.allowTextEntry = chain
        function webview:html(value) self.htmlValue = value return self end
        function webview:navigationCallback(callback) self.navigation = callback return self end
        webview.show = chain
        function webview:bringToFront()
            self.bringCount = self.bringCount + 1
            return self
        end
        function webview:delete()
            self.deleted = true
            return self
        end
        function webview:evaluateJavaScript(script)
            self.evaluatedScripts[#self.evaluatedScripts + 1] = script
            return self
        end
        function webview:hswindow() return self.nativeWindow end
        function webview:windowCallback(callback)
            self.closeCallback = callback
            return self
        end
        webviews[#webviews + 1] = webview
        return webview
    end

    local locale = require("util.locale")
    local environment
    environment = setmetatable({
        _G = false,
        hs = hsMock,
        ScriptUserPath = FIXTURE_DIR,
        programName = "LES Test",
        HSMakeAlert = function(_, message) alerts[#alerts + 1] = message end,
        ShellCopy = options.copy or function() return not options.backupFails end,
        ioIsFilePresent = function() return options.existingMenuConfig == true or options.backupFails == true or options.backupExists == true end,
        io = {open = function(path, mode)
            if path == FIXTURE_PATH and mode == "r" and options.unreadable then return nil, "permission denied", 13 end
            if options.writeFails and path == FIXTURE_PATH .. ".tmp" and mode == "w" then
                local file = assert(io.open(path, mode))
                return {write = function() return nil, "disk full" end, close = function() return file:close() end}
            end
            return io.open(path, mode)
        end},
        strJoinPaths = function(left, right) return left .. "/" .. right end,
        buildPluginMenu = function()
            liveBuildCalls = liveBuildCalls + 1
            if options.buildError then error(options.buildError) end
        end,
        rebuildRcMenu = function()
            liveRefreshCalls = liveRefreshCalls + 1
            if options.refreshError then error(options.refreshError) end
        end,
        print = function() end,
        uiLanguage = options.language or "ja",
        L = function(key) return locale.translate(key, options.language or "ja") end,
        require = function(name)
            if name == "util.windowframe" then
                return {
                    center = function(_, width, height)
                        return { x = 290, y = 130, w = width, h = height }
                    end,
                }
            end
            if name == "vst.scanner" then
                return {
                    scanVST3 = function() error("UI must not scan synchronously") end,
                    scanVST3Async = function(callback)
                        scanCallbacks[#scanCallbacks + 1] = callback
                        return true
                    end,
                }
            end
            return require(name)
        end,
    }, { __index = _G })
    environment._G = environment

    local chunk = assert(loadfile(SOURCE_PATH, "t", environment))
    chunk()

    return {
        environment = environment,
        alerts = alerts,
        scheduled = scheduled,
        webviews = webviews,
        scans = scanCallbacks,
        iterated = function() return iterated end,
        callback = function()
            local callback, view = userContentCallbacks[#userContentCallbacks], webviews[#webviews]
            return function(msg) callback({body = msg.body, webView = view, frameInfo = {mainFrame = true, securityOrigin = {protocol = "", host = ""}}}) end
        end,
        liveBuildCalls = function() return liveBuildCalls end,
        liveRefreshCalls = function() return liveRefreshCalls end,
    }
end

local function lastScript(webview)
    return webview.evaluatedScripts[#webview.evaluatedScripts] or ""
end

local function readSource()
    local file = assert(io.open(SOURCE_PATH, "r"))
    local source = assert(file:read("*a"))
    assert(file:close())
    return source
end

describe("menu configuration editor lifecycle", function()
    local backupPaths = {}

    after_each(function()
        for _, path in ipairs(backupPaths) do os.remove(path) end
        backupPaths = {}
    end)

    local function editFixture(source)
        local message = {action = "save"}
        local harness = createHarness({message = message, content = source})
        harness.environment.openMenuConfigGUI()
        local view = assert(harness.webviews[1])
        local literal = assert(view.htmlValue:match("var state=JSON.parse%('(.-)'%);"))
        message.data = assert(require("dkjson").decode((literal:gsub("\\\\", "\\"))))
        return message, function()
            harness.callback()({body = "save"})
            return lastScript(view)
        end, harness
    end

    local tree = '/Mix\nA\n"A"\n--\n; parked here\n//Tools\nB\n"B"\n..\nC\n"C"\n/nocategory\n—\nRoot\n"R"\nReadme\nEnd\n'

    it("retains folders, separators, comments, root rows and actions through edits and repeated saves by default", function()
        local msg, save = editFixture(tree)
        local cats = msg.data.categories
        local parent, child = cats[#cats-1], cats[#cats]
        child.name = "Dynamics"
        child.plugins[1].query = "comp vst"
        assert.matches("saveResult(true", save(), 1, true)
        local first = readFixture()
        local compact = first:gsub("\n+", "\n")
        assert.matches('/Mix\nA\n"A"\n--\n; parked here\n//Dynamics\nB\n"comp vst"\n..\nC\n"C"', compact, 1, true)
        assert.matches('/nocategory\n—\nRoot\n"R"\nReadme\nEnd', compact, 1, true)
        parent.name = "Other"
        assert.matches("saveResult(true", save(), 1, true)
        assert.matches('/Other\nA\n"A"\n--\n; parked here\n//Dynamics', readFixture():gsub("\n+", "\n"), 1, true)
    end)

    it("keeps same-named subfolders distinct across branches and moves a complete branch", function()
        local msg, save = editFixture('/A\n//FX\nOne\n"1"\n..\n/B\n//FX\nTwo\n"2"\n..\nEnd\n')
        local cats = msg.data.categories
        msg.data.categories = {cats[#cats-1], cats[#cats], cats[#cats-3], cats[#cats-2]}
        assert.matches("saveResult(true", save(), 1, true)
        local compact = readFixture():gsub("\n+", "\n")
        assert.matches('/B\n//FX\nTwo\n"2"\n..\n/A\n//FX\nOne\n"1"', compact, 1, true)
    end)

    it("does not pull remaining rows across dividers when an earlier row moves out", function()
        local msg, save = editFixture('/Parent\nA\n"A"\n--\nB\n"B"\n//Tools\nC\n"C"\n..\nD\n"D"\nEnd')
        local parent = msg.data.categories[1]
        msg.data.nocategory = {table.remove(parent.plugins, 1)}
        assert.matches("saveResult(true", save(), 1, true)
        local compact = readFixture():gsub("\n+", "\n")
        assert.matches('/Parent\n--\nB\n"B"\n//Tools\nC\n"C"\n..\nD\n"D"', compact, 1, true)
        assert.matches('/nocategory\nA\n"A"', compact, 1, true)
    end)

    it("refuses losing a branch or merging duplicate names even in flatten mode", function()
        local msg, save = editFixture('/A\n//FX\nOne\n"1"\n..\n/B\n//FX\nTwo\n"2"\n..\nEnd\n')
        local original = readFixture()
        msg.layout = "flatten"
        assert.matches("saveResult(false", save(), 1, true)
        assert.equal(original, readFixture())
        table.remove(msg.data.categories)
        assert.matches("saveResult(false", save(), 1, true)
        assert.equal(original, readFixture())
    end)

    it("requires an explicit flatten choice and refuses invalid modes and lost folder identities", function()
        local msg, save, h = editFixture(tree)
        msg.layout = "other"
        assert.matches("saveResult(false", save(), 1, true)
        assert.equal(tree, readFixture())
        msg.layout = "preserve"
        local cats = msg.data.categories
        local removed = table.remove(cats)
        assert.matches("saveResult(false", save(), 1, true)
        assert.equal(tree, readFixture())
        assert.equal(0, h.liveBuildCalls())
        cats[#cats+1] = removed
        msg.layout = "flatten"
        assert.matches("saveResult(true", save(), 1, true)
        assert.is_nil(readFixture():find("//Tools", 1, true))
        assert.is_nil(readFixture():find("\n--", 1, true))
        assert.matches('/Tools\nB\n"B"', readFixture(), 1, true)
    end)

    it("does not create a backup or write if the scanner holds the menu lock", function()
        local h = createHarness()
        local original = readFixture()
        local copies = 0
        h.environment.hs.fs.lock = function() return nil, "busy" end
        h.environment.ShellCopy = function() copies = copies + 1; return true end
        h.environment.openMenuConfigGUI()
        h.callback()({body="save"})
        assert.equal(original, readFixture())
        assert.equal(0, copies)
        assert.equal(0, h.liveBuildCalls())
    end)

    it("does not overwrite the original backup on two saves in the same second", function()
        local harness = createHarness()
        local env = harness.environment
        local copies = {}
        env.ShellCopy = function(_,destination)
            copies[destination] = readFixture()
            return true
        end
        env.hs.fs.symlinkAttributes = function(path)
            if copies[path] then return {mode="file"} end
        end
        local original = readFixture()
        env.openMenuConfigGUI()
        harness.callback()({body="save"})
        local first = readFixture()
        assert.are_not.equal(first,original)
        harness.callback()({body="save"})
        local saved = {}
        for _,body in pairs(copies) do saved[body] = true end
        assert.is_true(saved[original])
        assert.is_true(saved[first])
        assert.are.equal(2,harness.liveBuildCalls())
    end)

    it("keeps plugins appended to an existing category by a later scan", function()
        local message = {action = "save"}
        local harness = createHarness({message = message, content =
            '/Utility\nA\n"A"\n; added in scan\n/Utility\nB\n"B"\nEnd\n'})
        harness.environment.openMenuConfigGUI()
        local view = assert(harness.webviews[1])
        local literal = assert(view.htmlValue:match("var state=JSON.parse%('(.-)'%);"))
        message.data = assert(require("dkjson").decode((literal:gsub("\\\\", "\\"))))
        harness.callback()({body = "save"})
        assert.is_truthy(lastScript(view):find("saveResult(true", 1, true))
        local saved = readFixture()
        assert.matches('\nA\n"A"', saved)
        assert.matches('\nB\n"B"', saved)
        assert.are.equal(1, select(2, saved:gsub("/Utility\n", "")))
    end)

    it("keeps the shipped Readme action when editing the default menu", function()
        local f = assert(io.open("extensions/les/assets/menuconfig.ini"))
        local message = {action = "save"}
        local harness = createHarness({message = message, content = assert(f:read("*a"))})
        assert(f:close())
        harness.environment.openMenuConfigGUI()
        local view = assert(harness.webviews[1])
        local literal = assert(view.htmlValue:match("var state=JSON.parse%('(.-)'%);"))
        message.data = assert(require("dkjson").decode((literal:gsub("\\\\", "\\"))))
        harness.callback()({body = "save"})
        assert.is_truthy(lastScript(view):find("saveResult(true", 1, true))
        assert.matches("\nReadme\n", readFixture())
    end)

    it("shows the bundled unquoted pairs and preserves search modifiers on a save and reopen", function()
        local message = {action = "save"}
        local harness = createHarness({message = message, content =
            '/制作 🎧\r\nテスト音源\r\nテスト音源 vst\r\nリバーブ\r\n"Reverb"\r\nPitch\r\n"Pitch" midi\r\nEnd ; footer\r\n'})
        local function openAndRead()
            harness.environment.openMenuConfigGUI()
            local view = harness.webviews[#harness.webviews]
            local literal = assert(view.htmlValue:match("var state=JSON.parse%('(.-)'%);"))
            return (require("dkjson").decode((literal:gsub("\\\\", "\\"))))
        end
        local initial = openAndRead()
        local category = initial.categories[#initial.categories]
        assert.are.same({
            {name = "テスト音源", query = "テスト音源 vst"},
            {name = "リバーブ", query = "Reverb"},
            {name = "Pitch", query = '"Pitch" midi'},
        }, category.plugins)
        message.data = initial
        harness.callback()({body = "save"})
        assert.is_truthy(lastScript(harness.webviews[1]):find("saveResult(true", 1, true))
        harness.webviews[1].closeCallback("closing")
        local reopened = openAndRead()
        assert.are.same(category, reopened.categories[#reopened.categories])
    end)

    it("does not offer a blank editor for an unreadable file", function()
        local harness = createHarness({unreadable = true})
        local original = readFixture()
        harness.environment.openMenuConfigGUI()
        assert.are.equal(0, #harness.webviews)
        assert.are.equal(1, #harness.alerts)
        assert.are.equal(original, readFixture())
    end)

    it("rejects replacing a newer file while allowing consecutive saves to its own version", function()
        local harness = createHarness()
        harness.environment.openMenuConfigGUI()
        local save = harness.callback()
        save({body = "save"})
        save({body = "save"})
        assert.are.equal(2, harness.liveBuildCalls())
        local newer = '/外部\nExample\n"Example"\nEnd\n'
        writeFixture(newer)
        save({body = "save"})
        assert.are.equal(newer, readFixture())
        assert.are.equal(2, harness.liveBuildCalls())
        assert.is_truthy(lastScript(harness.webviews[1]):find("変更", 1, true))
        assert.is_false(harness.webviews[1].deleted)
    end)

    it("ignores save and cancel messages from the previous window", function()
        local message = {action = "save", data = {categories = {}, nocategory = {}}}
        local harness = createHarness({message = message})
        harness.environment.openMenuConfigGUI()
        local previous = harness.callback()
        local original = readFixture()
        harness.webviews[1].closeCallback("closing")
        harness.environment.openMenuConfigGUI()
        previous({body = "save"})
        message.action = "cancel"
        previous({body = "cancel"})
        assert.are.equal(original, readFixture())
        assert.are.equal(0, harness.liveBuildCalls())
        assert.is_false(harness.webviews[2].deleted)
    end)
    it("shows the editor before scanning and updates only the plugin picker", function()
        local harness = createHarness()
        harness.environment.openMenuConfigGUI()
        local view = harness.webviews[1]
        assert.is_truthy(view.htmlValue:find("Ableton", 1, true))
        assert.are.equal(0, #harness.scans)
        assert.is_function(view.navigation)
        view.navigation("didFinishNavigation")
        assert.are.equal(1, #harness.scans)
        harness.scans[1]({{name = "Test VST3", category = "FX"}})
        assert.is_truthy(lastScript(view):find("setAvailablePlugins(", 1, true))
        assert.is_truthy(lastScript(view):find("Test VST3", 1, true))
    end)

    it("ignores an old scan result after the editor is closed and reopened", function()
        local harness = createHarness()
        harness.environment.openMenuConfigGUI()
        local oldView = harness.webviews[1]
        assert.is_function(oldView.navigation)
        oldView.navigation("didFinishNavigation")
        oldView.closeCallback("closing")
        harness.environment.openMenuConfigGUI()
        harness.scans[1]({{name = "Stale VST3", category = "FX"}})
        assert.are.equal(0, #oldView.evaluatedScripts)
        assert.are.equal(0, #harness.webviews[2].evaluatedScripts)
    end)

    it("keeps the original and removes the temporary file after a write failure", function()
        local harness = createHarness({writeFails = true})
        harness.environment.openMenuConfigGUI()
        harness.callback()({body = "save"})
        local file = assert(io.open(FIXTURE_PATH, "r"))
        local content = file:read("*a")
        file:close()
        assert.are.equal('/Effects\nDelay\n"Delay"\n\nEnd\n', content)
        assert.is_nil(io.open(FIXTURE_PATH .. ".tmp", "r"))
        assert.is_truthy(lastScript(harness.webviews[1]):find("saveResult(false", 1, true))
        assert.are.equal(0, harness.liveBuildCalls())
    end)

    it("passes the directory state while pruning backups before a successful save", function()
        local harness = createHarness({backupExists = true})
        harness.environment.openMenuConfigGUI()
        assert.has_no.errors(function() harness.callback()({body = "save"}) end)
        assert.is_true(harness.iterated())
        assert.is_truthy(lastScript(harness.webviews[1]):find("saveResult(true", 1, true))
        assert.are.equal(1, harness.liveBuildCalls())
    end)

    it("shows a scan error without replacing the editor or its draft", function()
        local harness = createHarness()
        harness.environment.openMenuConfigGUI()
        local view = harness.webviews[1]
        view.navigation("didFinishNavigation")
        harness.scans[1](nil, "directory read failed")
        assert.is_truthy(lastScript(view):find("directory read failed", 1, true))
        assert.is_truthy(lastScript(view):find("setAvailablePlugins([]", 1, true))
        assert.is_false(view.deleted)
    end)

    it("rejects malformed messages without overwriting the existing file", function()
        for _, message in ipairs({
            {action = "save", data = {categories = {4}, nocategory = {}}},
            {action = "save", data = {categories = {{name = "/Nested", plugins = {}}}, nocategory = {}}},
            {action = "save", data = {categories = {{name = "nocategory", plugins = {}}}, nocategory = {}}},
            {action = "save", data = {categories = {{name = "FX\nEnd", plugins = {}}}, nocategory = {}}},
            {action = "save", data = {categories = {}, nocategory = {{name = "Delay", query = "Delay\nEnd"}}}},
            {action = "save", data = {categories = {}}},
        }) do
            local harness = createHarness({message = message})
            harness.environment.openMenuConfigGUI()
            assert.has_no.errors(function() harness.callback()({body = "save"}) end)
            local file = assert(io.open(FIXTURE_PATH, "r"))
            local content = file:read("*a")
            file:close()
            assert.are.equal('/Effects\nDelay\n"Delay"\n\nEnd\n', content)
            assert.are.equal(0, harness.liveBuildCalls())
            assert.is_truthy(lastScript(harness.webviews[1]):find("saveResult(false", 1, true))
        end
    end)

    it("reports a malformed JSON message immediately", function()
        local harness = createHarness({decodeError = true})
        harness.environment.openMenuConfigGUI()
        assert.has_no.errors(function() harness.callback()({body = "bad json"}) end)
        assert.is_truthy(lastScript(harness.webviews[1]):find("saveResult(false", 1, true))
        assert.are.equal(0, harness.liveBuildCalls())
    end)

    it("preserves the original when its required backup fails", function()
        local harness = createHarness({backupFails = true})
        harness.environment.openMenuConfigGUI()
        harness.callback()({body = "save"})
        local file = assert(io.open(FIXTURE_PATH, "r"))
        local content = file:read("*a")
        file:close()
        assert.are.equal('/Effects\nDelay\n"Delay"\n\nEnd\n', content)
        assert.is_truthy(lastScript(harness.webviews[1]):find("saveResult(false", 1, true))
        assert.are.equal(0, harness.liveBuildCalls())
    end)

    it("keeps the editor open after saving so later edits cannot be discarded by a close timer", function()
        local harness = createHarness()
        harness.environment.openMenuConfigGUI()
        local webview = harness.webviews[1]

        harness.callback()({ body = "save" })

        assert.are.equal(0, #harness.scheduled)
        assert.is_false(webview.deleted)
        assert.is_truthy(lastScript(webview):find("保存しました", 1, true))
    end)

    it("keeps edits made while a save response is pending marked as unsaved", function()
        local source = readSource()

        assert.is_truthy(source:find("var editRevision=0;", 1, true))
        assert.is_truthy(source:find("savingRevision=editRevision;", 1, true))
        assert.is_truthy(source:find("savingRevision===editRevision", 1, true))
        assert.is_truthy(source:find("i18n.newerEditsSuffix", 1, true))
        assert.is_truthy(source:find('L("menuconfig_newer_edits_suffix")', 1, true))
    end)

    it("reports a partial success and keeps the editor open when live menu building fails", function()
        local harness = createHarness({ buildError = "menu build failed" })
        harness.environment.openMenuConfigGUI()
        local webview = harness.webviews[1]

        harness.callback()({ body = "save" })

        assert.are.equal(1, harness.liveBuildCalls())
        assert.are.equal(0, harness.liveRefreshCalls())
        assert.is_truthy(lastScript(webview):find("ライブメニューへの反映に失敗", 1, true))
        assert.is_truthy(lastScript(webview):find(",true)", 1, true))
        assert.are.equal(0, #harness.scheduled)
        assert.is_false(webview.deleted)
    end)

    it("reports a partial success when refreshing the live menu fails", function()
        local harness = createHarness({ refreshError = "menu refresh failed" })
        harness.environment.openMenuConfigGUI()
        local webview = harness.webviews[1]

        harness.callback()({ body = "save" })

        assert.are.equal(1, harness.liveBuildCalls())
        assert.are.equal(1, harness.liveRefreshCalls())
        assert.is_truthy(lastScript(webview):find("ライブメニューへの反映に失敗", 1, true))
        assert.is_false(webview.deleted)
    end)

    for _, step in ipairs({"buildPluginMenu", "rebuildRcMenu"}) do
        it("reports saved but not applied when " .. step .. " returns false without throwing", function()
            local harness = createHarness({content = '/Previous\nOther\n"Other"\nEnd\n'})
            harness.environment[step] = function() return false end
            harness.environment.openMenuConfigGUI()
            harness.callback()({body = "save"})
            local view = harness.webviews[1]
            assert.matches("Delay", readFixture(), 1, true)
            assert.matches("ライブメニューへの反映に失敗", lastScript(view), 1, true)
            assert.is_false(view.deleted)
            assert.are.equal(0, harness.liveRefreshCalls())
        end)
    end

    it("focuses the existing editor instead of deleting dirty state on a repeated open", function()
        local harness = createHarness()
        harness.environment.openMenuConfigGUI()
        local firstWebview = harness.webviews[1]

        harness.environment.openMenuConfigGUI()

        assert.are.equal(1, #harness.webviews)
        assert.is_false(firstWebview.deleted)
        assert.are.equal(2, firstWebview.bringCount)
        assert.are.equal(1, firstWebview.nativeWindow.focusCount)
    end)

    it("localizes the window title and partial save result in English", function()
        local harness = createHarness({ language = "en", buildError = "menu build failed" })
        harness.environment.openMenuConfigGUI()
        local webview = harness.webviews[1]

        harness.callback()({ body = "save" })

        assert.are.equal("Plugin Menu Settings — Live Enhancement Suite Custom", webview.title)
        assert.is_truthy(lastScript(webview):find("File saved, but applying it to the live menu failed", 1, true))
        assert.is_nil(lastScript(webview):match("[ぁ-んァ-ン一-龯]"))
    end)

    it("localizes a successful save result in English", function()
        local harness = createHarness({ language = "en" })
        harness.environment.openMenuConfigGUI()
        local webview = harness.webviews[1]

        harness.callback()({ body = "save" })

        assert.is_truthy(lastScript(webview):find("Saved.", 1, true))
        assert.is_nil(lastScript(webview):match("[ぁ-んァ-ン一-龯]"))
    end)

    it("saves with a stateful directory iterator and retains only five backups", function()
        local entries = {}
        for epoch = 100, 106 do
            local name = "menuconfig.ini." .. epoch .. ".bak"
            local path = FIXTURE_DIR .. "/" .. name
            assert(os.execute("mkdir -p " .. FIXTURE_DIR))
            local file = assert(io.open(path, "w"))
            assert(file:write("old backup\n"))
            assert(file:close())
            entries[#entries + 1] = name
            backupPaths[#backupPaths + 1] = path
        end
        entries[#entries + 1] = "menuconfig.ini.123.bak"
        backupPaths[#backupPaths + 1] = FIXTURE_PATH .. ".123.bak"
        local directory = setmetatable({ index = 0, closed = false }, {
            __close = function(state) state.closed = true end,
        })
        local harness = createHarness({
            existingMenuConfig = true,
            fs = { dir = function(path)
                assert.are.equal(FIXTURE_DIR, path)
                return function(state)
                    assert.are.equal(directory, state, "directory iterator must receive its state")
                    state.index = state.index + 1
                    return entries[state.index]
                end, directory, nil, directory
            end },
            copy = function(source, destination)
                local input = assert(io.open(source, "r"))
                local content = assert(input:read("*a"))
                assert(input:close())
                local output = assert(io.open(destination, "w"))
                assert(output:write(content))
                assert(output:close())
                return true
            end,
        })
        harness.environment.openMenuConfigGUI()

        harness.callback()({ body = "save" })

        assert.is_true(directory.closed)
        assert.are.equal(1, harness.liveBuildCalls())
        assert.is_truthy(lastScript(harness.webviews[1]):find("保存しました", 1, true))
        for index, path in ipairs(backupPaths) do
            local file = io.open(path, "r")
            if index <= 3 then
                assert.is_nil(file, "oldest backup should be removed")
            else
                assert.is_not_nil(file, "newest backup should be retained")
                assert(file:close())
            end
        end
    end)
end)
