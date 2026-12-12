-- The addon's pages: Angleur, and with Quickdraw "EllesmereUI Quickdraw": a card per bag menu with its topic chips and
-- what it adds, and per menu an items view to switch bag items off. With Fika they are pages in the Fika window, else
-- Options > AddOns > Fika Tweaks with the Quickdraw page under it. Built at their first show.
local _, tweaks = ...
local Style = tweaks.Style
local MAX_ICONS = 12

local angleurPage = Style.SettingsPage("Angleur", function(page)
    local oneKey = Style.SettingsSection(page.content, "One Key", "wide", true)
    local keyDown = oneKey:Add(Style.CheckRow(page.content, "Cast on key down", function(isChecked)
        tweaks.SetAngleurKeyDown(isChecked)
        page:Render()
    end, "One Key method: the cast starts when you press the key, not when you let go."))
    local sections = { oneKey }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        keyDown:SetChecked(AddonTweaksDB.isAngleurKeyDownOn ~= false)
        Style.LayoutSettings(self, sections)
    end
end)

-- EllesmereUI: Quickdraw bag menus. Only with Quickdraw.
local quickdraw = tweaks.quickdraw
local hasBagMenus = quickdraw ~= nil and tweaks.BAG_TOPICS ~= nil

local function MenuName(palette, paletteIndex)
    return palette and palette.name or quickdraw.AutoPaletteName(paletteIndex)
end

local function ToggleTopic(paletteIndex, topicKey)
    local palette = quickdraw.EnsurePalette(paletteIndex)
    if not palette then return end
    local topics = tweaks.TopicsOf(palette) or {}
    topics[topicKey] = not topics[topicKey] or nil
    palette.tweaksBagTopics = next(topics) and topics or nil
    tweaks.RefreshBagMenus()
end

local function SetItemSwitchedOff(paletteIndex, itemID, isOff)
    local palette = quickdraw.EnsurePalette(paletteIndex)
    if not palette then return end
    local switchedOff = palette.tweaksSwitchedOffItems or {}
    switchedOff[itemID] = isOff or nil
    palette.tweaksSwitchedOffItems = next(switchedOff) and switchedOff or nil
    tweaks.RefreshBagMenus()
end

local function ShowItemTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(self.itemID)
    GameTooltip:Show()
end

local panel
-- nil shows the menus, a palette index shows that menu's items.
local viewingPaletteIndex

-- The Adds row of a menu card: the icons of the bag items it adds, how many are switched off, and a click opens them.
local function CreateAddsRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row.fill = Style.RoundedFill(row, Style.radius.control)
    row.label = Style.Text(row, Style.size.body, "textDim")
    row.label:SetPoint("LEFT", 0, 0)
    row.label:SetText("Adds")
    row.icons = {}
    for index = 1, MAX_ICONS do
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(24, 24)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetPoint("LEFT", index == 1 and row.label or row.icons[index - 1], "RIGHT", index == 1 and 12 or 4, 0)
        row.icons[index] = icon
    end
    row.chevron = Style.Glyph(row, "chevron", 14, "faint")
    row.chevron:SetPoint("RIGHT", -4, 0)
    row.offCount = Style.Text(row, Style.size.caption, "faint")
    row.offCount:SetPoint("RIGHT", row.chevron, "LEFT", -8, 0)
    row:SetScript("OnEnter", function(self)
        self.fill:SetColor("white", 0.04)
        if self.offCount:IsShown() then
            GameTooltip:SetOwner(self.offCount, "ANCHOR_TOP")
            GameTooltip:SetText("Items you switch off stay off, even after you run out and get more.", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(self)
        self.fill:SetColor("white", 0)
        GameTooltip:Hide()
    end)
    function row:Measure() return 48 end
    return row
end

-- A card per Quickdraw menu, made when a menu first shows.
local menuSections, menuRows = {}, {}
local function MenuSection(paletteIndex)
    local section = menuSections[paletteIndex]
    if section then return section end
    local content = panel.content
    section = Style.SettingsSection(content, " ", "wide", true)
    section.chips = {}
    for _, topic in ipairs(tweaks.BAG_TOPICS) do
        local chip = Style.ToggleChip(content, function() ToggleTopic(paletteIndex, topic.key) panel:Render() end)
        chip.topicKey, chip.topicLabel = topic.key, topic.label
        section.chips[#section.chips + 1] = chip
    end
    section.chipRow = section:Add(Style.ChipRow(content))
    section.chipRow:SetGroups({ { chips = section.chips } })
    section.adds = section:Add(CreateAddsRow(content))
    section.adds:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        panel:ShowView(paletteIndex)
    end)
    menuSections[paletteIndex] = section
    return section
end

-- The items view: a section per picked topic, two columns, a check box row per bag item.
local topicSections, itemRows = {}, {}
local function TopicSection(index)
    local section = topicSections[index]
    if section then return section end
    section = Style.SettingsSection(panel.content, " ", index % 2 == 1 and 1 or 2, true)
    topicSections[index] = section
    return section
end
local function ItemRow(index)
    local row = itemRows[index]
    if row then return row end
    row = Style.CheckRow(panel.content, "", function(isChecked)
        SetItemSwitchedOff(viewingPaletteIndex, itemRows[index].itemID, not isChecked)
        panel:Render()
    end, nil, "Interface\\Icons\\INV_Misc_QuestionMark")
    row.count = Style.Text(row, Style.size.caption, "text", true)
    row.count:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 2, -2)
    row:SetScript("OnEnter", ShowItemTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    itemRows[index] = row
    return row
end

local function RenderMenus(sections)
    -- One bag scan per render: the chip counts and each menu's icons come from it.
    local byTopic = tweaks.ScanBagTopics()
    local profile = quickdraw.Profile()
    for paletteIndex = 1, quickdraw.PaletteCount() do
        local section = MenuSection(paletteIndex)
        section:SetShown(true)
        local palette = profile and profile.palettes and profile.palettes[paletteIndex]
        local topics = palette and tweaks.TopicsOf(palette)
        section.caption:SetText(MenuName(palette, paletteIndex):upper())
        for _, chip in ipairs(section.chips) do
            chip:SetLabel(chip.topicLabel, #byTopic[chip.topicKey])
            chip:SetOn(topics and topics[chip.topicKey])
        end
        local switchedOff = palette and palette.tweaksSwitchedOffItems or {}
        local added, offCount = {}, 0
        for _, itemID in ipairs(tweaks.MatchingBagItems(topics or {}, byTopic)) do
            if switchedOff[itemID] then offCount = offCount + 1 else added[#added + 1] = itemID end
        end
        -- No topic picked: the menu adds nothing, so no Adds row.
        section.adds:SetShown(topics ~= nil)
        for index, icon in ipairs(section.adds.icons) do
            icon:SetShown(added[index] ~= nil)
            if added[index] then icon:SetTexture(C_Item.GetItemIconByID(added[index])) end
        end
        section.adds.offCount:SetText(offCount .. " off")
        section.adds.offCount:SetShown(offCount > 0)
        sections[#sections + 1] = section
    end
    for paletteIndex = quickdraw.PaletteCount() + 1, #menuSections do menuSections[paletteIndex]:SetShown(false) end
end

local function RenderItems(sections)
    local palette = quickdraw.EnsurePalette(viewingPaletteIndex)
    panel.menuName:SetText(MenuName(palette, viewingPaletteIndex))
    local topics = palette and tweaks.TopicsOf(palette) or {}
    local byTopic = tweaks.ScanBagTopics()
    local switchedOff = palette and palette.tweaksSwitchedOffItems or {}
    local isListed, rowCount, sectionCount = {}, 0, 0
    for _, topic in ipairs(tweaks.BAG_TOPICS) do
        local itemIDs = {}
        for _, itemID in ipairs(topics[topic.key] and byTopic[topic.key] or {}) do
            if not isListed[itemID] then
                isListed[itemID] = true
                itemIDs[#itemIDs + 1] = itemID
            end
        end
        if #itemIDs > 0 then
            sectionCount = sectionCount + 1
            local section = TopicSection(sectionCount)
            section:SetShown(true)
            section.caption:SetText(topic.label:upper())
            section.rows = {}
            for _, itemID in ipairs(itemIDs) do
                rowCount = rowCount + 1
                local row = ItemRow(rowCount)
                row:Show()
                row.itemID = itemID
                row.icon:SetTexture(C_Item.GetItemIconByID(itemID))
                local isOff = switchedOff[itemID]
                row.icon:SetDesaturated(isOff and true or false)
                row.icon:SetAlpha(isOff and 0.55 or 1)
                row.label:SetText(C_Item.GetItemNameByID(itemID) or ("Item " .. itemID))
                row.count:SetText(PlayerHasToy(itemID) and "" or C_Item.GetItemCount(itemID))
                row:SetChecked(not isOff)
                section:Add(row)
            end
            sections[#sections + 1] = section
        end
    end
    for index = sectionCount + 1, #topicSections do topicSections[index]:SetShown(false) end
    for index = rowCount + 1, #itemRows do itemRows[index]:Hide() end
    panel.emptyText:SetShown(sectionCount == 0)
end

local function BuildQuickdrawPage(page)
    page.emptyText = Style.Text(page.content, Style.size.body, "textDim")
    page.emptyText:SetPoint("TOPLEFT")
    page.emptyText:SetText("No bag items match these topics")
    -- The items view's head: back, the page name (a click goes back too), then the menu's name.
    page.crumb = CreateFrame("Frame", nil, page)
    page.crumb:SetPoint("TOPLEFT", 16, -16)
    page.crumb:SetSize(600, 32)
    local back = Style.GlyphButton(page.crumb, "chevron", function() page:ShowView(nil) end)
    back.glyph:SetTexCoord(1, 0, 0, 1)
    back:SetPoint("LEFT")
    local pageLink = CreateFrame("Button", nil, page.crumb)
    pageLink.label = Style.Text(pageLink, Style.size.heading, "textDim")
    pageLink.label:SetPoint("LEFT")
    pageLink.label:SetText("EllesmereUI Quickdraw")
    pageLink:SetPoint("LEFT", back, "RIGHT", 8, 0)
    pageLink:SetSize(pageLink.label:GetStringWidth(), 28)
    pageLink:SetScript("OnClick", function() page:ShowView(nil) end)
    pageLink:SetScript("OnEnter", function(self) Style.SetTextColor(self.label, "text") end)
    pageLink:SetScript("OnLeave", function(self) Style.SetTextColor(self.label, "textDim") end)
    local slash = Style.Text(page.crumb, Style.size.heading, "faint")
    slash:SetPoint("LEFT", pageLink.label, "RIGHT", 10, 0)
    slash:SetText("/")
    page.menuName = Style.Text(page.crumb, Style.size.heading, "title", true)
    page.menuName:SetPoint("LEFT", slash, "RIGHT", 10, 0)

    local sections = {}
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        for index = #sections, 1, -1 do sections[index] = nil end
        local isItems = viewingPaletteIndex ~= nil
        self.title:SetShown(not isItems)
        self.crumb:SetShown(isItems)
        for _, section in ipairs(isItems and menuSections or topicSections) do section:SetShown(false) end
        self.emptyText:Hide()
        if isItems then RenderItems(sections) else RenderMenus(sections) end
        Style.LayoutSettings(self, sections)
    end
    -- Only a change of view scrolls back to the top; a tapped chip keeps the place.
    function page:ShowView(paletteIndex)
        viewingPaletteIndex = paletteIndex
        self.area:ScrollToTop()
        self:Render()
    end
end

if hasBagMenus then
    panel = Style.SettingsPage("EllesmereUI Quickdraw", BuildQuickdrawPage)
    panel:HookScript("OnShow", function(self) self:RegisterEvent("BAG_UPDATE_DELAYED") end)
    panel:SetScript("OnHide", function(self)
        self:UnregisterEvent("BAG_UPDATE_DELAYED")
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        viewingPaletteIndex = nil
    end)
    panel:SetScript("OnEvent", function(self, event)
        if InCombatLockdown() then
            self:RegisterEvent("PLAYER_REGEN_ENABLED")
            return
        end
        if event == "PLAYER_REGEN_ENABLED" then self:UnregisterEvent(event) end
        self:Render()
    end)
end

-- In the Fika window when Fika is on, else the game's settings: Angleur is the Fika Tweaks page, Quickdraw under it.
if Fika and Fika.RegisterPage then
    Fika.RegisterPage("AddonTweaks", "Angleur", angleurPage)
    if panel then Fika.RegisterPage("AddonTweaks", "EllesmereUI Quickdraw", panel) end
else
    local category = Settings.RegisterCanvasLayoutCategory(angleurPage, "Fika Tweaks")
    Settings.RegisterAddOnCategory(category)
    if panel then Settings.RegisterCanvasLayoutSubcategory(category, panel, "EllesmereUI Quickdraw") end
end
