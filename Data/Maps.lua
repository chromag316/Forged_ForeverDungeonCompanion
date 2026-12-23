local _, ns = ...

-- Dungeon maps (Media\Maps), by instance map ID. Each lists its views in the
-- dropdown's order: an image in Media\Maps and its name in the dropdown.
-- Forever's own dungeons use Santiago Reyes's maps (Atlas de Azeroth: Forever,
-- sreyesmaps.com); the rest is Blizzard's art. The painted maps are the ones
-- named ...Map or ...Map2. The images are 1024 x 1024:
-- Blizzard's have the map in the top-left 1002 x 668, the painted ones fill the
-- width, with the map in the top 683 rows.
ns.MAPS = {
    [389] = { { "Ragefire1" } },                                       -- Ragefire Chasm
    [36] = { { "TheDeadmines1" }, { "TheDeadmines2" } },               -- The Deadmines
    [43] = { { "WailingCaverns1" } },                                  -- Wailing Caverns
    -- Shadowfang Keep: Blizzard's levels 1, 2, 7, 4 and 6; no boss is on 3 and 5
    [33] = { { "ShadowfangKeep1" }, { "ShadowfangKeep2" }, { "ShadowfangKeep7" }, { "ShadowfangKeep4" }, { "ShadowfangKeep6" } },
    [48] = { { "BlackFathomDeeps1" }, { "BlackFathomDeeps2" }, { "BlackFathomDeeps3" } }, -- Blackfathom Deeps
    [34] = { { "TheStockade1" } },                                     -- The Stockade
    [90] = { { "Gnomeregan1" }, { "Gnomeregan2" }, { "Gnomeregan3" }, { "Gnomeregan4" } }, -- Gnomeregan
    [47] = { { "RazorfenKraul1" } },                                   -- Razorfen Kraul
    [189] = {                                                          -- Scarlet Monastery
        { "ScarletMonastery1", "Graveyard" },
        { "ScarletMonastery2", "Library" },
        { "ScarletMonastery3", "Armory" },
        { "ScarletMonastery4", "Cathedral" },
    },
    [129] = { { "RazorfenDowns1" } },                                  -- Razorfen Downs
    [70] = { { "Uldaman1" }, { "Uldaman2" } },                         -- Uldaman
    [209] = { { "ZulFarrakMap" } },                                    -- Zul'Farrak
    [349] = { { "Maraudon1" }, { "Maraudon2" } },                      -- Maraudon
    [109] = { { "TheTempleOfAtalHakkar1" } },                          -- Sunken Temple
    [230] = { { "BlackrockDepths1" }, { "BlackrockDepths2" } },        -- Blackrock Depths
    [229] = {                                                          -- Blackrock Spire
        { "LowerBlackrockSpire1", "Lower - Level 1" }, { "LowerBlackrockSpire2", "Lower - Level 2" },
        { "LowerBlackrockSpire3", "Lower - Level 3" }, { "LowerBlackrockSpire4", "Lower - Level 4" },
        { "LowerBlackrockSpire5", "Lower/Upper - Level 5" }, { "LowerBlackrockSpire6", "Lower/Upper - Level 6" },
        { "BlackrockSpire7", "Upper" },
    },
    [429] = {                                                          -- Dire Maul
        { "DireMaul5", "East - Level 1" },
        { "DireMaul6", "East - Level 2" },
        { "DireMaul2", "West - Level 1" },
        { "DireMaul3", "West - Level 2" },
        { "DireMaul4", "West - Level 3" },
        { "DireMaul1", "North" },
    },
    [329] = { { "Stratholme1", "Main Gate" }, { "Stratholme2", "Service Entrance" } }, -- Stratholme
    -- Forever's own dungeons
    [3065] = { { "HallOfThanesMap" } },                                -- The Hall of Thanes
    [2999] = { { "RuinsOfLordaeronMap" } },                            -- Ruins of Lordaeron
    [2998] = { { "ExcavationSiteMap" } },                              -- Excavation Site: Wetlands
    [2959] = { { "DalaranUnderbellyMap", "The Underbelly" }, { "DalaranCityMap", "City of Dalaran" } },
    [2970] = { { "DrownedCityMap", "The Drowned City" }, { "DrownedCityAtalByzalMap", "Atal'Byzal" } },
    [3039] = { { "KroldokMap" } },                                     -- Krol'dok Stronghold
    [2994] = { { "AlcazPrisonMap" }, { "AlcazPrisonMap2" } },          -- Alcaz Prison
    [2974] = {                                                         -- Blackmaw Hold
        { "BlackmawHoldGroveMap", "Blackmaw Grove" },
        { "BlackmawHoldFesteringGrottoMap", "Festering Grotto" },
        { "BlackmawHoldFallenGroveMap", "Depths of the Fallen Grove" },
        { "BlackmawHoldEldersMap", "Depths of the Elders" },
        { "BlackmawHoldBurrowMap", "Depths of the Burrow" },
        { "BlackmawHoldForbiddenMagicMap", "Depths of Forbidden Magic" },
    },
    [3001] = { { "ShapersTerraceMap" } },                              -- The Shaper's Terrace
}
