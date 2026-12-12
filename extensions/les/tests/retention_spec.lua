-- SPDX-License-Identifier: MIT
package.path = package.path .. ";extensions/les/?.lua"

local lfs = require("lfs")
local retention = require("util.retention")
local root = os.tmpname()
assert(os.remove(root))
assert(lfs.mkdir(root))
local function fixture()
    for name in lfs.dir(root) do
        if name ~= "." and name ~= ".." then assert(os.remove(root.."/"..name)) end
    end
    local env = setmetatable({
        hs = {fs={symlinkAttributes=lfs.symlinkattributes, lock=lfs.lock, dir=lfs.dir}},
        ScriptUserPath=root,enabledebug=1,SetSecureFileMode=function()return true end,print=function()end,
    },{__index=_G})
    env._G=env
    return env
end

local function write(name,value)
    local f = assert(io.open(root.."/"..name,"w"))
    assert(f:write(value))
    assert(f:close())
end

local function read(name)
    local f = assert(io.open(root.."/"..name,"r"))
    local value = assert(f:read("*a"))
    assert(f:close())
    return value
end

describe("bounded debug and backup retention",function()
    it("rejects linked logs, including a hard link, and never writes when disabled",function()
        local env=fixture()
        local path = root.."/debug.log"
        env.enabledebug=0
        retention.debug(env,"test","disabled")
        assert.is_nil(lfs.symlinkattributes(path))
        env.enabledebug=1
        write("private","keep")
        for _,symlink in ipairs({true,false}) do
            assert(lfs.link(root.."/private",path,symlink))
            assert.is_false(retention.debug(env,"test","linked"))
            assert.are.equal("keep",read("private"))
            assert(os.remove(path))
        end
    end)
    it("rotates into available slots and stops without replacing retained logs",function()
        local env=fixture()
        local full=string.rep("x",1024*1024)
        write("debug.log",full)
        write("debug.log.1","keep")
        assert.is_true(retention.debug(env,"test","fresh"))
        assert.are.equal(full,read("debug.log.2"))
        assert.matches("fresh",read("debug.log"),1,true)
        write("debug.log",full)
        assert.is_false(retention.debug(env,"test","discarded"))
        assert.are.equal("keep",read("debug.log.1"))
        assert.are.equal(full,read("debug.log"))
        assert.are.equal(full,read("debug.log.2"))
    end)
    it("requires private permissions before the first byte and retries after refusal",function()
        local env=fixture()
        env.SetSecureFileMode=function() return false end
        assert.is_false(retention.debug(env,"test","secret"))
        assert.are.equal("",read("debug.log"))
        env.SetSecureFileMode=function() return true end
        assert.is_true(retention.debug(env,"test","ok"))
        assert.matches("ok",read("debug.log"),1,true)
    end)
    it("offers manual cleanup only outside both the ten newest and last thirty days",function()
        local env=fixture()
        local now = 1790000000
        for i=1,10 do write("menuconfig_"..(now-86400*60+i)..".ini","keep") end
        assert.are.equal(0,retention.reviewCount(env,now))
        write("menuconfig_"..now..".ini","new")
        write("unrelated.ini","keep")
        assert.are.equal(1,retention.reviewCount(env,now))
        assert.are.equal("keep",read("menuconfig_"..(now-86400*60+1)..".ini"))
        env=fixture()
        for i=1,12 do write("menuconfig_"..(now-i)..".ini","new") end
        assert.are.equal(0,retention.reviewCount(env,now))
    end)
end)
