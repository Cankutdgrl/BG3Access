-- The stand-ins of game-fixture.lua against what the extender does. "Source" is external/bg3se,
-- BG3Extender/Lua; "log" is an error a player's game wrote in December 2026.
local root = assert(arg[1])
local Fixture = assert(loadfile(root .. "/tests/game-fixture.lua"))()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function raises(part, fn, message)
    local ok, err = pcall(fn)
    check(not ok, message .. ": it went through")
    check(tostring(err):find(part, 1, true), message .. ": said '" .. tostring(err) .. "'")
end
local game = Fixture.new()

local gale = game.view("ls.VMCharacter", { Name = "Gale", Target = game.none })
local wyll = game.view("ls.VMCharacter", { Name = "Wyll" })
local players = game.list("Noesis::BaseCollection", { gale, wyll })
local root_ = game.view("ls.UIWidget", { DataContext = gale, Players = players }, { wyll })
Ext = { Graph = game.graph(function() return root_ end) }
local Read = Ext.Graph.Read

game.update(function()
    local widget = Ext.Graph.GetRoot()
    local _, one = Read(widget, "DataContext")
    local _, list = Read(widget, "Players")
    check(type(one) == "userdata" and type(list) == "userdata", "an object is userdata, never a table")
    check(one.Type == "ls.VMCharacter" and one.Name == "Gale", "a view model answers its type and its fields")
    check(tostring(one):find("ls.VMCharacter (", 1, true), "an object's text is its type and address")

    -- Length: only lists have one. Log: "attempt to get length of a userdata value".
    check(#list == 2, "a collection is counted by its length")
    raises("attempt to get length of a userdata value", function() return #one end, "an object has no length")
    -- Names on a list. Log: "bad argument #2 to '__index' (number expected, got string)".
    raises("number expected, got string", function() return list.Count end, "a collection has no Count")
    raises("number expected, got string", function() return list.Type end, "nor a Type")
    check(list[1] == one and list[3] == nil and list[0] == nil, "a list counts from 1 and ends with nil")
    local seen = {}
    for i, player in ipairs(list) do seen[i] = player.Name end
    for i, player in pairs(list) do check(player.Name == seen[i], "pairs walks a list as ipairs does") end
    check(#seen == 2 and seen[2] == "Wyll", "ipairs walks a list")

    -- Comparing. Source: Proxies/LuaLightCppObjectMeta.h EqualProxy, External/lua lvm.c luaV_equalobj;
    -- log: "expected a light C++ object, got string".
    local _, again = Read(widget, "DataContext")
    check(one == again and one ~= list[2], "two reads of one object are equal, two objects are not")
    check(not (one == "Gale") and one ~= nil, "an object on the left is unequal to a text and to nil")
    raises("expected a light C++ object, got string", function() return "Gale" == one end, "a text on the left raises")
    raises("expected a light C++ object, got nil", function() return nil == one end, "so does nil on the left")

    -- Unknown and empty fields. Source: LuaCppObjectProxy.inl Index, ClientUI/NsHelpers.inl.
    raises("property does not exist", function() return one.Nmae end, "an unknown field raises")
    check(one.Target == nil and one:GetProperty("Nmae") == nil, "an empty field is nil, and so is GetProperty of an unknown one")
    local found, value = Read(one, "Nmae")
    check(found == false and value == nil, "the graph's read says that it found nothing")
    found, value = Read(one, "Target")
    check(found == true and value == nil, "or that the field is there and empty")
    raises("expected a light C++ object", function() return Read(list, "Count") end, "the graph reads objects, not lists")
    raises("expected a light C++ object, got string", function() return Read("Gale", "Name") end, "nor texts")
    check(Ext.Graph.Children(widget)[1].Name == "Wyll", "children come as a plain table of objects")

    gale.props.Name = "Gale of Waterdeep"
    check(one.Name == "Gale of Waterdeep", "a change in the game is seen by the next read")
end)

-- Life. Source: ClientGraph.inl RequireUpdate; log: "Param 1: got Noesis::BaseComponent whose lifetime has expired".
local kept, keptList
game.update(function() kept = Ext.Graph.GetRoot(); keptList = kept.Players end)
raises("requires the client update", function() return Ext.Graph.GetRoot() end, "no interface outside the update")
game.call(function()
    raises("requires the client update", function() return Read(game.hand(gale), "Name") end, "a net message may not read it either")
end)
game.update(function()
    raises("lifetime has expired", function() return Read(kept, "Name") end, "a kept object is dead in the next update")
    raises("lifetime has expired", function() return kept.Type end, "for a direct read too")
    raises("lifetime has expired", function() return #keptList end, "and a kept list")
    raises("lifetime has expired", function() return kept == nil end, "even asking whether it is nil")
    check(tostring(kept):find("DEAD REFERENCE", 1, true), "only its text still comes")
end)

-- Entities and enum values. Source: LuaEntityProxy.inl, LuaEnumValue.inl.
local guard = game.entity({ Health = game.struct("eoc::HealthComponent", { Hp = 12 }), Death = game.none,
    Side = game.struct("Side", { Relation = game.enum("Relation", "Enemy", 2) }) })
local entity, health
game.call(function() entity = game.hand(guard); health = entity.Health end)
game.call(function()
    check(entity.Health.Hp == 12 and entity.Death == nil, "an entity may be kept; it is asked again for its component")
    raises("lifetime has expired", function() return health.Hp end, "the component may not be kept")
    raises("Not a valid EntityProxy", function() return entity.Healht end, "a misspelt component raises")
    check(entity == game.hand(guard) and not ("guard" == entity) and entity ~= nil, "entities compare with anything, on both sides")
    local relation = entity.Side.Relation
    check(relation == "Enemy" and "Enemy" == relation and relation == 2 and relation ~= "Ally", "an enum value equals its label and number")
    check(relation.Label == "Enemy" and relation.Value == 2 and tostring(relation) == "Enemy", "and says both")
    raises("no property named 'Name'", function() return relation.Name end, "an enum value has three names only")
    raises("attempt to get length", function() return #entity end, "an entity has no length")
end)

-- A map is read by its keys.
local vars = game.map("Map<FixedString, int32>", { gold = 5 })
game.call(function()
    local map = game.hand(vars)
    check(map.gold == 5 and map.silver == nil and #map == 1, "a map answers its keys, nil for the others, and its size")
end)

-- A test that puts a plain table where the game has an object is told so.
local careless = game.view("ls.VMItem", { Slots = { 1, 2 } })
raises("plain table", function() return game.hand(careless).Slots end, "a plain table is no list")

-- The failure of an update passes on, and the next one starts clean.
raises("inner", function() game.update(function() error("inner") end) end, "an error in an update is the caller's")
check(game.update(function() return Ext.Graph.GetRoot().Type end) == "ls.UIWidget", "and the next update reads again")

-- What a module finds. Source: LuaScripts/SandboxStartup.lua, LuaBinding.cpp loadedlibs, Libs/Utils.inl LoadString.
local path = os.tmpname()
local file = assert(io.open(path, "w"))
file:write([[
return { io = io, os = os, package = package, require = require, utf8 = utf8, traceback = debug.traceback,
    sethook = debug.sethook, named = function() return load("return 1", "=name") end,
    own = function() return load("return x", { x = 3 })() end }
]])
file:close()
local module = Fixture.load(path)
os.remove(path)
check(not module.io and not module.os and not module.package and not module.require and not module.sethook,
    "the game has no io, os, package, require, and little of debug")
check(module.utf8 and module.traceback and module.own() == 3, "it has utf8, a traceback, and load with an environment")
raises("table expected, got string", module.named, "a chunk name for load raises")

print("game-fixture: " .. checks .. " checks passed")
