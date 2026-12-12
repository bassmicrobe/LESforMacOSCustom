-- SPDX-License-Identifier: MIT

local json = require("dkjson")
package.path = package.path .. ";extensions/les/?.lua"
local locale = require("util.locale")

local function makeClient(options)
    options = options or {}
    local state = { results = {}, requests = 0 }
    local environment = setmetatable({
        settingsManager = { openaikey = { value = options.key or "test-key" }, openaikeyref = {value=options.ref} },
        L = function(k) return locale.translate(k, "ja") end,
        hs = {
            dialog = {blockAlert = function(_, description, cancel, send)
                state.prompt = description
                if options.dialogError then error("no UI") end
                return options.reject and cancel or send
            end},
            host = {_lesOpenAIKey = function(action, ref, _, cb)
                state.lookup = {action,ref}
                state.resolve = cb
            end},
            json = {
                encode = options.encode or json.encode,
                decode = options.decode or function(body)
                    local value, _, err = json.decode(body)
                    if err then error(err) end
                    return value
                end,
            },
            http = {
                doAsyncRequest = function(url, method, _, headers, callback, redirect)
                    state.auth = headers.Authorization
                    if options.startError then error(options.startError) end
                    state.requests = state.requests + 1
                    state.url, state.method, state.redirect = url, method, redirect
                    state.respond = callback
                end,
            },
        },
    }, { __index = _G })
    local client = assert(loadfile("extensions/les/ai/openai.lua", "t", environment))()
    state.settings = environment.settingsManager
    function state.send()
        client.chat({ { role = "user", content = "Suggest a bass sound" } }, function(reply, err)
            state.results[#state.results + 1] = { reply = reply, err = err }
        end, options.feature or "chat", function() return not state.closed end)
    end
    return state
end

describe("AI request completion", function()
    local ref = "29DECF2C-3117-4AE3-B008-ED5589C4F84A"
    it("requires informed confirmation before a key lookup or any network operation", function()
        for feature, expected in pairs({chat="履歴", recommend="プラグイン", summary="メモ", namegen="メモ"}) do
            local state = makeClient({reject=true,ref=ref,feature=feature})
            state.send()
            assert.are.equal(0, state.requests)
            assert.is_nil(state.lookup)
            assert.are.equal("consent_cancelled", state.results[1].err)
            assert.matches(expected, state.prompt, 1, true)
            assert.matches("料金", state.prompt, 1, true)
            assert.matches("取り消", state.prompt, 1, true)
            assert.is_nil(state.prompt:find("test-key",1,true))
        end
        local state = makeClient({dialogError=true})
        state.send()
        assert.are.equal(0, state.requests)
    end)

    it("retrieves only the authorized Keychain item after approval, without a plaintext fallback", function()
        local state = makeClient({ref=ref})
        state.send()
        assert.same({"read",ref},state.lookup)
        assert.are.equal(0,state.requests)
        state.resolve(true,"chosen")
        state.resolve(true,"second")
        assert.are.equal(1,state.requests)
        assert.are.equal("Bearer chosen",state.auth)
        local denied = makeClient({ref=ref})
        denied.send()
        denied.resolve(false,"test-key")
        assert.are.equal(0,denied.requests)
        assert.are.equal("credential_failed",denied.results[1].err)
    end)

    it("does not send after the originating panel closes during Keychain access", function()
        local state = makeClient({ref=ref})
        state.send()
        state.closed = true
        state.resolve(true,"chosen")
        assert.are.equal(0,state.requests)
    end)

    it("blocks unrecognized requests, invalid key references and mid-approval key or model changes", function()
        for _, opts in ipairs({{feature="unknown",ref=ref}, {ref="invalid"}}) do
            local state = makeClient(opts)
            state.send()
            assert.are.equal(0,state.requests)
            assert.is_nil(state.lookup)
        end
        for _, field in ipairs({"openaikeyref","openaimodel"}) do
            local state = makeClient({ref=ref})
            state.send()
            state.settings[field] = {value="changed"}
            state.resolve(true,"chosen")
            assert.are.equal(0,state.requests)
            assert.are.equal("consent_cancelled",state.results[1].err)
        end
    end)

    it("pins the chat endpoint and never follows a redirect or completes twice", function()
        local state = makeClient()
        state.send()
        assert.is_false(state.redirect)
        assert.are.equal("https://api.openai.com/v1/chat/completions", state.url)
        assert.are.equal("POST", state.method)
        state.respond(307, "untrusted body")
        state.respond(200, '{"choices":[{"message":{"content":"stale"}}]}')
        assert.are.equal(1, #state.results)
        assert.are.equal(1, state.requests)
        assert.is_nil(state.results[1].reply)
        assert.matches("307", state.results[1].err)
        assert.is_nil(state.results[1].err:find("untrusted", 1, true))
    end)

    it("delivers a successful response once", function()
        local state = makeClient()
        state.send()
        state.respond(200, '{"choices":[{"message":{"content":"Try a sine wave"}}]}')
        assert.are.same({ { reply = "Try a sine wave" } }, state.results)
    end)

    it("releases callers from loading for malformed success responses", function()
        for _, body in ipairs({
            '{"choices":true}',
            '{"choices":[true]}',
            '{"choices":[{"message":42}]}',
            '{"choices":[{"message":{"content":false}}]}',
            '{"choices":[]}',
            'not json',
        }) do
            local state = makeClient()
            state.send()
            state.respond(200, body)
            assert.are.equal(1, #state.results, body)
            assert.is_nil(state.results[1].reply)
            assert.is_string(state.results[1].err)
        end
    end)

    it("reports HTTP failures even when the upstream error has an unexpected shape", function()
        for _, body in ipairs({
            '{"error":true}',
            '{"error":{"message":{}}}',
            '{"error":"Service unavailable"}',
            'not json',
        }) do
            local state = makeClient()
            state.send()
            state.respond(503, body)
            assert.are.equal(1, #state.results, body)
            assert.is_nil(state.results[1].reply)
            assert.matches("503", state.results[1].err, 1, true)
        end
    end)

    it("reports transport errors", function()
        local state = makeClient()
        state.send()
        state.respond(-1, "offline")
        assert.are.equal(1, #state.results)
        assert.is_nil(state.results[1].reply)
        assert.is_string(state.results[1].err)
    end)

    it("never returns upstream error messages that may contain credentials or user data", function()
        for _, status in ipairs({ 400, 401, 403, 404, 429, 500 }) do
            local state = makeClient()
            state.send()
            state.respond(status, json.encode({ error = {
                message = "Incorrect API key: test-key; user payload: private project name",
                code = "unrecognized-test-key",
                type = "unrecognized-private-project-name",
            } }))
            assert.are.equal(1, #state.results)
            local err = state.results[1].err
            assert.is_string(err)
            assert.matches(tostring(status), err, 1, true)
            assert.is_nil(err:find("test-key", 1, true))
            assert.is_nil(err:find("private project name", 1, true))
            assert.is_nil(err:find("unrecognized", 1, true))
        end
    end)

    it("distinguishes quota failures using a recognized error code without echoing the message", function()
        for _, apiError in ipairs({
            { code = "insufficient_quota" },
            { code = "credit_balance_exhausted" },
            { code = "organization_spend_limit_exceeded" },
            { code = "project_spend_limit_exceeded" },
            { code = "organization_usage_limit_exceeded" },
            { type = "insufficient_quota" },
        }) do
            local state = makeClient()
            state.send()
            state.respond(429, json.encode({ error = {
                code = apiError.code,
                type = apiError.type,
                message = "test-key has exceeded its budget",
            } }))
            assert.matches("429", state.results[1].err, 1, true)
            assert.matches("利用上限", state.results[1].err, 1, true)
            assert.is_nil(state.results[1].err:find("test-key", 1, true))
        end
    end)

    it("does not expose credential-bearing transport, encoding, or decoding failures", function()
        local cases = {
            { state = makeClient({ encode = function() error("encoding failed: test-key") end }) },
            { state = makeClient({ startError = "transport failed: test-key" }) },
            { state = makeClient({ decode = function() error("decoding failed: test-key") end }), status = 429 },
            { state = makeClient(), status = -1 },
        }
        for _, case in ipairs(cases) do
            local state = case.state
            state.send()
            if state.respond then
                state.respond(case.status, '{"error":{"message":"test-key was rejected"}}')
            end
            assert.are.equal(1, #state.results)
            assert.is_string(state.results[1].err)
            assert.is_nil(state.results[1].err:find("test-key", 1, true))
        end
    end)

    it("reports encoding failures without sending a request", function()
        for _, encode in ipairs({
            function() error("cannot encode") end,
            function() return nil end,
        }) do
            local state = makeClient({ encode = encode })
            state.send()
            assert.are.equal(0, state.requests)
            assert.are.equal(1, #state.results)
            assert.is_string(state.results[1].err)
        end
    end)

    it("reports a request that could not start", function()
        local state = makeClient({ startError = true })
        state.send()
        assert.are.equal(1, #state.results)
        assert.is_string(state.results[1].err)
    end)
end)
