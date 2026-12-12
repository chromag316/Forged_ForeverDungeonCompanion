local addonName, ns = ...

-- The Dungeons tab of the world map. Forever's world map has the quest log at
-- its side but hides the side tabs Blizzard's other game modes have, so the
-- addon adds two of its own on the quest log's edge: Quests and Dungeons.
-- Dungeons lays a panel over the quest log (a dungeon dropdown, the bosses in
-- kill order, and each boss's loot under it) and the picked dungeon's map over
-- the world map. Blizzard's frames are only hooked, never changed.

local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\Maps\\"
local BLIZZARD_WIDTH, BLIZZARD_HEIGHT = 1002 / 1024, 668 / 1024 -- the map's part of Blizzard's images
local PAINTED_HEIGHT = 683 / 1024                               -- and of the painted ones
local OVERLAY_LEVEL = 9100                                      -- above the map, its pins and Dungeon Maps
local DUNGEON_DROPS = "Dungeon drops"
local NO_LOOT_COLOR = GRAY_FONT_COLOR or CreateColor(0.5, 0.5, 0.5)

local panel, scrollBox, dungeonDropdown
local overlay, art, viewDropdown
local questsTab, dungeonsTab
local showDungeons = false
local expanded = {} -- [boss] = true while its loot is shown

local function SelectedDungeon()
    return ns.DUNGEON_BY_MAP[ns.db.dungeon] or ns.DUNGEONS[1]
end

-- Map --------------------------------------------------------------------------------

local function Views(dungeon)
    return dungeon and ns.MAPS[dungeon.map]
end

local function GetView(dungeon)
    local views = Views(dungeon)
    local view = ns.db.views[dungeon.map]
    if type(view) ~= "number" or not views[view] then view = 1 end
    return view
end

-- Keeps the map's 3:2 shape inside the map area.
local function LayoutMap()
    local width, height = overlay:GetSize()
    if not width or width <= 0 or height <= 0 then return end
    local scale = math.min(width / 1002, height / 668)
    art:SetSize(1002 * scale, 668 * scale)
end

local function RefreshMap()
    if not overlay then return end
    local dungeon = SelectedDungeon()
    local views = Views(dungeon)
    if not (showDungeons and QuestMapFrame:IsVisible() and views) then
        overlay:Hide()
        return
    end
    local entry = views[GetView(dungeon)]
    local painted = entry[1]:find("Map%d?$") ~= nil
    art:SetTexture(MEDIA .. entry[1])
    art:SetTexCoord(0, painted and 1 or BLIZZARD_WIDTH, 0, painted and PAINTED_HEIGHT or BLIZZARD_HEIGHT)
    viewDropdown:SetShown(#views > 1)
    if #views > 1 then
        viewDropdown:GenerateMenu()
    end
    overlay:Show()
    LayoutMap()
end

local function SetupMap()
    local area = WorldMapFrame.ScrollContainer
    overlay = CreateFrame("Frame", nil, area)
    overlay:SetAllPoints(area)
    overlay:SetFrameLevel(OVERLAY_LEVEL)
    overlay:EnableMouse(true) -- keeps clicks from reaching the world map underneath
    overlay:Hide()
    local background = overlay:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0, 0, 0, 1)
    art = overlay:CreateTexture(nil, "ARTWORK")
    art:SetPoint("CENTER")
    overlay:SetScript("OnSizeChanged", LayoutMap)

    viewDropdown = CreateFrame("DropdownButton", nil, overlay, "WowStyle1DropdownTemplate")
    viewDropdown:SetWidth(180)
    viewDropdown:SetPoint("TOPLEFT", overlay, "TOPLEFT", 2, 0)
    viewDropdown:SetFrameLevel(OVERLAY_LEVEL + 10)
    viewDropdown:SetupMenu(function(dropdown, rootDescription)
        local dungeon = SelectedDungeon()
        local views = Views(dungeon)
        if not views then return end
        local function IsSelected(i) return GetView(dungeon) == i end
        local function SetSelected(i)
            ns.db.views[dungeon.map] = i
            RefreshMap()
        end
        for i, view in ipairs(views) do
            rootDescription:CreateRadio(view[2] or ("Level %d"):format(i), IsSelected, SetSelected, i)
        end
    end)
end

-- Boss list --------------------------------------------------------------------------

local function ItemRowInit(row, data)
    row.itemID = data.item
    row.Chance:SetText(data.chance and ((data.chance >= 10 and "%d%%" or "%.1f%%"):format(data.chance)) or "")
    row.Icon:SetTexture(C_Item.GetItemIconByID(data.item))
    row.Name:SetText(RETRIEVING_ITEM_INFO or "")
    row.Name:SetTextColor(1, 1, 1)
    local item = Item:CreateFromItemID(data.item)
    item:ContinueOnItemLoad(function()
        if row.itemID ~= data.item then return end -- the row shows another item by now
        row.Name:SetText(item:GetItemName())
        local color = item:GetItemQualityColor()
        if color then
            row.Name:SetTextColor(color.r, color.g, color.b)
        end
    end)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        local _, link = C_Item.GetItemInfo(self.itemID)
        if link then
            HandleModifiedItemClick(link)
        end
    end)
end

local Refresh

local function BossRowInit(row, data)
    local boss = data.boss
    local hasLoot = data.count > 0
    row.Name:SetText(boss.name)
    if hasLoot then
        row.Name:SetTextColor(NORMAL_FONT_COLOR:GetRGB())
    else
        row.Name:SetTextColor(NO_LOOT_COLOR:GetRGB())
    end
    row.Level:SetText(boss.level and (LEVEL .. " " .. boss.level) or "")
    row.Expand:SetShown(hasLoot)
    row.Expand:SetTexture(expanded[boss] and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
    row:SetScript("OnClick", function()
        if not hasLoot then return end
        expanded[boss] = not expanded[boss] or nil
        Refresh()
    end)
    row:SetScript("OnEnter", function(self)
        if hasLoot then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(boss.name)
        GameTooltip:AddLine("No loot known.", 1, 1, 1)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

local function WingRowInit(row, data)
    row.Text:SetText(data.text)
end

local function AddBoss(list, boss, loot)
    local count = 0
    for i = 1, #loot, boss.drops and 1 or 2 do
        count = count + 1
    end
    list[#list + 1] = { kind = "boss", boss = boss, count = count }
    if expanded[boss] then
        if boss.drops then
            for _, itemID in ipairs(loot) do
                list[#list + 1] = { kind = "item", item = itemID }
            end
        else
            for i = 1, #loot, 2 do
                list[#list + 1] = { kind = "item", item = loot[i], chance = loot[i + 1] }
            end
        end
    end
end

local dropsBosses = {} -- [dungeon] = the Dungeon drops entry

function Refresh()
    if not panel then return end
    local dungeon = SelectedDungeon()
    local list = {}
    local wing
    for _, boss in ipairs(dungeon.bosses) do
        if dungeon.wings and boss.wing and boss.wing ~= wing then
            wing = boss.wing
            list[#list + 1] = { kind = "wing", text = dungeon.wings[wing] }
        end
        AddBoss(list, boss, boss.loot)
    end
    if dungeon.drops then
        local drops = dropsBosses[dungeon]
        if not drops then
            drops = { name = DUNGEON_DROPS, drops = true }
            dropsBosses[dungeon] = drops
        end
        if dungeon.wings then
            list[#list + 1] = { kind = "wing", text = DUNGEON_DROPS }
        end
        AddBoss(list, drops, dungeon.drops)
    end
    scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
    dungeonDropdown:GenerateMenu()
    RefreshMap()
end

local function SelectDungeon(dungeon)
    if ns.db.dungeon ~= dungeon.map then
        ns.db.dungeon = dungeon.map
        scrollBox:ScrollToBegin()
    end
    Refresh()
end

local function SetupPanel()
    local content = QuestMapFrame.QuestsFrame or QuestMapFrame
    panel = CreateFrame("Frame", nil, QuestMapFrame)
    panel:SetPoint("TOPLEFT", content, "TOPLEFT")
    panel:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT")
    panel:SetFrameLevel(content:GetFrameLevel() + 20)
    panel:EnableMouse(true) -- keeps clicks from reaching the quest log underneath
    panel:Hide()

    local background = panel:CreateTexture(nil, "BACKGROUND")
    background:SetPoint("TOPLEFT", 0, -29)
    background:SetPoint("BOTTOMRIGHT")
    if C_Texture.GetAtlasInfo("QuestLog-main-background") then
        background:SetAtlas("QuestLog-main-background")
    else
        background:SetColorTexture(0, 0, 0, 0.8)
    end
    local header = panel:CreateTexture(nil, "BACKGROUND")
    header:SetPoint("TOPLEFT")
    header:SetPoint("BOTTOMRIGHT", panel, "TOPRIGHT", 0, -29)
    header:SetColorTexture(0, 0, 0, 1)

    dungeonDropdown = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    dungeonDropdown:SetPoint("TOPLEFT", 4, -2)
    dungeonDropdown:SetPoint("TOPRIGHT", -4, -2)
    dungeonDropdown:SetupMenu(function(dropdown, rootDescription)
        rootDescription:SetScrollMode(400)
        local function IsSelected(dungeon) return SelectedDungeon() == dungeon end
        for _, dungeon in ipairs(ns.DUNGEONS) do
            local text = ("%s |cff999999(%d)|r"):format(dungeon.name, dungeon.level)
            rootDescription:CreateRadio(text, IsSelected, SelectDungeon, dungeon)
        end
    end)
    dungeonDropdown:SetSelectionTranslator(function(selection)
        return selection.data.name
    end)

    scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 0, -31)
    scrollBox:SetPoint("BOTTOMRIGHT", 0, 2)
    local scrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 8, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 8, 0)

    local view = CreateScrollBoxListLinearView()
    view:SetElementFactory(function(factory, data)
        if data.kind == "wing" then
            factory("ForgedDungeonCompanionWingTemplate", WingRowInit)
        elseif data.kind == "boss" then
            factory("ForgedDungeonCompanionBossTemplate", BossRowInit)
        else
            factory("ForgedDungeonCompanionItemTemplate", ItemRowInit)
        end
    end)
    view:SetElementExtentCalculator(function(index, data)
        return data.kind == "wing" and 28 or 24
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
end

-- Tabs -------------------------------------------------------------------------------

local function ShowDungeons(show)
    showDungeons = show
    questsTab:SetChecked(not show)
    dungeonsTab:SetChecked(show)
    dungeonsTab.Icon:SetDesaturated(not show)
    panel:SetShown(show)
    if show then
        local current = ns.CurrentDungeon()
        if current and ns.db.dungeon ~= current.map then
            ns.db.dungeon = current.map
            scrollBox:ScrollToBegin()
        end
        Refresh()
    else
        RefreshMap()
    end
end

local function CreateTab(tooltip)
    local tab = CreateFrame("Frame", nil, QuestMapFrame, "LargeSideTabButtonTemplate")
    tab.tooltipText = tooltip
    tab:SetFrameLevel(QuestMapFrame:GetFrameLevel() + 30)
    return tab
end

local function SetupTabs()
    questsTab = CreateTab(QUEST_LOG or "Quest Log")
    local blizzardTab = QuestMapFrame.QuestsTab
    questsTab.activeAtlas = blizzardTab and blizzardTab.activeAtlas or "questlog-tab-icon-quest"
    questsTab.inactiveAtlas = blizzardTab and blizzardTab.inactiveAtlas or "questlog-tab-icon-quest-inactive"
    questsTab:SetPoint("TOPLEFT", QuestMapFrame, "TOPRIGHT", 5, -28)

    dungeonsTab = CreateTab("Dungeons")
    if C_Texture.GetAtlasInfo("Dungeon") then
        dungeonsTab.activeAtlas, dungeonsTab.inactiveAtlas = "Dungeon", "Dungeon"
    else
        dungeonsTab.Icon:SetTexture("Interface\\Icons\\INV_Misc_Book_11")
        dungeonsTab:SetFillToInterior(true, 24)
    end
    dungeonsTab:SetPoint("TOP", questsTab, "BOTTOM", 0, -3)

    questsTab:SetCustomOnMouseUpHandler(function(_, button, upInside)
        if button == "LeftButton" and upInside then ShowDungeons(false) end
    end)
    dungeonsTab:SetCustomOnMouseUpHandler(function(_, button, upInside)
        if button == "LeftButton" and upInside then ShowDungeons(true) end
    end)
    ShowDungeons(false)
end

function ns:SetupPanel()
    if panel or not (WorldMapFrame and WorldMapFrame.ScrollContainer and QuestMapFrame) then return end
    SetupPanel()
    SetupMap()
    SetupTabs()

    QuestMapFrame:HookScript("OnShow", RefreshMap)
    QuestMapFrame:HookScript("OnHide", RefreshMap)
    WorldMapFrame:HookScript("OnShow", function()
        if showDungeons then ShowDungeons(true) end
    end)
    -- A quest picked on the map opens its details in the quest log.
    if QuestMapFrame_ShowQuestDetails then
        hooksecurefunc("QuestMapFrame_ShowQuestDetails", function()
            if showDungeons then ShowDungeons(false) end
        end)
    end
end
