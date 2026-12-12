-- Run through scripts/test-les-runtime.m, not a live Hammerspoon session.
local app, sampleINI = arg[1], arg[2]
local home = assert(os.getenv("HOME"))
assert(home:match("^/tmp/les%-fixture%-%w+$"), "isolated CLI host required")
local temp = home .. "/日本語 と音楽 🎧"
local src = app .. "/Contents/Resources/extensions"
local les = src .. "/hs/les"
package.path = les .. "/?.lua;" .. src .. "/?.lua"
package.cpath = app .. "/Contents/Frameworks/?.dylib"
hs = {
    fs = require("hs.libfs"), host = require("hs.libhost"), timer = require("hs.libtimer"),
    json = require("hs.json"), hash = require("hs.hash"), menubar = require("hs.libmenubar"),
}
local function read(path)
    local f = assert(io.open(path, "rb"))
    local data = assert(f:read("*a"))
    assert(f:close())
    return data
end

assert(hs.fs.mkdir(temp))
ScriptUserPath = temp
ScriptUserResourcesPath = temp .. "/resources"
function GetDataPath(name) return temp .. "/" .. name end
function L(key) return key end
require("helpers")
require("util.io")
require("settings")
assert(ShellCreateDirectory(ScriptUserResourcesPath))

local guarded = GetDataPath("competition")
local guard = require("util.fileguard")
assert(guard(_ENV, guarded, function() return lockedElsewhere(guarded .. ".lock") end))
assert(not lockedElsewhere(guarded .. ".lock"))
print("locks: denied competing process during write and released after completion")

local original = "autoadd = 0\n; keep original comment\n"
local settingsPath = GetDataPath("settings.ini")
assert(ShellOverwriteFile(original, settingsPath))
assert(settingsManager:init())
local backup
for name in hs.fs.dir(temp) do
    if name:match("^settings_%d+%.ini$") then backup = GetDataPath(name) end
end
assert(backup and read(backup) == original)
assert(hs.fs.attributes(backup, "permissions") == "rw-------")
assert(hs.fs.attributes(settingsPath, "permissions") == "rw-------")
assert(hs.fs.attributes(temp, "permissions") == "rwx------")
local candidate, revision = settingsManager:readSnapshot()
assert(candidate.autoadd.value == 0 and revision)
local ok, newRevision = settingsManager:writeFromGui({autoadd="1"}, revision)
assert(ok and newRevision and newRevision ~= revision)
local savedSettings = read(settingsPath)
local stale, reason = settingsManager:writeFromGui({autoadd="0"}, revision)
assert(not stale and reason == "conflict" and read(settingsPath) == savedSettings)
assert(settingsManager:init() and settingsManager:getVal("autoadd") == 1)
assert(ShellCopy(backup, settingsPath, true) and read(settingsPath) == original)
assert(settingsManager:init() and settingsManager:getVal("autoadd") == 0)
print("settings: migrated, protected, saved, rejected conflict, restored and reopened")

local format = require("util.menuconfigformat")
local valid = require("util.menuconfigvalidation")
local function count(m)
    local n = #m.nocategory
    for _, cat in ipairs(m.categories) do n = n + #cat.plugins end
    return n
end
local menuPath = GetDataPath("menuconfig.ini")
local sample = read(sampleINI)
assert(ShellOverwriteFile(sample, menuPath))
local data = assert(format.parse(sample))
local normalized = assert(valid.normalize(data, data.comments))
local rewritten = format.serialize(normalized, data.hasReadme)
local reopened = assert(format.parse(rewritten))
assert(count(reopened) == count(data) and count(data) > 0)
assert(format.serialize(assert(valid.normalize(reopened, reopened.comments)), reopened.hasReadme) == rewritten)

require("menus.plugin")
require("menus.keys.menu")
assert(#ShiftDoubleRightClickMenu > 0)
local rootCount
for _ = 1, 10 do
    clearcategories()
    assert(buildPluginMenu() and #menu > 0)
    rootCount = rootCount or #menu
    assert(rootCount == #menu)
    assert(rebuildRcMenu())
    assert(not pluginMenu:isInMenuBar() and not pianoMenu:isInMenuBar())
end
pluginMenu:delete()
pianoMenu:delete()
print("menu: round-trip entries", count(data), "hidden popup cycles", 10, "root items", rootCount)

local scanner = require("vst.scannerstorage")(_ENV)
local plugins = {["テスト VST 🎹"] = {category="Utility", format="VST3"}}
assert(scanner.appendToMenuconfig(plugins) == 1)
assert(scanner.appendToMenuconfig(plugins) == 0)
assert(count(format.parse(read(menuPath))) == count(data) + 1)
local previous = read(menuPath)
local saved, _, bak = scanner.saveGeneratedMenuconfig(plugins)
assert(saved and read(GetDataPath(bak)) == previous)
assert(ShellCopy(GetDataPath(bak), menuPath) and read(menuPath) == previous)
assert(scanner.saveCache({plugins=plugins, scanned_at=1}))
assert(scanner.loadCache().plugins["テスト VST 🎹"].category == "Utility")
print("scanner: append, repeat, regenerate, restore and cache passed")

local project = "テスト 曲 🎧"
local pn = require("tracking.projectnotes")
local tn = require("tracking.tracknotes")
assert(pn.addNote(project, "テスト 🌕"))
assert(tn.addNote(project, "リード", "保存 🎵"))
local note = pn.load(project)[1]
assert(note.body == "テスト 🌕")
assert(tn.loadAll(project)["リード"][1].body == "保存 🎵")
assert(pn.deleteNote(project, note.id) and #pn.load(project) == 0)
local stats = require("tracking.pluginstats")
assert(stats.toggleFavorite(project) and stats.isFavorite(project))
print("notes: added, reopened, deleted; saved favorite")

-- Use the real LuaSkin data round-trip, stubbing only the chooser window.
local chooser
hs.chooser = {new=function(callback)
    local function chain(self) return self end
    chooser = {callback=callback, placeholderText=chain, searchSubText=chain,
        rows=chain, width=chain, show=chain, delete=chain,
        choices=function(self, rows) self.rowsData = choiceRoundTrip(rows); return self end}
    return chooser
end}
local selections = 0
menu = {{title=project, fn=function() selections=selections+1 end}}
require("menus.chooser")
openPluginChooser()
for _, row in ipairs(chooser.rowsData) do
    if not row.action then chooser.callback(row) end
end
assert(selections == 2, "ordinary and favorite selections must reach their Lua actions")
print("chooser: ordinary and favorite choices delivered through LuaSkin")

-- No message ports, user defaults, real installation prefix or live app.
local fs = hs.fs
local expectedPort = "org.les.Live-Enhancement-Suite-Custom"
local bindings = {Hammerspoon = "other host"}
local ipcEnabled = false
local api = {
    ["hs.libipc"] = {localPort = function(name)
        if bindings[name] then error("port in use") end
        bindings[name] = "fixture"
        return {}
    end},
    ["hs.timer"] = {doEvery = function() return {} end},
    ["hs.settings"] = {get = function(key) if key == "LESAllowIPC" then return ipcEnabled end end},
    ["hs.logger"] = {new = function() return {} end},
    ["hs.json"] = hs.json, ["hs.fnutils"] = {}, ["hs.fs"] = fs,
}
local env = setmetatable({
    hs = {processInfo = {bundleID = expectedPort, frameworksPath = app .. "/Contents/Frameworks",
        resourcePath = app .. "/Contents/Resources"}},
    require = function(key) return assert(api[key], key) end,
}, {__index = _G})
local blocked = assert(loadfile(src .. "/hs/ipc.lua", "t", env))()
assert(not blocked.__default and not bindings[expectedPort], "CLI listener must be opt-in")
ipcEnabled = true
local ipc = assert(loadfile(src .. "/hs/ipc.lua", "t", env))()
assert(ipc.__default and bindings[expectedPort] == "fixture" and bindings.Hammerspoon == "other host",
    "the host port collided with the upstream app")
ipcEnabled = false
assert(ipc.__defaultHandler(nil, 900, "") == "LES IPC disabled")
ipcEnabled = true
local function checkInstall(path)
    assert(fs.mkdir(path))
    for _, part in ipairs({"/bin", "/share", "/share/man", "/share/man/man1"}) do
        assert(fs.mkdir(path .. part))
    end
    local bin, man = path .. "/bin/hs", path .. "/share/man/man1/hs.1"
    assert(ipc.cliStatus(path, true) == false)
    assert(ipc.cliInstall(path, true) == true and ipc.cliStatus(path, true) == true)
    assert(ipc.cliUninstall(path, true) == true)
    assert(not fs.symlinkAttributes(bin) and not fs.symlinkAttributes(man))
    assert(ShellOverwriteFile("keep", bin))
    assert(fs.link(settingsPath, man, true))
    assert(ipc.cliStatus(path, true) == "broken")
    local saved = read(settingsPath)
    local installed = ipc.cliInstall(path, true)
    local removed = ipc.cliUninstall(path, true)
    assert(fs.symlinkAttributes(bin, "mode") == "file" and fs.symlinkAttributes(man, "mode") == "link",
        "a foreign file or link was removed")
    assert(installed == false and removed == false)
    assert(read(bin) == "keep" and read(man) == saved)
    assert(os.remove(bin) and os.remove(man))
    assert(fs.link(path .. "/missing", bin, true))
    assert(ipc.cliUninstall(path, true) == false and fs.symlinkAttributes(bin, "mode") == "link")
    assert(os.remove(bin))
    local firstLink
    local failing = setmetatable({link = function(target, link, symbolic)
        if link == man then return nil, "failed" end
        firstLink = link
        return fs.link(target, link, symbolic)
    end}, {__index = fs})
    local deps = setmetatable({["hs.fs"] = failing, ["hs.libipc"] = {localPort = function() return {} end}}, {__index = api})
    local failureEnv = setmetatable({require = function(key) return assert(deps[key]) end}, {__index = env})
    local partial = assert(loadfile(src .. "/hs/ipc.lua", "t", failureEnv))()
    assert(partial.cliInstall(path, true) == false and firstLink == bin)
    assert(not fs.symlinkAttributes(bin) and not fs.symlinkAttributes(man))
    assert(ipc.cliInstall(path, true) == true)
    assert(os.remove(man))
    assert(fs.link(settingsPath, man, true))
    assert(ipc.cliUninstall(path, true) == false)
    assert(fs.symlinkAttributes(bin, "mode") == "link" and read(man) == saved)
    assert(os.remove(man))
    assert(ipc.cliUninstall(path, true) == true and not fs.symlinkAttributes(bin))
end
checkInstall(temp .. "/cli")
checkInstall(temp .. "/cli $name ' 🎵")
print("cli: install, uninstall, conflict, dangling link and rollback passed")
