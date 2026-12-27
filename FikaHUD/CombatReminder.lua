-- Combat reminders: in a fight, an icon for each picked buff that is missing (totems, shouts, auras and blessings on
-- you, debuffs on the boss, and a shaman's own totems). These auras are secret in a fight, so no addon read works. The
-- game's aura container still shows an aura by spell id: each picked aura gets one with an aura group of at most one
-- button that draws nothing. The game makes the container 1 px wide while the aura is absent and a cell plus 1 px wide
-- while it is up. The missing icon sits in a clipping frame from the container's right edge to the cell's right edge:
-- the whole cell while absent, zero wide while up (EverAuras shows "missing" the same way). We never learn which aura
-- is up. A shaman's own totems put no aura on the player (Searing, Magma): their cells follow the totem slot instead,
-- the slot's duration through SetAlphaFromBoolean, which takes a secret value.
-- Our code runs out of combat (roster, layout, containers) and at combat start and end. In a fight only the delay
-- timer, the boss encounter events for debuffs and PLAYER_TOTEM_UPDATE for own totems. The containers listen only while
-- the row shows (in a fight).

local _, hud = ...

hud.combatReminderDefaultDelaySeconds, hud.combatReminderMaxDelaySeconds = 10, 30
hud.combatReminderRosterSeconds = 0.5
hud.combatReminderMinSize, hud.combatReminderMaxSize, hud.combatReminderDefaultSize = 24, 64, 44
-- Where it shows, in the order of the Show in chips. The default for a new save: in a party and a raid.
hud.combatReminderPlaces = { { key = "solo", label = "Solo" }, { key = "party", label = "Party" }, { key = "raid", label = "Raid" },
    { key = "battleground", label = "Battlegrounds" } }

-- unit: "player" (a buff on you) or "boss" (a debuff on boss1, only in a boss encounter). class: who gives it; reach:
-- "raid" counts while one is anywhere in your group or raid, "party" only in your own party (in a raid your subgroup).
-- totemSlot: your own totem of that element (the global holds the slot), no aura; it counts only on a player of class. Aura spell ids, every rank:
-- the spell's linked aura in the game files (wowsims/forever spells_auto_gen.go, RefIDs), else the spell itself.
-- iconSpellID: the highest rank, for its icon. The order is the order of the chips and of the row.
hud.combatReminderBuffs = {
    { key = "ownFire", label = "Fire totem", class = "SHAMAN", unit = "player", totemSlot = "FIRE_TOTEM_SLOT", iconSpellID = 10438, totemExamples = "Searing or Magma" },
    { key = "ownEarth", label = "Earth totem", class = "SHAMAN", unit = "player", totemSlot = "EARTH_TOTEM_SLOT", iconSpellID = 8143, totemExamples = "Strength of Earth or Tremor" },
    { key = "ownWater", label = "Water totem", class = "SHAMAN", unit = "player", totemSlot = "WATER_TOTEM_SLOT", iconSpellID = 8166, totemExamples = "Mana Spring or Healing Stream" },
    { key = "ownAir", label = "Air totem", class = "SHAMAN", unit = "player", totemSlot = "AIR_TOTEM_SLOT", iconSpellID = 8177, totemExamples = "Windfury or Grace of Air" },
    { key = "windfury", label = "Windfury", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 10614,
        auraSpellIDs = { 8515, 10609, 10612 }, excludes = "Flametongue" },
    { key = "graceOfAir", label = "Grace of Air", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 25359,
        auraSpellIDs = { 8836, 10626, 25360 } },
    { key = "strengthOfEarth", label = "Strength of Earth", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 25361,
        auraSpellIDs = { 8076, 8162, 8163, 10441, 25362 } },
    { key = "flametongue", label = "Flametongue", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 16387,
        auraSpellIDs = { 8230, 8250, 10521, 15036 }, excludes = "Windfury" },
    { key = "fireResistance", label = "Fire resistance", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 10538,
        auraSpellIDs = { 8185, 10534, 10535 } },
    { key = "frostResistance", label = "Frost resistance", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 10479,
        auraSpellIDs = { 8182, 10476, 10477 } },
    { key = "natureResistance", label = "Nature resistance", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 10601,
        auraSpellIDs = { 10596, 10598, 10599 } },
    { key = "stoneskin", label = "Stoneskin", class = "SHAMAN", reach = "party", unit = "player", iconSpellID = 10408,
        auraSpellIDs = { 8072, 8156, 8157, 10403, 10404, 10405 } },
    { key = "manaSpring", label = "Mana Spring", class = "SHAMAN", reach = "party", unit = "player", iconSpellID = 10497,
        auraSpellIDs = { 5677, 10491, 10493, 10494, 24853 } },
    { key = "healingStream", label = "Healing Stream", class = "SHAMAN", reach = "party", unit = "player", iconSpellID = 10463,
        auraSpellIDs = { 5672, 6371, 6372, 10460, 10461 } },
    { key = "windwall", label = "Windwall", class = "SHAMAN", reach = "party", unit = "player", iconSpellID = 15112,
        auraSpellIDs = { 15108, 15109, 15110 } },
    { key = "battleShout", label = "Battle Shout", class = "WARRIOR", reach = "raid", unit = "player", iconSpellID = 25289,
        auraSpellIDs = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 } },
    -- The talent (17007) gives the aura 24932. Moonkin Aura (24907) gives the same 3% crit and does not stack, so it counts.
    { key = "leaderOfThePack", label = "Leader of the Pack", class = "DRUID", reach = "raid", unit = "player", iconSpellID = 24932,
        auraSpellIDs = { 24932, 24907 }, note = "Moonkin Aura counts too: they do not stack." },
    { key = "trueshotAura", label = "Trueshot Aura", class = "HUNTER", reach = "raid", unit = "player", iconSpellID = 20906,
        auraSpellIDs = { 1299346, 1299348, 19506, 20905, 20906 } },
    { key = "blessingOfMight", label = "Blessing of Might", class = "PALADIN", reach = "raid", unit = "player", iconSpellID = 25291,
        auraSpellIDs = { 19740, 19834, 19835, 19836, 19837, 19838, 25291, 25782, 25916 }, note = "One Blessing per paladin on you." },
    { key = "blessingOfKings", label = "Blessing of Kings", class = "PALADIN", reach = "raid", unit = "player", iconSpellID = 20217,
        auraSpellIDs = { 20217, 25898 }, note = "One Blessing per paladin on you." },
    -- After a game patch Sunder Armor and Expose Armor both leave Sundered Armor, one spell per rank (1334485 to 1334481).
    { key = "sunderArmor", label = "Sunder Armor", class = "WARRIOR", reach = "raid", unit = "boss", iconSpellID = 11597,
        auraSpellIDs = { 7386, 7405, 8380, 11596, 11597, 1334481, 1334482, 1334483, 1334484, 1334485 } },
    { key = "faerieFire", label = "Faerie Fire", class = "DRUID", reach = "raid", unit = "boss", iconSpellID = 9907,
        auraSpellIDs = { 770, 778, 9749, 9907 } },
    { key = "curseOfRecklessness", label = "Curse of Recklessness", class = "WARLOCK", reach = "raid", unit = "boss", iconSpellID = 11717,
        auraSpellIDs = { 704, 7658, 7659, 11717 } },
    { key = "curseOfTheElements", label = "Curse of the Elements", class = "WARLOCK", reach = "raid", unit = "boss", iconSpellID = 1311680,
        auraSpellIDs = { 440892, 1311676, 1311677, 1311680 } },
}

-- The giving classes' names, for the settings rows and the tooltips.
hud.combatReminderClassNames = { SHAMAN = "Shaman", WARRIOR = "Warrior", DRUID = "Druid", HUNTER = "Hunter", PALADIN = "Paladin", WARLOCK = "Warlock" }

-- A chip's tooltip line: when the buff counts. The card it sits in says whether it is on you or on the boss.
function hud.CombatReminderRuleText(buff)
    if buff.totemSlot then return "Any of your own " .. buff.label:lower() .. "s, like " .. buff.totemExamples .. "." end
    local who = "a " .. hud.combatReminderClassNames[buff.class]:lower()
    if buff.unit == "boss" then return "In a boss fight, while " .. who .. " is in your group or raid." end
    if buff.reach == "party" then return "While " .. who .. " is in your party. In a raid: in your own group." end
    return "While " .. who .. " is in your group or raid."
end

-- Own totems only for a player of their class; the rest for anyone.
function hud.IsCombatReminderForPlayer(buff, playerClass)
    return not buff.totemSlot or buff.class == playerClass
end

function hud.IsCombatReminderChosen(settings, buff)
    return ((settings.combatReminderChoices or {})[UnitGUID("player") or "player"] or {})[buff.key] == true
end

function hud.SetCombatReminderChosen(buff, isChosen)
    local guid = UnitGUID("player") or "player"
    FikaHUDDB.combatReminderChoices[guid] = FikaHUDDB.combatReminderChoices[guid] or {}
    FikaHUDDB.combatReminderChoices[guid][buff.key] = isChosen
    hud.ApplyCombatReminders()
end

function hud.SetCombatReminderPlace(placeKey, isOn)
    FikaHUDDB.combatReminderPlaces[placeKey] = isOn
    hud.ApplyCombatReminders()
end

-- The seconds after combat start before the row is seen; 0 at once.
function hud.CombatReminderDelaySeconds(settings)
    return settings.combatReminderDelaySeconds or hud.combatReminderDefaultDelaySeconds
end

-- Out of combat. The place now: "battleground", "raid", "party" or "solo".
function hud.CombatReminderPlace()
    local _, instanceType = IsInInstance()
    if instanceType == "pvp" then return "battleground" end
    if IsInRaid() then return "raid" end
    if IsInGroup() then return "party" end
    return "solo"
end

-- The picks, the place and the roster decide which buffs count. roster: { classes = { SHAMAN = true, ... }, partyClasses =
-- the same for your own party, playerClass }.
function hud.CountingCombatReminders(settings, roster, place)
    local buffs = {}
    if not settings.isCombatReminderShown or not (settings.combatReminderPlaces or {})[place] then return buffs end
    for _, buff in ipairs(hud.combatReminderBuffs) do
        -- Your own totems: you are the giver.
        local hasGiver = buff.totemSlot or (buff.reach == "party" and roster.partyClasses or roster.classes)[buff.class]
        if hasGiver and hud.IsCombatReminderForPlayer(buff, roster.playerClass) and hud.IsCombatReminderChosen(settings, buff) then buffs[#buffs + 1] = buff end
    end
    return buffs
end

-- Out of combat. In a raid "your party" is your own subgroup; in a party everyone. You count too.
local function readRoster()
    local roster = { classes = {}, partyClasses = {}, playerClass = select(2, UnitClass("player")) }
    local units, ownSubgroup = {}, nil
    if IsInRaid() then
        for index = 1, GetNumGroupMembers() do
            local _, _, subgroup, _, _, classFile = GetRaidRosterInfo(index)
            units[#units + 1] = { subgroup = subgroup, classFile = classFile }
            if UnitIsUnit("raid" .. index, "player") then ownSubgroup = subgroup end
        end
    else
        units[1] = { classFile = select(2, UnitClass("player")) }
        for index = 1, GetNumSubgroupMembers() do units[#units + 1] = { classFile = select(2, UnitClass("party" .. index)) } end
    end
    for _, unit in ipairs(units) do
        if unit.classFile then
            roster.classes[unit.classFile] = true
            if unit.subgroup == ownSubgroup then roster.partyClasses[unit.classFile] = true end
        end
    end
    return roster
end

local AMBER = Fika.Style.color.amber
local cells, shownCells, bossCells, totemCells = {}, {}, {}, {}
local isInFight, isLayoutWaiting, delayTimer, rosterTimer = false, false, nil, nil
local frame

-- Wide enough for the longest word ("Recklessness") and three lines, so a name is never cut.
local function cellSizeFor(size)
    local fontSize = math.max(14, math.floor(size * 0.32 + 0.5))
    return math.max(math.floor(size * 2.2 + 0.5), math.floor(fontSize * 7 + 0.5)), size + 4 + 3 * (fontSize + 2), fontSize
end

-- An aura's container: shows the clip only while the aura is absent (see the top of the file).
local function addContainer(cell, buff)
    if not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then C_AddOns.LoadAddOn("Blizzard_AuraContainer") end
    local container = CreateFrame("AuraContainer", nil, cell, "CustomAuraContainerTemplate")
    -- TOPLEFT only: the game sizes the container. Nothing of ours reads it.
    container:SetPoint("TOPLEFT", cell, "TOPLEFT")
    container:SetUnit(buff.unit == "boss" and "boss1" or "player")
    local include = {}
    for _, spellID in ipairs(buff.auraSpellIDs) do include[spellID] = true end
    local width, height = cellSizeFor(hud.combatReminderDefaultSize)
    local isAdded, addError = pcall(container.AddAuraGroup, container, buff.key, buff.unit == "boss" and "HARMFUL" or "HELPFUL", {
        candidateFilters = { includeSpellIDs = include },
        maxFrameCount = 1,
        layout = { elementWidth = width + 1, elementHeight = height },
        initializeFrame = function(button)
            pcall(button.SetMouseClickEnabled, button, false)
            pcall(button.SetMouseMotionEnabled, button, false)
        end,
    })
    if not isAdded then
        print(Fika.Style.Colorize("gold", "Fika HUD:") .. " combat reminder " .. buff.label .. " failed: " .. tostring(addError))
        cell.isBroken = true
    end
    -- A frame hung on a container with an aura group must carry its ban on layout scripts (Blizzard_CustomAuraContainer.lua).
    local clip = CreateFrame("Frame", nil, cell, "DisableUntrustedLayoutScriptsTemplate")
    clip:SetClipsChildren(true)
    clip:SetPoint("TOPLEFT", container, "TOPRIGHT", -1, 0)
    clip:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT")
    cell.container = container
    return clip
end

-- A cell for one buff, built out of combat the first time it counts and kept.
local function buildCell(buff)
    local cell = CreateFrame("Frame", nil, frame)
    cell.buff = buff
    local clip
    if buff.totemSlot then
        -- The whole cell; its alpha follows the totem slot in a fight.
        clip = CreateFrame("Frame", nil, cell)
        clip:SetAllPoints(cell)
    else
        clip = addContainer(cell, buff)
    end
    cell.clip = clip
    cell.edge = clip:CreateTexture(nil, "BORDER")
    cell.edge:SetColorTexture(AMBER[1], AMBER[2], AMBER[3], 1)
    cell.icon = clip:CreateTexture(nil, "ARTWORK")
    cell.icon:SetPoint("TOPLEFT", cell.edge, "TOPLEFT", 2, -2)
    cell.icon:SetPoint("BOTTOMRIGHT", cell.edge, "BOTTOMRIGHT", -2, 2)
    cell.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    cell.icon:SetTexture(C_Spell.GetSpellTexture(buff.iconSpellID) or 134400)
    cell.label = clip:CreateFontString(nil, "OVERLAY")
    cell.label:SetFont(hud.fontFile, 14, "OUTLINE")
    cell.label:SetTextColor(AMBER[1], AMBER[2], AMBER[3])
    cell.label:SetJustifyH("CENTER")
    cell.label:SetJustifyV("TOP")
    cell.label:SetPoint("TOP", cell.edge, "BOTTOM", 0, -4)
    cell.label:SetText(buff.label)
    return cell
end

local function sizeCell(cell, size)
    local width, height, fontSize = cellSizeFor(size)
    if cell.size == size then return width, height end
    cell.size = size
    cell:SetSize(width, height)
    cell.edge:ClearAllPoints()
    cell.edge:SetPoint("TOP", cell, "TOP", 0, 0)
    cell.edge:SetSize(size, size)
    cell.label:SetFont(hud.fontFile, fontSize, "OUTLINE")
    cell.label:SetWidth(width)
    if cell.container and not cell.isBroken then
        pcall(cell.container.SetAuraGroupLayout, cell.container, cell.buff.key, { elementWidth = width + 1, elementHeight = height })
    end
    return width, height
end

-- Turns a cell's aura group on or off (own totems have none).
local function setContainerOn(cell, isOn)
    if cell.container and not cell.isBroken then pcall(cell.container.SetAuraGroupEnabled, cell.container, cell.buff.key, isOn) end
end

-- Lays out the row out of combat: one spot per counting buff (in Move mode every pick), in the order of the list.
-- Returns the row's width and height for CombatText's ApplyLook. In a fight it waits for combat end.
local function layout(size)
    local width, height = cellSizeFor(size)
    if isInFight or InCombatLockdown() then
        isLayoutWaiting = true
        return math.max(frame:GetWidth(), width), math.max(frame:GetHeight(), height)
    end
    isLayoutWaiting = false
    local buffs
    if frame.isMoving then
        buffs = {}
        local playerClass = select(2, UnitClass("player"))
        for _, buff in ipairs(hud.combatReminderBuffs) do
            if hud.IsCombatReminderChosen(FikaHUDDB, buff) and hud.IsCombatReminderForPlayer(buff, playerClass) then buffs[#buffs + 1] = buff end
        end
    else
        buffs = hud.CountingCombatReminders(FikaHUDDB, readRoster(), hud.CombatReminderPlace())
    end
    local isCounting = {}
    shownCells, bossCells, totemCells = {}, {}, {}
    for index, buff in ipairs(buffs) do
        isCounting[buff.key] = true
        local cell = cells[buff.key] or buildCell(buff)
        cells[buff.key] = cell
        sizeCell(cell, size)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", frame, "TOPLEFT", (index - 1) * width, 0)
        cell:SetAlpha(1)
        cell.clip:SetAlpha(1)
        cell:Show()
        -- In Move mode every pick shows as missing: without its group the container stays 1 px wide.
        setContainerOn(cell, not frame.isMoving)
        shownCells[#shownCells + 1] = cell
        if buff.unit == "boss" then bossCells[#bossCells + 1] = cell end
        if buff.totemSlot then totemCells[#totemCells + 1] = cell end
    end
    -- A buff that does not count leaves the row, and its container stops.
    for key, cell in pairs(cells) do
        if not isCounting[key] then
            cell:Hide()
            setContainerOn(cell, false)
        end
    end
    return math.max(1, #buffs) * width, height
end

frame = hud.CreateCombatText({ frameName = "ForeverHUDCombatReminders", label = "Combat reminders",
    positionKey = "combatReminderPosition", sizeKey = "combatReminderSize", layoutContent = layout,
    minSize = hud.combatReminderMinSize, maxSize = hud.combatReminderMaxSize, defaultSize = hud.combatReminderDefaultSize,
    onStopMoving = function() frame.ApplyLook() end,
    anchor = function(row) row:SetPoint("BOTTOM", ForeverHUDReminderBar, "TOP", 0, 40) end })
hud.MoveCombatReminders = frame.Move

local function isFighting()
    return isInFight or InCombatLockdown()
end

-- The row hangs on the game's aura frames, which may refuse a move in a fight: in one the new place and size are saved
-- and the row moves at combat end.
function hud.ResetCombatReminderPosition()
    if not isFighting() then return frame.ResetPosition() end
    FikaHUDDB.combatReminderPosition = nil
    isLayoutWaiting = true
end

function hud.SetCombatReminderSize(size)
    if not isFighting() then return frame.SetTextSize(size) end
    FikaHUDDB.combatReminderSize = math.max(hud.combatReminderMinSize, math.min(hud.combatReminderMaxSize, math.floor(size + 0.5)))
    isLayoutWaiting = true
end

-- Saved only: the next fight reads it.
function hud.SetCombatReminderDelay(seconds)
    FikaHUDDB.combatReminderDelaySeconds = math.max(0, math.min(hud.combatReminderMaxDelaySeconds, math.floor(seconds + 0.5)))
end

local function isOn()
    return FikaHUDDB and FikaHUDDB.isCombatReminderShown
end

-- Boss debuffs show only in a boss encounter while boss1 is there: an empty container reads as missing.
local function showBossCellsForEncounter(isInEncounter)
    if #bossCells == 0 then return end
    local hasBoss = UnitExists("boss1")
    -- A secret answer: the boss is likely there; the container shows the debuff by itself.
    isInEncounter = isInEncounter and (Fika.IsSecret(hasBoss) or hasBoss)
    for _, cell in ipairs(bossCells) do
        cell:SetAlpha(isInEncounter and 1 or 0)
        -- The container does not follow a new boss1 by itself.
        if isInEncounter and not cell.isBroken then pcall(cell.container.UpdateAllAuras, cell.container) end
    end
end

-- Own totems: a totem in the slot hides the missing icon. GetTotemInfo's haveTotem is true for an empty slot too
-- (Blizzard's TotemFrame also checks the duration), so the slot's duration object says it: zero while empty. Its
-- answer may be secret, so it goes to SetAlphaFromBoolean unread; when a call fails the icon shows.
local function readTotemSlot(cell)
    cell.clip:SetAlphaFromBoolean(GetTotemDuration(_G[cell.buff.totemSlot]):IsZero(), 1, 0)
end

local function updateTotemCells()
    for _, cell in ipairs(totemCells) do
        if not pcall(readTotemSlot, cell) then cell.clip:SetAlpha(1) end
    end
end

local function stopTimers()
    if delayTimer then delayTimer:Cancel() end
    -- A roster change still waiting is laid out at combat end.
    if rosterTimer then
        rosterTimer:Cancel()
        isLayoutWaiting = true
    end
    delayTimer, rosterTimer = nil, nil
end

local function stopFightEvents()
    frame:UnregisterEvent("ENCOUNTER_START")
    frame:UnregisterEvent("ENCOUNTER_END")
    frame:UnregisterEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
    frame:UnregisterEvent("PLAYER_TOTEM_UPDATE")
end

-- The switch, the picks and the places: out of combat at once, in a fight at combat end (Show off hides at once).
function hud.ApplyCombatReminders()
    if not isOn() then
        frame:UnregisterEvent("GROUP_ROSTER_UPDATE")
        frame:UnregisterEvent("PLAYER_ENTERING_WORLD")
        if not frame.isMoving then frame:Hide() end
        if isFighting() then
            if delayTimer then delayTimer:Cancel() end
            delayTimer = nil
            stopFightEvents()
        end
    else
        frame:RegisterEvent("GROUP_ROSTER_UPDATE")
        frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    end
    if isFighting() then
        isLayoutWaiting = true
    else
        frame.ApplyLook()
    end
end

frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        hud.LoadReminderSettings()
        hud.ApplyCombatReminders()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- Move mode ends first, so the row it previewed is laid out again before the fight.
        frame.StopMoving()
        isInFight = true
        stopTimers()
        if not isOn() or #shownCells == 0 then return end
        -- Shown before the lockdown; with a delay see-through until totems and debuffs had time to go up.
        local delaySeconds = hud.CombatReminderDelaySeconds(FikaHUDDB)
        frame:SetAlpha(delaySeconds > 0 and 0 or 1)
        frame:Show()
        if #bossCells > 0 then
            frame:RegisterEvent("ENCOUNTER_START")
            frame:RegisterEvent("ENCOUNTER_END")
            frame:RegisterEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
            showBossCellsForEncounter(C_InstanceEncounter.IsEncounterInProgress())
        end
        if #totemCells > 0 then
            frame:RegisterEvent("PLAYER_TOTEM_UPDATE")
            updateTotemCells()
        end
        if delaySeconds > 0 then
            delayTimer = C_Timer.NewTimer(delaySeconds, function()
                delayTimer = nil
                frame:SetAlpha(1)
            end)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        isInFight = false
        stopTimers()
        stopFightEvents()
        frame:Hide()
        frame:SetAlpha(1)
        if isLayoutWaiting then frame.ApplyLook() end
    elseif event == "PLAYER_TOTEM_UPDATE" then
        updateTotemCells()
    elseif event == "ENCOUNTER_START" then
        showBossCellsForEncounter(true)
    elseif event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then
        showBossCellsForEncounter(C_InstanceEncounter.IsEncounterInProgress())
    elseif event == "ENCOUNTER_END" then
        showBossCellsForEncounter(false)
    elseif isFighting() then
        -- GROUP_ROSTER_UPDATE or PLAYER_ENTERING_WORLD in a fight: noted, laid out at combat end.
        isLayoutWaiting = true
    elseif not rosterTimer then
        rosterTimer = C_Timer.NewTimer(hud.combatReminderRosterSeconds, function()
            rosterTimer = nil
            frame.ApplyLook()
        end)
    end
end)
