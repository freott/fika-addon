-- Fika: the shared home of the other Fika addons. It owns What's new (the release notes in
-- Data/PatchNotes.lua, written by CI at each release), the Fika window (each addon's switch and settings pages) and
-- what the others share: the design system (Style.lua), the weapon buffs (Data/WeaponBuffs.lua) and the helpers here.
-- The others need it to load, and find it as the global Fika.
local _, fika = ...
Fika = fika

-- Our addons, in the order of the window's sidebar and the change log chips. In here they go without "Fika".
fika.addons = {
    { folder = "FikaPlanner", name = "Planner", chip = "neutral" },
    { folder = "FikaHUD", name = "HUD", chip = "vendor" },
    { folder = "FikaQoL", name = "QoL", chip = "disenchant" },
    { folder = "FikaAddonTweaks", name = "Addon Tweaks", chip = "gold" },
    { folder = "FikaMedia", name = "Media", chip = "amber" },
    { folder = "FikaGrinder", name = "Grinder", chip = "red" },
}
-- The chip of each addon a change is in.
fika.chipKinds = { Fika = "green" }
for _, addon in ipairs(fika.addons) do fika.chipKinds[addon.name] = addon.chip end

-- True when the client hides any of these values from addons.
function fika.IsSecret(...)
    if not issecretvalue then return false end
    for index = 1, select("#", ...) do
        if issecretvalue((select(index, ...))) then return true end
    end
    return false
end

-- Icons of the kinds of zone for biome items, where a row has no boss portrait.
fika.biomePlaceIcons = { Forest = "Spell_Nature_NatureTouchGrow", Mountains = "INV_Pick_02", Haunted = "Spell_Shadow_Haunting",
    Caves = "INV_Pick_02", Volcanic = "Spell_Fire_Volcano", Hyjal = "Spell_Nature_ResistNature" }

-- What a class hits with. A class with more than one kind of spec: by its spec name, or for the logged-in character by a talent only that spec has.
local biomeClassKinds = { WARRIOR = "physical", ROGUE = "physical", HUNTER = "physical", MAGE = "spell", WARLOCK = "spell", PRIEST = "spell" }
local biomeSpecKinds = {
    DRUID = { talentID = 17007, specName = "Feral Combat", known = "physical", unknown = "spell" }, -- Leader of the Pack: feral
    SHAMAN = { talentID = 17364, specName = "Enhancement", known = "both", unknown = "spell" }, -- Stormstrike: enhancement
    PALADIN = { talentID = 1310911, specName = "Holy", known = "spell", unknown = "both" }, -- Light's Vigil: holy
}

local function biomeDamageKind(classFile, specName)
    local bySpec = biomeSpecKinds[classFile]
    if not bySpec then return biomeClassKinds[classFile] or "both" end
    local isKnown
    if specName ~= nil then
        isKnown = specName == bySpec.specName
    else
        isKnown = C_SpellBook.IsSpellKnown(bySpec.talentID) or (IsPlayerSpell and IsPlayerSpell(bySpec.talentID))
    end
    return isKnown and bySpec.known or bySpec.unknown
end

local function biomeAmountOf(item)
    local best = 0
    for _, amount in pairs(item.against) do best = math.max(best, amount == true and 0 or amount) end
    return best
end

-- The biome items a character can use, best to get first: potions and flasks, then the lowest quality, then the most bonus.
-- Without arguments: the logged-in character.
function fika.BiomeItemsForCharacter(classFile, faction, specName)
    classFile = classFile or select(2, UnitClass("player"))
    faction = faction or UnitFactionGroup("player")
    local kind = biomeDamageKind(classFile, specName)
    local items, isAdded = {}, {}
    for _, item in ipairs(fika.biomeItems) do
        local isKind = kind == "both" or item.kind == "both" or item.kind == kind
        -- Gharalis' Nightmare is in the data once per kind of damage.
        if isKind and not isAdded[item.itemID] and (not item.classes or item.classes[classFile]) and (not item.faction or item.faction == faction) then
            isAdded[item.itemID] = true
            items[#items + 1] = item
        end
    end
    table.sort(items, function(a, b)
        if (a.slot == nil) ~= (b.slot == nil) then return a.slot == nil end
        if a.quality ~= b.quality then return a.quality < b.quality end
        if biomeAmountOf(a) ~= biomeAmountOf(b) then return biomeAmountOf(a) > biomeAmountOf(b) end
        return a.name < b.name
    end)
    return items
end

-- The game saves data per folder name, and two addons were in other folders before (oldFolder), with other names for their
-- data (oldNames). Returns the data an addon starts with: its own, else a copy of what the old folder's file holds.
-- A copy, because the game writes the old file again at logout: it must keep what it held.
-- With the old folder missing the addon starts empty and tries again at the next login (FikaDB.missingOldFolders). What it
-- saved in between is then kept in FikaDB.savedWithoutOldData.
local triedFolders = {}
function fika.TakeOverOldData(data, oldFolder, oldNames)
    FikaDB = FikaDB or {}
    local missing = FikaDB.missingOldFolders or {}
    if triedFolders[oldFolder] or data and not missing[oldFolder] then return data or {} end
    triedFolders[oldFolder] = true
    C_AddOns.EnableAddOn(oldFolder)
    local isLoaded, reason = C_AddOns.LoadAddOn(oldFolder)
    if not isLoaded then
        print("Fika: your old settings did not load (" .. oldFolder .. ": " .. tostring(reason)
            .. "). They are safe. Install every folder of the Fika zip and restart the game to get them back.")
        missing[oldFolder] = true
        FikaDB.missingOldFolders = missing
        return data or {}
    end
    missing[oldFolder] = nil
    for _, oldName in ipairs(oldNames) do
        if _G[oldName] then
            if data then
                FikaDB.savedWithoutOldData = FikaDB.savedWithoutOldData or {}
                FikaDB.savedWithoutOldData[oldFolder] = data
            end
            return CopyTable(_G[oldName])
        end
    end
    return data or {}
end

-- Puts the game's map pin on a place (x and y from 0 to 100) and tracks it. False when that map takes no pin.
function fika.ShowMapPin(mapID, x, y)
    if not (mapID and C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(mapID)) then return false end
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, x / 100, y / 100))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    return true
end

-- "just now", "3 min ago", "2 h ago", "3 days ago".
function fika.AgoText(seconds)
    if seconds < 60 then return "just now" end
    if seconds < 3600 then return math.floor(seconds / 60) .. " min ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. " h ago" end
    local days = math.floor(seconds / 86400)
    return days .. (days == 1 and " day ago" or " days ago")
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

-- True when the newest release notes are newer than the ones the player saw.
function fika.HasUnreadPatchNotes()
    local newest = fika.patchNotes and fika.patchNotes[1]
    return newest ~= nil and FikaDB ~= nil and fika.IsNewerVersion(newest.version, FikaDB.lastSeenVersion)
end

-- At PLAYER_LOGIN, when every addon's saved data is loaded. What was seen comes over once from Fika Planner, which
-- had What's new before Fika. Without it this is a new install, which has seen everything.
function fika.LoadSettings()
    FikaDB = FikaDB or {}
    if FikaDB.lastSeenVersion == nil then
        local plannerSettings = FikaPlannerDB and FikaPlannerDB.settings
        if plannerSettings and plannerSettings.lastSeenVersion then
            FikaDB.lastSeenVersion = plannerSettings.lastSeenVersion
            if FikaDB.showWhatsNewOnUpdate == nil then FikaDB.showWhatsNewOnUpdate = plannerSettings.showWhatsNewOnUpdate end
        elseif fika.patchNotes and fika.patchNotes[1] then
            FikaDB.lastSeenVersion = fika.patchNotes[1].version
        end
    end
    if FikaDB.showWhatsNewOnUpdate == nil then FikaDB.showWhatsNewOnUpdate = true end
    -- Fika Planner kept the place of the notices before the stack was Fika's.
    local plannerSettings = FikaPlannerDB and FikaPlannerDB.settings
    if FikaDB.noticePosition == nil and plannerSettings then FikaDB.noticePosition = plannerSettings.noticePosition end
    if plannerSettings then plannerSettings.noticePosition = nil end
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
    fika.ShowWhatsNew()
end

local isWhatsNewChecked = false
local events = CreateFrame("Frame")
fika.events = events
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LOGOUT")
-- A popup made while the loading screen is up does not show. Without the event, the check runs 5 s after login.
local hasLoadingScreenEvent = pcall(events.RegisterEvent, events, "LOADING_SCREEN_DISABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        fika.LoadSettings()
        if not hasLoadingScreenEvent then C_Timer.After(5, fika.CheckWhatsNew) end
    elseif event == "PLAYER_LOGOUT" then
        fika.SaveWindowPlace()
        fika.RestorePlaces()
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
        if fika.HasUnreadPatchNotes() then fika.ShowWhatsNew() end
    end
end)

SLASH_FIKA1 = "/fika"
SlashCmdList.FIKA = function() fika.ToggleWindow() end
