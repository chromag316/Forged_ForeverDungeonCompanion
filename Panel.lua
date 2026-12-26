local addonName, ns = ...

-- The Dungeons tab of the world map. Forever's world map has the quest log at
-- its side but hides the side tabs Blizzard's other game modes have, so the
-- addon adds two of its own on the quest log's edge: Quests and Dungeons.
-- Dungeons lays a panel over the quest log (the dungeon's loot by type, with a
-- search box and a type filter over it), a breadcrumb of its own (Dungeons > dungeon > map
-- level, each with a dropdown) over the map's, and the picked dungeon's map, with a skull on each boss,
-- over the world map. Blizzard's frames are only hooked and covered; only the
-- window's title text is set while the tab is open.

local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\Maps\\"
local BLIZZARD_WIDTH, BLIZZARD_HEIGHT = 1002 / 1024, 668 / 1024 -- the map's part of Blizzard's images
local PAINTED_HEIGHT = 683 / 1024                               -- and of the painted ones
local OVERLAY_LEVEL = 9100                                      -- above the map, its pins and Dungeon Maps
local TITLE = "Dungeon Loot"
local PIN_ICON_SHARE = 0.36 -- the skull's share of the quest disc atlas's width: about half the dark disc inside its gold ring, like the quest pins' icons

local panel, scrollBox, searchBox, filterButton, emptyText
local overlay, art, noMapText, bar, homeButton, dungeonButton, viewButton
local pins, pinByBoss = {}, {}
local blizzardTitle
local questsTab, dungeonsTab
local showDungeons = false
local selected -- the clicked item's entry: its bosses' skulls stay lit
local collapsed = {} -- [item type label] = true while its items are hidden
local namesLoading = false -- some of the listed dungeon's item names aren't there yet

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

-- Lights up the skulls of the bosses that drop an item, as if they were hovered.
local function HighlightSources(entry)
    for _, pin in ipairs(pins) do SetPinHighlighted(pin, false) end
    for _, source in ipairs(entry and entry.sources or {}) do
        local pin = pinByBoss[source.boss]
        if pin then SetPinHighlighted(pin, true) end
    end
end

local function PinOnEnter(pin)
    SetPinHighlighted(pin, true)
    -- Follows the pointer while the pin is hovered, like quest pins.
    GameTooltip:SetOwner(pin, "ANCHOR_CURSOR_RIGHT", 5, 2)
    GameTooltip:SetText(pin.boss.name, 1, 1, 1)
    GameTooltip:Show()
end

local function PinOnLeave()
    HighlightSources(selected)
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
                -- A rare's disc is grey with a silver ring: the same disc without its colour.
                pin.NormalTexture:SetDesaturated(boss.rare == true)
                SetPinHighlighted(pin, false)
                pin:Show()
                pinByBoss[boss] = pin
            end
        end
    end
    for i = used + 1, #pins do
        pins[i]:Hide()
    end
    HighlightSources(selected)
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
        rootDescription:CreateButton(dungeon.name, SelectDungeon, dungeon)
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

-- Loot list --------------------------------------------------------------------------

local function ViewName(dungeon, view)
    return Views(dungeon)[view][2] or ("Level %d"):format(view)
end

-- The map level to switch to for an item: its first boss with a skull's, unless
-- one of its bosses is on the level shown.
local function OtherView(entry)
    local dungeon = SelectedDungeon()
    if not Views(dungeon) then return end
    local shown, other = GetView(dungeon), nil
    for _, source in ipairs(entry.sources) do
        local pin = source.boss.pin
        if pin and pin[1] == shown then return end
        if pin and not other then other = pin[1] end
    end
    return other
end

local function ItemRowOnEnter(row)
    local entry = row.entry
    HighlightSources(entry)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(entry.item)
    if #entry.sources > 1 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Dropped by")
        for _, source in ipairs(entry.sources) do
            GameTooltip:AddDoubleLine(source.boss.name, ns.ChanceText(source.chance), 1, 1, 1, 1, 1, 1)
        end
    end
    local other = OtherView(entry)
    if other then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("Click to show the boss on %s."):format(ViewName(SelectedDungeon(), other)), 0, 1, 0)
    end
    GameTooltip:Show()
end

local function ItemRowOnLeave()
    HighlightSources(selected)
    GameTooltip_Hide()
end

local function UpdateRowSelected(row)
    if not row.entry then return end -- a header or gap
    row.Selected:SetShown(selected ~= nil and row.entry.item == selected.item)
end

-- A click selects the item and goes to its boss's map level; another click on
-- it deselects it, unless its boss is on another level again.
local function ItemRowOnClick(row)
    if IsModifiedClick() then
        local _, link = C_Item.GetItemInfo(row.entry.item)
        if link then HandleModifiedItemClick(link) end
        return
    end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    local entry = row.entry
    local other = OtherView(entry)
    if other then
        selected = entry
        ns.db.views[SelectedDungeon().map] = other
        RefreshMap()
    elseif selected and selected.item == entry.item then
        selected = nil
    else
        selected = entry
    end
    scrollBox:ForEachFrame(UpdateRowSelected)
    ItemRowOnEnter(row) -- the tooltip, and the skulls now on the map
end

local function ItemRowInit(row, entry)
    row.entry = entry
    UpdateRowSelected(row)
    row.Icon:SetTexture(C_Item.GetItemIconByID(entry.item))
    row.Source:SetText(ns.SourceText(entry))
    row.Name:SetText(RETRIEVING_ITEM_INFO or "")
    row.Name:SetTextColor(1, 1, 1)
    local item = Item:CreateFromItemID(entry.item)
    item:ContinueOnItemLoad(function()
        if row.entry ~= entry then return end -- the row shows another item by now
        row.Name:SetText(item:GetItemName())
        local color = item:GetItemQualityColor()
        if color then
            row.Name:SetTextColor(color.r, color.g, color.b)
        end
    end)
    row:SetScript("OnEnter", ItemRowOnEnter)
    row:SetScript("OnLeave", ItemRowOnLeave)
    row:SetScript("OnClick", ItemRowOnClick)
end

local RefreshList

local function HeaderRowInit(row, data)
    local label = data.header
    row:SetHeaderText(label)
    row:UpdateCollapsedState(collapsed[label] == true)
    row:SetTooltipText(nil)
    row:SetClickHandler(function()
        collapsed[label] = not collapsed[label] or nil
        RefreshList()
    end)
end

-- The list's rows: the found entries under a header for each main item type.
-- The gaps are the quest log's (QuestLogQuests_UpdateButtonSpacing in
-- QuestMapFrame.lua): 8 above the first header, 6 between headers, 2 from a
-- header to its first row and 4 from a row to the next header.
local function ListRows(dungeon, found)
    local rows, previous = {}, nil
    local function Add(row, gap)
        rows[#rows + 1] = { gap = gap }
        rows[#rows + 1] = row
        previous = row
    end
    for _, group in ipairs(ns.DungeonLoot(dungeon).types.children) do
        local headed = false
        for _, entry in ipairs(found) do
            if entry.group == group then
                if not headed then
                    headed = true
                    Add({ header = group.label }, not previous and 8 or previous.header and 6 or 4)
                end
                if collapsed[group.label] then break end
                Add(entry, 2)
            end
        end
    end
    return rows
end

function RefreshList()
    local found
    found, namesLoading = ns.FilteredLoot(SelectedDungeon(), searchBox:GetText())
    -- An item no longer listed (search or filter) doesn't stay selected.
    if selected then
        local item = selected.item
        selected = nil
        for _, entry in ipairs(found) do
            if entry.item == item then selected = entry end
        end
        HighlightSources(selected)
    end
    scrollBox:SetDataProvider(CreateDataProvider(ListRows(SelectedDungeon(), found)), ScrollBoxConstants.RetainScrollPosition)
    emptyText:SetShown(#found == 0)
    filterButton:ValidateResetState()
end

-- The search or filter changed: the new list from its top, with nothing hidden.
local function RefilterList()
    wipe(collapsed)
    RefreshList()
    scrollBox:ScrollToBegin()
end

function Refresh()
    if not panel then return end
    RefreshList()
    RefreshMap()
end

-- Another dungeon has other item types and wings: the search and filter start over.
local function SetDungeon(dungeon)
    if ns.db.dungeon == dungeon.map then return end
    ns.db.dungeon = dungeon.map
    selected = nil
    ns.ClearFilter()
    searchBox:SetText("")
    scrollBox:ScrollToBegin()
end

function SelectDungeon(dungeon)
    SetDungeon(dungeon)
    Refresh()
end

-- The filter menu: the auction house's item types, those the dungeon drops, and
-- its wings.
local function FilterMenu(dropdown, rootDescription)
    local dungeon = SelectedDungeon()
    local function ToggleType(node)
        ns.ToggleType(node)
        RefilterList()
    end
    local function AddTypes(description, node)
        for _, child in ipairs(node.children) do
            AddTypes(description:CreateCheckbox(child.label, ns.IsTypePicked, ToggleType, child), child)
        end
    end
    if dungeon.wings then rootDescription:CreateTitle(TYPE or "Type") end
    AddTypes(rootDescription, ns.DungeonLoot(dungeon).types)
    if dungeon.wings then
        rootDescription:CreateTitle("Wing")
        for wing, name in ipairs(dungeon.wings) do
            rootDescription:CreateCheckbox(name, ns.IsWingPicked, function(index)
                ns.ToggleWing(index)
                RefilterList()
            end, wing)
        end
    end
end

local function SetupPanel()
    local content = QuestMapFrame.QuestsFrame or QuestMapFrame
    panel = CreateFrame("Frame", nil, QuestMapFrame)
    panel:SetPoint("TOPLEFT", content, "TOPLEFT")
    panel:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT")
    panel:SetFrameLevel(content:GetFrameLevel() + 20)
    panel:EnableMouse(true) -- keeps clicks from reaching the quest log underneath
    panel:Hide()

    -- The list's background starts below the strip with the search box, as the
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
    -- The search box where the quest log has its own, and the auction house's
    -- filter button (its red X clears the filter) next to it.
    filterButton = CreateFrame("DropdownButton", nil, panel, "WowStyle1FilterDropdownTemplate")
    filterButton:SetPoint("TOPRIGHT", -4, -3)
    filterButton:SetIsDefaultCallback(ns.IsFilterDefault)
    filterButton:SetDefaultCallback(function()
        ns.ClearFilter()
        RefilterList()
    end)
    filterButton:SetupMenu(FilterMenu)
    searchBox = CreateFrame("EditBox", nil, panel, "SearchBoxTemplate")
    searchBox:SetPoint("TOPLEFT", 6, -2)
    searchBox:SetPoint("RIGHT", filterButton, "LEFT", -8, 0)
    searchBox:SetHeight(20)
    searchBox:HookScript("OnTextChanged", function()
        if panel:IsVisible() then RefilterList() end
    end)

    scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 0, -29)
    scrollBox:SetPoint("BOTTOMRIGHT", 0, 2)
    local scrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 8, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 8, 0)

    -- Insets like the quest log's list; the gaps are rows of their own.
    local view = CreateScrollBoxListLinearView(0, 8, 9, 6, 0)
    view:SetElementFactory(function(factory, data)
        if data.gap then
            factory("ForgedDungeonCompanionGapTemplate")
        elseif data.header then
            factory("ForgedDungeonCompanionHeaderTemplate", HeaderRowInit)
        else
            factory("ForgedDungeonCompanionItemTemplate", ItemRowInit)
        end
    end)
    view:SetElementExtentCalculator(function(_, data)
        return data.gap or data.header and 22 or 36
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
    emptyText = panel:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    emptyText:SetPoint("TOP", scrollBox, "TOP", 0, -40)
    emptyText:SetText("No items found.")
    emptyText:Hide()
end

-- Tabs -------------------------------------------------------------------------------

local function ShowDungeons(show)
    showDungeons = show
    questsTab:SetChecked(not show)
    dungeonsTab:SetChecked(show)
    panel:SetShown(show)
    if show then
        local current = ns.CurrentDungeon()
        if current then SetDungeon(current) end
        Refresh()
    else
        selected = nil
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
    -- Item names coming in: search and sort the loot again, once per burst.
    local names = CreateFrame("Frame")
    local pending = false
    names:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    names:SetScript("OnEvent", function()
        if not namesLoading or pending or not panel:IsVisible() then return end
        pending = true
        C_Timer.After(0.2, function()
            pending = false
            if panel:IsVisible() then RefreshList() end
        end)
    end)
    -- A quest picked on the map opens its details in the quest log.
    if QuestMapFrame_ShowQuestDetails then
        hooksecurefunc("QuestMapFrame_ShowQuestDetails", function()
            if showDungeons then ShowDungeons(false) end
        end)
    end
end
