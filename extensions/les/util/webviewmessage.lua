-- SPDX-License-Identifier: MIT
-- Only the active panel's top-level HTML document may call its native bridge.
-- The host supplies webView and frameInfo, independently of the JS message body.
local function acceptsMessage(message, activeView)
    if not activeView or type(message) ~= "table" or message.webView ~= activeView then return false end
    local frame = message.frameInfo
    if type(frame) ~= "table" or frame.mainFrame ~= true then return false end
    -- Panels use :html(...) without a base URL, never a remote document.
    local origin = frame.securityOrigin
    return type(origin) == "table" and origin.host == "" and origin.protocol == ""
end

return acceptsMessage
