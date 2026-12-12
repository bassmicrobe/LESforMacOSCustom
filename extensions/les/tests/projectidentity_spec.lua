-- SPDX-License-Identifier: MIT
package.path = package.path .. ";extensions/les/?.lua"

local lfs = require("lfs")
local identity = require("tracking.projectidentity")
local root = os.tmpname()
assert(os.remove(root))
assert(lfs.mkdir(root))
local keys = {forProject = function(value) return value .. "_key" end}

local function fixture()
    for _, dir in ipairs({"notes", "set-mappings"}) do
        local path = root .. "/" .. dir
        lfs.mkdir(path)
        for name in lfs.dir(path) do
            if name ~= "." and name ~= ".." then assert(os.remove(path .. "/" .. name)) end
        end
    end
    local state = {prompts=0, secure=true, answer="Link", document="file:///tmp/First/Song.als"}
    local env = setmetatable({
        ScriptUserResourcesPath=root,
        hs={
            fs={lock=lfs.lock,symlinkAttributes=lfs.symlinkattributes},
            hash={SHA256=function(raw)
                local h=0
                for i = 1,#raw do h=(h*31 + raw:byte(i)) % 0xFFFFFFFF end
                return string.format("%064x",h)
            end},
            axuielement={windowElement=function()
                return {attributeValue=function() return state.document end}
            end},
            dialog={blockAlert=function()
                state.prompts = state.prompts + 1
                return state.answer
            end},
            alert={show=function() state.warned=true end}
        },
        L=function() return "en" end,print=function() end,
        SetSecureFileMode=function() return state.secure end,
        ShellCreateDirectory=function()return true end,
    },{__index=_G})
    env._G=env
    local origin = root.."/notes/Song_key.json"
    local f = assert(io.open(origin,"wb"))
    assert(f:write("untouched"))
    assert(f:close())
    return state, function() return identity.resolve(env, {}, "Song", keys) end,origin
end

describe("Live document identity",function()
    it("associates older data with just one same-name set without storing its raw path",function()
        local state, resolve, origin = fixture()
        local first = resolve()
        assert.is_true(first.inherit)
        state.document="/tmp/Other/Song.als"
        local second = resolve()
        assert.are_not.equal(first.id,second.id)
        assert.is_false(second.inherit)
        state.document="/tmp/First/Song.als"
        assert.is_true(resolve().inherit)
        assert.are.equal(1,state.prompts)
        local mapping = assert(io.open(root.."/set-mappings/Song_key.origin"))
        assert.are.equal(first.id,mapping:read("*a"))
        assert(mapping:close())
        local original=assert(io.open(origin))
        assert.are.equal("untouched",original:read("*a"))
        assert(original:close())
    end)
    it("allows linking a different set after explicitly keeping one separate",function()
        local state,resolve = fixture()
        state.answer="Keep Separate"
        assert.is_false(resolve().inherit)
        assert.is_false(resolve().inherit)
        assert.are.equal(1,state.prompts)
        state.answer="Link"
        state.document="file:///tmp/Another/Song.als"
        assert.is_true(resolve().inherit)
        assert.are.equal(2,state.prompts)
    end)
    it("never imports data after an uncommitted link",function()
        local state,resolve = fixture()
        state.secure=false
        local project=resolve()
        assert.is_false(project.inherit)
        local file,err=identity.open(nil, project, function() return "" end)
        assert.is_nil(file)
        assert.is_string(err)
        assert.is_true(state.warned)
        assert.is_nil(lfs.attributes(root.."/set-mappings/Song_key.origin"))
        state.secure=true
        assert.is_true(resolve().inherit)
    end)
    it("leaves damaged link records untouched and blocks a blank rewrite",function()
        local _,resolve=fixture()
        local path=root.."/set-mappings/Song_key.origin"
        local file=assert(io.open(path,"w"))
        assert(file:write("missing"))
        assert(file:close())
        assert.is_true(resolve().blocked)
        local old=assert(io.open(path))
        assert.are.equal("missing",old:read("*a"))
        assert(old:close())
    end)
    it("falls back to ordinary title storage for unavailable or unsupported AX values",function()
        local state,resolve = fixture()
        for _, value in ipairs({false, {}, "https://example.invalid/Song.als", "file://other/Song.als",
            "file:///tmp/%00.als", "/tmp/../other.als","/tmp/song.txt", "file:///tmp/%GG.als"}) do
            state.document=value
            assert.are.equal("Song", resolve())
        end
        assert.are.equal(0,state.prompts)
    end)
    it("never treats an arbitrary table's id as a path",function()
        assert.has_error(function() identity.key({id="../x",name="Song"},keys) end)
    end)
    it("rejects linked document data instead of following it or showing the legacy file",function()
        local _,resolve,origin=fixture()
        local project=resolve()
        local env={io=io,hs={fs={symlinkAttributes=lfs.symlinkattributes}}}
        local link=root.."/notes/"..project.id..".json"
        assert(lfs.link(origin,link,true))
        local file,err=identity.open(env,project,function()return link end,function()return origin end)
        assert.is_nil(file)
        assert.is_string(err)
    end)
end)
