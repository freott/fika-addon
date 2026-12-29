-- Your buffs for others: who in your party or raid misses a buff of yours that a click can cast on them. Out of combat only.
-- One icon per buff, for one member at a time; the bar (ReminderBar.lua) shows it with the member's name.
-- Only members in range of the spell are read: once, and again after a UNIT_AURA of theirs. Range has no event, so one timer
-- looks again: every second while somebody is out of range or misses a buff, else every 5, so who walks away is forgotten.

local _, hud = ...
local data = hud.reminderData

hud.memberRefreshSeconds, hud.memberRangeSeconds, hud.memberIdleSeconds, hud.memberTooltipNames = 0.5, 1, 5, 5

-- members, by unit, only those in range: { guid, name, classFile, buffs = { [slot key] = readBuff's answer } }.
local members, isGroupUnit = {}, {}
-- shownGuids: who the slot's icon names now. clickOrder: when a member's icon was clicked, so one a click did not reach (behind a
-- wall) goes to the end of the line.
local shownGuids, lastBlessings, clickOrder, clickCount = {}, {}, {}, 0
local watcher = CreateFrame("Frame")
local isWatching, burstTimer, checkTimer = false, nil, nil

local function isTrue(value) return not Fika.IsSecret(value) and value == true end

local function memberSlots()
    local slots, classFile = {}, select(2, UnitClass("player"))
    for _, slot in ipairs(data.slots) do
        if slot.isForMembers and (slot.classFile or data.classBuffCasters[slot.key]) == classFile then slots[#slots + 1] = slot end
    end
    return slots
end

-- For the settings page: this class has a buff to give to others.
function hud.HasMemberBuff() return #memberSlots() > 0 end

-- The spells of a slot that a click can cast.
local function castSpellIDs(slot)
    return slot.castSpellIDs or { data.classBuffSpellIDs[slot.key][1] }
end

-- What fills the slot: { spellID, castID }; castID is nil for what is never cast (Blessing of Protection).
local function countedSpells(slot)
    local counted = {}
    for _, castID in ipairs(castSpellIDs(slot)) do
        counted[#counted + 1] = { spellID = castID, castID = castID }
        local greaterID = (slot.greaterSpellIDs or {})[castID]
        if greaterID then counted[#counted + 1] = { spellID = greaterID, castID = castID } end
    end
    for _, spellID in ipairs(slot.alsoCountSpellIDs or {}) do counted[#counted + 1] = { spellID = spellID } end
    if not slot.castSpellIDs then counted[#counted + 1] = { spellID = data.classBuffSpellIDs[slot.key][2] } end
    return counted
end

-- { expiresAt, duration, isShort, fromOthers = { [castID] = true } }; expiresAt is nil while the buff is missing. A paladin's own
-- Blessing counts (isCastByYou), another paladin's does not. isShort: never renewed early (Blessing of Protection).
local function readBuff(unit, guid, slot)
    local buff = { fromOthers = {} }
    for _, counted in ipairs(countedSpells(slot)) do
        local name = C_Spell.GetSpellName(counted.spellID)
        local aura = name and C_UnitAuras.GetAuraDataBySpellName(unit, name, slot.isCastByYou and "HELPFUL|PLAYER" or "HELPFUL")
        if aura then
            buff.expiresAt = aura.expirationTime == 0 and math.huge or aura.expirationTime
            buff.duration, buff.isShort = aura.duration, counted.castID == nil and slot.isCastByYou
            if slot.isCastByYou and counted.castID then lastBlessings[guid] = counted.castID end
        elseif name and slot.isCastByYou and counted.castID and C_UnitAuras.GetAuraDataBySpellName(unit, name, "HELPFUL") then
            buff.fromOthers[counted.castID] = true
        end
    end
    return buff
end

-- nil where the game keeps buffs secret: a read by name then finds nothing, which must not read as missing.
local function readMember(unit)
    if C_Secrets.ShouldAurasBeSecret() then return nil end
    local guid, name, classFile = UnitGUID(unit), UnitName(unit), select(2, UnitClass(unit))
    if Fika.IsSecret(guid, name, classFile) or not guid or not name or not classFile then return nil end
    local member = { guid = guid, name = name, classFile = classFile, buffs = {} }
    for _, slot in ipairs(memberSlots()) do member.buffs[slot.key] = readBuff(unit, guid, slot) end
    return member
end

-- The spells a click could cast on the member, the best first: the Blessing you gave last, then those for the class; not one
-- that another paladin has on them.
local function spellsFor(slot, member)
    local wanted = slot.isCastByYou and data.blessingsByClass[member.classFile] or castSpellIDs(slot)
    local spellIDs = {}
    local function add(castID)
        if castID and not member.buffs[slot.key].fromOthers[castID] and not tContains(spellIDs, castID) and hud.TopRankSpellID(castID) then
            spellIDs[#spellIDs + 1] = castID
        end
    end
    add(slot.isCastByYou and lastBlessings[member.guid])
    for _, castID in ipairs(wanted) do add(castID) end
    return spellIDs
end

function hud.MemberSnoozeKey(icon) return "member:" .. icon.slot.key .. ":" .. icon.guid end

-- The member units of your group, you not among them.
local function groupUnits()
    local units = {}
    if IsInRaid() then
        for index = 1, GetNumGroupMembers() do
            if not UnitIsUnit("raid" .. index, "player") then units[#units + 1] = "raid" .. index end
        end
    else
        for index = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. index end
    end
    return units
end

-- Every spell of memberSlots reaches 30 yards, so the first one known measures for all.
local function rangeSpellID()
    for _, slot in ipairs(memberSlots()) do
        for _, castID in ipairs(castSpellIDs(slot)) do
            local spellID = hud.TopRankSpellID(castID)
            if spellID then return spellID end
        end
    end
end

-- Reads who came into range and forgets who left it. Returns the units in range, and whether to look again soon.
local function readMembersInRange()
    local spellID, units, isAnyAway = rangeSpellID(), {}, false
    wipe(isGroupUnit)
    for _, unit in ipairs(spellID and groupUnits() or {}) do
        isGroupUnit[unit] = true
        local isInRange = isTrue(C_Spell.IsSpellInRange(spellID, unit)) and not UnitIsDeadOrGhost(unit)
        members[unit] = isInRange and (members[unit] or readMember(unit)) or nil
        if members[unit] then units[#units + 1] = unit else isAnyAway = isAnyAway or UnitIsConnected(unit) end
    end
    return units, isAnyAway
end

local function needsFirst(a, b)
    local isLowA, isLowB = a.expiresAt ~= nil, b.expiresAt ~= nil
    local clickedA, clickedB = clickOrder[hud.MemberSnoozeKey(a)] or 0, clickOrder[hud.MemberSnoozeKey(b)] or 0
    if clickedA ~= clickedB then return clickedA < clickedB end
    if isLowA ~= isLowB then return isLowB end
    return a.groupIndex < b.groupIndex
end

-- One icon per slot, for the first member of its line; otherNames: the rest of the line, all in range. Second return: the
-- seconds until something can change without an event.
function hud.MemberIcons(settings, clockTime)
    local icons, nextCheck = {}, nil
    if not isWatching then return icons end
    local function consider(seconds) if not nextCheck or seconds < nextCheck then nextCheck = seconds end end
    -- A cast ends the ride, and a flight allows none.
    if IsMounted() or UnitOnTaxi("player") then
        wipe(members)
        return icons, hud.memberRangeSeconds
    end
    consider(hud.memberIdleSeconds)
    local placeSeconds, now = settings.reminderWarningSeconds[hud.CurrentPlace()] or 0, GetTime()
    local units, isAnyAway = readMembersInRange()
    if isAnyAway then consider(hud.memberRangeSeconds) end
    for _, slot in ipairs(memberSlots()) do
        local line = {}
        for groupIndex, unit in ipairs(hud.IsReminderSlotChosen(settings, slot) and units or {}) do
            local member = members[unit]
            local buff = member.buffs[slot.key]
            local secondsLeft = buff.expiresAt and buff.expiresAt - now or 0
            local warningSeconds = buff.isShort and 0 or hud.WarningSecondsFor(placeSeconds, buff.duration)
            if slot.isForMana and data.classesWithoutMana[member.classFile] then
                -- Intellect and Spirit give them nothing.
            elseif secondsLeft > warningSeconds then
                clickOrder[hud.MemberSnoozeKey({ slot = slot, guid = member.guid })] = nil
                if secondsLeft ~= math.huge then consider(secondsLeft - warningSeconds + 0.5) end
            else
                local spellIDs = spellsFor(slot, member)
                local icon = { slot = slot, spellID = table.remove(spellIDs, 1), alternativeIDs = spellIDs, isClassBuff = true, unit = unit,
                    guid = member.guid, memberName = member.name, classFile = member.classFile, groupIndex = groupIndex,
                    fromOthers = buff.fromOthers, expiresAt = secondsLeft > 0 and buff.expiresAt or nil }
                if icon.spellID and (settings.reminderSnoozes[hud.MemberSnoozeKey(icon)] or 0) <= clockTime then
                    consider(hud.memberRangeSeconds)
                    line[#line + 1] = icon
                end
            end
        end
        table.sort(line, needsFirst)
        -- The member on the icon stays until buffed, clicked or gone, so nobody else slips under a click.
        local shown = line[1]
        for _, icon in ipairs(line) do
            if icon.guid == shownGuids[slot.key] then shown = icon end
        end
        shownGuids[slot.key] = shown and shown.guid
        if shown then
            shown.otherNames = {}
            for _, icon in ipairs(line) do
                if icon ~= shown then shown.otherNames[#shown.otherNames + 1] = icon.memberName end
            end
            icons[#icons + 1] = shown
        end
    end
    return icons, nextCheck
end

-- After a click on a member's icon.
function hud.NoteMemberClick(icon)
    clickCount = clickCount + 1
    clickOrder[hud.MemberSnoozeKey(icon)] = clickCount
    shownGuids[icon.slot.key] = nil
end

local function cancelTimers()
    if burstTimer then burstTimer:Cancel() end
    if checkTimer then checkTimer:Cancel() end
    burstTimer, checkTimer = nil, nil
end

-- The bar asks for the next look itself after each draw.
function hud.ScheduleMemberCheck(seconds)
    if checkTimer then checkTimer:Cancel() end
    checkTimer = seconds and C_Timer.NewTimer(seconds, function()
        checkTimer = nil
        hud.RefreshMemberIcons()
    end) or nil
end

-- Out of combat. On in a group where Your buffs shows, for a class with a buff to give.
function hud.WatchMembers(isOn)
    isOn = isOn and IsInGroup() and hud.HasMemberBuff() or false
    if isOn == isWatching then return end
    isWatching = isOn
    wipe(members)
    if isOn then
        watcher:RegisterEvent("UNIT_AURA")
        watcher:RegisterEvent("GROUP_ROSTER_UPDATE")
        watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    else
        watcher:UnregisterAllEvents()
        cancelTimers()
    end
end

watcher:SetScript("OnEvent", function(_, event, unit)
    if event ~= "UNIT_AURA" then
        wipe(members)
    else
        -- Nameplates, targets and pets fire it too.
        if Fika.IsSecret(unit) or not isGroupUnit[unit] then return end
        members[unit] = nil
    end
    if burstTimer then return end
    burstTimer = C_Timer.NewTimer(hud.memberRefreshSeconds, function()
        burstTimer = nil
        hud.RefreshMemberIcons()
    end)
end)
