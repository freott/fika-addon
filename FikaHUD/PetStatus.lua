-- Pet status: a bar under the pet unit frame for a warlock's or hunter's pet: Following, Staying, the mob it attacks
-- with that mob's health, or amber "Passive, no target" when it stands idle in a fight. Works in combat (the player
-- asked for it): no secure frame, clicks go through. A ticker runs only while the pet has a target.

local _, hud = ...

hud.petStatusIdleDelaySeconds = 1
hud.petStatusTargetSeconds = 0.25
local petClasses = { WARLOCK = true, HUNTER = true }
-- A class whose pet fights beside it.
function hud.HasPetStatus()
    return petClasses[select(2, UnitClass("player"))] or false
end
local WHITE = "Interface\\Buttons\\WHITE8X8"
local HEIGHT = 22
local AMBER = { 0.95, 0.76, 0.31 }
local DIM = { 0.79, 0.80, 0.82 }
local RED = { 0.78, 0.19, 0.16 }
local BLACK = { 0, 0, 0 }
-- The pet bar's own icons; GetPetActionInfo gives a token's icon as the name of one of these globals.
local fallbackIcons = { PET_ACTION_FOLLOW = "PET_FOLLOW_TEXTURE", PET_ACTION_WAIT = "PET_WAIT_TEXTURE",
    PET_ACTION_ATTACK = "PET_ATTACK_TEXTURE", PET_MODE_PASSIVE = "PET_PASSIVE_TEXTURE" }

local bar = CreateFrame("Frame", "ForeverHUDPetStatus", UIParent, "BackdropTemplate")
bar:SetHeight(HEIGHT)
bar:EnableMouse(false)
bar:Hide()
bar:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
bar:SetBackdropBorderColor(0, 0, 0, 1)
local icon = bar:CreateTexture(nil, "ARTWORK")
icon:SetPoint("TOPLEFT", 1, -1)
icon:SetSize(HEIGHT - 2, HEIGHT - 2)
icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
local divider = bar:CreateTexture(nil, "ARTWORK")
divider:SetPoint("TOPLEFT", icon, "TOPRIGHT")
divider:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT")
divider:SetWidth(1)
divider:SetColorTexture(0, 0, 0, 1)
local health = CreateFrame("StatusBar", nil, bar)
health:SetPoint("TOPLEFT", divider, "TOPRIGHT")
health:SetPoint("BOTTOMRIGHT", -1, 1)
health:SetStatusBarTexture(WHITE)
health:SetStatusBarColor(RED[1], RED[2], RED[3])
local percent = health:CreateFontString(nil, "OVERLAY")
percent:SetFont(hud.fontFile, 14, "OUTLINE")
percent:SetPoint("RIGHT", -6, 0)
local label = health:CreateFontString(nil, "OVERLAY")
label:SetFont(hud.fontFile, 14, "OUTLINE")
label:SetPoint("LEFT", 5, 0)
label:SetPoint("RIGHT", percent, "LEFT", -6, 0)
label:SetJustifyH("LEFT")
label:SetWordWrap(false)

local isOn, isInFight, hasAttacked, idleTimer, targetTicker, placedOn = false, false, false, nil, nil, nil
local icons, active = {}, {}


-- A child of EllesmereUI's pet frame, else the game's, as wide as it: it fades and hides with the frame. Out of
-- combat only; EllesmereUI spawns its frame at login, so check() places again when it appears.
local function place()
    local petFrame = _G.EllesmereUIUnitFrames_Pet or _G.PetFrame
    if petFrame == placedOn or not petFrame or InCombatLockdown() then return end
    placedOn = petFrame
    bar:SetParent(petFrame)
    bar:SetFrameLevel(petFrame:GetFrameLevel() + 5)
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", petFrame, "BOTTOMLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", petFrame, "BOTTOMRIGHT", 0, 0)
end

-- The pet bar's tokens: each one's icon and whether it is on. A secret value counts as off.
local function readPetBar()
    wipe(active)
    for index = 1, NUM_PET_ACTION_SLOTS or 10 do
        local name, texture, isToken, isActive = GetPetActionInfo(index)
        if not Fika.IsSecret(name) and not Fika.IsSecret(isToken) and isToken and name then
            if not Fika.IsSecret(texture) then icons[name] = (type(texture) == "string" and _G[texture]) or texture end
            active[name] = not Fika.IsSecret(isActive) and isActive == true
        end
    end
    for name, global in pairs(fallbackIcons) do icons[name] = icons[name] or _G[global] end
end

-- The pet is out and alive. Secret answers count as yes.
local function hasLivingPet()
    local exists = UnitExists("pet")
    if Fika.IsSecret(exists) then return true end
    if not exists then return false end
    local isDead = UnitIsDead("pet")
    return Fika.IsSecret(isDead) or not isDead
end

-- A living target. Secret answers count as a living target, so the bar shows the mob rather than a wrong idle.
local function hasLivingTarget()
    local exists = UnitExists("pettarget")
    if Fika.IsSecret(exists) then return true end
    if not exists then return false end
    local isDead = UnitIsDeadOrGhost("pettarget")
    return Fika.IsSecret(isDead) or not isDead
end

local function stopIdleTimer()
    if idleTimer then idleTimer:Cancel() end
    idleTimer = nil
end

local function stopTargetTicker()
    if targetTicker then targetTicker:Cancel() end
    targetTicker = nil
end

local function showSecretBar(value, maxValue)
    health:SetMinMaxValues(0, maxValue)
    health:SetValue(value)
end

local function showSecretPercent()
    percent:SetFormattedText("%.0f%%", UnitHealthPercent("pettarget", false, CurveConstants.ScaleTo100))
end

-- The mob's health. In combat the values can be secret: the bar and text take them as they are, no math on them.
local function showHealth()
    local value, maxValue = UnitHealth("pettarget"), UnitHealthMax("pettarget")
    if Fika.IsSecret(value) or Fika.IsSecret(maxValue) then
        if not pcall(showSecretBar, value, maxValue) then
            health:SetMinMaxValues(0, 1)
            health:SetValue(0)
        end
        if not pcall(showSecretPercent) then percent:SetText("") end
        return
    end
    value, maxValue = value or 0, maxValue or 0
    health:SetMinMaxValues(0, math.max(maxValue, 1))
    health:SetValue(value)
    percent:SetText(maxValue > 0 and (math.floor(value / maxValue * 100 + 0.5) .. "%") or "")
end

local function showState(iconFile, text, color)
    icon:SetTexture(iconFile)
    label:SetText(text)
    label:SetTextColor(color[1], color[2], color[3])
    percent:SetText("")
    health:SetMinMaxValues(0, 1)
    health:SetValue(0)
end

local function setIdleLook(isIdle)
    local edge = isIdle and AMBER or BLACK
    bar:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
    divider:SetColorTexture(edge[1], edge[2], edge[3], 1)
    if isIdle then bar:SetBackdropColor(0.23, 0.18, 0.08, 1) else bar:SetBackdropColor(0.106, 0.114, 0.125, 1) end
end

local check

-- Idle at the start of a fight: the amber state after a second, so a quick attack macro comes first.
local function showIdleNow()
    idleTimer = nil
    hasAttacked = true
    check()
end

function check()
    place()
    if not isOn or not placedOn or not hasLivingPet() then
        stopIdleTimer()
        stopTargetTicker()
        bar:Hide()
        return
    end
    if hasLivingTarget() then
        stopIdleTimer()
        hasAttacked = true
        setIdleLook(false)
        icon:SetTexture(icons.PET_ACTION_ATTACK or _G.PET_ATTACK_TEXTURE)
        label:SetText(UnitName("pettarget"))
        label:SetTextColor(1, 1, 1)
        showHealth()
        bar:Show()
        if not targetTicker then targetTicker = C_Timer.NewTicker(hud.petStatusTargetSeconds, check) end
        return
    end
    stopTargetTicker()
    readPetBar()
    -- Mounted, the game forces the pet to Passive: not idle.
    local isIdle = isInFight and active.PET_MODE_PASSIVE and not IsMounted()
    if isIdle and hasAttacked then
        stopIdleTimer()
        setIdleLook(true)
        showState(icons.PET_MODE_PASSIVE, "Passive, no target", AMBER)
        bar:Show()
        return
    end
    if isIdle and not idleTimer then idleTimer = C_Timer.NewTimer(hud.petStatusIdleDelaySeconds, showIdleNow) end
    if not isIdle then stopIdleTimer() end
    setIdleLook(false)
    if active.PET_ACTION_WAIT then
        showState(icons.PET_ACTION_WAIT, "Staying", DIM)
    elseif active.PET_ACTION_FOLLOW then
        showState(icons.PET_ACTION_FOLLOW, "Following", DIM)
    else
        bar:Hide()
        return
    end
    bar:Show()
end

local watchedEvents = { "PET_BAR_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }

-- In a fight now. After a reload in combat, lockdown can start a moment after login.
local function readFight()
    isInFight = InCombatLockdown() or UnitAffectingCombat("player") == true
    if not isInFight then hasAttacked = false end
end

-- On for a warlock or hunter with the setting on: then it listens to the pet, its target and its bar.
function hud.ApplyPetStatus()
    isOn = FikaHUDDB ~= nil and FikaHUDDB.isPetStatusOn ~= false and hud.HasPetStatus()
    if isOn then
        bar:RegisterUnitEvent("UNIT_TARGET", "pet")
        bar:RegisterUnitEvent("UNIT_PET", "player")
        -- The pet dies or comes back to life: no pet bar event says so.
        bar:RegisterUnitEvent("UNIT_FLAGS", "pet")
        for _, event in ipairs(watchedEvents) do bar:RegisterEvent(event) end
    else
        bar:UnregisterEvent("UNIT_TARGET")
        bar:UnregisterEvent("UNIT_PET")
        bar:UnregisterEvent("UNIT_FLAGS")
        for _, event in ipairs(watchedEvents) do bar:UnregisterEvent(event) end
    end
    hasAttacked = false
    readFight()
    check()
end

bar:RegisterEvent("PLAYER_LOGIN")
bar:RegisterEvent("PLAYER_ENTERING_WORLD")
bar:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_LOGIN" then
        hud.LoadReminderSettings()
        hud.ApplyPetStatus()
    elseif (event == "UNIT_TARGET" or event == "UNIT_FLAGS") and unit ~= "pet" then
        return
    else
        if event == "PLAYER_REGEN_DISABLED" then
            isInFight, hasAttacked = true, false
        elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
            readFight()
        elseif event == "UNIT_PET" then
            hasAttacked = false
        end
        check()
    end
end)
