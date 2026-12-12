--  SPDX-License-Identifier: MIT

package.path = package.path .. ";extensions/les/?.lua"

local dkjson = require("dkjson")
local lfs = require("lfs")

local TEST_DIR = "/tmp/les_projectnotes_test"

local function mkdir(path)
    local current = ""
    for part in path:gmatch("[^/]+") do
        current = current .. "/" .. part
        lfs.mkdir(current)
    end
end

local uuidSequence = 0
local hsGlobal = rawget(_G, "hs") or {}
hsGlobal.json = {
    decode = function(raw)
        local value, _, err = dkjson.decode(raw, 1, nil)
        if err then error(err) end
        return value
    end,
    encode = function(value, pretty)
        return dkjson.encode(value, {indent = pretty == true})
    end,
}
hsGlobal.timer = hsGlobal.timer or {}
hsGlobal.timer.secondsSinceEpoch = function() return 1234567890 end
hsGlobal.host = hsGlobal.host or {}
hsGlobal.host.uuid = function()
    uuidSequence = uuidSequence + 1
    return "project-note-" .. tostring(uuidSequence)
end
hsGlobal.hash = hsGlobal.hash or {
    SHA256 = function(value)
        local total = 0
        for index = 1, #value do total = (total + value:byte(index) * index) % 0xFFFFFFFF end
        return string.format("%064x", total)
    end,
}
rawset(_G, "hs", hsGlobal)

rawset(_G, "ScriptUserResourcesPath", TEST_DIR)
rawset(_G, "strJoinPaths", function(left, right) return left .. "/" .. right end)
rawset(_G, "ShellCreateDirectory", mkdir)

package.loaded["util.noteid"] = nil
package.loaded["tracking.projectnotes"] = nil
local projectnotes = require("tracking.projectnotes")

local function clearNotes()
    mkdir(TEST_DIR .. "/notes")
    for entry in lfs.dir(TEST_DIR .. "/notes") do
        if entry ~= "." and entry ~= ".." then os.remove(TEST_DIR .. "/notes/" .. entry) end
    end
end

describe("project notes storage", function()
    before_each(clearNotes)

    it("keeps the original bytes before normalizing a partly damaged array",function()
        local path = TEST_DIR .. "/notes/" .. require("util.storagekey").forProject("fixture") .. ".json"
        local original = '[{"timestamp":42,"body":"keep"},{"body":"missing time"}]'
        local f = assert(io.open(path,"w"))
        assert(f:write(original))
        assert(f:close())
        local oldSecure, oldFs = rawget(_G,"SetSecureFileMode"), hsGlobal.fs
        rawset(_G,"SetSecureFileMode",function() return false end)
        hsGlobal.fs = {symlinkAttributes=lfs.symlinkattributes, lock=lfs.lock}
        local denied = projectnotes.addNote("fixture","new")
        rawset(_G,"SetSecureFileMode",function() return true end)
        local saved = projectnotes.addNote("fixture","new")
        rawset(_G,"SetSecureFileMode",oldSecure)
        hsGlobal.fs = oldFs
        assert.is_false(denied)
        assert.is_true(saved)
        local backup = assert(io.open(path .. ".quarantine","r"))
        assert.are.equal(original,backup:read("*a"))
        assert(backup:close())
        local notes = projectnotes.load("fixture")
        assert.are.equal(2,#notes)
        assert.are.equal("keep",notes[1].body)
        assert.are.equal("new",notes[2].body)
    end)

    it("isolates same-name sets and imports only explicitly selected legacy data",function()
        local a = {name="fixture",id="set_"..string.rep("a",64),inherit=true}
        local b = {name="fixture",id="set_"..string.rep("b",64),inherit=false}
        assert.is_true(projectnotes.addNote("fixture","original"))
        assert.is_true(projectnotes.addNote(a,"first"))
        assert.is_true(projectnotes.addNote(b,"second"))
        assert.are.equal("original",projectnotes.load(a)[1].body)
        assert.are.equal("first",projectnotes.load(a)[2].body)
        assert.are.equal("second",projectnotes.load(b)[1].body)
        assert.are.equal(1,#projectnotes.load("fixture"))
    end)

    it("does not shadow an unexpected project object with new notes", function()
        local path = TEST_DIR .. "/notes/fixture.json"
        local file = assert(io.open(path, "w"))
        assert(file:write('{"timestamp":1,"body":"keep"}'))
        assert(file:close())
        assert.is_false(projectnotes.addNote("fixture", "new note"))
        for name in lfs.dir(TEST_DIR .. "/notes") do
            assert.is_true(name == "." or name == ".." or name == "fixture.json")
        end
    end)

    it("does not overwrite damaged JSON when a new note is added", function()
        local path = TEST_DIR .. "/notes/fixture.json"
        local file = assert(io.open(path, "w"))
        assert(file:write("{damaged"))
        assert(file:close())
        assert.is_false(projectnotes.addNote("fixture", "new note"))
        local stored = assert(io.open(path, "r"))
        assert.are.equal("{damaged", stored:read("*a"))
        assert(stored:close())
        local entries = 0
        for name in lfs.dir(TEST_DIR .. "/notes") do
            if name ~= "." and name ~= ".." then entries = entries + 1 end
        end
        assert.are.equal(1, entries)
    end)

    it("ignores non-finite and unrepresentable note timestamps", function()
        local file = assert(io.open(TEST_DIR .. "/notes/fixture.json", "w"))
        assert(file:write(' [{"timestamp":"1e309","body":"bad"},{"timestamp":"1e30","body":"bad"}] '))
        assert(file:close())
        assert.has_no.errors(function() assert.same({}, projectnotes.load("fixture")) end)
    end)

    it("assigns stable legacy ids while sanitizing records", function()
        local legacy = TEST_DIR .. "/notes/fixture.json"
        local file = assert(io.open(legacy, "wb"))
        assert(file:write([[
            [{"timestamp":12.9,"body":"first"},{"timestamp":"12","body":"second"}]
        ]]))
        assert(file:close())

        assert.are.same({
            {id = "legacy-12-1", timestamp = 12, body = "first"},
            {id = "legacy-12-2", timestamp = 12, body = "second"},
        }, projectnotes.load("fixture"))
    end)

    it("deletes only the selected note when timestamps collide", function()
        assert.is_true(projectnotes.addNote("fixture", "first"))
        assert.is_true(projectnotes.addNote("fixture", "second"))

        local notes = projectnotes.load("fixture")
        assert.are.equal(2, #notes)
        assert.are_not.equal(notes[1].id, notes[2].id)
        assert.are.equal(notes[1].timestamp, notes[2].timestamp)

        assert.is_true(projectnotes.deleteNote("fixture", notes[1].id))
        local remaining = projectnotes.load("fixture")
        assert.are.equal(1, #remaining)
        assert.are.equal(notes[2].id, remaining[1].id)
    end)
end)
