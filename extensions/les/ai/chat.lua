--  SPDX-License-Identifier: MIT
--  AI Chat Assistant — floating webview for music production Q&A

local openai = require("ai.openai")
local windowframe = require("util.windowframe")
local acceptsMessage = require("util.webviewmessage")
local utf8text = require("util.utf8text")

local chat = {}

---@type hs.webview|nil
local _webview = nil
---@type hs.webview.usercontent|nil
local _uc = nil
local _requestGeneration = 0
local _requestPending = false
local MAX_INPUT_LENGTH = 8000
local MAX_HISTORY = 20

-- Conversation history (reset on window close)
local _messages = {}

--- Escape for safe JS string embedding (single-quoted).
---@param s string
---@return string
local function jsEscape(s)
    return s:gsub("\\", "\\\\")
            :gsub("'", "\\'")
            :gsub("\n", "\\n")
            :gsub("\r", "\\r")
            :gsub("<", "\\x3c")
            :gsub(">", "\\x3e")
            :gsub("\u{2028}", "\\u2028")
            :gsub("\u{2029}", "\\u2029")
end

local function htmlEscape(s)
    return tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;")
end

local function replaceTokens(template, values)
    return (template:gsub("__([A-Z0-9_]+)__", function(key)
        return values[key] or ""
    end))
end

--- Build the chat HTML.
---@return string
local function buildHTML()
    local template = [[<!DOCTYPE html><html lang="__LANG__"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body { height: 100%; overflow: hidden; }
body {
    color-scheme: dark;
    background: #1c1c1e; color: #e5e5ea;
    font-family: -apple-system, "Helvetica Neue", sans-serif;
    font-size: 13px; display: flex; flex-direction: column;
}
.header {
    padding: 12px 16px; border-bottom: 1px solid #2c2c2e;
    display: flex; justify-content: space-between; align-items: center;
    flex-shrink: 0;
}
.header h1 { font-size: 14px; font-weight: 600; color: #fff; }
.header button {
    background: none; border: 1px solid #3a3a3c; color: #8e8e93;
    border-radius: 6px; padding: 3px 10px; font-size: 11px; cursor: pointer;
}
.header button:hover { border-color: #636366; color: #c7c7cc; }
.header button:disabled { opacity: 0.45; cursor: default; }
.messages {
    flex: 1; overflow-y: auto; padding: 12px 16px;
    display: flex; flex-direction: column; gap: 10px;
}
.msg { max-width: 85%; padding: 9px 13px; border-radius: 14px; line-height: 1.5; word-break: break-word; }
.msg.user { align-self: flex-end; background: #0a84ff; color: #fff; border-bottom-right-radius: 4px; white-space: pre-wrap; }
.msg.assistant { align-self: flex-start; background: #2c2c2e; color: #e5e5ea; border-bottom-left-radius: 4px; }
.msg.error { align-self: flex-start; background: #3a1c1c; color: #ff6b6b; border-bottom-left-radius: 4px; white-space: pre-wrap; }
.msg code { background: rgba(255,255,255,0.1); padding: 1px 4px; border-radius: 3px; font-size: 12px; }
.msg pre { background: rgba(0,0,0,0.3); padding: 8px 10px; border-radius: 6px; overflow-x: auto; margin: 6px 0; }
.msg pre code { background: none; padding: 0; }
.msg h1,.msg h2,.msg h3 { font-weight: 600; margin: 6px 0 3px; }
.msg h1 { font-size: 15px; } .msg h2 { font-size: 14px; }
.msg ul,.msg ol { padding-left: 18px; margin: 4px 0; }
.msg li { margin: 2px 0; }
.msg p { margin: 4px 0; } .msg p:first-child { margin-top: 0; } .msg p:last-child { margin-bottom: 0; }
.msg hr { border: none; border-top: 1px solid rgba(255,255,255,0.2); margin: 8px 0; }
.typing { align-self: flex-start; color: #a1a1a6; font-style: italic; padding: 4px 0; }
.input-area {
    padding: 10px 16px 14px; border-top: 1px solid #2c2c2e;
    flex-shrink: 0; display: flex; gap: 8px; align-items: flex-end;
}
textarea {
    flex: 1; background: #2c2c2e; color: #e5e5ea;
    border: 1px solid #3a3a3c; border-radius: 8px;
    padding: 8px 10px; font-family: inherit; font-size: 13px;
    resize: none; min-height: 36px; max-height: 110px;
    outline: none; line-height: 1.45;
}
textarea:focus { border-color: #0a84ff; }
textarea::placeholder { color: #8e8e93; }
textarea:disabled { opacity: 0.5; }
button.send {
    background: #0a84ff; color: #fff; border: none; border-radius: 8px;
    padding: 0 14px; height: 36px; font-size: 13px; font-weight: 600;
    cursor: pointer; flex-shrink: 0;
}
button.send:hover { background: #409cff; }
button.send:disabled { opacity: 0.4; cursor: default; }
.welcome { color: #a1a1a6; text-align: center; margin-top: 40px; line-height: 1.8; }
button:focus-visible, textarea:focus-visible {
    outline: 2px solid #64b5ff;
    outline-offset: 2px;
}
</style></head><body>
<div class="header">
  <h1>🤖 __TITLE__</h1>
  <button type="button" id="clearBtn" onclick="clearChat()">__CLEAR__</button>
</div>
<div class="messages" id="messages" role="log" aria-live="polite" aria-relevant="additions">
  <div class="welcome">__WELCOME_LINE1_HTML__<br>__WELCOME_LINE2_HTML__</div>
</div>
<div class="input-area">
  <textarea id="inp" aria-label="__INPUT_LABEL__" maxlength="__MAX_INPUT_CODE_UNITS__" placeholder="__INPUT_PLACEHOLDER__" rows="1"
    oninput="resizeTA(this)" onkeydown="onKey(event)"></textarea>
  <button type="button" class="send" id="sendBtn" onclick="send()">__SEND__</button>
</div>
<script>
function escHtml(s){return s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;');}
function mdToHtml(md){
    var stash=[];
    function hide(h){var k='\x01'+stash.length+'\x01';stash.push(h);return k;}
    md=md.replace(/```[\w]*\n?([\s\S]*?)```/g,function(_,c){
        return hide('<pre><code>'+escHtml(c.replace(/\n$/,''))+'</code></pre>');
    });
    md=md.replace(/`([^`\n]+)`/g,function(_,c){return hide('<code>'+escHtml(c)+'</code>');});
    md=escHtml(md);
    md=md.replace(/^### (.+)$/gm,'<h3>$1</h3>');
    md=md.replace(/^## (.+)$/gm,'<h2>$1</h2>');
    md=md.replace(/^# (.+)$/gm,'<h1>$1</h1>');
    md=md.replace(/\*\*\*(.+?)\*\*\*/g,'<strong><em>$1</em></strong>');
    md=md.replace(/\*\*(.+?)\*\*/g,'<strong>$1</strong>');
    md=md.replace(/\*(.+?)\*/g,'<em>$1</em>');
    md=md.replace(/^---+$/gm,'<hr>');
    md=md.replace(/((?:^[-*] .+(?:\n|$))+)/gm,function(b){
        return '<ul>'+b.replace(/^[-*] (.+)$/gm,'<li>$1</li>')+'</ul>';
    });
    md=md.replace(/((?:^\d+\. .+(?:\n|$))+)/gm,function(b){
        return '<ol>'+b.replace(/^\d+\. (.+)$/gm,'<li>$1</li>')+'</ol>';
    });
    var out=md.split(/\n\n+/).map(function(p){
        p=p.trim();if(!p)return '';
        if(/^<(?:h[1-6]|ul|ol|hr|pre)/.test(p)||/^\x01/.test(p))return p;
        return '<p>'+p.replace(/\n/g,'<br>')+'</p>';
    }).join('');
    return out.replace(/\x01(\d+)\x01/g,function(_,i){return stash[+i];});
}
var sending = false;
var maxInputLength = __MAX_INPUT_LENGTH__;
function charLength(value) { return Array.from(value).length; }
function resizeTA(el) {
    el.style.height = 'auto';
    el.style.height = Math.min(el.scrollHeight, 110) + 'px';
}
function onKey(e) {
    if (e.isComposing || e.keyCode === 229) return;
    if (e.key === 'Enter' && e.metaKey) { e.preventDefault(); send(); }
}
function send() {
    if (sending) return;
    var inp = document.getElementById('inp');
    var text = inp.value.trim();
    if (!text) return;
    if (charLength(text) > maxInputLength) {
        addMessage('error', '__INPUT_TOO_LONG_JS__');
        inp.focus();
        return;
    }
    sending = true;
    inp.value = ''; inp.style.height = 'auto';
    inp.disabled = true;
    document.getElementById('sendBtn').disabled = true;
    addMessage('user', text);
    showTyping();
    // Stringify: bridged NSDictionary tables can fail key lookups on the Lua side
    window.webkit.messageHandlers.aichat.postMessage(JSON.stringify({action:'send', text: text}));
}
function addMessage(role, text) {
    removeTyping();
    var el = document.createElement('div');
    el.className = 'msg ' + role;
    if (role === 'assistant') { el.innerHTML = mdToHtml(text); } else { el.textContent = text; }
    document.getElementById('messages').appendChild(el);
    scrollBottom();
}
function showTyping() {
    removeTyping();
    var el = document.createElement('div');
    el.className = 'typing'; el.id = 'typing'; el.setAttribute('role', 'status');
    el.textContent = '__THINKING_JS__';
    document.getElementById('messages').appendChild(el);
    scrollBottom();
}
function removeTyping() {
    var t = document.getElementById('typing');
    if (t) t.remove();
}
function onReply(ok, failedText) {
    sending = false;
    var inp = document.getElementById('inp');
    inp.disabled = false;
    if (ok === false) { inp.value = failedText || ''; resizeTA(inp); }
    document.getElementById('sendBtn').disabled = false;
    inp.focus();
}
function cancelPending() {
    sending = false;
    removeTyping();
    var inp = document.getElementById('inp');
    inp.disabled = false;
    document.getElementById('sendBtn').disabled = false;
}
function clearChat() {
    cancelPending();
    document.getElementById('messages').innerHTML =
        '<div class="welcome">__WELCOME_LINE1_JS__<br>__WELCOME_LINE2_JS__</div>';
    window.webkit.messageHandlers.aichat.postMessage(JSON.stringify({action:'clear'}));
}
function scrollBottom() {
    var m = document.getElementById('messages');
    m.scrollTop = m.scrollHeight;
}
document.getElementById('inp').focus();
</script>
</body></html>]]
    return replaceTokens(template, {
        LANG = htmlEscape(L("locale_code")),
        TITLE = htmlEscape(L("chat_title")),
        CLEAR = htmlEscape(L("chat_clear")),
        WELCOME_LINE1_HTML = htmlEscape(L("chat_welcome_line1")),
        WELCOME_LINE2_HTML = htmlEscape(L("chat_welcome_line2")),
        WELCOME_LINE1_JS = jsEscape(htmlEscape(L("chat_welcome_line1"))),
        WELCOME_LINE2_JS = jsEscape(htmlEscape(L("chat_welcome_line2"))),
        INPUT_LABEL = htmlEscape(L("chat_input_label")),
        INPUT_PLACEHOLDER = htmlEscape(L("chat_input_placeholder")),
        INPUT_TOO_LONG_JS = jsEscape(L("chat_input_too_long")),
        MAX_INPUT_LENGTH = tostring(MAX_INPUT_LENGTH),
        MAX_INPUT_CODE_UNITS = tostring(MAX_INPUT_LENGTH * 2),
        SEND = htmlEscape(L("chat_send")),
        THINKING_JS = jsEscape(L("chat_thinking")),
    })
end

--- Build the system prompt, optionally enriched with project context.
---@return table
local function buildSystemMessages()
    local sys = L("chat_system_prompt")
    -- Add current project context if available
    if _G.trackname and _G.trackname ~= "" then
        sys = sys .. "\n\n" .. string.format(L("chat_context_project"), _G.trackname)
        -- _G.clock is an hs.timer userdata (arithmetic throws); read the real
        -- per-track elapsed-seconds counter instead.
        local secs = tonumber(_G["timer_" .. _G.trackname])
        if secs then
            local h = math.floor(secs / 3600)
            local m = math.floor((secs % 3600) / 60)
            sys = sys .. "\n" .. string.format(L("chat_context_session"), h, m)
        end
    end
    return {{ role = "system", content = sys }}
end

--- Handle a user message: call OpenAI and push reply to webview.
---@param text string
local function handleSend(text)
    if _requestPending then return end
    if type(text) ~= "string" then return end
    text = text:match("^%s*(.-)%s*$") or ""
    if text == "" or not utf8text.isWithinLimit(text, MAX_INPUT_LENGTH) then
        if _webview then
            local message = text == "" and L("chat_input_required") or L("chat_input_too_long")
            _webview:evaluateJavaScript(string.format(
                "removeTyping(); addMessage('error','%s'); onReply();", jsEscape(message)))
        end
        return
    end

    _requestGeneration = _requestGeneration + 1
    local requestGeneration = _requestGeneration
    local requestWebview = _webview
    _requestPending = true

    local apiMessages = buildSystemMessages()
    for _, m in ipairs(_messages) do
        apiMessages[#apiMessages + 1] = m
    end
    apiMessages[#apiMessages + 1] = { role = "user", content = text }

    openai.chat(apiMessages, function(reply, err)
        if _webview ~= requestWebview or _requestGeneration ~= requestGeneration then
            print("[LES][ai.chat] stale reply dropped")
            return
        end
        _requestPending = false
        if err or type(reply) ~= "string" or reply == "" then
            local errMsg = err and L("ai_request_failed") or L("ai_empty_response")
            if err == "consent_cancelled" then errMsg = L("ai_consent_cancelled") end
            if err == "credential_failed" then errMsg = L("ai_credential_failed") end
            print("[LES][ai.chat] no reply")
            _webview:evaluateJavaScript(string.format(
                "removeTyping(); addMessage('error','%s'); onReply(false,'%s');", jsEscape(errMsg), jsEscape(text)))
        else
            -- Retain only completed turns. Failed retries must not duplicate
            -- user messages in the next request or increase its token cost.
            local history = {}
            for i = math.max(1, #_messages - MAX_HISTORY + 3), #_messages do
                history[#history + 1] = _messages[i]
            end
            history[#history + 1] = {role = "user", content = text}
            history[#history + 1] = {role = "assistant", content = reply}
            _messages = history
            _webview:evaluateJavaScript(string.format(
                "removeTyping(); addMessage('assistant','%s'); onReply();", jsEscape(reply)))
        end
    end, "chat", function()
        return _webview == requestWebview and _requestGeneration == requestGeneration
    end)
end

--- Toggle the AI chat assistant window.
function chat.toggle()
    if _webview ~= nil then
        _requestPending = false
        _requestGeneration = _requestGeneration + 1
        local closingWebview = _webview
        _webview = nil
        _uc = nil
        closingWebview:delete()
        return
    end

    _requestGeneration = _requestGeneration + 1
    _requestPending = false
    _messages = {}

    _uc = hs.webview.usercontent.new("aichat")
    _uc:setCallback(function(msg)
        if not acceptsMessage(msg, _webview) then return end
        if type(msg) ~= "table" then return end
        local body = msg.body
        -- JS sends JSON.stringify(...); also accept a bridged table for safety
        if type(body) == "string" then
            local ok, decoded = pcall(hs.json.decode, body)
            if not ok or type(decoded) ~= "table" then return end
            body = decoded
        end
        if type(body) ~= "table" then return end
        if body.action == "send" and type(body.text) == "string" then
            handleSend(body.text)
        elseif body.action == "clear" then
            _requestGeneration = _requestGeneration + 1
            _requestPending = false
            _messages = {}
        end
    end)

    local screen = hs.screen.mainScreen():frame()
    local frame = windowframe.right(screen, 460, 580, 12,
        math.max(12, math.floor((screen.h - 580) / 2)))

    _webview = hs.webview.new(
        frame,
        { developerExtrasEnabled = false },
        _uc
    )
    if _webview == nil then return end
    local currentWebview = _webview
    _webview:deleteOnClose(true)
    _webview:windowStyle({ "titled", "closable", "resizable", "nonactivating" })
    _webview:windowTitle(L("chat_title"))
    _webview:level(hs.drawing.windowLevels.floating)
    _webview:allowTextEntry(true)
    _webview:html(buildHTML())
    _webview:windowCallback(function(action)
        if action == "closing" and _webview == currentWebview then
            _requestGeneration = _requestGeneration + 1
            _requestPending = false
            _webview = nil
            _uc = nil
        end
    end)
    _webview:show()
end

return chat
