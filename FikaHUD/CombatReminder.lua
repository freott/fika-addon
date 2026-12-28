-- Combat reminders (the page Group buffs): in a fight, an icon for each picked buff that is missing (totems, shouts and auras on
-- you, debuffs on the boss, and a shaman's own totems). The long buffs of that page, out of combat: GroupBuffOutOfCombat.lua. These auras are secret in a fight, so no addon read works: the
-- game's aura container shows "missing" by its width (MissingAura.lua; EverAuras does the same). We never learn which aura
-- is up. A shaman's own totems put no aura on the player (Searing, Magma): their cells follow the totem slot instead,
-- the slot's duration through SetAlphaFromBoolean, which takes a secret value.
-- Our code runs out of combat (roster, layout, containers) and at combat start and end. In a fight only the delay
-- timer, the boss encounter events for debuffs and PLAYER_TOTEM_UPDATE for own totems. The containers listen only while
-- the row shows (in a fight).

local _, hud = ...

hud.combatReminderDefaultDelaySeconds, hud.combatReminderMaxDelaySeconds = 3, 30
hud.combatReminderRosterSeconds = 0.5
hud.combatReminderMinSize, hud.combatReminderMaxSize, hud.combatReminderDefaultSize = 24, 64, 44

-- Every rank of the spells that Your buffs knows too (Data/Reminder.lua).
local function ranksOf(...)
    local ranks = {}
    for _, spellID in ipairs({ ... }) do
        for _, rankID in ipairs(hud.reminderData.buffRankSpellIDs[spellID] or { spellID }) do ranks[#ranks + 1] = rankID end
    end
    return ranks
end

-- unit: "player" (a buff on you) or "boss" (a debuff on boss1, only in a boss encounter). class: who gives it; reach:
-- "raid" counts while one is anywhere in your group or raid, "party" only in your own party (in a raid your subgroup).
-- totemSlot: your own totem of that element (the global holds the slot), no aura; it counts only on a player of class. Aura spell ids, every rank:
-- the spell's linked aura in the game files (wowsims/forever spells_auto_gen.go, RefIDs), else the spell itself.
-- isOutOfCombat: a long buff, shown out of combat and not in a fight. isOnYourBuffs: the page Your buffs casts it for the
-- class that gives it, so a player who knows it does not get it here. isOnePerGiver: each player of the class gives you one of these.
-- iconSpellID: the highest rank, for its icon. The order is the order of the chips and of the row.
hud.groupBuffs = {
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
    { key = "fireResistance", label = "Fire Resistance Totem", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 10538,
        auraSpellIDs = { 8185, 10534, 10535 } },
    { key = "frostResistance", label = "Frost Resistance Totem", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 10479,
        auraSpellIDs = { 8182, 10476, 10477 } },
    { key = "natureResistance", label = "Nature Resistance Totem", class = "SHAMAN", reach = "raid", unit = "player", iconSpellID = 10601,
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
    { key = "devotionAura", label = "Devotion Aura", class = "PALADIN", reach = "party", unit = "player", iconSpellID = 10293,
        auraSpellIDs = { 465, 10290, 643, 10291, 1032, 10292, 10293 }, note = "One Aura per paladin on you." },
    { key = "retributionAura", label = "Retribution Aura", class = "PALADIN", reach = "party", unit = "player", iconSpellID = 10301,
        auraSpellIDs = { 7294, 10298, 10299, 10300, 10301 }, note = "One Aura per paladin on you." },
    { key = "concentrationAura", label = "Concentration Aura", class = "PALADIN", reach = "party", unit = "player", iconSpellID = 19746,
        auraSpellIDs = { 19746 }, note = "One Aura per paladin on you." },
    { key = "fireResistanceAura", label = "Fire Resistance Aura", class = "PALADIN", reach = "party", unit = "player", iconSpellID = 19900,
        auraSpellIDs = { 19891, 19899, 19900 }, note = "One Aura per paladin on you." },
    { key = "frostResistanceAura", label = "Frost Resistance Aura", class = "PALADIN", reach = "party", unit = "player", iconSpellID = 19898,
        auraSpellIDs = { 19888, 19897, 19898 }, note = "One Aura per paladin on you." },
    { key = "shadowResistanceAura", label = "Shadow Resistance Aura", class = "PALADIN", reach = "party", unit = "player", iconSpellID = 19896,
        auraSpellIDs = { 19876, 19895, 19896 }, note = "One Aura per paladin on you." },
    { key = "aspectOfTheWild", label = "Aspect of the Wild", class = "HUNTER", reach = "raid", unit = "player", iconSpellID = 20190,
        auraSpellIDs = ranksOf(20043) },
    { key = "bloodPact", label = "Blood Pact", class = "WARLOCK", reach = "party", unit = "player", iconSpellID = 11767,
        auraSpellIDs = { 6307, 7804, 7805, 11766, 11767 }, note = "The warlock's Imp gives it." },
    { key = "fortitude", label = "Fortitude", class = "PRIEST", reach = "raid", unit = "player", isOutOfCombat = true, isOnYourBuffs = true,
        iconSpellID = 10938, auraSpellIDs = ranksOf(1243, 21562) },
    { key = "divineSpirit", label = "Divine Spirit", class = "PRIEST", reach = "raid", unit = "player", isOutOfCombat = true, isOnYourBuffs = true,
        iconSpellID = 27841, auraSpellIDs = ranksOf(14752, 27681) },
    { key = "shadowProtection", label = "Shadow Protection", class = "PRIEST", reach = "raid", unit = "player", isOutOfCombat = true,
        iconSpellID = 10958, auraSpellIDs = { 976, 10957, 10958, 27683 } },
    { key = "fearWard", label = "Fear Ward", class = "PRIEST", reach = "raid", unit = "player", isOutOfCombat = true, iconSpellID = 6346,
        auraSpellIDs = { 6346 } },
    { key = "markOfTheWild", label = "Mark of the Wild", class = "DRUID", reach = "raid", unit = "player", isOutOfCombat = true, isOnYourBuffs = true,
        iconSpellID = 9885, auraSpellIDs = ranksOf(1126, 21849) },
    { key = "thorns", label = "Thorns", class = "DRUID", reach = "raid", unit = "player", isOutOfCombat = true, isOnYourBuffs = true,
        iconSpellID = 9910, auraSpellIDs = ranksOf(467) },
    { key = "arcaneIntellect", label = "Arcane Intellect", class = "MAGE", reach = "raid", unit = "player", isOutOfCombat = true, isOnYourBuffs = true,
        iconSpellID = 10157, auraSpellIDs = ranksOf(1459, 23028) },
    { key = "dampenMagic", label = "Dampen Magic", class = "MAGE", reach = "party", unit = "player", isOutOfCombat = true, iconSpellID = 10174,
        auraSpellIDs = { 604, 8450, 8451, 10173, 10174 } },
    { key = "amplifyMagic", label = "Amplify Magic", class = "MAGE", reach = "party", unit = "player", isOutOfCombat = true, iconSpellID = 10170,
        auraSpellIDs = { 1008, 8455, 10169, 10170 } },
    { key = "blessingOfMight", label = "Blessing of Might", class = "PALADIN", reach = "raid", unit = "player", isOutOfCombat = true, isOnePerGiver = true,
        iconSpellID = 25291, auraSpellIDs = { 19740, 19834, 19835, 19836, 19837, 19838, 25291, 25782, 25916 }, note = "One Blessing per paladin on you." },
    { key = "blessingOfKings", label = "Blessing of Kings", class = "PALADIN", reach = "raid", unit = "player", isOutOfCombat = true, isOnePerGiver = true,
        iconSpellID = 20217, auraSpellIDs = { 20217, 25898 }, note = "One Blessing per paladin on you." },
    { key = "blessingOfWisdom", label = "Blessing of Wisdom", class = "PALADIN", reach = "raid", unit = "player", isOutOfCombat = true, isOnePerGiver = true,
        iconSpellID = 25290, auraSpellIDs = { 19742, 19850, 19852, 19853, 19854, 25290, 25894, 25918 }, note = "One Blessing per paladin on you." },
    { key = "waterBreathing", label = "Water Breathing", class = "SHAMAN", reach = "raid", unit = "player", isOutOfCombat = true, iconSpellID = 131,
        auraSpellIDs = { 131 } },
    { key = "waterWalking", label = "Water Walking", class = "SHAMAN", reach = "raid", unit = "player", isOutOfCombat = true, iconSpellID = 546,
        auraSpellIDs = { 546 } },
    { key = "trueshotAura", label = "Trueshot Aura", class = "HUNTER", reach = "raid", unit = "player", isOutOfCombat = true, isOnYourBuffs = true,
        iconSpellID = 20906, auraSpellIDs = ranksOf(1299346) },
    { key = "soulstone", label = "Soulstone", class = "WARLOCK", reach = "raid", unit = "player", isOutOfCombat = true, iconSpellID = 20765,
        auraSpellIDs = { 20707, 20762, 20763, 20764, 20765 } },
    { key = "unendingBreath", label = "Unending Breath", class = "WARLOCK", reach = "raid", unit = "player", isOutOfCombat = true, iconSpellID = 5697,
        auraSpellIDs = { 5697 } },
    { key = "detectInvisibility", label = "Detect Invisibility", class = "WARLOCK", reach = "raid", unit = "player", isOutOfCombat = true, iconSpellID = 11743,
        auraSpellIDs = { 132, 2970, 11743 } },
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
hud.combatReminderClassNames = { SHAMAN = "Shaman", WARRIOR = "Warrior", DRUID = "Druid", HUNTER = "Hunter", PALADIN = "Paladin", WARLOCK = "Warlock",
    PRIEST = "Priest", MAGE = "Mage" }

-- A chip's tooltip line: when the buff counts. The card it sits in says whether it is on you or on the boss.
function hud.CombatReminderRuleText(buff)
    if buff.totemSlot then return "Any of your own " .. buff.label:lower() .. "s, like " .. buff.totemExamples .. "." end
    local who = "a " .. hud.combatReminderClassNames[buff.class]:lower()
    if buff.unit == "boss" then return "In a boss fight, while " .. who .. " is in your group or raid." end
    if buff.reach == "party" then return "While " .. who .. " is in your party. In a raid: in your own group." end
    return "While " .. who .. " is in your group or raid."
end

local function knowsAny(spellIDs)
    for _, spellID in ipairs(spellIDs) do
        if C_SpellBook.IsSpellKnown(spellID) or (IsPlayerSpell and IsPlayerSpell(spellID)) then return true end
    end
    return false
end

-- Own totems only for a player of their class; what Your buffs casts not for a player who knows it (Trueshot Aura is a
-- talent, so another hunter can be the one who gives it); the rest for anyone.
function hud.IsCombatReminderForPlayer(buff, playerClass)
    if buff.totemSlot then return buff.class == playerClass end
    return not (buff.isOnYourBuffs and buff.class == playerClass and knowsAny(buff.auraSpellIDs))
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

-- The seconds after combat start before the row is seen; 0 at once.
function hud.CombatReminderDelaySeconds(settings)
    return settings.combatReminderDelaySeconds or hud.combatReminderDefaultDelaySeconds
end

-- The picks, the place and the roster decide which buffs count. roster: { classes = { SHAMAN = true, ... }, partyClasses =
-- the same for your own party, classCounts = { SHAMAN = 2, ... }, playerClass }. place: nil in a city. isOutOfCombat: the long buffs, else the ones of a fight.
function hud.CountingGroupBuffs(settings, roster, place, isOutOfCombat)
    local buffs = {}
    if not settings.isCombatReminderShown or not place or not settings.combatReminderPlaces[place] then return buffs end
    for _, buff in ipairs(hud.groupBuffs) do
        -- Your own totems: you are the giver.
        local hasGiver = buff.totemSlot or (buff.reach == "party" and roster.partyClasses or roster.classes)[buff.class]
        -- You do not know it, so it takes another one of your class. Just after a loading screen the roster can be empty.
        if buff.isOnYourBuffs and buff.class == roster.playerClass then hasGiver = (roster.classCounts[buff.class] or 0) > 1 end
        if hasGiver and (buff.isOutOfCombat or false) == (isOutOfCombat or false) and hud.IsCombatReminderForPlayer(buff, roster.playerClass)
            and hud.IsCombatReminderChosen(settings, buff) then
            buffs[#buffs + 1] = buff
        end
    end
    return buffs
end

-- Out of combat. In a raid "your party" is your own subgroup; in a party everyone. You count too.
local function readRoster()
    local roster = { classes = {}, partyClasses = {}, classCounts = {}, playerClass = select(2, UnitClass("player")) }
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
            roster.classCounts[unit.classFile] = (roster.classCounts[unit.classFile] or 0) + 1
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

-- The look of a missing buff, the same in and out of combat: the icon with an amber edge, its name under it. owner gets the
-- parts edge, icon and label; parent draws them.
function hud.CreateGroupBuffLook(owner, parent, buff)
    owner.edge = parent:CreateTexture(nil, "BORDER")
    owner.edge:SetColorTexture(AMBER[1], AMBER[2], AMBER[3], 1)
    owner.icon = parent:CreateTexture(nil, "ARTWORK")
    owner.icon:SetPoint("TOPLEFT", owner.edge, "TOPLEFT", 2, -2)
    owner.icon:SetPoint("BOTTOMRIGHT", owner.edge, "BOTTOMRIGHT", -2, 2)
    owner.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    owner.icon:SetTexture(C_Spell.GetSpellTexture(buff.iconSpellID) or 134400)
    owner.label = parent:CreateFontString(nil, "OVERLAY")
    owner.label:SetFont(hud.fontFile, 14, "OUTLINE")
    owner.label:SetTextColor(AMBER[1], AMBER[2], AMBER[3])
    owner.label:SetJustifyH("CENTER")
    owner.label:SetJustifyV("TOP")
    owner.label:SetPoint("TOP", owner.edge, "BOTTOM", 0, -4)
    owner.label:SetText(buff.label)
end

-- Returns the cell's width and height for this icon size.
function hud.SizeGroupBuffLook(cell, size)
    local width, height, fontSize = cellSizeFor(size)
    if cell.size == size then return width, height end
    cell.size = size
    cell:SetSize(width, height)
    cell.edge:ClearAllPoints()
    cell.edge:SetPoint("TOP", cell, "TOP", 0, 0)
    cell.edge:SetSize(size, size)
    cell.label:SetFont(hud.fontFile, fontSize, "OUTLINE")
    cell.label:SetWidth(width)
    return width, height
end

-- An aura's container and the clip that shows only while the aura is absent (MissingAura.lua).
local function addContainer(cell, buff)
    local width, height = cellSizeFor(hud.combatReminderDefaultSize)
    local clip = CreateFrame("Frame", nil, cell, "DisableUntrustedLayoutScriptsTemplate")
    hud.ShowWhileAuraMissing(clip, cell, buff.key, buff.label, buff.unit == "boss" and "boss1" or "player", buff.auraSpellIDs, width, height)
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
    hud.CreateGroupBuffLook(cell, clip, buff)
    return cell
end

local function sizeCell(cell, size)
    local isSameSize = cell.size == size
    local width, height = hud.SizeGroupBuffLook(cell, size)
    if not isSameSize then hud.SetAuraContainerSize(cell, width, height) end
end

-- Lays out the row out of combat: one spot per counting buff (in edit mode every pick), in the order of the list.
-- Returns the row's width and height for MovableRow's ApplyLook. In a fight it waits for combat end.
local function layout(size)
    local width, height = cellSizeFor(size)
    if isInFight or InCombatLockdown() then
        isLayoutWaiting = true
        return math.max(frame:GetWidth(), width), math.max(frame:GetHeight(), height)
    end
    isLayoutWaiting = false
    local buffs
    local settings = hud.ReminderSettings()
    if frame.isEditing then
        buffs = {}
        hud.ShowOutOfCombatGroupBuffs(nil)
        local playerClass = select(2, UnitClass("player"))
        for _, buff in ipairs(hud.groupBuffs) do
            if not buff.isOutOfCombat and hud.IsCombatReminderChosen(settings, buff) and hud.IsCombatReminderForPlayer(buff, playerClass) then buffs[#buffs + 1] = buff end
        end
    else
        local roster, place = readRoster(), hud.CurrentPlace()
        buffs = hud.CountingGroupBuffs(settings, roster, place)
        hud.ShowOutOfCombatGroupBuffs(roster, place)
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
        -- In edit mode every pick shows as missing: without its group the container stays 1 px wide.
        hud.SetAuraContainerOn(cell, not frame.isEditing)
        shownCells[#shownCells + 1] = cell
        if buff.unit == "boss" then bossCells[#bossCells + 1] = cell end
        if buff.totemSlot then totemCells[#totemCells + 1] = cell end
    end
    -- A buff that does not count leaves the row, and its container stops.
    for key, cell in pairs(cells) do
        if not isCounting[key] then
            cell:Hide()
            hud.SetAuraContainerOn(cell, false)
        end
    end
    return math.max(1, #buffs) * width, height
end

local function isFighting()
    return isInFight or InCombatLockdown()
end

-- For edit mode with no in combat pick: the out of combat picks, else the first buffs of the list.
local function previewIcons(size)
    if #shownCells > 0 then return nil end
    local settings, playerClass, icons = hud.ReminderSettings(), select(2, UnitClass("player")), {}
    for _, buff in ipairs(hud.groupBuffs) do
        if #icons < 3 and hud.IsCombatReminderChosen(settings, buff) and hud.IsCombatReminderForPlayer(buff, playerClass) then
            icons[#icons + 1] = C_Spell.GetSpellTexture(buff.iconSpellID) or 134400
        end
    end
    for index = 1, #icons == 0 and 3 or 0 do icons[index] = C_Spell.GetSpellTexture(hud.groupBuffs[index].iconSpellID) or 134400 end
    return icons, size
end

-- The row hangs on the game's aura frames, which may refuse a move in a fight: SetReminderSetting saves a new place or size
-- and ApplyCombatReminders waits for combat end with it.
frame = hud.CreateMovableRow({ frameName = "ForeverHUDCombatReminders", pageName = "Group buffs",
    positionKey = "combatReminderPosition", sizeKey = "combatReminderSize", layoutContent = layout,
    minSize = hud.combatReminderMinSize, maxSize = hud.combatReminderMaxSize, defaultSize = hud.combatReminderDefaultSize,
    readSettings = function() return FikaHUDDB and hud.ReminderSettings() or {} end,
    saveSetting = function(key, value) hud.SetReminderSetting(key, value) end,
    isOn = function() return hud.ReminderSettings().isCombatReminderShown end, previewIcons = previewIcons,
    -- Clear of the consumable bar's default place, which can be 64 high.
    anchor = function(row) row:SetPoint("BOTTOM", ForeverHUDReminderBar, "TOP", 0, 140) end })

hud.SetCombatReminderSize = frame.SetRowSize

-- The next fight reads it.
function hud.SetCombatReminderDelay(seconds)
    hud.SetReminderSetting("combatReminderDelaySeconds", math.max(0, math.min(hud.combatReminderMaxDelaySeconds, math.floor(seconds + 0.5))))
end

local function isOn()
    return FikaHUDDB and hud.ReminderSettings().isCombatReminderShown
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
        frame:UnregisterEvent("PLAYER_UPDATE_RESTING")
        if not frame.isEditing then frame:Hide() end
        if isFighting() then
            if delayTimer then delayTimer:Cancel() end
            delayTimer = nil
            stopFightEvents()
        end
    else
        frame:RegisterEvent("GROUP_ROSTER_UPDATE")
        frame:RegisterEvent("PLAYER_ENTERING_WORLD")
        -- Into or out of a city or inn.
        frame:RegisterEvent("PLAYER_UPDATE_RESTING")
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
        -- Edit mode ends first, so the row it previewed is laid out again before the fight.
        frame.StopEditing()
        isInFight = true
        stopTimers()
        hud.PauseOutOfCombatGroupBuffs()
        if not isOn() or #shownCells == 0 then return end
        -- Shown before the lockdown; with a delay see-through until totems and debuffs had time to go up.
        local delaySeconds = hud.CombatReminderDelaySeconds(hud.ReminderSettings())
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
        if isLayoutWaiting then frame.ApplyLook() else hud.ResumeOutOfCombatGroupBuffs() end
    elseif event == "PLAYER_TOTEM_UPDATE" then
        updateTotemCells()
    elseif event == "ENCOUNTER_START" then
        showBossCellsForEncounter(true)
    elseif event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then
        showBossCellsForEncounter(C_InstanceEncounter.IsEncounterInProgress())
    elseif event == "ENCOUNTER_END" then
        showBossCellsForEncounter(false)
    elseif isFighting() then
        -- GROUP_ROSTER_UPDATE, PLAYER_ENTERING_WORLD or PLAYER_UPDATE_RESTING in a fight: noted, laid out at combat end.
        isLayoutWaiting = true
    elseif not rosterTimer then
        rosterTimer = C_Timer.NewTimer(hud.combatReminderRosterSeconds, function()
            rosterTimer = nil
            frame.ApplyLook()
        end)
    end
end)
