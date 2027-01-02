-- Gear plan logic for the Gear tab: ownership, the options of each slot, the chosen one and band progress.
-- No frames here, so the offline test can run all of it.

local _, Planner = ...

-- Built from Planner.gearPlanBuilders on first read to save memory. Kept: the logged-in character's class and the
-- last other class read; reading a third class drops the other one.
Planner.gearPlans = setmetatable({}, { __index = function(plans, classFile)
	local builder = Planner.gearPlanBuilders[classFile]
	if not builder then return nil end
	local ownClass = select(2, UnitClass("player"))
	for builtClass in pairs(plans) do
		if builtClass ~= ownClass then plans[builtClass] = nil end
	end
	local classPlans = builder()
	-- A plan that starts after level 1 gets an empty band before it, so pieces can be picked from level 1.
	for _, bands in pairs(classPlans) do
		local first = bands[1]
		if first and first.minLevel > 1 then
			table.insert(bands, 1, { minLevel = 1, maxLevel = first.minLevel - 1, weights = first.weights, items = {}, alternatives = {} })
		end
	end
	plans[classFile] = classPlans
	return classPlans
end })

-- The spec whose plan serves this spec: a plan can serve other specs too (Planner.gearPlanSpecs, the warrior plan
-- serves Protection as well as Fury).
local function planSpecName(classFile, specName)
	local otherSpecs = Planner.gearPlanSpecs and Planner.gearPlanSpecs[classFile]
	return otherSpecs and otherSpecs[specName] or specName
end

-- The bands of the plan for a class and spec. Planning as another class has no spec: its first plan
-- (Planner.gearPlanDefaults, the Feral plan for a druid). Returns nil when the class or the spec has no plan.
function Planner.GearBands(classFile, specName)
	local classPlans = Planner.gearPlans[classFile]
	if not classPlans then return nil end
	return classPlans[specName and planSpecName(classFile, specName) or Planner.gearPlanDefaults[classFile]]
end

-- The stat weights of the plan, picked like GearBands. Nil when the class has no plan.
function Planner.GearWeights(classFile, specName)
	local classWeights = Planner.gearWeights[classFile]
	if not classWeights then return nil end
	return classWeights[specName and planSpecName(classFile, specName) or Planner.gearPlanDefaults[classFile]]
end

-- The weights a band's pieces are scored with: the band's own leveling weights (characters/shaman/builds.md,
-- Stat weights by level), else the plan's Pawn scale.
function Planner.BandWeights(band, ownership)
	return band.weights or ownership.weights
end

-- The score of item stats (C_Item.GetItemStats keys) with these weights.
function Planner.GearScore(stats, weights)
	local score = 0
	for key, value in pairs(stats or {}) do score = score + (weights[key] or 0) * value end
	return score
end

local function itemCounts(savedItems)
	local counts = {}
	for _, item in ipairs(savedItems or {}) do counts[item.id] = (counts[item.id] or 0) + item.count end
	return counts
end
Planner.ItemCounts = itemCounts

-- Gear pieces with their links from saved bag or bank items ({ id, count, links }), for the suffix and score checks.
local function addSavedPieces(pieces, savedItems, status)
	for _, item in ipairs(savedItems or {}) do
		for _, link in ipairs(item.links or {}) do
			pieces[#pieces + 1] = { itemID = item.id, status = status, link = link, stats = C_Item.GetItemStats(link) }
		end
	end
end

-- The plan slot of each inventory slot with enchants in the plans.
local enchantSlotNames = { [2] = "Neck", [5] = "Chest", [7] = "Legs", [8] = "Feet", [9] = "Wrist", [10] = "Hands", [15] = "Back", [16] = "MainHand", [17] = "OffHand" }

-- The enchant id in an item link ("item:itemID:enchantID:..."), nil without one.
function Planner.LinkEnchantID(link)
	local enchantID = link and tonumber(link:match("item:%-?%d+:(%d+)"))
	return enchantID ~= 0 and enchantID or nil
end

-- Cached per planned character until the bags, the plan or the saved mail change, and not while item data still loads.
-- pieces keeps each link with its random suffix stats, so suffix picks and better pieces can be checked.
local ownershipByCharacter = {}
function Planner.CollectOwnership(plan)
	local character = plan.character
	local record = character or FikaPlannerDB.characters[UnitGUID("player")] or {}
	local cacheKey = character or ((plan.classFile or "") .. ":" .. (plan.specName or "") .. (plan.isClassPlan and ":class" or ""))
	local cached = ownershipByCharacter[cacheKey]
	if cached and cached.bagsVersion == Planner.bagsVersion and cached.planVersion == Planner.planVersion
		and cached.classFile == plan.classFile and cached.specName == plan.specName and cached.mailSavedAt == record.mailSavedAt then
		return cached.ownership
	end
	local equipped, equippedCounts, pieces, wornEnchants = {}, {}, {}, {}
	if character then
		for _, worn in ipairs(character.equipment or {}) do
			equipped[worn.id] = true
			equippedCounts[worn.id] = (equippedCounts[worn.id] or 0) + 1
			if enchantSlotNames[worn.slot] then wornEnchants[enchantSlotNames[worn.slot]] = Planner.LinkEnchantID(worn.link) end
			pieces[#pieces + 1] = { itemID = worn.id, status = "equipped", link = worn.link, stats = worn.stats, inventorySlot = worn.slot }
		end
	else
		for slot = 1, 19 do
			local itemID = GetInventoryItemID("player", slot)
			if itemID then
				equipped[itemID] = true
				equippedCounts[itemID] = (equippedCounts[itemID] or 0) + 1
				local link = GetInventoryItemLink("player", slot)
				if enchantSlotNames[slot] then wornEnchants[enchantSlotNames[slot]] = Planner.LinkEnchantID(link) end
				pieces[#pieces + 1] = { itemID = itemID, status = "equipped", link = link, stats = link and C_Item.GetItemStats(link), inventorySlot = slot }
			end
		end
	end
	if character then
		addSavedPieces(pieces, character.bags, "bags")
	else
		for _, piece in ipairs(Planner.BagGearPieces()) do pieces[#pieces + 1] = piece end
	end
	addSavedPieces(pieces, record.bank, "bank")
	local bags = character and itemCounts(character.bags) or Planner.CountBagItems()
	-- Planning for another character: what this character carries counts too for reagents and consumables,
	-- because it can mail them over (carriedBags, with this character's part in loggedInBags).
	local loggedInBags = character and Planner.CountBagItems() or nil
	local carriedBags = bags
	if loggedInBags then
		carriedBags = {}
		for itemID, count in pairs(bags) do carriedBags[itemID] = count end
		for itemID, count in pairs(loggedInBags) do carriedBags[itemID] = (carriedBags[itemID] or 0) + count end
	end
	-- A planned profession counts as trained (rank 0): its bind-on-pickup crafts are options.
	local professionRanks = {}
	for _, profession in ipairs(plan.professions or {}) do professionRanks[profession.name] = profession.rank end
	-- The gear only another profession can wear, and what needs more skill in one the character has or plans.
	local otherProfessionGear, lowSkillGear, lowSkillCount = {}, {}, 0
	for profession, skillByItemID in pairs(Planner.professionGear) do
		local rank = professionRanks[profession]
		for itemID, skill in pairs(skillByItemID) do
			if not rank then otherProfessionGear[itemID] = true
			elseif rank < skill then lowSkillGear[itemID], lowSkillCount = true, lowSkillCount + 1 end
		end
	end
	local guid = plan.characterGUID or UnitGUID("player")
	local ownership = {
		equipped = equipped, equippedCounts = equippedCounts, bags = bags, carriedBags = carriedBags, loggedInBags = loggedInBags,
		bank = itemCounts(record.bank), bankSavedAt = record.bankSavedAt, knownRecipes = record.knownRecipes or {},
		-- What this character bought at the AH counts too, like its bags: it can be mailed on.
		inMail = Planner.ItemsInMail(),
		knownCraftItems = record.knownCraftItems or {}, craftRecipes = record.craftRecipes or {}, pieces = pieces,
		professionRanks = professionRanks, otherProfessionGear = otherProfessionGear, lowSkillGear = lowSkillGear, lowSkillCount = lowSkillCount,
		-- The chosen option per band and slot (Planner.GearPickKey), per planned character.
		choices = Planner.PlanSettings(Planner.GearPlanKey(plan)).keptGear or {},
		-- The enchant id of the worn piece per plan slot.
		wornEnchants = wornEnchants,
		weights = Planner.GearWeights(plan.classFile, plan.specName),
		classFile = plan.classFile, isClassPlan = plan.isClassPlan, level = plan.level, guid = plan.characterGUID,
	}
	-- Gear not on the character yet that counts as its own: bought at the AH by this character and still in its mail,
	-- mailed to it by another one, in its saved mailbox, or carried in this character's bags.
	local mailPlaces = {}
	local function addPlaces(counts, place)
		for itemID, count in pairs(counts or {}) do
			if count > 0 and not mailPlaces[itemID] then mailPlaces[itemID] = place end
		end
	end
	addPlaces(ownership.inMail, "bought")
	addPlaces(guid and Planner.SentMailCounts(guid), "mail")
	addPlaces(itemCounts(record.mail), "mail")
	addPlaces(loggedInBags, "carried")
	ownership.mailPlaces = mailPlaces
	for _, piece in ipairs(pieces) do
		if not C_Item.GetItemInfo(piece.link or piece.itemID) then return ownership end
	end
	-- Weak: a new listing or pick makes new level bands, and the old ones must go.
	ownership.statusesByBand = setmetatable({}, { __mode = "k" })
	-- An entry from older versions is never read again: drop it, with the slots it keeps.
	for key, entry in pairs(ownershipByCharacter) do
		if entry.bagsVersion ~= Planner.bagsVersion or entry.planVersion ~= Planner.planVersion then ownershipByCharacter[key] = nil end
	end
	ownershipByCharacter[cacheKey] = { ownership = ownership, bagsVersion = Planner.bagsVersion, mailSavedAt = record.mailSavedAt,
		planVersion = Planner.planVersion, classFile = plan.classFile, specName = plan.specName }
	return ownership
end

-- An Auction House pick with a random suffix: "any green ring of the Gorilla, level 17". A piece for its slot
-- with that suffix stands in for it.
function Planner.IsSuffixPick(item)
	return item.suffix ~= nil
end

-- A quest, dungeon drop or rare elite piece: it binds on pickup, so only that quest or kill gets it.
local hardKinds = { quest = true, drop = true, rare = true }
function Planner.IsHardToGet(item)
	return hardKinds[(item.source or {}).kind] == true
end

local slotByEquipLocation = {
	INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder", INVTYPE_CLOAK = "Back", INVTYPE_CHEST = "Chest",
	INVTYPE_ROBE = "Chest", INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands", INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs",
	INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger", INVTYPE_TRINKET = "Trinket", INVTYPE_WEAPON = "MainHand",
	INVTYPE_2HWEAPON = "MainHand", INVTYPE_WEAPONMAINHAND = "MainHand", INVTYPE_WEAPONOFFHAND = "OffHand", INVTYPE_HOLDABLE = "OffHand", INVTYPE_SHIELD = "OffHand", INVTYPE_RANGEDRIGHT = "Ranged",
	INVTYPE_RANGED = "Ranged",
}
-- Ranged weapons by weapon subclass: bows (2), guns (3) and crossbows (18) are a hunter's and a rogue's Ranged slot, wands (19) a caster's.
-- The other classes have no Ranged slot here (basics/stats.md).
local rangedSubclasses = { [2] = true, [3] = true, [18] = true, [19] = true }
local bowSubclasses = { [2] = true, [3] = true, [18] = true }
local bowClasses = { HUNTER = true, ROGUE = true }
-- The classes whose plan has a shield.
local shieldClasses = { WARRIOR = true }
local wandClasses = { MAGE = true, PRIEST = true, WARLOCK = true }
Planner.bowClasses, Planner.wandClasses, Planner.shieldClasses = bowClasses, wandClasses, shieldClasses
local statusOrder = { equipped = 1, bags = 2, bank = 3 }
-- The plan's scores are rounded to 0.1, so a piece with the very same stats can score 0.05 less.
local scoreRounding = 0.0501
-- An option for sale less than this below the plan's piece is as good as it.
local replaceMargin = 2

-- The key of a slot's saved choice: band, slot and the plan's piece, so two ring slots stay apart.
function Planner.GearPickKey(bandMinLevel, item)
	return bandMinLevel .. ":" .. item.slot .. ":" .. item.itemID
end

-- An item's slot never changes: false for an item without one.
local slotByItemID = {}
local function slotOf(itemID)
	local slot = slotByItemID[itemID]
	if slot == nil then
		local _, _, _, equipLocation, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
		slot = slotByEquipLocation[equipLocation] or false
		-- Thrown weapons share the ranged equip location: only bows, guns, crossbows and wands fill the Ranged slot.
		if slot == "Ranged" and not (classID == 2 and rangedSubclasses[subClassID]) then slot = false end
		slotByItemID[itemID] = slot
	end
	return slot or nil
end

Planner.GearSlotOf = slotOf

-- A two-hander and a one-hander do not compare: the one-hander leaves the off hand free.
local function isTwoHander(itemID)
	return select(4, C_Item.GetItemInfoInstant(itemID)) == "INVTYPE_2HWEAPON"
end

local function isShield(itemID) return select(4, C_Item.GetItemInfoInstant(itemID)) == "INVTYPE_SHIELD" end
Planner.IsShield = isShield

-- Whether a class can use a piece in its slot: a hunter's and a rogue's Ranged slot takes bows, guns and crossbows,
-- a caster's wands; the Main Hand a weapon type the class can use; the Off Hand a shield for a class whose plan has one. Every
-- other slot fits (the plans only name what the class wears).
local classWeaponSubclasses
local function fitsClassSlot(itemID, slot, classFile)
	if slot == "MainHand" then
		local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
		local usable = classWeaponSubclasses[classFile]
		if classID ~= 2 or not usable then return true end
		for _, usableID in ipairs(usable) do
			if usableID == subClassID then return true end
		end
		return false
	end
	if slot == "OffHand" then return shieldClasses[classFile] == true or not isShield(itemID) end
	if slot ~= "Ranged" then return true end
	local subClassID = select(7, C_Item.GetItemInfoInstant(itemID))
	if bowClasses[classFile] then return bowSubclasses[subClassID] == true end
	return wandClasses[classFile] == true and subClassID == 19
end
Planner.GearFitsClassSlot, Planner.IsTwoHander = fitsClassSlot, isTwoHander

-- A piece has the pick's suffix when its link names it ("Watcher's Cape of the Gorilla", "Sage's Cloth of Shadow Wrath").
local function hasSuffix(piece, suffix)
	local name = piece.link and piece.link:match("%[(.-)%]")
	return name ~= nil and name:find(suffix.phrase, 1, true) ~= nil
end

-- A piece stands in for a suffix pick when it fits the slot and the band's levels, and has the pick's suffix or scores
-- at least the pick's expected score. Each piece counts once; pieces the band names stay for their own slots.
function Planner.SuffixPickStandIns(band, ownership)
	local plannedIDs, picks = {}, {}
	for _, item in ipairs(band.items) do
		if Planner.IsSuffixPick(item) then picks[#picks + 1] = item else plannedIDs[item.itemID] = true end
	end
	local standIns = {}
	if #picks == 0 then return standIns end
	local weights = Planner.BandWeights(band, ownership)
	local candidates = {}
	for _, piece in ipairs(ownership.pieces or {}) do
		local slot = not plannedIDs[piece.itemID] and slotOf(piece.itemID)
		if slot and not fitsClassSlot(piece.itemID, slot, ownership.classFile) then slot = nil end
		local requiredLevel = slot and select(5, C_Item.GetItemInfo(piece.link or piece.itemID))
		if requiredLevel and requiredLevel <= band.maxLevel then
			candidates[#candidates + 1] = {
				itemID = piece.itemID, status = piece.status, link = piece.link, slot = slot, requiredLevel = requiredLevel,
				piece = piece, score = weights and Planner.GearScore(piece.stats, weights) or 0,
			}
		end
	end
	-- The best piece first, worn before bags before bank, so the result does not depend on table order.
	table.sort(candidates, function(left, right)
		if left.score ~= right.score then return left.score > right.score end
		if left.requiredLevel ~= right.requiredLevel then return left.requiredLevel > right.requiredLevel end
		if left.status ~= right.status then return statusOrder[left.status] < statusOrder[right.status] end
		return left.itemID < right.itemID
	end)
	-- The pick with the highest level first: it has the fewest pieces to choose from. Then the band's order.
	local positions = {}
	for index, item in ipairs(picks) do positions[item] = index end
	table.sort(picks, function(left, right)
		if left.suffix.minLevel ~= right.suffix.minLevel then return left.suffix.minLevel > right.suffix.minLevel end
		return positions[left] < positions[right]
	end)
	for _, item in ipairs(picks) do
		for index, candidate in ipairs(candidates) do
			local fitsSuffix = candidate.requiredLevel >= item.suffix.minLevel and hasSuffix(candidate.piece, item.suffix)
			if candidate.slot == item.slot and (fitsSuffix or (item.score and candidate.score + scoreRounding >= item.score)) then
				standIns[item] = { status = candidate.status, itemID = candidate.itemID, link = candidate.link, score = candidate.score, piece = candidate.piece }
				table.remove(candidates, index)
				break
			end
		end
	end
	return standIns
end

-- Where the character has an item, or nil: "equipped", "bags", "bank", "bought" (at the AH, in this character's
-- mail), "mail" (mailed to it, or in its saved mailbox) or "carried" (in this character's bags, planning for another).
local function ownedPlace(ownership, itemID)
	if ownership.equipped[itemID] then return "equipped" end
	if (ownership.bags[itemID] or 0) > 0 then return "bags" end
	if (ownership.bank[itemID] or 0) > 0 then return "bank" end
	return ownership.mailPlaces and ownership.mailPlaces[itemID] or nil
end

-- How many of an item the character has: worn, in the bags, the bank and the mail (each one bought at AH, else a mail
-- place counts one).
local function ownedCount(ownership, itemID)
	local mailPlace = ownership.mailPlaces[itemID]
	local mailCount = mailPlace == "bought" and (ownership.inMail[itemID] or 1) or (mailPlace and 1 or 0)
	return (ownership.equippedCounts[itemID] or 0) + (ownership.bags[itemID] or 0) + (ownership.bank[itemID] or 0) + mailCount
end

-- Whether the game marks an item Unique or Unique-Equipped, so two of it can not be worn. Read once per item from its
-- tooltip, after its item data has loaded.
local uniqueByItemID = {}
function Planner.IsUniqueItem(itemID)
	local isUnique = uniqueByItemID[itemID]
	if isUnique ~= nil then return isUnique end
	if not C_Item.GetItemInfo(itemID) then return false end
	isUnique = false
	local tooltipData = C_TooltipInfo.GetItemByID(itemID)
	for _, line in ipairs(tooltipData and tooltipData.lines or {}) do
		local text = line.leftText
		if text and (text == ITEM_UNIQUE or (ITEM_UNIQUE_EQUIPPABLE and text:find(ITEM_UNIQUE_EQUIPPABLE, 1, true) == 1)) then isUnique = true end
	end
	uniqueByItemID[itemID] = isUnique
	return isUnique
end

-- Where a listing's piece is yours: a piece of its base item with its suffix worn, in the bags or the bank
-- (by its link), else its base item bought at AH or waiting in the mail. Another suffix of the base does not count.
local function listingPlace(ownership, item)
	for _, piece in ipairs(ownership.pieces or {}) do
		if piece.itemID == item.itemID and hasSuffix(piece, item.listingSuffix) then return piece.status end
	end
	local place = ownership.mailPlaces and ownership.mailPlaces[item.itemID] or nil
	-- Bought: only the suffix that was bought.
	if place == "bought" and not Planner.IsSuffixInMail(item.itemID, item.itemKey.itemSuffix) then return nil end
	return place
end

-- Where the character has a piece ({ itemID, itemKey, listingSuffix }), as ownedPlace, or nil.
function Planner.GearPlace(item, ownership)
	if item.itemKey then return listingPlace(ownership, item) end
	return ownedPlace(ownership, item.itemID)
end

function Planner.IsGearOwned(item, ownership)
	if item.itemKey then return listingPlace(ownership, item) ~= nil end
	return not Planner.IsSuffixPick(item) and ownedPlace(ownership, item.itemID) ~= nil
end

-- The armor types the plans wear at a level: cloth and leather, mail from 40 (class trainer). A druid and a rogue never wear mail.
-- A paladin and a warrior wear mail from the start and plate from 40.
local clothOnly, clothAndLeather, upToMail, upToPlate = { 1 }, { 1, 2 }, { 1, 2, 3 }, { 1, 2, 3, 4 }
local function wearableArmorSubClasses(classFile, level)
	if classFile == "MAGE" or classFile == "WARLOCK" or classFile == "PRIEST" then return clothOnly end
	if classFile == "DRUID" or classFile == "ROGUE" then return clothAndLeather end
	if classFile == "PALADIN" or classFile == "WARRIOR" then return level >= 40 and upToPlate or upToMail end
	return level >= 40 and upToMail or clothAndLeather
end
Planner.WearableArmorSubClasses = wearableArmorSubClasses

-- The melee weapon types each class can use, by weapon subclass, lowest first: what it starts with or can train at a
-- Weapon Master (basics/stats.md). 0 one-hand axe, 1 two-hand axe, 4 one-hand mace, 5 two-hand mace, 6 polearm, 7 one-hand
-- sword, 8 two-hand sword, 10 staff, 13 fist weapon, 15 dagger.
classWeaponSubclasses = {
	DRUID = { 4, 5, 6, 10, 13, 15 },
	HUNTER = { 0, 1, 6, 7, 8, 10, 13, 15 },
	MAGE = { 7, 10, 15 },
	PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
	PRIEST = { 4, 10, 15 },
	ROGUE = { 0, 4, 7, 13, 15 },
	SHAMAN = { 0, 1, 4, 5, 10, 13, 15 },
	WARLOCK = { 7, 10, 15 },
	WARRIOR = { 0, 1, 4, 5, 6, 7, 8, 10, 13, 15 },
}

local twoHandSubclasses = { [1] = true, [5] = true, [6] = true, [8] = true, [10] = true }

-- Whether the class can use a listing's piece in the slot at a level: a wand in the Ranged slot, a weapon type it can
-- train in the Main Hand slot, else an armor type it wears there.
local function canUseListing(itemID, slot, classFile, level)
	local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
	local subClassIDs
	if slot == "Ranged" then
		return wandClasses[classFile] == true and classID == 2 and subClassID == 19
	elseif slot == "MainHand" then
		if classID ~= 2 then return false end
		subClassIDs = classWeaponSubclasses[classFile] or {}
	else
		if classID ~= 4 then return false end
		if subClassID == 0 then return true end
		if isShield(itemID) then return shieldClasses[classFile] == true end
		subClassIDs = wearableArmorSubClasses(classFile, level)
	end
	for _, usable in ipairs(subClassIDs) do
		if usable == subClassID then return true end
	end
	return false
end
Planner.CanUseGear = canUseListing

-- The slot group of a slot in Planner.greenStatPoints: 1 head, chest and legs; 2 shoulders, hands, waist and feet;
-- 3 neck, wrists, back, rings and held off-hands; 4 one-handed weapons; 5 ranged weapons and wands. A two-handed weapon
-- is group 1.
local statPointGroups = { Head = 1, Chest = 1, Legs = 1, Shoulder = 2, Hands = 2, Waist = 2, Feet = 2, Neck = 3, Wrist = 3, Back = 3,
	Finger = 3, OffHand = 3, Ranged = 5 }

-- The suffixes of an item in Planner.suffixVariants with their bonus ids: ",14314:12918,14315:12919,", or "" for others.
local variantByItemID
local function variantBonusIDs(itemID)
	if not variantByItemID then
		variantByItemID = {}
		for _, variant in ipairs(Planner.suffixVariants) do
			for variantItemID in variant.itemIDs:gmatch("%d+") do variantByItemID[tonumber(variantItemID)] = variant end
		end
	end
	local variant = variantByItemID[itemID]
	return variant and variant.bonusIDs or ""
end
local function variantBonusID(itemID, suffixID)
	return variantBonusIDs(itemID):match("," .. suffixID .. ":(%d+)")
end

-- The item link of an AH listing with a random suffix: the suffix's bonus id makes the game give the piece's own stats.
local function suffixLink(itemID, suffixID)
	return "item:" .. itemID .. "::::::::::::1:" .. (variantBonusID(itemID, suffixID) or Planner.randomSuffixes[suffixID].bonusID)
end

-- What the gear lists read of each listed item: saved, since thousands loading again every session made the game stutter.
-- Read again after a patch, in another language, and after two weeks, for hotfixed stats.
local gearItemSeconds = 14 * 86400
local namedPieceByItemID, gearBaseByItemID, variantStatsByLink = {}, {}, {}
function Planner.LoadGearItems()
	local build = select(2, GetBuildInfo()) .. ":" .. GetLocale()
	local kept = FikaPlannerDB.gearItems
	if not kept or kept.build ~= build or time() - kept.since > gearItemSeconds then
		kept = { build = build, since = time(), named = {}, bases = {}, suffixStats = {} }
		FikaPlannerDB.gearItems = kept
	end
	namedPieceByItemID, gearBaseByItemID, variantStatsByLink = kept.named, kept.bases, kept.suffixStats
end

-- Whether an item's data is there. One that is not waits its turn: GetItemInfo itself would ask for it at once, and hundreds
-- asked in one frame freeze the game.
local function isGearLoaded(itemID)
	if C_Item.IsItemDataCachedByID(itemID) then return true end
	Planner.WantGearItem(itemID)
	return false
end

-- The game's stats of an item whose suffixes have their own bonus ids, by link.
local function variantStats(itemID, suffixID)
	local link = suffixLink(itemID, suffixID)
	if not variantStatsByLink[link] and isGearLoaded(itemID) then
		variantStatsByLink[link] = C_Item.GetItemStats(link)
		if not variantStatsByLink[link] then Planner.WantGearItem(itemID) end
	end
	return variantStatsByLink[link]
end

-- The stats of a green piece with a random suffix (its AH suffix id) at a required level in a slot: each share of the
-- suffix times the slot's points at the item level (required level + 5). Nil outside the data. An item whose suffixes
-- have their own bonus ids has other shares and points, so the game says its stats; nil while it has not loaded them.
local function suffixStats(suffixID, requiredLevel, slot, itemID)
	if variantBonusID(itemID, suffixID) then return variantStats(itemID, suffixID) end
	local group = statPointGroups[slot]
	if slot == "MainHand" then group = isTwoHander(itemID) and 1 or 4 end
	local points = (Planner.greenStatPoints[requiredLevel + 5] or {})[group]
	if not points then return nil end
	local stats = {}
	for key, share in pairs(Planner.randomSuffixes[suffixID].shares) do
		local amount = math.floor(points * share / 10000 + 0.5)
		if amount > 0 then stats[key] = amount end
	end
	return stats
end

-- The key of the planner's own AH browse for a random-suffix slot: the suffix, the slot and the levels.
function Planner.GearBrowseKey(item, band)
	return item.suffix.phrase .. "|" .. item.slot .. "|" .. item.suffix.minLevel .. "|" .. band.maxLevel
end

-- The recipe of a crafted item in the route data (Planner.recipes), or nil. Data never changes.
local recipeByItemID
local function recipeOf(itemID)
	if not recipeByItemID then
		recipeByItemID = {}
		for _, recipes in pairs(Planner.recipes or {}) do
			for _, recipe in ipairs(recipes) do
				if recipe.itemID and not recipeByItemID[recipe.itemID] then recipeByItemID[recipe.itemID] = recipe end
			end
		end
	end
	return recipeByItemID[itemID]
end
Planner.RecipeOfItem = recipeOf

-- "2s" or "1g 5s" in copper; nil for any other text ("AH price", "30 Merchant's Favor").
local function moneyOf(text)
	if not text or not text:match("^[%dgsc ]+$") then return nil end
	local copper = 0
	for amount, unit in text:gmatch("(%d+)([gsc])") do
		copper = copper + tonumber(amount) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
	end
	return copper
end

-- A named piece's price at AH, whether this visit checked it, and whether AH has none.
local function namedPrice(itemID)
	local price, _, checkedAt, isNoneListed = Planner.ItemAuctionPrice(itemID)
	-- A browse has seen it since the last search of it.
	local browsedPrice = Planner.BrowsedGearPrice(itemID)
	if browsedPrice then price, checkedAt, isNoneListed = browsedPrice, true, nil end
	-- Else the full scan when it is the newest, or the only one that knows a price.
	local scannedPrice = not browsedPrice and Planner.NewestScannedPrice(itemID)
	if scannedPrice then price, checkedAt, isNoneListed = scannedPrice, true, nil end
	if not price and not isNoneListed then price = Planner.ScannedPrice(itemID) end
	return price, (checkedAt ~= nil or isNoneListed) or nil, isNoneListed or nil
end
Planner.NamedGearPrice = namedPrice

-- Whether AH can sell a plan piece: an AH piece, or a crafted one that binds on equip.
local function isSoldAtAuction(itemID, source)
	if source.kind ~= "crafted" then return source.kind == "ah" end
	return Planner.ItemBindType(itemID) == 2
end
Planner.IsSoldAtAuction = isSoldAtAuction

-- One option of a slot from the plan's piece or an alternative ({ itemID, score, source }). kind: "pick" or "alt".
-- isSold: the AH can sell it; nil for a crafted piece that binds on pickup.
local function namedOption(entry, kind, ownership)
	local itemID, source = entry.itemID, entry.source or {}
	local isSold = isSoldAtAuction(itemID, source)
	-- Only the fields that have a value: every band keeps its options (memory budget).
	local option = { key = "item:" .. itemID, kind = kind, entry = entry, itemID = itemID, source = source, score = entry.score or 0,
		dps = entry.dps, isSold = isSold or nil, place = ownedPlace(ownership, itemID) }
	if isSold then
		option.price, option.isChecked, option.isNoneListed = namedPrice(itemID)
	end
	return option
end

-- A named piece AH can sell (no random suffix), green or better: { stats, requiredLevel, name, quality, classes }. Kept
-- from its first read: the game can forget an item it loaded before. classes: "Classes: Mage", when only some can wear it.
local function namedPieceOf(itemID)
	local piece = namedPieceByItemID[itemID]
	if piece == nil then
		if not isGearLoaded(itemID) then return nil end
		local name, link, quality, _, requiredLevel, _, _, _, _, _, _, _, _, bindType = C_Item.GetItemInfo(itemID)
		if not name then
			Planner.WantGearItem(itemID)
			return nil
		end
		local isForSale = quality >= 2 and bindType ~= 1
		local stats = isForSale and C_Item.GetItemStats(link)
		-- Loaded without its stats yet: not kept.
		if isForSale and not stats then return nil end
		piece = stats and { stats = stats, requiredLevel = requiredLevel or 1, name = name, quality = quality } or false
		-- No green names classes: a tooltip read for each one of a full scan would cost too much.
		if piece and quality >= 3 then
			local classesText = ITEM_CLASSES_ALLOWED:match("^[^%%]+")
			for _, line in ipairs((C_TooltipInfo.GetItemByID(itemID) or {}).lines or {}) do
				if line.leftText and line.leftText:find(classesText, 1, true) == 1 then piece.classes = line.leftText end
			end
		end
		namedPieceByItemID[itemID] = piece
	end
	return piece or nil
end

-- The points a full green with a random suffix has in a slot at the level it needs (a one-hander in the Main Hand).
function Planner.GreenGearPoints(slot, level)
	local group = slot == "MainHand" and 4 or statPointGroups[slot] or 3
	return (Planner.greenStatPoints[level + 5] or Planner.greenStatPoints[6])[group]
end

-- The base item of a listing with a random suffix: { link, requiredLevel, quality, bindType, dps (a weapon's: the suffix
-- does not change it) }, kept from its first read too.
local function gearBaseOf(itemID)
	local base = gearBaseByItemID[itemID]
	if not base then
		if not isGearLoaded(itemID) then return nil end
		local _, link, quality, _, requiredLevel, _, _, _, _, _, _, _, _, bindType = C_Item.GetItemInfo(itemID)
		if not requiredLevel then
			Planner.WantGearItem(itemID)
			return nil
		end
		base = { link = link, requiredLevel = requiredLevel, quality = quality, bindType = bindType }
		local slot = slotOf(itemID)
		if slot == "MainHand" or slot == "Ranged" then
			-- The game reads stats from the tooltip: without them yet, the base is not kept.
			local stats = C_Item.GetItemStats(link)
			if not stats then return base end
			base.dps = stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT
		end
		gearBaseByItemID[itemID] = base
	end
	return base
end

-- The name of a scanned or browsed item as it was read, and its quality: the game can forget an item.
function Planner.KeptGearName(itemID)
	local named, base = namedPieceByItemID[itemID], gearBaseByItemID[itemID]
	if named then return named.name, named.quality end
	if base and base.link then return base.link:match("%[(.-)%]"), base.quality end
end

-- When an item binds (1: on pickup, 2: on equip), nil while it is not loaded.
function Planner.ItemBindType(itemID)
	if not slotOf(itemID) then return (select(14, C_Item.GetItemInfo(itemID))) end
	local base = gearBaseOf(itemID)
	return base and base.bindType
end

-- The level a piece of gear needs, nil while it is not loaded.
function Planner.GearRequiredLevel(itemID)
	local base = gearBaseOf(itemID)
	return base and base.requiredLevel
end

-- Keeps what the gear lists need of a loaded item: the level it needs, or nil when it or its stats are not loaded.
function Planner.ReadGearItem(itemID)
	if not C_Item.IsItemDataCachedByID(itemID) then return nil end
	namedPieceOf(itemID)
	if namedPieceByItemID[itemID] == nil then return nil end
	for suffixID in variantBonusIDs(itemID):gmatch(",(%d+):") do variantStats(itemID, suffixID) end
	return Planner.GearRequiredLevel(itemID)
end

function Planner.SuffixStats(suffixID, itemID)
	local base = gearBaseOf(itemID)
	return base and suffixStats(suffixID, base.requiredLevel, slotOf(itemID), itemID)
end

-- The game's tooltip of a piece ({ itemID, link, itemKey }) on GameTooltip. link: your own copy's. itemKey: only an AH
-- listing with a random suffix has one.
function Planner.SetPieceTooltip(piece)
	local link = piece.link or piece.itemKey and suffixLink(piece.itemKey.itemID, piece.itemKey.itemSuffix)
	if link then GameTooltip:SetHyperlink(link) else GameTooltip:SetItemByID(piece.itemID) end
end

-- A listing as an option for its slot: nil when the class cannot use it by the band's first level or its stats are not
-- known. A weapon gets its DPS from its base item. A wand ranks by it (dps), a melee weapon scores it with the suffix stats.
local function listingOption(itemKey, price, slot, band, weights, classFile)
	local suffix = Planner.randomSuffixes[itemKey.itemSuffix]
	if not suffix or slotOf(itemKey.itemID) ~= slot then return nil end
	local base = gearBaseOf(itemKey.itemID)
	if not base then return nil end
	local requiredLevel = base.requiredLevel
	-- A bow, gun or crossbow with a suffix is no wand: its suffix stats and DPS are not scored here.
	if requiredLevel > band.maxLevel or not canUseListing(itemKey.itemID, slot, classFile, band.minLevel) then return nil end
	local stats = suffixStats(itemKey.itemSuffix, requiredLevel, slot, itemKey.itemID)
	if not stats then return nil end
	local isWand = slot == "Ranged"
	if slot == "MainHand" then stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or base.dps end
	return { key = "listing:" .. itemKey.itemID .. ":" .. itemKey.itemLevel .. ":" .. itemKey.itemSuffix, kind = "listing", itemID = itemKey.itemID,
		itemKey = itemKey, suffix = suffix, requiredLevel = requiredLevel, stats = stats, score = weights and Planner.GearScore(stats, weights) or 0,
		dps = isWand and base.dps or nil, isSold = true, price = price, isChecked = price ~= nil }
end

local kindOrder = { pick = 1, any = 1, alt = 2, craft = 3, listing = 4, own = 5 }

-- Wands rank by DPS; one up to 10% below the best DPS wins when its stats score higher.
-- The rank becomes the option's score: a wand within 10% of the best DPS scores 1000 plus its stats, any other its DPS.
local function rankWands(options)
	local bestDps = 0
	for _, option in ipairs(options) do bestDps = math.max(bestDps, option.dps or 0) end
	for _, option in ipairs(options) do
		local dps = option.dps or 0
		option.score = dps >= bestDps * 0.9 and 1000 + option.score + dps / 1000 or dps
	end
end

-- This AH visit's listings with a random suffix, by slot, worked out once per change of the listings.
local listingsCache = { version = -1, bySlot = {} }
local function listingsBySlot()
	if listingsCache.version == Planner.gearListingsVersion then return listingsCache.bySlot end
	local bySlot, suffixes = {}, Planner.randomSuffixes
	for _, listing in pairs(Planner.GearListings()) do
		local slot = suffixes[listing.itemKey.itemSuffix] and slotOf(listing.itemKey.itemID)
		if slot then
			local list = bySlot[slot] or {}
			bySlot[slot] = list
			list[#list + 1] = listing
		end
	end
	listingsCache.version, listingsCache.bySlot = Planner.gearListingsVersion, bySlot
	return bySlot
end

-- The listing options of a band's slot, cheapest first. Kept per band until the listings, item data, weights or class
-- change: a bag or plan change builds every band's slots again, and with thousands of listings at AH that took 2 s.
-- Shared: buildSlot copies an option before it keeps it.
local listingOptions = { byBand = {} }
local function slotListingOptions(band, slot, weights, classFile)
	if listingOptions.listingsVersion ~= Planner.gearListingsVersion or listingOptions.itemDataVersion ~= Planner.itemDataVersion then
		listingOptions = { listingsVersion = Planner.gearListingsVersion, itemDataVersion = Planner.itemDataVersion, byBand = {} }
	end
	local cached = listingOptions.byBand[band]
	if not (cached and cached.weights == weights and cached.classFile == classFile) then
		cached = { weights = weights, classFile = classFile, bySlot = {} }
		listingOptions.byBand[band] = cached
	end
	local options = cached.bySlot[slot]
	if not options then
		options = {}
		for _, listing in ipairs(listingsBySlot()[slot] or {}) do
			local option = listingOption(listing.itemKey, listing.price, slot, band, weights, classFile)
			if option then options[#options + 1] = option end
		end
		table.sort(options, function(left, right)
			if left.price ~= right.price then return left.price < right.price end
			return left.key < right.key
		end)
		cached.bySlot[slot] = options
	end
	return options
end

local function copyOf(option)
	local copy = {}
	for key, value in pairs(option) do copy[key] = value end
	return copy
end

-- The options, the chosen one and whether the slot is done, for one slot of the band (one pick).
local function buildSlot(item, band, ownership, context)
	local weights = context.weights
	local options, optionByKey = {}, {}
	local function add(option)
		if option and not optionByKey[option.key] then
			options[#options + 1] = option
			optionByKey[option.key] = option
		end
	end
	local isSuffixPick = Planner.IsSuffixPick(item)
	local pickOption
	if isSuffixPick then
		pickOption = { key = "any", kind = "any", itemID = item.itemID, entry = item, source = item.source, suffix = item.suffix, score = item.score or 0,
			dps = item.dps, isSold = true }
	else
		pickOption = namedOption(item, "pick", ownership)
	end
	-- A suffix pick's item is only an example base: a piece with that id can be your own.
	local namedIDs = { [item.itemID] = not isSuffixPick or nil }
	-- A Unique piece the other ring (or trinket) slot has chosen is no option here.
	if context.excludedIDs[item] then namedIDs[context.excludedIDs[item]] = true end
	-- A crafted piece that binds on pickup is an option only for a character with its profession.
	local function canHave(option)
		return option.isSold or option.source.kind ~= "crafted" or ownership.professionRanks[option.source.profession] ~= nil or option.place ~= nil
	end
	local others = {}
	for _, alternative in ipairs(band.alternatives or {}) do
		if alternative.slot == item.slot and not namedIDs[alternative.itemID] then
			namedIDs[alternative.itemID] = true
			local option = namedOption(alternative, "alt", ownership)
			if canHave(option) then others[#others + 1] = option end
		end
	end
	-- Two ring or trinket slots: each offers the other's piece too, unless the game marks it Unique.
	for _, other in ipairs(context.pairItems[item.slot] or {}) do
		if other ~= item and not namedIDs[other.itemID] and not Planner.IsSuffixPick(other) and not Planner.IsUniqueItem(other.itemID) then
			namedIDs[other.itemID] = true
			local option = namedOption(other, "alt", ownership)
			if canHave(option) then others[#others + 1] = option end
		end
	end
	local storedKey = ownership.choices[Planner.GearPickKey(band.minLevel, item)]
	if storedKey == true then storedKey = "own" end
	-- A listing shows only when it scores (a wand: has DPS) and no cheaper listing has as much score and wand DPS. The chosen
	-- one always shows.
	local hasListingOfPick, candidates = false, {}
	for _, option in ipairs(slotListingOptions(band, item.slot, weights, ownership.classFile)) do
		if isSuffixPick and option.suffix.name == item.suffix.name then hasListingOfPick = true end
		if option.key == storedKey then
			others[#others + 1] = copyOf(option)
		elseif option.score > 0 or option.dps then
			candidates[#candidates + 1] = option
		end
	end
	local kept = {}
	for _, option in ipairs(candidates) do
		local score, dps = math.floor(option.score * 100 + 0.5), math.floor((option.dps or 0) * 100 + 0.5)
		local isTwoHand = isTwoHander(option.itemID)
		local isBeaten = false
		for _, cheaper in ipairs(kept) do isBeaten = isBeaten or (cheaper.score >= score and cheaper.dps >= dps and cheaper.isTwoHand == isTwoHand) end
		if not isBeaten then
			kept[#kept + 1] = { score = score, dps = dps, isTwoHand = isTwoHand }
			others[#others + 1] = copyOf(option)
		end
	end
	-- "None on AH" for a suffix slot: the planner's own browse found none this visit.
	if isSuffixPick then pickOption.isNoneListed = not hasListingOfPick and Planner.IsGearBrowseAnswered(Planner.GearBrowseKey(item, band)) end
	-- Your own piece for the slot: what stands in for a suffix pick, else the best one you have that the slot's options
	-- do not name. Each piece counts once in the band.
	local own
	local standIn = context.standIns[item]
	if standIn then
		own = { key = "own", kind = "own", itemID = standIn.itemID, link = standIn.link, stats = standIn.piece and standIn.piece.stats,
			score = standIn.score, dps = standIn.piece and standIn.piece.stats and standIn.piece.stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT,
			place = standIn.status, isStandIn = true }
	else
		for _, candidate in ipairs(context.piecesBySlot[item.slot] or {}) do
			if not context.usedPieces[candidate.piece] and not namedIDs[candidate.piece.itemID] then
				context.usedPieces[candidate.piece] = true
				own = { key = "own", kind = "own", itemID = candidate.piece.itemID, link = candidate.piece.link, stats = candidate.piece.stats,
					score = candidate.score, dps = candidate.piece.stats and candidate.piece.stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT,
					place = candidate.piece.status }
				break
			end
		end
	end
	-- A chosen listing stays after the AH closes: rebuilt from its key, with the last full scan's price. Before the wands rank, so it ranks too.
	local isListed = false
	for _, option in ipairs(others) do isListed = isListed or option.key == storedKey end
	if storedKey and not isListed then
		local itemID, itemLevel, suffixID = tostring(storedKey):match("^listing:(%d+):(%d+):(%d+)$")
		if itemID then
			local option = listingOption({ itemID = tonumber(itemID), itemLevel = tonumber(itemLevel), itemSuffix = tonumber(suffixID) },
				Planner.ScannedPrice(itemID .. ":" .. itemLevel .. ":" .. suffixID), item.slot, band, weights, ownership.classFile)
			if option then
				option.place = ownedPlace(ownership, option.itemID)
				others[#others + 1] = option
			end
		end
	end
	if item.slot == "Ranged" then
		local wands = { pickOption, own }
		for _, option in ipairs(others) do wands[#wands + 1] = option end
		rankWands(wands)
	end
	-- The best you have of the slot's options and pieces.
	local bestOwned = own
	if pickOption.place and (not bestOwned or pickOption.score > bestOwned.score) then bestOwned = pickOption end
	for _, option in ipairs(others) do
		if option.place and (not bestOwned or option.score > bestOwned.score) then bestOwned = option end
	end
	-- Options are what beats what you have; the plan's piece and the chosen one always show.
	local floorScore = bestOwned and bestOwned.score + scoreRounding or nil
	local isPickShown = canHave(pickOption) or #others == 0
	if isPickShown and not (isSuffixPick and hasListingOfPick and storedKey ~= "any") then add(pickOption) end
	for _, option in ipairs(others) do
		if option.place or not floorScore or option.score > floorScore or option.key == storedKey then add(option) end
	end
	add(own)
	if #options == 0 then add(pickOption) end
	-- A piece the planned character's profession can make is a craft option: its own row ("craft:<itemID>") beside the
	-- AH one when the AH sells it, else the piece's own row is the craft.
	for index = 1, #options do
		local option = options[index]
		if option.entry and option.source.kind == "crafted" and not option.place and ownership.professionRanks[option.source.profession] then
			if option.isSold then
				add({ key = "craft:" .. option.itemID, kind = "craft", itemID = option.itemID, entry = option.entry, source = option.source,
					score = option.score, dps = option.dps, isCraft = true })
			else
				option.isCraft = true
			end
		end
	end
	table.sort(options, function(left, right)
		if math.abs(left.score - right.score) > 0.001 then return left.score > right.score end
		if kindOrder[left.kind] ~= kindOrder[right.kind] then return kindOrder[left.kind] < kindOrder[right.kind] end
		if (left.price or math.huge) ~= (right.price or math.huge) then return (left.price or math.huge) < (right.price or math.huge) end
		return left.key < right.key
	end)
	-- The chosen option: your click, else what you have when it is as good as the plan's piece, else the cheapest
	-- option for sale less than 2 below the plan's piece, else the best one for sale, else the plan's piece.
	local pickScore = pickOption.score
	local chosen = storedKey and optionByKey[storedKey]
	if not chosen and bestOwned and optionByKey[bestOwned.key] and bestOwned.score + scoreRounding >= pickScore then chosen = bestOwned end
	if not chosen then
		local cheapest, best
		for _, option in ipairs(options) do
			if option.price and not option.isNoneListed and not option.place then
				if pickScore - option.score < replaceMargin and (not cheapest or option.price < cheapest.price) then cheapest = option end
				if not best or option.score > best.score + 0.001 then best = option end
			end
		end
		chosen = cheapest or best or (optionByKey[pickOption.key] and pickOption) or options[1]
	end
	-- Done: you have the chosen option, or anything at least as good.
	local shown, isDone = chosen, chosen.place ~= nil
	if not isDone and chosen.kind == "any" and own and own.isStandIn then shown, isDone = own, true end
	if not isDone and bestOwned and bestOwned.score + scoreRounding >= chosen.score then shown, isDone = bestOwned, true end
	return { item = item, options = options, chosen = chosen, shown = shown, isDone = isDone, own = own,
		place = isDone and shown.place or nil, isChosenByClick = storedKey ~= nil and optionByKey[storedKey] == chosen }
end

-- The slots of a band, by item: { item, options, chosen, shown, isDone, own, place, isHidden } each (see buildSlot). Kept with
-- the cached ownership (CollectOwnership, made anew by a choice) until a price or a listing changes.
function Planner.BandSlots(band, ownership)
	local kept = ownership.statusesByBand and ownership.statusesByBand[band]
	if kept and kept.priceVersion == Planner.priceVersion and kept.searchCount == Planner.priceSearchCount
		and kept.listingsVersion == Planner.gearListingsVersion and kept.itemDataVersion == Planner.itemDataVersion then
		return kept.slots
	end
	local weights = Planner.BandWeights(band, ownership)
	local context = { weights = weights, standIns = Planner.SuffixPickStandIns(band, ownership),
		piecesBySlot = {}, usedPieces = {}, pairItems = {}, excludedIDs = {} }
	for _, item in ipairs(band.items) do
		if item.slot == "Finger" or item.slot == "Trinket" then
			context.pairItems[item.slot] = context.pairItems[item.slot] or {}
			table.insert(context.pairItems[item.slot], item)
		end
	end
	for _, standIn in pairs(context.standIns) do context.usedPieces[standIn.piece] = true end
	-- The pieces you have by slot, best first, worn before bags before bank; the band's named pieces stay with their slot.
	local plannedIDs = {}
	for _, item in ipairs(band.items) do
		if not Planner.IsSuffixPick(item) then plannedIDs[item.itemID] = true end
	end
	for _, piece in ipairs(ownership.pieces or {}) do
		local slot = slotOf(piece.itemID)
		if slot and not fitsClassSlot(piece.itemID, slot, ownership.classFile) then slot = nil end
		local requiredLevel = slot and select(5, C_Item.GetItemInfo(piece.link or piece.itemID))
		-- A piece in the bags or bank the band's levels cannot wear yet is not yours for the band.
		if slot and not plannedIDs[piece.itemID] and not (piece.status ~= "equipped" and requiredLevel and requiredLevel > band.maxLevel) then
			local list = context.piecesBySlot[slot] or {}
			context.piecesBySlot[slot] = list
			list[#list + 1] = { piece = piece, score = weights and Planner.GearScore(piece.stats, weights) or 0 }
		end
	end
	for _, list in pairs(context.piecesBySlot) do
		table.sort(list, function(left, right)
			if left.score ~= right.score then return left.score > right.score end
			if left.piece.status ~= right.piece.status then return statusOrder[left.piece.status] < statusOrder[right.piece.status] end
			return left.piece.itemID < right.piece.itemID
		end)
	end
	local slots = {}
	for _, item in ipairs(band.items) do slots[item] = buildSlot(item, band, ownership, context) end
	-- A Unique piece chosen in both ring (or trinket) slots: the slot whose plan does not name it chooses again without it.
	for _, pair in pairs(context.pairItems) do
		local first, second = pair[1], pair[2]
		local itemID = second and slots[first].chosen.itemID
		if second and itemID == slots[second].chosen.itemID and Planner.IsUniqueItem(itemID) then
			local again = second.itemID == itemID and first or second
			context.excludedIDs[again] = itemID
			slots[again] = buildSlot(again, band, ownership, context)
		end
	end
	-- The same piece in both ring (or trinket) slots needs two of it: with one, the second slot still has to get it.
	for _, pair in pairs(context.pairItems) do
		local first, second = pair[1] and slots[pair[1]], pair[2] and slots[pair[2]]
		-- The slot whose plan names the piece keeps it.
		if second and second.item.itemID == second.shown.itemID and first.item.itemID ~= first.shown.itemID then first, second = second, first end
		if second and first.isDone and second.isDone and first.shown.itemID == second.shown.itemID
			and ownedCount(ownership, first.shown.itemID) < 2 then
			local chosen = second.chosen
			if chosen.itemID == first.shown.itemID and chosen.place then
				local toGet = {}
				for key, value in pairs(chosen) do toGet[key] = value end
				toGet.place = nil
				for index, option in ipairs(second.options) do
					if option == chosen then second.options[index] = toGet end
				end
				chosen = toGet
				second.chosen = toGet
			end
			second.isDone, second.shown, second.place = false, chosen, nil
		end
	end
	-- With a two-hander chosen the off hand is hidden and not counted.
	for _, item in ipairs(band.items) do
		if item.slot == "MainHand" and select(4, C_Item.GetItemInfoInstant(slots[item].chosen.itemID)) == "INVTYPE_2HWEAPON" then
			for _, offHandItem in ipairs(band.items) do
				if offHandItem.slot == "OffHand" then slots[offHandItem].isHidden = true end
			end
		end
	end
	if ownership.statusesByBand then
		ownership.statusesByBand[band] = { slots = slots, priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount,
			listingsVersion = Planner.gearListingsVersion, itemDataVersion = Planner.itemDataVersion }
	end
	return slots
end

-- The band for a level: the one it falls in, or the last one below it. Nil below the first band.
function Planner.CurrentBandIndex(bands, level)
	local currentIndex
	for bandIndex, band in ipairs(bands) do
		if band.minLevel <= level then currentIndex = bandIndex end
	end
	return currentIndex
end

local rowKeyByInventorySlot = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [15] = "Back", [5] = "Chest", [9] = "Wrist",
	[10] = "Hands", [6] = "Waist", [7] = "Legs", [8] = "Feet", [11] = "Finger", [12] = "Finger2", [13] = "Trinket", [14] = "Trinket2",
	[16] = "MainHand", [17] = "OffHand", [18] = "Ranged" }
Planner.gearRowKeyByInventorySlot = rowKeyByInventorySlot

-- Named (no suffix), or with a suffix whose stats are known.
local function isKnownListing(itemKey)
	return (itemKey.itemSuffix or 0) == 0 or Planner.randomSuffixes[itemKey.itemSuffix] ~= nil
end

-- This AH visit's gear listings as a list, made once per change of the listings.
local visitListingsCache = { version = -1, list = {} }
local function visitListings()
	if visitListingsCache.version == Planner.gearListingsVersion then return visitListingsCache.list end
	local list = {}
	for key, listing in pairs(Planner.GearListings()) do
		if isKnownListing(listing.itemKey) and slotOf(listing.itemKey.itemID) then
			list[#list + 1] = { key = key, itemKey = listing.itemKey, price = listing.price }
		end
	end
	for itemID, price in pairs(Planner.NamedGearPrices()) do
		if slotOf(itemID) then list[#list + 1] = { key = "item:" .. itemID, itemKey = { itemID = itemID, itemLevel = 0, itemSuffix = 0 }, price = price } end
	end
	visitListingsCache.version, visitListingsCache.list = Planner.gearListingsVersion, list
	return list
end

Planner.VisitGearListings = visitListings -- for GearUpgrades.lua

-- The gear views go to this level, also with a plan that ends before it: its last band's weights count on.
Planner.lastGearLevel = 60

-- A listing (suffixID 0: a named one) as a piece of its slot: the slot, the level it is worn from, its score in the band of that
-- level, or of yours (level) when that is later, and in the Ranged slot its DPS. Nil when the class never wears it or its
-- item data is still to load.
function Planner.GearListingPiece(itemID, suffixID, bands, extras, level)
	local slot, classFile = slotOf(itemID), extras.classFile
	if not slot or not fitsClassSlot(itemID, slot, classFile) then return nil end
	local isNamed = suffixID == 0
	-- A named bow or wand has its own DPS; fitsClassSlot checked its type.
	local function canUse(bandIndex) return isNamed and slot == "Ranged" or canUseListing(itemID, slot, classFile, bands[bandIndex].minLevel) end
	-- No item data is asked for a piece the class never wears.
	if not canUse(#bands) then return nil end
	local kept
	if isNamed then kept = namedPieceOf(itemID) else kept = gearBaseOf(itemID) end
	if not kept or kept.requiredLevel > Planner.lastGearLevel then return nil end
	-- The armor types change with the level (mail from a band at 40: a level 37 mail piece is a piece from there).
	local bandIndex = Planner.CurrentBandIndex(bands, math.max(bands[1].minLevel, kept.requiredLevel))
	while not canUse(bandIndex) do bandIndex = bandIndex + 1 end
	local start = math.max(bands[bandIndex].minLevel, kept.requiredLevel)
	local scoredSlot, score, dps = Planner.GearListingScore(itemID, suffixID, bands[Planner.CurrentBandIndex(bands, math.max(level, start))], extras)
	if not scoredSlot then return nil end
	return slot, start, score, dps
end

-- A listing's slot, its score in one band and, in the Ranged slot, its DPS; nil when the class cannot use it. Without a
-- candidate: a full AH has thousands of pieces far below your level.
function Planner.GearListingScore(itemID, suffixID, band, extras)
	local slot, classFile = slotOf(itemID), extras.classFile
	if not slot or not fitsClassSlot(itemID, slot, classFile) then return nil end
	local weights = band.weights or extras.weights or {}
	if suffixID == 0 then
		if slot ~= "Ranged" and not canUseListing(itemID, slot, classFile, band.minLevel) then return nil end
		local named = namedPieceOf(itemID)
		if not named or named.classes and not named.classes:find(LOCALIZED_CLASS_NAMES_MALE[classFile] or "", 1, true) then return nil end
		local dps = slot == "Ranged" and named.stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or nil
		return slot, Planner.GearScore(named.stats, weights) - (dps or 0) * (weights.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0), dps
	end
	local suffix, base = Planner.randomSuffixes[suffixID], gearBaseOf(itemID)
	if not suffix or not base or not canUseListing(itemID, slot, classFile, band.minLevel) then return nil end
	local dps = base.dps
	local score = slot == "MainHand" and (dps or 0) * (weights.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0) or 0
	if variantBonusID(itemID, suffixID) then
		local stats = variantStats(itemID, suffixID)
		return stats and slot, stats and Planner.GearScore(stats, weights), slot == "Ranged" and dps or nil
	end
	local points = (Planner.greenStatPoints[base.requiredLevel + 5] or {})[slot == "MainHand" and (isTwoHander(itemID) and 1 or 4) or statPointGroups[slot]]
	if not points then return nil end
	for stat, share in pairs(suffix.shares) do score = score + (weights[stat] or 0) * math.floor(points * share / 10000 + 0.5) end
	return slot, score, slot == "Ranged" and dps or nil
end

-- A piece's score in a band: its own score there, else in the last band before it that lists it, else in its first.
local function scoreAt(entry, bandIndex)
	for index = bandIndex, 1, -1 do
		if entry.scores[index] then return entry.scores[index] end
	end
	return entry.scores[entry.firstBandIndex] or 0
end
Planner.GearScoreAt = scoreAt

-- The slots of a band, or of a list of them ({ isRange, entries }), as { item, slot, band }; a band's hidden slots too (slot.isHidden).
local function slotEntries(bandOrRange, ownership)
	if bandOrRange.isRange then return bandOrRange.entries end
	local slots, entries = Planner.BandSlots(bandOrRange, ownership), {}
	for _, item in ipairs(bandOrRange.items) do entries[#entries + 1] = { item = item, slot = slots[item], band = bandOrRange } end
	return entries
end

-- One row per reagent of one craft of a gear piece, shaped like Planner.ReagentRows for the shopping list.
function Planner.GearReagentRows(item, bagCounts, bankCounts, mailCounts)
	local rows = {}
	for _, reagent in ipairs(Planner.GearCraftReagents(item.itemID, item.source.reagents) or {}) do
		local bags, bank, inMail = bagCounts[reagent.itemID] or 0, bankCounts[reagent.itemID] or 0, mailCounts and mailCounts[reagent.itemID] or 0
		rows[#rows + 1] = {
			itemID = reagent.itemID, name = reagent.name, vendor = reagent.vendor, isAuctionCheaper = reagent.isAuctionCheaper, need = reagent.count,
			bags = bags, bank = bank, inMail = inMail, buy = math.max(0, reagent.count - (bags + bank + inMail)),
		}
	end
	return rows
end

-- The craft of a crafted option: reagent rows, their cost, whether the recipe is known, the pattern's price and item,
-- the Merchant's Favor it costs and the crates for what is missing of it (favor: what the planned character has, nil
-- when not known) and the whole cost (nil while anything has no price).
function Planner.GearCraft(entry, ownership, favor)
	local source = entry.source
	local rows = Planner.ShoppingOrder(Planner.GearReagentRows(entry, ownership.carriedBags, ownership.bank, ownership.inMail))
	local cost = Planner.CraftCost(rows)
	local recipe = recipeOf(entry.itemID)
	local isKnown = ownership.knownCraftItems[entry.itemID] or (recipe and ownership.knownRecipes[recipe.spellID]) or false
	local patternItemID = recipe and recipe.patternItemID
	local patternPrice = 0
	if not isKnown then
		if patternItemID and ((ownership.carriedBags[patternItemID] or 0) + (ownership.bank[patternItemID] or 0) + (ownership.inMail[patternItemID] or 0)) > 0 then
			patternPrice = 0
		elseif recipe and recipe.learn == "ah" then
			patternPrice = Planner.ItemAuctionPrice(patternItemID)
		elseif recipe then
			patternPrice = recipe.cost or 0
		elseif Planner.FavorCost(entry) then
			patternPrice = 0
		else
			patternPrice = moneyOf(source.cost)
		end
	end
	local favorCost = not isKnown and Planner.FavorCost(entry) or nil
	-- The crates and fill items for the missing Favor, after the turn-in silver.
	local missingFavor = favorCost and math.max(0, favorCost - (favor or 0)) or 0
	local crateChoice = missingFavor > 0 and Planner.ChosenCrate(Planner.RankCrates(), FikaPlannerDB.settings.favorCrateItemID) or nil
	local cratePlan = crateChoice and Planner.CratePlan(crateChoice, missingFavor) or nil
	-- A craft the data lists without reagents has no cost to show.
	if #rows == 0 then cost.unpriced = true end
	local total = not cost.unpriced and patternPrice and cost.craft + patternPrice + (cratePlan and cratePlan.netCost or 0) or nil
	return { rows = rows, cost = cost, isKnown = isKnown, recipe = recipe, patternPrice = patternPrice,
		patternItemID = not isKnown and recipe and recipe.learn == "ah" and patternItemID or nil,
		favorCost = favorCost, missingFavor = missingFavor, crateChoice = crateChoice, cratePlan = cratePlan, total = total }
end

-- What the planner's own AH check looks for in a band: named options for sale you do not have, the reagents and AH
-- patterns of crafts you can make, and one browse per random-suffix slot.
function Planner.GearCheckRequests(bandOrRange, ownership, enchantRows, upgradeChecks)
	local itemIDs, seenIDs, browses, seenBrowses = {}, {}, {}, {}
	local function addItem(itemID)
		if itemID and not seenIDs[itemID] then
			seenIDs[itemID] = true
			itemIDs[#itemIDs + 1] = itemID
		end
	end
	-- A Main Hand browse asks for every weapon type the class can use, for the Upgrades view only those of the picked weapon style:
	-- the others would take its pages.
	local weaponStyle = upgradeChecks and upgradeChecks.weaponStyle
	local weaponFilters, bowFilters = {}, {}
	if bowClasses[ownership.classFile] then
		for _, subClassID in ipairs({ 2, 3, 18 }) do bowFilters[#bowFilters + 1] = { classID = 2, subClassID = subClassID } end
	end
	for _, subClassID in ipairs(classWeaponSubclasses[ownership.classFile] or {}) do
		if not weaponStyle or (twoHandSubclasses[subClassID] == true) == (weaponStyle == "twoHand") then
			weaponFilters[#weaponFilters + 1] = { classID = 2, subClassID = subClassID }
		end
	end
	-- An armor slot (no trinket), a wand slot and the Main Hand browse their category with no name: green listings of any
	-- random suffix up to the last level join the slot's pieces. From 9 levels below it: a lower piece is weaker, and every
	-- page is 50 listings (up to 4 pages are read).
	local function addSlotBrowse(item, wearLevel, maxLevel, minLevel)
		local classID, subClassID = select(6, C_Item.GetItemInfoInstant(item.itemID))
		local isWand = item.slot == "Ranged" and classID == 2 and subClassID == 19
		local isWeapon = item.slot == "MainHand" and #weaponFilters > 0
		local isBow = item.slot == "Ranged" and #bowFilters > 0
		minLevel = minLevel or math.max(1, maxLevel - 9)
		local key = "any suffix|" .. item.slot .. "|" .. minLevel .. "|" .. maxLevel .. (isWeapon and weaponStyle and "|" .. weaponStyle or "")
		if item.slot ~= "Trinket" and (classID == 4 or isWand or isWeapon or isBow) and not seenBrowses[key] then
			seenBrowses[key] = true
			browses[#browses + 1] = { key = key, phrase = "", itemID = item.itemID, minLevel = minLevel, maxLevel = maxLevel,
				armorSubClassIDs = (isWand or isWeapon or isBow) and {} or wearableArmorSubClasses(ownership.classFile, wearLevel),
				itemClassFilters = isWeapon and weaponFilters or isBow and bowFilters or nil,
				filters = Enum.AuctionHouseFilter and { Enum.AuctionHouseFilter.UncommonQuality, Enum.AuctionHouseFilter.RareQuality } or nil, pages = 3 }
		end
	end
	for _, slotEntry in ipairs(slotEntries(bandOrRange, ownership)) do
		local item, slot, band = slotEntry.item, slotEntry.slot, slotEntry.band
		if not slot.isDone and not slot.isHidden then
			for _, option in ipairs(slot.options) do
				if (option.kind == "pick" or option.kind == "alt") and option.isSold and not option.place then addItem(option.itemID) end
				if option.entry and option.source.kind == "crafted" and ownership.professionRanks[option.source.profession] and not option.place then
					for _, reagent in ipairs(Planner.GearCraftReagents(option.itemID, option.source.reagents) or {}) do
						if not reagent.vendor then addItem(reagent.itemID) end
					end
					local recipe = recipeOf(option.itemID)
					if recipe and recipe.learn == "ah" then addItem(recipe.patternItemID) end
					-- A Favor pattern: every crate and its fill item, so the cheapest crate per Favor is known.
					if Planner.FavorCost(option.entry) then
						for _, crate in ipairs(Planner.crates.list) do
							addItem(crate.itemID)
							addItem(crate.fillItemID)
						end
					end
				end
			end
		end
		if not slot.isDone and not slot.isHidden then
			if Planner.IsSuffixPick(item) then
				local key = Planner.GearBrowseKey(item, band)
				if not seenBrowses[key] then
					seenBrowses[key] = true
					-- A wand browses the wand category: no armor types.
					browses[#browses + 1] = { key = key, phrase = item.suffix.phrase, itemID = item.itemID, minLevel = item.suffix.minLevel,
						maxLevel = band.maxLevel, armorSubClassIDs = (item.slot == "Ranged" or item.slot == "MainHand") and {} or wearableArmorSubClasses(ownership.classFile, band.minLevel),
						itemClassFilters = item.slot == "MainHand" and #weaponFilters > 0 and weaponFilters or nil }
				end
			end
			addSlotBrowse(item, band.minLevel, band.maxLevel)
		end
	end
	-- The upgrades of the levels, also of slots with nothing worn or picked.
	if upgradeChecks then
		for _, itemID in ipairs(upgradeChecks.itemIDs) do addItem(itemID) end
		for _, row in ipairs(upgradeChecks.rows) do
			if row.item then addSlotBrowse(row.item, upgradeChecks.wearLevel or upgradeChecks.to, upgradeChecks.to, upgradeChecks.from) end
		end
	end
	for _, enchantRow in ipairs(enchantRows or {}) do
		if enchantRow.count > 0 then
			for _, reagent in ipairs(enchantRow.option.reagents) do
				if not reagent.vendor and not Planner.IsBindOnPickup(reagent.itemID) then addItem(reagent.itemID) end
			end
		end
	end
	return { itemIDs = itemIDs, browses = browses }
end

-- Where Merchant's Favor is handed in, by faction (guides/crates-writs.md). No map spot is known yet.
local favorTurnIns = {
	Horde = { name = "Dokimi", zone = "Durotar Supply and Logistics, west of the Crossroads, The Barrens" },
	Alliance = { name = "Marcy Baker", zone = "Azeroth Commerce Authority, Three Corners, Redridge Mountains" },
}

-- The shopping list of a band: what the chosen options of the shown slots not done need. A piece to buy at AH, the
-- reagents and pattern of a craft, the crates and fill items for the Favor its patterns still need, priced like the
-- Professions list (Planner.PriceShoppingRows), apart from the Professions plans. Then the Favor rows: the
-- Favor "have/need" and each Favor pattern. An "any" pick is not on it: Check AH finds its listings first.
function Planner.GearShoppingRows(bandOrRange, ownership, favor, enchantRows)
	local rows, rowByKey = {}, {}
	local function rowFor(key, row)
		if not rowByKey[key] then
			row.need = 0
			rowByKey[key] = row
			rows[#rows + 1] = row
		end
		return rowByKey[key]
	end
	-- What a row is for (row.uses, the tile tooltip's USED IN, like the Professions list): one use per crafted piece or
	-- crate, its crafts (or crates) and what each takes.
	local function addUse(row, itemID, name, perCraft, crafts)
		row.uses = row.uses or {}
		local use
		for _, existing in ipairs(row.uses) do
			if existing.itemID == itemID then use = existing end
		end
		if not use then
			use = { name = name, itemID = itemID, perCraft = perCraft, crafts = 0, spare = 0, count = 0 }
			row.uses[#row.uses + 1] = use
		end
		use.crafts, use.count = use.crafts + crafts, use.count + perCraft * crafts
	end
	local favorNeed, favorPatterns = 0, {}
	for _, slotEntry in ipairs(slotEntries(bandOrRange, ownership)) do
		local slot = slotEntry.slot
		local chosen = slot.chosen
		if not slot.isDone and not slot.isHidden then
			if chosen.isCraft then
				local craft = Planner.GearCraft(chosen.entry, ownership, favor)
				local recipe = craft.recipe
				if craft.isKnown then
					-- Nothing to learn.
				elseif craft.favorCost then
					favorNeed = favorNeed + craft.favorCost
					favorPatterns[#favorPatterns + 1] = { entry = chosen.entry, recipe = recipe, favorCost = craft.favorCost }
				elseif recipe and recipe.patternItemID and (recipe.learn == "ah" or recipe.learn == "vendor" or recipe.learn == "bop") then
					local row = rowFor("item:" .. recipe.patternItemID, { itemID = recipe.patternItemID, name = "Pattern: " .. recipe.name,
						isPattern = true, patternRecipe = recipe })
					row.need = 1
				end
				for _, reagent in ipairs(Planner.GearCraftReagents(chosen.itemID, chosen.source.reagents) or {}) do
					local row = rowFor("item:" .. reagent.itemID, { itemID = reagent.itemID, name = reagent.name, reagent = reagent })
					row.need = row.need + reagent.count
					addUse(row, chosen.itemID, C_Item.GetItemInfo(chosen.itemID) or chosen.entry.name, reagent.count, 1)
				end
			elseif chosen.isSold and chosen.kind ~= "any" then
				local name = C_Item.GetItemInfo(chosen.itemID) or (chosen.entry and chosen.entry.name) or ("item " .. chosen.itemID)
				local row = rowFor(chosen.key, { itemID = chosen.itemID, itemKey = chosen.itemKey, isPiece = true, reagent = {},
					shownName = chosen.suffix and (name .. " " .. chosen.suffix.phrase) or nil, name = name })
				row.need = row.need + 1
				row.piecePrice = row.piecePrice or (not chosen.isNoneListed and chosen.price or nil)
			end
		elseif slot.place == "bought" and not slot.isHidden then
			-- A piece bought at AH stays on the list as in your mail, like a bought reagent.
			local shown = slot.shown
			local name = C_Item.GetItemInfo(shown.itemID) or (shown.entry and shown.entry.name) or ("item " .. shown.itemID)
			local row = rowFor(shown.key, { itemID = shown.itemID, itemKey = shown.itemKey, isPiece = true, reagent = {},
				shownName = shown.suffix and (name .. " " .. shown.suffix.phrase) or nil, name = name })
			row.need = row.need + 1
			row.boughtCount = (row.boughtCount or 0) + 1
		end
	end
	-- The reagents (or the kit) of each enchant times the pieces it goes on, with its name for the tile tooltip.
	for _, enchantRow in ipairs(enchantRows or {}) do
		if enchantRow.count > 0 then
			for _, reagent in ipairs(enchantRow.option.reagents) do
				local row = rowFor("item:" .. reagent.itemID, { itemID = reagent.itemID, name = reagent.name, reagent = reagent })
				row.need = row.need + reagent.count * enchantRow.count
				row.enchantUses = row.enchantUses or {}
				row.enchantUses[#row.enchantUses + 1] = { name = enchantRow.option.name, count = reagent.count * enchantRow.count }
			end
		end
	end
	local missingFavor = math.max(0, favorNeed - (favor or 0))
	if missingFavor > 0 then
		local choice = Planner.ChosenCrate(Planner.RankCrates(), FikaPlannerDB.settings.favorCrateItemID)
		local crate, cratePlan = choice.crate, Planner.CratePlan(choice, missingFavor)
		local crateRow = rowFor("item:" .. crate.itemID, { itemID = crate.itemID, name = crate.name, reagent = { itemID = crate.itemID } })
		crateRow.need = crateRow.need + cratePlan.crateCount
		addUse(crateRow, crate.itemID, "Merchant's Favor " .. missingFavor, 1, cratePlan.crateCount)
		local favorCurrency = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(Planner.favorCurrencyID)
		crateRow.uses[#crateRow.uses].icon = favorCurrency and favorCurrency.iconFileID or "Interface\\Icons\\INV_Misc_Coin_17"
		local fillRow = rowFor("item:" .. crate.fillItemID, { itemID = crate.fillItemID, name = crate.fillName, reagent = { itemID = crate.fillItemID } })
		fillRow.need = fillRow.need + cratePlan.fillCount
		addUse(fillRow, crate.itemID, crate.name, crate.fillCount, cratePlan.crateCount)
	end
	-- Separate from the Professions plans: their needs are on their own list.
	local priced = Planner.PriceShoppingRows(rows, ownership)
	if favorNeed > 0 then
		local have = math.min(favor or 0, favorNeed)
		local currency = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(Planner.favorCurrencyID)
		priced[#priced + 1] = { section = "favor", isFavor = true, name = "Merchant's Favor", need = favorNeed, have = have, buy = favorNeed - have,
			bags = 0, bank = 0, inMail = 0, isFavorKnown = favor ~= nil,
			icon = currency and currency.iconFileID or "Interface\\Icons\\INV_Misc_Coin_17", turnIn = favorTurnIns[UnitFactionGroup("player")] }
		for _, pattern in ipairs(favorPatterns) do
			local source = pattern.entry.source
			priced[#priced + 1] = { section = "favor", isFavorPattern = true, itemID = pattern.recipe and pattern.recipe.patternItemID,
				icon = "Interface\\Icons\\INV_Scroll_03", name = "Pattern: " .. (C_Item.GetItemInfo(pattern.entry.itemID) or pattern.entry.name),
				need = 1, have = 0, buy = 1, bags = 0, bank = 0, inMail = 0, priceText = pattern.favorCost .. " Favor",
				place = source.x and { name = source.npc, zone = source.zone or source.where, x = source.x, y = source.y } or nil, source = source }
		end
	end
	return priced
end

-- The armor kits as enchant options, made once: the kit itself is what you buy.
local kitSlots = { Chest = true, Legs = true, Hands = true, Feet = true }
local kitOptions
local function armorKitOptions()
	if kitOptions then return kitOptions end
	kitOptions = {}
	for _, kit in ipairs(Planner.armorKits or {}) do
		kitOptions[#kitOptions + 1] = { key = "kit:" .. kit.itemID, isKit = true, itemID = kit.itemID, enchantID = kit.enchantID, name = kit.name,
			effect = kit.effect, requiredLevel = kit.requiredLevel, minItemLevel = kit.minItemLevel, stats = kit.stats,
			reagents = { { itemID = kit.itemID, name = kit.name, count = 1 } } }
	end
	return kitOptions
end

-- An enchant's cost: its reagents at their price, owned ones too, like a craft (Planner.CraftCost). total is nil while a
-- reagent has no price. boundRows: the reagents that bind on pickup, never for sale, so total leaves them out.
function Planner.GearEnchantCost(enchant, ownership)
	local rows = Planner.GearReagentRows({ source = { reagents = enchant.reagents } }, ownership.carriedBags, ownership.bank, ownership.inMail)
	local buyableRows, boundRows = {}, {}
	for _, row in ipairs(rows) do
		table.insert(Planner.IsBindOnPickup(row.itemID) and boundRows or buyableRows, row)
		-- Its bind type comes with its item data.
		if not C_Item.GetItemInfo(row.itemID) then Planner.RequestItemData(row.itemID) end
	end
	local cost = Planner.CraftCost(buyableRows)
	return { buyableRows = buyableRows, boundRows = boundRows, cost = cost, total = not cost.unpriced and cost.craft or nil }
end

-- The price of count enchants, with a warning sign when it leaves out a reagent that binds on pickup.
function Planner.GearEnchantCostText(enchantCost, count)
	local Style = Planner.Style
	if not enchantCost.total then return Style.Colorize("amber", "No price yet") end
	local costText = Style.GoldText(enchantCost.total * count)
	return #enchantCost.boundRows > 0 and (Style.GlyphText("warning", "amber") .. " " .. costText) or costText
end

-- The tooltip lines that explain the warning sign: each reagent the price leaves out.
function Planner.BoundReagentLines(enchantCost)
	local lines = {}
	for _, row in ipairs(enchantCost.boundRows) do
		lines[#lines + 1] = { Planner.Style.GlyphText("warning", "amber") .. " " .. row.need .. " " .. (C_Item.GetItemInfo(row.itemID) or row.name),
			enchantCost.total and "Binds on pickup, not in the price" or "Binds on pickup", "amber" }
	end
	return lines
end

-- The saved characters with Enchanting and their skill, highest first: an enchanter applies the enchant in the trade window.
function Planner.Enchanters()
	local enchanters = {}
	local ownGUID = UnitGUID("player")
	for guid, record in pairs(FikaPlannerDB.characters or {}) do
		local professions = guid == ownGUID and Planner.ReadProfessions() or record.professions or {}
		for _, profession in ipairs(professions) do
			if profession.name == "Enchanting" then
				enchanters[#enchanters + 1] = { name = Planner.CharacterName(record), skill = profession.rank }
			end
		end
	end
	table.sort(enchanters, function(left, right)
		if left.skill ~= right.skill then return left.skill > right.skill end
		return left.name < right.name
	end)
	return enchanters
end

-- An enchant's tooltip lines after the game's own: each reagent with its cost (enchantCost: Planner.GearEnchantCost),
-- the Enchanting skill and every saved character with Enchanting (enchanters: Planner.Enchanters; green at or above
-- it, amber below); a kit's item level rule. The Gear view's enchant popover and the Enchants view's rows.
function Planner.EnchantTooltipLines(option, enchantCost, enchanters)
	local Style = Planner.Style
	local lines = {}
	if not option.isKit then
		for _, reagentRow in ipairs(enchantCost.buyableRows) do
			local price = Planner.ReagentPrice(reagentRow, true)
			lines[#lines + 1] = { reagentRow.need .. " " .. (C_Item.GetItemInfo(reagentRow.itemID) or reagentRow.name),
				price and Style.GoldText(price * reagentRow.need) or "No price yet", price and "text" or "amber" }
		end
		for _, line in ipairs(Planner.BoundReagentLines(enchantCost)) do lines[#lines + 1] = line end
		lines[#lines + 1] = { "Enchanting " .. option.skill, nil, "textDim" }
		for _, enchanter in ipairs(enchanters) do
			lines[#lines + 1] = { enchanter.name, tostring(enchanter.skill), enchanter.skill >= option.skill and "green" or "amber" }
		end
		if #enchanters == 0 then lines[#lines + 1] = { "No saved character has Enchanting", nil, "amber" } end
	elseif option.minItemLevel > 0 then
		lines[#lines + 1] = { "Only on pieces of item level " .. option.minItemLevel .. " and up", nil, "textDim" }
	end
	return lines
end

-- The Enchants view: every enchant and armor kit of every slot, picked with a count, apart from the gear plan. Its slots in the character sheet's order; the enchant names' targets per slot ("Enchant Bracer - ...").
local enchantSlots = { "Neck", "Back", "Chest", "Wrist", "Hands", "Legs", "Feet", "MainHand", "TwoHand", "OffHand" }
local enchantSlotLabels = { MainHand = "One-Hand", TwoHand = "Two-Hand", OffHand = "Shield" }
-- What a class cannot use.
local hiddenEnchantSlots = { ROGUE = { TwoHand = true, OffHand = true } }
function Planner.EnchantSlotLabel(slot) return enchantSlotLabels[slot] or slot end
local enchantTargets = { Neck = "Neck", Cloak = "Back", Chest = "Chest", Bracer = "Wrist", Gloves = "Hands", Boots = "Feet", Weapon = "MainHand",
	["2H Weapon"] = "TwoHand", Shield = "OffHand" }
-- The gear weights of a stat word in an effect ("+7 Agility", "+11 healing, +4 spell damage"); a school's damage
-- ("+7 Fire damage") is its school's weight. Weapon damage counts as DPS: an amount on
-- each swing (swingSeconds).
local effectStatKeys = {
	Strength = { "ITEM_MOD_STRENGTH_SHORT" }, Agility = { "ITEM_MOD_AGILITY_SHORT" }, Stamina = { "ITEM_MOD_STAMINA_SHORT" },
	Intellect = { "ITEM_MOD_INTELLECT_SHORT" }, Spirit = { "ITEM_MOD_SPIRIT_SHORT" },
	["spell power"] = { "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" },
	["spell damage"] = { "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", "ITEM_MOD_SPELL_POWER_SHORT" }, healing = { "ITEM_MOD_SPELL_HEALING_DONE_SHORT" },
	["attack power"] = { "ITEM_MOD_ATTACK_POWER_SHORT" }, ["mana per 5 s"] = { "ITEM_MOD_POWER_REGEN0_SHORT" },
	Defense = { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" }, ["weapon damage"] = { "ITEM_MOD_DAMAGE_PER_SECOND_SHORT", isPerSwing = true },
	["all stats"] = { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_INTELLECT_SHORT",
		"ITEM_MOD_SPIRIT_SHORT", isSum = true },
}
-- Seconds between two swings: a druid's paw in Cat Form (characters/druid/gear.md), else an assumed weapon.
local swingSeconds = { DRUID = 1 }
local function effectStatKeysOf(words)
	local school = words:match("^(%u%l+) damage$")
	return school and { "ITEM_MOD_" .. school:upper() .. "_DAMAGE_DONE_SHORT" } or effectStatKeys[words]
end

-- What an effect gives, part by part: "+7 Agility" or "+1 Stamina, +8 armor" as { amount, words }. nil for any other
-- text (a proc, "+100% Spirit for 10 s on cast").
local function effectParts(effect)
	local parts = {}
	for part in (effect .. ", "):gmatch("(.-), ") do
		local amount, words = part:match("^%+(%d+)%%? ([^,]+)$")
		if not amount or (words:find("%d") and not effectStatKeys[words]) then return nil end
		parts[#parts + 1] = { amount = tonumber(amount), words = words }
	end
	return #parts > 0 and parts or nil
end

-- Every enchant entry by key, and each slot's entries, made once: { key = "Wrist:13661" or "Chest:kit:2304", slot, option,
-- parts, searchText }. option is the enchant (Planner.gearEnchants) or the kit option; a kit is offered on the chest,
-- legs, hands and feet. searchText: the game's full name ("Enchant 2H Weapon - Impact"), the slot and the effect,
-- lower case.
local enchantEntries, enchantEntriesBySlot
local function buildEnchantEntries()
	if enchantEntries then return end
	enchantEntries, enchantEntriesBySlot = {}, {}
	for _, slot in ipairs(enchantSlots) do enchantEntriesBySlot[slot] = {} end
	local function add(slot, option, fullName)
		local searchText = table.concat({ fullName, Planner.EnchantSlotLabel(slot), option.effect }, " "):lower()
		-- A two-hand enchant keeps the key picks were saved with.
		local entry = { key = (slot == "TwoHand" and "MainHand" or slot) .. ":" .. tostring(option.key), slot = slot, option = option, parts = effectParts(option.effect), searchText = searchText }
		enchantEntries[entry.key] = entry
		table.insert(enchantEntriesBySlot[slot], entry)
	end
	local names = {}
	for name in pairs(Planner.gearEnchants or {}) do names[#names + 1] = name end
	table.sort(names)
	for _, name in ipairs(names) do
		local enchant = Planner.gearEnchants[name]
		local slot = enchantTargets[name:match("^Enchant (.-) %- ")]
		if slot then
			enchant.key = enchant.spellID
			add(slot, enchant, name)
		end
	end
	for _, slot in ipairs(enchantSlots) do
		if kitSlots[slot] then
			for _, kit in ipairs(armorKitOptions()) do add(slot, kit, kit.name) end
		end
	end
end

-- The slots that have an entry and that the class can use, in order.
function Planner.EnchantSlots(classFile)
	buildEnchantEntries()
	local slots = {}
	for _, slot in ipairs(enchantSlots) do
		if #enchantEntriesBySlot[slot] > 0 and not (hiddenEnchantSlots[classFile] and hiddenEnchantSlots[classFile][slot]) then slots[#slots + 1] = slot end
	end
	return slots
end

function Planner.EnchantEntry(key)
	buildEnchantEntries()
	return enchantEntries[key]
end

-- An entry's worth to the class: each part's amount times its stat's best weight. known: a part has a stat the
-- weights can value.
local function entryWorth(entry, weights, classFile)
	local worth, isKnown = 0, false
	for _, part in ipairs(entry.parts or {}) do
		local keys = effectStatKeysOf(part.words)
		if keys then
			isKnown = true
			-- Each of "all stats" counts; of "spell power" the best of its two keys.
			local pointWorth = 0
			for _, key in ipairs(keys) do
				local weight = weights and weights[key] or 0
				pointWorth = keys.isSum and pointWorth + weight or math.max(pointWorth, weight)
			end
			worth = worth + pointWorth * part.amount / (keys.isPerSwing and (swingSeconds[classFile] or 2.6) or 1)
		end
	end
	return worth, isKnown
end

-- The section of an effect: its first stat ("+5 Stamina, +40 armor" is Stamina). Spell power, healing and each school's
-- damage share one, the resistances too.
local function sectionTitle(parts)
	local words = parts[1].words
	if words == "healing" or words == "spell power" or words == "spell damage" or words:find("^%u%l+ damage$") then return "Spell damage and healing" end
	if words:find("resistances?$") then return "Resistances" end
	if words:find("^damage to ") then return "Damage to creatures" end
	return words:sub(1, 1):upper() .. words:sub(2)
end

-- The enchants and kits of a slot (nil, only with typed text: every slot the class uses) as sections { title, slot, kind, entries }, by what
-- they give: run speed first, then the stats the weights value, most first, then those they do not know (armor,
-- resistances), then Other, then the ones they value at nothing (Strength for a mage). In a section the most worth first,
-- then the highest amount. Typed text: the entries whose search text (the game's full name, the slot, the effect) holds
-- it, one section per slot. classFile: whose weights and slots they are.
function Planner.EnchantSections(slot, weights, text, classFile)
	buildEnchantEntries()
	local sections, sectionByTitle = {}, {}
	local function add(title, fields, entry)
		local section = sectionByTitle[title]
		if not section then
			section = fields
			section.title, section.entries = title, {}
			sectionByTitle[title] = section
			sections[#sections + 1] = section
		end
		section.entries[#section.entries + 1] = entry
		return section
	end
	text = strtrim(text or ""):lower()
	if text ~= "" then
		for _, slotName in ipairs(slot and { slot } or Planner.EnchantSlots(classFile)) do
			for _, entry in ipairs(enchantEntriesBySlot[slotName]) do
				if entry.searchText:find(text, 1, true) then
					add(Planner.EnchantSlotLabel(slotName), { kind = "search", slot = slotName }, entry)
				end
			end
		end
		for _, section in ipairs(sections) do
			table.sort(section.entries, function(left, right) return left.option.name < right.option.name end)
		end
		return sections
	end
	local worthOf = {}
	for _, entry in ipairs(enchantEntriesBySlot[slot]) do
		local worth, isKnown = entryWorth(entry, weights, classFile)
		worthOf[entry] = worth
		local section = add(entry.parts and sectionTitle(entry.parts) or "Other", { kind = entry.parts and "stat" or "other", slot = slot, worth = 0, isKnown = false }, entry)
		section.worth, section.isKnown = math.max(section.worth, worth), section.isKnown or isKnown
	end
	for _, section in ipairs(sections) do
		section.rank = section.title == "Run speed" and 1 or section.kind == "other" and 4 or section.worth > 0 and 2
			or weights and section.isKnown and 5 or 3
		table.sort(section.entries, function(left, right)
			if worthOf[left] ~= worthOf[right] then return worthOf[left] > worthOf[right] end
			local leftAmount, rightAmount = left.parts and left.parts[1].amount or 0, right.parts and right.parts[1].amount or 0
			if leftAmount ~= rightAmount then return leftAmount > rightAmount end
			local leftNeed, rightNeed = left.option.skill or left.option.requiredLevel or 0, right.option.skill or right.option.requiredLevel or 0
			if leftNeed ~= rightNeed then return leftNeed > rightNeed end
			return left.option.name < right.option.name
		end)
	end
	table.sort(sections, function(first, second)
		if first.rank ~= second.rank then return first.rank < second.rank end
		if first.worth ~= second.worth then return first.worth > second.worth end
		return first.title < second.title
	end)
	return sections
end

-- What an entry is called in a row and in the copied text: what it gives, or its name when that is no stat ("Crusader").
function Planner.EnchantLabel(entry)
	return entry.parts and entry.option.effect or entry.option.name
end

-- The enchant slot a piece goes with, nil for one that takes no enchant. An off-hand weapon takes the one-hand enchants.
local enchantSlotOverrides = { INVTYPE_2HWEAPON = "TwoHand", INVTYPE_WEAPONOFFHAND = "MainHand", INVTYPE_SHIELD = "OffHand" }
function Planner.EnchantSlotOf(itemID)
	buildEnchantEntries()
	local equipLocation = select(4, C_Item.GetItemInfoInstant(itemID))
	local slot = enchantSlotOverrides[equipLocation] or slotByEquipLocation[equipLocation]
	return enchantEntriesBySlot[slot] and slot
end

-- The entries that give a piece of this slot this enchant (an enchant id is shared by slots and by a few enchants of one
-- slot). A two-hander takes the enchants of any weapon too.
function Planner.EntriesOfEnchant(slot, enchantID)
	buildEnchantEntries()
	local found = {}
	for _, list in ipairs(enchantID and { enchantEntriesBySlot[slot], slot == "TwoHand" and enchantEntriesBySlot.MainHand or nil } or {}) do
		for _, entry in ipairs(list) do
			if entry.option.enchantID == enchantID then found[#found + 1] = entry end
		end
	end
	return found
end

-- The worn pieces of each enchant slot with their enchant: slot to a list of { itemID, link, isEnchanted, key, label }, two
-- for a one-hander in each hand. key (the entry's) and label are nil for an enchant the data does not know.
function Planner.WornEnchantPieces(ownership)
	buildEnchantEntries()
	local piecesBySlot = {}
	for _, piece in ipairs(ownership.isClassPlan and {} or ownership.pieces) do
		local slot = piece.status == "equipped" and Planner.EnchantSlotOf(piece.itemID)
		if slot then
			local enchantID = Planner.LinkEnchantID(piece.link)
			local worn = { itemID = piece.itemID, link = piece.link, isEnchanted = enchantID ~= nil }
			local entry = Planner.EntriesOfEnchant(slot, enchantID)[1]
			if entry then worn.key, worn.label = entry.key, Planner.EnchantLabel(entry) end
			piecesBySlot[slot] = piecesBySlot[slot] or {}
			table.insert(piecesBySlot[slot], worn)
		end
	end
	return piecesBySlot
end

-- The picked enchants as text for an enchanter, "Wrist +7 Agility, x2 Hands +10 Agility", without the kits (you use those
-- yourself). One text per chat message: the game takes 255 bytes.
local maxChatBytes = 255
function Planner.EnchantMessages(picks)
	local messages = {}
	for _, pick in ipairs(picks) do
		if not pick.entry.option.isKit then
			local text = (pick.count > 1 and ("x" .. pick.count .. " ") or "") .. Planner.EnchantSlotLabel(pick.entry.slot) .. " " .. Planner.EnchantLabel(pick.entry)
			local last = messages[#messages]
			if last and #last + 2 + #text <= maxChatBytes then messages[#messages] = last .. ", " .. text else messages[#messages + 1] = text end
		end
	end
	return messages
end

-- The picks of the planned character, in the order they were first picked: { entry, count }. Saved in
-- plans[guid].enchantShopPicks as { key, count }; a key the data no longer has is left out.
function Planner.EnchantPicks(planSettings)
	local picks = {}
	for _, saved in ipairs(planSettings.enchantShopPicks or {}) do
		local entry = Planner.EnchantEntry(saved.key)
		if entry and saved.count > 0 then picks[#picks + 1] = { entry = entry, count = saved.count } end
	end
	return picks
end

-- Sets a pick's count: 0 takes it off, a new one goes last.
function Planner.SetEnchantPickCount(planSettings, key, count)
	local saved = planSettings.enchantShopPicks or {}
	for index, pick in ipairs(saved) do
		if pick.key == key then
			if count > 0 then pick.count = count else table.remove(saved, index) end
			if #saved == 0 then planSettings.enchantShopPicks = nil end
			return
		end
	end
	if count > 0 then
		saved[#saved + 1] = { key = key, count = count }
		planSettings.enchantShopPicks = saved
	end
end

-- The picks as enchant rows for the shopping list and Check AH (Planner.GearShoppingRows, Planner.GearCheckRequests):
-- each option's reagents (or its kit) times its count, named with its slot for the tile tooltip ("Agility (Two-Hand)").
function Planner.EnchantPickRows(picks)
	local rows = {}
	for _, pick in ipairs(picks) do
		local option = pick.entry.option
		local place = Planner.EnchantSlotLabel(pick.entry.slot)
		rows[#rows + 1] = { option = { name = option.name .. " (" .. place .. ")", reagents = option.reagents }, count = pick.count }
	end
	return rows
end

-- /fp listings: what AH's browse results hold and why each gear listing is or is not a piece of the planned character, to copy
-- into the AI chat.
function Planner.GearListingsReport()
	local plan = Planner.ResolvePlan()
	local report = { version = Planner.addonVersion, isAuctionHouseOpen = Planner.isAuctionHouseOpen == true, browse = {}, listings = {} }
	local results = C_AuctionHouse and C_AuctionHouse.GetBrowseResults and C_AuctionHouse.GetBrowseResults() or {}
	report.browseCount = #results
	for index, result in ipairs(results) do
		local itemKey = result.itemKey or {}
		if index <= 25 then
			local name, _, quality, _, requiredLevel = C_Item.GetItemInfo(itemKey.itemID or 0)
			-- false for a missing value: a nil would end the JSON array there.
			report.browse[index] = { itemKey.itemID or false, itemKey.itemLevel or false, itemKey.itemSuffix or false, result.minPrice or false,
				name or false, quality or false, requiredLevel or false }
		end
	end
	local bands = plan and Planner.GearBands(plan.classFile, plan.specName)
	if not bands then
		report.plan = "none"
		return report
	end
	report.plan = { plan.classFile, plan.specName, plan.level }
	local extras = { classFile = plan.classFile, weights = Planner.GearWeights(plan.classFile, plan.specName) }
	local listings = visitListings()
	report.listingCount = #listings
	for index = 1, math.min(40, #listings) do
		local listing = listings[index]
		local itemID, suffix = listing.itemKey.itemID, Planner.randomSuffixes[listing.itemKey.itemSuffix]
		local classID, subClassID = select(6, C_Item.GetItemInfoInstant(itemID))
		local slot, start, score = Planner.GearListingPiece(itemID, listing.itemKey.itemSuffix or 0, bands, extras, plan.level)
		report.listings[index] = { listing.key, listing.price, suffix and suffix.phrase or "named", slotOf(itemID) or "no slot", classID or false, subClassID or false,
			start or false, slot and score or "no piece" }
	end
	return report
end
