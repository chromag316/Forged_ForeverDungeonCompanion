local addonName, ns = ...

-- Account-wide data (ForgedForeverDungeonCompanionDB).
local DEFAULTS = {
    version = 1,
    dungeon = nil, -- instance map ID of the dungeon last picked
    views = {},    -- [instance map ID] = map view (level or wing) last picked
}

function ns:Print(msg)
    print("|cfff07d30Forged|r Dungeon Companion: " .. tostring(msg))
end

-- Dungeons ------------------------------------------------------------------------

table.sort(ns.DUNGEONS, function(a, b)
    if a.level ~= b.level then
        return a.level < b.level
    end
    return a.name < b.name
end)

ns.DUNGEON_BY_MAP = {}
for _, dungeon in ipairs(ns.DUNGEONS) do
    ns.DUNGEON_BY_MAP[dungeon.map] = dungeon
end

-- The dungeon you're in, if it's one of ours.
function ns.CurrentDungeon()
    local inInstance = IsInInstance()
    if not inInstance then return nil end
    local instanceID = select(8, GetInstanceInfo())
    return instanceID and ns.DUNGEON_BY_MAP[instanceID]
end

-- Saved data ------------------------------------------------------------------------

local function ApplyDefaults(target, defaults)
    for key, value in pairs(defaults) do
        if target[key] == nil and type(value) == "table" then
            target[key] = {}
        elseif target[key] == nil then
            target[key] = value
        end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == addonName then
        ForgedForeverDungeonCompanionDB = ForgedForeverDungeonCompanionDB or {}
        ApplyDefaults(ForgedForeverDungeonCompanionDB, DEFAULTS)
        ns.db = ForgedForeverDungeonCompanionDB
    elseif event == "ADDON_LOADED" and name == "Blizzard_WorldMap" and ns.db then
        ns:SetupPanel() -- in case the world map loads after login
    elseif event == "PLAYER_LOGIN" then
        ns:SetupPanel()
    end
end)
