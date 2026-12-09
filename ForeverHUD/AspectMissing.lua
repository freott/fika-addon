-- "Aspect missing": a hunter in a fight with no aspect on. Works in combat (the player asked for it): a plain text from
-- CombatText.lua, no secure frame, so no click. Out of combat the buff reminder's aspect icon casts one.
-- The client locks aura reads in combat in a dungeon (a read errors or finds nothing while Hawk is on), so auras are
-- read only out of combat: UNIT_AURA through one 0.2 s timer. In combat it reads no aura: the text shows at combat
-- start only when the last read said no aspect, and an aspect cast (UNIT_SPELLCAST_SUCCEEDED) hides it.

local _, hud = ...

hud.aspectMissingCheckSeconds = 0.2
local aspectSlot
for _, slot in ipairs(hud.reminderData.slots) do
    if slot.key == "aspect" then aspectSlot = slot end
end

-- 40 px above the Pet is idle text, which it follows, when it has no place of its own.
local frame = hud.CreateCombatText({ frameName = "ForeverHUDAspectMissing", label = "Aspect missing",
    positionKey = "aspectMissingPosition", sizeKey = "aspectMissingSize",
    anchor = function(text) text:SetPoint("BOTTOM", ForeverHUDPetIdle, "TOP", 0, 40) end })
hud.ApplyAspectMissingLook, hud.MoveAspectMissingText = frame.ApplyLook, frame.Move
hud.ResetAspectMissingPosition, hud.SetAspectMissingSize = frame.ResetPosition, frame.SetTextSize
-- hasAspect: true, false, or nil when not known (no read yet, a secret value, or a read still waiting).
local hasAspect, readTimer = nil, nil

local function isOn()
    return ForeverHUDDB and ForeverHUDDB.isAspectMissingOn ~= false and select(2, UnitClass("player")) == "HUNTER"
end

local function knowsAnAspect()
    for _, spellID in ipairs(aspectSlot.castSpellIDs) do
        if C_SpellBook.IsSpellKnown(spellID) or (IsPlayerSpell and IsPlayerSpell(spellID)) then return true end
    end
    return false
end

-- Every aspect by name, so every rank counts; Cheetah, Pack and Wild too.
local aspectNames
local function isAspectName(name)
    if not aspectNames then
        aspectNames = {}
        for _, list in ipairs({ aspectSlot.castSpellIDs, aspectSlot.alsoCountSpellIDs }) do
            for _, spellID in ipairs(list) do
                local spellName = C_Spell.GetSpellName(spellID)
                if spellName then aspectNames[spellName] = true end
            end
        end
    end
    return aspectNames[name] == true
end

-- Out of combat only. true or false, nil when a value is secret.
function hud.HasAspect()
    for _, list in ipairs({ aspectSlot.castSpellIDs, aspectSlot.alsoCountSpellIDs }) do
        for _, spellID in ipairs(list) do
            local name = C_Spell.GetSpellName(spellID)
            local aura = name and C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL")
            if issecretvalue and issecretvalue(aura) then return nil end
            if aura then return true end
        end
    end
    return false
end

local function read()
    readTimer = nil
    if InCombatLockdown() then return end
    hasAspect = hud.HasAspect()
end

local function stopTimer()
    if readTimer then readTimer:Cancel() end
    readTimer = nil
end

-- Out of combat: auras for a hunter with the setting on, nothing for anyone else.
local function listenOutOfCombat()
    frame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    if not isOn() then
        frame:UnregisterEvent("UNIT_AURA")
        hasAspect = nil
        return
    end
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    stopTimer()
    readTimer = C_Timer.NewTimer(hud.aspectMissingCheckSeconds, read)
end

-- The switch: out of combat it listens or stops at once; in combat at combat end.
function hud.SetAspectMissingOn(isChecked)
    ForeverHUDDB.isAspectMissingOn = isChecked
    if not InCombatLockdown() then listenOutOfCombat() end
end

frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event, unit, _, spellID)
    if event == "PLAYER_LOGIN" then
        hud.LoadReminderSettings()
        hud.ApplyAspectMissingLook()
        listenOutOfCombat()
    elseif event == "PLAYER_REGEN_DISABLED" then
        frame.StopMoving()
        frame:UnregisterEvent("UNIT_AURA")
        -- A read still waiting: not known, so no text.
        if readTimer then hasAspect = nil end
        stopTimer()
        if not isOn() or not knowsAnAspect() then return end
        frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        if hasAspect == false and not IsMounted() then frame:Show() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        frame:Hide()
        listenOutOfCombat()
    elseif event == "UNIT_AURA" then
        if unit == "player" and not readTimer and not InCombatLockdown() then readTimer = C_Timer.NewTimer(hud.aspectMissingCheckSeconds, read) end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and unit == "player" then
        -- A secret spell id may be an aspect: hide rather than nag.
        if (issecretvalue and issecretvalue(spellID)) or isAspectName(C_Spell.GetSpellName(spellID)) then
            hasAspect = true
            frame:Hide()
        end
    end
end)
