-- Fika: the shared home of the other Fika addons. It owns What's new (the release notes in
-- Data/PatchNotes.lua, written by CI at each release), the Fika window (each addon's switch and settings pages) and
-- what the others share: the design system (Style.lua), the weapon buffs (Data/WeaponBuffs.lua) and the helpers here.
-- The others need it to load, and find it as the global Fika.
local _, fika = ...
Fika = fika

-- Our addons, in the order of the window's sidebar and the change log chips.
fika.addons = {
    { folder = "ForeverPlanner", name = "Fika Planner", chip = "neutral" },
    { folder = "ForeverHUD", name = "Fika HUD", chip = "vendor" },
    { folder = "FikaQoL", name = "Fika QoL", chip = "disenchant" },
    { folder = "AddonTweaks", name = "Fika Addon Tweaks", chip = "gold" },
}
-- The chip of each addon a change is in; EUI Tweaks is the old name of Fika HUD.
fika.chipKinds = { Fika = "green", ["EUI Tweaks"] = "vendor", ["Fika Tweaks"] = "gold" }
for _, addon in ipairs(fika.addons) do fika.chipKinds[addon.name] = addon.chip end

-- True when the client hides any of these values from addons.
function fika.IsSecret(...)
    if not issecretvalue then return false end
    for index = 1, select("#", ...) do
        if issecretvalue((select(index, ...))) then return true end
    end
    return false
end

-- True when version a is newer than version b, part by part as numbers ("10" after "9"). A missing b counts as older than anything.
function fika.IsNewerVersion(a, b)
    if not b then return true end
    local partsA, partsB = {}, {}
    for number in a:gmatch("%d+") do partsA[#partsA + 1] = tonumber(number) end
    for number in b:gmatch("%d+") do partsB[#partsB + 1] = tonumber(number) end
    for index = 1, math.max(#partsA, #partsB) do
        local numberA, numberB = partsA[index] or 0, partsB[index] or 0
        if numberA ~= numberB then return numberA > numberB end
    end
    return false
end

-- True when the newest release notes are newer than the ones the player saw: the gold dot on the planner's info button.
function fika.HasUnreadPatchNotes()
    local newest = fika.patchNotes and fika.patchNotes[1]
    return newest ~= nil and FikaDB ~= nil and fika.IsNewerVersion(newest.version, FikaDB.lastSeenVersion)
end

-- Fika Planner's info button listens here to show or hide its dot.
local seenListeners = {}
function fika.OnSeenChanged(listener) seenListeners[#seenListeners + 1] = listener end
function fika.NotifySeenChanged()
    for _, listener in ipairs(seenListeners) do listener() end
end

-- At PLAYER_LOGIN, when every addon's saved data is loaded. What was seen comes over once from Fika Planner, which
-- had What's new before Fika. Without it this is a new install, which has seen everything.
function fika.LoadSettings()
    FikaDB = FikaDB or {}
    if FikaDB.lastSeenVersion == nil then
        local plannerSettings = ForeverPlannerDB and ForeverPlannerDB.settings
        if plannerSettings and plannerSettings.lastSeenVersion then
            FikaDB.lastSeenVersion = plannerSettings.lastSeenVersion
            if FikaDB.showWhatsNewOnUpdate == nil then FikaDB.showWhatsNewOnUpdate = plannerSettings.showWhatsNewOnUpdate end
        elseif fika.patchNotes and fika.patchNotes[1] then
            FikaDB.lastSeenVersion = fika.patchNotes[1].version
        end
    end
    if FikaDB.showWhatsNewOnUpdate == nil then FikaDB.showWhatsNewOnUpdate = true end
    fika.NotifySeenChanged()
end

local isPopupWaiting = false
-- When the first loading screen ends: the popup with the unseen versions, never in combat.
function fika.CheckWhatsNew()
    if not fika.HasUnreadPatchNotes() then return end
    if not FikaDB.showWhatsNewOnUpdate then return end
    if InCombatLockdown() then
        isPopupWaiting = true
        fika.events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    fika.ShowWhatsNew(true)
end

local isWhatsNewChecked = false
local events = CreateFrame("Frame")
fika.events = events
events:RegisterEvent("PLAYER_LOGIN")
-- A popup made while the loading screen is up does not show. Without the event, the check runs 5 s after login.
local hasLoadingScreenEvent = pcall(events.RegisterEvent, events, "LOADING_SCREEN_DISABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        fika.LoadSettings()
        if not hasLoadingScreenEvent then C_Timer.After(5, fika.CheckWhatsNew) end
    elseif event == "LOADING_SCREEN_DISABLED" then
        -- The first loading screen only.
        events:UnregisterEvent("LOADING_SCREEN_DISABLED")
        if isWhatsNewChecked then return end
        isWhatsNewChecked = true
        fika.CheckWhatsNew()
    elseif event == "PLAYER_REGEN_ENABLED" then
        events:UnregisterEvent("PLAYER_REGEN_ENABLED")
        if not isPopupWaiting then return end
        isPopupWaiting = false
        if fika.HasUnreadPatchNotes() then fika.ShowWhatsNew(true) end
    end
end)

SLASH_FIKA1 = "/fika"
SlashCmdList.FIKA = function() fika.ToggleWindow() end
