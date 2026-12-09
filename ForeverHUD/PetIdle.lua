-- "Pet is idle": a warlock or hunter whose pet is on Passive and has no target in a fight. Works in combat (the player
-- asked for it): a plain text from CombatText.lua, no secure frame. In combat it listens only to the pet's
-- target and mode, runs one 1 s timer, and a 0.5 s check only while a Passive pet attacks. Out of combat it listens only for combat to start.

local _, hud = ...

hud.petIdleDelaySeconds = 1
hud.petIdleCheckSeconds = 0.5
hud.petIdleMinSize, hud.petIdleMaxSize, hud.petIdleDefaultSize = hud.combatTextMinSize, hud.combatTextMaxSize, hud.combatTextDefaultSize
local petClasses = { WARLOCK = true, HUNTER = true }

-- 40 px above the reminder bar, which it follows, when it has no place of its own.
local frame = hud.CreateCombatText({ frameName = "ForeverHUDPetIdle", label = "Pet is idle", positionKey = "petIdlePosition",
    sizeKey = "petIdleSize", anchor = function(text) text:SetPoint("BOTTOM", ForeverHUDReminderBar, "TOP", 0, 40) end })
hud.ApplyPetIdleLook, hud.MovePetIdleText = frame.ApplyLook, frame.Move
hud.ResetPetIdlePosition, hud.SetPetIdleSize = frame.ResetPosition, frame.SetTextSize
local isWatching, showTimer = false, nil

-- The pet's Passive button is on (the pet bar's mode tokens).
function hud.IsPetPassive()
    for index = 1, NUM_PET_ACTION_SLOTS or 10 do
        local name, _, isToken, isActive = GetPetActionInfo(index)
        if isToken and name == "PET_MODE_PASSIVE" then return isActive == true end
    end
    return false
end

-- The pet on Passive, and whether it has a living target. A dead target counts as none: the pet keeps a dead mob as
-- its target a while, and no event says when it dies. A secret value counts as busy, so nothing shows.
local function readPet()
    local hasPet = UnitExists("pet") and not UnitIsDead("pet")
    local hasTarget = UnitExists("pettarget") and not UnitIsDead("pettarget")
    if (issecretvalue and (issecretvalue(hasPet) or issecretvalue(hasTarget))) or not hasPet then return false, true end
    return hud.IsPetPassive(), hasTarget
end

function hud.IsPetIdle()
    local isPassive, hasTarget = readPet()
    return isPassive and not hasTarget
end

local hasAttacked, checkTicker = false, nil

local function stopTimer()
    if showTimer then showTimer:Cancel() end
    showTimer = nil
end

local function stopTicker()
    if checkTicker then checkTicker:Cancel() end
    checkTicker = nil
end

local function showIfStillIdle()
    showTimer = nil
    if isWatching and hud.IsPetIdle() then frame:Show() end
end

-- Idle at the start of a fight: the text after a second, so a quick attack macro comes first. Idle after the pet has
-- attacked (its target died or got lost): the text at once. While a Passive pet attacks, a check every half second
-- finds its target dead; that ticker is the only repeating work, and stops as soon as the pet is idle or the fight ends.
local function check()
    if not isWatching then return end
    local isPassive, hasTarget = readPet()
    if isPassive and not hasTarget then
        stopTicker()
        if frame:IsShown() or showTimer then return end
        if hasAttacked then
            frame:Show()
        else
            showTimer = C_Timer.NewTimer(hud.petIdleDelaySeconds, showIfStillIdle)
        end
        return
    end
    stopTimer()
    frame:Hide()
    if isPassive and hasTarget then
        hasAttacked = true
        if not checkTicker then checkTicker = C_Timer.NewTicker(hud.petIdleCheckSeconds, check) end
    else
        stopTicker()
    end
end

frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_LOGIN" then
        -- The reminder bar places itself at login too; the text follows it when it has no place of its own.
        hud.LoadReminderSettings()
        hud.ApplyPetIdleLook()
    elseif event == "PLAYER_REGEN_DISABLED" then
        frame.StopMoving()
        local isOn = ForeverHUDDB and ForeverHUDDB.isPetIdleOn ~= false
        if not isOn or not petClasses[select(2, UnitClass("player"))] or not UnitExists("pet") then return end
        isWatching, hasAttacked = true, false
        frame:RegisterUnitEvent("UNIT_TARGET", "pet")
        frame:RegisterUnitEvent("UNIT_PET", "player")
        frame:RegisterEvent("PET_BAR_UPDATE")
        check()
    elseif event == "PLAYER_REGEN_ENABLED" then
        isWatching = false
        frame:UnregisterEvent("UNIT_TARGET")
        frame:UnregisterEvent("UNIT_PET")
        frame:UnregisterEvent("PET_BAR_UPDATE")
        stopTimer()
        stopTicker()
        frame:Hide()
    elseif event == "UNIT_TARGET" and unit ~= "pet" then
        return
    else
        check()
    end
end)
