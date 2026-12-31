-- Consumables logic for the Consumables tab: what to carry at a level (the class page's consumables block), what
-- the planned character has, the next switch and what it outleveled. No frames here, so the offline test can run it.

local _, Planner = ...

-- The secondary profession a group can need, by skill line.
local skillLineByProfession = { ["First Aid"] = 129 }
local secondarySkillLines = { [129] = true, [185] = true, [356] = true } -- First Aid, Cooking, Fishing

-- The plan for a class and spec: the spec's own plan (Planner.consumableSpecPlans, the Balance druid), else the class plan.
function Planner.ConsumablePlan(classFile, specName)
	local specPlans = specName and Planner.consumableSpecPlans[classFile]
	return specPlans and specPlans[specName] or Planner.consumablePlans[classFile]
end

-- The gear weights the stat runs and the add list rank by: the spec's, else the class plan's (a Frost mage or an
-- Arms warrior has no gear plan of their own).
function Planner.ConsumableWeights(plan)
	return Planner.GearWeights(plan.classFile, plan.specName) or Planner.GearWeights(plan.classFile)
end

-- Every plan, class and spec plans, once each: for the lookups that read all picks.
local function allConsumablePlans()
	local plans = {}
	for _, consumablePlan in pairs(Planner.consumablePlans) do plans[#plans + 1] = consumablePlan end
	for _, specPlans in pairs(Planner.consumableSpecPlans) do
		for _, consumablePlan in pairs(specPlans) do plans[#plans + 1] = consumablePlan end
	end
	return plans
end

-- The level the tab shows a band at: your level inside it, else its first level (or its last for a band you
-- passed), so a later band shows what you start it with.
function Planner.BandViewLevel(band, level)
	return math.max(band.minLevel, math.min(band.maxLevel, level))
end

-- Whether the planned character knows a secondary profession: true, false, or nil when its saved professions
-- hold no secondary profession at all (this client may not list them), so the tab does not claim it is missing.
function Planner.KnowsProfession(professions, professionName)
	local wantedSkillLine, hasSecondary = skillLineByProfession[professionName], false
	for _, profession in ipairs(professions or {}) do
		if profession.skillLine == wantedSkillLine then return true end
		hasSecondary = hasSecondary or secondarySkillLines[profession.skillLine] or false
	end
	if hasSecondary then return false end
	return nil
end

-- The planned character's skill in a secondary profession, or nil when its saved professions do not list it.
function Planner.ProfessionRank(professions, professionName)
	local wantedSkillLine = skillLineByProfession[professionName]
	for _, profession in ipairs(professions or {}) do
		if profession.skillLine == wantedSkillLine then return profession.rank end
	end
end

-- The weapon type each stone fits, by weapon subclass (game files: weaponSubclassMask of stones 33219 and 9264).
-- Sharp: axes, polearms, swords, daggers. Blunt: maces, staves, fist weapons.
local weaponKindBySubclass = {
	[0] = "sharp", [1] = "sharp", [6] = "sharp", [7] = "sharp", [8] = "sharp", [15] = "sharp",
	[4] = "blunt", [5] = "blunt", [10] = "blunt", [13] = "blunt",
}

local function weaponKindOf(itemID)
	local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
	return classID == Enum.ItemClass.Weapon and weaponKindBySubclass[subclassID] or nil
end

-- "sharp" or "blunt" for the planned character's main hand. nil when there is none (or no stone fits), when its bags
-- hold a weapon of the other type, or for a class plan; then the tab shows both stones.
function Planner.MainHandWeaponKind(plan)
	local mainHandID, bagItems
	if plan.character then
		for _, worn in ipairs(plan.character.equipment or {}) do
			if worn.slot == INVSLOT_MAINHAND then mainHandID = worn.id end
		end
		bagItems = plan.character.bags
	elseif not plan.isClassPlan then
		mainHandID = GetInventoryItemID("player", INVSLOT_MAINHAND)
		bagItems = Planner.BagItems()
	end
	local mainHandKind = mainHandID and weaponKindBySubclass[select(7, C_Item.GetItemInfoInstant(mainHandID))]
	for _, item in ipairs(mainHandKind and bagItems or {}) do
		local kind = weaponKindOf(item.id)
		if kind and kind ~= mainHandKind then return nil end
	end
	return mainHandKind
end

-- A stone for one weapon type is left out when the main hand is the other type.
local function fitsWeaponKind(pick, weaponKind)
	return pick.weapon == nil or weaponKind == nil or pick.weapon == weaponKind
end

-- The weapon types to plan for: the main hand's, or both when it is not known.
local function weaponKindsFor(weaponKind)
	return weaponKind and { weaponKind } or { "sharp", "blunt" }
end

local function countOf(itemIDs, counts)
	local total = 0
	for _, itemID in ipairs(itemIDs or {}) do total = total + ((counts or {})[itemID] or 0) end
	return total
end

-- The best pick of a skill-based category (bandages) for this skill, over the whole plan, or nil.
local function pickForSkill(consumablePlan, categoryName, skill, level)
	local best
	for _, band in ipairs(consumablePlan.bands) do
		for _, pick in ipairs(band.picks) do
			if pick.category == categoryName and pick.skill and pick.skill <= skill and (not best or pick.skill > best.skill) then best = pick end
		end
	end
	return best
end

-- The carry settings of a plan, kept on the planned character: plans[characterGUID] for a saved character planned from
-- another one (plan.characterGUID), else the logged-in character's. So what you set for an alt from your main is there
-- when you log in on the alt. Settings made for another class before they lived on the planned character move to the
-- first saved character of that class that has none set: the logged-in one keeps its own class's.
local function isEmptySetting(value)
	if type(value) ~= "table" then return value == nil end
	for _, inner in pairs(value) do
		if not isEmptySetting(inner) then return false end
	end
	return true
end
local function carrySettings(field, classFile, characterGUID, makeEmpty)
	local planSettings = Planner.PlanSettings(characterGUID)
	planSettings[field] = planSettings[field] or {}
	if characterGUID and not planSettings.isCarryRestored and isEmptySetting(planSettings[field][classFile]) and select(2, UnitClass("player")) ~= classFile then
		local own = Planner.PlanSettings()
		local old = own ~= planSettings and own[field] and own[field][classFile]
		if not isEmptySetting(old) then planSettings[field][classFile], own[field][classFile] = old, nil end
	end
	planSettings[field][classFile] = planSettings[field][classFile] or makeEmpty()
	return planSettings[field][classFile]
end

-- The player's own counts for a class (on the planned character, see carrySettings): category name (or "camp:" and the
-- camp's name) to how many to carry. A count equal to the default is not kept.
function Planner.CarryCounts(classFile, characterGUID)
	local counts = carrySettings("carryCounts", classFile, characterGUID, function() return {} end)
	-- The druid's Food was named Cat food while the plan had only its level 60 band.
	if classFile == "DRUID" and counts["Cat food"] then
		counts.Food, counts["Cat food"] = counts.Food or counts["Cat food"], nil
	end
	return counts
end

function Planner.SetCarryCount(classFile, countKey, count, defaultCount, characterGUID)
	count = math.max(0, count)
	Planner.CarryCounts(classFile, characterGUID)[countKey] = count ~= defaultCount and count or nil
	Planner.planVersion = Planner.planVersion + 1
end

-- On the planned character (see carrySettings): removed, a set of count keys (category name, "Weapon stone:sharp" or
-- "camp:" and the camp's name), added, a list of { itemID, name, effect, group, count, addedLevel, alsoCounts }, and swaps
-- (once a plan row was swapped), a plan pick's item id to { itemID, alsoCounts }: the item shown instead and what earlier
-- swaps showed (Planner.SwapCarryRow), and skipped (once a tile was clicked), a set of count keys nothing buys.
function Planner.CarryChanges(classFile, characterGUID)
	local carryChanges = carrySettings("carryChanges", classFile, characterGUID, function() return { removed = {}, added = {} } end)
	-- The rogue and druid plans had only their level 60 band at first: what was removed then was the level 60 list, so it
	-- stays out there and the leveling bands start whole. Once per saved plan.
	if (classFile == "ROGUE" or classFile == "DRUID") and not carryChanges.hasLevelingBands then
		carryChanges.hasLevelingBands = true
		-- The druid's Food was named Cat food then.
		if carryChanges.removed["Cat food"] then carryChanges.removed["Cat food"], carryChanges.removed.Food = nil, 60 end
		for countKey in pairs(carryChanges.removed) do
			if countKey:sub(1, 5) ~= "camp:" then carryChanges.removed[countKey] = 60 end
		end
	end
	return carryChanges
end

-- Whether the player changed the list of a class: a count, an added, removed or skipped item, or a swap.
function Planner.HasCarryEdits(classFile, characterGUID)
	local carryChanges = Planner.CarryChanges(classFile, characterGUID)
	return next(Planner.CarryCounts(classFile, characterGUID)) ~= nil or next(carryChanges.removed) ~= nil or next(carryChanges.added) ~= nil
		or next(carryChanges.swaps or {}) ~= nil or next(carryChanges.skipped or {}) ~= nil
end

-- The planner's own list again, in every band.
function Planner.RestoreCarryDefaults(classFile, characterGUID)
	local planSettings = Planner.PlanSettings(characterGUID)
	-- Both exist: Planner.HasCarryEdits made them.
	planSettings.carryCounts[classFile], planSettings.carryChanges[classFile] = nil, nil
	-- carrySettings fills an empty saved character with what the logged-in one has for its class: never after this.
	if characterGUID then planSettings.isCarryRestored = true end
	Planner.planVersion = Planner.planVersion + 1
end

-- Whether a row is removed in the band starting at a level: true is every band, a number only from that level.
local function isRemovedAt(removed, countKey, bandMinLevel)
	local from = removed[countKey]
	return from == true or type(from) == "number" and bandMinLevel >= from
end

-- A click on a tile: nothing buys the item until the next click. It stays on the list and out of what is for sale.
function Planner.ToggleCarrySkip(classFile, row, characterGUID)
	local carryChanges = Planner.CarryChanges(classFile, characterGUID)
	carryChanges.skipped = carryChanges.skipped or {}
	carryChanges.skipped[row.countKey] = not carryChanges.skipped[row.countKey] or nil
	Planner.planVersion = Planner.planVersion + 1
end

-- Removes a carry or camp row: an added item leaves the list, a plan row is kept out until it is added back.
function Planner.RemoveCarryRow(classFile, row, characterGUID)
	local carryChanges = Planner.CarryChanges(classFile, characterGUID)
	if row.addedItem then
		for index, added in ipairs(carryChanges.added) do
			if added == row.addedItem then table.remove(carryChanges.added, index) end
		end
	else
		carryChanges.removed[row.countKey] = true
		-- Added back, the row shows the plan's item again.
		if row.swappedFrom and carryChanges.swaps then carryChanges.swaps[row.swappedFrom] = nil end
	end
	local skipped = carryChanges.skipped or {}
	skipped[row.countKey] = nil
	-- An added item this row shows too goes with it, so one x clears the tile.
	for _, tied in ipairs(row.tiedAdded or {}) do
		for index, added in ipairs(carryChanges.added) do
			if added == tied then table.remove(carryChanges.added, index) end
		end
		Planner.CarryCounts(classFile, characterGUID)["item:" .. tied.itemID] = nil
		skipped["item:" .. tied.itemID] = nil
	end
	local counts = Planner.CarryCounts(classFile, characterGUID)
	counts[row.countKey] = nil
	-- The edits of what its quest takes go with a quest consumable, so adding it again starts whole.
	local quest = row.pick and Planner.questConsumables[row.pick.itemIDs[1]]
	for _, reagent in ipairs(quest and quest.reagents or {}) do
		counts["quest:" .. reagent.itemID], carryChanges.removed["quest:" .. reagent.itemID] = nil, nil
		skipped["quest:" .. reagent.itemID] = nil
	end
	Planner.planVersion = Planner.planVersion + 1
end

-- Adds a suggestion or a searched item: a removed plan row comes back, anything else is added with its count. It shows
-- in the group of its item type. item: { itemID, name, effect, count, removedKey, defaultCount, addedLevel }: the band
-- level it was added at, so it moves up only to stronger items of later levels. Adding it again sets that level anew.
function Planner.AddCarryItem(classFile, item, characterGUID)
	local carryChanges = Planner.CarryChanges(classFile, characterGUID)
	if item.removedKey then
		carryChanges.removed[item.removedKey] = nil
		Planner.SetCarryCount(classFile, item.removedKey, item.count, item.defaultCount, characterGUID)
		return
	end
	for _, added in ipairs(carryChanges.added) do
		if added.itemID == item.itemID then
			added.addedLevel = item.addedLevel
			Planner.planVersion = Planner.planVersion + 1
			return
		end
	end
	carryChanges.added[#carryChanges.added + 1] = { itemID = item.itemID, name = item.name, effect = item.effect, count = item.count, addedLevel = item.addedLevel }
	Planner.planVersion = Planner.planVersion + 1
end

-- Swaps a carry row for an item with the same effect (Planner.CheaperSameEffect), keeping the count. Everything the row
-- counted still counts, so what is in the bags is eaten first. A plan row's pick maps to the cheaper item in swaps, so
-- every band that shows that pick shows the cheaper item; swapping back to the pick with nothing else counted clears it.
-- An added item becomes the cheaper one, at level: the band's view level, like an item added in the add field.
function Planner.SwapCarryRow(classFile, row, cheaper, level, characterGUID)
	local carryChanges = Planner.CarryChanges(classFile, characterGUID)
	local alsoCounts = {}
	local planID = not row.addedItem and (row.swappedFrom or row.pick.itemIDs[1])
	local pickIDs = {}
	for _, itemID in ipairs(not row.addedItem and (row.planItemIDs or row.pick.itemIDs) or {}) do pickIDs[itemID] = true end
	for _, itemID in ipairs(row.pick.itemIDs) do
		-- A plan row's own pick ids count anyway: alsoCounts keeps only what swaps showed.
		if itemID ~= cheaper.itemID and not pickIDs[itemID] then alsoCounts[#alsoCounts + 1] = itemID end
	end
	if row.addedItem then
		local counts = Planner.CarryCounts(classFile, characterGUID)
		local added = row.addedItem
		local ownCount = counts[row.countKey]
		counts[row.countKey] = nil
		counts["item:" .. cheaper.itemID] = ownCount
		added.itemID, added.name, added.effect, added.addedLevel, added.alsoCounts = cheaper.itemID, cheaper.name, cheaper.effect, level, alsoCounts
	else
		carryChanges.swaps = carryChanges.swaps or {}
		local isBack = cheaper.itemID == planID and #alsoCounts == 0
		carryChanges.swaps[planID] = not isBack and { itemID = cheaper.itemID, alsoCounts = alsoCounts } or nil
	end
	Planner.planVersion = Planner.planVersion + 1
end

-- The tab's groups in fixed order, by the item's type in the game files (Data/ConsumableNames.lua), not by the plan's
-- category, which can be a scroll in one band and an elixir in another.
-- Scrolls share the elixirs' group: a scroll and an elixir of one stat do not stack, so they sit side by side.
Planner.consumableGroups = {
	{ key = "food", name = "Food and drink" }, { key = "elixir", name = "Elixirs and scrolls" }, { key = "flask", name = "Flasks" },
	{ key = "potion", name = "Potions" }, { key = "weapon", name = "Weapon buffs" },
	{ key = "ammo", name = "Ammo" }, { key = "quest", name = "Blasted Lands" }, { key = "reagent", name = "Reagents" }, { key = "camp", name = "Camp" }, { key = "bandage", name = "Bandages" },
}
local groupBySubclass = { [1] = "potion", [2] = "elixir", [3] = "flask", [4] = "elixir", [5] = "food", [7] = "bandage" }
-- The game files' "scroll" is shown in the elixirs' group.
local function tabGroup(fileGroup) return fileGroup == "scroll" and "elixir" or fileGroup end

local consumableByID
local function consumableEntry(itemID)
	if not consumableByID then
		consumableByID = {}
		for _, entry in ipairs(Planner.consumableNames) do consumableByID[entry[1]] = entry end
	end
	return consumableByID[itemID]
end

local campByItemID
local function campOfItem(itemID)
	if not campByItemID then
		campByItemID = {}
		for _, camp in ipairs(Fika.camps) do campByItemID[camp.itemID] = camp end
	end
	return campByItemID[itemID]
end
local function isCampItem(itemID) return campOfItem(itemID) ~= nil end

-- Whether the planned character has a camp object's profession, and its skill there. Cooking counts while the saved
-- professions list no secondary one (not read yet), without a skill.
local function campProfession(camp, professions)
	local listsSecondary = false
	for _, profession in ipairs(professions or {}) do
		if profession.skillLine == camp.skillLine then return true, profession.rank or 0 end
		listsSecondary = listsSecondary or secondarySkillLines[profession.skillLine] or false
	end
	return camp.profession == "Cooking" and not listsSecondary, nil
end

-- The quest consumables and what their quests take, a set of item ids.
local questItemIDs
local function isQuestItem(itemID)
	if not questItemIDs then
		questItemIDs = {}
		for consumableID, quest in pairs(Planner.questConsumables) do
			questItemIDs[consumableID] = true
			for _, reagent in ipairs(quest.reagents) do questItemIDs[reagent.itemID] = true end
		end
	end
	return questItemIDs[itemID] == true
end

-- The group key of an item: a camp object is "camp", a quest consumable and what its quest takes "quest"; else its group in the game files, or for an item the list does
-- not hold (Dark Rune is a trade good) its consumable subclass, arrows and bullets "ammo", anything else "reagent".
function Planner.ItemGroup(itemID)
	if isCampItem(itemID) then return "camp" end
	if isQuestItem(itemID) then return "quest" end
	local entry = consumableEntry(itemID)
	if entry then return tabGroup(entry[4]) end
	local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
	if classID == Enum.ItemClass.Projectile then return "ammo" end
	return classID == Enum.ItemClass.Consumable and groupBySubclass[subclassID] or "reagent"
end

-- The short effect of an item: the plan's text for it in any class plan, else a food's Well Fed buff, else nil.
local effectByID
-- Lower case stat words in short; the rest stays as the game says it, in lower case, so "Spell Healing" and
-- "healing done by spells and effects" end in one section.
local shortStatWords = {
	{ "^healing done by spells and effects$", "healing" }, { "^healing done$", "healing" }, { "^spell healing$", "healing" },
	{ "^damage done by magical spells and effects$", "spell damage" }, { "^maximum health$", "max health" }, { "^maximum mana$", "max mana" },
	{ "^(%a+) spell damage$", "spell %1 damage" }, { "^melee attack power$", "AP" }, { "^attack power$", "AP" }, { "^chance to critically hit$", "crit" }, { "^chance to get a critical hit$", "crit" },
	{ "strength", "Str" }, { "agility", "Agi" }, { "stamina", "Sta" }, { "intellect", "Int" }, { "spirit", "Spi" },
}
local function shortStats(stats)
	stats = stats:lower():gsub("^your ", ""):gsub("^the target's ", ""):gsub("^the player's ", "")
	for _, rule in ipairs(shortStatWords) do stats = stats:gsub(rule[1], rule[2]) end
	return stats
end
-- A use spell's description in short: "Increases Intellect and Spirit by 18 for 1 hour." -> "+18 Int and Spi, 1 hour".
-- nil when no rule fits: then the item shows under Other.
function Planner.ShortEffect(description)
	local text = description:gsub("%s+", " "):gsub("^%s+", ""):gsub("%.%s*$", "")
	-- "Drink to increase your Spirit by 3. Lasts for 30 min." reads as "Increase your Spirit by 3 for 30 min".
	text = text:gsub("^Drink to (%a)", string.upper):gsub("%. Lasts for ", " for "):gsub("%. Lasts ", " for ")
	-- Only the first sentence: flasks add "You can only have the effect of one flask at a time". Battleground
	-- draughts are left out: they work only there.
	if text:find("Battlegrounds") then return nil end
	text = text:gsub("%. .*$", "")
	-- Firewater: "Increases your melee attack power by 35 and size for 20 min".
	text = text:gsub(" and size for ", " for ")
	-- "Strength by 25 and chance to critically hit by 2%": the first stat leads, like the plan's "+25 Str, +2% crit".
	local firstStats, firstAmount, secondStats, secondAmount, bothDuration = text:match("^Increases? (.-) by (%d+) and (.-) by (%d+%%?) for (.+)$")
	if firstStats then
		return "+" .. firstAmount .. " " .. shortStats(firstStats) .. ", +" .. secondAmount .. " " .. shortStats(secondStats) .. ", " .. bothDuration
	end
	local stats, amount, duration = text:match("^Increases? (.-) by up to (%d+%%?) for (.+)$")
	if not stats then stats, amount, duration = text:match("^Increases? (.-) by (%d+%%?) for (.+)$") end
	-- "Gain 25 Agility and Intellect for 30 min", "Gain 400 Maximum Health and 500 Armor for 30 min".
	if not stats then
		local healthAmount, healthStat, armorAmount, armorStat, gainDuration = text:match("^Gain (%d+) (%a[%a ]-) and (%d+) (%a+) for (.+)$")
		if healthAmount then return "+" .. healthAmount .. " " .. shortStats(healthStat) .. ", +" .. armorAmount .. " " .. shortStats(armorStat) .. ", " .. gainDuration end
		amount, stats, duration = text:match("^Gain (%d+) (.-) for (.+)$")
	end
	if stats and not stats:find(" by %d") and not stats:find("%.") then return "+" .. amount .. " " .. shortStats(stats) .. ", " .. duration end
	local perFive, regenKind, regenDuration = text:match("^Regenerates? (%d+) (%a+) every 5 sec for (.+)$")
	if not perFive then perFive, regenKind, regenDuration = text:match("^Regenerates? (%d+) (%a+) per 5 sec for (.+)$") end
	if perFive then return "+" .. perFive .. " " .. regenKind .. " per 5 sec, " .. regenDuration end
	-- Only a plain restore: not the Discolored ones that hurt you after, not the Battleground draughts.
	local low, high, kind = text:match("^Restores (%d+) to (%d+) (%a+)$")
	if not low then low, high, kind = text:match("^Restores (%d+) to (%d+) (%a+ and %a+)$") end
	if low then return low .. "-" .. high .. " " .. kind end
	local total, overKind, seconds = text:match("^Restores (%d+) (%a+) over (%d+ sec)$")
	if total then return total .. " " .. overKind:lower() .. " over " .. seconds end
	return nil
end

-- The effect as the game says it now, from the item's use spell, so a patch changes it too. nil until the item and
-- spell data are loaded (they load on request) or when Planner.ShortEffect has no rule for it.
local gameEffects, requestedSpellIDs = {}, {}
function Planner.GameEffect(itemID)
	if gameEffects[itemID] ~= nil then return gameEffects[itemID] or nil end
	local _, spellID = C_Item.GetItemSpell(itemID)
	if not spellID then
		-- A known item with no use spell (a reagent, ammo) has none: asking again on every redraw, each answer redrew.
		if C_Item.GetItemInfo(itemID) then gameEffects[itemID] = false else Planner.RequestItemData(itemID) end
		return nil
	end
	local description = C_Spell.GetSpellDescription(spellID)
	if not description or description == "" then
		-- Ask once: a loaded spell can have no text, and each answer redraws the list, which would ask again forever.
		if requestedSpellIDs[spellID] == nil then
			requestedSpellIDs[spellID] = true
			C_Spell.RequestLoadSpellData(spellID)
		elseif requestedSpellIDs[spellID] == false then
			-- Loaded with no text: no effect, and nothing waits on it any more.
			gameEffects[itemID] = false
		end
		return nil
	end
	if requestedSpellIDs[spellID] then requestedSpellIDs[spellID] = false end
	gameEffects[itemID] = Planner.ShortEffect(description) or false
	return gameEffects[itemID] or nil
end

-- Whether GameEffect has its answer for an item, also "no rule fits"; false while item or spell data still loads.
local function isGameEffectKnown(itemID)
	return gameEffects[itemID] ~= nil
end

-- Whether a loaded spell is one GameEffect asked for and still waits on (true once). The add list redraws only for
-- those: the item tooltip on hover loads spells too, and each of those redrew the whole list.
function Planner.TakeEffectSpellAnswer(spellID)
	if not requestedSpellIDs[spellID] then return false end
	requestedSpellIDs[spellID] = false
	return true
end

-- Food: the Well Fed buff from the game files (the game's text is the health it restores). Others: the game's own
-- text, else the plan's.
function Planner.ConsumableEffect(itemID)
	if not effectByID then
		effectByID = {}
		for _, consumablePlan in ipairs(allConsumablePlans()) do
			for _, band in ipairs(consumablePlan.bands) do
				for _, pick in ipairs(band.picks) do effectByID[pick.itemIDs[1]] = effectByID[pick.itemIDs[1]] or pick.effect end
				for _, alt in ipairs(band.alts or {}) do effectByID[alt.itemIDs[1]] = effectByID[alt.itemIDs[1]] or alt.effect end
			end
		end
	end
	local entry = consumableEntry(itemID)
	if entry and entry[4] == "food" and entry[5] then return entry[5] end
	return Planner.GameEffect(itemID) or effectByID[itemID] or (entry and entry[5])
end

-- How many to carry by type: 5 scrolls, 10 elixirs, 10 healing or mana potions, 5 other potions, 2 wizard or mana oils. nil
-- for any other item.
function Planner.TypeCarryCount(itemID)
	local entry = consumableEntry(itemID)
	local name, fileGroup = entry and entry[2] or "", entry and entry[4] or Planner.ItemGroup(itemID)
	if fileGroup == "scroll" then return 5 end
	if fileGroup == "elixir" then return 10 end
	if fileGroup == "potion" then
		return (name:find("Healing") or name:find("Mana") or name:find("Rejuvenation")) and 10 or 5
	end
	return fileGroup == "weapon" and (name:find("Wizard Oil$") or name:find("Mana Oil$")) and 2 or nil
end

-- How many to carry of an item added to a group: its type's count, else one full stack, or before the client knows the
-- item the group's count.
local groupCarry = { food = 20, elixir = 10, flask = 2, potion = 5, weapon = 10, ammo = 200, quest = 1, reagent = 20, camp = 5, bandage = 10 }
function Planner.GroupCarryCount(groupKey, itemID)
	local typeCount = Planner.TypeCarryCount(itemID)
	if typeCount then return typeCount end
	local stackSize = select(8, C_Item.GetItemInfo(itemID))
	return stackSize and stackSize > 1 and stackSize or groupCarry[groupKey]
end

-- How many of a plan's pick to carry: its category's count, else its type's, else its group's (10 stones).
function Planner.CarryCount(category, pick)
	local itemID = pick.itemIDs[1]
	return category.carry or Planner.TypeCarryCount(itemID) or groupCarry[Planner.ItemGroup(itemID)]
end

-- What a short effect gives: "restore" (health or mana at once) or "stat" (a buff), with the section key, title,
-- amount and the stats' gear weight keys. nil when no rule fits.
local statTitles = { Str = "Strength", Agi = "Agility", Sta = "Stamina", Int = "Intellect", Spi = "Spirit", AP = "Attack power" }
local statWeightKeys = {
	Str = { "ITEM_MOD_STRENGTH_SHORT" }, Agi = { "ITEM_MOD_AGILITY_SHORT" }, Sta = { "ITEM_MOD_STAMINA_SHORT" },
	Int = { "ITEM_MOD_INTELLECT_SHORT" }, Spi = { "ITEM_MOD_SPIRIT_SHORT" }, AP = { "ITEM_MOD_ATTACK_POWER_SHORT" },
	["spell damage"] = { "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", "ITEM_MOD_SPELL_POWER_SHORT" }, crit = { "ITEM_MOD_CRIT_RATING_SHORT" },
	hit = { "ITEM_MOD_HIT_RATING_SHORT" }, ["mana per 5 sec"] = { "ITEM_MOD_POWER_REGEN0_SHORT" }, healing = { "ITEM_MOD_SPELL_HEALING_DONE_SHORT" },
}
local function effectSection(effect)
	if not effect then return nil end
	local amount, kind = effect:match("^(%d+) (%a+) over ")
	if not amount then amount, kind = effect:match("^%d+%-(%d+) (%a+)$") end
	if amount and (kind == "health" or kind == "mana") then return { kind = "restore", key = kind, amount = tonumber(amount) } end
	-- "+28 AP, 30 sec", the plan's "+28 AP for 30 sec" or "+28 AP": the stats before the comma or the duration. A
	-- percent buff ("+50% run speed") is not an amount to compare: Other.
	local statAmount, stats = effect:match("^%+(%d+) (.-), ")
	if not statAmount then statAmount, stats = effect:match("^%+(%d+) (.-) for %d") end
	if not statAmount then statAmount, stats = effect:match("^%+(%d+) ([^%%]+)$") end
	if not statAmount then return nil end
	-- A plan's "+35 melee AP" is the game's "+35 AP".
	stats = stats:gsub("^melee AP$", "AP")
	local titles, weightKeys = {}, {}
	for part in (stats .. " and "):gmatch("(.-) and ") do
		titles[#titles + 1] = statTitles[part] or part
		-- "spell fire damage" or "fire spell damage": the school's gear weight.
		local school = part:match("^spell (%a+) damage$") or part:match("^(%a+) spell damage$")
		weightKeys[#weightKeys + 1] = school and { "ITEM_MOD_" .. school:upper() .. "_DAMAGE_DONE_SHORT" } or statWeightKeys[part] or {}
	end
	local title = table.concat(titles, " and ")
	-- "+25 Agi, +2% crit": the crit adds to the worth, not to the section. On Int or Spi (the Owl, the Whale) it is spell crit.
	local isPhysical = stats:find("Str") or stats:find("Agi") or stats:find("AP")
	local critPercent = isPhysical and tonumber(effect:match(", %+(%d+)%% crit") or 0) or 0
	return { kind = "stat", key = stats:lower(), title = title:sub(1, 1):upper() .. title:sub(2), amount = tonumber(statAmount), weightKeys = weightKeys,
		critPercent = critPercent, titles = titles }
end

-- An item name's family and tier: "Elixir of Minor Defense" is "Elixir of Defense" tier 11, "Scroll of Stamina III"
-- is "Scroll of Stamina" tier 33. Minor < Lesser < no word < Great(er) < Superior, Mighty < Major.
local tierByWord = { Minor = 1, Lesser = 2, Great = 4, Greater = 4, Superior = 5, Mighty = 5, Major = 6 }
local tierByNumeral = { II = 2, III = 3, IV = 4, V = 5, VI = 6 }
local function nameFamily(name)
	local base, numeral = name:match("^(.-) ([IV]+)$")
	local numeralTier = base and tierByNumeral[numeral]
	if not numeralTier then base, numeralTier = name, 1 end
	local wordTier, words = 3, {}
	for word in base:gmatch("%S+") do
		if tierByWord[word] then wordTier = tierByWord[word] else words[#words + 1] = word end
	end
	return table.concat(words, " "), wordTier * 10 + numeralTier
end

-- Every class plan's pick ids: of two game-file items with one name, the one a plan uses is the real one.
local function planPickIDs()
	local ids = {}
	for _, consumablePlan in ipairs(allConsumablePlans()) do
		for _, band in ipairs(consumablePlan.bands) do
			for _, pick in ipairs(band.picks) do ids[pick.itemIDs[1]] = true end
		end
	end
	return ids
end

-- One game-file entry per name: the plan's id, else the one with the highest required level (the level 1 copies, like two
-- of the three Swiftness Potions, are not the AH ones). Level 1 is no better than none: Rumsey Rum Dark needs no level.
local entryByName
local function entriesByName()
	if entryByName then return entryByName end
	entryByName = {}
	local planIDs = planPickIDs()
	for _, entry in ipairs(Planner.consumableNames) do
		local kept = entryByName[entry[2]]
		local isBetter = not kept or (planIDs[entry[1]] and not planIDs[kept[1]]) or (planIDs[entry[1]] == planIDs[kept[1]] and math.max(entry[3], 1) > math.max(kept[3], 1))
		if isBetter then entryByName[entry[2]] = entry end
	end
	return entryByName
end

-- What the add field searches: the game-file list, then the class plans' picks it lacks, as its entries (Blinding Powder
-- is junk in the game files, Dark Rune a trade good).
local searchedLists
local function addFieldLists()
	if searchedLists then return searchedLists end
	local planOnly, listed = {}, {}
	for _, consumablePlan in ipairs(allConsumablePlans()) do
		for _, band in ipairs(consumablePlan.bands) do
			for _, pick in ipairs(band.picks) do
				local itemID = pick.itemIDs[1]
				if not listed[itemID] and not consumableEntry(itemID) and not isCampItem(itemID) then
					listed[itemID] = true
					planOnly[#planOnly + 1] = { itemID, pick.name, pick.level, Planner.ItemGroup(itemID) }
				end
			end
		end
	end
	searchedLists = { Planner.consumableNames, planOnly }
	return searchedLists
end

-- Family key ("potion:Mana Potion") to its items { itemID, level, tier }, one per name.
local familyItems
local function itemsByFamily()
	if familyItems then return familyItems end
	familyItems = {}
	for name, entry in pairs(entriesByName()) do
		local family, tier = nameFamily(name)
		local key = entry[4] .. ":" .. family
		familyItems[key] = familyItems[key] or {}
		table.insert(familyItems[key], { itemID = entry[1], level = entry[3], tier = tier })
	end
	return familyItems
end

-- An item's family key and tier, or nil for an item the game-file list lacks. Static data: cached for good.
local familyByItemID = {}
local function familyOf(itemID)
	local known = familyByItemID[itemID]
	if not known then
		local entry = consumableEntry(itemID)
		if entry then
			local family, tier = nameFamily(entry[2])
			known = { entry[4] .. ":" .. family, tier }
		else
			known = {}
		end
		familyByItemID[itemID] = known
	end
	return known[1], known[2]
end

-- An item's family key ("weapon:Deadly Poison"), or nil for an item the game-file list lacks.
function Planner.ConsumableFamily(itemID)
	return (familyOf(itemID))
end

-- What an item gives, for items of one stat whose names share nothing (Slimy Smoothie +3 Spi, Calcified Smoothie +10
-- Spi): the stat key and the amount. Only from static data (a food's Well Fed buff, a plan's text), so a list never
-- changes while spell texts load. Not bandages: they go by First Aid skill.
local function statOf(fileGroup, effect, weapon, idIndex)
	if fileGroup == "bandage" then return nil end
	-- "+1.5 DPS (arrow or bullet)": the pick's first item is the arrow, its second the bullet.
	local damage, firstKind, secondKind = effect:match("^%+([%d%.]+) DPS %((%a+) or (%a+)%)")
	if damage then return "ammo:" .. (idIndex == 2 and secondKind or firstKind), tonumber(damage) end
	local section = effectSection((effect:gsub("^(%d+ mana per )", "+%1")))
	if not section then return nil end
	return fileGroup .. ":" .. section.key .. ":" .. (weapon or ""), section.amount
end

-- Item id to its stat key and amount, and stat key to the items to move up to { itemID, level, amount, isPick }: every
-- food with a buff in the game files, and the picks of the class plans. An alt line has a stat, but nothing moves up to it.
local statByItemID, itemsByStat
local function readStats()
	statByItemID, itemsByStat = {}, {}
	local function add(itemID, fileGroup, effect, weapon, level, isPick, isTarget, idIndex)
		local key, amount = statOf(fileGroup, effect, weapon, idIndex)
		if not key then return end
		statByItemID[itemID] = statByItemID[itemID] or { key = key, amount = amount }
		if not isTarget then return end
		itemsByStat[key] = itemsByStat[key] or {}
		table.insert(itemsByStat[key], { itemID = itemID, level = level, amount = amount, isPick = isPick })
	end
	local planIDs, seen = planPickIDs(), {}
	for _, entry in ipairs(Planner.consumableNames) do
		if entry[4] == "food" and entry[5] then
			seen[entry[1]] = true
			-- Of two foods with one name only the real one is a target (a level 1 Tender Wolf Steak copy gives +15 Agi).
			add(entry[1], "food", entry[5], nil, entry[3], planIDs[entry[1]] == true, entriesByName()[entry[2]] == entry)
		end
	end
	-- Every plan's picks before any alt line, so an item that is both is a target.
	for _, listName in ipairs({ "picks", "alts" }) do
		for _, consumablePlan in ipairs(allConsumablePlans()) do
			for _, band in ipairs(consumablePlan.bands) do
				for _, planItem in ipairs(band[listName] or {}) do
					local isPick = listName == "picks"
					for idIndex, itemID in ipairs(planItem.itemIDs) do
						local entry = consumableEntry(itemID)
						local fileGroup = entry and entry[4] or Planner.ItemGroup(itemID)
						-- Only ammo has another item of its own second; any other pick's more ids just count as having it.
						if not seen[itemID] and (idIndex == 1 or fileGroup == "ammo") then
							seen[itemID] = true
							add(itemID, fileGroup, planItem.effect, planItem.weapon, entry and entry[3] or planItem.level, isPick, isPick and entry ~= nil, idIndex)
						end
					end
				end
			end
		end
	end
end

-- The item of the same stat that gives the most at a level, more than the item itself and only one that needs a level
-- above fromLevel. Of two that give the same: a class plan's pick, then the lower level (it does not change again for the
-- same amount), then the lower id. An item with no known amount (Elixir of Greater Spirit is in no plan) goes by the
-- item it moved up from, else by any of its name family.
local function strongestOfStat(itemID, movedFromID, level, fromLevel)
	if not statByItemID then readStats() end
	local stat, best = statByItemID[itemID] or statByItemID[movedFromID], nil
	for _, member in ipairs(not stat and itemsByFamily()[familyOf(itemID) or ""] or {}) do
		local memberStat = statByItemID[member.itemID]
		if memberStat then stat = { key = memberStat.key, amount = 0 } end
	end
	for _, item in ipairs(stat and itemsByStat[stat.key] or {}) do
		if item.level <= level and item.level > fromLevel and item.amount > stat.amount then
			local isBetter
			if not best or item.amount ~= best.amount then isBetter = not best or item.amount > best.amount
			elseif item.isPick ~= best.isPick then isBetter = item.isPick
			elseif item.level ~= best.level then isBetter = item.level < best.level
			else isBetter = item.itemID < best.itemID end
			if isBetter then best = item end
		end
	end
	return best and best.itemID or itemID
end

-- The strongest item of an item's family (by name, then by the stat it gives) usable at a level, never weaker than the
-- item, and only one that needs a level above fromLevel: a Lesser Troll's Blood Elixir added at 12 is a Troll's Blood
-- Elixir from level 26, one added at 30 stays what it is. fromLevel nil (added before the level was kept): it stays.
function Planner.StrongestOfFamily(itemID, level, fromLevel)
	local key, tier = familyOf(itemID)
	local best = itemID
	for _, item in ipairs(key and itemsByFamily()[key] or {}) do
		if item.tier > tier and item.level <= level and item.level > (fromLevel or level)
			-- A poison grows only into one a recipe makes: Deadly Poison V needs a book with no known drop.
			and (Planner.PoisonRecipe(item.itemID) or not Planner.PoisonRecipe(itemID)) then
			best, tier = item.itemID, item.tier
		end
	end
	return strongestOfStat(best, itemID, level, fromLevel or level)
end

local function ownedCount(itemID, ownership)
	return ((ownership.carriedBags or ownership.bags)[itemID] or 0) + (ownership.bank[itemID] or 0) + ((ownership.inMail or {})[itemID] or 0)
end

local function carryRow(category, pick, ownership, need, defaultNeed, countKey)
	local carriedBags = ownership.carriedBags or ownership.bags
	local bags, bank, inMail = countOf(pick.itemIDs, carriedBags), countOf(pick.itemIDs, ownership.bank), countOf(pick.itemIDs, ownership.inMail or {})
	return {
		category = category, pick = pick, bags = bags, bank = bank, inMail = inMail, have = bags + bank + inMail,
		need = need, defaultNeed = defaultNeed, countKey = countKey,
		mailCount = ownership.loggedInBags and countOf(pick.itemIDs, ownership.loggedInBags) or nil,
		craftRecipe = (ownership.craftRecipes or {})[pick.itemIDs[1]],
		group = Planner.ItemGroup(pick.itemIDs[1]), isBlocked = false,
	}
end

-- What the quests of the short quest consumables (Ground Scorpok Assay) still take: a row per item, right after the first
-- short consumable that takes it, with the sum of all.
local function withQuestReagents(rows, removedRows, ownership, ownCounts, removed, bandMinLevel)
	local neededFor = {}
	for _, row in ipairs(rows) do
		local quest = Planner.questConsumables[row.pick.itemIDs[1]]
		if quest then
			local short = math.max(0, row.need - row.have)
			row.reagents, row.canTurnIn = {}, short > 0
			for index, reagent in ipairs(quest.reagents) do
				local owned = ownedCount(reagent.itemID, ownership)
				row.reagents[index] = { reagent = reagent, have = owned, need = reagent.count * short }
				row.canTurnIn = row.canTurnIn and ((ownership.carriedBags or ownership.bags)[reagent.itemID] or 0) >= reagent.count
				if short > 0 then
					local needed = neededFor[reagent.itemID] or { total = 0 }
					neededFor[reagent.itemID] = needed
					needed.total = needed.total + reagent.count * short
					needed[#needed + 1] = { name = row.pick.name, count = reagent.count * short, countKey = row.countKey }
				end
			end
		end
	end
	if not next(neededFor) then return rows end
	local allRows = {}
	for _, row in ipairs(rows) do
		allRows[#allRows + 1] = row
		for _, part in ipairs(row.need > row.have and row.reagents or {}) do
			local itemID = part.reagent.itemID
			local needed = neededFor[itemID]
			if needed then
				neededFor[itemID] = nil
				local countKey = "quest:" .. itemID
				local pick = { category = countKey, level = 0, itemIDs = { itemID }, name = part.reagent.name, source = "ah" }
				local reagentRow = carryRow({ name = countKey, carry = needed.total }, pick, ownership, (ownCounts or {})[countKey] or needed.total,
					needed.total, countKey)
				reagentRow.neededFor = needed
				local shownRows = isRemovedAt(removed, countKey, bandMinLevel) and removedRows or allRows
				shownRows[#shownRows + 1] = reagentRow
			end
		end
	end
	return allRows
end

-- One row per category with a pick at this level (two stone rows when weaponKind is nil): pick, have, mailCount,
-- need, group, isBlocked, weapon. Removed rows go to the second list; added items get a row after the plan's.
function Planner.CarryRows(consumablePlan, band, level, ownership, professions, weaponKind, ownCounts, carryChanges)
	local rows, removedRows = {}, {}
	local removed = carryChanges and carryChanges.removed or {}
	for _, category in ipairs(consumablePlan.categories) do
		local shownPicks = {}
		local skill = category.needs and Planner.ProfessionRank(professions, category.needs)
		for _, kind in ipairs(weaponKindsFor(weaponKind)) do
			local pick
			for _, candidate in ipairs(band.picks) do
				if candidate.category == category.name and candidate.level <= level and fitsWeaponKind(candidate, kind) then pick = candidate end
			end
			if pick and pick.skill and skill then pick = pickForSkill(consumablePlan, category.name, skill, level) or pick end
			if pick and pick ~= shownPicks[#shownPicks] then shownPicks[#shownPicks + 1] = pick end
		end
		for _, pick in ipairs(shownPicks) do
			local defaultNeed = Planner.CarryCount(category, pick)
			local weapon = weaponKind == nil and pick.weapon or nil
			-- Two stone rows side by side each keep their own count and removal.
			local countKey = weapon and (category.name .. ":" .. weapon) or category.name
			-- A swapped pick shows the cheaper item in every band with that pick, while the level allows it; the pick
			-- and the earlier swapped items still count.
			local swap = carryChanges and carryChanges.swaps and carryChanges.swaps[pick.itemIDs[1]]
			local swappedEntry = swap and consumableEntry(swap.itemID)
			local swappedFrom, planItemIDs
			if swappedEntry and swappedEntry[3] <= level then
				local swapped, listed = {}, { [swap.itemID] = true }
				for key, value in pairs(pick) do swapped[key] = value end
				swapped.itemIDs = { swap.itemID }
				for _, ids in ipairs({ pick.itemIDs, swap.alsoCounts or {} }) do
					for _, itemID in ipairs(ids) do
						if not listed[itemID] then
							listed[itemID] = true
							swapped.itemIDs[#swapped.itemIDs + 1] = itemID
						end
					end
				end
				local vendorPrice = Planner.VendorPrice(swap.itemID)
				swapped.name, swapped.source = swappedEntry[2], vendorPrice and vendorPrice > 0 and "vendor" or "ah"
				pick, swappedFrom, planItemIDs = swapped, pick.itemIDs[1], pick.itemIDs
			end
			local row = carryRow(category, pick, ownership, (ownCounts or {})[countKey] or defaultNeed, defaultNeed, countKey)
			row.swappedFrom, row.planItemIDs = swappedFrom, planItemIDs
			row.isBlocked = category.needs ~= nil and Planner.KnowsProfession(professions, category.needs) == false
			row.weapon = weapon
			local shownRows = isRemovedAt(removed, countKey, band.minLevel) and removedRows or rows
			shownRows[#shownRows + 1] = row
		end
	end
	for _, added in ipairs(carryChanges and carryChanges.added or {}) do
		local countKey = "item:" .. added.itemID
		-- Unique, so the bags hold one; it was added with a reagent's 20 before. A type's count goes before the saved one: that
		-- was only the default when it was added, a count set by hand is in ownCounts.
		local defaultNeed = Planner.questConsumables[added.itemID] and 1 or Planner.TypeCarryCount(added.itemID) or added.count
		local category = { name = countKey, carry = defaultNeed }
		local shownID = Planner.StrongestOfFamily(added.itemID, level, added.addedLevel)
		local vendorPrice = Planner.VendorPrice(shownID)
		local pick = { category = countKey, level = 0, itemIDs = { shownID }, name = added.name, effect = added.effect or "",
			source = vendorPrice and vendorPrice > 0 and "vendor" or "ah" }
		-- A poison no recipe makes (an added Deadly Poison V) is crafted as its family's best one (Deadly Poison IV) on the
		-- Poisons card, so the tile counts that one too.
		local madeInstead = Planner.FamilyPoisonRecipe(shownID, level)
		if madeInstead then pick.itemIDs[2] = madeInstead.itemID end
		if shownID ~= added.itemID then pick.name, pick.effect = consumableEntry(shownID)[2], Planner.ConsumableEffect(shownID) or "" end
		-- What a swap replaced still counts (Planner.SwapCarryRow).
		for _, itemID in ipairs(added.alsoCounts or {}) do
			if itemID ~= shownID then pick.itemIDs[#pick.itemIDs + 1] = itemID end
		end
		local row = carryRow(category, pick, ownership, (ownCounts or {})[countKey] or defaultNeed, defaultNeed, countKey)
		row.addedItem = added
		row.isBlocked = row.group == "bandage" and Planner.KnowsProfession(professions, "First Aid") == false
		rows[#rows + 1] = row
	end
	-- Plan rows: one per family (Minor and Lesser Mana Potion), the strongest. An added row never shows an item twice (the
	-- plan row stays), hides the weaker plan rows of its family, and is never hidden by a stronger one: the player picked
	-- the cheaper Frenzy Potion over the plan's Major Frenzy Potion.
	local keptRows, bestByFamily, shownItemIDs = {}, {}, {}
	local function familyKey(row)
		local itemID = row.pick.itemIDs[1]
		local key, tier = familyOf(itemID)
		return key or ("item:" .. itemID), tier or 0
	end
	for _, row in ipairs(rows) do
		if not row.addedItem then
			local key, tier = familyKey(row)
			local best = bestByFamily[key]
			if not best then
				bestByFamily[key] = { tier = tier, index = #keptRows + 1 }
				keptRows[#keptRows + 1] = row
			elseif tier > best.tier then
				keptRows[best.index], best.tier = row, tier
			end
		end
	end
	local addedTiers = {}
	for _, row in ipairs(keptRows) do
		shownItemIDs[row.pick.itemIDs[1]] = row
		-- An added copy of a swapped pick's own item ties to it: its tile would count the same items twice.
		if row.swappedFrom then shownItemIDs[row.swappedFrom] = shownItemIDs[row.swappedFrom] or row end
	end
	for _, row in ipairs(rows) do
		local itemID = row.pick.itemIDs[1]
		local shownRow = shownItemIDs[itemID]
		if row.addedItem and shownRow then
			shownRow.tiedAdded = shownRow.tiedAdded or {}
			table.insert(shownRow.tiedAdded, row.addedItem)
			-- A count set by hand goes on when the item moves up to one that shows already. It is that row's default, so
			-- another count typed there is saved.
			local ownCount = (ownCounts or {})[row.countKey]
			if ownCount and not (ownCounts or {})[shownRow.countKey] then shownRow.need, shownRow.defaultNeed = ownCount, ownCount end
		elseif row.addedItem then
			shownItemIDs[itemID] = row
			local key, tier = familyKey(row)
			addedTiers[key] = math.max(addedTiers[key] or 0, tier)
			keptRows[#keptRows + 1] = row
		end
	end
	local shownRows = {}
	for _, row in ipairs(keptRows) do
		local key, tier = familyKey(row)
		if row.addedItem or not addedTiers[key] or tier >= addedTiers[key] then shownRows[#shownRows + 1] = row end
	end
	return withQuestReagents(shownRows, removedRows, ownership, ownCounts, removed, band.minLevel), removedRows
end

-- What only skipped quest consumables take is skipped with them; one a bought one takes too counts only that share.
local function leaveOutSkippedQuests(row, skipped)
	local wanted = 0
	for _, needed in ipairs(row.neededFor) do
		if not skipped[needed.countKey] then wanted = wanted + needed.count end
	end
	row.isSkippedByQuest = wanted == 0
	row.isSkipped = row.isSkipped or row.isSkippedByQuest
	if wanted > 0 and row.need == row.defaultNeed then row.need, row.defaultNeed = wanted, wanted end
end

-- The carry rows and the camp rows of a band, with the player's own counts and changes: what the tab and the refill
-- notice show. Then the removed carry and camp rows, for the add field.
function Planner.BandRows(plan, consumablePlan, band, ownership, professions, weaponKind)
	local ownCounts, carryChanges = Planner.CarryCounts(plan.classFile, plan.characterGUID), Planner.CarryChanges(plan.classFile, plan.characterGUID)
	local level = Planner.BandViewLevel(band, plan.level)
	local rows, removedRows = Planner.CarryRows(consumablePlan, band, level, ownership, professions, weaponKind, ownCounts, carryChanges)
	local campRows, removedCampRows = Planner.CampRows(Fika.camps, ownership, professions, ownCounts, Planner.PreferredCamps(band, level), carryChanges.removed)
	-- A kit added before its profession was learned: the camp row, which counts the materials too, takes its place.
	local campRowByItemID, shownRows = {}, {}
	for _, row in ipairs(campRows) do campRowByItemID[row.camp.itemID] = row end
	for _, row in ipairs(rows) do
		local campRow = row.addedItem and campRowByItemID[row.pick.itemIDs[1]]
		if campRow then campRow.tiedAdded = { row.addedItem } else shownRows[#shownRows + 1] = row end
	end
	local skipped = carryChanges.skipped or {}
	for _, bandRows in ipairs({ shownRows, campRows }) do
		for _, row in ipairs(bandRows) do
			row.isSkipped = skipped[row.countKey] == true
			if row.neededFor then leaveOutSkippedQuests(row, skipped) end
		end
	end
	return shownRows, campRows, removedRows, removedCampRows
end

-- Packs the groups on a grid, left to right; a group that does not fit starts a new line, and the last group of a full
-- line stretches to its end. Returns per group { line, column (from 0), span }.
function Planner.PackGroups(spans, columns)
	local placed, line, used = {}, 1, 0
	for index, span in ipairs(spans) do
		if used > 0 and used + span > columns then
			placed[index - 1].span = columns - placed[index - 1].column
			line, used = line + 1, 0
		end
		placed[index] = { line = line, column = used, span = span }
		used = used + span
	end
	return placed
end

-- What the add field suggests for a group (nil for all): its removed rows, then the band's alt lines not shown
-- already, then for food the Well Fed foods of the game files.
function Planner.AddSuggestions(consumablePlan, band, level, groupKey, shownRows, removedRows)
	local suggestions, shownIDs = {}, {}
	local function isInGroup(itemID) return groupKey == nil or Planner.ItemGroup(itemID) == groupKey end
	for _, row in ipairs(shownRows) do
		for _, itemID in ipairs(row.pick and row.pick.itemIDs or {}) do shownIDs[itemID] = true end
	end
	for _, row in ipairs(removedRows) do
		local itemID = row.camp and row.camp.itemID or row.pick.itemIDs[1]
		if isInGroup(itemID) then
			suggestions[#suggestions + 1] = {
				itemID = itemID, name = row.camp and row.camp.name or row.pick.name, effect = row.camp and row.camp.profession or row.pick.effect,
				count = row.need, defaultCount = row.defaultNeed, removedKey = row.countKey,
			}
			shownIDs[itemID] = true
		end
	end
	local categoryByName = {}
	for _, category in ipairs(consumablePlan.categories) do categoryByName[category.name] = category end
	for _, alt in ipairs(band.alts or {}) do
		if alt.level <= level and isInGroup(alt.itemIDs[1]) and not shownIDs[alt.itemIDs[1]] then
			shownIDs[alt.itemIDs[1]] = true
			suggestions[#suggestions + 1] = { itemID = alt.itemIDs[1], name = alt.name, effect = alt.effect, count = Planner.CarryCount(categoryByName[alt.category], alt) }
		end
	end
	return suggestions
end

-- Whether a class can use an item: the game files' class mask (warrior 1, paladin 2, hunter 4, rogue 8, priest 16,
-- shaman 64, mage 128, warlock 256, druid 1024), or every class without one.
local classBits = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024 }
local function isForClass(entry, classFile)
	local bit = classBits[classFile]
	return not (entry.classes and bit) or math.floor(entry.classes / bit) % 2 == 1
end

-- What one point of a section's stats is worth to the class: each stat's best gear weight, summed.
local function statWorth(weightKeys, weights)
	local worth = 0
	for _, keys in ipairs(weightKeys) do
		local best = 0
		for _, key in ipairs(keys) do best = math.max(best, weights[key] or 0) end
		worth = worth + best
	end
	return worth
end

-- The Elixirs and scrolls group in runs by stat: each stat counts only its strongest elixir or scroll, and only one
-- 2% crit (basics/items.md). rows: carry rows; effectOf(row) their short effect. A two-stat item goes in the stat the
-- class weights more (the first on a tie); crit elixirs in their stat. Returns the rows in order, each with runTitle on
-- the first of its run, strongerRow when it is not the first of its run (the stronger or a tie) and critRow when another item's 2% crit
-- counts instead of its own. No stat: one "Other" run, last.
function Planner.BuffRuns(rows, effectOf, weights)
	local runs, runByKey, otherRun = {}, {}, nil
	for index, row in ipairs(rows) do
		local text = effectOf(row)
		local effect = effectSection(text)
		local run, amount
		if effect and effect.kind == "stat" then
			-- Each stat of the item, also the second of the plan's "+18 Str, +18 Agi, 30 min" that effectSection drops.
			local stats = {}
			for statAmount, statText in text:gmatch("%+(%d+) ([^,%%]+)") do
				local part = effectSection("+" .. statAmount .. " " .. statText .. ", ")
				if part and part.kind == "stat" then
					for position, title in ipairs(part.titles) do
						stats[#stats + 1] = { title = title, weightKeys = part.weightKeys[position], amount = part.amount }
					end
				end
			end
			local best, bestWorth = stats[1], -1
			for _, stat in ipairs(stats) do
				local worth = weights and statWorth({ stat.weightKeys }, weights) or 0
				if worth > bestWorth then best, bestWorth = stat, worth end
			end
			amount = best.amount
			local key = best.title:sub(1, 1):upper() .. best.title:sub(2)
			run = runByKey[key]
			if not run then
				run = { title = key, rows = {}, worth = 0 }
				runByKey[key] = run
				runs[#runs + 1] = run
			end
			local critWorth = bestWorth > 0 and effect.critPercent * (weights.ITEM_MOD_CRIT_RATING_SHORT or 0) or 0
			run.worth = math.max(run.worth, math.max(bestWorth, 0) * amount + critWorth)
		else
			otherRun = otherRun or { title = "Other", rows = {}, worth = -1 }
			run = otherRun
		end
		-- Any 2% crit, spell crit too (the Owl, the Whale): only one of them counts.
		local hasCrit = (text or ""):find(", %+%d+%% crit") ~= nil
		run.rows[#run.rows + 1] = { row = row, index = index, amount = amount or 0, critPercent = effect and effect.critPercent or 0,
			hasCrit = hasCrit }
	end
	table.sort(runs, function(first, second)
		if first.worth ~= second.worth then return first.worth > second.worth end
		return first.title < second.title
	end)
	if otherRun then runs[#runs + 1] = otherRun end
	local ordered, critRow = {}, nil
	for _, run in ipairs(runs) do
		table.sort(run.rows, function(first, second)
			if first.amount ~= second.amount then return first.amount > second.amount end
			if first.critPercent ~= second.critPercent then return first.critPercent > second.critPercent end
			return first.index < second.index
		end)
		for position, entry in ipairs(run.rows) do
			entry.row.runTitle = position == 1 and run.title or nil
			entry.row.runName = run.title
			-- A tie adds nothing either: one item per stat counts.
			entry.row.strongerRow = run ~= otherRun and position > 1 and run.rows[1].row or nil
			entry.row.strongerAmount, entry.row.runAmount = entry.row.strongerRow and run.rows[1].amount or nil, entry.amount
			-- The first crit item of the most worth runs keeps its crit; the others' tooltips name it.
			entry.row.critRow = nil
			if entry.hasCrit then
				if critRow then entry.row.critRow = critRow else critRow = entry.row end
			end
			ordered[#ordered + 1] = entry.row
		end
	end
	return ordered
end

-- The cheaper way to buy one: its price and "vendor" or "ah", or nil.
local function cheaperPrice(itemID)
	local auctionPrice, vendorPrice = Planner.AuctionPlanPrice(itemID), Planner.VendorPrice(itemID)
	if vendorPrice and vendorPrice > 0 and (not auctionPrice or vendorPrice <= auctionPrice) then return vendorPrice, "vendor" end
	if auctionPrice then return auctionPrice, "ah" end
	return nil
end

-- What an item does by the game's data only: a food's Well Fed buff, else its use spell (Planner.GameEffect). Never the
-- plan's text, which one sharpening stone and one weightstone share. A food whose buff the data lacks but whose spell
-- names Well Fed has none: its first sentence alone would match plain food. Second: false while game data still loads.
local function gameOnlyEffect(itemID)
	local entry = consumableEntry(itemID)
	if entry and entry[4] == "food" then
		if entry[5] then return entry[5], true end
		local _, spellID = C_Item.GetItemSpell(itemID)
		local description = spellID and C_Spell.GetSpellDescription(spellID)
		if description and description:lower():find("well fed", 1, true) then return nil, true end
	end
	local effect = Planner.GameEffect(itemID)
	return effect, effect ~= nil or isGameEffectKnown(itemID)
end

-- The AH price unless the AH answered "none listed" this visit, else the vendor's when not dearer, and its source.
local function listedPrice(itemID)
	local auctionPrice
	local _, _, _, isNoneListed = Planner.ItemAuctionPrice(itemID)
	auctionPrice = not isNoneListed and Planner.AuctionPlanPrice(itemID) or nil
	local vendorPrice = Planner.VendorPrice(itemID)
	if vendorPrice and vendorPrice > 0 and (not auctionPrice or vendorPrice <= auctionPrice) then return vendorPrice, "vendor" end
	if auctionPrice then return auctionPrice, "ah" end
	return nil
end

-- The foods by their Well Fed buff, and the game-file items of each group (no camp objects). Static: built on first use.
local foodsByEffect, entriesByGroup = nil, {}
local function groupEntries(group)
	local entries = entriesByGroup[group]
	if not entries then
		entries = {}
		for _, entry in ipairs(Planner.consumableNames) do
			if entry[4] == group and not isCampItem(entry[1]) then entries[#entries + 1] = entry end
		end
		entriesByGroup[group] = entries
	end
	return entries
end
local function foodsWithBuff(buff)
	if not foodsByEffect then
		foodsByEffect = {}
		for _, entry in ipairs(Planner.consumableNames) do
			local entryBuff = entry[4] == "food" and entry[5]
			if entryBuff then
				local foods = foodsByEffect[entryBuff]
				if not foods then
					foods = {}
					foodsByEffect[entryBuff] = foods
				end
				foods[#foods + 1] = entry
			end
		end
	end
	return foodsByEffect[buff] or {}
end

-- "itemID:level:class" to { effect, twins }: the items of its group with the same effect, usable by the class at the
-- level. Effects do not change with prices, so a list is made once; one that met an effect still loading is not kept.
local twinsByKey = {}
local function twinsOf(itemID, effect, level, classFile)
	local key = itemID .. ":" .. level .. ":" .. classFile
	local known = twinsByKey[key]
	if known and known.effect == effect then return known.twins end
	local ownEntry = consumableEntry(itemID)
	local isWellFed = ownEntry and ownEntry[4] == "food" and ownEntry[5]
	local twins, isLoading = {}, false
	for _, entry in ipairs(isWellFed and foodsWithBuff(effect) or groupEntries(Planner.ItemGroup(itemID))) do
		if entry[1] ~= itemID and entry[3] <= level and not (ownEntry and entry[2] == ownEntry[2]) and isForClass(entry, classFile) then
			local twinEffect, isKnown = gameOnlyEffect(entry[1])
			if twinEffect == effect then twins[#twins + 1] = entry end
			isLoading = isLoading or not isKnown
		end
	end
	if not isLoading then twinsByKey[key] = { effect = effect, twins = twins } end
	return twins
end

-- The cheapest item a carry row could have instead: same group, the same effect by the game's data, usable by the class
-- at the level, not shown on the list (shownIDs), priced lower: the AH price unless none is listed, else the vendor's.
-- Returns { itemID, name, effect, each, source ("ah" or "vendor") } and the row item's own price, or nil. Pet food has
-- none: the pet eats only its own diet.
function Planner.CheaperSameEffect(row, level, classFile, shownIDs)
	if row.category and row.category.name == "Pet food" then return nil end
	local itemID = row.pick.itemIDs[1]
	-- The price first: reading an effect parses the spell's text once per item.
	local ownEach = cheaperPrice(itemID)
	if not ownEach then return nil end
	local effect = gameOnlyEffect(itemID)
	if not effect then return nil end
	local best
	for _, entry in ipairs(twinsOf(itemID, effect, level, classFile)) do
		if not (shownIDs or {})[entry[1]] then
			local each, source = listedPrice(entry[1])
			if each and each < ownEach and (not best or each < best.each) then
				best = { itemID = entry[1], name = entry[2], effect = effect, each = each, source = source }
			end
		end
	end
	return best, best and ownEach
end

local function byPriceThenName(first, second)
	if (first.price ~= nil) ~= (second.price ~= nil) then return first.price ~= nil end
	if first.price and first.price ~= second.price then return first.price < second.price end
	return first.name < second.name
end

-- Item Enhancement and Scope: they stay on the gear.
local permanentSubclasses = { [6] = true, [14] = true }
-- An item the add field takes by id or link: one of the game-file consumables, a camp object, a plan's pick (Dark Rune
-- is a trade good) or what the client calls a consumable. Not Linen Cloth, a sword or an armor kit (it stays on the gear).
local function isConsumableItem(itemID)
	if consumableEntry(itemID) or isCampItem(itemID) or planPickIDs()[itemID] then return true end
	local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
	return classID == Enum.ItemClass.Consumable and not permanentSubclasses[subclassID]
end

-- The add field's list as sections { key, kind, title, choices, isFolded }: what the class can use and the AH, a vendor
-- or its crafting gives. Health and mana: the best amount, cheapest first; stats: by what the gear weights make them worth.
function Planner.AddChoices(context, groupKey, text)
	local carriedRows = {}
	for _, row in ipairs(context.shownRows) do
		-- After a swap only the shown item: unchecking an item it still counts would take the new tile off.
		local carriedIDs = row.camp and { row.camp.itemID } or (row.addedItem or row.swappedFrom) and { row.pick.itemIDs[1] } or row.pick.itemIDs
		for _, itemID in ipairs(carriedIDs) do carriedRows[itemID] = carriedRows[itemID] or row end
		-- An added item that moved up is still checked under its own name: a click takes it off.
		if row.addedItem then carriedRows[row.addedItem.itemID] = carriedRows[row.addedItem.itemID] or row end
	end
	local function choice(itemID, name, level, count)
		local price, priceSource = cheaperPrice(itemID)
		local item = { itemID = itemID, name = name, level = level, effect = Planner.ConsumableEffect(itemID), isCarried = carriedRows[itemID] ~= nil,
			carriedRow = carriedRows[itemID], count = count or Planner.GroupCarryCount(Planner.ItemGroup(itemID), itemID), price = price, priceSource = priceSource }
		local camp = campOfItem(itemID)
		if camp then
			local _, rank = campProfession(camp, context.professions)
			-- The section names the profession; the object's own tooltip says what it does.
			item.camp, item.effect, item.missingSkill = camp, nil, rank and rank < camp.skill and ("Skill " .. camp.skill) or nil
		end
		return item
	end
	text = strtrim(text or "")
	if text ~= "" then
		local choices = {}
		local isOneItem = text:match("^%d+$") or text:match("item[=:]%d+")
		-- A carried copy (the level 1 Swiftness Potion) shows instead of the AH one, so its check box takes it off.
		local addedIDByName, removedRowByID = {}, {}
		for _, row in ipairs(context.removedRows or {}) do removedRowByID[row.camp and row.camp.itemID or row.pick.itemIDs[1]] = row end
		for _, row in ipairs(context.shownRows) do
			if row.addedItem then addedIDByName[row.addedItem.name] = row.addedItem.itemID end
		end
		for _, result in ipairs(Planner.SearchConsumables(text, 200)) do
			if isOneItem and isConsumableItem(result.itemID) or not isOneItem and (groupKey == nil or Planner.ItemGroup(result.itemID) == groupKey) then
				local itemID = not isOneItem and not carriedRows[result.itemID] and addedIDByName[result.name] or result.itemID
				local found = choice(itemID, result.name, result.level)
				-- A removed plan row comes back as itself, not as an added item beside it.
				local removedRow = not found.isCarried and removedRowByID[itemID]
				if removedRow then found.count, found.defaultCount, found.removedKey = removedRow.need, removedRow.defaultNeed, removedRow.countKey end
				choices[#choices + 1] = found
			end
		end
		return { { key = "search", kind = "search", choices = choices } }
	end

	local candidates, listedIDs, listedNames = {}, {}, {}
	for _, suggestion in ipairs(Planner.AddSuggestions(context.consumablePlan, context.band, context.level, groupKey, context.shownRows, context.removedRows)) do
		local entry = consumableEntry(suggestion.itemID)
		suggestion.level = entry and entry[3] or 0
		suggestion.isCarried, suggestion.camp = false, campOfItem(suggestion.itemID)
		if suggestion.camp then suggestion.effect = nil end
		suggestion.price, suggestion.priceSource = cheaperPrice(suggestion.itemID)
		candidates[#candidates + 1] = suggestion
		listedIDs[suggestion.itemID], listedNames[suggestion.name] = true, true
	end
	local entries = {}
	for _, list in ipairs(addFieldLists()) do
		for _, entry in ipairs(list) do
			local entryGroup = Planner.ItemGroup(entry[1])
			if (groupKey == nil or entryGroup == groupKey) and entry[3] <= context.band.maxLevel and isForClass(entry, context.classFile) and not listedIDs[entry[1]]
				and not (entryGroup == "bandage" and context.isBandageHidden) then
				entries[#entries + 1] = entry
			end
		end
	end
	table.sort(entries, function(first, second)
		if first[3] ~= second[3] then return first[3] > second[3] end
		if first[2] ~= second[2] then return first[2] < second[2] end
		-- The carried one of two items with one name.
		return (carriedRows[first[1]] and 1 or 0) > (carriedRows[second[1]] and 1 or 0)
	end)
	local craftRecipes = context.craftRecipes or {}
	for _, entry in ipairs(entries) do
		local itemID = entry[1]
		-- Only what the character can get: game-file items no one sells or makes stay out. Every camp object and quest
		-- consumable shows: most have no AH price.
		if not listedNames[entry[2]] and (isCampItem(itemID) or isQuestItem(itemID) or not context.isFiltered or carriedRows[itemID] or craftRecipes[itemID] or cheaperPrice(itemID)) then
			listedNames[entry[2]] = true
			candidates[#candidates + 1] = choice(itemID, entry[2], entry[3])
		end
	end

	local weights = context.weights
	local isManaFirst = weights and ((weights.ITEM_MOD_INTELLECT_SHORT or 0) > 0 or (weights.ITEM_MOD_POWER_REGEN0_SHORT or 0) > 0) or false
	local groupOrder, groupNames = {}, {}
	for index, group in ipairs(Planner.consumableGroups) do groupOrder[group.key], groupNames[group.key] = index, group.name end
	local sections, sectionByKey = {}, {}
	for _, item in ipairs(candidates) do
		local itemGroup = Planner.ItemGroup(item.itemID)
		local camp = itemGroup == "camp" and campOfItem(item.itemID)
		local effect = not camp and effectSection(item.effect) or nil
		item.amount, item.critPercent = effect and effect.amount, effect and effect.critPercent
		local key = (groupKey == nil and (itemGroup .. ":") or "") .. (camp and ("camp:" .. camp.profession) or effect and (effect.kind .. ":" .. effect.key) or "other")
		local section = sectionByKey[key]
		if not section then
			section = { key = key, kind = camp and "camp" or effect and effect.kind or "other", groupKey = itemGroup, effect = effect, choices = {}, worth = 0,
				title = camp and camp.profession or nil }
			sectionByKey[key] = section
			sections[#sections + 1] = section
		end
		section.choices[#section.choices + 1] = item
	end
	local sectionCounts = {}
	for _, section in ipairs(sections) do
		local choices = section.choices
		if section.kind == "restore" then
			local best = 0
			for _, item in ipairs(choices) do best = math.max(best, item.amount) end
			local kept = {}
			for _, item in ipairs(choices) do
				if item.amount == best or item.isCarried or item.removedKey then kept[#kept + 1] = item end
			end
			table.sort(kept, byPriceThenName)
			section.choices, section.title = kept, best .. " " .. section.effect.key
			section.rank = (section.effect.key == "mana") == isManaFirst and 1 or 2
		elseif section.kind == "stat" then
			table.sort(choices, function(first, second)
				if first.amount ~= second.amount then return first.amount > second.amount end
				if first.critPercent ~= second.critPercent then return first.critPercent > second.critPercent end
				return byPriceThenName(first, second)
			end)
			section.title, section.rank = section.effect.title, 3
			-- The best item's worth: its stats, plus its crit ("+25 Agi, +2% crit" beats "+18 Str and Agi), only with stats the class wants.
			local pointWorth = weights and statWorth(section.effect.weightKeys, weights) or 0
			for _, item in ipairs(choices) do
				local critWorth = pointWorth > 0 and item.critPercent * (weights.ITEM_MOD_CRIT_RATING_SHORT or 0) or 0
				section.worth = math.max(section.worth, pointWorth * item.amount + critWorth)
			end
			local hasCarried = false
			for _, item in ipairs(choices) do hasCarried = hasCarried or item.isCarried end
			section.isFolded = weights ~= nil and section.worth <= 0 and not hasCarried
		elseif section.kind == "camp" then
			-- A profession's objects by the skill they need: the campfire or tier 1, then the blueprints.
			table.sort(choices, function(first, second)
				if first.camp.skill ~= second.camp.skill then return first.camp.skill < second.camp.skill end
				return first.name < second.name
			end)
			section.rank = 4
			-- Another profession's objects are kits to give or trade: folded until one is carried.
			local hasCarried = false
			for _, item in ipairs(choices) do hasCarried = hasCarried or item.isCarried end
			section.isFolded = not campProfession(choices[1].camp, context.professions) and not hasCarried
		else
			table.sort(choices, function(first, second)
				if first.level ~= second.level then return first.level > second.level end
				return first.name < second.name
			end)
			section.rank = 4
		end
		sectionCounts[section.groupKey] = (sectionCounts[section.groupKey] or 0) + 1
	end
	for _, section in ipairs(sections) do
		-- "Other" needs no title when it is the group's only section (Camp, Reagents).
		if section.kind == "other" and sectionCounts[section.groupKey] > 1 then section.title = "Other" end
		if section.isFolded then section.foldedTitle = section.title end
		if groupKey == nil and section.title then section.title = groupNames[section.groupKey] .. " · " .. section.title end
	end
	table.sort(sections, function(first, second)
		if (first.isFolded or false) ~= (second.isFolded or false) then return not first.isFolded end
		if groupOrder[first.groupKey] ~= groupOrder[second.groupKey] then return groupOrder[first.groupKey] < groupOrder[second.groupKey] end
		if first.rank ~= second.rank then return first.rank < second.rank end
		if first.worth ~= second.worth then return first.worth > second.worth end
		return (first.title or "") < (second.title or "")
	end)
	return sections
end

-- Items for the add field's search: an item id, a Wowhead link or an item link finds that item; else names that hold
-- the text, one per name, the ones that start with it first, at most maxCount.
function Planner.SearchConsumables(text, maxCount)
	text = strtrim(text or "")
	local itemID = tonumber(text:match("^(%d+)$") or text:match("item[=:](%d+)"))
	if itemID then
		local name = C_Item.GetItemInfo(itemID)
		if not name then
			Planner.RequestItemData(itemID)
			for _, list in ipairs(addFieldLists()) do
				for _, entry in ipairs(list) do
					if entry[1] == itemID then name = entry[2] end
				end
			end
		end
		return { { itemID = itemID, name = name or ("Item " .. itemID), level = 0 } }
	end
	if #text < 2 then return {} end
	local wanted = text:lower()
	local starts, contains = {}, {}
	local keptByName = entriesByName()
	for _, list in ipairs(addFieldLists()) do
		for _, entry in ipairs(list) do
			local position = entry[2]:lower():find(wanted, 1, true)
			if position and (keptByName[entry[2]] or entry) == entry then
				local results = position == 1 and starts or contains
				results[#results + 1] = { itemID = entry[1], name = entry[2], level = entry[3], effect = entry[5] }
			end
		end
	end
	for _, result in ipairs(contains) do starts[#starts + 1] = result end
	for index = maxCount + 1, #starts do starts[index] = nil end
	return starts
end

-- The camp objects the band's plan wants at this level, best first (its camp line), or nil when it names none.
function Planner.PreferredCamps(band, level)
	local names
	for _, step in ipairs(band.camps or {}) do
		if step.level <= level then names = step.names end
	end
	return names
end

-- How many camps to carry when the player set no count of their own.
Planner.campCount = 5

-- One row per camp object the character can place: the Basic Campfire with Cooking, and each tier 1 object of a
-- profession at its skill. One object per camp, so only the first preferred one the character can place shows.
function Planner.CampRows(camps, ownership, professions, ownCounts, preferredNames, removed)
	local rows, removedRows = {}, {}
	local function canPlace(camp)
		local hasProfession, rank = campProfession(camp, professions)
		return not camp.isBlueprint and hasProfession and (rank == nil or rank >= camp.skill)
	end
	local chosenName
	for _, name in ipairs(preferredNames or {}) do
		for _, camp in ipairs(camps) do
			if not chosenName and camp.name == name and camp.profession ~= "Cooking" and canPlace(camp) then chosenName = name end
		end
	end
	for _, camp in ipairs(camps) do
		local isShown = canPlace(camp) and (chosenName == nil or camp.profession == "Cooking" or camp.name == chosenName)
		if isShown then
			local countKey = "camp:" .. camp.name
			local need = (ownCounts or {})[countKey] or Planner.campCount
			local kits, fromReagents = ownedCount(camp.itemID, ownership), math.huge
			for _, reagent in ipairs(camp.reagents) do
				local owned = ownedCount(reagent.itemID, ownership)
				local placements = reagent.isKept and (owned >= reagent.count and math.huge or 0) or math.floor(owned / reagent.count)
				fromReagents = math.min(fromReagents, placements)
			end
			local toMake = math.max(0, need - kits)
			local reagents = {}
			for _, reagent in ipairs(camp.reagents) do
				local reagentNeed = reagent.isKept and (toMake > 0 and reagent.count or 0) or reagent.count * toMake
				reagents[#reagents + 1] = { reagent = reagent, have = ownedCount(reagent.itemID, ownership), need = reagentNeed }
			end
			local shownRows = (removed or {})[countKey] and removedRows or rows
			shownRows[#shownRows + 1] = {
				camp = camp, kits = kits, have = kits + (fromReagents == math.huge and 0 or fromReagents), need = need,
				defaultNeed = Planner.campCount, countKey = countKey, reagents = reagents, isBlocked = false, group = "camp",
			}
		end
	end
	return rows, removedRows
end

-- What one made item costs: its reagents at Planner.ReagentPrice (a kept one like Flint and Tinder left out), divided
-- by how many one craft makes. Nil while a reagent has no price.
function Planner.CraftCostEach(reagents, made)
	local cost = 0
	for _, reagent in ipairs(reagents) do
		if not reagent.isKept then
			local price = Planner.ReagentPrice(reagent)
			if not price then return nil end
			cost = cost + price * reagent.count
		end
	end
	return cost / (made or 1)
end

-- What the camp rows still need of each material, all camps together: item id to { reagent, short }.
function Planner.CampShortages(campRows, ownership)
	local needs, order = {}, {}
	for _, row in ipairs(campRows) do
		for _, part in ipairs(row.reagents) do
			local itemID = part.reagent.itemID
			if not needs[itemID] then
				needs[itemID] = { reagent = part.reagent, need = 0 }
				order[#order + 1] = itemID
			end
			-- A kept material is needed once, however many camps use it.
			needs[itemID].need = part.reagent.isKept and math.max(needs[itemID].need, part.need) or needs[itemID].need + part.need
		end
	end
	local shortages = {}
	for _, itemID in ipairs(order) do
		local short = needs[itemID].need - ownedCount(itemID, ownership)
		if short > 0 then shortages[#shortages + 1] = { reagent = needs[itemID].reagent, short = short } end
	end
	return shortages
end

-- "full", "short" or "low" (under half of the need): the color of a row's fill bar.
function Planner.FillState(row)
	if row.have >= row.need then return "full" end
	return row.have * 2 < row.need and "low" or "short"
end

-- The rows to refill: under half of their need, not blocked or skipped.
function Planner.RefillRows(rows)
	local refillRows = {}
	for _, row in ipairs(rows) do
		if not (row.isBlocked or row.isSkipped) and Planner.FillState(row) == "low" then refillRows[#refillRows + 1] = row end
	end
	return refillRows
end

-- The carry rows of the logged-in character at its level, its own plan (not "Plan for"), camps last: for the refill
-- and Cheap at AH notices.
function Planner.CarryRowsNow()
	local plan = Planner.ResolvePlan(true)
	local consumablePlan = Planner.ConsumablePlan(plan.classFile, plan.specName)
	if not consumablePlan then return {} end
	local band = consumablePlan.bands[1]
	for _, candidate in ipairs(consumablePlan.bands) do
		if candidate.minLevel <= plan.level then band = candidate end
	end
	local rows, campRows = Planner.BandRows(plan, consumablePlan, band, Planner.CollectOwnership(plan), Planner.ReadProfessions(),
		Planner.MainHandWeaponKind(plan))
	for _, campRow in ipairs(campRows) do rows[#rows + 1] = campRow end
	return rows
end

-- The rows under half for the logged-in character at its level: for the refill notice.
function Planner.RefillRowsNow()
	return Planner.RefillRows(Planner.CarryRowsNow())
end

-- What the open vendor sells of the logged-in character's short consumables, its own plan at its level like the refill
-- notice: Planner.MerchantOffers, also when AH is cheaper, like the Consumables tab at a vendor. Also returns item id
-- to { have, need }.
function Planner.RestockOffers()
	local wanted, countsByItemID = {}, {}
	-- Ammo: only what the ammo slot holds, so a gun never gets the plan's arrows. An empty slot buys none.
	local slottedAmmoID = GetInventoryItemID("player", INVSLOT_AMMO or 0)
	for _, row in ipairs(Planner.CachedCarryRowsNow()) do
		local itemID = row.pick and row.pick.itemIDs[1]
		if itemID and row.group == "ammo" then
			local isSlotted = false
			for _, ammoID in ipairs(row.pick.itemIDs) do isSlotted = isSlotted or ammoID == slottedAmmoID end
			itemID = isSlotted and slottedAmmoID or nil
		end
		if itemID and not (row.isBlocked or row.isSkipped) and row.need > row.have then
			wanted[#wanted + 1] = { section = "vendor", buy = row.need - row.have, itemID = itemID, name = Planner.ConsumableName(itemID, row.pick) }
			countsByItemID[itemID] = { have = row.have, need = row.need }
		end
	end
	return Planner.MerchantOffers(wanted), countsByItemID
end

-- The items of the logged-in character's carry rows at its level: the plan's picks not removed, and the added items. A
-- set of item ids, for Fika HUD's buff reminder, which shows these first. Both stones: the reminder checks the weapon.
-- Cached until the plan or the level changes.
local plannedIDsCache = {}
function Planner.PlannedConsumableIDs()
	local level = UnitLevel("player")
	if plannedIDsCache.planVersion == Planner.planVersion and plannedIDsCache.level == level then return plannedIDsCache.itemIDs end
	local itemIDs = {}
	local plan = Planner.ResolvePlan(true)
	local consumablePlan = Planner.ConsumablePlan(plan.classFile, plan.specName)
	if consumablePlan then
		local band = consumablePlan.bands[1]
		for _, candidate in ipairs(consumablePlan.bands) do
			if candidate.minLevel <= plan.level then band = candidate end
		end
		local rows = Planner.BandRows(plan, consumablePlan, band, { bags = {}, bank = {} }, Planner.ReadProfessions(), nil)
		for _, row in ipairs(rows) do
			for _, itemID in ipairs(row.isBlocked and {} or row.pick.itemIDs) do itemIDs[itemID] = true end
		end
	end
	plannedIDsCache = { planVersion = Planner.planVersion, level = level, itemIDs = itemIDs }
	return itemIDs
end
-- The one global Fika HUD reads; nil when Fika Planner is off.
Fika.PlannedConsumableIDs = Planner.PlannedConsumableIDs

-- Full rows and planned rows; a blocked or skipped row is not planned.
function Planner.CarryProgress(rows)
	local stockedCount, plannedCount = 0, 0
	for _, row in ipairs(rows) do
		if not (row.isBlocked or row.isSkipped) then
			plannedCount = plannedCount + 1
			if row.have >= row.need then stockedCount = stockedCount + 1 end
		end
	end
	return stockedCount, plannedCount
end

-- The pick of each category at a level for one weapon type, over all bands: the last one that starts at or below it.
local function picksAt(consumablePlan, level, weaponKind)
	local current = {}
	for _, band in ipairs(consumablePlan.bands) do
		for _, pick in ipairs(band.picks) do
			if pick.level <= level and fitsWeaponKind(pick, weaponKind) then current[pick.category] = pick end
		end
	end
	return current
end

-- The next level where a pick really changes (a band's first picks that repeat the last band's are no change):
-- the level and { pick, replaced } each, in the plan's category order.
function Planner.NextSwitch(consumablePlan, level, weaponKind)
	-- With no weapon known both stone types are planned: each keeps its own slot.
	local function picksByKey(atLevel)
		local current = {}
		for _, band in ipairs(consumablePlan.bands) do
			for _, pick in ipairs(band.picks) do
				if pick.level <= atLevel and fitsWeaponKind(pick, weaponKind) then current[pick.category .. (pick.weapon or "")] = pick end
			end
		end
		return current
	end
	local before = picksByKey(level)
	local levels = {}
	for _, band in ipairs(consumablePlan.bands) do
		for _, pick in ipairs(band.picks) do
			if pick.level > level and fitsWeaponKind(pick, weaponKind) then levels[pick.level] = true end
		end
	end
	local sortedLevels = {}
	for switchLevel in pairs(levels) do sortedLevels[#sortedLevels + 1] = switchLevel end
	table.sort(sortedLevels)
	for _, switchLevel in ipairs(sortedLevels) do
		local after = picksByKey(switchLevel)
		local switches = {}
		for _, category in ipairs(consumablePlan.categories) do
			for _, weapon in ipairs({ "", "sharp", "blunt" }) do
				local old, new = before[category.name .. weapon], after[category.name .. weapon]
				if new and (not old or old.itemIDs[1] ~= new.itemIDs[1]) then switches[#switches + 1] = { pick = new, replaced = old, category = category } end
			end
		end
		if #switches > 0 then return switchLevel, switches end
		before = after
	end
	return nil
end

-- The plan's items the character has outleveled: no category carries them now and no later pick brings them back. A
-- stone for the other weapon type counts too (isOtherWeapon). By item id: its last pick and the pick that replaced it.
function Planner.OutleveledItems(consumablePlan, level, weaponKind)
	local currentByKind, currentIDs, laterIDs, lastPick = {}, {}, {}, {}
	for _, kind in ipairs(weaponKindsFor(weaponKind)) do
		currentByKind[kind] = picksAt(consumablePlan, level, kind)
		for _, pick in pairs(currentByKind[kind]) do
			for _, itemID in ipairs(pick.itemIDs) do currentIDs[itemID] = true end
		end
	end
	for _, band in ipairs(consumablePlan.bands) do
		for _, pick in ipairs(band.picks) do
			for _, itemID in ipairs(pick.itemIDs) do
				if pick.level > level and fitsWeaponKind(pick, weaponKind) then laterIDs[itemID] = true end
				if pick.level <= level then lastPick[itemID] = pick end
			end
		end
	end
	local outleveled = {}
	for itemID, pick in pairs(lastPick) do
		if not currentIDs[itemID] and not laterIDs[itemID] then
			local current = currentByKind[weaponKind or pick.weapon or "sharp"]
			outleveled[itemID] = { pick = pick, replacedBy = current[pick.category], isOtherWeapon = not fitsWeaponKind(pick, weaponKind) }
		end
	end
	return outleveled
end

-- Never sold: Swiftness Potion, Cozy Sleeping Bag, Camp Tent, and the Salt Shaker, a Leatherworking tool with a cooldown.
Planner.neverSoldIDs = { [2459] = true, [211527] = true, [279978] = true, [15846] = true }

-- The logged-in character's set in a saved table of item id sets by character GUID.
local function ownItemIDs(byCharacter)
	local guid = UnitGUID("player")
	byCharacter[guid] = byCharacter[guid] or {}
	return byCharacter[guid]
end

-- The items the player marked Keep on the logged-in character (Planner.SetKept, Keep in Selling). A set of item ids.
function Planner.NeverSellIDs()
	return ownItemIDs(FikaPlannerDB.settings.neverSellItemIDs)
end

-- The items the player unlocked on the logged-in character (Planner.SetUnlocked): its plans keep none of them, since
-- plans are per character. A set of item ids.
function Planner.UnlockedIDs()
	return ownItemIDs(FikaPlannerDB.settings.unlockedItemIDs)
end

-- Whether the player removed a pick's row: its category, or the stone row of its weapon type.
local function isPickRemoved(pick, removed, bandMinLevel)
	return isRemovedAt(removed, pick.category, bandMinLevel)
		or pick.weapon ~= nil and isRemovedAt(removed, pick.category .. ":" .. pick.weapon, bandMinLevel)
end

-- The level range of a level is its ten levels (30 to 39 at 34, two bands).
local function lastLevelOfRange(level) return math.floor(level / 10) * 10 + 9 end

-- The plan up to the level range the level is in: what a later range brings does not stay in the bags.
local function planToNow(consumablePlan, level)
	local lastLevel = lastLevelOfRange(level)
	local bands = {}
	for index, band in ipairs(consumablePlan.bands) do
		if index == 1 or band.minLevel <= lastLevel then bands[index] = band end
	end
	return { categories = consumablePlan.categories, bands = bands }
end

-- The consumables the plan keeps in the level range of this level: picks not outleveled and not removed, added items,
-- camp objects not removed and what the quests of its quest consumables take. A set of item ids.
function Planner.KeptConsumableIDs(consumablePlan, level, weaponKind, carryChanges, professions)
	local planNow = planToNow(consumablePlan, level)
	local removed, kept = carryChanges.removed, {}
	-- A bandage goes by First Aid skill, not level: the one the Carry view asks for, from any level range, is not for sale.
	for _, category in ipairs(consumablePlan.categories) do
		local skill = category.needs and not isRemovedAt(removed, category.name, level) and Planner.ProfessionRank(professions, category.needs)
		local skillPick = skill and pickForSkill(consumablePlan, category.name, skill, level)
		for _, itemID in ipairs(skillPick and skillPick.itemIDs or {}) do kept[itemID] = true end
	end
	local outleveled = Planner.OutleveledItems(planNow, level, weaponKind)
	for _, band in ipairs(planNow.bands) do
		for _, pick in ipairs(band.picks) do
			if not isPickRemoved(pick, removed, band.minLevel) then
				for _, itemID in ipairs(pick.itemIDs) do
					if not outleveled[itemID] then kept[itemID] = true end
				end
				-- A swap is kept while its pick is.
				local swap = (carryChanges.swaps or {})[pick.itemIDs[1]]
				if swap and not outleveled[pick.itemIDs[1]] then
					kept[swap.itemID] = true
					for _, itemID in ipairs(swap.alsoCounts or {}) do kept[itemID] = true end
				end
			end
		end
	end
	for _, added in ipairs(carryChanges.added) do
		-- As in Planner.CarryRows: only the item it moved up to, the outleveled one is for sale. Also what it moves up to later
		-- in the range, like the plan's picks: the next band offers to buy it.
		for keptLevel = level, lastLevelOfRange(level) do
			kept[Planner.StrongestOfFamily(added.itemID, keptLevel, added.addedLevel)] = true
		end
		for _, itemID in ipairs(added.alsoCounts or {}) do kept[itemID] = true end
	end
	for _, camp in ipairs(Fika.camps) do
		if not removed["camp:" .. camp.name] then kept[camp.itemID] = true end
	end
	for itemID, quest in pairs(Planner.questConsumables) do
		for _, reagent in ipairs(kept[itemID] and quest.reagents or {}) do
			if not isRemovedAt(removed, "quest:" .. reagent.itemID, level) then kept[reagent.itemID] = true end
		end
	end
	return kept
end

-- The Auction House keeps 5% of a sale.
Planner.auctionCut = 0.05

-- One row per bag consumable the plan does not keep: outleveled picks, removed picks ("removed"), picks of a later
-- level range ("later") and game-file consumables the plan never names ("notInPlan", only when someone buys them).
-- Every one can be sold at once.
function Planner.SellRows(consumablePlan, level, ownership, priceOf, vendorPriceOf, weaponKind, carryChanges, professions)
	local kept = Planner.KeptConsumableIDs(consumablePlan, level, weaponKind, carryChanges, professions)
	local planNow = planToNow(consumablePlan, level)
	local lastBand = planNow.bands[#planNow.bands]
	local outleveled = Planner.OutleveledItems(planNow, level, weaponKind)
	local planPicks = {}
	for _, band in ipairs(consumablePlan.bands) do
		for _, pick in ipairs(band.picks) do
			for _, itemID in ipairs(pick.itemIDs) do planPicks[itemID] = planPicks[itemID] or pick end
		end
	end
	local rows = {}
	for itemID, count in pairs(ownership.bags) do
		local entry = consumableEntry(itemID)
		-- A reagent this plan does not name is not for sale unless unlocked: the game files mark no class on Maple Seed, Holy Candle or Soul Shard.
		local isUnlocked = Planner.UnlockedIDs()[itemID]
		if count > 0 and not kept[itemID] and (isUnlocked or not Planner.neverSoldIDs[itemID]) and (outleveled[itemID] or planPicks[itemID] or entry and (entry[4] ~= "reagent" or isUnlocked)) then
			local row = { itemID = itemID, count = count }
			if outleveled[itemID] then
				row.pick, row.replacedBy, row.isOtherWeapon = outleveled[itemID].pick, outleveled[itemID].replacedBy, outleveled[itemID].isOtherWeapon
			elseif planPicks[itemID] then
				row.pick, row.reason = planPicks[itemID], planPicks[itemID].level > lastBand.maxLevel and "later" or "removed"
			else
				row.pick, row.reason = { itemIDs = { itemID }, name = entry[2], level = entry[3] }, "notInPlan"
			end
			if not row.reason or Planner.NeverSellIDs()[itemID] or (vendorPriceOf(itemID) or 0) > 0 or priceOf(itemID) then rows[#rows + 1] = row end
		end
	end
	table.sort(rows, function(left, right)
		if left.pick.level ~= right.pick.level then return left.pick.level < right.pick.level end
		return left.itemID < right.itemID
	end)
	return rows
end

-- A vendor's reagent that no class's plan names (Holy Candle): the game files mark no class on it, so it may be yours.
local namedByPlans
function Planner.IsUnnamedReagent(itemID)
	local entry = consumableEntry(itemID)
	if not (entry and entry[4] == "reagent" and (Planner.VendorPrice(itemID) or 0) > 0) then return false end
	if not namedByPlans then
		namedByPlans = {}
		for _, plan in pairs(Planner.consumablePlans) do
			for _, band in ipairs(plan.bands or {}) do
				for _, pick in ipairs(band.picks) do
					for _, pickID in ipairs(pick.itemIDs) do namedByPlans[pickID] = true end
				end
			end
		end
	end
	return not namedByPlans[itemID]
end

-- Why a consumable your plan does not keep is for sale (a SellRows row).
function Planner.SellWhyText(row)
	if row.isOtherWeapon then
		return "For " .. row.pick.weapon .. " weapons, yours is " .. (row.pick.weapon == "sharp" and "blunt" or "sharp")
	end
	if row.reason == "removed" then return "You removed it from your consumables" end
	if row.reason == "later" then return "For level " .. row.pick.level .. " and up" end
	if row.reason == "notInPlan" or not row.replacedBy then return "Not in your consumables plan" end
	return "Outdated: you use " .. Planner.ConsumableName(row.replacedBy.itemIDs[1], row.replacedBy) .. " from " .. row.replacedBy.level
end

-- The name of a consumable: the client's, else the plan's name for the pick it belongs to.
function Planner.ConsumableName(itemID, pick)
	local name = C_Item.GetItemInfo(itemID)
	if name then return name end
	local entry = consumableEntry(itemID)
	return pick.itemIDs[1] == itemID and pick.name or entry and entry[2] or ("item " .. itemID)
end

-- The unlocked bag stacks of these item ids: { bag, slot, itemID } each. The reagent bag (NUM_BAG_SLOTS + 1) counts:
-- Waylaid Crates are crafting reagents and go there.
local function bagSlots(itemIDs)
	local slots = {}
	for bag = 0, NUM_BAG_SLOTS + 1 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and itemIDs[info.itemID] and not info.isLocked then
				slots[#slots + 1] = { bag = bag, slot = slot, itemID = info.itemID, isBound = info.isBound, link = info.hyperlink }
			end
		end
	end
	return slots
end

-- Where the first unlocked stack of an item that is not soulbound is in the bags, as an ItemLocation for a post, or nil.
-- name: only a copy with that random suffix ("Merciless Greaves of the Bandit"), the one the row priced.
function Planner.ItemBagLocation(itemID, name)
	for _, slot in ipairs(bagSlots({ [itemID] = true })) do
		if not slot.isBound and (not name or Planner.LinkName(slot.link) == name) then return ItemLocation:CreateFromBagAndSlot(slot.bag, slot.slot) end
	end
end

-- The bag and slot of an unlocked copy of an item that no plan keeps (its tag), soulbound copies first (they can never be
-- posted), for the Disenchant button. Read once per item until a tag can have changed.
local slotByItem = {}
function Planner.ItemBagSlot(itemID)
	local markVersion = Planner.SellMarkVersion()
	if slotByItem.bagsVersion ~= Planner.bagsVersion or slotByItem.markVersion ~= markVersion then
		slotByItem = { bagsVersion = Planner.bagsVersion, markVersion = markVersion }
	end
	local found = slotByItem[itemID]
	if found == nil then
		found = false
		for _, slot in ipairs(bagSlots({ [itemID] = true })) do
			if (not found or (slot.isBound and not found.isBound))
				and not Planner.IsKeptTag((Planner.BagTag(slot.link, slot.isBound, false, slot.bag, slot.slot))) then
				found = slot
			end
		end
		slotByItem[itemID] = found
	end
	if found then return found.bag, found.slot end
end

-- The bag item's own link, or nil when it is not in the bags: random suffix gear ("of Agility") shows its real stats.
-- The copy a post takes first (Planner.ItemBagLocation: not soulbound, not locked), else a locked one, else a soulbound
-- one. One bag scan per bags version for every item, which also counts the copies of each name.
local linkByItem, copiesByItem = {}, {}
local function copyRank(info)
	if info.isBound then return 1 end
	return info.isLocked and 2 or 3
end
local function scanBagLinks()
	if linkByItem.bagsVersion == Planner.bagsVersion then return end
	local found = {}
	copiesByItem = {}
	for bag = 0, NUM_BAG_SLOTS + 1 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local best = info and info.itemID and found[info.itemID]
			if info and info.itemID and info.hyperlink then
				if not best or copyRank(info) > copyRank(best) then found[info.itemID] = info end
				local name = Planner.LinkName(info.hyperlink) or ""
				local byName = copiesByItem[info.itemID] or {}
				local copies = byName[name] or { count = 0, bound = 0 }
				copies.count = copies.count + (info.stackCount or 1)
				if info.isBound then copies.bound = copies.bound + (info.stackCount or 1) end
				byName[name], copiesByItem[info.itemID] = copies, byName
			end
		end
	end
	linkByItem = { bagsVersion = Planner.bagsVersion }
	for id, info in pairs(found) do linkByItem[id] = info.hyperlink end
end
function Planner.BagItemLink(itemID)
	scanBagLinks()
	return linkByItem[itemID]
end

-- How many copies of an item with this name (a random suffix: "Merciless Greaves of the Bandit") the bags hold, and
-- how many of those are soulbound.
function Planner.BagCopyCounts(itemID, name)
	scanBagLinks()
	local copies = (copiesByItem[itemID] or {})[name]
	if not copies then return 0, 0 end
	return copies.count, copies.bound
end

-- The item's game tooltip on GameTooltip: the copy in the bags, else your copy at AH, else the plain item.
function Planner.SetItemTooltip(itemID)
	local link = Planner.BagItemLink(itemID) or Planner.OwnAuctionLink(itemID)
	if link then GameTooltip:SetHyperlink(link) else GameTooltip:SetItemByID(itemID) end
end

-- Sells to the open vendor, one stack at a time: of each item (Planner.VendorItems' entries) its slots in their order,
-- at most its count, so the last stack is split and only its share sold. A slot that holds another item now is skipped.
-- One sale at a time: a second click while one runs would sell the stacks a profession keeps.
local isVendorSaleRunning = false
function Planner.IsVendorSaleRunning() return isVendorSaleRunning end
function Planner.SellToVendor(items)
	if InCombatLockdown() or isVendorSaleRunning then return 0 end
	local slots, left = {}, {}
	for index, item in ipairs(items) do
		left[index] = item.count
		for _, slot in ipairs(item.slots) do slots[#slots + 1] = { bag = slot.bag, slot = slot.slot, itemID = item.itemID, item = index } end
	end
	local index = 0
	local function sellNext()
		index = index + 1
		local entry = slots[index]
		-- Never use an item away from the vendor: with no vendor open it would drink the potion. A fight stops the sale.
		if not entry or not Planner.isMerchantOpen or (MerchantFrame and not MerchantFrame:IsShown()) or InCombatLockdown() then
			isVendorSaleRunning = false
			Planner.RefreshWindow()
			return
		end
		local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
		local share = left[entry.item]
		-- An item on the cursor would be the one SellCursorItem sells.
		if info and info.itemID == entry.itemID and not info.isLocked and share > 0 and not CursorHasItem() then
			if share < info.stackCount then
				C_Container.SplitContainerItem(entry.bag, entry.slot, share)
				SellCursorItem()
				left[entry.item] = 0
			else
				C_Container.UseContainerItem(entry.bag, entry.slot)
				left[entry.item] = share - info.stackCount
			end
		end
		C_Timer.After(0.2, sellNext)
	end
	isVendorSaleRunning = true
	sellNext()
	return #slots
end
