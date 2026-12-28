-- Biome items: gear, potions and flasks that are better against one monster type (Beast) or in one kind of zone (Forest).
-- Which of them help at the bosses a raid can pull now, what the bags hold of them and what the character lacks.
-- Read by the reminder (BiomeReminder.lua) and the page (BiomeItemsPage.lua). No frames here, so the offline test runs all of it.

local _, hud = ...

-- For the All bosses row, which has no portrait: the kind of zone.
hud.biomePlaceIcons = { Forest = "Spell_Nature_NatureTouchGrow", Mountains = "INV_Pick_02", Haunted = "Spell_Shadow_Haunting",
    Caves = "INV_Pick_02", Volcanic = "Spell_Fire_Volcano", Hyjal = "Spell_Nature_ResistNature" }

-- What a class hits with. A class with more than one kind of spec: by a talent only that spec has.
local classKinds = { WARRIOR = "physical", ROGUE = "physical", HUNTER = "physical", MAGE = "spell", WARLOCK = "spell", PRIEST = "spell" }
local talentKinds = {
    DRUID = { talentID = 17007, known = "physical", unknown = "spell" }, -- Leader of the Pack: feral
    SHAMAN = { talentID = 17364, known = "both", unknown = "spell" }, -- Stormstrike: enhancement
    PALADIN = { talentID = 1311606, known = "spell", unknown = "both" }, -- Holy Shock: holy
}

local function damageKind()
    local classFile = select(2, UnitClass("player"))
    local byTalent = talentKinds[classFile]
    if not byTalent then return classKinds[classFile] or "both" end
    local isKnown = C_SpellBook.IsSpellKnown(byTalent.talentID) or (IsPlayerSpell and IsPlayerSpell(byTalent.talentID))
    return isKnown and byTalent.known or byTalent.unknown
end

-- The items this character can use, best to get first: potions and flasks, then the lowest quality, then the most bonus.
local function amountOf(item)
    local best = 0
    for _, amount in pairs(item.against) do best = math.max(best, amount == true and 0 or amount) end
    return best
end

function hud.BiomeItemsForCharacter()
    local classFile, faction, kind = select(2, UnitClass("player")), UnitFactionGroup("player"), damageKind()
    local items, isAdded = {}, {}
    for _, item in ipairs(hud.biomeItems) do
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
        if amountOf(a) ~= amountOf(b) then return amountOf(a) > amountOf(b) end
        return a.name < b.name
    end)
    return items
end

-- The monster type or the kind of zone that makes the item work there, nil when nothing does. Without a boss: any of the raid's.
function hud.BiomePlaceMatch(item, raid)
    for _, place in ipairs(raid.places) do
        if item.against[place] then return place end
    end
end

function hud.BiomeMatch(item, raid, boss)
    for _, raidBoss in ipairs(boss and { boss } or raid.bosses) do
        for _, monsterType in ipairs(raidBoss.types) do
            if item.against[monsterType] then return monsterType end
        end
    end
    return hud.BiomePlaceMatch(item, raid)
end

-- "+24 AP" in a list, "+24 attack power" on the page.
function hud.BiomeBonusText(item, match, isLong)
    local amount = item.against[match]
    if item.bonus then
        return isLong and item.bonus or (item.bonus:gsub("attack power", "AP"):gsub("spell damage", "SP"):gsub("dodged or parried", "dodged"))
    end
    if amount == true then return "Proc" end
    local isSpell = item.kind == "spell"
    return "+" .. amount .. " " .. (isLong and (isSpell and "spell damage" or "attack power") or (isSpell and "SP" or "AP"))
end

-- Worn, in the bags, in the bank, or on you: the last flask just drunk is not missing. No aura read in a fight.
local function isOwned(item)
    if C_Item.IsEquippedItem(item.itemID) or C_Item.GetItemCount(item.itemID, true) > 0 then return true end
    return item.buffID ~= nil and not InCombatLockdown() and C_UnitAuras.GetPlayerAuraBySpellID(item.buffID) ~= nil
end

-- What the character lacks for a raid. The flasks do the same job, so one of them is enough.
function hud.MissingBiomeItems(raid)
    local missing, hasFlask = {}, false
    local items = hud.BiomeItemsForCharacter()
    for _, item in ipairs(items) do hasFlask = hasFlask or item.isFlask and isOwned(item) end
    for _, item in ipairs(items) do
        local match = hud.BiomeMatch(item, raid)
        if match and not isOwned(item) and not (item.isFlask and hasFlask) then missing[#missing + 1] = { item = item, match = match } end
    end
    return missing
end

-- The ones of them that work on one boss; all of them without a boss.
function hud.MissingBiomeItemsFor(boss, raid, missing)
    if not boss then return missing end
    local forBoss = {}
    for _, entry in ipairs(missing) do
        local match = hud.BiomeMatch(entry.item, raid, boss)
        if match then forBoss[#forBoss + 1] = { item = entry.item, match = match } end
    end
    return forBoss
end

function hud.BiomeRaidByMap(mapID)
    for _, raid in ipairs(hud.biomeRaids) do
        if raid.mapID == mapID then return raid end
    end
end

-- Encounter ids of the dead bosses. killed: the ones seen dying, which the raid lock may not have yet. A character that
-- joins a raid others started has no lock of its own until it accepts theirs: the game's own prompt lists that one by name.
function hud.DeadBiomeBosses(raid, difficultyID, killed)
    local dead = {}
    for _, boss in ipairs(raid.bosses) do
        if killed[boss.encounterID] or C_RaidLocks.IsEncounterComplete(raid.mapID, boss.encounterID, difficultyID) then dead[boss.encounterID] = true end
    end
    local _, _, encounterCount = GetInstanceLockTimeRemaining()
    for index = 1, encounterCount or 0 do
        local encounterName, _, isKilled = GetInstanceLockTimeRemainingEncounter(index)
        local boss = isKilled and hud.BiomeBossNamed(raid, encounterName)
        if boss then dead[boss.encounterID] = true end
    end
    return dead
end

-- The game's names are longer: "Kathris the Haunted".
function hud.BiomeBossNamed(raid, encounterName)
    for _, boss in ipairs(raid.bosses) do
        if encounterName and encounterName:find(boss.name, 1, true) then return boss end
    end
end

-- The living bosses the raid can walk to. A dead boss proves that every boss on the way to it is passed: a raid with the
-- Brooch of the Wardens takes the last bosses of The Barrow Deeps with some of the first five alive.
function hud.OpenBiomeBosses(raid, dead)
    local bossByID, isPassed = {}, {}
    for _, boss in ipairs(raid.bosses) do bossByID[boss.encounterID] = boss end
    local function pass(encounterID)
        if isPassed[encounterID] then return end
        isPassed[encounterID] = true
        for _, earlierID in ipairs(bossByID[encounterID].after) do pass(earlierID) end
    end
    for encounterID in pairs(dead) do pass(encounterID) end
    local open = {}
    for _, boss in ipairs(raid.bosses) do
        local isReachable = true
        for _, earlierID in ipairs(boss.after) do isReachable = isReachable and isPassed[earlierID] == true end
        if (isReachable or isPassed[boss.encounterID]) and not dead[boss.encounterID] then open[#open + 1] = boss end
    end
    return open
end

local function activeFlaskAura()
    for _, buffID in ipairs(hud.flaskBuffIDs) do
        local aura = C_UnitAuras.GetPlayerAuraBySpellID(buffID)
        if aura then return aura end
    end
end

-- Out of combat. The items in the bags that are not worn or drunk. nextCheck: seconds until the first buff of one runs out.
local function usableItems()
    local usable, nextCheck = {}, nil
    for _, item in ipairs(hud.BiomeItemsForCharacter()) do
        local count = C_Item.GetItemCount(item.itemID)
        if item.buffID and count > 0 then
            -- One flask at a time: any other flask that is on counts too.
            local aura = C_UnitAuras.GetPlayerAuraBySpellID(item.buffID) or item.isFlask and activeFlaskAura() or nil
            local expiresAt = aura and aura.expirationTime
            if expiresAt and not Fika.IsSecret(expiresAt) and expiresAt > 0 then
                local secondsLeft = math.max(0, expiresAt - GetTime())
                nextCheck = math.min(nextCheck or secondsLeft, secondsLeft)
            end
            if not aura then usable[#usable + 1] = { item = item, count = count } end
        elseif count > 0 and not C_Item.IsEquippedItem(item.itemID) then
            usable[#usable + 1] = { item = item }
        end
    end
    return usable, nextCheck
end

-- The reminder's rows: { boss (nil: all bosses), name, type, entries, missingCount }. hasEntries: there is something to click.
-- missing: hud.MissingBiomeItems of the raid.
function hud.BiomeRows(raid, open, missing)
    local usable, nextCheck = usableItems()
    local rows, hasEntries = {}, false
    local allBosses = { name = "All bosses", entries = {}, places = {}, missingCount = 0 }
    for _, entry in ipairs(usable) do
        local place = hud.BiomePlaceMatch(entry.item, raid)
        if place and #open > 0 then
            allBosses.entries[#allBosses.entries + 1] = entry
            if not tContains(allBosses.places, place) then allBosses.places[#allBosses.places + 1] = place end
        end
    end
    if allBosses.entries[1] then
        allBosses.type = table.concat(allBosses.places, ", ")
        rows[1], hasEntries = allBosses, true
    end
    for _, boss in ipairs(open) do
        local row = { boss = boss, name = boss.name, type = table.concat(boss.types, ", "), entries = {}, missingCount = #hud.MissingBiomeItemsFor(boss, raid, missing) }
        for _, entry in ipairs(usable) do
            if not hud.BiomePlaceMatch(entry.item, raid) and hud.BiomeMatch(entry.item, raid, boss) then
                row.entries[#row.entries + 1] = entry
                hasEntries = true
            end
        end
        if row.entries[1] or row.missingCount > 0 then rows[#rows + 1] = row end
    end
    return rows, hasEntries, nextCheck
end

-- Two rings, trinkets and one-handers go in two slots. The game always takes the first, so a second biome trinket would
-- take the first one off again.
local slotPairs = { finger = { 11, 12 }, trinket = { 13, 14 }, oneHand = { 16, 17 }, mainHand = { 16 } }

local function isWornBiomeItem(slot, raid, open)
    local wornID = GetInventoryItemID("player", slot)
    for _, item in ipairs(wornID and hud.biomeItems or {}) do
        if item.itemID == wornID then
            for _, boss in ipairs(open) do
                if hud.BiomeMatch(item, raid, boss) then return true end
            end
        end
    end
    return false
end

-- The secure macro of an item's click. claimed: the slots the window's other items go in, so two clicked at once do not
-- take each other off.
function hud.BiomeItemMacro(item, raid, open, claimed)
    if not item.slot then return "/use item:" .. item.itemID end
    local pair = slotPairs[item.slot]
    if not pair then return "/equip item:" .. item.itemID end
    local function isTaken(slot) return claimed[slot] or isWornBiomeItem(slot, raid, open) end
    local slot = pair[1]
    if pair[2] and isTaken(pair[1]) and not isTaken(pair[2]) then
        local offHandID = item.slot == "oneHand" and GetInventoryItemID("player", 17)
        -- An off hand without a weapon: this character has a shield there, or does not dual wield.
        if item.slot ~= "oneHand" or offHandID and select(6, C_Item.GetItemInfoInstant(offHandID)) == Enum.ItemClass.Weapon then slot = pair[2] end
    end
    claimed[slot] = true
    return "/equipslot " .. slot .. " item:" .. item.itemID
end
