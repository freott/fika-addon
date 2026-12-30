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

-- Out of combat. The items in the bags that are not worn or drunk. nextCheck: seconds until the first buff of one runs out.
local function usableItems()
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

local function byGain(a, b)
    if a.gain ~= b.gain then return (a.gain or 0) > (b.gain or 0) end
    return a.item.itemID < b.item.itemID
end

-- The missing items of these monster types and kinds of zone, each once with its highest gain: { { item, gain }, ... }.
local function missingInSims(sims, typeNames)
    local itemByID, entryByID, missing = {}, {}, {}
    for _, item in ipairs(Fika.BiomeItemsForCharacter()) do itemByID[item.itemID] = item end
    for _, typeName in ipairs(typeNames) do
        for _, simmed in ipairs(sims[typeName] and sims[typeName].missing or {}) do
            local item, entry = itemByID[simmed.itemID], entryByID[simmed.itemID]
            if entry then
                entry.gain = math.max(entry.gain, simmed.gain)
            elseif not isOwned(item) then
                entry = { item = item, gain = simmed.gain }
                entryByID[simmed.itemID], missing[#missing + 1] = entry, entry
            end
        end
    end
    table.sort(missing, byGain)
    return missing
end

-- The rows when Fika Planner has sims for the character (sims: Fika.BiomeSimsForRaid): a boss has a row per monster type
-- (isSameBoss: not its first), entries have their gain, and what gives none is left out. Also a row's missing (missingInSims) and
-- typeName, for the planner. The last result: what the whole raid is missing.
function hud.BiomeSimRows(raid, open, sims)
    local usable, nextCheck = usableItems()
    local rows, hasEntries = {}, false
    local function addRow(row, typeNames, worksHere)
        row.entries, row.missing = {}, missingInSims(sims, typeNames)
        for _, entry in ipairs(usable) do
            local match = worksHere(entry.item)
            local gain = match and sims[match] and sims[match].gainByItem[entry.item.itemID]
            -- nil: not simmed, so it shows without a number.
            if match and gain ~= false then row.entries[#row.entries + 1] = { item = entry.item, count = entry.count, gain = gain or nil, match = match } end
        end
        table.sort(row.entries, byGain)
        row.missingCount = #row.missing
        hasEntries = hasEntries or row.entries[1] ~= nil
        if row.entries[1] or row.missing[1] then rows[#rows + 1] = row end
    end
    if open[1] then
        local allBosses = { name = "All bosses", places = {} }
        addRow(allBosses, raid.places, function(item) return hud.BiomePlaceMatch(item, raid) end)
        local places = {}
        for _, place in ipairs(raid.places) do
            local isShown = #missingInSims(sims, { place }) > 0
            if isShown then allBosses.typeName = allBosses.typeName or place end
            for _, entry in ipairs(allBosses.entries) do isShown = isShown or entry.match == place end
            if isShown then places[#places + 1] = place end
        end
        allBosses.places, allBosses.type = places, table.concat(places, ", ")
    end
    for _, boss in ipairs(open) do
        for _, monsterType in ipairs(boss.types) do
            local lastRow = rows[#rows]
            addRow({ boss = boss, name = boss.name, type = monsterType, typeName = monsterType, isSameBoss = lastRow ~= nil and lastRow.boss == boss }, { monsterType },
                function(item) return not hud.BiomePlaceMatch(item, raid) and item.against[monsterType] and monsterType or nil end)
        end
    end
    local typeNames = { unpack(raid.places) }
    for _, boss in ipairs(raid.bosses) do
        for _, monsterType in ipairs(boss.types) do typeNames[#typeNames + 1] = monsterType end
    end
    return rows, hasEntries, nextCheck, missingInSims(sims, typeNames)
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

-- The secure macro of an item's click. claimed: the slots the window's other items go in, so two clicked at once do not
-- take each other off. simmedSlot: the slot the item's gain is for (Fika.SimmedBiomeSlot), nil without sims.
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
