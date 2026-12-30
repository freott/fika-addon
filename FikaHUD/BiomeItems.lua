-- Biome items: gear, potions and flasks that are better against one monster type (Beast) or in one kind of zone (Forest).
-- Which of them help at the bosses a raid can pull now, what the bags hold of them and what the character lacks.
-- Read by the reminder (BiomeReminder.lua) and the page (BiomeItemsPage.lua). No frames here, so the offline test runs all of it.

local _, hud = ...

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

-- "+24 attack power".
function hud.BiomeBonusText(item, match)
    if item.bonus then return item.bonus end
    local amount = item.against[match]
    if amount == true then return "Proc" end
    return "+" .. amount .. " " .. (item.kind == "spell" and "spell damage" or "attack power")
end

-- Worn, in the bags, in the bank, or on you: the last flask just drunk is not missing. No aura read in a fight.
local function isOwned(item)
    if C_Item.IsEquippedItem(item.itemID) or C_Item.GetItemCount(item.itemID, true) > 0 then return true end
    return item.buffID ~= nil and not InCombatLockdown() and C_UnitAuras.GetPlayerAuraBySpellID(item.buffID) ~= nil
end

-- What the character lacks for a raid. The flasks do the same job, so one of them is enough.
function hud.MissingBiomeItems(raid)
    local missing, hasFlask = {}, false
    local items = Fika.BiomeItemsForCharacter()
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
    for _, raid in ipairs(Fika.biomeRaids) do
        if raid.mapID == mapID then return raid end
    end
end

local SECONDS_PER_WEEK = 7 * 86400

-- Encounter ids of the dead bosses. killedAt: the time() of each kill seen, by encounter id. The raid lock knows the others,
-- by name. A character that joins a raid others started has no lock until it accepts theirs: the game's prompt lists that one.
function hud.DeadBiomeBosses(raid, killedAt)
    local dead = {}
    -- The call can answer nothing for a moment: then the kills of the last seven days count.
    local weekStart = time() + (C_DateAndTime.GetSecondsUntilWeeklyReset() or 0) - SECONDS_PER_WEEK
    for _, boss in ipairs(raid.bosses) do
        if (killedAt[boss.encounterID] or 0) > weekStart then dead[boss.encounterID] = true end
    end
    local function addKilled(encounterName, _, isKilled)
        local boss = isKilled and hud.BiomeBossNamed(raid, encounterName)
        if boss then dead[boss.encounterID] = true end
    end
    for lockIndex = 1, GetNumSavedInstances() do
        local _, _, _, _, isLocked, isExtended, _, _, _, _, encounterCount, _, _, mapID = GetSavedInstanceInfo(lockIndex)
        if (isLocked or isExtended) and mapID == raid.mapID then
            for index = 1, encounterCount do addKilled(GetSavedInstanceEncounterInfo(lockIndex, index)) end
        end
    end
    local _, _, promptEncounterCount = GetInstanceLockTimeRemaining()
    for index = 1, promptEncounterCount or 0 do addKilled(GetInstanceLockTimeRemainingEncounter(index)) end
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
    for _, buffID in ipairs(Fika.flaskBuffIDs) do
        local aura = C_UnitAuras.GetPlayerAuraBySpellID(buffID)
        if aura then return aura end
    end
end

-- The open bosses that stand in an area, all of them when none does. pulledAreas: the area each boss was pulled in, by
-- encounter id, in the game's language. It wins over the raid's list, which is English and from one source.
function hud.BiomeBossesInArea(open, areaName, pulledAreas)
    local inArea = {}
    for _, boss in ipairs(open) do
        if (pulledAreas[boss.encounterID] or boss.area) == areaName then inArea[#inArea + 1] = boss end
    end
    return inArea[1] and inArea or open, inArea[1] ~= nil
end

-- Slaying potions last 5 minutes: they are drunk for one boss.
function hud.IsSlayingPotion(item) return item.buffID ~= nil and not item.isFlask end

-- Out of combat. The items in the bags that are not worn or drunk. nextCheck: seconds until the first buff of one runs out.
function hud.UsableBiomeItems()
    local usable, nextCheck = {}, nil
    for _, item in ipairs(Fika.BiomeItemsForCharacter()) do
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

-- Slaying potions first, then the highest DPS. order: the place in hud.UsableBiomeItems.
local function isUsedBefore(a, b)
    local isPotionA, isPotionB = hud.IsSlayingPotion(a.item), hud.IsSlayingPotion(b.item)
    if isPotionA ~= isPotionB then return isPotionA end
    if a.gain ~= b.gain then return (a.gain or 0) > (b.gain or 0) end
    return a.order < b.order
end

-- What to use on a boss, a row per monster type that has something: { boss, type, entries }. An item for the kind of zone
-- helps on every type, so it stands in the row of the first type only. usable: hud.UsableBiomeItems. sims: Fika.BiomeSimsForRaid, nil without:
-- with them an entry has its gain, and an item that gives none is left out.
function hud.BiomeBossRows(raid, boss, usable, sims)
    local rows = {}
    for typeIndex, monsterType in ipairs(boss.types) do
        local entries = {}
        for order, entry in ipairs(usable) do
            local match = hud.BiomePlaceMatch(entry.item, raid)
            if match then
                match = typeIndex == 1 and match or nil
            elseif entry.item.against[monsterType] then
                match = monsterType
            end
            local gain = match and sims and sims[match] and sims[match].gainByItem[entry.item.itemID]
            -- nil: not simmed, so it shows without a number.
            if match and gain ~= false then entries[#entries + 1] = { item = entry.item, count = entry.count, gain = gain or nil, order = order } end
        end
        table.sort(entries, isUsedBefore)
        if entries[1] then rows[#rows + 1] = { boss = boss, type = monsterType, entries = entries } end
    end
    -- The type with the potion or the best item first.
    table.sort(rows, function(a, b) return isUsedBefore(a.entries[1], b.entries[1]) end)
    return rows
end

-- The rows of one boss as one list: each item once, with its highest gain.
function hud.JoinBiomeRows(rows)
    local entries, entryByItem = {}, {}
    for _, row in ipairs(rows) do
        for _, entry in ipairs(row.entries) do
            local known = entryByItem[entry.item]
            if not known then
                known = { item = entry.item, count = entry.count, gain = entry.gain, order = entry.order }
                entryByItem[entry.item], entries[#entries + 1] = known, known
            elseif entry.gain and entry.gain > (known.gain or 0) then
                known.gain = entry.gain
            end
        end
    end
    table.sort(entries, isUsedBefore)
    return entries
end

-- Two rings, trinkets and one-handers go in two slots. The game always takes the first, so a second biome trinket would
-- take the first one off again.
local slotPairs = { finger = { 11, 12 }, trinket = { 13, 14 }, oneHand = { 16, 17 }, mainHand = { 16 } }

local function isWornBiomeItem(slot, raid, open)
    local wornID = GetInventoryItemID("player", slot)
    for _, item in ipairs(wornID and Fika.biomeItems or {}) do
        if item.itemID == wornID then
            for _, boss in ipairs(open) do
                if hud.BiomeMatch(item, raid, boss) then return true end
            end
        end
    end
    return false
end

-- The secure macro of an item's click. claimed: the slots the other items on screen go in, so two clicked one after the
-- other do not take each other off. simmedSlot: the slot the item's gain is for (Fika.SimmedBiomeSlot), nil without sims.
function hud.BiomeItemMacro(item, raid, open, claimed, simmedSlot)
    if not item.slot then return "/use item:" .. item.itemID end
    local pair = slotPairs[item.slot]
    if not pair then return "/equip item:" .. item.itemID end
    if simmedSlot and simmedSlot == pair[2] then pair = { pair[2], pair[1] } end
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
