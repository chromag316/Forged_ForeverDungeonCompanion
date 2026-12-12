local addonName, ns = ...

-- The Dungeons tab of the world map. Forever's world map has the quest log at
-- its side but hides the side tabs Blizzard's other game modes have, so the
-- addon adds two of its own on the quest log's edge: Quests and Dungeons.
-- Dungeons lays a panel over the quest log (the bosses in kill order and each
-- boss's loot under it), a bar with the dungeon and map level dropdowns over the
-- map's breadcrumb, and the picked dungeon's map, with a skull on each boss,
-- over the world map. Blizzard's frames are only hooked and covered; only the
-- window's title text is set while the tab is open.

local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\Maps\\"
local BLIZZARD_WIDTH, BLIZZARD_HEIGHT = 1002 / 1024, 668 / 1024 -- the map's part of Blizzard's images
local PAINTED_HEIGHT = 683 / 1024                               -- and of the painted ones
local OVERLAY_LEVEL = 9100                                      -- above the map, its pins and Dungeon Maps
local DUNGEON_DROPS = "Dungeon drops"
local TITLE = "Dungeon & Boss List"
local PIN_ICON_SHARE = 0.55 -- the skull's share of the quest disc's width
local NO_LOOT_COLOR = GRAY_FONT_COLOR or CreateColor(0.5, 0.5, 0.5)

local panel, scrollBox, dungeonDropdown
local overlay, art, noMapText, bar, viewDropdown
local pins, pinByBoss = {}, {}
local blizzardTitle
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
    if type(view) ~= "number" or not (views and views[view]) then view = 1 end
    return view
end

-- Pins: a skull on the quest disc, like Forged Forever Map Notes' pins ----------------

local function SetPinHighlighted(pin, on)
    pin.HighlightTexture:SetShown(on)
    pin.LinkGlow:SetShown(on)
end

local function PinOnEnter(pin)
    SetPinHighlighted(pin, true)
    -- Follows the pointer while the pin is hovered, like quest pins.
    GameTooltip:SetOwner(pin, "ANCHOR_CURSOR_RIGHT", 5, 2)
    GameTooltip:SetText(pin.boss.name, 1, 1, 1)
    GameTooltip:Show()
end

local function PinOnLeave(pin)
    SetPinHighlighted(pin, false)
    GameTooltip_Hide()
end

local function CreatePin()
    local pin = CreateFrame("Frame", nil, overlay, "ForgedDungeonCompanionPinTemplate")
    pin:SetFrameLevel(OVERLAY_LEVEL + 5)
    local info = C_Texture.GetAtlasInfo("UI-QuestPoi-QuestNumber")
    if info and info.width and info.width > 0 then
        local size = math.floor(info.width * PIN_ICON_SHARE + 0.5)
        pin.Icon:SetSize(size, size)
    end
    pin:SetScript("OnEnter", PinOnEnter)
    pin:SetScript("OnLeave", PinOnLeave)
    return pin
end

-- Keeps the map's 3:2 shape inside the map area, and the pins on it.
local function LayoutMap()
    local width, height = overlay:GetSize()
    if not width or width <= 0 or height <= 0 then return end
    local scale = math.min(width / 1002, height / 668)
    local artWidth, artHeight = 1002 * scale, 668 * scale
    art:SetSize(artWidth, artHeight)
    for _, pin in ipairs(pins) do
        if pin:IsShown() then
            pin:ClearAllPoints()
            pin:SetPoint("CENTER", art, "TOPLEFT", pin.x * artWidth, -pin.y * artHeight)
        end
    end
end

local function RefreshPins(dungeon, view)
    wipe(pinByBoss)
    local used = 0
    if view then
        for _, boss in ipairs(dungeon.bosses) do
            if boss.pin and boss.pin[1] == view then
                used = used + 1
                local pin = pins[used] or CreatePin()
                pins[used] = pin
                pin.boss, pin.x, pin.y = boss, boss.pin[2], boss.pin[3]
                SetPinHighlighted(pin, false)
                pin:Show()
                pinByBoss[boss] = pin
            end
        end
    end
    for i = used + 1, #pins do
        pins[i]:Hide()
    end
end

-- Title ------------------------------------------------------------------------------

local function TitleText()
    local border = WorldMapFrame.BorderFrame
    if not border then return end
    if border.GetTitleText then return border:GetTitleText() end
    return border.TitleContainer and border.TitleContainer.TitleText
end

local function UpdateTitle(active)
    local text = TitleText()
    if not text then return end
    if active then
        if not blizzardTitle and text:GetText() ~= TITLE then
            blizzardTitle = text:GetText()
        end
        text:SetText(TITLE)
    elseif blizzardTitle and text:GetText() == TITLE then
        text:SetText(blizzardTitle)
    end
end

-- Map area ---------------------------------------------------------------------------

local function RefreshMap()
    if not overlay then return end
    local active = showDungeons and QuestMapFrame:IsVisible()
    UpdateTitle(active)
    bar:SetShown(active)
    overlay:SetShown(active)
    if not active then return end
    local dungeon = SelectedDungeon()
    local views = Views(dungeon)
    dungeonDropdown:GenerateMenu()
    viewDropdown:SetShown(views and #views > 1)
    if not views then
        art:Hide()
        noMapText:Show()
        RefreshPins(dungeon, nil)
        return
    end
    local view = GetView(dungeon)
    local entry = views[view]
    local painted = entry[1]:find("Map%d?$") ~= nil
    art:SetTexture(MEDIA .. entry[1])
    art:SetTexCoord(0, painted and 1 or BLIZZARD_WIDTH, 0, painted and PAINTED_HEIGHT or BLIZZARD_HEIGHT)
    art:Show()
    noMapText:Hide()
    if #views > 1 then
        viewDropdown:GenerateMenu()
    end
    RefreshPins(dungeon, view)
    LayoutMap()
end

local Refresh, SelectDungeon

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
    noMapText = overlay:CreateFontString(nil, "ARTWORK", "GameFontDisableLarge")
    noMapText:SetPoint("CENTER")
    noMapText:SetText("No map of this dungeon.")
    overlay:SetScript("OnSizeChanged", LayoutMap)
end

-- The dungeon and map level dropdowns, on a bar over the map's breadcrumb (its
-- NavBar), drawn with the breadcrumb's own background.
local function SetupBar()
    local navBar = WorldMapFrame.NavBar
    bar = CreateFrame("Frame", nil, WorldMapFrame)
    if navBar then
        bar:SetAllPoints(navBar)
        bar:SetFrameLevel(navBar:GetFrameLevel() + 60) -- over its overlay (50) and buttons
    else
        bar:SetPoint("BOTTOMLEFT", WorldMapFrame.ScrollContainer, "TOPLEFT", 0, 2)
        bar:SetPoint("BOTTOMRIGHT", WorldMapFrame.ScrollContainer, "TOPRIGHT", 0, 2)
        bar:SetHeight(34)
        bar:SetFrameLevel(OVERLAY_LEVEL + 10)
    end
    bar:EnableMouse(true) -- keeps clicks from reaching the breadcrumb underneath
    bar:Hide()
    local background = bar:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetTexture("Interface\\HelpFrame\\CS_HelpTextures_Tile", "REPEAT", "CLAMP")
    background:SetHorizTile(true)
    background:SetTexCoord(0, 1, 0.1875, 0.25390625)

    dungeonDropdown = CreateFrame("DropdownButton", nil, bar, "WowStyle1DropdownTemplate")
    dungeonDropdown:SetWidth(240)
    dungeonDropdown:SetPoint("LEFT", 6, 0)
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

    viewDropdown = CreateFrame("DropdownButton", nil, bar, "WowStyle1DropdownTemplate")
    viewDropdown:SetWidth(180)
    viewDropdown:SetPoint("LEFT", dungeonDropdown, "RIGHT", 8, 0)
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
        -- Lights up the boss's pin on the map, as if it were hovered.
        local pin = pinByBoss[boss]
        if pin and pin:IsVisible() then
            SetPinHighlighted(pin, true)
        end
        if hasLoot then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(boss.name)
        GameTooltip:AddLine("No loot known.", 1, 1, 1)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        local pin = pinByBoss[boss]
        if pin then
            SetPinHighlighted(pin, false)
        end
        GameTooltip_Hide()
    end)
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
    RefreshMap()
end

function SelectDungeon(dungeon)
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
    background:SetAllPoints()
    if C_Texture.GetAtlasInfo("QuestLog-main-background") then
        background:SetAtlas("QuestLog-main-background")
    else
        background:SetColorTexture(0, 0, 0, 0.8)
    end

    scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 0, -6)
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
        if data.kind == "wing" then return 28 end
        return data.kind == "boss" and 26 or 24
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
    SetupBar()
    SetupTabs()

    QuestMapFrame:HookScript("OnShow", RefreshMap)
    QuestMapFrame:HookScript("OnHide", RefreshMap)
    WorldMapFrame:HookScript("OnShow", function()
        if showDungeons then ShowDungeons(true) end
    end)
    -- Blizzard sets the title when the quest log is shown or hidden: keep ours
    -- while the tab is open, and remember theirs for when it closes.
    local border = WorldMapFrame.BorderFrame
    if border and border.SetTitle then
        hooksecurefunc(border, "SetTitle", function(_, title)
            if title ~= TITLE then blizzardTitle = title end
            if showDungeons and QuestMapFrame:IsVisible() then
                local text = TitleText()
                if text then text:SetText(TITLE) end
            end
        end)
    end
    -- A quest picked on the map opens its details in the quest log.
    if QuestMapFrame_ShowQuestDetails then
        hooksecurefunc("QuestMapFrame_ShowQuestDetails", function()
            if showDungeons then ShowDungeons(false) end
        end)
    end
end
