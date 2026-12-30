-- The page Biome items in the Fika window: the reminder's switch, and what the character lacks per raid and boss, with
-- where each item comes from.

local _, hud = ...
local Style = Fika.Style

local BOSS_ROW, FACE, ITEM_ICON, BOSS_LIST_WIDTH, GAP = 40, 28, 32, 260, 16
local selectedRaid, selectedBoss = Fika.biomeRaids[1], nil

local function createBossRow(page, card)
    local row = CreateFrame("Button", nil, card)
    row:SetHeight(BOSS_ROW)
    row.selected = Style.RoundedFill(row, Style.radius.control)
    row.face = hud.CreateBiomeFace(row, FACE, 8)
    row.name = Style.Text(row, Style.size.body)
    row.name:SetPoint("LEFT", 8 + FACE + 10, 0)
    row.count = Style.Text(row, Style.size.body, "textDim")
    row.count:SetPoint("RIGHT", -10, 0)
    Style.AddHighlight(row, 0.05)
    row:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        selectedBoss = self.boss
        page:Render()
    end)
    return row
end

local function createItemRow(card)
    local row = CreateFrame("Frame", nil, card)
    row:EnableMouse(true)
    row.line = Style.Hairline(row)
    row.line:SetPoint("TOPLEFT")
    row.line:SetPoint("TOPRIGHT")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ITEM_ICON, ITEM_ICON)
    row.icon:SetPoint("LEFT")
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = Style.Wrap(Style.Text(row, Style.size.body))
    row.name:SetPoint("TOPLEFT", ITEM_ICON + 12, -9)
    row.where = Style.Wrap(Style.Text(row, Style.size.caption, "faint"))
    row.where:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.bonus = Style.Text(row, Style.size.body, "text")
    row.bonus:SetPoint("RIGHT")
    row.match = Style.Text(row, Style.size.body, "textDim")
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and Fika.SearchItemAtAuction then Fika.SearchItemAtAuction(self.itemID, self.name:GetText()) end
    end)
    return row
end

hud.biomeItemsPage = Style.SettingsPage("Biome items", function(page)
    local content = page.content
    local showCard = Style.Card(content)
    local show = Style.CheckRow(showCard, "Show in raids", function(isChecked)
        hud.SetReminderSetting("isBiomeReminderShown", isChecked)
    end, "When you enter a raid and after every boss kill: the biome items in your bags for the bosses you can pull now. Click one to use or equip it. This character only.")
    show:SetPoint("TOPLEFT", 16, -8)

    local caption = Style.Caption(content, "Missing", "faint")
    local raidNames = {}
    for index, raid in ipairs(Fika.biomeRaids) do raidNames[index] = raid.name end
    local raidSegment = Style.Segment(content, raidNames, function(index)
        selectedRaid, selectedBoss = Fika.biomeRaids[index], nil
        page.area:ScrollToTop()
        page:Render()
    end)
    local bossCard, itemCard = Style.Card(content), Style.Card(content)
    itemCard.title = Style.Text(itemCard, Style.size.title, "text", true)
    itemCard.title:SetPoint("TOPLEFT", 16, -12)
    itemCard.type = Style.Text(itemCard, Style.size.body, "textDim")
    itemCard.type:SetPoint("LEFT", itemCard.title, "RIGHT", 12, 0)
    local bossRows, itemRows = {}, {}

    -- Whole raid first, then the bosses. Returns the card's height.
    local function layoutBosses(width, missing)
        for index = 1, #selectedRaid.bosses + 1 do
            local row, boss = bossRows[index] or createBossRow(page, bossCard), selectedRaid.bosses[index - 1]
            bossRows[index] = row
            row.boss = boss
            row.face:Set(boss, selectedRaid.places[1])
            row.name:SetText(boss and boss.name or "Whole raid")
            row.count:SetText(#hud.MissingBiomeItemsFor(boss, selectedRaid, missing))
            row.selected:SetColor("gold", boss == selectedBoss and 0.14 or 0)
            Style.SetTextColor(row.name, boss == selectedBoss and "title" or "text")
            row:SetPoint("TOPLEFT", 8, -8 - (index - 1) * BOSS_ROW)
            row:SetWidth(width - 16)
            row:Show()
        end
        for index = #selectedRaid.bosses + 2, #bossRows do bossRows[index]:Hide() end
        return 16 + (#selectedRaid.bosses + 1) * BOSS_ROW
    end

    local function layoutItems(width, missing)
        itemCard.title:SetText(selectedBoss and selectedBoss.name or "Whole raid")
        itemCard.type:SetText(selectedBoss and table.concat(selectedBoss.types, ", ") or "")
        local bonusWidth, matchWidth = 0, 0
        for index, entry in ipairs(missing) do
            local row = itemRows[index] or createItemRow(itemCard)
            itemRows[index] = row
            row.itemID = entry.item.itemID
            row.icon:SetTexture(C_Item.GetItemIconByID(entry.item.itemID))
            row.name:SetText(entry.item.name)
            local quality = ITEM_QUALITY_COLORS[entry.item.quality]
            row.name:SetTextColor(quality.r, quality.g, quality.b)
            row.where:SetText(entry.item.where)
            row.bonus:SetText(hud.BiomeBonusText(entry.item, entry.match, true))
            -- With a boss picked, its own type is in the title.
            local isBossType = selectedBoss and #selectedBoss.types == 1 and entry.match == selectedBoss.types[1]
            row.match:SetText(isBossType and "" or entry.match)
            bonusWidth = math.max(bonusWidth, row.bonus:GetStringWidth())
            matchWidth = math.max(matchWidth, isBossType and 0 or row.match:GetStringWidth())
        end
        local rowWidth, y = width - 32, 44
        bonusWidth, matchWidth = math.ceil(bonusWidth), math.ceil(matchWidth)
        local textWidth = rowWidth - ITEM_ICON - 12 - bonusWidth - 16 - (matchWidth > 0 and matchWidth + 16 or 0)
        for index = 1, #missing do
            local row = itemRows[index]
            row.name:SetWidth(textWidth)
            row.where:SetWidth(textWidth)
            row.match:SetPoint("LEFT", row, "RIGHT", -bonusWidth - 16 - matchWidth, 0)
            local height = math.ceil(row.name:GetStringHeight() + row.where:GetStringHeight()) + 20
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 16, -y)
            row:SetSize(rowWidth, height)
            row:Show()
            y = y + height
        end
        for index = #missing + 1, #itemRows do itemRows[index]:Hide() end
        return y + 8
    end

    page.area:HookScript("OnSizeChanged", function() if page:IsVisible() then page:Render() end end)
    function page:Render()
        local width = self.area:GetWidth()
        -- Not laid out yet: OnSizeChanged draws it.
        if width < 100 then return end
        show:SetChecked(hud.ReminderSettings().isBiomeReminderShown)
        local showHeight = show:Measure(width - 32, true)
        show:SetSize(width - 32, showHeight)
        showCard:SetPoint("TOPLEFT")
        showCard:SetSize(width, showHeight + 16)
        local hasSims = Fika.BiomeSimsForRaid ~= nil and Fika.BiomeSimsForRaid(selectedRaid.name) ~= nil
        caption:SetShown(not hasSims)
        raidSegment:SetShown(not hasSims)
        bossCard:SetShown(not hasSims)
        itemCard:SetShown(not hasSims)
        if hasSims then
            self.area:SetContentHeight(showHeight + 16)
            return
        end
        local y = showHeight + 16 + 24
        caption:SetPoint("TOPLEFT", 0, -y - 10)
        raidSegment:ClearAllPoints()
        raidSegment:SetPoint("TOPRIGHT", 0, -y)
        for index, raid in ipairs(Fika.biomeRaids) do
            if raid == selectedRaid then raidSegment:Select(index) end
        end
        y = y + 32 + 8
        -- Side by side, or the items under the bosses where their names would have no room.
        local isTwoColumns = width >= 800
        local bossWidth = isTwoColumns and BOSS_LIST_WIDTH or width
        local itemWidth = isTwoColumns and width - BOSS_LIST_WIDTH - GAP or width
        local missing = hud.MissingBiomeItems(selectedRaid)
        local bossHeight = layoutBosses(bossWidth, missing)
        local itemHeight = layoutItems(itemWidth, hud.MissingBiomeItemsFor(selectedBoss, selectedRaid, missing))
        bossCard:SetPoint("TOPLEFT", 0, -y)
        bossCard:SetSize(bossWidth, bossHeight)
        itemCard:ClearAllPoints()
        itemCard:SetPoint("TOPLEFT", isTwoColumns and BOSS_LIST_WIDTH + GAP or 0, isTwoColumns and -y or -y - bossHeight - GAP)
        itemCard:SetSize(itemWidth, itemHeight)
        self.area:SetContentHeight(y + (isTwoColumns and math.max(bossHeight, itemHeight) or bossHeight + GAP + itemHeight))
    end

    -- An item bought, taken from the mail or put on leaves the list. Only while the page shows, and after a fight.
    local bags, isRenderPending = CreateFrame("Frame", nil, page), false
    bags:SetScript("OnShow", function(self)
        self:RegisterEvent("BAG_UPDATE_DELAYED")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
    end)
    bags:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
    bags:SetScript("OnEvent", function()
        if isRenderPending or InCombatLockdown() then return end
        isRenderPending = true
        C_Timer.After(0.5, function()
            isRenderPending = false
            if page:IsVisible() and not InCombatLockdown() then page:Render() end
        end)
    end)
    if page:IsVisible() then bags:GetScript("OnShow")(bags) end
end)

-- From a number in the reminder: the page on that boss, or on the whole raid.
function hud.OpenBiomeItemsPage(raid, boss)
    selectedRaid, selectedBoss = raid, boss
    local page = hud.biomeItemsPage
    -- A page already shown draws again.
    Fika.OpenWindow("FikaHUD", page.name)
    if page.area then page.area:ScrollToTop() end
end
