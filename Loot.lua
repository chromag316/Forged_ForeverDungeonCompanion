local _, ns = ...

-- The loot list's data: every item of a dungeon once, with the bosses that drop
-- it, and the search and filter that pick what the list shows.

local DUNGEON_DROP = "Dungeon drop"

-- Item names ---------------------------------------------------------------------

-- A name the client hasn't loaded yet is asked for once; the panel lists the
-- loot again when it comes (GET_ITEM_INFO_RECEIVED).
local requested = {}

function ns.ItemName(itemID)
    local name = C_Item.GetItemNameByID(itemID)
    if not name and not requested[itemID] then
        requested[itemID] = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return name
end

-- Item types ---------------------------------------------------------------------

local WEAPON, ARMOR, RECIPE = 2, 4, 9 -- item classes
local GENERIC, PLATE = 0, 4           -- armor subclasses: rings and such; cloth to plate are 1-4

local SLOT_ORDER = {
    INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CLOAK = 4, INVTYPE_CHEST = 5,
    INVTYPE_WRIST = 6, INVTYPE_HAND = 7, INVTYPE_WAIST = 8, INVTYPE_LEGS = 9, INVTYPE_FEET = 10,
    INVTYPE_FINGER = 11, INVTYPE_TRINKET = 12, INVTYPE_HOLDABLE = 13,
}

-- An item's place in the filter menu, from the top: a list of { label, order }.
-- The groups are the auction house's: weapons by type, armor by material and
-- slot, recipes by profession, and the rest by item class.
local function TypePath(itemID)
    local _, itemType, itemSubType, equipLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
    if equipLoc == "INVTYPE_ROBE" then equipLoc = "INVTYPE_CHEST" end
    local slot = equipLoc and SLOT_ORDER[equipLoc] and { _G[equipLoc] or equipLoc, SLOT_ORDER[equipLoc] }
    if classID == WEAPON then
        return { { AUCTION_CATEGORY_WEAPONS or itemType, 1 }, { itemSubType, 1 } }
    elseif classID == ARMOR then
        local armor = { AUCTION_CATEGORY_ARMOR or itemType, 2 }
        if subClassID > GENERIC and subClassID <= PLATE and equipLoc ~= "INVTYPE_CLOAK" then
            return { armor, { itemSubType, subClassID }, slot or { OTHER or "Other", 99 } }
        elseif slot then -- cloaks, rings, trinkets...
            return { armor, { slot[1], 10 + slot[2] } }
        end
        return { armor, { itemSubType, 30 } } -- shields and relics
    elseif classID == RECIPE then
        return { { AUCTION_CATEGORY_RECIPES or itemType, 3 }, { itemSubType, 1 } }
    end
    return { { OTHER or "Other", 4 }, { itemType or OTHER or "Other", 1 } }
end

-- Entries ------------------------------------------------------------------------

local lootOf = {} -- [dungeon] = { entries, types }

-- A dungeon's loot: entries, one per item, { item, sources = { { boss, chance } },
-- type = its lowest node in types, group = its top one }, and types, the filter menu's tree of
-- { label, order, children }. Items many bosses drop (dungeon.drops) have no
-- sources.
function ns.DungeonLoot(dungeon)
    local loot = lootOf[dungeon]
    if loot then return loot end
    loot = { entries = {}, types = { children = {} } }
    lootOf[dungeon] = loot
    local byItem = {}
    local function Entry(itemID)
        local entry = byItem[itemID]
        if entry then return entry end
        entry = { item = itemID, sources = {} }
        byItem[itemID] = entry
        loot.entries[#loot.entries + 1] = entry
        local node = loot.types
        for _, step in ipairs(TypePath(itemID)) do
            local child
            for _, other in ipairs(node.children) do
                if other.label == step[1] then child = other end
            end
            if not child then
                child = { label = step[1], order = step[2], children = {} }
                node.children[#node.children + 1] = child
            end
            node = child
            entry.group = entry.group or node
        end
        entry.type = node
        return entry
    end
    for _, boss in ipairs(dungeon.bosses) do
        for i = 1, #boss.loot, 2 do
            local sources = Entry(boss.loot[i]).sources
            sources[#sources + 1] = { boss = boss, chance = boss.loot[i + 1] }
        end
    end
    for _, itemID in ipairs(dungeon.drops or {}) do
        Entry(itemID)
    end
    local function Sort(node)
        table.sort(node.children, function(a, b)
            if a.order ~= b.order then return a.order < b.order end
            return a.label < b.label
        end)
        for _, child in ipairs(node.children) do Sort(child) end
    end
    Sort(loot.types)
    return loot
end

-- Whole percents, rounded; a chance under 1% still shows as 1%. 0 is an unknown chance.
function ns.ChanceText(chance)
    if chance == 0 then return "chance unknown" end
    return ("%d%%"):format(math.max(1, math.floor(chance + 0.5)))
end

-- The small text under an item's name: its boss and drop chance.
function ns.SourceText(entry)
    if #entry.sources == 0 then return DUNGEON_DROP end
    local parts = {}
    for i, source in ipairs(entry.sources) do
        parts[i] = source.boss.name .. " · " .. ns.ChanceText(source.chance)
    end
    return table.concat(parts, ", ")
end

-- Filter -------------------------------------------------------------------------

-- What's ticked in the filter menu. Only the tree's lowest nodes are kept: a
-- group is ticked when everything in it is. Nothing ticked shows everything.
local pickedTypes, pickedWings = {}, {}

function ns.IsFilterDefault()
    return next(pickedTypes) == nil and next(pickedWings) == nil
end

function ns.ClearFilter()
    wipe(pickedTypes)
    wipe(pickedWings)
end

function ns.IsTypePicked(node)
    if #node.children == 0 then return pickedTypes[node] == true end
    for _, child in ipairs(node.children) do
        if not ns.IsTypePicked(child) then return false end
    end
    return true
end

local function PickType(node, picked)
    if #node.children == 0 then pickedTypes[node] = picked or nil end
    for _, child in ipairs(node.children) do PickType(child, picked) end
end

function ns.ToggleType(node)
    PickType(node, not ns.IsTypePicked(node))
end

function ns.IsWingPicked(wing)
    return pickedWings[wing] == true
end

function ns.ToggleWing(wing)
    pickedWings[wing] = not pickedWings[wing] or nil
end

local function InPickedWing(entry)
    if next(pickedWings) == nil then return true end
    for _, source in ipairs(entry.sources) do
        if source.boss.wing and pickedWings[source.boss.wing] then return true end
    end
    return false
end

local function Matches(entry, search)
    if search == "" then return true end
    local name = ns.ItemName(entry.item)
    if name and name:lower():find(search, 1, true) then return true end
    for _, source in ipairs(entry.sources) do
        if source.boss.name:lower():find(search, 1, true) then return true end
    end
    return #entry.sources == 0 and DUNGEON_DROP:lower():find(search, 1, true) ~= nil
end

-- The entries the list shows, by name (names still loading go last), and
-- whether any of the dungeon's names are still loading.
function ns.FilteredLoot(dungeon, search)
    search = strtrim(search or ""):lower()
    local found, names, loading = {}, {}, false
    for _, entry in ipairs(ns.DungeonLoot(dungeon).entries) do
        local name = ns.ItemName(entry.item)
        if name then names[entry] = name else loading = true end
        if (next(pickedTypes) == nil or pickedTypes[entry.type]) and InPickedWing(entry) and Matches(entry, search) then
            found[#found + 1] = entry
        end
    end
    table.sort(found, function(a, b)
        local na, nb = names[a], names[b]
        if na and nb and na ~= nb then return na < nb end
        if (na == nil) ~= (nb == nil) then return na ~= nil end
        return a.item < b.item
    end)
    return found, loading
end
