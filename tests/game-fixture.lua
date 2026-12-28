-- The game's objects as Lua really gets them, for tests.
--
-- A plain Lua table is kinder than the game: it can be counted, compared, kept and asked for any
-- name. Code that leans on that passes its test and fails in the game. The objects made here refuse
-- what the extender's objects refuse. Each rule is read from the extender's source (external/bg3se,
-- BG3Extender/Lua/Shared/Proxies and Lua/Libs/ClientGraph.inl) or a logged error, never guessed; one
-- that is found to differ from the game is corrected here, once, for every test.
--
--   local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
--   local slot = game.view("ls.VMInventorySlot", { Index = 0, Object = game.none })
--   local bag = game.view("ls.VMInventory", { Slots = game.list("Noesis::BaseCollection", { slot }) })
--   Ext.Graph = game.graph(function() return canvas end)
--   game.update(function() nav.tick() end)      -- what was handed out inside is dead afterwards
--
-- What a test builds are definitions, plain tables it may change at any time (bag.props.Name = "x").
-- The code under test never sees them: each read hands out an object, good for the running call.
--
-- What this cannot know is whether a definition has the shape of the real thing. Take names, types,
-- empty fields and the order of a list from a log, the XAML or the extender's headers, and say in
-- the test which one. A field the game leaves empty is written as game.none, so that it is seen.
--
-- Not covered: sets, bit fields, writing to objects, and objects used as table keys across calls.
local Host = assert(GameObjects, "this lua-check is older than tests/game-fixture.lua: build the tests again")
local M = {}
local OBJECT, LIST, VALUE = 1, 2, 3
local definitions, serial, lifetime = {}, 0, 1
local none = setmetatable({}, { __tostring = function() return "game.none" end })

local function definition(value) return type(value) == "table" and rawget(value, "gameKind") and value or nil end

local function hand(value)
    if value == none then return nil end
    if type(value) == "table" and rawget(value, "gameRaw") then return value.gameRaw end
    local d = definition(value)
    if d then return Host.create(d.gameKind, d.gameId, d.gameKind == VALUE and 0 or lifetime) end
    if type(value) == "table" then
        error("a plain table stands where the game has an object: use game.view, struct, list, map, enum, entity or raw", 0)
    end
    return value
end

-- The definition behind an object, and whether the call that got the object still runs.
local function behind(object)
    local kind, id, born = Host.inspect(object)
    if not kind then return nil end
    return definitions[id], kind == VALUE or born == lifetime
end

local function living(object, param, wanted)
    local d, alive = behind(object)
    if not d or wanted and d.gameKind ~= wanted then
        error(string.format("Param %d: expected a light C++ object, got %s", param, d and d.Type or type(object)), 0)
    end
    if not alive then error(string.format("Param %d: got %s whose lifetime has expired", param, d.Type), 0) end
    return d
end

local function define(kind, shape, name, fields)
    serial = serial + 1
    local d = fields or {}
    d.gameKind, d.gameShape, d.gameId, d.Type = kind, shape, serial, name
    definitions[serial] = d
    return setmetatable(d, { __tostring = function() return name .. ":" .. d.gameId end })
end

local index = {}
function index.view(d, key)
    if key == "Type" then return d.Type end
    if key == "GetProperty" then
        -- Unlike a direct read, this one answers nil for an unknown name and writes a line to the log.
        return function(object, name) return hand(living(object, 1, OBJECT).props[name]) end
    end
    if type(rawget(d, key)) == "function" then return rawget(d, key) end
    return index.struct(d, key)
end
function index.struct(d, key)
    local value = d.props[key]
    if value == nil then
        error(string.format("Property does not exist: %s::%s - property does not exist", d.Type, tostring(key)), 0)
    end
    return hand(value)
end
function index.list(d, key)
    local number = math.tointeger(tonumber(key))
    if not number then error("bad argument #2 to '__index' (number expected, got " .. type(key) .. ")", 0) end
    return hand(d.items[number])
end
function index.map(d, key) return hand(d.items[key]) end
function index.enum(d, key)
    if key == "Label" then return d.label elseif key == "Value" then return d.value elseif key == "EnumName" then return d.Type end
    error("Enum values have no property named '" .. tostring(key) .. "'", 0)
end
function index.entity(d, key)
    local value = d.components[key]
    if value == nil then
        error("Not a valid EntityProxy method or component type: " .. tostring(key)
            .. " (a component the entity lacks is written as game.none)", 0)
    end
    return hand(value)
end

local function size(d)
    if d.gameShape == "list" then return #d.items end
    local count = 0
    for _ in pairs(d.items) do count = count + 1 end
    return count
end

local function sameValue(d, other)
    local o = behind(other)
    if d.gameShape == "entity" then return o == d end
    if o then return o.gameShape == "enum" and o.Type == d.Type and o.value == d.value end
    return other == d.label or other == d.value
end

Host.hooks({
    index = function(object, key)
        local d = living(object, 1)
        return index[d.gameShape](d, key)
    end,
    newindex = function(object) error("game.fixture: writing to " .. living(object, 1).Type .. " is not covered", 0) end,
    len = function(object) return size(living(object, 1)) end,
    -- Lua calls this with the two sides in the order they were written. An object looks only at the
    -- first one for itself: object == "text" is false, "text" == object raises, and so does an
    -- expired object on the left, even against nil. Entities and enum values look at both sides.
    eq = function(left, right)
        local l, r = behind(left), behind(right)
        if l and l.gameKind == VALUE then return sameValue(l, right) end
        if r and r.gameKind == VALUE then return sameValue(r, left) end
        return living(left, 1) == r
    end,
    lt = function(left, right)
        local l, r = behind(left), behind(right)
        local function order(d, value) return d and (d.gameShape == "enum" and d.value or d.gameId) or tonumber(value) end
        local a, b = order(l, left), order(r, right)
        return a ~= nil and b ~= nil and a < b
    end,
    pairs = function(object)
        local d = living(object, 1)
        local keys = {}
        if d.gameShape == "list" then for i = 1, #d.items do keys[i] = i end
        else
            for key in pairs(d.items or d.props) do keys[#keys + 1] = key end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        end
        local at = 0
        return function(walked)
            at = at + 1
            local held = living(walked, 1)
            if keys[at] ~= nil then return keys[at], hand((held.items or held.props)[keys[at]]) end
        end, object, nil
    end,
    tostring = function(object)
        local d, alive = behind(object)
        if d.gameShape == "enum" then return d.label end
        if d.gameShape == "entity" then return string.format("Entity (%016x)", d.gameId) end
        return string.format("%s (%016X%s)", d.Type, d.gameId, alive and "" or ", DEAD REFERENCE")
    end,
    name = function(object) return (behind(object)).Type end,
})

function M.new()
    local game = { none = none, updating = false }

    -- An object of the interface: a widget, or a view model behind it.
    function game.view(name, props, children)
        return define(OBJECT, "view", name, { props = props or {}, children = children or {} })
    end
    -- A component or any other structure. An unknown field raises.
    function game.struct(name, fields) return define(OBJECT, "struct", name, { props = fields or {} }) end
    -- Counted by #, read by number from 1. Any name raises, Count and Type too.
    function game.list(name, items) return define(LIST, "list", name, { items = items or {} }) end
    function game.map(name, items) return define(LIST, "map", name, { items = items or {} }) end
    function game.enum(name, label, value) return define(VALUE, "enum", name, { label = label, value = value }) end
    -- An entity may be kept from call to call; the components read from it may not.
    function game.entity(components) return define(VALUE, "entity", "Entity", { components = components or {} }) end
    -- A stand-in of the test's own, handed out as it is. Say in the test what it stands for.
    function game.raw(value) return { gameRaw = value } end

    -- The object the code under test would get now for a definition.
    game.hand = hand
    -- The definition behind an object, for a test's own command or check.
    function game.behind(object) return (behind(object)) end

    -- One call from the extender into Lua: a net message, a console line, a key event. What it was
    -- handed is dead when it ends.
    function game.call(fn, ...)
        local results = table.pack(pcall(fn, ...))
        lifetime = lifetime + 1
        if not results[1] then error(results[2], 0) end
        return table.unpack(results, 2, results.n)
    end
    -- The client update: a call in which the interface may be read.
    function game.update(fn, ...)
        assert(not game.updating, "an update inside an update")
        game.updating = true
        local results = table.pack(pcall(game.call, fn, ...))
        game.updating = false
        if not results[1] then error(results[2], 0) end
        return table.unpack(results, 2, results.n)
    end

    -- Ext.Graph's reads. A test adds the actions it needs to the table it gets.
    function game.graph(root)
        local graph = {}
        local function open()
            if not game.updating then error("Ext.Graph UI access requires the client update callback", 0) end
        end
        function graph.GetRoot() open(); return hand(root()) end
        function graph.IsAvailable() return true end
        function graph.Read(object, name)
            local d = living(object, 1, OBJECT)
            open()
            local value = d.props[name]
            return value ~= nil, hand(value)
        end
        function graph.Children(object)
            local d = living(object, 1, OBJECT)
            open()
            local children = {}
            for i, child in ipairs(d.children or {}) do children[i] = hand(child) end
            return children
        end
        return graph
    end
    return game
end

-- A module as the game loads it: without io, os, package, require and most of debug, and with a load
-- that takes an environment, not a chunk name, as its second argument.
local ABSENT = { io = true, os = true, package = true, require = true, GameObjects = true }
function M.load(path)
    local environment
    local replaced = {
        load = function(text, own)
            if own ~= nil and type(own) ~= "table" then
                error("bad argument #2 to 'load' (table expected, got " .. type(own) .. ")", 0)
            end
            return load(text, nil, "t", own or environment)
        end,
        loadfile = function() error("loadfile() has been disabled for security reasons", 0) end,
        dofile = function() error("dofile() has been disabled for security reasons", 0) end,
        debug = { traceback = debug.traceback, getinfo = debug.getinfo },
    }
    environment = setmetatable({}, {
        __index = function(_, name)
            if ABSENT[name] then return nil end
            if replaced[name] ~= nil then return replaced[name] end
            return _G[name]
        end,
        __newindex = _G,
    })
    return assert(loadfile(path, "t", environment))()
end

return M
