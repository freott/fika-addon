-- The Forever Export tools: the character's state as one JSON string to copy (/fe), bag gear sorted by level
-- (/fe sort) and attached to a mail (/fe mail). Uses the C_ APIs when they exist, else the Classic globals.

local _, Planner = ...
local Style = Planner.Style
local exportFrame
-- Use C_Item like Pawn does on this client: the old item globals can break /fe.
local getItemInfo, getItemStats = C_Item.GetItemInfo, C_Item.GetItemStats or GetItemStats
-- Set by the first CollectState after login (see RequestSnapshot).
local isStateCollected = false

local function encodeJson(value)
	local valueType = type(value)
	if valueType == "table" then
		if #value > 0 or next(value) == nil then
			local parts = {}
			for _, element in ipairs(value) do
				parts[#parts + 1] = encodeJson(element)
			end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local parts = {}
		for key, element in pairs(value) do
			parts[#parts + 1] = encodeJson(tostring(key)) .. ":" .. encodeJson(element)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	elseif valueType == "string" then
		return '"' .. value:gsub('[%c"\\]', function(character)
			return string.format("\\u%04x", character:byte())
		end) .. '"'
	elseif valueType == "number" or valueType == "boolean" then
		return tostring(value)
	end
	return "null"
end
Planner.EncodeJson = encodeJson

local function collectQuestLog()
	local questsInLog = {}
	local entryCount = C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries()
		or GetNumQuestLogEntries()
	for index = 1, entryCount do
		local questID, title, level, isHeader, isComplete
		if C_QuestLog and C_QuestLog.GetInfo then
			local info = C_QuestLog.GetInfo(index)
			if info then
				questID, title, level, isHeader = info.questID, info.title, info.level, info.isHeader
				isComplete = not isHeader and C_QuestLog.IsComplete and C_QuestLog.IsComplete(questID)
			end
		else
			local complete
			title, level, _, isHeader, _, complete, _, questID = GetQuestLogTitle(index)
			isComplete = complete == 1
		end
		if questID and questID > 0 and not isHeader then
			local objectives = {}
			if C_QuestLog and C_QuestLog.GetQuestObjectives then
				for _, objective in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
					objectives[#objectives + 1] = {
						text = objective.text,
						done = objective.finished,
						have = objective.numFulfilled,
						need = objective.numRequired,
					}
				end
			end
			questsInLog[#questsInLog + 1] = {
				id = questID, title = title, level = level, complete = isComplete and true or false,
				objectives = objectives,
			}
		end
	end
	return questsInLog
end

local function collectCompletedQuests()
	local completedQuestIDs = {}
	if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
		completedQuestIDs = C_QuestLog.GetAllCompletedQuestIDs()
	elseif GetQuestsCompleted then
		for questID in pairs(GetQuestsCompleted()) do
			completedQuestIDs[#completedQuestIDs + 1] = questID
		end
	end
	table.sort(completedQuestIDs)
	return completedQuestIDs
end

-- The two primary professions first, then the secondary ones. The Classic skill list (GetSkillLineInfo) is empty on
-- this client, so this uses the modern profession API.
function Planner.ReadProfessions()
	local professions = {}
	if not GetProfessions then return professions end
	local primaryIndex, secondaryIndex, archaeologyIndex, fishingIndex, cookingIndex = GetProfessions()
	for slot, professionIndex in pairs({ primaryIndex, secondaryIndex, archaeologyIndex, fishingIndex, cookingIndex }) do
		local name, icon, rank, maxRank, _, _, skillLine = GetProfessionInfo(professionIndex)
		professions[#professions + 1] = { name = name, icon = icon, rank = rank, max = maxRank, skillLine = skillLine, isPrimary = slot <= 2 }
	end
	table.sort(professions, function(left, right)
		if left.isPrimary ~= right.isPrimary then return left.isPrimary end
		return left.name < right.name
	end)
	return professions
end

local function collectReputations()
	local reputations = {}
	if C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
		for index = 1, C_Reputation.GetNumFactions() do
			local faction = C_Reputation.GetFactionDataByIndex(index)
			if faction and not faction.isHeader then
				reputations[#reputations + 1] = {
					name = faction.name, id = faction.factionID, standing = faction.reaction,
					value = faction.currentStanding, min = faction.currentReactionThreshold,
					max = faction.nextReactionThreshold,
				}
			end
		end
	elseif GetNumFactions then
		for index = 1, GetNumFactions() do
			local name, _, standing, minValue, maxValue, value, _, _, isHeader, _, _, _, _, factionID = GetFactionInfo(index)
			if name and not isHeader then
				reputations[#reputations + 1] = {
					name = name, id = factionID, standing = standing, value = value, min = minValue, max = maxValue,
				}
			end
		end
	end
	return reputations
end

local function collectCurrencies()
	local currencies = {}
	if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize) then return currencies end
	for index = 1, C_CurrencyInfo.GetCurrencyListSize() do
		local currency = C_CurrencyInfo.GetCurrencyListInfo(index)
		if currency and not currency.isHeader then
			currencies[#currencies + 1] = { name = currency.name, amount = currency.quantity }
		end
	end
	return currencies
end

local function collectEquipment()
	local equipment = {}
	for slot = 1, 19 do
		local itemID = GetInventoryItemID("player", slot)
		if itemID then
			local link = GetInventoryItemLink("player", slot)
			local itemString = link and link:match("item:[%-%d:]+")
			-- item:itemID:enchantID:gem1:gem2:gem3:gem4:suffixID:...; empty fields stay in place.
			local itemFields = {}
			for field in ((itemString or "") .. ":"):gmatch("([^:]*):") do
				itemFields[#itemFields + 1] = field
			end
			equipment[#equipment + 1] = {
				slot = slot, id = itemID, link = link, item = itemString,
				enchantId = tonumber(itemFields[3]), suffixId = tonumber(itemFields[8]),
				stats = link and getItemStats(link),
			}
		end
	end
	return equipment
end

-- Poisons and stones on the weapons. timeLeft comes in milliseconds.
local function collectWeaponEnchants()
	local weaponEnchants = {}
	if not (C_Item.GetWeaponEnchantInfo and Enum and Enum.WeaponSlot) then return weaponEnchants end
	for _, slotName in ipairs({ "MainHand", "OffHand", "Ranged" }) do
		for _, enchant in pairs(C_Item.GetWeaponEnchantInfo(Enum.WeaponSlot[slotName]) or {}) do
			if enchant.hasEnchant then
				weaponEnchants[#weaponEnchants + 1] = {
					slot = slotName, enchantId = enchant.enchantID, charges = enchant.charges,
					secondsLeft = enchant.timeLeft and math.floor(enchant.timeLeft / 1000),
				}
			end
		end
	end
	return weaponEnchants
end

-- Forever keeps talents and Legacy perks as trait nodes (C_Traits). The Classic GetTalentInfo functions are not
-- loaded on this client.
local function readTraitNode(configID, nodeID)
	local node = C_Traits.GetNodeInfo(configID, nodeID)
	local entryID = node and (node.activeEntry and node.activeEntry.entryID or node.entryIDs[1])
	local entry = entryID and C_Traits.GetEntryInfo(configID, entryID)
	local definition = entry and C_Traits.GetDefinitionInfo(entry.definitionID)
	if not definition then return nil end
	local name = definition.overrideName
	if not name or name == "" then name = C_Spell.GetSpellName(definition.spellID) end
	return {
		name = name, spellId = definition.spellID, definitionId = entry.definitionID, rank = node.activeRank, maxRank = node.maxRanks,
		posX = node.posX, posY = node.posY, groupIDs = node.groupIDs,
	}
end

-- Nodes have pixel positions, not tiers. A talent's tier and column are its place among the distinct
-- rows and columns used in its tree.
local function positionIndexes(talents, positionKey)
	local positions, indexByPosition = {}, {}
	for _, talent in ipairs(talents) do
		if not indexByPosition[talent[positionKey]] then
			indexByPosition[talent[positionKey]] = true
			positions[#positions + 1] = talent[positionKey]
		end
	end
	table.sort(positions)
	for index, position in ipairs(positions) do indexByPosition[position] = index end
	return indexByPosition
end

-- One spec group: the three trees in game order, each with its talents and points spent.
local function collectTalentGroup(configID)
	local configInfo = C_Traits.GetConfigInfo(configID)
	local treeID = configInfo and configInfo.treeIDs[1]
	if not treeID then return nil end
	local trees, treeByGroupID = {}, {}
	local displayInfos = C_Traits.GetGroupDisplayInfoByTreeID(treeID)
	table.sort(displayInfos, function(left, right) return left.orderIndex < right.orderIndex end)
	for _, displayInfo in ipairs(displayInfos) do
		local tree = { name = displayInfo.displayName, points = 0, talents = {} }
		trees[#trees + 1] = tree
		treeByGroupID[displayInfo.groupID] = tree
	end
	for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
		local talent = readTraitNode(configID, nodeID)
		for _, groupID in ipairs(talent and talent.groupIDs or {}) do
			local tree = treeByGroupID[groupID]
			if tree then
				tree.talents[#tree.talents + 1] = talent
				tree.points = tree.points + talent.rank
				break
			end
		end
	end
	local pointsPerTree = {}
	for _, tree in ipairs(trees) do
		local tierByPosY, columnByPosX = positionIndexes(tree.talents, "posY"), positionIndexes(tree.talents, "posX")
		for _, talent in ipairs(tree.talents) do
			talent.tier, talent.column = tierByPosY[talent.posY], columnByPosX[talent.posX]
			talent.posX, talent.posY, talent.groupIDs = nil, nil, nil
		end
		table.sort(tree.talents, function(left, right)
			if left.tier ~= right.tier then return left.tier < right.tier end
			return left.column < right.column
		end)
		pointsPerTree[#pointsPerTree + 1] = tree.points
	end
	return { trees = trees, pointsPerTree = table.concat(pointsPerTree, "/") }
end

-- Both spec groups (dual spec from level 40); the second has no config until dual spec is learned.
local function collectTalents()
	local talents = { groups = {} }
	if not (C_Traits and C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup) then return talents end
	talents.activeGroup = C_SpecializationInfo.GetActiveSpecGroup()
	for groupIndex = 1, 2 do
		local configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(groupIndex)
		local talentGroup = configID and collectTalentGroup(configID)
		if talentGroup then
			talentGroup.group = groupIndex
			talents.groups[#talents.groups + 1] = talentGroup
		end
	end
	return talents
end

-- The learned Legacy perks of this character, from the three Legacy trees.
local function collectLegacyPerks()
	local legacyPerks = {}
	local legacyConstants = Constants and Constants.LegacyConsts
	if not (legacyConstants and C_Traits) then return legacyPerks end
	-- Tree names are the game's own strings, as the Legacy window shows them.
	local legacyTrees = {
		{ name = LEGACY_TREE_PROFESSIONS, treeID = legacyConstants.LEGACY_TREE_PROFESSIONS_ID },
		{ name = LEGACY_TREE_ADVENTURE, treeID = legacyConstants.LEGACY_TREE_ADVENTURE_ID },
		{ name = LEGACY_TREE_PROGRESSION, treeID = legacyConstants.LEGACY_TREE_PROGRESSION_ID },
	}
	for _, legacyTree in ipairs(legacyTrees) do
		local configID = C_Traits.GetConfigIDByTreeID(legacyTree.treeID)
		for _, nodeID in ipairs(configID and C_Traits.GetTreeNodes(legacyTree.treeID) or {}) do
			local perk = readTraitNode(configID, nodeID)
			if perk and perk.rank > 0 then
				legacyPerks[#legacyPerks + 1] = {
					tree = legacyTree.name, name = perk.name, spellId = perk.spellId, rank = perk.rank, maxRank = perk.maxRank,
				}
			end
		end
	end
	return legacyPerks
end

-- An error in the talent, Legacy or weapon enchant reads is exported as text instead of breaking the whole export.
local function collectOrError(collect)
	local isCollected, result = pcall(collect)
	return isCollected and result or { error = tostring(result) }
end

-- The items as a list for the export and as itemID -> count for the planner. Gear keeps each piece's link, so the
-- Gear tab can read its random suffix and stats.
local function collectContainers(firstBag, lastBag)
	local items, gearLinks, boundCounts = {}, {}, {}
	for bag = firstBag, lastBag do
		local slotCount = C_Container and C_Container.GetContainerNumSlots(bag) or GetContainerNumSlots(bag)
		for slot = 1, slotCount or 0 do
			local itemID, count, link
			if C_Container and C_Container.GetContainerItemInfo then
				local info = C_Container.GetContainerItemInfo(bag, slot)
				if info then
					itemID, count, link = info.itemID, info.stackCount, info.hyperlink
					if info.isBound then boundCounts[itemID] = (boundCounts[itemID] or 0) + (count or 1) end
				end
			else
				local _
				_, count, _, _, _, _, link, _, _, itemID = GetContainerItemInfo(bag, slot)
			end
			if itemID then
				items[itemID] = (items[itemID] or 0) + (count or 1)
				if link and Planner.IsGearItem(itemID) then
					gearLinks[itemID] = gearLinks[itemID] or {}
					table.insert(gearLinks[itemID], link)
				end
			end
		end
	end
	local itemList = {}
	for itemID, count in pairs(items) do
		itemList[#itemList + 1] = { id = itemID, count = count, links = gearLinks[itemID] }
	end
	return itemList, items, boundCounts
end

-- The bags read once per change (Planner.bagsVersion): the list, the counts by item id and the gear pieces with
-- their stats. Callers only read them.
local bagRead = {}
local function readBags()
	if bagRead.version ~= Planner.bagsVersion then
		local list, counts, boundCounts = collectContainers(0, NUM_BAG_SLOTS + 1)
		bagRead = { version = Planner.bagsVersion, list = list, counts = counts, boundCounts = boundCounts }
	end
	return bagRead
end

function Planner.CountBagItems()
	return readBags().counts
end

-- The soulbound part of those counts: these can never be posted.
function Planner.CountBoundBagItems()
	return readBags().boundCounts
end

-- The bag items as a list, gear with its links: { id, count, links }.
function Planner.BagItems()
	return readBags().list
end

-- The bag gear with its links and stats: { itemID, status = "bags", link, stats }, for the gear status.
function Planner.BagGearPieces()
	local read = readBags()
	if not read.pieces then
		read.pieces = {}
		for _, item in ipairs(read.list) do
			for _, link in ipairs(item.links or {}) do
				read.pieces[#read.pieces + 1] = { itemID = item.id, status = "bags", link = link, stats = C_Item.GetItemStats(link) }
			end
		end
	end
	return read.pieces
end

-- The export keeps its own field names for the AI chat.
local function collectMacros()
	local macros = {}
	for _, macro in ipairs(Planner.ReadMacros()) do
		macros[#macros + 1] = { name = macro.name, icon = macro.icon, body = macro.body, perCharacter = macro.isCharacter }
	end
	return macros
end

function Planner.CollectState()
	-- Combat hides some values behind secret values on this client; keep the last saved state instead.
	if InCombatLockdown() then return end
	local state = FikaPlannerDB
	state.addonVersion = Planner.addonVersion
	state.savedAt = date("!%Y-%m-%dT%H:%M:%SZ")
	state.name, state.realm = UnitName("player"), GetRealmName()
	state.class, state.race = select(2, UnitClass("player")), select(2, UnitRace("player"))
	state.level, state.xp, state.xpMax = UnitLevel("player"), UnitXP("player"), UnitXPMax("player")
	state.money = GetMoney()
	state.questLog = collectQuestLog()
	state.completedQuests = collectCompletedQuests()
	state.skills = Planner.ReadProfessions()
	state.reputations = collectReputations()
	state.currencies = collectCurrencies()
	state.equipment = collectEquipment()
	state.weaponEnchants = collectOrError(collectWeaponEnchants)
	state.talents = collectOrError(collectTalents)
	state.legacyPerks = collectOrError(collectLegacyPerks)
	state.bags = Planner.BagItems()
	state.macros = collectMacros()
	isStateCollected = true
	Planner.SaveSimCharacter(Planner.CharacterRecord(), state.talents)
	-- The spec can come from the talents just read.
	Planner.planVersion = Planner.planVersion + 1
	Planner.SaveCharacterSnapshot()
	local character = Planner.CharacterRecord()
	state.bank, state.bankSavedAt = character.bank, character.bankSavedAt
end

-- This character's snapshot, so the planner on another character can plan and shop for it. Keyed by GUID: Forever
-- characters share a first name ("Kara Vale", "Kara Dunn").
function Planner.SaveCharacterSnapshot()
	-- Combat hides some values behind secret values; the snapshot after combat brings it up to date.
	if InCombatLockdown() then return end
	local character = Planner.CharacterRecord()
	character.name, character.fullName, character.realm = UnitName("player"), Planner.PlayerFullName(), GetRealmName()
	character.class, character.level = select(2, UnitClass("player")), UnitLevel("player")
	-- Before the first point the picked talent plan's tree, so "Plan for" this character shows the same gear plan.
	character.specName = Planner.DetectSpecName() or Planner.TalentPlanSpecName(character.class)
	character.professions = Planner.ReadProfessions()
	character.equipment = collectEquipment()
	character.bags = Planner.BagItems()
	character.savedAt = date("!%Y-%m-%dT%H:%M:%SZ")
	-- Merchant's Favor, for the Favor patterns of the gear plan; nil when this client cannot read it.
	character.favor, character.favorSavedAt = Planner.ReadFavor(), character.savedAt
	-- Gold and craft cooldowns for the Characters tab.
	character.money, character.moneySavedAt = GetMoney(), character.savedAt
	-- Clock time: the Characters tab grows rested XP from it while the character is offline.
	character.xp, character.xpMax, character.restedXP = UnitXP("player"), UnitXPMax("player"), GetXPExhaustion() or 0
	character.isResting, character.xpSavedTime = IsResting(), time()
	Planner.SaveCooldowns()
	Planner.SaveWeekly()
end

-- At most one snapshot every 2 seconds. It waits for the first CollectState after login: before that the talents in
-- FikaPlannerDB are the last character's, and the spec read from them would be wrong.
local isSnapshotPending = false
function Planner.RequestSnapshot()
	if isSnapshotPending or not isStateCollected then return end
	isSnapshotPending = true
	C_Timer.After(2, function()
		isSnapshotPending = false
		Planner.SaveCharacterSnapshot()
	end)
end

function Planner.CollectBank()
	if InCombatLockdown() then return end
	local bankItems = collectContainers(-1, -1)
	for _, item in ipairs((collectContainers(NUM_BAG_SLOTS + 2, NUM_BAG_SLOTS + 2 + (NUM_BANKBAGSLOTS or 7)))) do
		bankItems[#bankItems + 1] = item
	end
	local character = Planner.CharacterRecord()
	character.bank, character.bankSavedAt = bankItems, date("!%Y-%m-%dT%H:%M:%SZ")
	FikaPlannerDB.bank, FikaPlannerDB.bankSavedAt = character.bank, character.bankSavedAt
end

-- Above the planner window (strata MEDIUM), so it never opens hidden behind it. Escape closes it; closing drops the
-- text.
local function createTextFrame(frameName, titleText, height)
	local textFrame = Style.Window(frameName, titleText, 600, height)
	textFrame:SetFrameStrata("DIALOG")
	textFrame:SetPoint("CENTER")
	textFrame:Hide()
	return textFrame
end

-- Shows one line to copy: data as JSON (the export, /fp perf), or a text as it is (a Warcraft Logs link).
function Planner.ShowCopyText(data, titleText)
	if not exportFrame then
		exportFrame = createTextFrame("ForeverPlannerExportFrame", "Copy for AI chat", 144)
		-- One line, not a multi-line box: a multi-line box wraps the export into thousands of lines, which is slow to lay
		-- out. Ctrl+C still copies all of it.
		local editBox = Style.EditBox(exportFrame, "")
		editBox:SetPoint("TOPLEFT", 16, -56)
		editBox:SetPoint("TOPRIGHT", -16, -56)
		editBox:SetMaxLetters(0)
		editBox:SetMaxBytes(0)
		editBox:HookScript("OnEditFocusGained", function() editBox:HighlightText() end)
		editBox:SetScript("OnEscapePressed", function() exportFrame:Hide() end)
		local hint = Style.Text(exportFrame, Style.size.body, "textDim")
		hint:SetPoint("TOPLEFT", editBox, "BOTTOMLEFT", 0, -12)
		hint:SetText("Press Ctrl+C, then Escape.")
		exportFrame:SetScript("OnHide", function()
			editBox:ClearFocus()
			editBox:SetText("")
		end)
		exportFrame.editBox = editBox
	end
	exportFrame.title:SetText(titleText or "Copy for AI chat")
	exportFrame:Show()
	exportFrame:Raise()
	exportFrame.editBox:SetText(type(data) == "string" and data or encodeJson(data))
	exportFrame.editBox:SetCursorPosition(0)
	exportFrame.editBox:SetFocus()
	exportFrame.editBox:HighlightText()
end

-- The whole export is about 110 KB, so a question on one topic pastes only its part. keys: fields of the export;
-- recordKeys: fields of this character's record; gearOnly: bags and bank, gear only.
Planner.exportParts = {
	{ key = "prof", name = "Professions", icon = "Interface\\Icons\\Trade_Alchemy",
		tooltip = "Skills, Legacy perks, skill-up log, known recipes, cooldowns, vendor findings, recipe prices, reagents the game changed.",
		keys = { "skills", "legacyPerks", "skillUps", "vendorItemsByPlace", "blockedRecipes" }, recordKeys = { "knownRecipes", "cooldowns" } },
	{ key = "gear", name = "Gear and talents", icon = "Interface\\Icons\\INV_Chest_Chain",
		tooltip = "Worn gear, gear in bags and bank, talents, Legacy perks, weapon enchants.",
		keys = { "equipment", "weaponEnchants", "talents", "legacyPerks" }, gearOnly = true },
	{ key = "quests", name = "Quests", icon = "Interface\\Icons\\INV_Misc_Book_08",
		tooltip = "Quest log, completed quests, reputations.", keys = { "questLog", "completedQuests", "reputations" } },
	{ key = "macros", name = "Macros", icon = "Interface\\Icons\\INV_Misc_Note_01",
		tooltip = "Macros and worn gear.", keys = { "macros", "equipment" } },
}
local exportHeaderKeys = { "addonVersion", "savedAt", "name", "class", "race", "level" }

local function gearOnly(items)
	local gear = {}
	for _, item in ipairs(items or {}) do
		if item.links then gear[#gear + 1] = item end
	end
	return gear
end

-- What the best path reads for every route's recipes, so tests/replay.lua can plan with real prices offline.
-- Built only on export: it reads about 1500 items.
local function collectSkillUpInputs()
	local items, inMail = {}, Planner.ItemsInMail()
	local function addItem(itemID)
		if not itemID or items[tostring(itemID)] then return end
		local have = C_Item.GetItemCount(itemID, true) + (inMail[itemID] or 0)
		local classID = select(6, C_Item.GetItemInfoInstant(itemID))
		items[tostring(itemID)] = { a = Planner.ItemAuctionPrice(itemID), v = Planner.VendorPrice(itemID), s = select(11, C_Item.GetItemInfo(itemID)),
			gear = Planner.IsSingleItem(itemID, classID) or nil, have = have > 0 and have or nil }
	end
	for _, recipes in pairs(Planner.recipes) do
		for _, recipe in ipairs(recipes) do
			addItem(recipe.itemID)
			addItem(recipe.patternItemID)
			for _, reagent in ipairs(recipe.reagents) do addItem(reagent.itemID) end
		end
	end
	local settings = FikaPlannerDB.settings
	return { items = items, auctionSalesGear = settings.auctionSalesGear, auctionSalesStackable = settings.auctionSalesStackable,
		auctionSalesByRecipe = FikaPlannerDB.auctionSalesByRecipe }
end

-- partKey: a key of Planner.exportParts, "grind" (Fika Grinder's log alone), else the whole export.
function Planner.ShowExport(partKey)
	if partKey == "grind" and Fika.GrindingLog then return Planner.ShowCopyText({ grinding = Fika.GrindingLog() }) end
	Planner.CollectState()
	local exportData, part = {}, nil
	for _, candidate in ipairs(Planner.exportParts) do
		if candidate.key == partKey then part = candidate end
	end
	if not part then
		-- Window settings, the People list (other players' names and notes) and friends' AH prices stay out. The game's
		-- reagents go in as gameReagentChanges only.
		for key, value in pairs(FikaPlannerDB) do
			if key ~= "settings" and key ~= "people" and key ~= "sharedPrices" and key ~= "planPrices" and key ~= "gearScans" and key ~= "gearItems" and key ~= "gameReagents"
				and key ~= "tooltipRecipes" and key ~= "gameCraftCounts" and key ~= "rollLog" then exportData[key] = value end
		end
	else
		for _, key in ipairs(exportHeaderKeys) do exportData[key] = FikaPlannerDB[key] end
		for _, key in ipairs(part.keys) do exportData[key] = FikaPlannerDB[key] end
		local record = Planner.CharacterRecord()
		for _, key in ipairs(part.recordKeys or {}) do exportData[key] = record[key] end
		if part.gearOnly then exportData.bagGear, exportData.bankGear = gearOnly(FikaPlannerDB.bags), gearOnly(FikaPlannerDB.bank) end
	end
	if not part and Fika.GrindingLog then exportData.grinding = Fika.GrindingLog() end
	if not part or part.key == "prof" then
		exportData.skillUpInputs = collectSkillUpInputs()
		exportData.gameReagentChanges = Planner.GameReagentChanges()
	end
	Planner.ShowCopyText(exportData)
end

Fika.ShowExport = Planner.ShowExport

-- This character's saved record (level, gear, bank, known recipes), created on first use.
function Planner.CharacterRecord()
	local guid = UnitGUID("player")
	FikaPlannerDB.characters[guid] = FikaPlannerDB.characters[guid] or {}
	return FikaPlannerDB.characters[guid]
end

-- The recipe list can only be read while the profession window is open, so the learned recipes are saved
-- then, like the bank. Opening each profession once fills it. True when a recipe's reagents changed.
function Planner.CollectRecipes()
	if InCombatLockdown() or C_TradeSkillUI.IsTradeSkillLinked() or C_TradeSkillUI.IsNPCCrafting() then return end
	-- GetAllRecipeIDs ignores the window's filters; this client's own UI only uses the filtered list.
	local getRecipeIDs = C_TradeSkillUI.GetAllRecipeIDs or C_TradeSkillUI.GetFilteredRecipeIDs
	local record = Planner.CharacterRecord()
	record.knownRecipes = record.knownRecipes or {}
	-- The items the learned recipes make, so the Gear tab knows a Favor pattern is learned. Optional on this client.
	record.knownCraftItems = record.knownCraftItems or {}
	-- What each made item takes, for craft or buy on the Consumables tab: item id to { made, reagents }.
	record.craftRecipes = record.craftRecipes or {}
	local recipeIDs = getRecipeIDs() or {}
	for _, recipeID in ipairs(recipeIDs) do
		local recipeInfo = C_TradeSkillUI.GetRecipeInfo(recipeID)
		if recipeInfo and recipeInfo.learned then
			record.knownRecipes[recipeID] = true
			local isRead, output = pcall(C_TradeSkillUI.GetRecipeOutputItemData or error, recipeID)
			if isRead and type(output) == "table" and output.itemID then
				record.knownCraftItems[output.itemID] = true
				local isSchematicRead, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic or error, recipeID, false)
				if isSchematicRead and type(schematic) == "table" then
					-- A reagent costs the cheaper of a vendor and the AH (Planner.ReagentPrice).
					local reagents = {}
					for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
						local reagent = slot.required and slot.reagents and slot.reagents[1]
						if reagent and reagent.itemID then
							reagents[#reagents + 1] = { itemID = reagent.itemID, count = slot.quantityRequired, vendor = true, isAuctionCheaper = true }
						end
					end
					record.craftRecipes[output.itemID] = { made = math.max(1, schematic.quantityMin or 1), reagents = reagents }
				end
			end
		end
	end
	Planner.ResetCharacterCrafts()
	local skillLine, routeKey = Planner.OpenProfessionSkillLine(), nil
	for key, route in pairs(Planner.routes) do
		if skillLine and route.skillLine == skillLine then routeKey = key end
	end
	return Planner.ReadGameReagents(recipeIDs, routeKey)
end

-- Gear in the bags, for sorting and for mailing one level band at a time to an alt. A profession bag (bag family
-- not 0) holds only its own kind of item.
local function bagSlotList()
	local bagSlots = {}
	for bag = 0, NUM_BAG_SLOTS do
		local _, bagFamily = C_Container.GetContainerNumFreeSlots(bag)
		if (bagFamily or 0) == 0 then
			for slot = 1, C_Container.GetContainerNumSlots(bag) do
				bagSlots[#bagSlots + 1] = { bag = bag, slot = slot }
			end
		end
	end
	return bagSlots
end

-- Armor and weapons you can wear. This client gives potions, food and other non-gear the slot
-- "INVTYPE_NON_EQUIP_IGNORE", not "", so the slot alone is not enough.
local gearClassIDs = { [2] = true, [4] = true } -- Enum.ItemClass.Weapon, Enum.ItemClass.Armor
function Planner.IsGearItem(itemID)
	local _, _, _, equipLoc, _, classID = C_Item.GetItemInfoInstant(itemID)
	return gearClassIDs[classID] == true and equipLoc ~= nil and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
end

-- The required level, slot and item id of a gear piece in a bag slot; nil for anything else, and for gray (poor)
-- gear, which is vendor junk.
local function gearRequiredLevel(bag, slot)
	local info = C_Container.GetContainerItemInfo(bag, slot)
	if not (info and Planner.IsGearItem(info.itemID)) or info.quality == 0 then return nil end
	local _, _, _, equipLoc = C_Item.GetItemInfoInstant(info.itemID)
	local _, _, _, _, requiredLevel = getItemInfo(info.hyperlink)
	return requiredLevel or 0, equipLoc, info.itemID
end

local function isSlotLocked(bagSlot)
	local info = C_Container.GetContainerItemInfo(bagSlot.bag, bagSlot.slot)
	return info and info.isLocked
end

-- Sorts gear to the front of the normal bags, by required level, then slot; the rest keeps its order. Swaps one
-- pair at a time and waits for the item locks to clear between swaps.
local isSorting = false
function Planner.IsSortingBags()
	return isSorting
end

function Planner.SortBags()
	if InCombatLockdown() then
		Planner.Print("cannot sort bags in combat.")
		return
	end
	-- A second click while a sort runs would swap the same items back.
	if isSorting then return end
	-- A locked item (in a mail or at AH) stays where it is: the sort would wait for it forever.
	local bagSlots = {}
	for _, bagSlot in ipairs(bagSlotList()) do
		if not isSlotLocked(bagSlot) then bagSlots[#bagSlots + 1] = bagSlot end
	end
	local sortKeys = {}
	for index, bagSlot in ipairs(bagSlots) do
		local requiredLevel, equipLoc, itemID = gearRequiredLevel(bagSlot.bag, bagSlot.slot)
		sortKeys[index] = {
			group = requiredLevel and 1 or 2,
			requiredLevel = requiredLevel or 0, equipLoc = equipLoc or "", itemID = itemID or 0, index = index,
		}
	end
	local wantedOrder = {}
	for index = 1, #bagSlots do wantedOrder[index] = index end
	table.sort(wantedOrder, function(left, right)
		local a, b = sortKeys[left], sortKeys[right]
		if a.group ~= b.group then return a.group < b.group end
		if a.group == 1 then
			if a.requiredLevel ~= b.requiredLevel then return a.requiredLevel < b.requiredLevel end
			if a.equipLoc ~= b.equipLoc then return a.equipLoc < b.equipLoc end
			if a.itemID ~= b.itemID then return a.itemID < b.itemID end
		end
		return a.index < b.index
	end)
	-- currentOrder[position] = which original item sits there now.
	local currentOrder = {}
	for index = 1, #bagSlots do currentOrder[index] = index end
	local position, lockWaits = 1, 0
	isSorting = true
	Planner.RequestRefresh("bags")
	local function step()
		if InCombatLockdown() then
			isSorting = false
			Planner.Print("sort stopped by combat. Type /fe sort again later.")
			Planner.RequestRefresh("bags")
			return
		end
		while position <= #bagSlots and currentOrder[position] == wantedOrder[position] do
			position = position + 1
		end
		if position > #bagSlots then
			isSorting = false
			Planner.Print("bags sorted by level.")
			Planner.RequestRefresh("bags")
			return
		end
		local source
		for index = position + 1, #bagSlots do
			if currentOrder[index] == wantedOrder[position] then source = index break end
		end
		ClearCursor()
		if isSlotLocked(bagSlots[position]) or isSlotLocked(bagSlots[source]) then
			-- A swap's lock clears in a moment; one that stays (the player moved an item to a mail) ends the sort.
			lockWaits = lockWaits + 1
			if lockWaits > 50 then
				isSorting = false
				Planner.Print("sort stopped: an item stays locked. Type /fe sort again later.")
				Planner.RequestRefresh("bags")
				return
			end
			C_Timer.After(0.1, step)
			return
		end
		lockWaits = 0
		C_Container.PickupContainerItem(bagSlots[source].bag, bagSlots[source].slot)
		C_Container.PickupContainerItem(bagSlots[position].bag, bagSlots[position].slot)
		currentOrder[position], currentOrder[source] = currentOrder[source], currentOrder[position]
		position = position + 1
		C_Timer.After(0.1, step)
	end
	step()
end

-- The gear to mail next: the lowest-level unbound gear in the bags, up to one mail of items, whatever its levels.
-- Returns the lowest and highest required level and the gear (bag, slot, itemID), or nil when there is none.
function Planner.NextMailBand()
	local pieces = {}
	for _, bagSlot in ipairs(bagSlotList()) do
		local requiredLevel, _, itemID = gearRequiredLevel(bagSlot.bag, bagSlot.slot)
		local info = C_Container.GetContainerItemInfo(bagSlot.bag, bagSlot.slot)
		-- Soulbound gear cannot be mailed.
		if requiredLevel and not info.isBound and not info.isLocked then
			pieces[#pieces + 1] = { bag = bagSlot.bag, slot = bagSlot.slot, itemID = itemID, requiredLevel = requiredLevel }
		end
	end
	if #pieces == 0 then return nil, nil, {} end
	table.sort(pieces, function(left, right)
		if left.requiredLevel ~= right.requiredLevel then return left.requiredLevel < right.requiredLevel end
		if left.bag ~= right.bag then return left.bag < right.bag end
		return left.slot < right.slot
	end)
	local mailGear = {}
	for index = 1, math.min(#pieces, ATTACHMENTS_MAX_SEND) do mailGear[index] = pieces[index] end
	return mailGear[1].requiredLevel, mailGear[#mailGear].requiredLevel, mailGear
end

-- With the mailbox open: attaches the next band of gear (up to 12 items) and sets the subject.
local isAttaching = false
function Planner.IsAttachingMail() return isAttaching end
function Planner.AttachNextBand(recipientName)
	if Planner.IsThisCharacter(recipientName ~= "" and recipientName or FikaPlannerDB.mailRecipient or "") then
		Planner.Print("that is this character. Type another name: /fe mail <name>.")
		return
	end
	if not (SendMailFrame and MailFrame:IsShown()) then
		Planner.Print("open a mailbox first.")
		return
	end
	if isAttaching or Planner.CooldownRunLabel() or InCombatLockdown() then return end
	if not SendMailFrame:IsShown() then MailFrameTab_OnClick(nil, 2) end
	local bandStart, bandEnd, bandGear = Planner.NextMailBand()
	if not bandStart then
		Planner.Print("no gear left to mail.")
		return
	end
	-- Remember the last recipient so "/fe mail" alone works after the first "/fe mail Kara Dunn".
	if recipientName ~= "" then FikaPlannerDB.mailRecipient = recipientName end
	SendMailNameEditBox:SetText(FikaPlannerDB.mailRecipient or "")
	local levelText = bandStart == bandEnd and tostring(bandStart) or (bandStart .. "-" .. bandEnd)
	SendMailSubjectEditBox:SetText("Level " .. levelText)
	-- One item at a time: wait until it shows in the mail before the next pickup. Faster pickups lose items and leave
	-- one on the cursor.
	isAttaching = true
	local attachIndex, attachedCount, pendingSlot, waitTicks = 0, 0, nil, 0
	local function freeAttachmentSlot()
		for index = 1, ATTACHMENTS_MAX_SEND do
			if not GetSendMailItem(index) then return index end
		end
	end
	local function attachNext()
		if InCombatLockdown() or not (MailFrame:IsShown() and SendMailFrame:IsShown()) then
			ClearCursor()
			isAttaching = false
			return
		end
		if pendingSlot then
			if GetSendMailItem(pendingSlot) then
				attachedCount, pendingSlot = attachedCount + 1, nil
			elseif waitTicks < 20 then
				waitTicks = waitTicks + 1
				C_Timer.After(0.1, attachNext)
				return
			else
				ClearCursor()
				pendingSlot = nil
			end
		end
		attachIndex = attachIndex + 1
		local gear = bandGear[attachIndex]
		if not gear then
			isAttaching = false
			Planner.Print("attached " .. attachedCount .. " of " .. #bandGear .. " items for level " .. levelText .. ". Click Send, then /fe mail again.")
			return
		end
		ClearCursor()
		local info = C_Container.GetContainerItemInfo(gear.bag, gear.slot)
		local mailSlot = freeAttachmentSlot()
		if not info or info.itemID ~= gear.itemID or info.isLocked or not mailSlot then
			C_Timer.After(0, attachNext)
			return
		end
		C_Container.PickupContainerItem(gear.bag, gear.slot)
		ClickSendMailItemButton(mailSlot)
		pendingSlot, waitTicks = mailSlot, 0
		C_Timer.After(0.1, attachNext)
	end
	attachNext()
end
