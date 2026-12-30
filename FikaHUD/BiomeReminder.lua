-- The Biome items reminder: in a raid, the next boss in Fika's bar with the items in the bags that are better on it. A click
-- drinks or equips one. The area and the dead bosses say which boss, with several possible a click on a face picks it. A
-- slaying potion turns the bar gold. A click on the boss opens the list of every boss that can be pulled now.
-- Out of combat only: the item buttons are secure, and a state driver hides both in a fight.

local _, hud = ...
local Style = Fika.Style

local ICON, ICON_STEP, GAIN_HEIGHT, LIST_WIDTH, HEADER, LIST_FACE = 40, 58, 22, 430, 44, 40
local ROW, ROW_WITH_GAIN = 56, 72
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local GOLD = Style.color.gold

local raid, lastRaid
-- The boss the player picked, until it is dead or an area with other bosses is entered.
local pickedBoss
local lastAreaName = ""
-- A ready check or a pull countdown came: the bar is big until everything is used or the fight starts.
local isPullNear, isPullSoundDue = false, false
-- By encounter id: one sound per boss and visit for its potion.
local potionSoundPlayed = {}
-- The encounter id of the boss the raid fights, until its area is saved.
local pulledEncounterID
local isListOpen, isRefreshPending, isListening = false, false, false
local nextCheckTimer
local bar, list
local barButtons, barItems = {}, {}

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
    function face:Set(boss, place)
        portrait:SetShown(boss ~= nil)
        placeIcon:SetShown(boss == nil and place ~= nil)
        if boss then
            SetPortraitTextureFromCreatureDisplayID(portrait, boss.portraitID)
        elseif place then
            placeIcon:SetTexture("Interface\\Icons\\" .. Fika.biomePlaceIcons[place])
        end
    end
    return face
end

-- Item buttons ----------------------------------------------------------------------------------------------------------------

-- Beside the list, at its left when the right has no room; under the bar, over it in the lower half of the screen.
local function placeTooltip()
    local frame = isListOpen and list or bar
    GameTooltip:ClearAllPoints()
    if isListOpen then
        local isRoomAtRight = (frame:GetRight() or 0) * frame:GetScale() + (GameTooltip:GetWidth() + 8) * GameTooltip:GetScale() <= UIParent:GetWidth()
        if isRoomAtRight then GameTooltip:SetPoint("TOPLEFT", frame, "TOPRIGHT", 8, 0) else GameTooltip:SetPoint("TOPRIGHT", frame, "TOPLEFT", -8, 0) end
    elseif (frame:GetTop() or 0) * frame:GetScale() > UIParent:GetHeight() / 2 then
        GameTooltip:SetPoint("TOP", frame, "BOTTOM", 0, -8)
    else
        GameTooltip:SetPoint("BOTTOM", frame, "TOP", 0, 8)
    end
end

local function showItemTooltip(button)
    GameTooltip:SetOwner(button, "ANCHOR_NONE")
    GameTooltip:SetItemByID(button.item.itemID)
    if not button.isDrink then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(button.item.slot and "Click: equip" or "Click: use", GOLD[1], GOLD[2], GOLD[3])
    end
    GameTooltip:Show()
    placeTooltip()
end

local function paintItemButton(button, isHovered)
    if isHovered then button.icon:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1) else button.icon:SetBackdropBorderColor(1, 1, 1, 0.28) end
    button.glow:SetShown(isHovered)
    button.drinkFill:SetColor(isHovered and "goldHover" or "gold", 1)
end

local function createItemButton(parent)
    local button = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate")
    -- The template acts on the key-down or key-up click, by the ActionButtonUseKeyDown setting. Right does nothing secure.
    button:RegisterForClicks("LeftButtonUp", "LeftButtonDown", "RightButtonUp")
    button:SetAttribute("type1", "macro")
    button.drinkFill = Style.RoundedFill(button, Style.radius.control)
    button.drinkFill:SetShown(false)
    button.label = Style.PillLabel(button, Style.size.body, "ink", true)
    button.label:SetPoint("LEFT", ICON + 12, 0)
    button.icon = CreateFrame("Frame", nil, button, "BackdropTemplate")
    button.icon:SetSize(ICON, ICON)
    button.icon:SetPoint("TOPLEFT")
    button.icon:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    button.icon:SetBackdropColor(0.05, 0.05, 0.05, 1)
    button.texture = button.icon:CreateTexture(nil, "ARTWORK")
    button.texture:SetPoint("TOPLEFT", 1, -1)
    button.texture:SetPoint("BOTTOMRIGHT", -1, 1)
    button.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- Brighter under the mouse.
    button.glow = button.icon:CreateTexture(nil, "ARTWORK", nil, 1)
    button.glow:SetAllPoints(button.texture)
    button.glow:SetColorTexture(1, 1, 1, 0.18)
    button.count = button.icon:CreateFontString(nil, "OVERLAY")
    button.count:SetFont(hud.fontFile, Style.size.caption, "OUTLINE")
    button.count:SetPoint("BOTTOMRIGHT", -3, 3)
    button.gain = Style.Text(button, Style.size.body, "green", true)
    button.gain:SetPoint("TOP", button.icon, "BOTTOM", 0, -2)
    button:SetScript("OnEnter", function(self)
        paintItemButton(self, true)
        showItemTooltip(self)
    end)
    button:SetScript("OnLeave", function(self)
        paintItemButton(self, false)
        GameTooltip:Hide()
    end)
    button:SetScript("PostClick", function(self, mouseButton)
        if mouseButton == "RightButton" and Fika.SearchItemAtAuction then Fika.SearchItemAtAuction(self.item.itemID, self.item.name) end
    end)
    paintItemButton(button, false)
    return button
end

-- isDrink: gold, with the word beside the icon. gain: its text under the icon, only in the list.
local function setItem(button, entry, macro, isDrink, gain)
    button.item, button.isDrink = entry.item, isDrink
    button:SetAttribute("macrotext1", macro)
    button.texture:SetTexture(C_Item.GetItemIconByID(entry.item.itemID))
    button.count:SetText(entry.count or "")
    button.gain:SetText(gain and string.format("%+.1f", gain) or "")
    button.drinkFill:SetShown(isDrink)
    local labelWidth = Style.FitLabel(button.label, isDrink and "Drink" or "")
    button:SetSize(ICON + (isDrink and 12 + labelWidth + 12 or 0), ICON + (gain and GAIN_HEIGHT or 0))
    -- Another item came under the mouse: its tooltip.
    if GameTooltip:GetOwner() == button then showItemTooltip(button) end
end

-- One macro per item for all of its buttons. Weapons that only fit the main hand choose first, so a one-hander beside them
-- goes in the off hand.
local function macrosFor(rows, bosses, sims)
    local macros, claimedSlots = {}, {}
    for _, isMainHand in ipairs({ true, false }) do
        for _, row in ipairs(rows) do
            for _, entry in ipairs(row.entries) do
                if (entry.item.slot == "mainHand") == isMainHand and not macros[entry.item] then
                    macros[entry.item] = hud.BiomeItemMacro(entry.item, raid, bosses, claimedSlots, sims and Fika.SimmedBiomeSlot(entry.item.itemID))
                end
            end
        end
    end
    return macros
end

-- The bar ---------------------------------------------------------------------------------------------------------------------

-- The place the player gave the raid's window before the bar was there, per character: its top left corner in UIParent units.
-- The stack counts in screen pixels.
local function pixelsPerUnit() return Style.baseScale / Style.PixelScale() end

local raidSpot = {
    Read = function()
        local position = raid and hud.ReminderSettings().biomeReminderPosition
        return position and { left = math.floor(position.x * pixelsPerUnit() + 0.5), top = math.floor(position.y * pixelsPerUnit() + 0.5) }
    end,
    Write = function(spot) hud.SetReminderSetting("biomeReminderPosition", { x = spot.left / pixelsPerUnit(), y = spot.top / pixelsPerUnit() }) end,
}

local function pickBoss(boss)
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    pickedBoss, isListOpen = boss, false
    hud.RefreshBiomeReminder()
end

local function setListOpen(isOpen)
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    isListOpen = isOpen
    hud.RefreshBiomeReminder()
end

local function showBossTooltip(button)
    GameTooltip:SetOwner(button, "ANCHOR_NONE")
    GameTooltip:SetText(button.boss.name, 1, 1, 1)
    local dim = Style.color.textDim
    GameTooltip:AddLine(table.concat(button.boss.types, ", "), dim[1], dim[2], dim[3])
    GameTooltip:AddLine(button.isAlone and "Click: all bosses" or "Click: pick", GOLD[1], GOLD[2], GOLD[3])
    Style.ShowTooltip()
    placeTooltip()
end

-- The boss with its name, or one of several faces.
local function bossButton(index)
    local button = barButtons[index]
    if button then return button end
    button = Fika.CreateBarButton(function(self)
        if self.isAlone then setListOpen(true) else pickBoss(self.boss) end
    end)
    button:HookScript("OnEnter", showBossTooltip)
    button:HookScript("OnLeave", function() GameTooltip:Hide() end)
    barButtons[index] = button
    return button
end

-- With several bosses only their faces: which items to use is known once one is picked.
local function layoutBar(bosses, usable, sims)
    if not bar then
        bar = Fika.Bar()
        bar.ownSpot = raidSpot
    end
    local buttons = {}
    for index, boss in ipairs(bosses) do
        local button = bossButton(index)
        button.boss, button.isAlone = boss, #bosses == 1
        SetPortraitTextureFromCreatureDisplayID(button.picture, boss.portraitID)
        button:SetName(button.isAlone and boss.name or nil)
        if GameTooltip:GetOwner() == button then showBossTooltip(button) end
        buttons[index] = button
    end
    local entries = bosses[2] and {} or hud.JoinBiomeRows(hud.BiomeBossRows(raid, bosses[1], usable, sims))
    local macros, hasPotion = macrosFor({ { entries = entries } }, bosses, sims), false
    for index, entry in ipairs(entries) do
        local button = barItems[index] or createItemButton(bar)
        barItems[index] = button
        local isPotion = hud.IsSlayingPotion(entry.item)
        hasPotion = hasPotion or isPotion
        setItem(button, entry, macros[entry.item], isPotion)
        buttons[#buttons + 1] = button
    end
    for index = #bosses + 1, #barButtons do barButtons[index]:Hide() end
    for index = #entries + 1, #barItems do barItems[index]:Hide() end
    bar:SetButtons(buttons)

    -- Right before a pull also with several bosses: a face to pick has something to use.
    local hasUse = entries[1] ~= nil
    for _, boss in ipairs(isPullNear and bosses[2] and bosses or {}) do hasUse = hasUse or hud.BiomeBossRows(raid, boss, usable, sims)[1] ~= nil end
    if not hasUse then isPullNear = false end
    local isAsking = isPullNear and hasUse
    bar:SetCalling(hasPotion or isAsking, isAsking)
    local encounterID = bosses[1].encounterID
    if isAsking and isPullSoundDue or hasPotion and not potionSoundPlayed[encounterID] then PlaySound(SOUNDKIT.MAP_PING or 3175) end
    if hasPotion then potionSoundPlayed[encounterID] = true end
    isPullSoundDue = false
end

-- The list ----------------------------------------------------------------------------------------------------------------------

local function createList()
    list = CreateFrame("Frame", "FikaHUDBiomeList", UIParent)
    list:Hide()
    list:SetFrameStrata("MEDIUM")
    Fika.AddNotice(list, true)
    list.ownSpot = raidSpot
    Style.Notice(list)
    list.title = Style.Text(list, Style.size.body, "title", true)
    list.title:SetPoint("LEFT", list, "TOPLEFT", 16, -HEADER / 2)
    list.title:SetText("Biome items")
    list.minus = Style.GlyphButton(list, "minus", function() setListOpen(false) end)
    Style.RoundedFill(list.minus, Style.radius.control):SetColor("white", 0.10)
    list.minus:SetPoint("RIGHT", list, "TOPRIGHT", -14, -HEADER / 2)
    local line = Style.Hairline(list, 0.10)
    line:SetPoint("TOPLEFT", 0, -HEADER)
    line:SetPoint("TOPRIGHT", 0, -HEADER)
    list.rows = {}
end

local function listRow(index)
    local row = list.rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, list)
    row.current = Style.RoundedFill(row, Style.radius.control)
    Style.AddHighlight(row, 0.05)
    -- Holds the face and the name in the height of one line.
    row.head = CreateFrame("Frame", nil, row)
    row.head:SetPoint("TOPLEFT")
    row.head:SetPoint("TOPRIGHT")
    row.face = hud.CreateBiomeFace(row.head, LIST_FACE, 8)
    row.name = Style.Text(row.head, Style.size.body)
    row.name:SetPoint("LEFT", 8 + LIST_FACE + 12, 0)
    -- Nothing left to use on this boss.
    row.check = Style.Glyph(row, "check", 22, "green")
    row.check:SetPoint("RIGHT", -21, 0)
    row.types, row.items = {}, {}
    row:SetScript("OnClick", function(self) pickBoss(self.boss) end)
    Fika.DragNoticeBy(row, list)
    list.rows[index] = row
    return row
end

-- Every open boss, the one in the bar first: a line per monster type that has something to use, a check with nothing left.
local function layoutList(bosses, open, usable, sims)
    if not list then createList() end
    local currentBoss = not bosses[2] and bosses[1] or nil
    local ordered, linesByBoss, allLines, nameWidth = { currentBoss }, {}, {}, 0
    for _, boss in ipairs(open) do if boss ~= currentBoss then ordered[#ordered + 1] = boss end end
    for index, boss in ipairs(ordered) do
        linesByBoss[boss] = hud.BiomeBossRows(raid, boss, usable, sims)
        for _, line in ipairs(linesByBoss[boss]) do allLines[#allLines + 1] = line end
        listRow(index).name:SetText(boss.name)
        nameWidth = math.max(nameWidth, listRow(index).name:GetStringWidth())
    end
    local macros = macrosFor(allLines, open, sims)
    local lineHeight, typeX = sims and ROW_WITH_GAIN or ROW, 8 + LIST_FACE + 12 + math.ceil(nameWidth) + 16
    local y, width = HEADER + 8, LIST_WIDTH
    for index, boss in ipairs(ordered) do
        local row, lines, itemCount = listRow(index), linesByBoss[boss], 0
        row.boss = boss
        row.head:SetHeight(lineHeight)
        row.face:Set(boss)
        row.current:SetColor("white", boss == currentBoss and 0.08 or 0)
        row.check:SetShown(not lines[1])
        for lineIndex, line in ipairs(lines) do
            local lineY = -(lineIndex - 0.5) * lineHeight
            local typeText = row.types[lineIndex] or Style.Text(row, Style.size.body, "textDim")
            row.types[lineIndex] = typeText
            -- It says what the items are for, needed only where a boss has more than one type.
            typeText:SetText(boss.types[2] and line.type or "")
            typeText:SetPoint("LEFT", row, "TOPLEFT", typeX, lineY)
            typeText:Show()
            for column, entry in ipairs(line.entries) do
                itemCount = itemCount + 1
                local button = row.items[itemCount] or createItemButton(row)
                row.items[itemCount] = button
                setItem(button, entry, macros[entry.item], false, entry.gain)
                button:ClearAllPoints()
                button:SetPoint("RIGHT", row, "TOPRIGHT", -12 - (#line.entries - column) * ICON_STEP, lineY)
                button:Show()
            end
            local nameEnd = boss.types[2] and typeX + math.ceil(typeText:GetStringWidth()) or typeX - 16
            width = math.max(width, 16 + nameEnd + 20 + #line.entries * ICON_STEP)
        end
        for lineIndex = #lines + 1, #row.types do row.types[lineIndex]:Hide() end
        for itemIndex = itemCount + 1, #row.items do row.items[itemIndex]:Hide() end
        local height = math.max(1, #lines) * lineHeight
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 8, -y)
        row:SetPoint("TOPRIGHT", -8, -y)
        row:SetHeight(height)
        row:Show()
        y = y + height
    end
    for index = #ordered + 1, #list.rows do list.rows[index]:Hide() end
    list:SetSize(width, y + 8)
end

-- The refresh ---------------------------------------------------------------------------------------------------------------------

local function setShown(isBarShown, isListShown)
    -- Hidden first: both stand at the front of the stack.
    if bar and not isBarShown then Fika.SetShownOutOfCombat(bar, false) end
    if list and not isListShown then Fika.SetShownOutOfCombat(list, false) end
    if isBarShown then Fika.SetShownOutOfCombat(bar, true) end
    if isListShown then Fika.SetShownOutOfCombat(list, true) end
end

-- "" where the game has no name for it.
local function currentAreaName()
    local areaName = GetSubZoneText()
    return not Fika.IsSecret(areaName) and areaName or ""
end

-- The bosses that may be next: the picked one, else the ones of this area, else all the raid can pull now.
local function nextBosses(open)
    local areaName = currentAreaName()
    local inArea, isAreaKnown = hud.BiomeBossesInArea(open, areaName, FikaHUDDB.biomeBossAreas or {})
    local isLeft = areaName ~= lastAreaName and isAreaKnown and not tContains(inArea, pickedBoss)
    lastAreaName = areaName
    if isLeft or not tContains(open, pickedBoss) then pickedBoss = nil end
    return pickedBoss and { pickedBoss } or inArea
end

function hud.RefreshBiomeReminder()
    -- Combat lockdown: PLAYER_REGEN_ENABLED refreshes.
    if InCombatLockdown() then return end
    if nextCheckTimer then nextCheckTimer:Cancel() end
    nextCheckTimer = nil
    -- A player who dies in a boss fight is out of combat while the raid fights on.
    local isAway = UnitIsDeadOrGhost("player") or C_InstanceEncounter.IsEncounterInProgress()
    local open = {}
    if raid and not isAway and hud.ReminderSettings().isBiomeReminderShown then
        open = hud.OpenBiomeBosses(raid, hud.DeadBiomeBosses(raid, hud.ReminderSettings().biomeBossKilledAt or {}))
    end
    if not open[1] then return setShown(false, false) end
    -- Set by Fika Planner, which can be off or have no sims for the build.
    local sims = Fika.BiomeSimsForRaid and Fika.BiomeSimsForRaid(raid.name)
    local usable, nextCheck = hud.UsableBiomeItems()
    -- A potion that runs out is asked for again.
    if nextCheck then nextCheckTimer = C_Timer.NewTimer(nextCheck + 0.5, hud.RequestBiomeReminderRefresh) end
    local bosses = nextBosses(open)
    layoutBar(bosses, usable, sims)
    if isListOpen then layoutList(bosses, open, usable, sims) end
    setShown(not isListOpen, isListOpen)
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
local quietEvents = { "BAG_UPDATE_DELAYED", "UPDATE_INSTANCE_INFO", "INSTANCE_LOCK_START", "INSTANCE_LOCK_WARNING", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
    "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }
local raidEvents = { "ENCOUNTER_START", "ENCOUNTER_END", "INSTANCE_LOCK_STOP", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "READY_CHECK", "START_PLAYER_COUNTDOWN" }

local function setQuietEvents(isOn)
    for _, eventName in ipairs(quietEvents) do
        if isOn then events:RegisterEvent(eventName) else events:UnregisterEvent(eventName) end
    end
end

-- Outside a raid, or with the reminder off, only entering the world is heard.
local function updateListening()
    local isOn = raid ~= nil and hud.ReminderSettings().isBiomeReminderShown == true
    -- Switched off or left in a fight: PLAYER_REGEN_ENABLED still has to hide the bar.
    if isOn == isListening or (not isOn and InCombatLockdown()) then return end
    isListening = isOn
    for _, eventName in ipairs(raidEvents) do
        if isOn then events:RegisterEvent(eventName) else events:UnregisterEvent(eventName) end
    end
    setQuietEvents(isOn and not InCombatLockdown())
end

-- The page's Show. Switched on in a raid, the bar comes at once.
function hud.ApplyBiomeReminder()
    -- Switched off it saw no kills: the lock has them.
    if raid then RequestRaidInfo() end
    updateListening()
    hud.RefreshBiomeReminder()
end

local function enterWorld()
    local _, instanceType, _, _, _, _, _, mapID = GetInstanceInfo()
    raid = instanceType == "raid" and hud.BiomeRaidByMap(mapID) or nil
    if raid then
        if raid ~= lastRaid then
            potionSoundPlayed, pickedBoss, isListOpen, isPullNear = {}, nil, false, false
        end
        lastRaid = raid
        RequestRaidInfo()
    elseif not UnitIsDeadOrGhost("player") then
        -- Left the raid alive. A ghost that runs back is still in the same visit.
        lastRaid = nil
    end
    -- Outside, at once: the buttons read the raid. In a fight its end does it.
    if not raid then hud.RefreshBiomeReminder() end
    updateListening()
    if raid then hud.RequestBiomeReminderRefresh() end
end

-- For every character: hud.BiomeBossesInArea reads it. A player who is dead or runs back stands somewhere else, so it
-- waits until the player is in the fight.
local function savePulledArea()
    local areaName = currentAreaName()
    if not raid or not pulledEncounterID or areaName == "" then return end
    for _, boss in ipairs(raid.bosses) do
        if boss.encounterID == pulledEncounterID then
            FikaHUDDB.biomeBossAreas = FikaHUDDB.biomeBossAreas or {}
            FikaHUDDB.biomeBossAreas[pulledEncounterID] = areaName
        end
    end
    pulledEncounterID = nil
end

-- The fight is what the bar waited for.
local function startFight()
    isPullNear, isPullSoundDue, isListOpen = false, false, false
end

local function startEncounter(encounterID)
    startFight()
    pulledEncounterID = not Fika.IsSecret(encounterID) and encounterID or nil
    if UnitAffectingCombat("player") then savePulledArea() end
    hud.RequestBiomeReminderRefresh()
end

local function endEncounter(encounterID, encounterName, success)
    pulledEncounterID = nil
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
        end
    end
    -- A wipe too: the bar waits while the raid fights.
    hud.RequestBiomeReminderRefresh()
end

events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        enterWorld()
    elseif event == "ENCOUNTER_START" then
        startEncounter(...)
    elseif event == "ENCOUNTER_END" then
        local encounterID, encounterName, _, _, success = ...
        endEncounter(encounterID, encounterName, success)
    elseif event == "READY_CHECK" or event == "START_PLAYER_COUNTDOWN" then
        -- In a fight it counts after it. The countdown's values can be secret: only that it came is read.
        isPullNear, isPullSoundDue, isListOpen = true, true, false
        hud.RequestBiomeReminderRefresh()
    elseif event == "PLAYER_REGEN_DISABLED" then
        setQuietEvents(false)
        if nextCheckTimer then nextCheckTimer:Cancel() end
        nextCheckTimer = nil
        startFight()
        savePulledArea()
    elseif event == "PLAYER_REGEN_ENABLED" then
        setQuietEvents(isListening)
        updateListening()
        -- At once: the state driver shows the bar now, and it must not offer what was used in the fight.
        hud.RefreshBiomeReminder()
    else
        -- The lock of a raid others started was accepted: from now on it is the character's own.
        if event == "INSTANCE_LOCK_STOP" then RequestRaidInfo() end
        hud.RequestBiomeReminderRefresh()
    end
end)
