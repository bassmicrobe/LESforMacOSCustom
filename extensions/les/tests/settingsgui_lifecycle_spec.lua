--  SPDX-License-Identifier: MIT

package.path = package.path .. ";extensions/les/?.lua"

local SOURCE_PATH = "extensions/les/menus/settingsgui.lua"

local GLOBAL_NAMES = {
    "hs",
    "settingsManager",
    "reloadLES",
    "HSMakeAlert",
    "programName",
    "BundleResourcePath",
    "ScriptUserPath",
    "ConfigFile",
    "GetDataPath",
    "fileToTable",
    "enabledebug",
    "openSettingsGUI",
    "L",
    "uiLanguage",
}

local originalGlobals = {}

local function readSource()
    local file = assert(io.open(SOURCE_PATH, "rb"))
    local source = assert(file:read("*a"))
    assert(file:close())
    return source
end

local function makeHarness(options)
    options = options or {}
    local state = {
        alerts = {},
        notifications = {},
        reloadCalls = 0,
        recoveryCalls = {},
        timers = {},
        usercontents = {},
        webviews = {},
        writes = 0,
    }

    local usercontent = {
        new = function()
            local instance = {}
            function instance:setCallback(callback)
                self.callback = callback
                return self
            end
            state.usercontents[#state.usercontents + 1] = instance
            return instance
        end,
    }

    local webview = {
        usercontent = usercontent,
        new = function()
            local instance = {
                bringToFrontCalls = 0,
                deleted = false,
                evaluations = {},
                showCalls = 0,
            }
            function instance:deleteOnClose() return self end
            function instance:windowCallback(callback) self.closeCallback = callback return self end
            function instance:windowStyle() return self end
            function instance:windowTitle(value) self.title = value return self end
            function instance:allowTextEntry() return self end
            function instance:html(value) self.htmlValue = value return self end
            function instance:show() self.showCalls = self.showCalls + 1 return self end
            function instance:bringToFront() self.bringToFrontCalls = self.bringToFrontCalls + 1 return self end
            function instance:delete() self.deleted = true return self end
            function instance.hswindow()
                return { focus = function() state.focusCalls = (state.focusCalls or 0) + 1 end }
            end
            function instance:evaluateJavaScript(script)
                self.evaluations[#self.evaluations + 1] = script
                return self
            end
            state.webviews[#state.webviews + 1] = instance
            return instance
        end,
    }

    local hs = {
        json = {
            encode = function(value)
                if type(value) == "string" then return string.format("%q", value) end
                return nil
            end,
            decode = function() return nil end,
        },
        notify = {
            new = function(payload)
                return {
                    send = function()
                        state.notifications[#state.notifications + 1] = payload
                    end,
                }
            end,
        },
        screen = {
            mainScreen = function()
                return { frame = function() return {x = 0, y = 0, w = 1200, h = 800} end }
            end,
        },
        timer = {
            doAfter = function(_, callback)
                local timer = { callback = callback, stopped = false }
                function timer:stop() self.stopped = true end
                state.timers[#state.timers + 1] = timer
                return timer
            end,
        },
        webview = webview,
    }

    local manager = {autoadd = {value = "1"}, pianorollmacro = {value = "1"},
        openaikey = {value = options.legacy or "未設定"}, openaikeyref = {value = options.ref or ""}}
    state.keyOps = {}
    hs.host = {_lesOpenAIKey = function(action, ref, key, cb)
        state.keyOps[#state.keyOps+1] = {action=action, ref=ref, key=key, reply=cb}
    end}
    hs.keycodes = {map={["1"]=18, ["a"]=0}}
    state.diskVersion = "initial"
    function manager.readSnapshot()
        return manager, state.diskVersion
    end
    function manager.writeFromGui(_, patch, expected)
        state.patch = patch
        if expected and expected ~= state.diskVersion then return false, "conflict" end
        state.writes = state.writes + 1
        if options.writeError then error("write failed") end
        state.diskVersion = "v" .. state.writes
        return options.writeResult ~= false, state.diskVersion
    end
    for _, methodName in ipairs({"init", "parse", "map"}) do
        manager[methodName] = function()
            state.recoveryCalls[#state.recoveryCalls + 1] = methodName
            if options.recoveryErrorAt == methodName then
                error(methodName .. " failed")
            end
        end
    end

    rawset(_G, "hs", hs)
    rawset(_G, "settingsManager", manager)
    rawset(_G, "reloadLES", function()
        state.reloadCalls = state.reloadCalls + 1
        if options.reloadReturnsFalse then return false end
        if options.reloadError then error("reload failed") end
        return true
    end)
    rawset(_G, "HSMakeAlert", function(_, message, _, level)
        state.alerts[#state.alerts + 1] = {message = message, level = level}
    end)
    rawset(_G, "programName", "LES Test")
    rawset(_G, "BundleResourcePath", "extensions/les")
    rawset(_G, "ScriptUserPath", "/tmp/les-settingsgui-test")
    rawset(_G, "ConfigFile", "settings.ini")
    rawset(_G, "GetDataPath", function(path) return "/tmp/" .. tostring(path) end)
    rawset(_G, "fileToTable", function() end)
    rawset(_G, "enabledebug", 0)
    local locale = require("util.locale")
    rawset(_G, "uiLanguage", options.language or "ja")
    rawset(_G, "L", function(key) return locale.translate(key) end)

    assert(loadfile(SOURCE_PATH))()
    return state
end

local function sendSave(state, data)
    assert.are.equal(1, #state.usercontents)
    state.usercontents[1].callback({
        webView = state.webviews[1], frameInfo = {mainFrame = true, securityOrigin = {protocol = "", host = ""}},
        body = {
            action = "save",
            data = data or {autoadd = "0"},
        },
    })
end

describe("settings webview lifecycle", function()
    it("refuses an unmapped macro key before persisting other changes", function()
        local state = makeHarness()
        openSettingsGUI()
        local view = state.webviews[1]
        local function save(key)
            state.usercontents[1].callback({webView=view,
                frameInfo={mainFrame=true,securityOrigin={protocol="",host=""}},
                body={action="save",data={pianorollmacro=key,autoadd="1"}}})
        end
        save("unknown")
        assert.are.equal(0,state.writes)
        assert.are.equal(0,state.reloadCalls)
        assert.matches("キー",view.evaluations[#view.evaluations],1,true)
        save("a")
        assert.are.equal(1,state.writes)
        assert.are.equal(1,state.reloadCalls)
    end)

    it("keeps external changes and the open draft, even after multiple successful saves", function()
        local state = makeHarness()
        openSettingsGUI()
        sendSave(state)
        sendSave(state)
        state.diskVersion = "external"
        sendSave(state)
        assert.are.equal(2, state.writes)
        assert.are.equal(2, state.reloadCalls)
        local view = state.webviews[1]
        assert.is_false(view.deleted)
        assert.matches("外部で変更", view.evaluations[#view.evaluations], 1, true)
    end)

    local currentID = "C111A229-C0E2-477D-ABBD-3336A8766D62"
    local freshID = "BAC9E2B7-8A20-4277-9D3C-B9A72B233135"
    it("keeps a legacy key private until the user explicitly migrates and verifies it", function()
        local state = makeHarness({legacy="fixture"})
        openSettingsGUI()
        local view = state.webviews[1]
        assert.is_nil(view.htmlValue:find("fixture",1,true))
        assert.matches(L("ai_keychain_migrate"),view.htmlValue,1,true)
        sendSave(state,{autoadd="1", openaikey="", openaikeyref="forged"})
        assert.is_nil(state.patch.openaikeyref)
        assert.are.equal(0,#state.keyOps)
        sendSave(state,{autoadd="1", migratekey="1"})
        assert.are.equal("add",state.keyOps[1].action)
        assert.are.equal("fixture",state.keyOps[1].key)
        assert.are.equal(1,state.writes)
        state.keyOps[1].reply(true,freshID)
        assert.are.equal(2,state.writes)
        assert.are.equal("未設定",state.patch.openaikey)
        assert.are.equal(freshID,state.patch.openaikeyref)
        assert.is_nil(table.concat(view.evaluations):find("fixture",1,true))
    end)

    it("does not write an entered key or save a draft when secure storage is denied", function()
        local state = makeHarness()
        openSettingsGUI()
        sendSave(state,{autoadd="1",openaikey="dummy"})
        assert.are.equal(0,state.writes)
        state.keyOps[1].reply(false,"denied")
        assert.are.equal(0,state.writes)
        assert.are.equal(0,state.reloadCalls)
        assert.matches(L("ai_keychain_failed"), table.concat(state.webviews[1].evaluations),1,true)
    end)

    it("rolls back only the staged item on a file conflict or close during storage", function()
        for _, kind in ipairs({"conflict","close"}) do
            local state = makeHarness({ref=currentID})
            openSettingsGUI()
            sendSave(state,{openaikey="replacement"})
            if kind == "conflict" then state.diskVersion = "changed" else state.webviews[1].closeCallback("closing") end
            state.keyOps[1].reply(true,freshID)
            assert.are.equal(0,state.writes)
            assert.are.equal("delete",state.keyOps[2].action)
            assert.are.equal(freshID,state.keyOps[2].ref)
            assert.are.equal(0,state.reloadCalls)
        end
    end)

    it("only deletes the old key after the save succeeds and handles explicit removal", function()
        local state = makeHarness({ref=currentID})
        openSettingsGUI()
        sendSave(state,{openaikey="replacement"})
        state.keyOps[1].reply(true,freshID)
        assert.are.equal(freshID,state.patch.openaikeyref)
        assert.are.equal(1,state.writes)
        assert.are.equal("delete",state.keyOps[2].action)
        assert.are.equal(currentID,state.keyOps[2].ref)
        state.keyOps[2].reply(true)
        sendSave(state,{openaikey="__CLEAR_OPENAIKEY__"})
        assert.are.equal("delete",state.keyOps[3].action)
        assert.are.equal(freshID,state.keyOps[3].ref)
        assert.are.equal("",state.patch.openaikeyref)
        state.keyOps[3].reply(false)
        assert.matches(L("ai_keychain_cleanup"), table.concat(state.webviews[1].evaluations),1,true)
    end)

    it("rejects detached, child and remote frames without writing or reloading settings", function()
        local state = makeHarness()
        openSettingsGUI()
        local oldView = state.webviews[1]
        oldView.closeCallback("closing")
        openSettingsGUI()
        local active = state.webviews[2]
        local body = {action = "save", data = {autoadd = "0"}}
        state.usercontents[1].callback({webView = oldView, frameInfo = {mainFrame = true, securityOrigin = {protocol = "", host = ""}}, body = body})
        local send = state.usercontents[2].callback
        send({body = body})
        send({webView = active, frameInfo = {mainFrame = true}, body = body})
        send({webView = active, frameInfo = {mainFrame = true, securityOrigin = {}}, body = body})
        send({webView = active, frameInfo = {mainFrame = false, securityOrigin = {protocol = "", host = ""}}, body = body})
        send({webView = active, frameInfo = {mainFrame = true, securityOrigin = {protocol = "https", host = "example.invalid"}}, body = body})
        assert.are.equal(0, state.writes)
        assert.are.equal(0, state.reloadCalls)
        send({webView = active, frameInfo = {mainFrame = true, securityOrigin = {protocol = "", host = ""}}, body = body})
        assert.are.equal(1, state.writes)
        assert.are.equal(1, state.reloadCalls)
    end)

    before_each(function()
        for _, name in ipairs(GLOBAL_NAMES) do
            originalGlobals[name] = rawget(_G, name)
        end
    end)

    after_each(function()
        for _, name in ipairs(GLOBAL_NAMES) do
            rawset(_G, name, originalGlobals[name])
        end
    end)

    it("deletes native resources and clears Lua references when closed", function()
        local source = readSource()

        assert.is_truthy(source:find("settingsWebview:deleteOnClose(true)", 1, true))
        assert.is_truthy(source:find("settingsWebview:windowCallback", 1, true))
        assert.is_truthy(source:find("settingsUC = nil", 1, true))
    end)

    it("keeps the existing webview and its draft when opened again", function()
        local state = makeHarness()

        openSettingsGUI()
        local firstView = state.webviews[1]
        openSettingsGUI()

        assert.are.equal(1, #state.webviews)
        assert.is_false(firstView.deleted)
        assert.are.equal(2, firstView.showCalls)
        assert.are.equal(2, firstView.bringToFrontCalls)
    end)

    it("groups settings under labelled level-two section headings", function()
        local state = makeHarness()
        openSettingsGUI()

        local html = state.webviews[1].htmlValue
        local _, sectionCount = html:gsub("<section", "")
        local _, headingCount = html:gsub("<h2", "")
        assert.are.equal(4, sectionCount)
        assert.are.equal(4, headingCount)
        for _, sectionName in ipairs({"toggles", "timing", "mapping", "ai"}) do
            local id = "settings-section-" .. sectionName
            assert.is_truthy(html:find("<section aria-labelledby='" .. id .. "'", 1, true))
            assert.is_truthy(html:find("<h2 id='" .. id .. "'", 1, true))
        end
    end)

    it("keeps the panel open and reports a persisted-but-not-applied result when reload fails", function()
        local state = makeHarness({reloadError = true})
        openSettingsGUI()

        sendSave(state)

        local view = state.webviews[1]
        assert.are.equal(1, state.writes)
        assert.are.equal(1, state.reloadCalls)
        assert.are.same({"init", "parse", "map"}, state.recoveryCalls)
        assert.are.equal(0, #state.timers)
        assert.are.equal(0, #state.notifications)
        assert.is_false(view.deleted)
        assert.matches("ファイル保存済み／反映中", view.evaluations[1], 1, true)
        assert.matches("saveResult%(false", view.evaluations[#view.evaluations])
        assert.matches("ファイル保存済み", view.evaluations[#view.evaluations], 1, true)
        assert.matches("反映に失敗", state.alerts[#state.alerts].message, 1, true)
    end)

    it("evaluates recovery failures and leaves the saved draft visible", function()
        local state = makeHarness({reloadError = true, recoveryErrorAt = "parse"})
        openSettingsGUI()

        sendSave(state)

        local view = state.webviews[1]
        assert.are.same({"init", "parse"}, state.recoveryCalls)
        assert.are.equal(0, #state.timers)
        assert.is_false(view.deleted)
        assert.matches("復旧にも失敗", view.evaluations[#view.evaluations], 1, true)
        assert.matches("復旧にも失敗", state.alerts[#state.alerts].message, 1, true)
    end)

    it("treats an explicit false reload result as an application failure", function()
        local state = makeHarness({reloadReturnsFalse = true})
        openSettingsGUI()

        sendSave(state)

        local view = state.webviews[1]
        assert.are.equal(0, #state.timers)
        assert.are.equal(0, #state.notifications)
        assert.is_false(view.deleted)
        assert.matches("saveResult%(false", view.evaluations[#view.evaluations])
        assert.matches("ファイル保存済み", view.evaluations[#view.evaluations], 1, true)
    end)

    it("keeps the panel open after success so subsequent edits cannot be discarded", function()
        local state = makeHarness()
        openSettingsGUI()

        sendSave(state)

        local view = state.webviews[1]
        assert.are.equal(0, #state.timers)
        assert.are.equal(1, #state.notifications)
        assert.matches("ファイル保存済み／反映中", view.evaluations[1], 1, true)
        assert.matches("saveResult%(true", view.evaluations[#view.evaluations])
        assert.is_false(view.deleted)

    end)

    it("reports a write exception immediately and preserves the draft", function()
        local state = makeHarness({writeError = true})
        openSettingsGUI()

        assert.has_no.errors(function() sendSave(state) end)

        local view = state.webviews[1]
        assert.matches("saveResult%(false", view.evaluations[#view.evaluations])
        assert.are.equal(0, state.reloadCalls)
        assert.are.equal(0, #state.timers)
        assert.is_false(view.deleted)
    end)

    it("localizes the window title and partial-success messages in English", function()
        local state = makeHarness({language = "en", reloadError = true})
        openSettingsGUI()
        sendSave(state)

        local view = state.webviews[1]
        assert.are.equal("LES Settings", view.title)
        assert.matches("File saved / applying", view.evaluations[1], 1, true)
        assert.matches("File saved / apply failed", view.evaluations[#view.evaluations], 1, true)
        assert.matches("saved to the settings file", state.alerts[#state.alerts].message, 1, true)
        assert.is_nil(view.evaluations[#view.evaluations]:match("[ぁ-んァ-ン一-龯]"))
    end)

    it("localizes a settings-file write failure in English", function()
        local state = makeHarness({language = "en", writeResult = false})
        openSettingsGUI()
        sendSave(state)

        local script = state.webviews[1].evaluations[#state.webviews[1].evaluations]
        assert.matches("could not write the settings file", script, 1, true)
        assert.matches("Could not write the settings file", state.alerts[#state.alerts].message, 1, true)
        assert.is_nil(script:match("[ぁ-んァ-ン一-龯]"))
    end)
end)
