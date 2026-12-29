-- Buff reminder logic (the page Your buffs): one icon per slot whose buff is missing or running low and that the player can fill.
-- No frames here, so the offline test can run all of it.

local _, hud = ...
-- The font of every Fika HUD text.
hud.fontFile = Fika.Style.fontFiles.regular
local data = hud.reminderData
for itemID, item in pairs(Fika.weaponBuffs) do data.items[itemID] = item end

hud.reminderMinSnoozeMinutes, hud.reminderMaxSnoozeMinutes, hud.reminderSnoozeStepMinutes = 5, 120, 5
-- Where Your buffs and Group buffs show, in the order of the Show in rows. Never in a city or inn.
hud.places = { { key = "solo", label = "Solo" }, { key = "party", label = "Party" }, { key = "raid", label = "Raid" },
    { key = "battleground", label = "Battlegrounds" } }
-- The stops of a place's slider: a buff with this many seconds left or less counts as missing. 0: only when gone.
hud.warningSecondsStops = { 0, 30, 60, 120, 180, 240, 300, 360, 480, 600 }

-- Out of combat. The place now, nil in a city or inn.
function hud.CurrentPlace()
    if IsResting() then return nil end
    local _, instanceType = IsInInstance()
    if instanceType == "pvp" then return "battleground" end
    if IsInRaid() then return "raid" end
    if IsInGroup() then return "party" end
    return "solo"
end

-- A buff that lasts 10 minutes would show nearly always at 8 or 10 minutes: half its time at most.
function hud.WarningSecondsFor(placeSeconds, duration)
    return duration and duration > 0 and math.min(placeSeconds, duration / 2) or placeSeconds
end

function hud.WarningSecondsText(seconds)
    if seconds == 0 then return "only when gone" end
    return "under " .. (seconds < 60 and seconds .. " s" or seconds / 60 .. " min")
end

local function placeSecondsFor(state, settings)
    return state.place and settings.reminderWarningSeconds[state.place] or 0
end
-- About 2 minutes of fighting: a 20 to 30% poison on a weapon that hits every 1.5 to 2 seconds.
hud.reminderWarningCharges = 20

-- What sits on a weapon gets a place in a fight only when it can run out before the fight ends: its empty spot takes clicks.
hud.reminderFightSeconds = 10 * 60
hud.reminderFightCharges = 60

-- The old switches, the same for every character. They say what a chip shows until the player clicks it.
local kindSettings = { food = "isReminderFoodOn", elixir = "isReminderBuffsOn", stone = "isReminderStonesOn",
    poison = "isReminderStonesOn", imbue = "isReminderImbuesOn", classBuff = "isReminderClassBuffsOn", pet = "isReminderPetOn",
    healthstone = "isReminderHealthstoneOn", firestone = "isReminderFirestoneOn", manaGem = "isReminderManaGemsOn",
    ammo = "isReminderAmmoOn" }

local defaults = { isReminderShown = true, isReminderFoodOn = true, isReminderBuffsOn = true,
    isReminderStonesOn = true, isReminderImbuesOn = true, isReminderClassBuffsOn = true,
    isReminderPetOn = true, isReminderHealthstoneOn = true, isReminderFirestoneOn = true, isReminderManaGemsOn = true, isPetStatusOn = true,
    isReminderAmmoOn = true, isConsumableBarShown = true, isBiomeReminderShown = true, isCombatReminderShown = false, isReminderInCombat = true, isReminderForMembers = true }
local movedKeys = { "isReminderShown", "reminderWhere", "isReminderFoodOn", "isReminderBuffsOn", "isReminderStonesOn",
    "isReminderExpiringOn", "reminderPosition", "reminderSnoozes" }

-- Old saves have one of three places (reminderWhere) and a switch for the time left (30 seconds, 6 minutes in a raid).
local function takeOverOldPlaces(settings)
    if settings.reminderWhere ~= nil then
        local isAnywhere = settings.reminderWhere ~= "dungeonsOnly"
        settings.reminderPlaces = { solo = isAnywhere, party = true, raid = true, battleground = isAnywhere }
    end
    if settings.isReminderExpiringOn ~= nil then
        settings.reminderWarningSeconds = settings.isReminderExpiringOn and { solo = 30, party = 30, raid = 360, battleground = 30 }
            or { solo = 0, party = 0, raid = 0, battleground = 0 }
    end
    settings.reminderWhere, settings.isReminderExpiringOn = nil, nil
end

-- Old saves keep the reminder settings in FikaPlannerDB.settings, so they are copied over once.
-- At PLAYER_LOGIN the saved data of both addons is loaded, whichever addon loads first.
-- EUITweaksDB: this addon was once called EUI Tweaks; update-addon.ps1 copies that saved file to ForeverHUD.lua.
function hud.LoadReminderSettings()
    FikaHUDDB = Fika.TakeOverOldData(FikaHUDDB, "ForeverHUD", { "ForeverHUDDB", "EUITweaksDB" })
    local plannerSettings = FikaPlannerDB and FikaPlannerDB.settings
    if FikaHUDDB.isReminderShown == nil and plannerSettings and plannerSettings.isReminderShown ~= nil then
        for _, key in ipairs(movedKeys) do FikaHUDDB[key] = plannerSettings[key] end
    end
    FikaHUDDB.reminderSnoozes = FikaHUDDB.reminderSnoozes or {}
    FikaHUDDB.reminderSlotChoices = FikaHUDDB.reminderSlotChoices or {}
    FikaHUDDB.combatReminderChoices = FikaHUDDB.combatReminderChoices or {}
    FikaHUDDB.reminderSettings = FikaHUDDB.reminderSettings or {}
    -- Set at every login: the slider saves per character, so this shared value is only ever the default.
    FikaHUDDB.reminderSnoozeMinutes = 30
    -- Old saves had raid only, or also a party with isCombatReminderInParty.
    if not FikaHUDDB.combatReminderPlaces then
        local isOldSave = FikaHUDDB.isCombatReminderInParty ~= nil
        FikaHUDDB.combatReminderPlaces = { raid = true, party = not isOldSave or FikaHUDDB.isCombatReminderInParty }
        FikaHUDDB.isCombatReminderInParty = nil
    end
    takeOverOldPlaces(FikaHUDDB)
    for _, characterSettings in pairs(FikaHUDDB.reminderSettings) do takeOverOldPlaces(characterSettings) end
    FikaHUDDB.reminderPlaces = FikaHUDDB.reminderPlaces or { solo = true, party = true, raid = true, battleground = true }
    -- In a raid a buff that runs out mid-pull costs the whole fight, so it warns before the next pull.
    FikaHUDDB.reminderWarningSeconds = FikaHUDDB.reminderWarningSeconds or { solo = 30, party = 30, raid = 360, battleground = 30 }
    FikaHUDDB.combatReminderWarningSeconds = FikaHUDDB.combatReminderWarningSeconds or { solo = 30, party = 30, raid = 360, battleground = 30 }
    for key, value in pairs(defaults) do
        if FikaHUDDB[key] == nil then FikaHUDDB[key] = value end
    end
end

-- The settings of Your buffs, Group buffs and Biome items, per character. A character that never changed one has the value every
-- character shared before.
local groupBuffKeys = { isCombatReminderShown = true, combatReminderPlaces = true, combatReminderWarningSeconds = true,
    combatReminderDelaySeconds = true, combatReminderPosition = true, combatReminderSize = true }
local characterKeys = { isReminderShown = true, reminderPlaces = true, reminderWarningSeconds = true, isReminderInCombat = true, isReminderForMembers = true, reminderPosition = true,
    reminderSnoozeMinutes = true, reminderSnoozes = true, isBiomeReminderShown = true, biomeReminderPosition = true, biomeReminderHiddenMap = true, biomeBossKilledAt = true }
for key in pairs(groupBuffKeys) do characterKeys[key] = true end

local function ownReminderSettings()
    local guid = UnitGUID("player") or "player"
    FikaHUDDB.reminderSettings[guid] = FikaHUDDB.reminderSettings[guid] or {}
    return FikaHUDDB.reminderSettings[guid]
end

function hud.SetReminderSetting(key, value)
    ownReminderSettings()[key] = value
    if groupBuffKeys[key] then hud.ApplyCombatReminders()
    elseif key == "isBiomeReminderShown" then hud.ApplyBiomeReminder()
    elseif key ~= "biomeReminderPosition" and key ~= "biomeReminderHiddenMap" and key ~= "biomeBossKilledAt" then hud.RequestReminderRefresh() end
end

-- One place's value in a setting that has one per place (reminderPlaces, reminderWarningSeconds and Group buffs' own two).
function hud.SetReminderPlaceSetting(key, placeKey, value)
    local values = CopyTable(hud.ReminderSettings()[key])
    values[placeKey] = value
    hud.SetReminderSetting(key, values)
end

-- The settings as this character has them, to read only.
function hud.ReminderSettings()
    local own = FikaHUDDB.reminderSettings[UnitGUID("player") or "player"] or {}
    return setmetatable({}, { __index = function(_, key)
        if characterKeys[key] and own[key] ~= nil then return own[key] end
        return FikaHUDDB[key]
    end })
end

-- A slot chip on the settings page, per character: true or false once the player clicked it, else its default.
function hud.IsReminderSlotChosen(settings, slot)
    local choice = ((settings.reminderSlotChoices or {})[UnitGUID("player") or "player"] or {})[slot.key]
    if choice ~= nil then return choice end
    local isOwnClassBuff = data.classBuffCasters[slot.key] == select(2, UnitClass("player"))
    local kind = slot.key == "food" and "food" or isOwnClassBuff and "classBuff" or slot.itemKind == "selfBuff" and "classBuff" or slot.itemKind or "elixir"
    return not slot.isOffByDefault and settings[kindSettings[kind]] ~= false
end

function hud.SetReminderSlotChosen(slot, isChosen)
    local guid = UnitGUID("player") or "player"
    FikaHUDDB.reminderSlotChoices[guid] = FikaHUDDB.reminderSlotChoices[guid] or {}
    FikaHUDDB.reminderSlotChoices[guid][slot.key] = isChosen
    hud.RequestReminderRefresh()
end

local poisonByEnchantID, imbueByEnchantID, isPetDead, hadPetAtPull = {}, {}, false, false
for _, item in pairs(data.items) do
    if item.kind == "poison" then poisonByEnchantID[item.enchantID] = item end
end
for _, imbue in pairs(data.imbues) do imbueByEnchantID[imbue.enchantID] = imbue end

-- Whether a slot that shows whatever the Show in setting says (anyPlace) is for this character's class.
function hud.HasAnyPlaceSlot()
    local classFile = select(2, UnitClass("player"))
    for _, slot in ipairs(data.slots) do
        if slot.anyPlace and slot.classFile == classFile then return true end
    end
    return false
end

-- The ammo in the ammo slot (its count is every one of it in the bags) and the ammo bags: a quiver is bag family 1,
-- an ammo pouch 2. capacity: what the ammo bags hold; room: how many more of this ammo fit in them.
function hud.ReadAmmo(slot)
    local ammoSlot = INVSLOT_AMMO or 0
    local itemID = GetInventoryItemID("player", ammoSlot)
    local ammo = { itemID = itemID, count = itemID and GetInventoryItemCount("player", ammoSlot) or 0, capacity = 0, room = 0 }
    for bag = 1, NUM_BAG_SLOTS do
        local _, bagFamily = C_Container.GetContainerNumFreeSlots(bag)
        if (bagFamily or 0) % 4 > 0 then
            for bagSlot = 1, C_Container.GetContainerNumSlots(bag) do
                ammo.capacity = ammo.capacity + slot.stackSize
                local info = C_Container.GetContainerItemInfo(bag, bagSlot)
                if not info then
                    ammo.room = ammo.room + slot.stackSize
                elseif info.itemID == itemID then
                    ammo.room = ammo.room + math.max(0, slot.stackSize - (info.stackCount or 0))
                end
            end
        end
    end
    return ammo
end

-- The spell an item casts when used, once the game has loaded the item. For scrolls and elixirs it is the buff itself.
-- Each item is asked for once: its GET_ITEM_INFO_RECEIVED refreshes the bar, which must not ask again.
local itemSpellIDs, requestedItemIDs = {}, {}
local function itemSpellID(itemID)
    if not itemSpellIDs[itemID] then
        local _, spellID = C_Item.GetItemSpell(itemID)
        itemSpellIDs[itemID] = spellID
        if not spellID and not requestedItemIDs[itemID] then
            requestedItemIDs[itemID] = true
            C_Item.RequestLoadItemDataByID(itemID)
        end
    end
    return itemSpellIDs[itemID]
end

-- Stats a scroll gives, by the word a buff's tooltip uses: "Intellect increased by 12".
local scrollStatSlots = { Strength = "strength", Agility = "agility", Stamina = "stamina", Intellect = "intellect", Spirit = "spirit",
    Armor = "armor" }

-- The time a weapon tooltip shows: "2 hours", "1 hour", "13 min", "45 sec". Rounded down, so the next check comes
-- early and reads it again.
local unitSeconds = { hour = 3600, hours = 3600, min = 60, sec = 1 }
local function firestoneSeconds(timeText)
    local amount, unit = timeText:match("^(%d+) (%a+)")
    return amount and unitSeconds[unit] and tonumber(amount) * unitSeconds[unit] or math.huge
end

-- The highest rank in your spellbook, the one to cast; nil when you know none. A higher rank can take the lower one's place
-- in the spellbook (the paladin Auras), so rank 1 alone does not say whether you know a spell.
function hud.TopRankSpellID(spellID)
    local rankIDs = data.buffRankSpellIDs[spellID] or { spellID }
    for index = #rankIDs, 1, -1 do
        if C_SpellBook.IsSpellKnown(rankIDs[index]) or (IsPlayerSpell and IsPlayerSpell(rankIDs[index])) then return rankIDs[index] end
    end
end

-- How many of each reminder item are in the bags (not the bank).
function hud.ReminderBagCounts()
    local bagCounts = {}
    for itemID in pairs(data.items) do bagCounts[itemID] = C_Item.GetItemCount(itemID) end
    return bagCounts
end

-- The stones, oils, poisons and imbues on the weapons, by slot key; nil when a value is secret. Weapon enchants are read per enchant id: an imbue or a
-- poison sits beside a stone on the same weapon, so only the enchant id tells them apart.
function hud.ReadWeaponBuffs()
    local weapons = { secondsLeft = {}, charges = {}, stonePlaceTaken = {} }
    local function record(slotKey, enchant)
        weapons.secondsLeft[slotKey] = math.max(weapons.secondsLeft[slotKey] or 0, enchant.timeLeft / 1000)
    end
    for hand, weaponSlot in pairs({ mainHand = Enum.WeaponSlot.MainHand, offHand = Enum.WeaponSlot.OffHand }) do
        for _, enchant in ipairs(C_Item.GetWeaponEnchantInfo(weaponSlot) or {}) do
            if Fika.IsSecret(enchant.hasEnchant) or Fika.IsSecret(enchant.enchantID) or Fika.IsSecret(enchant.timeLeft) or Fika.IsSecret(enchant.charges) then return nil end
            local poison = enchant.hasEnchant and poisonByEnchantID[enchant.enchantID]
            if enchant.hasEnchant and imbueByEnchantID[enchant.enchantID] then
                record(hand .. "Imbue", enchant)
            elseif enchant.hasEnchant and data.stoneEnchantIDs[enchant.enchantID] then
                record(hand .. "Stone", enchant)
            elseif poison then
                record(hand .. "Poison", enchant)
                if poison.charges > 0 then weapons.charges[hand .. "Poison"] = enchant.charges end
                if poison.replacesStone then weapons.stonePlaceTaken[hand] = true end
            end
        end
    end
    return weapons
end

-- Call it out of combat only. nil when a value is secret.
function hud.ReadReminderState(bagCounts)
    local now = GetTime()
    local state = { slotSecondsLeft = {}, slotCharges = {}, isEating = false, weaponSubclasses = {}, stonePlaceTaken = {},
        classFile = select(2, UnitClass("player")), knownImbues = {}, classBuffSlots = {}, knownClassBuffSlots = {},
        classBuffSecondsLeft = {}, knownSelfBuffs = {}, selfBuffOn = {}, selfBuffsFromOthers = {}, lastSelfBuffs = {}, otherBuffAmounts = {}, knownSummons = {},
        slotDurations = {}, classBuffDurations = {}, classBuffAuraIDs = {}, place = hud.CurrentPlace() }
    if state.classFile == "SHAMAN" then
        for spellID in pairs(data.imbues) do
            if C_SpellBook.IsSpellKnown(spellID) then state.knownImbues[spellID] = true end
        end
    end
    local function record(slotKey, secondsLeft, duration)
        local known = state.slotSecondsLeft[slotKey]
        if not known or secondsLeft > known then state.slotSecondsLeft[slotKey], state.slotDurations[slotKey] = secondsLeft, duration end
    end
    local function recordClassBuff(slotKey, secondsLeft, aura)
        state.classBuffSlots[slotKey] = true
        -- Found by name, so it can be a spell the data has no id of; FightIcons gives the id to the game's aura container.
        state.classBuffAuraIDs[slotKey] = state.classBuffAuraIDs[slotKey] or {}
        table.insert(state.classBuffAuraIDs[slotKey], aura.spellId)
        if secondsLeft > (state.classBuffSecondsLeft[slotKey] or 0) then
            state.classBuffSecondsLeft[slotKey], state.classBuffDurations[slotKey] = secondsLeft, aura.duration
        end
    end
    local function auraSecondsLeft(aura)
        if Fika.IsSecret(aura.expirationTime) or Fika.IsSecret(aura.duration) or Fika.IsSecret(aura.spellId) then return nil end
        return aura.expirationTime == 0 and math.huge or aura.expirationTime - now
    end
    local itemBuffSpellIDs = {}
    for itemID, item in pairs(data.items) do
        local isBuff = item.kind == "scroll" or item.kind == "elixir" or item.kind == "flask"
        if isBuff or (item.kind == "food" and (bagCounts[itemID] or 0) > 0) then
            local spellID = itemSpellID(itemID)
            if spellID and isBuff then itemBuffSpellIDs[spellID] = true end
            local aura = spellID and C_UnitAuras.GetPlayerAuraBySpellID(spellID)
            if aura then
                local secondsLeft = auraSecondsLeft(aura)
                if not secondsLeft then return nil end
                -- A food's own spell is the eating aura; the buff comes after, as Well Fed.
                if isBuff then record(item.slot, secondsLeft, aura.duration) else state.isEating = true end
            end
        end
    end
    local wellFedName = C_Spell.GetSpellName(data.wellFedSpellID)
    local wellFed = wellFedName and C_UnitAuras.GetAuraDataBySpellName("player", wellFedName, "HELPFUL")
    if wellFed then
        local secondsLeft = auraSecondsLeft(wellFed)
        if not secondsLeft then return nil end
        record("food", secondsLeft, wellFed.duration)
    end
    -- Any other buff of a scroll's stat (a camp's Incense Candle, a class buff): the biggest amount per stat.
    for index = 1, 40 do
        -- Where auras are secret, this call errors for addon code instead of returning secret values.
        local isRead, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", index, "HELPFUL")
        if not isRead then return nil end
        if not aura then break end
        if Fika.IsSecret(aura.spellId) or Fika.IsSecret(aura.auraInstanceID) then return nil end
        local tooltip = not itemBuffSpellIDs[aura.spellId] and C_TooltipInfo.GetUnitBuffByAuraInstanceID("player", aura.auraInstanceID)
        for _, line in ipairs(tooltip and tooltip.lines or {}) do
            for statName, amount in (line.leftText or ""):gmatch("(%a+) increased by (%d+)") do
                local slotKey = scrollStatSlots[statName]
                if slotKey then state.otherBuffAmounts[slotKey] = math.max(state.otherBuffAmounts[slotKey] or 0, tonumber(amount)) end
            end
        end
    end
    for slotKey, spellIDs in pairs(data.classBuffSpellIDs) do
        for _, spellID in ipairs(spellIDs) do
            local name = C_Spell.GetSpellName(spellID)
            local aura = name and C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL")
            if aura then
                local secondsLeft = auraSecondsLeft(aura)
                if not secondsLeft then return nil end
                recordClassBuff(slotKey, secondsLeft, aura)
            end
            if hud.TopRankSpellID(spellID) then state.knownClassBuffSlots[slotKey] = true end
        end
    end
    -- Self buffs are checked by name, so every rank counts. The one on last is remembered per character for a slot
    -- that remembersLast.
    if FikaHUDDB then
        FikaHUDDB.lastSelfBuffs = FikaHUDDB.lastSelfBuffs or {}
        local guid = UnitGUID("player") or "player"
        FikaHUDDB.lastSelfBuffs[guid] = FikaHUDDB.lastSelfBuffs[guid] or {}
        state.lastSelfBuffs = FikaHUDDB.lastSelfBuffs[guid]
        state.reminderPicks = (FikaHUDDB.reminderPicks or {})[guid]
    end
    local _, instanceType = IsInInstance()
    state.isInInstance = instanceType == "party" or instanceType == "raid"
    state.isInRaid = instanceType == "raid"
    for _, slot in ipairs(data.slots) do
        if slot.buffSpellID then
            local aura = C_UnitAuras.GetPlayerAuraBySpellID(slot.buffSpellID)
            if aura then
                local secondsLeft = auraSecondsLeft(aura)
                if not secondsLeft then return nil end
                record(slot.key, secondsLeft, aura.duration)
            end
        end
        if slot.itemKind == "selfBuff" and slot.classFile == state.classFile then
            local countedIDs, castIDOfGreater = {}, {}
            for _, spellID in ipairs(slot.castSpellIDs) do
                countedIDs[#countedIDs + 1] = spellID
                local greaterID = (slot.greaterSpellIDs or {})[spellID]
                if greaterID then countedIDs[#countedIDs + 1], castIDOfGreater[greaterID] = greaterID, spellID end
            end
            for _, spellID in ipairs(slot.alsoCountSpellIDs or {}) do countedIDs[#countedIDs + 1] = spellID end
            for _, spellID in ipairs(countedIDs) do
                local name = C_Spell.GetSpellName(spellID)
                local castID = castIDOfGreater[spellID] or spellID
                local aura = name and C_UnitAuras.GetAuraDataBySpellName("player", name, slot.isCastByYou and "HELPFUL|PLAYER" or "HELPFUL")
                if aura then
                    local secondsLeft = auraSecondsLeft(aura)
                    if not secondsLeft then return nil end
                    recordClassBuff(slot.key, secondsLeft, aura)
                    state.selfBuffOn[slot.key] = state.selfBuffOn[slot.key] or castID
                elseif name and slot.isCastByYou and C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL") then
                    state.selfBuffsFromOthers[castID] = true
                end
            end
            for _, spellID in ipairs(slot.castSpellIDs) do
                if hud.TopRankSpellID(spellID) then state.knownSelfBuffs[spellID] = true end
            end
            if slot.notWhileMounted then state.isMounted = IsMounted() or UnitOnTaxi("player") end
            local onID = state.selfBuffOn[slot.key]
            if slot.remembersLast and onID and tContains(slot.castSpellIDs, onID) then state.lastSelfBuffs[slot.key] = onID end
        elseif slot.itemKind == "pet" and slot.classFile == state.classFile then
            -- A demon that dies is gone at once; UnitIsDead covers one still lying there. On a mount or a flight the
            -- warlock does not summon.
            state.hasPet = UnitExists("pet") and not UnitIsDead("pet")
            state.isMounted = IsMounted() or UnitOnTaxi("player")
            state.soulShards = slot.shardItemID and C_Item.GetItemCount(slot.shardItemID) or 0
            -- A dead pet's body goes after a while, and it still needs a revive.
            if state.hasPet then isPetDead = false elseif UnitExists("pet") or hadPetAtPull then isPetDead = true end
            hadPetAtPull = false
            state.isPetDead = isPetDead
            for _, talentID in ipairs(slot.noPetTalentIDs or {}) do
                if C_SpellBook.IsSpellKnown(talentID) or (IsPlayerSpell and IsPlayerSpell(talentID)) then state.isSacrificed = true end
            end
            for _, spellID in ipairs(slot.castSpellIDs) do
                if C_SpellBook.IsSpellKnown(spellID) or (IsPlayerSpell and IsPlayerSpell(spellID)) then
                    state.knownSummons[spellID] = true
                end
            end
            for _, spellID in ipairs(slot.sacrificeSpellIDs) do
                local name = C_Spell.GetSpellName(spellID)
                if name and C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL") then state.isSacrificed = true end
            end
            local outID = state.hasPet and slot.families[UnitCreatureFamily("pet") or ""]
            if outID then state.lastSelfBuffs[slot.key] = outID end
        elseif slot.itemKind == "healthstone" and slot.classFile == state.classFile then
            -- The highest rank known, and the highest rank in the bags (0: none).
            state.isMounted = IsMounted() or UnitOnTaxi("player")
            state.soulShards = C_Item.GetItemCount(slot.shardItemID)
            state.healthstoneKnownRank, state.healthstoneBagRank = 0, 0
            for rank, entry in ipairs(slot.ranks) do
                if C_SpellBook.IsSpellKnown(entry.spellID) or (IsPlayerSpell and IsPlayerSpell(entry.spellID)) then
                    state.healthstoneKnownRank = rank
                end
                for _, itemID in ipairs(entry.itemIDs) do
                    if C_Item.GetItemCount(itemID) > 0 then state.healthstoneBagRank = rank end
                end
            end
        elseif slot.itemKind == "ammo" and slot.classFile == state.classFile then
            state.ammo = hud.ReadAmmo(slot)
            state.isResting = IsResting()
        elseif slot.itemKind == "manaGem" and slot.classFile == state.classFile then
            -- Every rank known that the bags have none of, highest first.
            state.isMounted = IsMounted() or UnitOnTaxi("player")
            state.missingManaGemRanks = {}
            for rank = #slot.ranks, 1, -1 do
                local entry = slot.ranks[rank]
                local isKnown = C_SpellBook.IsSpellKnown(entry.spellID) or (IsPlayerSpell and IsPlayerSpell(entry.spellID))
                if isKnown and C_Item.GetItemCount(entry.itemID) == 0 then
                    state.missingManaGemRanks[#state.missingManaGemRanks + 1] = rank
                end
            end
        elseif slot.itemKind == "firestone" and slot.classFile == state.classFile then
            state.isMounted = IsMounted() or UnitOnTaxi("player")
            state.soulShards = C_Item.GetItemCount(slot.shardItemID)
            state.firestoneKnownRank, state.firestoneBagRank = 0, 0
            for rank, entry in ipairs(slot.ranks) do
                if C_SpellBook.IsSpellKnown(entry.spellID) or (IsPlayerSpell and IsPlayerSpell(entry.spellID)) then
                    state.firestoneKnownRank = rank
                end
                if C_Item.GetItemCount(entry.itemID) > 0 then state.firestoneBagRank = rank end
            end
            -- On the weapon: its tooltip line "Firestone 1 (2 hours)" (English client). Its enchant id is not known.
            local tooltip = state.firestoneKnownRank > 0 and GetInventoryItemID("player", INVSLOT_MAINHAND)
                and C_TooltipInfo.GetInventoryItem("player", INVSLOT_MAINHAND)
            for _, line in ipairs(tooltip and tooltip.lines or {}) do
                if Fika.IsSecret(line.leftText) then return nil end
                local timeText = (line.leftText or ""):match("^Firestone %d+ %((.-)%)$")
                if timeText then record(slot.key, firestoneSeconds(timeText)) end
            end
        end
    end
    local weapons = hud.ReadWeaponBuffs()
    if not weapons then return nil end
    for slotKey, secondsLeft in pairs(weapons.secondsLeft) do record(slotKey, secondsLeft) end
    state.slotCharges, state.stonePlaceTaken = weapons.charges, weapons.stonePlaceTaken
    -- A shield or an off-hand item is no weapon: its subclass would read as a weapon subclass.
    for hand, inventorySlot in pairs({ mainHand = INVSLOT_MAINHAND, offHand = INVSLOT_OFFHAND }) do
        local itemID = GetInventoryItemID("player", inventorySlot)
        if itemID then
            local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
            if classID == Enum.ItemClass.Weapon then state.weaponSubclasses[hand] = subclassID end
        end
    end
    state.plannedItemIDs = hud.PlannedItemIDs()
    return state
end

-- At the start of a fight: a pet that is gone when it ends died in it.
function hud.NotePetAtPull()
    hadPetAtPull = UnitExists("pet") and not UnitIsDead("pet")
end

-- The items of Fika Planner's Consumables plan at this level, a set of item ids; empty when Fika Planner is off.
function hud.PlannedItemIDs()
    local plannedIDs = Fika.PlannedConsumableIDs
    if type(plannedIDs) ~= "function" then return {} end
    local isRead, itemIDs = pcall(plannedIDs)
    return isRead and type(itemIDs) == "table" and itemIDs or {}
end

local function fitsWeapon(weaponMask, weaponSubclass)
    return weaponSubclass ~= nil and math.floor(weaponMask / 2 ^ weaponSubclass) % 2 == 1
end

-- A scroll does not show under a class buff of its stat or another buff that gives at least as much.
-- A caster gets an oil before a stone (oilFirstClasses), the rest a stone first.
local function bestItem(slot, state, bagCounts, level)
    local recommendedFamily = slot.itemKind == "poison" and data.poisonPerHand[slot.hand].family
    local pick = (state.reminderPicks or {})[slot.key]
    local isOilFirst = data.oilFirstClasses[state.classFile] == true
    local plannedItemIDs = state.plannedItemIDs or {}
    -- The player's pick from the hover list comes first (a family keeps a pick across ranks), then the build's poison
    -- (the rogue plan holds Instant and Deadly both, so the plan must not decide the hand), then an item in the
    -- Consumables plan, the class's stone or oil, the value.
    local function worth(item, itemID)
        local isPreferredKind = item.kind == "stone" and (item.isOil == true) == isOilFirst
        local isPicked = pick ~= nil and (pick == itemID or item.family ~= nil and pick == item.family)
        return (isPicked and 100000 or 0) + (plannedItemIDs[itemID] and 10000 or 0) + (item.family ~= nil and item.family == recommendedFamily and 20000 or 0)
            + ((isPreferredKind or item.firstFor and item.firstFor[state.classFile]) and 1000 or 0) + item.value
    end
    local usableIDs, worths = {}, {}
    for itemID, item in pairs(data.items) do
        local isInSlot = item.slot == slot.key or (slot.itemKind ~= nil and item.kind == slot.itemKind)
        local hasClassBuff = (state.classBuffSlots or {})[item.slot] or (state.knownClassBuffSlots or {})[item.slot]
        local isBlockedScroll = item.kind == "scroll" and (hasClassBuff
            or (state.otherBuffAmounts or {})[item.slot] ~= nil and state.otherBuffAmounts[item.slot] >= tonumber(item.effect:match("^%+(%d+)") or math.huge))
        local isBlockedElixir = item.kind == "elixir" and hasClassBuff and data.classBuffBlocksElixir[item.slot]
        local isUsable = isInSlot and not isBlockedScroll and not isBlockedElixir and (bagCounts[itemID] or 0) > 0
            and (item.requiredLevel or 1) <= level
            and (not item.weaponMask or fitsWeapon(item.weaponMask, state.weaponSubclasses[slot.hand]))
        if isUsable then
            usableIDs[#usableIDs + 1] = itemID
            worths[itemID] = worth(item, itemID)
        end
    end
    if #usableIDs == 0 then return nil end
    table.sort(usableIDs, function(a, b)
        if worths[a] ~= worths[b] then return worths[a] > worths[b] end
        local minutesA, minutesB = data.items[a].minutes or 0, data.items[b].minutes or 0
        if minutesA ~= minutesB then return minutesA > minutesB end
        return a < b
    end)
    -- The others go in the list the icon shows on hover, best first.
    local alternativeIDs = {}
    for index = 2, #usableIDs do alternativeIDs[#alternativeIDs + 1] = usableIDs[index] end
    local bestID = usableIDs[1]
    return bestID, alternativeIDs, bestID ~= nil and worths[bestID] >= 100000
end

-- A click in the hover list: the slot shows this item (or its family's best rank) first from now on, per character.
function hud.SetReminderPick(slotKey, itemID)
    local guid = UnitGUID("player") or "player"
    FikaHUDDB.reminderPicks = FikaHUDDB.reminderPicks or {}
    FikaHUDDB.reminderPicks[guid] = FikaHUDDB.reminderPicks[guid] or {}
    FikaHUDDB.reminderPicks[guid][slotKey] = data.items[itemID].family or itemID
    hud.RequestReminderRefresh()
end

function hud.BuildImbue(level)
    local buildImbue
    for _, step in ipairs(data.imbueBuild) do
        if step.fromLevel <= level then buildImbue = step end
    end
    return buildImbue
end

local function bestImbue(slot, state, level)
    local families = { hud.BuildImbue(level).family }
    for _, family in ipairs(data.imbueOrder) do families[#families + 1] = family end
    for _, family in ipairs(families) do
        local bestID
        for spellID, imbue in pairs(data.imbues) do
            if imbue.family == family and (state.knownImbues or {})[spellID]
                and fitsWeapon(imbue.weaponMask, state.weaponSubclasses[slot.hand])
                and (not bestID or imbue.rank > data.imbues[bestID].rank) then
                bestID = spellID
            end
        end
        if bestID then return bestID end
    end
    return nil
end

-- A stat slot's class buff comes before a scroll or elixir of the stat.
local function classBuffToCast(slot, state, settings)
    local spellID
    if slot.itemKind == "selfBuff" then
        if slot.notWhileMounted and state.isMounted then return nil end
        local known, fromOthers = state.knownSelfBuffs or {}, state.selfBuffsFromOthers or {}
        local last = (state.lastSelfBuffs or {})[slot.key]
        if last and known[last] and not fromOthers[last] then spellID = last end
        for _, castID in ipairs(slot.castSpellIDs) do
            if not spellID and known[castID] and not fromOthers[castID] then spellID = castID end
        end
    elseif data.classBuffSpellIDs[slot.key] and (state.knownClassBuffSlots or {})[slot.key] then
        spellID = data.classBuffSpellIDs[slot.key][1]
    end
    if not spellID then return nil end
    local secondsLeft = (state.classBuffSecondsLeft or {})[slot.key]
    local warningSeconds = hud.WarningSecondsFor(placeSecondsFor(state, settings), (state.classBuffDurations or {})[slot.key])
    local isRunningOut = secondsLeft ~= nil and warningSeconds > 0 and secondsLeft <= warningSeconds
    if (state.classBuffSlots or {})[slot.key] and not isRunningOut then return nil end
    return spellID, isRunningOut and secondsLeft or nil
end

-- The slot's other spells for the list the icon shows on hover, only where the one cast stays the pick (remembersLast).
-- Also one that another paladin has on you: here the player picks it.
local function otherSelfBuffs(slot, state, shownSpellID)
    local spellIDs = {}
    for _, castID in ipairs(slot.remembersLast and slot.castSpellIDs or {}) do
        if castID ~= shownSpellID and state.knownSelfBuffs[castID] then spellIDs[#spellIDs + 1] = castID end
    end
    return spellIDs
end

-- The demon out last, else the Imp. Without a Soul Shard the Imp, which needs none.
local function summonToCast(slot, state)
    if state.hasPet or state.isMounted or state.isSacrificed then return nil end
    local known = state.knownSummons or {}
    if state.isPetDead and slot.reviveSpellID and known[slot.reviveSpellID] then return slot.reviveSpellID end
    local last = (state.lastSelfBuffs or {})[slot.key]
    local wanted = last and known[last] and last or slot.freeSpellID
    if wanted ~= slot.freeSpellID and (state.soulShards or 0) == 0 then
        return known[slot.freeSpellID] and slot.freeSpellID or nil, wanted
    end
    return known[wanted] and wanted or nil
end

-- The highest rank known, when the bags hold none of it. Without a Soul Shard the icon still shows, greyed.
local function healthstoneToMake(slot, state)
    local knownRank = state.healthstoneKnownRank or 0
    if state.isMounted or knownRank == 0
        or (state.healthstoneBagRank or 0) >= knownRank then
        return nil
    end
    local bagRank = state.healthstoneBagRank or 0
    return { slot = slot, spellID = slot.ranks[knownRank].spellID, isHealthstone = true, stoneName = slot.ranks[knownRank].name,
        lowerStoneName = bagRank > 0 and slot.ranks[bagRank].name or nil, soulShards = state.soulShards or 0,
        hasNoShard = (state.soulShards or 0) == 0 }
end

-- The highest rank known that the bags miss. Each click conjures one; the next one shows after the bag update.
local function manaGemToMake(slot, state)
    local missingRanks = state.missingManaGemRanks or {}
    if state.isMounted or #missingRanks == 0 then return nil end
    local missingNames = {}
    for _, rank in ipairs(missingRanks) do missingNames[#missingNames + 1] = slot.ranks[rank].name end
    return { slot = slot, spellID = slot.ranks[missingRanks[1]].spellID, isManaGem = true, missingNames = missingNames }
end

-- The Firestone on the main hand, beside any oil. With the highest rank known in the bags: use it on the weapon.
-- Without it: create it first, greyed without a Soul Shard.
local function firestoneToUse(slot, state, secondsLeft, isRunningOut)
    local knownRank = state.firestoneKnownRank or 0
    if state.isMounted or knownRank == 0 or not state.weaponSubclasses.mainHand
        or (secondsLeft ~= nil and not isRunningOut) then
        return nil
    end
    local bagRank = state.firestoneBagRank or 0
    local timeLeft = isRunningOut and secondsLeft or nil
    if bagRank >= knownRank then
        return { slot = slot, itemID = slot.ranks[bagRank].itemID, isFirestone = true, stoneName = slot.ranks[bagRank].name,
            secondsLeft = timeLeft }
    end
    return { slot = slot, spellID = slot.ranks[knownRank].spellID, isFirestone = true, stoneName = slot.ranks[knownRank].name,
        lowerStoneName = bagRank > 0 and slot.ranks[bagRank].name or nil, soulShards = state.soulShards or 0,
        hasNoShard = (state.soulShards or 0) == 0, secondsLeft = timeLeft }
end

-- Ammo under lowCount anywhere; in a city also while the ammo bags have room. Without an ammo bag only the count counts.
local function ammoToBuy(slot, state)
    local ammo = state.ammo
    if not ammo then return nil end
    local isLow = ammo.count < slot.lowCount
    if not isLow and not (state.isResting and ammo.capacity > 0 and ammo.room > 0) then return nil end
    return { slot = slot, itemID = ammo.itemID, isAmmo = true, isLow = isLow, count = ammo.count, capacity = ammo.capacity,
        room = ammo.room, texture = not ammo.itemID and slot.emptyTexture or nil }
end

-- A stone is not asked for on a hand whose stone place a poison holds or gets. onlyAnyPlace: the Show in setting says
-- not here, so only the anyPlace slots (ammo).
function hud.ReminderIcons(state, bagCounts, settings, clockTime, level, onlyAnyPlace)
    level = level or UnitLevel("player")
    local icons = {}
    local stonePlaceTaken = {}
    for hand, isTaken in pairs(state.stonePlaceTaken or {}) do stonePlaceTaken[hand] = isTaken end
    local placeSeconds = placeSecondsFor(state, settings)
    for _, slot in ipairs(data.slots) do
        local secondsLeft = state.slotSecondsLeft[slot.key]
        local chargesLeft = (state.slotCharges or {})[slot.key]
        local isLowOnTime = secondsLeft ~= nil and secondsLeft <= hud.WarningSecondsFor(placeSeconds, (state.slotDurations or {})[slot.key])
        local isLowOnCharges = chargesLeft ~= nil and chargesLeft <= hud.reminderWarningCharges
        local isRunningOut = (isLowOnTime or isLowOnCharges) and placeSeconds > 0
        local isSnoozed = (settings.reminderSnoozes[slot.key] or 0) > clockTime
        local isForClass = (slot.classFile == nil or slot.classFile == state.classFile) and hud.IsReminderSlotChosen(settings, slot)
            and (slot.anyPlace or not onlyAnyPlace) and (not slot.onlyInInstance or state.isInInstance) and (not slot.onlyInRaid or state.isInRaid)
        local isStonePlaceFree = not (slot.itemKind == "stone" and stonePlaceTaken[slot.hand])
        -- A class buff of the stat comes first, whatever scroll or elixir is on (an Intellect elixir stacks with
        -- Arcane Intellect).
        local isOwnKind = slot.itemKind == "pet" or slot.itemKind == "healthstone" or slot.itemKind == "firestone"
            or slot.itemKind == "manaGem" or slot.itemKind == "ammo"
        local classBuffSpellID, classBuffLeft
        if not isSnoozed and isForClass and not isOwnKind then classBuffSpellID, classBuffLeft = classBuffToCast(slot, state, settings) end
        if slot.itemKind == "firestone" then
            local icon = not isSnoozed and isForClass and firestoneToUse(slot, state, secondsLeft, isRunningOut and isLowOnTime)
            if icon then icons[#icons + 1] = icon end
        elseif slot.itemKind == "healthstone" then
            local icon = not isSnoozed and isForClass and healthstoneToMake(slot, state)
            if icon then icons[#icons + 1] = icon end
        elseif slot.itemKind == "manaGem" then
            local icon = not isSnoozed and isForClass and manaGemToMake(slot, state)
            if icon then icons[#icons + 1] = icon end
        elseif slot.itemKind == "ammo" then
            local icon = not isSnoozed and isForClass and ammoToBuy(slot, state)
            if icon then icons[#icons + 1] = icon end
        elseif slot.itemKind == "pet" then
            local summonID, noShardFor
            if not isSnoozed and isForClass then summonID, noShardFor = summonToCast(slot, state) end
            if summonID then
                icons[#icons + 1] = { slot = slot, spellID = summonID, isPet = true, noShardFor = noShardFor,
                    soulShards = state.soulShards or 0 }
            end
        elseif classBuffSpellID then
            icons[#icons + 1] = { slot = slot, spellID = classBuffSpellID, isClassBuff = true, secondsLeft = classBuffLeft,
                alternativeIDs = otherSelfBuffs(slot, state, classBuffSpellID) }
        elseif (secondsLeft == nil or isRunningOut) and not isSnoozed and not (slot.key == "food" and state.isEating)
            and isForClass and isStonePlaceFree then
            local itemID, alternativeIDs, isPicked
            if slot.itemKind ~= "imbue" then itemID, alternativeIDs, isPicked = bestItem(slot, state, bagCounts, level) end
            local spellID = slot.itemKind == "imbue" and bestImbue(slot, state, level)
            if spellID then
                local imbue = data.imbues[spellID]
                icons[#icons + 1] = { slot = slot, spellID = spellID, imbue = imbue,
                    secondsLeft = isRunningOut and isLowOnTime and secondsLeft or nil,
                    isBuildImbue = imbue.family == hud.BuildImbue(level).family }
            elseif itemID then
                local item = data.items[itemID]
                if item.replacesStone then stonePlaceTaken[slot.hand] = true end
                icons[#icons + 1] = { slot = slot, itemID = itemID, item = item, count = bagCounts[itemID],
                    secondsLeft = isRunningOut and isLowOnTime and secondsLeft or nil,
                    chargesLeft = isRunningOut and isLowOnCharges and chargesLeft or nil,
                    isBuildPoison = item.kind == "poison" and item.family == data.poisonPerHand[slot.hand].family,
                    alternativeIDs = alternativeIDs, isPicked = isPicked }
            end
        end
    end
    return icons
end

-- What a click can renew in a fight: your own buffs and what sits on a weapon. Not food, a pet, stones and gems to make
-- or ammo.
local fightKinds = { poison = true, stone = true, imbue = true, selfBuff = true }
function hud.IsFightSlot(slot)
    return slot.key ~= "food" and (slot.itemKind == nil or fightKinds[slot.itemKind] == true)
end

-- A stat slot can hold two at once: the class buff and an elixir that stacks with it.
function hud.FightKey(icon)
    return icon.slot.key .. (icon.isClassBuff and ":spell" or "")
end

-- Every spell id that fills the icon's slot, sorted; nil for a weapon slot, which has no aura. An item whose spell the game
-- has not loaded yet gives an empty list. classBuffAuraIDs: the class buffs on you now, by slot key.
local function fightSpellIDs(icon, classBuffAuraIDs)
    local slot = icon.slot
    if slot.hand then return nil end
    local isFilling = {}
    local function addRanks(spellIDs)
        for _, spellID in ipairs(spellIDs or {}) do
            for _, rankID in ipairs(data.buffRankSpellIDs[spellID] or { spellID }) do isFilling[rankID] = true end
        end
    end
    if icon.isClassBuff then
        addRanks(slot.castSpellIDs)
        addRanks(slot.alsoCountSpellIDs)
        for _, greaterID in pairs(slot.greaterSpellIDs or {}) do addRanks({ greaterID }) end
        addRanks(data.classBuffSpellIDs[slot.key])
        addRanks(classBuffAuraIDs[slot.key])
    else
        if icon.item.kind == "scroll" or data.classBuffBlocksElixir[slot.key] then
            addRanks(data.classBuffSpellIDs[slot.key])
            addRanks(classBuffAuraIDs[slot.key])
        end
        if slot.buffSpellID then
            isFilling[slot.buffSpellID] = true
        elseif not itemSpellID(icon.itemID) then
            return {}
        end
        for itemID, item in pairs(data.items) do
            local spellID = item.slot == slot.key and itemSpellID(itemID)
            if spellID then isFilling[spellID] = true end
        end
    end
    local spellIDs = {}
    for spellID in pairs(isFilling) do spellIDs[#spellIDs + 1] = spellID end
    table.sort(spellIDs)
    return spellIDs
end

-- The icons of a fight that would start now. First the ones the bar shows (shownIcons), each in its own place; then the
-- buffs that are up, so one that runs out, is dispelled or is lost to a death comes back; the next one to end first.
function hud.FightIcons(state, bagCounts, settings, clockTime, level, shownIcons)
    local fightIcons, isPlaced = {}, {}
    local function add(icon, place)
        icon.spellIDs = fightSpellIDs(icon, state.classBuffAuraIDs or {})
        if icon.spellIDs and #icon.spellIDs == 0 then return false end
        icon.place = place
        fightIcons[#fightIcons + 1] = icon
        return true
    end
    local nextPlace = 1
    for place, icon in ipairs(shownIcons) do
        isPlaced[hud.FightKey(icon)] = true
        -- Shown because it runs low, so it is still up.
        icon.isUp = icon.secondsLeft ~= nil or icon.chargesLeft ~= nil
        if hud.IsFightSlot(icon.slot) and add(icon, place) then nextPlace = place + 1 end
    end
    local upIcons = {}
    -- The same rules in a world where nothing of yours is up give the icon of each slot that is.
    -- isOnlyItems: a scroll or elixir beside the class buff of its stat, whatever that one does.
    local function addUpIcons(changes, isOnlyItems)
        for _, icon in ipairs(hud.ReminderIcons(setmetatable(changes, { __index = state }), bagCounts, settings, clockTime, level)) do
            local key = icon.slot.key
            local classBuffLeft = (state.classBuffSecondsLeft or {})[key]
            local endsIn = icon.isClassBuff and classBuffLeft or not icon.isClassBuff and (state.slotSecondsLeft[key] or not isOnlyItems and classBuffLeft)
            local isEnding = not icon.slot.hand or endsIn and endsIn <= hud.reminderFightSeconds
                or ((state.slotCharges or {})[key] or math.huge) <= hud.reminderFightCharges
            if endsIn and isEnding and hud.IsFightSlot(icon.slot) and not isPlaced[hud.FightKey(icon)] then
                isPlaced[hud.FightKey(icon)] = true
                icon.endsIn, icon.isUp = endsIn, true
                upIcons[#upIcons + 1] = icon
            end
        end
    end
    addUpIcons({ slotSecondsLeft = {}, slotCharges = {} })
    -- Then without the class buffs too, yours or another player's: the spell, or the scroll it blocks.
    local otherBuffAmounts = {}
    for slotKey, amount in pairs(state.otherBuffAmounts or {}) do
        if not (state.classBuffSlots or {})[slotKey] then otherBuffAmounts[slotKey] = amount end
    end
    addUpIcons({ slotSecondsLeft = {}, slotCharges = {}, classBuffSlots = {}, classBuffSecondsLeft = {}, otherBuffAmounts = otherBuffAmounts })
    addUpIcons({ slotSecondsLeft = {}, slotCharges = {}, classBuffSlots = {}, knownClassBuffSlots = {} }, true)
    table.sort(upIcons, function(a, b)
        if a.endsIn ~= b.endsIn then return a.endsIn < b.endsIn end
        return hud.FightKey(a) < hud.FightKey(b)
    end)
    for _, icon in ipairs(upIcons) do
        icon.isBesideBar = true
        if add(icon, nextPlace) then nextPlace = nextPlace + 1 end
    end
    return fightIcons
end

function hud.ReminderNextCheck(state, settings, clockTime)
    local nextCheck
    local placeSeconds = placeSecondsFor(state, settings)
    local function consider(seconds)
        if seconds > 0 and (not nextCheck or seconds < nextCheck) then nextCheck = seconds end
    end
    local function considerBuffs(secondsLeftByKey, durations)
        for key, secondsLeft in pairs(secondsLeftByKey) do
            local warningSeconds = hud.WarningSecondsFor(placeSeconds, durations[key])
            if secondsLeft ~= math.huge then consider(secondsLeft > warningSeconds and secondsLeft - warningSeconds or secondsLeft) end
        end
    end
    considerBuffs(state.slotSecondsLeft, state.slotDurations or {})
    considerBuffs(state.classBuffSecondsLeft or {}, state.classBuffDurations or {})
    -- From here on what sits on a weapon gets a place in a fight.
    for _, slot in ipairs(settings.isReminderInCombat and data.slots or {}) do
        local secondsLeft = slot.hand and state.slotSecondsLeft[slot.key]
        if secondsLeft and secondsLeft ~= math.huge then consider(secondsLeft - hud.reminderFightSeconds) end
    end
    for _, snoozedUntil in pairs(settings.reminderSnoozes) do consider(snoozedUntil - clockTime) end
    return nextCheck
end

-- How long a right-click hides an icon: "15 min", "1 h", "1 h 30 min".
function hud.SnoozeTimeText(minutes)
    minutes = minutes or hud.ReminderSettings().reminderSnoozeMinutes
    local hours, rest = math.floor(minutes / 60), minutes % 60
    if hours == 0 then return rest .. " min" end
    return hours .. " h" .. (rest > 0 and " " .. rest .. " min" or "")
end

-- Saved by slot key per character, so a snooze lasts over a reload.
function hud.SnoozeReminderSlot(slotKey, clockTime)
    local own = ownReminderSettings()
    own.reminderSnoozes = own.reminderSnoozes or {}
    for snoozedKey, snoozedUntil in pairs(own.reminderSnoozes) do
        if snoozedUntil <= clockTime then own.reminderSnoozes[snoozedKey] = nil end
    end
    own.reminderSnoozes[slotKey] = clockTime + hud.ReminderSettings().reminderSnoozeMinutes * 60
end

function hud.ReminderRuleText(slotKey, level, isClassBuff)
    if slotKey == "food" then return "Well Fed" end
    if slotKey == "warlockPet" then return "your demon is not out" end
    if slotKey == "hunterPet" then return "your pet is not out" end
    if slotKey == "healthstone" then return "your highest rank" end
    if slotKey == "firestone" then return "main hand, stacks with an oil" end
    if slotKey == "manaGems" then return "one of each rank" end
    if slotKey == "aspect" then return "the one you had on last, else Hawk" end
    if slotKey == "paladinAura" then return "the one you had on last, else Devotion" end
    if slotKey == "paladinBlessing" then return "the one you had on last, else Might" end
    if slotKey == "ammo" then return "under 200, or not full in a city" end
    if slotKey == "elementalAttractor" then return "in dungeons and raids" end
    if isClassBuff then
        for _, slot in ipairs(data.slots) do
            if slot.key == slotKey and slot.itemKind == "selfBuff" then
                return #slot.castSpellIDs > 1 and "your own buff, one at a time" or "your own buff"
            end
        end
        return "your own buff, before a scroll or elixir"
    end
    for _, slot in ipairs(data.slots) do
        if slot.key == slotKey and slot.itemKind == "imbue" then
            return "your build: " .. hud.BuildImbue(level or UnitLevel("player")).name
        end
        if slot.key == slotKey and slot.itemKind == "poison" then return "your build: " .. data.poisonPerHand[slot.hand].name end
        if slot.key == slotKey and slot.itemKind == "stone" then return "stacks with imbues and most poisons" end
    end
    local hasScroll, hasElixir = false, false
    for _, item in pairs(data.items) do
        if item.slot == slotKey then
            hasScroll = hasScroll or item.kind == "scroll"
            hasElixir = hasElixir or item.kind == "elixir"
        end
    end
    if slotKey == "flask" then return "in raids, one flask at a time" end
    return hasScroll and hasElixir and "scroll or elixir, one counts" or hasScroll and "one scroll at a time" or "one elixir at a time"
end

function hud.ReminderPoisonNote(icon)
    if icon.item.kind ~= "poison" or icon.isBuildPoison or icon.isPicked then return nil end
    return "No " .. data.poisonPerHand[icon.slot.hand].name .. " you can use in your bags"
end

function hud.ReminderImbueNote(icon, level)
    if not icon.imbue or icon.isBuildImbue then return nil end
    return "You have not learned " .. hud.BuildImbue(level or UnitLevel("player")).name
end

function hud.ReminderTimeText(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- 3200 -> "3,200".
function hud.NumberText(number)
    local text = tostring(math.floor(number))
    while true do
        local grouped, count = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        text = grouped
        if count == 0 then return text end
    end
end

-- How many a click at a vendor buys: what fits in the ammo bags, or up to lowCount without one.
function hud.AmmoToBuyCount(slot, ammo)
    if ammo.capacity > 0 then return ammo.room end
    return math.max(0, slot.lowCount - ammo.count)
end

-- The ammo icon's click: at an open vendor that sells the ammo in the ammo slot, buy until the ammo bags are full,
-- the most per click; the last click buys what the money left pays for. Out of combat only. Else a chat line says why.
function hud.BuyAmmo(slot)
    if InCombatLockdown() then return end
    local function say(text) print(Fika.Style.Colorize("gold", "Fika HUD:") .. " " .. text) end
    local ammo = hud.ReadAmmo(slot)
    if not ammo.itemID then return say("Put ammo in your ammo slot first.") end
    local name = C_Item.GetItemNameByID(ammo.itemID) or "your ammo"
    if not (MerchantFrame and MerchantFrame:IsShown()) then return say("Open a vendor that sells " .. name .. ".") end
    local index
    for merchantIndex = 1, GetMerchantNumItems() do
        if not index and GetMerchantItemID(merchantIndex) == ammo.itemID then index = merchantIndex end
    end
    local info = index and C_MerchantFrame.GetItemInfo(index)
    if not info or info.price <= 0 or info.hasExtendedCost then return say("This vendor does not sell " .. name .. ".") end
    local wanted = hud.AmmoToBuyCount(slot, ammo)
    if wanted == 0 then return say("Your quiver is full.") end
    local stackCount = math.max(1, info.stackCount or 1)
    local perClick = math.max(1, GetMerchantItemMaxStack(index) or slot.stackSize)
    local moneyLeft, bought, isOutOfMoney = GetMoney(), 0, false
    while bought < wanted do
        local count = math.min(wanted - bought, perClick)
        if math.ceil(info.price * count / stackCount) > moneyLeft then
            -- The last click: as many as the money left pays for.
            isOutOfMoney = true
            count = math.floor(moneyLeft * stackCount / info.price)
            if count <= 0 then break end
        end
        local cost = math.ceil(info.price * count / stackCount)
        BuyMerchantItem(index, count)
        moneyLeft, bought = moneyLeft - cost, bought + count
        if isOutOfMoney then break end
    end
    if bought > 0 then say("bought " .. hud.NumberText(bought) .. " " .. name .. ".") end
    if isOutOfMoney then say("stopped: not enough money for more " .. name .. ".") end
end
