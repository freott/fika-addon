-- The long buffs of the page Group buffs (Fortitude, Mark of the Wild, the Blessings), out of combat: an icon for each picked
-- one that is missing or runs low, in the place of the combat reminders and the look of Your buffs. Others cast them, so a left click does
-- nothing; a right click hides one. CombatReminder.lua hands over the roster and the place, and says when a fight starts
-- and ends: one owner, so the order in which two frames get an event never matters.

local _, hud = ...

local AMBER, GOLD, DIM = Fika.Style.color.amber, Fika.Style.color.gold, { 0.65, 0.65, 0.65 }
hud.outOfCombatGroupBuffRefreshSeconds = 0.5
local cells = {}
local roster, place, refreshTimer, nextCheckTimer, countdownTicker

local row = CreateFrame("Frame", "FikaHUDGroupBuffsOutOfCombat", UIParent)
row:SetSize(1, 1)
row:SetFrameStrata("MEDIUM")
row:Hide()

local function snoozeKey(buff) return "groupBuff:" .. buff.key end

-- Every buff on you by spell id: { secondsLeft, duration }. nil where the game keeps auras secret: it must never read as missing.
local function readAuras()
    local auras, now = {}, GetTime()
    for index = 1, 40 do
        local isRead, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", index, "HELPFUL")
        if not isRead then return nil end
        if not aura then break end
        if Fika.IsSecret(aura.spellId) or Fika.IsSecret(aura.expirationTime) or Fika.IsSecret(aura.duration) then return nil end
        auras[aura.spellId] = { secondsLeft = aura.expirationTime == 0 and math.huge or aura.expirationTime - now, duration = aura.duration }
    end
    return auras
end

-- The icons to show, { buff, secondsLeft (nil: missing) }, and the seconds until that can change without an event.
-- A paladin gives you one Blessing: with one paladin and one picked Blessing up, the other picks are not asked for.
function hud.OutOfCombatGroupBuffIcons(settings, groupRoster, currentPlace, auras, clockTime)
    local icons, nextCheck, blessingsLeft = {}, nil, {}
    local function consider(seconds)
        if seconds > 0 and seconds ~= math.huge and (not nextCheck or seconds < nextCheck) then nextCheck = seconds end
    end
    local buffs, auraOf = hud.CountingGroupBuffs(settings, groupRoster, currentPlace, true), {}
    for _, buff in ipairs(buffs) do
        for _, spellID in ipairs(buff.auraSpellIDs) do
            local aura = auras[spellID]
            if aura and (not auraOf[buff] or aura.secondsLeft > auraOf[buff].secondsLeft) then auraOf[buff] = aura end
        end
        if buff.isOnePerGiver then
            blessingsLeft[buff.class] = (blessingsLeft[buff.class] or groupRoster.classCounts[buff.class]) - (auraOf[buff] and 1 or 0)
        end
    end
    for _, buff in ipairs(buffs) do
        local aura = auraOf[buff]
        local isAskedFor
        if aura then
            local warningSeconds = hud.WarningSecondsFor(settings.combatReminderWarningSeconds[currentPlace], aura.duration)
            isAskedFor = warningSeconds > 0 and aura.secondsLeft <= warningSeconds
            consider(isAskedFor and aura.secondsLeft or aura.secondsLeft - warningSeconds)
        else
            isAskedFor = not buff.isOnePerGiver or blessingsLeft[buff.class] > 0
            if isAskedFor and buff.isOnePerGiver then blessingsLeft[buff.class] = blessingsLeft[buff.class] - 1 end
        end
        local snoozedSeconds = (settings.reminderSnoozes[snoozeKey(buff)] or 0) - clockTime
        if isAskedFor and snoozedSeconds > 0 then
            consider(snoozedSeconds)
        elseif isAskedFor then
            icons[#icons + 1] = { buff = buff, secondsLeft = aura and aura.secondsLeft or nil }
        end
    end
    return icons, nextCheck
end

local function showTooltip(button)
    local cell = button.cell
    GameTooltip:SetOwner(button, "ANCHOR_TOPRIGHT")
    GameTooltip:SetSpellByID(cell.buff.iconSpellID)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(hud.CombatReminderRuleText(cell.buff), DIM[1], DIM[2], DIM[3], true)
    if cell.expiresAt then GameTooltip:AddLine(hud.ReminderTimeText(cell.expiresAt - GetTime()) .. " left", AMBER[1], AMBER[2], AMBER[3]) end
    GameTooltip:AddLine("Right-click: hide " .. hud.SnoozeTimeText(), GOLD[1], GOLD[2], GOLD[3])
    GameTooltip:Show()
end

local refresh

local function buildCell(buff)
    local cell = CreateFrame("Frame", nil, row)
    cell.buff = buff
    hud.CreateGroupBuffLook(cell, cell, buff)
    cell.timeLeft = cell:CreateFontString(nil, "OVERLAY")
    cell.timeLeft:SetFont(hud.fontFile, 14, "OUTLINE")
    cell.timeLeft:SetTextColor(AMBER[1], AMBER[2], AMBER[3])
    cell.timeLeft:SetPoint("BOTTOM", cell.edge, "TOP", 0, 4)
    local button = CreateFrame("Button", nil, cell)
    button.cell, cell.button = cell, button
    button:SetAllPoints(cell.edge)
    button:RegisterForClicks("RightButtonUp")
    button:SetScript("OnEnter", showTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnClick", function()
        GameTooltip:Hide()
        hud.SnoozeReminderSlot(snoozeKey(buff), time())
        refresh()
    end)
    return cell
end

local function updateCountdowns()
    for _, cell in pairs(cells) do
        if cell:IsShown() and cell.expiresAt then cell.timeLeft:SetText(hud.ReminderTimeText(cell.expiresAt - GetTime())) end
    end
end

local function stopTimers()
    if refreshTimer then refreshTimer:Cancel() end
    if nextCheckTimer then nextCheckTimer:Cancel() end
    if countdownTicker then countdownTicker:Cancel() end
    refreshTimer, nextCheckTimer, countdownTicker = nil, nil, nil
end

-- Out of combat only.
function refresh()
    stopTimers()
    if InCombatLockdown() or not roster then return end
    local settings = hud.ReminderSettings()
    local icons, nextCheck = {}, nil
    -- Nobody can buff the dead.
    if not UnitIsDeadOrGhost("player") then
        local auras = readAuras()
        -- Secret: nobody can say what is missing. ADDON_RESTRICTION_STATE_CHANGED comes when that ends.
        if not auras then return row:Hide() end
        icons, nextCheck = hud.OutOfCombatGroupBuffIcons(settings, roster, place, auras, time())
    end
    local isShown, isAnyRunningLow = {}, false
    local size = settings.combatReminderSize or hud.combatReminderDefaultSize
    row:SetSize(hud.GroupBuffRowWidth(#icons, size), size)
    -- On the edge that stands still, else centered on the row of a fight.
    local point = "TOP" .. ((settings.combatReminderPosition or {}).side or "")
    row:ClearAllPoints()
    row:SetPoint(point, ForeverHUDCombatReminders, point)
    for index, icon in ipairs(icons) do
        local cell = cells[icon.buff.key] or buildCell(icon.buff)
        cells[icon.buff.key], isShown[icon.buff.key] = cell, true
        hud.SizeGroupBuffLook(cell, size)
        hud.SetGroupBuffAmber(cell, icon.secondsLeft ~= nil)
        cell.expiresAt = icon.secondsLeft and GetTime() + icon.secondsLeft or nil
        cell.timeLeft:SetShown(icon.secondsLeft ~= nil)
        isAnyRunningLow = isAnyRunningLow or icon.secondsLeft ~= nil
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", row, "TOPLEFT", hud.GroupBuffLeft(index, size), 0)
        cell:Show()
    end
    for key, cell in pairs(cells) do
        if not isShown[key] then cell:Hide() end
    end
    row:SetShown(#icons > 0)
    if isAnyRunningLow then
        updateCountdowns()
        countdownTicker = C_Timer.NewTicker(1, updateCountdowns)
    end
    if nextCheck then nextCheckTimer = C_Timer.NewTimer(nextCheck + 0.5, refresh) end
end

local events = { "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "ADDON_RESTRICTION_STATE_CHANGED" }

-- A fight starts, or nothing is asked for here.
function hud.PauseOutOfCombatGroupBuffs()
    stopTimers()
    row:UnregisterEvent("UNIT_AURA")
    for _, eventName in ipairs(events) do row:UnregisterEvent(eventName) end
    row:Hide()
end

-- The fight is over: the same group and place as before it.
function hud.ResumeOutOfCombatGroupBuffs()
    if not roster then return end
    row:RegisterUnitEvent("UNIT_AURA", "player")
    for _, eventName in ipairs(events) do row:RegisterEvent(eventName) end
    refresh()
end

-- Out of combat, from the layout of the combat reminders: after a change of a setting, the group or the place. groupRoster nil:
-- hidden (while that row is moved).
function hud.ShowOutOfCombatGroupBuffs(groupRoster, currentPlace)
    roster, place = groupRoster, currentPlace
    -- With no pick that counts here no aura is read.
    if not roster or #hud.CountingGroupBuffs(hud.ReminderSettings(), roster, place, true) == 0 then
        roster = nil
        return hud.PauseOutOfCombatGroupBuffs()
    end
    hud.ResumeOutOfCombatGroupBuffs()
end

-- One refresh for a burst.
row:SetScript("OnEvent", function()
    if refreshTimer or InCombatLockdown() then return end
    refreshTimer = C_Timer.NewTimer(hud.outOfCombatGroupBuffRefreshSeconds, refresh)
end)
