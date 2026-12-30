-- The Biome items reminder: a small window in a raid with a row per boss the raid can pull now and the items in the bags that
-- are better there. A click drinks or equips one. It comes when the raid is entered and at every boss kill, until Hide.
-- Out of combat only: its icons are secure buttons, and a state driver hides the window in a fight.

local _, hud = ...
local Style = Fika.Style

local PAD, HEADER, FOOTER, ROW, ROW_WITH_GAIN, ICON, ICON_GAP, FACE, COLUMN_GAP = 16, 44, 56, 48, 64, 40, 8, 32, 20
local NUMBER_WIDTH, NUMBER_HEIGHT = 40, 28
local TIP_ROW, TIP_ICON, TIP_ROWS_PER_COLUMN = 24, 20, 24
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local GOLD = Style.color.gold

local raid, lastRaid, openBosses
local isPutAway, isDriverOn, isRefreshPending, isListening = false, false, false, false
local nextCheckTimer
local window, tip
local rowFrames, itemButtons = {}, {}

-- A round picture at the left of a row. Set(boss, place): the boss's portrait, or without a boss the kind of zone.
function hud.CreateBiomeFace(row, size, x)
    -- One texture each: the mask of the zone's icon would stay on a portrait.
    local portrait, placeIcon = row:CreateTexture(nil, "ARTWORK"), row:CreateTexture(nil, "ARTWORK")
    for _, texture in ipairs({ portrait, placeIcon }) do
        texture:SetSize(size, size)
        texture:SetPoint("LEFT", x, 0)
    end
    placeIcon:SetMask(MASK)
    local face = { portrait = portrait, placeIcon = placeIcon }
    -- y: from the row's middle.
    function face:Set(boss, place, y)
        portrait:SetShown(boss ~= nil)
        placeIcon:SetShown(boss == nil and place ~= nil)
        portrait:SetPoint("LEFT", x, y or 0)
        placeIcon:SetPoint("LEFT", x, y or 0)
        if boss then
            SetPortraitTextureFromCreatureDisplayID(portrait, boss.portraitID)
        elseif place then
            placeIcon:SetTexture("Interface\\Icons\\" .. Fika.biomePlaceIcons[place])
        end
    end
    return face
end

-- The list of missing items beside the window --------------------------------------------------------------------------------

local function createTip()
    tip = CreateFrame("Frame", nil, UIParent)
    tip:SetFrameStrata("TOOLTIP")
    tip:SetClampedToScreen(true)
    Style.RoundedFill(tip, Style.radius.control):SetColor("ink", 1)
    Style.RoundedBorder(tip, Style.radius.control, "white", 0.22)
    tip.title = Style.Text(tip, Style.size.body, "text", true)
    tip.title:SetPoint("TOPLEFT", 14, -12)
    tip.more = Style.Text(tip, Style.size.body, "textDim")
    tip.hint = Style.Text(tip, Style.size.body, "gold")
    tip.hint:SetText("Click: show in Fika")
    tip.rows = {}
end

local function tipRow(index)
    local row = tip.rows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, tip)
    row:SetHeight(TIP_ROW)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(TIP_ICON, TIP_ICON)
    row.icon:SetPoint("LEFT")
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = Style.Text(row, Style.size.body)
    row.name:SetPoint("LEFT", TIP_ICON + 8, 0)
    row.match = Style.Text(row, Style.size.caption, "textDim")
    row.bonus = Style.Text(row, Style.size.caption, "textDim")
    row.bonus:SetPoint("RIGHT")
    tip.rows[index] = row
    return row
end

-- Two columns when the items do not fit in one. What does not fit in two is on the page.
local function showTip(titleText, missing)
    if not tip then createTip() end
    local shownCount = math.min(#missing, 2 * TIP_ROWS_PER_COLUMN)
    local columnCount = shownCount > TIP_ROWS_PER_COLUMN and 2 or 1
    local rowsPerColumn = math.ceil(shownCount / columnCount)
    local hasGains = missing[1] ~= nil and missing[1].gain ~= nil
    local nameWidth, matchWidth, bonusWidth = 0, 0, 0
    for index = 1, shownCount do
        local row, entry = tipRow(index), missing[index]
        row.icon:SetTexture(C_Item.GetItemIconByID(entry.item.itemID))
        row.name:SetText(entry.item.name)
        local quality = ITEM_QUALITY_COLORS[entry.item.quality]
        row.name:SetTextColor(quality.r, quality.g, quality.b)
        row.match:SetShown(not hasGains)
        if hasGains then
            row.bonus:SetText(string.format("%+.1f", entry.gain))
            Style.SetTextColor(row.bonus, "green")
        else
            row.match:SetText(entry.match)
            row.bonus:SetText(hud.BiomeBonusText(entry.item, entry.match))
            Style.SetTextColor(row.bonus, "textDim")
            matchWidth = math.max(matchWidth, row.match:GetStringWidth())
        end
        nameWidth = math.max(nameWidth, row.name:GetStringWidth())
        bonusWidth = math.max(bonusWidth, row.bonus:GetStringWidth())
    end
    local matchX = TIP_ICON + 8 + math.ceil(nameWidth) + 16
    local columnWidth = hasGains and (matchX + math.ceil(bonusWidth)) or (matchX + math.ceil(matchWidth) + 16 + math.ceil(bonusWidth))
    for index = 1, shownCount do
        local row, column = tip.rows[index], math.floor((index - 1) / rowsPerColumn)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 14 + column * (columnWidth + 28), -40 - ((index - 1) % rowsPerColumn) * TIP_ROW)
        row:SetWidth(columnWidth)
        if not hasGains then row.match:SetPoint("LEFT", matchX, 0) end
        row:Show()
    end
    for index = shownCount + 1, #tip.rows do tip.rows[index]:Hide() end
    local y = 40 + rowsPerColumn * TIP_ROW + 8
    tip.title:SetText(titleText)
    tip.more:SetShown(#missing > shownCount)
    if #missing > shownCount then
        tip.more:SetText("and " .. #missing - shownCount .. " more")
        tip.more:SetPoint("TOPLEFT", 14, -y)
        y = y + TIP_ROW
    end
    tip.hint:SetPoint("TOPLEFT", 14, -y)
    local width = math.max(columnCount * columnWidth + (columnCount - 1) * 28, tip.title:GetStringWidth(), tip.hint:GetStringWidth())
    tip:SetSize(28 + math.ceil(width), y + 20 + 12)
    tip:SetScale(window:GetScale())
    tip:Show()
end

local function hideTip()
    if tip then tip:Hide() end
end

-- Beside the window, at its left when the right has no room.
local function placeBeside(frame, scale)
    local isRoomAtRight = (window:GetRight() or 0) * window:GetScale() + (frame:GetWidth() + 8) * scale <= UIParent:GetWidth()
    frame:ClearAllPoints()
    if isRoomAtRight then frame:SetPoint("TOPLEFT", window, "TOPRIGHT", 8, 0) else frame:SetPoint("TOPRIGHT", window, "TOPLEFT", -8, 0) end
end

-- The window -------------------------------------------------------------------------------------------------------------------

-- A number of missing items. button.boss: the boss it is for, nil for the whole raid. With sims also button.missing (its items), title
-- and typeName.
local function createNumberButton(parent)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(NUMBER_WIDTH, NUMBER_HEIGHT)
    local fill = Style.RoundedFill(button, Style.radius.control)
    Style.RoundedBorder(button, Style.radius.control, "white", 0.16)
    button.label = Style.PillLabel(button, Style.size.body, "text")
    button.label:SetPoint("CENTER")
    button:SetScript("OnEnter", function(self)
        fill:SetColor("gold", 1)
        Style.SetTextColor(self.label, "ink")
        showTip(self.title or raid.name, self.missing or hud.MissingBiomeItemsFor(self.boss, raid, hud.MissingBiomeItems(raid)))
        placeBeside(tip, tip:GetScale())
    end)
    button:SetScript("OnLeave", function(self)
        fill:SetColor("gold", 0)
        Style.SetTextColor(self.label, "text")
        hideTip()
    end)
    button:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        if self.missing then Fika.OpenBiomeSims(raid.name, self.typeName) else hud.OpenBiomeItemsPage(raid, self.boss) end
    end)
    return button
end

local function paintItemButton(button, isHovered)
    if isHovered then button:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1) else button:SetBackdropBorderColor(1, 1, 1, 0.28) end
    button.glow:SetShown(isHovered)
end

local function showItemTooltip(button)
    GameTooltip:SetOwner(button, "ANCHOR_NONE")
    GameTooltip:SetItemByID(button.item.itemID)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(button.item.slot and "Click: equip" or "Click: use", GOLD[1], GOLD[2], GOLD[3])
    GameTooltip:Show()
    placeBeside(GameTooltip, GameTooltip:GetScale())
end

local function createItemButton()
    local button = CreateFrame("Button", nil, window, "SecureActionButtonTemplate, BackdropTemplate")
    -- The template acts on the key-down or key-up click, by the ActionButtonUseKeyDown setting.
    button:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    button:SetSize(ICON, ICON)
    button:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 2 })
    button:SetBackdropColor(0.05, 0.05, 0.05, 1)
    button.texture = button:CreateTexture(nil, "ARTWORK")
    button.texture:SetPoint("TOPLEFT", 2, -2)
    button.texture:SetPoint("BOTTOMRIGHT", -2, 2)
    button.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- Brighter under the mouse.
    button.glow = button:CreateTexture(nil, "ARTWORK", nil, 1)
    button.glow:SetAllPoints(button.texture)
    button.glow:SetColorTexture(1, 1, 1, 0.18)
    button.count = button:CreateFontString(nil, "OVERLAY")
    button.count:SetFont(hud.fontFile, Style.size.caption, "OUTLINE")
    button.count:SetPoint("BOTTOMRIGHT", -3, 3)
    button.gain = Style.Text(button, Style.size.caption, "green")
    button.gain:SetPoint("TOP", button, "BOTTOM", 0, -2)
    button:SetAttribute("type1", "macro")
    button:SetScript("OnEnter", function(self)
        paintItemButton(self, true)
        showItemTooltip(self)
    end)
    button:SetScript("OnLeave", function(self)
        paintItemButton(self, false)
        GameTooltip:Hide()
    end)
    paintItemButton(button, false)
    return button
end

local function savePosition()
    Style.SnapWindow(window, true)
    -- In UIParent units, so another window scale keeps the corner where it is.
    local scale = window:GetScale()
    hud.SetReminderSetting("biomeReminderPosition", { x = window:GetLeft() * scale, y = window:GetTop() * scale })
end

local function createWindow()
    window = CreateFrame("Frame", "FikaHUDBiomeReminder", UIParent)
    window:Hide()
    window:SetFrameStrata("MEDIUM")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function(self)
        self.isDragged = true
        self:StartMoving()
    end)
    window:SetScript("OnDragStop", function(self)
        if not self.isDragged then return end
        self.isDragged = false
        self:StopMovingOrSizing()
        savePosition()
    end)
    window:SetScript("OnHide", hideTip)
    Style.RoundedFill(window, Style.radius.window):SetColor("window", 1)
    Style.RoundedBorder(window, Style.radius.window, "white", 0.10)
    Style.Shadow(window, 24, Style.radius.window)
    window.title = Style.Text(window, Style.size.title, "title", true)
    window.title:SetPoint("LEFT", window, "TOPLEFT", PAD, -HEADER / 2)
    window.title:SetText("Biome items")
    window.missing = Style.Text(window, Style.size.body, "textDim")
    window.missing:SetPoint("RIGHT", window, "TOPRIGHT", -PAD, -HEADER / 2)
    window.missing:SetText("Missing")
    local headerLine = Style.Hairline(window, 0.10)
    headerLine:SetPoint("TOPLEFT", 0, -HEADER)
    headerLine:SetPoint("TOPRIGHT", 0, -HEADER)
    local footerLine = Style.Hairline(window, 0.10)
    footerLine:SetPoint("BOTTOMLEFT", 0, FOOTER)
    footerLine:SetPoint("BOTTOMRIGHT", 0, FOOTER)
    window.hideButton = Style.Button(window, "Hide", "quiet", function()
        isPutAway = true
        -- Kept through a /reload in this raid.
        hud.SetReminderSetting("biomeReminderHiddenMap", raid.mapID)
        hud.RefreshBiomeReminder()
    end)
    window.hideButton:SetPoint("BOTTOMLEFT", PAD, 12)
    window.raidNumber = createNumberButton(window)
    window.raidNumber:SetPoint("RIGHT", window, "BOTTOMRIGHT", -PAD, FOOTER / 2)
    window.raidLabel = Style.Text(window, Style.size.body, "text")
    window.raidLabel:SetPoint("RIGHT", window.raidNumber, "LEFT", -12, 0)
    window.raidLabel:SetText("Whole raid")
end

local function rowFrame(index)
    local row = rowFrames[index]
    if row then return row end
    row = CreateFrame("Frame", nil, window)
    row.face = hud.CreateBiomeFace(row, FACE, 0)
    row.name = Style.Text(row, Style.size.body, "text")
    row.type = Style.Text(row, Style.size.body, "textDim")
    row.number = createNumberButton(row)
    rowFrames[index] = row
    return row
end

-- hasSims: missing has the gains, and the icons have theirs under them.
local function layout(rows, missing, hasSims)
    local rowHeight, centerY = hasSims and ROW_WITH_GAIN or ROW, hasSims and 8 or 0
    local nameWidth, typeWidth, iconColumns, buttonCount = 0, 0, 1, 0
    for index, data in ipairs(rows) do
        local row = rowFrame(index)
        row:SetHeight(rowHeight)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", PAD, -HEADER - 8 - (index - 1) * rowHeight)
        row:SetPoint("TOPRIGHT", -PAD, -HEADER - 8 - (index - 1) * rowHeight)
        row.face:Set(not data.isSameBoss and data.boss or nil, data.places and data.places[1], centerY)
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", FACE + 10, centerY)
        row.name:SetText(data.isSameBoss and "" or data.name)
        row.type:SetText(data.type)
        row.number:ClearAllPoints()
        row.number:SetPoint("RIGHT", row, "RIGHT", 0, centerY)
        row.number:SetShown(data.missingCount > 0)
        row.number.boss, row.number.title, row.number.missing, row.number.typeName = data.boss, data.name, data.missing, data.typeName
        row.number.label:SetText(data.missingCount)
        nameWidth = math.max(nameWidth, row.name:GetStringWidth())
        typeWidth = math.max(typeWidth, row.type:GetStringWidth())
        iconColumns = math.max(iconColumns, #data.entries)
        row:Show()
    end
    for index = #rows + 1, #rowFrames do rowFrames[index]:Hide() end
    local typeX = FACE + 10 + math.ceil(nameWidth) + COLUMN_GAP
    local iconX = typeX + math.ceil(typeWidth) + COLUMN_GAP
    -- An item is in the row of every boss it works on: one macro for all of its buttons.
    -- Weapons that only fit the main hand choose first, so a one-hander beside them goes in the off hand.
    local macros, claimedSlots = {}, {}
    for _, isMainHand in ipairs({ true, false }) do
        for _, data in ipairs(rows) do
            for _, entry in ipairs(data.entries) do
                if (entry.item.slot == "mainHand") == isMainHand and not macros[entry.item] then
                    macros[entry.item] = hud.BiomeItemMacro(entry.item, raid, openBosses, claimedSlots, hasSims and Fika.SimmedBiomeSlot(entry.item.itemID))
                end
            end
        end
    end
    for index, data in ipairs(rows) do
        local row = rowFrames[index]
        row.type:ClearAllPoints()
        row.type:SetPoint("LEFT", typeX, centerY)
        for column, entry in ipairs(data.entries) do
            buttonCount = buttonCount + 1
            local button = itemButtons[buttonCount] or createItemButton()
            itemButtons[buttonCount] = button
            button.item = entry.item
            button:SetAttribute("macrotext1", macros[entry.item])
            button.texture:SetTexture(C_Item.GetItemIconByID(entry.item.itemID))
            button.count:SetText(entry.count or "")
            button.gain:SetText(entry.gain and string.format("%+.1f", entry.gain) or "")
            button:ClearAllPoints()
            button:SetPoint("LEFT", row, "LEFT", iconX + (column - 1) * (ICON + ICON_GAP), centerY)
            button:Show()
            -- Another item came under the mouse: its tooltip.
            if GameTooltip:GetOwner() == button then showItemTooltip(button) end
        end
    end
    for index = buttonCount + 1, #itemButtons do itemButtons[index]:Hide() end
    window.raidNumber.missing = hasSims and missing or nil
    window.raidNumber.label:SetText(#missing)
    window.raidNumber:SetShown(#missing > 0)
    window.raidLabel:SetShown(#missing > 0)
    window:SetScale(Style.PixelScale() * Style.WindowScale())
    window:SetSize(2 * PAD + iconX + iconColumns * (ICON + ICON_GAP) - ICON_GAP + COLUMN_GAP + NUMBER_WIDTH, HEADER + 16 + #rows * rowHeight + FOOTER)
end

-- Where the player left its top left corner, else in the upper middle, clear of the character and the action bars.
local function placeWindow()
    if window.isDragged then return end
    local position, scale = hud.ReminderSettings().biomeReminderPosition, window:GetScale()
    window:ClearAllPoints()
    if position then
        window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", position.x / scale, position.y / scale)
    else
        window:SetPoint("TOP", UIParent, "TOP", 0, -140 / scale)
    end
end

local function setWindowShown(isShown)
    if isShown == isDriverOn then return end
    isDriverOn = isShown
    if isShown then
        RegisterStateDriver(window, "visibility", "[combat] hide; show")
        window:Show()
    else
        UnregisterStateDriver(window, "visibility")
        window:Hide()
    end
end

function hud.RefreshBiomeReminder()
    -- Combat lockdown: PLAYER_REGEN_ENABLED refreshes.
    if InCombatLockdown() then return end
    if nextCheckTimer then nextCheckTimer:Cancel() end
    nextCheckTimer = nil
    local rows, hasEntries, nextCheck, missing, sims
    -- A player who dies in a boss fight is out of combat while the raid fights on.
    local isAway = UnitIsDeadOrGhost("player") or C_InstanceEncounter.IsEncounterInProgress()
    if raid and not isPutAway and not isAway and hud.ReminderSettings().isBiomeReminderShown then
        openBosses = hud.OpenBiomeBosses(raid, hud.DeadBiomeBosses(raid, hud.ReminderSettings().biomeBossKilledAt or {}))
        -- Set by Fika Planner, which can be off or have no sims for the build.
        sims = Fika.BiomeSimsForRaid and Fika.BiomeSimsForRaid(raid.name)
        if sims then
            rows, hasEntries, nextCheck, missing = hud.BiomeSimRows(raid, openBosses, sims)
        else
            missing = hud.MissingBiomeItems(raid)
            rows, hasEntries, nextCheck = hud.BiomeRows(raid, openBosses, missing)
        end
        -- A potion that runs out is asked for again.
        if nextCheck then nextCheckTimer = C_Timer.NewTimer(nextCheck + 0.5, hud.RequestBiomeReminderRefresh) end
    end
    if not hasEntries then
        if window then setWindowShown(false) end
        return
    end
    if not window then createWindow() end
    layout(rows, missing, sims ~= nil)
    placeWindow()
    setWindowShown(true)
end

-- One refresh for a burst of events. In a fight nothing: its end refreshes.
function hud.RequestBiomeReminderRefresh()
    if isRefreshPending or InCombatLockdown() then return end
    isRefreshPending = true
    C_Timer.After(0.5, function()
        isRefreshPending = false
        hud.RefreshBiomeReminder()
    end)
end

-- Fika Planner calls it after new sims and a change of the blacklist.
Fika.OnBiomeSimsChanged = hud.RequestBiomeReminderRefresh

local events = CreateFrame("Frame")
-- Heard out of combat. A potion's buff goes at a death.
local quietEvents = { "BAG_UPDATE_DELAYED", "UPDATE_INSTANCE_INFO", "INSTANCE_LOCK_START", "INSTANCE_LOCK_WARNING", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }
local raidEvents = { "ENCOUNTER_START", "ENCOUNTER_END", "INSTANCE_LOCK_STOP", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }

local function setQuietEvents(isOn)
    for _, eventName in ipairs(quietEvents) do
        if isOn then events:RegisterEvent(eventName) else events:UnregisterEvent(eventName) end
    end
end

-- Outside a raid, or with the reminder off, only entering the world is heard.
local function updateListening()
    local isOn = raid ~= nil and hud.ReminderSettings().isBiomeReminderShown == true
    -- Switched off or left in a fight: PLAYER_REGEN_ENABLED still has to hide the window.
    if isOn == isListening or (not isOn and InCombatLockdown()) then return end
    isListening = isOn
    for _, eventName in ipairs(raidEvents) do
        if isOn then events:RegisterEvent(eventName) else events:UnregisterEvent(eventName) end
    end
    setQuietEvents(isOn and not InCombatLockdown())
end

-- The page's Show. Switched on in a raid, the window comes at once.
function hud.ApplyBiomeReminder()
    isPutAway = false
    hud.SetReminderSetting("biomeReminderHiddenMap", false)
    -- Switched off it saw no kills: the lock has them.
    if raid then RequestRaidInfo() end
    updateListening()
    hud.RefreshBiomeReminder()
end

local function enterWorld(isReload)
    local _, instanceType, _, _, _, _, _, mapID = GetInstanceInfo()
    raid = instanceType == "raid" and hud.BiomeRaidByMap(mapID) or nil
    if raid then
        if raid ~= lastRaid then
            isPutAway = isReload and hud.ReminderSettings().biomeReminderHiddenMap == raid.mapID
            if not isPutAway then hud.SetReminderSetting("biomeReminderHiddenMap", false) end
        end
        lastRaid = raid
        RequestRaidInfo()
    elseif not UnitIsDeadOrGhost("player") then
        -- Left the raid alive. A ghost that runs back is still in the same visit: Hide holds.
        lastRaid = nil
    end
    -- Outside, at once: the window reads the raid. In a fight its end does it.
    if not raid then hud.RefreshBiomeReminder() end
    updateListening()
    if raid then hud.RequestBiomeReminderRefresh() end
end

local function endEncounter(encounterID, encounterName, success)
    if not raid then return end
    -- The lock has a kill whose values the game hides here.
    RequestRaidInfo()
    if Fika.IsSecret(encounterID, encounterName, success) then return end
    if success == 1 then
        local boss = hud.BiomeBossNamed(raid, encounterName)
        for _, raidBoss in ipairs(raid.bosses) do
            if raidBoss.encounterID == encounterID then boss = raidBoss end
        end
        if boss then
            -- Saved: a /reload or a trip out of the raid must not bring the boss back.
            local killedAt = CopyTable(hud.ReminderSettings().biomeBossKilledAt or {})
            killedAt[boss.encounterID] = time()
            hud.SetReminderSetting("biomeBossKilledAt", killedAt)
            isPutAway = false
            hud.SetReminderSetting("biomeReminderHiddenMap", false)
        end
    end
    -- A wipe too: the window waits while the raid fights.
    hud.RequestBiomeReminderRefresh()
end

events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        local _, isReload = ...
        enterWorld(isReload)
    elseif event == "ENCOUNTER_END" then
        local encounterID, encounterName, _, _, success = ...
        endEncounter(encounterID, encounterName, success)
    elseif event == "PLAYER_REGEN_DISABLED" then
        setQuietEvents(false)
        if nextCheckTimer then nextCheckTimer:Cancel() end
        nextCheckTimer = nil
        -- Before the lockdown: a drag that goes on would leave the window on the mouse.
        if window and window.isDragged then window:GetScript("OnDragStop")(window) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        setQuietEvents(isListening)
        updateListening()
        -- At once: the state driver shows the window now, and it must not offer what was used in the fight.
        hud.RefreshBiomeReminder()
    else
        -- The lock of a raid others started was accepted: from now on it is the character's own.
        if event == "INSTANCE_LOCK_STOP" then RequestRaidInfo() end
        hud.RequestBiomeReminderRefresh()
    end
end)
