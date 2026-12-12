local addonName, ns = ...

-- The Dungeons tab of the world map. Forever's world map has the quest log at
-- its side but hides the side tabs Blizzard's other game modes have, so the
-- addon adds two of its own on the quest log's edge: Quests and Dungeons.
-- Dungeons lays a panel over the quest log (the bosses by name and each boss's
-- loot under it, by name), a breadcrumb of its own (Dungeons > dungeon > map
-- level, each with a dropdown) over the map's, and the picked dungeon's map, with a skull on each boss,
-- over the world map. Blizzard's frames are only hooked and covered; only the
-- window's title text is set while the tab is open.

local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\Maps\\"
local BLIZZARD_WIDTH, BLIZZARD_HEIGHT = 1002 / 1024, 668 / 1024 -- the map's part of Blizzard's images
local PAINTED_HEIGHT = 683 / 1024                               -- and of the painted ones
local OVERLAY_LEVEL = 9100                                      -- above the map, its pins and Dungeon Maps
local DUNGEON_DROPS = "Dungeon drops"
local TITLE = "Dungeon & Boss List"
local PIN_ICON_SHARE = 0.36 -- the skull's share of the quest disc atlas's width: about half the dark disc inside its gold ring, like the quest pins' icons
local NO_LOOT_COLOR = GRAY_FONT_COLOR or CreateColor(0.5, 0.5, 0.5)

local panel, scrollBox, countBosses, countLoot
local overlay, art, noMapText, bar, homeButton, dungeonButton, viewButton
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

local UpdateBar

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

-- Breadcrumb -------------------------------------------------------------------------

local NAV_ARROW_WIDTH = 53 -- what the world map's breadcrumb adds to a button with a dropdown

local function SetNavButton(button, text, last)
    button:SetText(text)
    button:SetWidth(button.text:GetStringWidth() + NAV_ARROW_WIDTH)
    -- The last button is the red one, like the map's current zone.
    button.selected:SetShown(last)
    if last then
        button:SetButtonState("NORMAL")
        button:Disable()
    else
        button:Enable()
    end
end

function UpdateBar(dungeon, views)
    local hasViews = views and #views > 1
    SetNavButton(dungeonButton, dungeon.name, not hasViews)
    viewButton:SetShown(hasViews)
    if hasViews then
        local view = GetView(dungeon)
        SetNavButton(viewButton, views[view][2] or ("Level %d"):format(view), true)
    end
end

-- Map area ---------------------------------------------------------------------------

local function RefreshMap()
    if not overlay then return end
    local active = showDungeons and QuestMapFrame:IsVisible()
    UpdateTitle(active)
    -- The map filter (tracking options) has nothing to filter on our map: it's
    -- made invisible and unclickable while the tab is open, not hidden, so
    -- Blizzard's code showing and placing it is left alone.
    local filter = WorldMapFrame.WorldMapTrackingOptionsButton
    if filter then
        filter:SetAlpha(active and 0 or 1)
        filter:EnableMouse(not active)
    end
    bar:SetShown(active)
    overlay:SetShown(active)
    if not active then return end
    local dungeon = SelectedDungeon()
    local views = Views(dungeon)
    UpdateBar(dungeon, views)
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

-- A breadcrumb like the world map's (its NavBar), laid over it while the tab
-- is open: Dungeons > the dungeon > the map level, each with a dropdown.
local function CreateNavButton(level, setupMenu)
    local button = CreateFrame("Button", nil, bar, "ForgedDungeonCompanionNavButtonTemplate")
    button:SetFrameLevel(level)
    button.MenuArrowButton:SetupMenu(setupMenu)
    button:SetScript("OnClick", function(self)
        self.MenuArrowButton:OpenMenu()
    end)
    return button
end

local function DungeonMenu(dropdown, rootDescription)
    rootDescription:SetScrollMode(400)
    for _, dungeon in ipairs(ns.DUNGEONS) do
        local text = ("%s |cff999999(%d)|r"):format(dungeon.name, dungeon.level)
        rootDescription:CreateButton(text, SelectDungeon, dungeon)
    end
end

local function ViewMenu(dropdown, rootDescription)
    local dungeon = SelectedDungeon()
    local views = Views(dungeon)
    if not views then return end
    local function SetSelected(i)
        ns.db.views[dungeon.map] = i
        RefreshMap()
    end
    for i, view in ipairs(views) do
        rootDescription:CreateButton(view[2] or ("Level %d"):format(i), SetSelected, i)
    end
end

local function SetupBar()
    local navBar = WorldMapFrame.NavBar
    bar = CreateFrame("Frame", nil, WorldMapFrame)
    if navBar then
        bar:SetAllPoints(navBar)
        local level = navBar:GetFrameLevel() + 60
        if navBar.overlay then -- the breadcrumb's sheen sits at a fixed level
            level = math.max(level, navBar.overlay:GetFrameLevel() + 1)
        end
        bar:SetFrameLevel(level)
    else
        bar:SetPoint("BOTTOMLEFT", WorldMapFrame.ScrollContainer, "TOPLEFT", 0, 2)
        bar:SetPoint("BOTTOMRIGHT", WorldMapFrame.ScrollContainer, "TOPRIGHT", 0, 2)
        bar:SetHeight(34)
        bar:SetFrameLevel(OVERLAY_LEVEL + 10)
    end
    bar:EnableMouse(true) -- keeps clicks from reaching the breadcrumb underneath
    bar:Hide()
    local level = bar:GetFrameLevel()
    local background = bar:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetTexture("Interface\\HelpFrame\\CS_HelpTextures_Tile", "REPEAT", "CLAMP")
    background:SetHorizTile(true)
    background:SetTexCoord(0, 1, 0.1875, 0.25390625)
    -- The breadcrumb's sheen over its buttons.
    local sheen = CreateFrame("Frame", nil, bar)
    sheen:SetAllPoints()
    sheen:SetFrameLevel(level + 10)
    local sheenTexture = sheen:CreateTexture(nil, "OVERLAY", nil, 5)
    sheenTexture:SetAllPoints()
    sheenTexture:SetTexture("Interface\\HelpFrame\\CS_HelpTextures_Tile", "REPEAT", "CLAMP")
    sheenTexture:SetHorizTile(true)
    sheenTexture:SetTexCoord(0, 1, 0.2578125, 0.32421875)

    -- Each button sits over the next one, so its arrow tip covers the next
    -- one's left end, as on the map's breadcrumb.
    homeButton = CreateFrame("Button", nil, bar, "ForgedDungeonCompanionNavHomeTemplate")
    homeButton:SetFrameLevel(level + 3)
    homeButton:SetText("Dungeons")
    local width = math.min(128, homeButton.text:GetStringWidth() + 50)
    local crop = width / 128 * 0.25
    homeButton:GetNormalTexture():SetTexCoord(0.703125 - crop, 0.703125, 0.0078125, 0.2421875)
    homeButton:GetPushedTexture():SetTexCoord(0.703125 - crop, 0.703125, 0.2578125, 0.4921875)
    homeButton:GetHighlightTexture():SetTexCoord(0.703125 - crop, 0.713125, 0.5078125, 0.7421875)
    homeButton:SetWidth(width)
    homeButton:SetPoint("LEFT", bar, "LEFT")

    dungeonButton = CreateNavButton(level + 2, DungeonMenu)
    dungeonButton:SetPoint("LEFT", homeButton, "RIGHT", -15, 0)
    viewButton = CreateNavButton(level + 1, ViewMenu)
    viewButton:SetPoint("LEFT", dungeonButton, "RIGHT")

    homeButton:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        dungeonButton.MenuArrowButton:OpenMenu()
    end)
end

-- Boss list --------------------------------------------------------------------------

local function ItemRowInit(row, data)
    row.itemID = data.item
    -- Whole percents, rounded; a chance under 1% still shows as 1%.
    row.Chance:SetText(data.chance and ("%d%%"):format(math.max(1, math.floor(data.chance + 0.5))) or "")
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

-- Hovering a boss lights up its skull on the map, as if the skull were hovered.
local function BossRowOnEnter(row)
    local pin = row.boss and pinByBoss[row.boss]
    if pin and pin:IsVisible() then
        SetPinHighlighted(pin, true)
    end
end

local function BossRowOnLeave(row)
    local pin = row.boss and pinByBoss[row.boss]
    if pin then
        SetPinHighlighted(pin, false)
    end
end

local Spaced

local function BossRowInit(row, data)
    local boss = data.boss
    local hasLoot = data.count > 0
    if not row.forgedHooked then
        row.forgedHooked = true
        local title = row:GetTitleRegion()
        title:SetPoint("RIGHT", row.Level, "LEFT", -4, 0)
        row:HookScript("OnEnter", BossRowOnEnter)
        row:HookScript("OnLeave", BossRowOnLeave)
    end
    row.boss = boss
    row:SetHeaderText(boss.name)
    row.Level:SetText(boss.level and (LEVEL .. " " .. boss.level) or "")
    row.CollapseButton:SetShown(hasLoot)
    row:UpdateCollapsedState(not expanded[boss])
    row:SetTooltipText(not hasLoot and "No loot known." or nil)
    row:SetClickHandler(function()
        if not hasLoot then return end
        expanded[boss] = not expanded[boss] or nil
        Refresh()
    end)
end

local function WingRowInit(row, data)
    row.Text:SetText(data.text)
end

-- Items are listed by name. A name the client hasn't loaded yet is asked for, and
-- the list is sorted again when it comes (GET_ITEM_INFO_RECEIVED); until then
-- the item goes last.
local waitingForNames = false

local function ItemName(itemID)
    local name = C_Item.GetItemNameByID(itemID)
    if not name then
        waitingForNames = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return name
end

local function ByName(a, b)
    local na, nb = ItemName(a.item), ItemName(b.item)
    if na and nb and na ~= nb then return na < nb end
    if (na == nil) ~= (nb == nil) then return na ~= nil end
    return a.item < b.item
end

local function AddBoss(list, boss, loot)
    local count = 0
    for i = 1, #loot, boss.drops and 1 or 2 do
        count = count + 1
    end
    list[#list + 1] = { kind = "boss", boss = boss, count = count }
    if expanded[boss] then
        local items = {}
        if boss.drops then
            for _, itemID in ipairs(loot) do
                items[#items + 1] = { kind = "item", item = itemID }
            end
        else
            for i = 1, #loot, 2 do
                items[#items + 1] = { kind = "item", item = loot[i], chance = loot[i + 1] }
            end
        end
        table.sort(items, ByName)
        for _, item in ipairs(items) do
            list[#list + 1] = item
        end
    end
end

-- The bosses by name, under their wing (wings keep the dungeon's order).
local function SortedBosses(dungeon)
    local bosses = {}
    for i, boss in ipairs(dungeon.bosses) do
        bosses[i] = boss
    end
    local wingIndex = {}
    for i, boss in ipairs(dungeon.bosses) do
        if boss.wing and not wingIndex[boss.wing] then
            wingIndex[boss.wing] = i
        end
    end
    table.sort(bosses, function(a, b)
        local wa, wb = wingIndex[a.wing] or 0, wingIndex[b.wing] or 0
        if wa ~= wb then return wa < wb end
        return a.name < b.name
    end)
    return bosses
end

local dropsBosses = {} -- [dungeon] = the Dungeon drops entry

-- The quest log's gaps between its rows (QuestLogQuests_UpdateButtonSpacing in
-- QuestMapFrame.lua): 8 above the first header, 6 between headers, 2 from a
-- header to its first row and 4 from a row to the next header.
local GAPS = {
    boss = { none = 8, boss = 6, wing = 4, item = 4 },
    wing = { none = 4, boss = 6, wing = 4, item = 4 },
    item = { boss = 2, wing = 2, item = 0 },
}

function Spaced(list)
    local spaced, previous = {}, "none"
    for _, data in ipairs(list) do
        local gap = GAPS[data.kind][previous] or 0
        if gap > 0 then
            spaced[#spaced + 1] = { kind = "gap", height = gap }
        end
        spaced[#spaced + 1] = data
        previous = data.kind
    end
    return spaced
end

function Refresh()
    if not panel then return end
    local dungeon = SelectedDungeon()
    local list = {}
    local wing
    waitingForNames = false
    for _, boss in ipairs(SortedBosses(dungeon)) do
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
    scrollBox:SetDataProvider(CreateDataProvider(Spaced(list)), ScrollBoxConstants.RetainScrollPosition)
    -- The count line, like the quest log's "Quests: 14/40".
    local items, loot = {}, 0
    local function Count(itemID)
        if not items[itemID] then
            items[itemID] = true
            loot = loot + 1
        end
    end
    for _, boss in ipairs(dungeon.bosses) do
        for i = 1, #boss.loot, 2 do Count(boss.loot[i]) end
    end
    for _, itemID in ipairs(dungeon.drops or {}) do Count(itemID) end
    countBosses:SetFormattedText("Bosses: %s%d|r", HIGHLIGHT_FONT_COLOR_CODE, #dungeon.bosses)
    countLoot:SetFormattedText("Loot: %s%d|r", HIGHLIGHT_FONT_COLOR_CODE, loot)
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

    -- The list's background starts below the strip with the count box, as the
    -- quest log's does; the strip shows the window's own rock background
    -- (PortraitFrameTexturedBaseTemplate's Bg), as it does behind the quest
    -- log's search box.
    local strip = panel:CreateTexture(nil, "BACKGROUND")
    strip:SetPoint("TOPLEFT")
    strip:SetPoint("BOTTOMRIGHT", panel, "TOPRIGHT", 0, -29)
    strip:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
    strip:SetHorizTile(true)
    strip:SetVertTile(true)
    local background = panel:CreateTexture(nil, "BACKGROUND")
    background:SetPoint("TOPLEFT", 0, -29)
    background:SetPoint("BOTTOMRIGHT")
    if C_Texture.GetAtlasInfo("QuestLog-main-background") then
        background:SetAtlas("QuestLog-main-background")
    else
        background:SetColorTexture(0, 0, 0, 0.8)
    end
    -- The count box, drawn like the quest log's search and quest count boxes
    -- (InputBoxVisualTemplate) in the strip above the list, across its width.
    local count = CreateFrame("Frame", nil, panel)
    count:SetPoint("TOPLEFT", 6, -2)
    count:SetPoint("TOPRIGHT", -2, -2)
    count:SetHeight(20)
    local left = count:CreateTexture(nil, "BACKGROUND")
    left:SetAtlas("common-search-border-left")
    left:SetSize(8, 20)
    left:SetPoint("LEFT", -5, 0)
    local right = count:CreateTexture(nil, "BACKGROUND")
    right:SetAtlas("common-search-border-right")
    right:SetSize(8, 20)
    right:SetPoint("RIGHT")
    local middle = count:CreateTexture(nil, "BACKGROUND")
    middle:SetAtlas("common-search-border-middle")
    middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
    middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    countLoot = count:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    countLoot:SetPoint("RIGHT", -5, 0)
    countBosses = count:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    countBosses:SetPoint("RIGHT", countLoot, "LEFT", -12, 0)

    scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 0, -29)
    scrollBox:SetPoint("BOTTOMRIGHT", 0, 2)
    local scrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 8, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 8, 0)

    -- Insets and spacing like the quest log's list.
    local view = CreateScrollBoxListLinearView(0, 8, 9, 6, 0)
    view:SetElementFactory(function(factory, data)
        if data.kind == "gap" then
            factory("ForgedDungeonCompanionGapTemplate")
        elseif data.kind == "wing" then
            factory("ForgedDungeonCompanionWingTemplate", WingRowInit)
        elseif data.kind == "boss" then
            factory("ForgedDungeonCompanionBossTemplate", BossRowInit)
        else
            factory("ForgedDungeonCompanionItemTemplate", ItemRowInit)
        end
    end)
    view:SetElementExtentCalculator(function(index, data)
        if data.kind == "gap" then return data.height end
        return data.kind == "wing" and 28 or 22
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
end

-- Tabs -------------------------------------------------------------------------------

local function ShowDungeons(show)
    showDungeons = show
    questsTab:SetChecked(not show)
    dungeonsTab:SetChecked(show)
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

-- Icon tabs like the game's other side tabs: the icon fills the tab
-- (SetFillToInterior's default 50 px, clipped to the tab by the template's
-- mask), so its own border is cut away. Inactive tabs keep their colours.
local function CreateTab(tooltip, icon)
    local tab = CreateFrame("Frame", nil, QuestMapFrame, "LargeSideTabButtonTemplate")
    tab.tooltipText = tooltip
    tab:SetFrameLevel(QuestMapFrame:GetFrameLevel() + 30)
    tab.Icon:SetTexture(icon)
    tab:SetFillToInterior(true)
    return tab
end

local function SetupTabs()
    questsTab = CreateTab(QUEST_LOG or "Quest Log", "Interface\\Icons\\INV_SideTab_QuestLog_c60")
    -- Against the window's edge and level with the map's own side tab (Blizzard's
    -- QuestsTab offset, 5, -28, left a gap and sat too low on Forever's window).
    questsTab:SetPoint("TOPLEFT", QuestMapFrame, "TOPRIGHT", -1, -5)

    dungeonsTab = CreateTab("Dungeons", "Interface\\Icons\\Achievement_Dungeon_ClassicDungeonMaster")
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
    -- Closing the map goes back to the normal map and quest log; opening it
    -- inside a dungeon opens the Dungeons tab on that dungeon.
    WorldMapFrame:HookScript("OnHide", function()
        if showDungeons then ShowDungeons(false) end
    end)
    WorldMapFrame:HookScript("OnShow", function()
        if ns.CurrentDungeon() then ShowDungeons(true) end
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
    -- Item names coming in: sort the open loot again, once per burst.
    local names = CreateFrame("Frame")
    local pending = false
    names:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    names:SetScript("OnEvent", function()
        if not waitingForNames or pending or not panel:IsVisible() then return end
        pending = true
        C_Timer.After(0.2, function()
            pending = false
            if panel:IsVisible() then Refresh() end
        end)
    end)
    -- A quest picked on the map opens its details in the quest log.
    if QuestMapFrame_ShowQuestDetails then
        hooksecurefunc("QuestMapFrame_ShowQuestDetails", function()
            if showDungeons then ShowDungeons(false) end
        end)
    end
end
