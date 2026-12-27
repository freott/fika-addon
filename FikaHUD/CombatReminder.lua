-- Combat reminders: in a raid fight, an icon for each picked buff that is missing (shaman totems, Sunder Armor on the
-- boss). These auras are secret in a fight, so no addon read works. The game's aura container still shows an aura by
-- spell id: each picked buff gets one with an aura group of at most one button that draws nothing. The game makes the
-- container 1 px wide while the aura is absent and a cell plus 1 px wide while it is up. The missing icon sits in a
-- clipping frame from the container's right edge to the cell's right edge: the whole cell while absent, zero wide while
-- up (EverAuras shows "missing" the same way). We never learn which aura is up.
-- Our code runs out of combat (roster, layout, containers) and at combat start and end. In a fight only the 10 s timer
-- and, for Sunder, the boss encounter events. The containers listen only while the row shows (in a fight).

local _, hud = ...

hud.combatReminderDelaySeconds = 10
hud.combatReminderRosterSeconds = 0.5
hud.combatReminderMinSize, hud.combatReminderMaxSize, hud.combatReminderDefaultSize = 24, 64, 44

-- Chip rows on the settings page. Every totem in one row: where it counts is in each chip's tooltip.
hud.combatReminderGroups = { { label = "Totems", groups = { raid = true, party = true } }, { label = "Boss", groups = { boss = true } } }
-- Aura spell ids, every rank: the totem spell's linked aura in the game files (wowsims/forever spells_auto_gen.go,
-- RefIDs). iconSpellID: the highest rank of the totem, for its icon.
hud.combatReminderBuffs = {
    { key = "windfury", label = "Windfury", group = "raid", iconSpellID = 10614, auraSpellIDs = { 8515, 10609, 10612 },
        excludes = "Flametongue" },
    { key = "graceOfAir", label = "Grace of Air", group = "raid", iconSpellID = 25359, auraSpellIDs = { 8836, 10626, 25360 } },
    { key = "strengthOfEarth", label = "Strength of Earth", group = "raid", iconSpellID = 25361,
        auraSpellIDs = { 8076, 8162, 8163, 10441, 25362 } },
    { key = "flametongue", label = "Flametongue", group = "raid", iconSpellID = 16387, auraSpellIDs = { 8230, 8250, 10521, 15036 },
        excludes = "Windfury" },
    { key = "fireResistance", label = "Fire resistance", group = "raid", iconSpellID = 10538, auraSpellIDs = { 8185, 10534, 10535 } },
    { key = "frostResistance", label = "Frost resistance", group = "raid", iconSpellID = 10479, auraSpellIDs = { 8182, 10476, 10477 } },
    { key = "natureResistance", label = "Nature resistance", group = "raid", iconSpellID = 10601,
        auraSpellIDs = { 10596, 10598, 10599 } },
    { key = "stoneskin", label = "Stoneskin", group = "party", iconSpellID = 10408,
        auraSpellIDs = { 8072, 8156, 8157, 10403, 10404, 10405 } },
    { key = "manaSpring", label = "Mana Spring", group = "party", iconSpellID = 10497, auraSpellIDs = { 5677, 10491, 10493, 10494, 24853 } },
    { key = "healingStream", label = "Healing Stream", group = "party", iconSpellID = 10463,
        auraSpellIDs = { 5672, 6371, 6372, 10460, 10461 } },
    { key = "windwall", label = "Windwall", group = "party", iconSpellID = 15112, auraSpellIDs = { 15108, 15109, 15110 } },
    -- After a game patch Sunder Armor and Expose Armor both leave Sundered Armor, one spell per rank (1334485 to 1334481).
    { key = "sunderArmor", label = "Sunder Armor", group = "boss", iconSpellID = 11597,
        auraSpellIDs = { 7386, 7405, 8380, 11596, 11597, 1334481, 1334482, 1334483, 1334484, 1334485 } },
}

function hud.CombatReminderRuleText(buff)
    if buff.group == "raid" then return "While a shaman is in the raid." end
    if buff.group == "party" then return "While a shaman is in your group." end
    return "In a boss fight with a warrior in the raid, when the boss has no Sunder."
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

-- The picks and the roster decide which buffs count. roster: { hasShaman, hasShamanInGroup, hasWarrior }.
function hud.CountingCombatReminders(settings, roster, isInRaid, isInGroup)
    local buffs = {}
    if not settings.isCombatReminderShown then return buffs end
    if not (isInRaid or (isInGroup and settings.isCombatReminderInParty)) then return buffs end
    for _, buff in ipairs(hud.combatReminderBuffs) do
        local hasClass = (buff.group == "raid" and roster.hasShaman) or (buff.group == "party" and roster.hasShamanInGroup)
            or (buff.group == "boss" and roster.hasWarrior)
        if hasClass and hud.IsCombatReminderChosen(settings, buff) then buffs[#buffs + 1] = buff end
    end
    return buffs
end

-- Out of combat. In a raid "your group" is your own subgroup; in a party everyone. You count too.
local function readRoster()
    local roster = { hasShaman = false, hasShamanInGroup = false, hasWarrior = false }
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
        if unit.classFile == "SHAMAN" then
            roster.hasShaman = true
            if unit.subgroup == ownSubgroup then roster.hasShamanInGroup = true end
        elseif unit.classFile == "WARRIOR" then
            roster.hasWarrior = true
        end
    end
    return roster
end

local AMBER = Fika.Style.color.amber
local cells, shownCells, sunderCell = {}, {}, nil
local isInFight, isLayoutWaiting, delayTimer, rosterTimer = false, false, nil, nil
local frame

-- Wide enough for the longest word ("Flametongue") and three lines, so a name is never cut.
local function cellSizeFor(size)
    local fontSize = math.max(14, math.floor(size * 0.32 + 0.5))
    return math.max(math.floor(size * 2.2 + 0.5), math.floor(fontSize * 6.6 + 0.5)), size + 4 + 3 * (fontSize + 2), fontSize
end

-- A cell for one buff, built out of combat the first time it counts and kept.
local function buildCell(buff)
    if not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then C_AddOns.LoadAddOn("Blizzard_AuraContainer") end
    local cell = CreateFrame("Frame", nil, frame)
    cell.buff = buff
    local container = CreateFrame("AuraContainer", nil, cell, "CustomAuraContainerTemplate")
    -- TOPLEFT only: the game sizes the container. Nothing of ours reads it.
    container:SetPoint("TOPLEFT", cell, "TOPLEFT")
    container:SetUnit(buff.group == "boss" and "boss1" or "player")
    local include = {}
    for _, spellID in ipairs(buff.auraSpellIDs) do include[spellID] = true end
    local width, height = cellSizeFor(hud.combatReminderDefaultSize)
    local isAdded, addError = pcall(container.AddAuraGroup, container, buff.key, buff.group == "boss" and "HARMFUL" or "HELPFUL", {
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
    cell.container = container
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
    if not cell.isBroken then
        pcall(cell.container.SetAuraGroupLayout, cell.container, cell.buff.key, { elementWidth = width + 1, elementHeight = height })
    end
    return width, height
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
        for _, buff in ipairs(hud.combatReminderBuffs) do
            if hud.IsCombatReminderChosen(FikaHUDDB, buff) then buffs[#buffs + 1] = buff end
        end
    else
        buffs = hud.CountingCombatReminders(FikaHUDDB, readRoster(), IsInRaid(), IsInGroup())
    end
    local isCounting = {}
    shownCells, sunderCell = {}, nil
    for index, buff in ipairs(buffs) do
        isCounting[buff.key] = true
        local cell = cells[buff.key] or buildCell(buff)
        cells[buff.key] = cell
        sizeCell(cell, size)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", frame, "TOPLEFT", (index - 1) * width, 0)
        cell:SetAlpha(1)
        cell:Show()
        -- In Move mode every pick shows as missing: without its group the container stays 1 px wide.
        if not cell.isBroken then pcall(cell.container.SetAuraGroupEnabled, cell.container, buff.key, not frame.isMoving) end
        shownCells[#shownCells + 1] = cell
        if buff.group == "boss" then sunderCell = cell end
    end
    -- A buff that does not count leaves the row, and its container stops.
    for key, cell in pairs(cells) do
        if not isCounting[key] then
            cell:Hide()
            if not cell.isBroken then pcall(cell.container.SetAuraGroupEnabled, cell.container, key, false) end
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

local function isOn()
    return FikaHUDDB and FikaHUDDB.isCombatReminderShown
end

-- Sunder shows only in a boss encounter while boss1 is there: an empty container reads as missing.
local function showSunderForEncounter(isInEncounter)
    if not sunderCell then return end
    local hasBoss = UnitExists("boss1")
    -- A secret answer: the boss is likely there; the container shows Sunder by itself.
    isInEncounter = isInEncounter and (Fika.IsSecret(hasBoss) or hasBoss)
    sunderCell:SetAlpha(isInEncounter and 1 or 0)
    -- The container does not follow a new boss1 by itself.
    if isInEncounter and not sunderCell.isBroken then pcall(sunderCell.container.UpdateAllAuras, sunderCell.container) end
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

local function stopEncounterEvents()
    frame:UnregisterEvent("ENCOUNTER_START")
    frame:UnregisterEvent("ENCOUNTER_END")
    frame:UnregisterEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
end

-- The switch, the picks and the party setting: out of combat at once, in a fight at combat end (Show off hides at once).
function hud.ApplyCombatReminders()
    if not isOn() then
        frame:UnregisterEvent("GROUP_ROSTER_UPDATE")
        frame:UnregisterEvent("PLAYER_ENTERING_WORLD")
        if not frame.isMoving then frame:Hide() end
        if isFighting() then
            if delayTimer then delayTimer:Cancel() end
            delayTimer = nil
            stopEncounterEvents()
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
        -- Shown before the lockdown, see-through until totems and Sunders had time to go up.
        frame:SetAlpha(0)
        frame:Show()
        if sunderCell then
            frame:RegisterEvent("ENCOUNTER_START")
            frame:RegisterEvent("ENCOUNTER_END")
            frame:RegisterEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
            showSunderForEncounter(C_InstanceEncounter.IsEncounterInProgress())
        end
        delayTimer = C_Timer.NewTimer(hud.combatReminderDelaySeconds, function()
            delayTimer = nil
            frame:SetAlpha(1)
        end)
    elseif event == "PLAYER_REGEN_ENABLED" then
        isInFight = false
        stopTimers()
        stopEncounterEvents()
        frame:Hide()
        frame:SetAlpha(1)
        if isLayoutWaiting then frame.ApplyLook() end
    elseif event == "ENCOUNTER_START" then
        showSunderForEncounter(true)
    elseif event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then
        showSunderForEncounter(C_InstanceEncounter.IsEncounterInProgress())
    elseif event == "ENCOUNTER_END" then
        showSunderForEncounter(false)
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
