-- The bag, the equipment and the list a slot opens on the keyboard's character panel, against
-- objects that behave as the game's (tests/game-fixture.lua): what a row says of its item, and
-- what Enter and the item's menu do. Names and nesting are from CharacterPanel.xaml,
-- CharacterSheetTemplates_k.xaml and DataTemplates.xaml (Patch 8).
local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
InventoryGraph = assert(loadfile(root .. "/lua/a11y-graph-inventory.lua"))()
PanelsGraph = assert(loadfile(root .. "/lua/a11y-graph-panels.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local game = assert(loadfile(root .. "/tests/game-fixture.lua"))().new()
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local node = game.view
local function text(s, name) return node("TextBlock", { Text = s, Name = name }) end
local function items(list) return game.list("Noesis::BaseCollection", list) end
local TWO_HANDED, WARES = "h71bfc5dcg7f7dg4f57gbae4g047a4a7f6fc2", "h312452fbg64ddg44d0gaab4g5e3ed03689be"
local loca = { ha1ff7c28g1ddcg41d2g92e4g3b15371c596d = "Equipped", h7660812bg5518g4b67g8fbdg835faf6ef636 = "Equipped by [1]",
    h823595e6g550fg4614gb1ddgdcd323bb4c69 = "Empty", [TWO_HANDED] = '<LSTag Tooltip="TwoHanded">Two-Handed</LSTag>',
    [WARES] = "Wares", heb7ba0d5g7f4cg49e9g9ce2g86cf5e5bd277 = "[Rare]" }
Lang = { t = function(key, fallback) return loca[key] or fallback or key end,
    f = function(key, fallback, ...)
        if not loca[key] then return string.format(fallback, ...) end
        local values = { ... }
        return (loca[key]:gsub("%[(%d)%]", function(i) return tostring(values[tonumber(i)]) end))
    end }

local now, published, queue, spoken = 0, nil, {}, {}
local canvas = node("Canvas")
Ext = { Graph = game.graph(function() return canvas end),
    Loca = { GetTranslatedString = function(handle) return loca[handle] or handle end } }
Pad = { HUD_WIDGETS = { HotBar = true } }
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
function Ext.Graph.FocusControl() return true end
function Ext.Graph.ScrollItemIntoView() return true end
function Ext.Graph.SetControlValue(control, name, value)
    game.behind(control).props[name] = value
    return true
end
local pressed
function Ext.Graph.Activate(control) pressed(game.behind(control)); return true end
function Host.time() return now end
function Host.speak(line) spoken[#spoken + 1] = line end
function Host.log() end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local function snap() return assert(game.update(Host.snapshot)) end
local function perform(...) return game.update(Host.perform, ...) end
local function row(key) for _, e in ipairs(snap().entries) do if e.key == key then return e end end end
local function tick(nav) now = now + 100; game.update(nav.tick) end
local function key(nav, value)
    queue[#queue + 1] = { context = assert(published, "input context published").context, key = value }
    tick(nav)
end
local function last() return spoken[#spoken] or "" end

-- The item's Equipped is an enum of its own (DataTemplates.xaml compares it with NotEquipped; the
-- type's name is in the binary), EquippedBy the wearer.
local function worn(state) return game.enum("gui::VMItem::EPartyEquippedType", state, state == "NotEquipped" and 0 or 1) end
local function item(name, extra)
    local props = { Name = name, Count = 1, EntityUUID = name:lower(), IsNew = false, IsStolen = false,
        IsEquipment = true, Equipped = worn("NotEquipped"), EquippedBy = game.none }
    for k, v in pairs(extra or {}) do props[k] = v end
    return node("ls.VMItem", props)
end
local tav, gale = node("ls.Character", { Name = "Tav" }), node("ls.Character", { Name = "Gale" })
local dagger, rope = item("Dagger"), item("Rope", { IsEquipment = false })
local violin, lute, drum = item("Violin", { Equipped = worn("Equipped"), EquippedBy = tav }), item("Lute"),
    item("Drum", { Equipped = worn("Equipped"), EquippedBy = gale })

local model = node("ls.DCAlchemy", { CurrentPlayer = node("ls.LocalPlayer", { SelectedCharacter = tav, PartyGold = 10 }) })
local function bagCell(it)
    return node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = it }) },
        { node("ls.LSEntityObject", { Name = "invCellBase", DataContext = it }) })
end
local bag = node("ListBox", { Name = "InventoryHolder", HasItems = true }, { bagCell(dagger), bagCell(rope) })
local function slot(slotType, it, how)
    return node("ls.LSButton", { Name = "Equipment" .. slotType .. "Slot", IsEnabled = true, DataContext = node("ls.VMEquipmentSlot",
        { SlotType = game.enum("gui::VMEquipmentSlot::ESlotType", slotType, 1), Item = it or game.none, IsEnabled = true,
          IsNew = false, EquippedType = game.enum("gui::VMEquipmentSlot::EEquippedType", how or (it and "Equipped" or "None"), 1) }) },
        { node("Grid", { Name = "root" }) })
end
local instrument = slot("MusicalInstrument", violin)
local equipment = node("Control", { Name = "EquipmentHolder" }, { instrument })
-- The list a slot opens: each cell an LSButton around invCellBase (SingleClickBaseInvContainerItemStyle).
local function listCell(it)
    return node("ListBoxItem", { DataContext = node("ls.VMInventorySlot", { Object = it }) },
        { node("ls.LSButton", { IsEnabled = true }, { node("ls.LSEntityObject", { Name = "invCellBase", DataContext = it }) }) })
end
local popup = node("ls.LSNineSliceImage", { Name = "EquipmentInvHolder", Visibility = "Collapsed" }, {
    text("Instrument", "EquipmentFilterHeader"),
    node("ListBox", { Name = "PopOutInventoryHolder" }, { listCell(violin), listCell(lute), listCell(drum) }) })
local panel = node("ls.UIWidget", { Name = "CharacterPanel", ContextName = "Alchemy", DataContext = model }, {
    node("Grid", { Name = "CharacterSheetPage" }, { equipment, bag }), popup })
canvas.children = { panel }

-- The list a slot opens marks what is worn, and by whom.
popup.props.Visibility = "Visible"
check(snap().key == "InventoryAvailable", "the slot's list is the screen")
check(row("available/violin").reason == "Equipped", "the worn item of the list says so: " .. tostring(row("available/violin").reason))
check(row("available/lute").reason == nil, "one that nobody wears has no mark")
check(row("available/drum").reason == "Equipped by Gale", "one a companion wears names the wearer: " .. tostring(row("available/drum").reason))
popup.props.Visibility = "Collapsed"
check(row("slot/MusicalInstrument").reason == nil, "the slot itself is not marked, it is the equipment")
check(row("item/dagger").reason == nil, "nor is an item in the bag")

-- Landing on something new takes the mark away, as the pointer does (ClearItemNewFlag(item);
-- UpdateEquipmentSlotNewFlagCommand(slot) on the paperdoll), after the row was said.
local ran = {}
local function command(name, act)
    model.props[name] = node("ls.DelegateCommand")
    model.props[name].CanExecute = function() return true end
    model.props[name].Execute = function(_, parameter)
        ran[#ran + 1] = { name = name, parameter = game.behind(parameter) }
        act(game.behind(parameter).props)
    end
end
command("ClearItemNewFlag", function(props) props.IsNew = false end)
command("UpdateEquipmentSlotNewFlagCommand", function(props) props.IsNew = false end)
dagger.props.IsNew, dagger.props.IsStolen = true, true
local slotModel = instrument.props.DataContext
violin.props.IsNew, slotModel.props.IsNew = true, true
local nav = Nav.new(Host, K)
nav.start(); tick(nav)
check(last():find("Dagger", 1, true) and last():find("new, stolen", 1, true), "the first landing says new: " .. last())
check(#ran == 1 and ran[1].name == "ClearItemNewFlag" and ran[1].parameter == dagger, "and the game is told of the visit, once")
local said = #spoken
tick(nav); tick(nav)
check(#spoken == said and row("item/dagger").reason == "stolen", "the mark going is not said, nor the one that stays: " .. last())
key(nav, "DOWN")
check(#ran == 1, "a thing that is not new tells the game nothing")
key(nav, "UP")
check(last():find("Dagger, stolen", 1, true) and #ran == 1, "the next landing no longer says new: " .. last())
check(perform(snap().context, "slot/MusicalInstrument", "focus") and #ran == 2 and ran[2].parameter == slotModel
    and ran[2].name == "UpdateEquipmentSlotNewFlagCommand", "a slot has its own command")
dagger.props.IsStolen, violin.props.IsNew = false, false
tick(nav)
said = #spoken
dagger.props.IsStolen = true
key(nav, "HOME")
check(#spoken > said and last():find("stolen", 1, true), "a mark an item gains under the cursor is said")
dagger.props.IsStolen = false
nav.stop()

print("graph-items: " .. checks .. " checks passed")
