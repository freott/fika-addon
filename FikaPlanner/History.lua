-- Craft history: every craft saves its skill, date and cost, and counts how it left. Buys, training and patterns count
-- too. Account wide in FikaPlannerDB.craftHistory; entries are short strings, so a full profession is about 40 KB.
-- crafts: "at:who:spellID:itemID:skill:points:cost" (who: index in characters).
-- outs: "at:kind:itemID:count:copper", kind a (AH sale), v (vendor sale), u (used as a reagent), e (equipped),
--   g (gone: consumed or given away), x (deposit of an expired auction), c (deposit of a cancelled one).
-- learned: "at:who:kind:routeKey:spellID:rankIndex:itemID:copper:source", kind r (a rank), t (a trainer recipe),
--   p (a pattern); source a (AH), v (vendor), t (trainer), f (free: a gift or a drop).
-- bought: item id to { count, copper each, source }, oldest first. posted: item id to { count, deposit each }.
-- catches (Fishing): "at:who:itemID:skill:zone", one per item looted from a cast, zone an index in zones. They leave
--   like crafts (outs), and a tool bought for a gathering route (a lure) is learned kind b. An opened catch (a chest, a
--   bloated fish) ends in ":o" and leaves as out kind o; what came out of it ends in ":c" with the opened one's at, skill
--   and zone.
-- plans: "at:who:spellID:from:to:crafts:costEach:auctionNet:restValue:auctionCrafts:once", what the path planned for a
--   step when it first showed as your current step, in copper: reagents a craft, the AH price after the cut (-1 when
--   it does not sell at AH), the rest's price (the vendor's, or a disenchant's worth), how many sell at AH, and the
--   pattern and tool it pays once.
-- sessions (Fishing): "start:last:who:casts:landed", one per run of catches with no gap of 1 hour, in any zone. last is
--   the last catch (the start until one comes); casts and landed are 0 for sessions from before they were counted.
--   ":1" at the end: ended with End session.
-- castSources (Fishing): "at:who" of a cast's catches to the object id its loot came from (Planner.CastSource).
local _, Planner = ...

local function history()
	return FikaPlannerDB.craftHistory
end

local function fields(text)
	local values = {}
	for part in text:gmatch("[^:]+") do values[#values + 1] = tonumber(part) or part end
	return values
end

-- Crafts made less the ones that left, per item. Read once per version; each change after that adjusts it.
local heldCache = {}

local function changed()
	local saved = history()
	if heldCache.version == saved.version then heldCache.version = saved.version + 1 end
	saved.version = saved.version + 1
	Planner.RequestRefresh("history")
end

local function whoIndex(guid)
	local characters = history().characters
	for index, known in ipairs(characters) do
		if known == guid then return index end
	end
	characters[#characters + 1] = guid
	return #characters
end

-- One profession's recipes by spell and by name, built when first needed: all of them would hold about 250 KB.
local recipeIndexes = {}
local function recipeIndex(routeKey)
	local index = recipeIndexes[routeKey]
	if not index then
		index = { bySpell = {}, byName = {} }
		for _, recipe in ipairs(Planner.recipes[routeKey] or {}) do
			index.bySpell[recipe.spellID], index.byName[recipe.name] = recipe, recipe
		end
		recipeIndexes[routeKey] = index
	end
	return index
end

local function routeKeyOf(skillLine)
	for routeKey, route in pairs(Planner.routes) do
		if route.skillLine == skillLine then return routeKey end
	end
end

-- A recipe of one of your professions.
local function ownRecipe(spellID)
	for _, profession in ipairs(Planner.ReadProfessions()) do
		local routeKey = routeKeyOf(profession.skillLine)
		local recipe = routeKey and recipeIndex(routeKey).bySpell[spellID]
		if recipe then return recipe, routeKey end
	end
end

-- Buys count only for reagents and patterns.
local buyableItems
local function isReagentOrPattern(itemID)
	if not buyableItems then
		buyableItems = {}
		for _, recipes in pairs(Planner.recipes) do
			for _, recipe in ipairs(recipes) do
				for _, reagent in ipairs(recipe.reagents) do buyableItems[reagent.itemID] = true end
				if recipe.patternItemID then buyableItems[recipe.patternItemID] = true end
			end
		end
	end
	return buyableItems[itemID]
end

-- The lures of gathering routes: item id to the route key.
local gatheringTools
local function gatheringToolRoute(itemID)
	if not gatheringTools then
		gatheringTools = {}
		for routeKey, route in pairs(Planner.routes) do
			for _, bonus in ipairs(route.bonuses or {}) do
				if bonus.vendorPrice then gatheringTools[bonus.itemID] = routeKey end
			end
		end
	end
	return gatheringTools[itemID]
end

-- A catch as a history row's recipe: the item's name (the route's name for it until the game has the item) and id.
local catchLooks = {}
function Planner.CatchLook(itemID)
	local look = catchLooks[itemID]
	if look and look.isNamed then return look end
	local name = C_Item.GetItemInfo(itemID)
	if not name then
		for _, route in pairs(Planner.routes) do
			for _, step in ipairs(route.isGathering and route.steps or {}) do
				for _, spot in ipairs(step.spots) do
					for _, catch in ipairs(spot.catches) do
						if catch.itemID == itemID then name = catch.name end
					end
				end
			end
		end
	end
	look = look or { itemID = itemID }
	look.name, look.isNamed = name or ("Item " .. itemID), C_Item.GetItemInfo(itemID) ~= nil
	catchLooks[itemID] = look
	return look
end

local function rankIndexAt(route, skill)
	for index, rank in ipairs(route.ranks) do
		if skill < rank.maxSkill then return index end
	end
	return #route.ranks
end

local function heldCounts()
	local saved = history()
	if heldCache.version == saved.version then return heldCache.counts end
	local counts = {}
	for _, text in ipairs(saved.crafts) do
		local itemID = tonumber(text:match("^%d+:%d+:%d+:(%d+)"))
		counts[itemID] = (counts[itemID] or 0) + 1
	end
	for _, text in ipairs(saved.catches or {}) do
		if not text:find(":m%d+$") then
			local itemID = tonumber(text:match("^%d+:%d+:(%d+)"))
			counts[itemID] = (counts[itemID] or 0) + 1
		end
	end
	for _, text in ipairs(saved.outs) do
		local kind, itemID, count = text:match("^%d+:(%a):(%d+):(%d+)")
		if kind ~= "x" and kind ~= "c" then
			itemID = tonumber(itemID)
			counts[itemID] = (counts[itemID] or 0) - tonumber(count)
		end
	end
	heldCache = { version = saved.version, counts = counts }
	return counts
end

local function heldCount(itemID)
	return math.max(0, heldCounts()[itemID] or 0)
end

local function adjustHeld(itemID, delta)
	if heldCache.version == history().version then heldCache.counts[itemID] = (heldCache.counts[itemID] or 0) + delta end
end

local function addOut(kind, itemID, count, copper)
	local text = table.concat({ time(), kind, itemID, count, math.floor(copper + 0.5) }, ":")
	table.insert(history().outs, text)
	if kind ~= "x" and kind ~= "c" then adjustHeld(itemID, -count) end
	return text
end

local function addLearned(kind, routeKey, spellID, rankIndex, itemID, copper, source)
	table.insert(history().learned, table.concat({ time(), whoIndex(UnitGUID("player")), kind, routeKey, spellID, rankIndex, itemID,
		math.floor(copper + 0.5), source }, ":"))
	changed()
end

-- A sale of a craft counted as gone wins: it takes back up to count from the item's newest gone entries.
local function reclaimGone(itemID, count)
	local outs, reclaimed = history().outs, 0
	for index = #outs, 1, -1 do
		if reclaimed >= count then break end
		local values = fields(outs[index])
		if values[2] == "g" and values[3] == itemID then
			local share = math.min(values[4], count - reclaimed)
			reclaimed = reclaimed + share
			adjustHeld(itemID, share)
			values[4] = values[4] - share
			if values[4] == 0 then table.remove(outs, index) else outs[index] = table.concat(values, ":") end
		end
	end
	return reclaimed
end

-- A sale goes to the oldest unsold craft of the item, of any own character (worked out when read). Returns the count
-- placed and the saved entry.
local function addSale(kind, itemID, count, copper)
	local unsold = heldCount(itemID)
	if unsold < count then unsold = unsold + reclaimGone(itemID, count - unsold) end
	local placed = math.min(count, unsold)
	if placed == 0 then return 0 end
	local text = addOut(kind, itemID, placed, copper * placed / count)
	changed()
	return placed, text
end

-- Takes count from the item's open posts, oldest first: the deposit they paid and the count found.
local function takePosted(itemID, count)
	local posted = history().posted
	local posts, deposit, taken = posted[itemID], 0, 0
	while posts and posts[1] and taken < count do
		local post = posts[1]
		local share = math.min(post[1], count - taken)
		deposit, taken, post[1] = deposit + share * post[2], taken + share, post[1] - share
		if post[1] == 0 then table.remove(posts, 1) end
	end
	if posts and not posts[1] then posted[itemID] = nil end
	return deposit, taken
end

-- The deposit a cancel of count loses: known only when every open post of the item paid the same deposit each (one
-- duration) and they hold that many. nil otherwise.
function Planner.CancelDepositLost(itemID, count)
	local posts, each, held = history().posted[itemID], nil, 0
	for _, post in ipairs(posts or {}) do
		if each and math.abs(post[2] - each) * count >= 0.5 then return nil end
		each, held = each or post[2], held + post[1]
	end
	if not each or held < count then return nil end
	local lost = math.floor(each * count + 0.5)
	return lost > 0 and lost or nil
end

-- Takes count from what any own character bought of the item, oldest first: the copper paid, the count found and
-- where it was bought.
local function takeBought(itemID, count)
	local bought = history().bought
	local entries, copper, found, source = bought[itemID], 0, 0, nil
	while entries and entries[1] and found < count do
		local entry = entries[1]
		local share = math.min(entry[1], count - found)
		copper, found, source = copper + share * entry[2], found + share, entry[3]
		entry[1] = entry[1] - share
		if entry[1] == 0 then table.remove(entries, 1) end
	end
	if entries and not entries[1] then bought[itemID] = nil end
	return copper, found, source
end

-- What any own character paid for up to count of the item it still holds, oldest first, without taking it: the
-- copper and the count found.
function Planner.BoughtPaid(itemID, count)
	local copper, found = 0, 0
	for _, entry in ipairs(history().bought[itemID] or {}) do
		if found >= count then break end
		local share = math.min(entry[1], count - found)
		copper, found = copper + share * entry[2], found + share
	end
	return copper, found
end

-- What the reagents of your last crafts of an item cost, for up to count of them: the copper and the count found. Read
-- once per version.
local madeCostCache = {}
function Planner.MadeCost(itemID, count)
	local saved = history()
	if madeCostCache.version ~= saved.version then madeCostCache = { version = saved.version } end
	local key = itemID .. ":" .. count
	local cached = madeCostCache[key]
	if not cached then
		local copper, found, pattern = 0, 0, "^%d+:%d+:%d+:" .. itemID .. ":[^:]*:[^:]*:(%d+)"
		for index = #saved.crafts, 1, -1 do
			if found >= count then break end
			local cost = saved.crafts[index]:match(pattern)
			if cost then copper, found = copper + tonumber(cost), found + 1 end
		end
		cached = { copper, found }
		madeCostCache[key] = cached
	end
	return cached[1], cached[2]
end

-- An own reagent costs the lowest of the AH and a vendor today.
local function ownPrice(reagent)
	return Planner.BuyPrice(reagent.itemID, reagent.vendor, reagent.vendorPrice) or 0
end

----------------------------------------------------------------------------------------------------
-- What happens in the game: buys, training, patterns, crafts, catches, posts and sales
----------------------------------------------------------------------------------------------------
local function professionSkill(skillLine)
	for _, profession in ipairs(Planner.ReadProfessions()) do
		if profession.skillLine == skillLine then return profession.rank end
	end
end

local function noteBuy(source, itemID, count, copper)
	if not (itemID and count > 0 and isReagentOrPattern(itemID)) then return end
	local bought = history().bought
	bought[itemID] = bought[itemID] or {}
	table.insert(bought[itemID], { count, copper / count, source })
	-- The path counts what you hold at what you paid.
	changed()
end

-- A vendor buy, by the planner's button or the game's vendor frame. quantity: items; nil buys one bundle.
local function onBuyMerchantItem(index, quantity)
	local itemID = GetMerchantItemID(index)
	local info = itemID and C_MerchantFrame.GetItemInfo(index)
	if not (info and info.price > 0 and not info.hasExtendedCost) then return end
	local stackCount = math.max(1, info.stackCount or 1)
	local count = quantity or stackCount
	local toolRouteKey = gatheringToolRoute(itemID)
	if toolRouteKey then
		local route = Planner.routes[toolRouteKey]
		addLearned("b", toolRouteKey, 0, rankIndexAt(route, professionSkill(route.skillLine) or 0), itemID, count / stackCount * info.price, "v")
		return
	end
	noteBuy("v", itemID, count, count / stackCount * info.price)
end

-- A trainer's recipe of one of your professions, or a rank: "Expert" with "Tailoring". "Tailor" finds "Tailoring" and
-- "Expert Tailor".
local function onBuyTrainerService(index)
	local name, _, _, _, subText = GetTrainerServiceInfo(index)
	local cost = GetTrainerServiceCost(index) or 0
	if not name or cost <= 0 then return end
	local text = name .. " " .. (subText or "")
	for _, profession in ipairs(Planner.ReadProfessions()) do
		local routeKey = routeKeyOf(profession.skillLine)
		local route = routeKey and Planner.routes[routeKey]
		local recipe = route and recipeIndex(routeKey).byName[name]
		if recipe then
			addLearned("t", routeKey, recipe.spellID, rankIndexAt(route, Planner.LearnSkill(recipe)), 0, cost, "t")
			return
		end
		if route and text:find(route.name:sub(1, #route.name - 3), 1, true) then
			for rankIndex, rank in ipairs(route.ranks) do
				if text:find(rank.name, 1, true) then
					addLearned("r", routeKey, 0, rankIndex, 0, cost, "t")
					return
				end
			end
		end
	end
end

-- A pattern learned: at what any own character paid for it, else (a gift or a drop) at its lowest price. Trainer
-- recipes count at the trainer.
local function onRecipeLearned(spellID)
	local recipe, routeKey = ownRecipe(spellID)
	if not (recipe and recipe.patternItemID and Planner.routes[routeKey]) then return end
	local paid, count, source = takeBought(recipe.patternItemID, 1)
	if count == 0 then paid, source = Planner.BuyPrice(recipe.patternItemID, recipe.learn == "vendor", recipe.cost) or 0, "f" end
	addLearned("p", routeKey, spellID, rankIndexAt(Planner.routes[routeKey], Planner.LearnSkill(recipe)), recipe.patternItemID, paid, source)
end

-- The skill after the last skill-up line, per skill line: the next craft can start before a skill-up shows. The last
-- craft gets the points of the skill-up lines until the next one.
local skillBySkillLine, lastCraft, lastCraftAt = {}, nil, nil

-- Each reagent: your own crafts of it first (used as a reagent), then what you bought at what you paid, the rest at
-- today's lowest price.
local function noteCraft(spellID)
	local routeKey = routeKeyOf(Planner.OpenProfessionSkillLine())
	local recipe = routeKey and recipeIndex(routeKey).bySpell[spellID]
	local route = recipe and Planner.routes[routeKey]
	-- Any recipe of the window: the craft notice waits for crafting to stop.
	if route then Planner.NoteCraftDone(spellID, recipe.name, route.skillLine, recipe.itemID) end
	if not (route and recipe.itemID) then return end
	local skill = skillBySkillLine[route.skillLine] or professionSkill(route.skillLine)
	if not skill then return end
	skillBySkillLine[route.skillLine] = skill
	local cost = 0
	for _, reagent in ipairs(recipe.reagents) do
		local price = ownPrice(reagent)
		local own = math.min(reagent.count, heldCount(reagent.itemID))
		-- An own craft used here counts as sold at AH that day, and this craft pays the same.
		local ownUnitPrice = own > 0 and Planner.ItemAuctionPrice(reagent.itemID) or price
		if own > 0 then addOut("u", reagent.itemID, own, own * ownUnitPrice) end
		local paid, bought = takeBought(reagent.itemID, reagent.count - own)
		cost = cost + own * ownUnitPrice + (reagent.count - own - bought) * price + paid
	end
	local crafts = history().crafts
	crafts[#crafts + 1] = table.concat({ time(), whoIndex(UnitGUID("player")), spellID, recipe.itemID, skill, 0, math.floor(cost + 0.5) }, ":")
	adjustHeld(recipe.itemID, 1)
	Planner.SellingNoteMade(recipe.itemID, cost)
	lastCraft, lastCraftAt = { index = #crafts, skillLine = route.skillLine }, GetTime()
	changed()
end

local function noteSkillUp()
	local craft = lastCraft
	local before = craft and skillBySkillLine[craft.skillLine]
	local skill = before and professionSkill(craft.skillLine)
	if not (skill and skill > before) then return end
	skillBySkillLine[craft.skillLine] = skill
	local crafts = history().crafts
	local values = fields(crafts[craft.index])
	values[6] = values[6] + skill - before
	crafts[craft.index] = table.concat(values, ":")
	changed()
end

-- Fishing: what a cast brought up. With auto loot the items can leave the loot window before LOOT_OPENED, so the
-- catches are your own loot lines (CHAT_MSG_LOOT) while a fishing loot window is open and 2 s after it closes. A loot
-- window is fishing when the game says so (IsFishingLoot) or it opens within 30 s of your Fishing channel; loot lines of
-- the 3 s before it count too. Each item is a catch at the skill and zone of that moment.
local fishingSkillLine = 356
local fishingUntil, lastFishingCastAt, recentLoot = 0, nil, {}
-- The time of the cast whose loot is saved: every item of one loot window gets it, so the cast counts once.
local catchAt
-- The object id the cast's loot came from (readCastSource), saved with its catches in castSources.
local castSourceID
-- A loot window's start: the bag counts of held catches and the catch count, to see a catch opened in it.
local openWatch, otherLoot = nil, {}

local function zoneIndex(zone)
	local saved = history()
	saved.zones = saved.zones or {}
	local zones = saved.zones
	for index, known in ipairs(zones) do
		if known == zone then return index end
	end
	zones[#zones + 1] = zone
	return #zones
end

-- The character's session that is still live (its last catch or start in the last hour, not ended, in the zone you are
-- in), else a new one from now. catchTime: a late loot line of an ended session's last catch still counts there.
-- Saved as "start:last:who:casts:landed:ended:zone"; a session saved before zones were takes the zone you are in.
local fishingSessionGap = 3600
local function liveSession(catchTime)
	local saved = history()
	saved.sessions = saved.sessions or {}
	local sessions, who, now = saved.sessions, whoIndex(UnitGUID("player")), time()
	local zone = zoneIndex(GetRealZoneText() or "")
	for index = #sessions, 1, -1 do
		local values = fields(sessions[index])
		if values[3] == who then
			local isLateLoot = catchTime ~= nil and catchTime <= values[2]
			local isOpen = values[6] ~= 1 or isLateLoot
			local isSameZone = values[7] == nil or values[7] == zone or isLateLoot
			if isOpen and isSameZone and now - values[2] < fishingSessionGap then
				values[6], values[7] = values[6] or 0, values[7] or zone
				return values, index
			end
			break
		end
	end
	local startAt = catchTime or now
	sessions[#sessions + 1] = table.concat({ startAt, startAt, who, 0, 0, 0, zone }, ":")
	return fields(sessions[#sessions]), #sessions
end
local function addToSession(isCast, isLanded, catchTime)
	local values, index = liveSession(catchTime)
	if isCast then values[4] = values[4] + 1 end
	if isLanded then values[5] = values[5] + 1 end
	if catchTime then values[2] = math.max(values[2], catchTime) end
	history().sessions[index] = table.concat(values, ":")
end

-- The sessions of catches saved before sessions were: per character, a new one after a gap of 1 hour.
function Planner.SessionsFromCatches(saved)
	local sessions, lastByWho = {}, {}
	for _, text in ipairs(saved.catches or {}) do
		local at, who, mark = text:match("^(%d+):(%d+):%d+:%d+:%d+:?(%a?)")
		at, who = tonumber(at), tonumber(who)
		if at and mark ~= "c" and mark ~= "m" then
			local index = lastByWho[who]
			local values = index and fields(sessions[index])
			if values and at - values[2] < fishingSessionGap then
				values[2] = math.max(values[2], at)
				sessions[index] = table.concat(values, ":")
			else
				sessions[#sessions + 1] = table.concat({ at, at, who, 0, 0 }, ":")
				lastByWho[who] = #sessions
			end
		end
	end
	return sessions
end

local function saveCatch(itemID, count)
	local skill = professionSkill(fishingSkillLine)
	if not skill then return end
	local saved = history()
	saved.catches = saved.catches or {}
	local catches = saved.catches
	catchAt = catchAt or time()
	local text = table.concat({ catchAt, whoIndex(UnitGUID("player")), itemID, skill, zoneIndex(GetRealZoneText() or "") }, ":")
	for _ = 1, count do catches[#catches + 1] = text end
	if castSourceID then
		saved.castSources = saved.castSources or {}
		saved.castSources[catchAt .. ":" .. whoIndex(UnitGUID("player"))] = castSourceID
	end
	addToSession(false, false, catchAt)
	adjustHeld(itemID, count)
	Planner.SellingNoteMade(itemID, nil)
	-- The catch is in the bags a moment after its loot line: no gone check before it lands.
	lastCraftAt = GetTime()
	changed()
end

-- A held catch that leaves the bags while a loot window is open was opened (a chest, a bloated fish): the oldest
-- unopened catch of it is marked opened, and the loot of that window becomes its contents (also lines first saved as
-- catches, when the window counted as fishing by your channel).
local function watchOpen()
	if openWatch then return end
	local saved = history()
	local counts = {}
	for itemID, held in pairs(heldCounts()) do
		if held > 0 then counts[itemID] = C_Item.GetItemCount(itemID) end
	end
	openWatch = { at = GetTime(), counts = counts, catchCount = #(saved.catches or {}), money = GetMoney() }
end

-- With auto loot the loot lines and coins come up to a few seconds after the window closes: checked 2 s after it,
-- and again 3 s later while the opened catch is still in the bags.
local function checkOpened(watch, isLastTry)
	local saved = history()
	local catches = saved.catches or {}
	local who = whoIndex(UnitGUID("player"))
	local openedID
	for itemID, count in pairs(watch.counts) do
		if C_Item.GetItemCount(itemID) < count then openedID = itemID end
	end
	if not openedID then
		if not isLastTry then C_Timer.After(3, function() checkOpened(watch, true) end) end
		return
	end
	local prefix = "^%d+:" .. who .. ":" .. openedID .. ":%d+:%d+$"
	local openedIndex
	for index = 1, math.min(watch.catchCount, #catches) do
		if catches[index]:find(prefix) then
			openedIndex = index
			break
		end
	end
	if not openedIndex then return end
	local values = fields(catches[openedIndex])
	catches[openedIndex] = catches[openedIndex] .. ":o"
	-- The bag check may have counted it gone first.
	reclaimGone(openedID, 1)
	addOut("o", openedID, 1, 0)
	local contents = {}
	for index = #catches, watch.catchCount + 1, -1 do
		local itemID = tonumber(catches[index]:match("^%d+:%d+:(%d+)"))
		table.insert(contents, 1, itemID)
		table.remove(catches, index)
	end
	for _, line in ipairs(otherLoot) do
		if not line.isSaved and line.at >= watch.at - 3 then
			line.isSaved = true
			for _ = 1, line.count do contents[#contents + 1] = line.itemID end
			adjustHeld(line.itemID, line.count)
		end
	end
	for _, itemID in ipairs(contents) do
		catches[#catches + 1] = table.concat({ values[1], who, itemID, values[4], values[5], "c" .. openedID }, ":")
	end
	-- Coins in it: "at:who:copper:skill:zone:m<opened item>".
	local copper = GetMoney() - watch.money
	if copper > 0 then catches[#catches + 1] = table.concat({ values[1], who, copper, values[4], values[5], "m" .. openedID }, ":") end
	lastCraftAt = GetTime()
	changed()
end

-- Where a cast's loot came from: the loot source's object id, a school or floating wreckage, else the bobber in open
-- water. Read while the window has slots (with auto loot LOOT_READY comes before they go); saved with the cast's catches.
local function readCastSource()
	-- Only a window the game calls fishing: a chest or herb looted within 30 s of a cast is no open water.
	if castSourceID or not GetLootSourceInfo or not (IsFishingLoot and IsFishingLoot()) then return end
	for slot = 1, GetNumLootItems() do
		local objectID = tonumber((GetLootSourceInfo(slot) or ""):match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
		if objectID then
			castSourceID = objectID
			return
		end
	end
end

-- The fishing pools on Wowhead Forever (searches "school", "wreckage" and "debris").
local schoolObjectIDs = { [180582] = true, [180656] = true, [180657] = true, [180658] = true, [180663] = true, [180664] = true,
	[180682] = true, [180683] = true, [180684] = true, [180750] = true, [180752] = true, [180900] = true, [180902] = true,
	[180184] = true, [180248] = true, [572928] = true, [180655] = true, [180662] = true, [180685] = true, [180751] = true,
	[180901] = true }

-- A cast's source: "school", "open" (open water), or nil when it was not read (casts from before it was saved).
function Planner.CastSource(at, who)
	local objectID = (history().castSources or {})[at .. ":" .. who]
	if not objectID then return nil end
	return schoolObjectIDs[objectID] and "school" or "open"
end

-- Open water catches of every own character, per zone: { [zone] = { casts, counts = { [itemID] = items } } }, from
-- casts whose source is open water (Planner.CastSource). Kept per history version.
local openWaterCache = {}
function Planner.OpenWaterCatches()
	local saved = history()
	if openWaterCache.version == saved.version then return openWaterCache.result end
	local result, seenCasts = {}, {}
	for _, text in ipairs(saved.catches or {}) do
		local at, who, itemID, zone, mark = text:match("^(%d+):(%d+):(%d+):%d+:(%d+):?(%a?)%d*$")
		if at and mark ~= "c" and mark ~= "m" and Planner.CastSource(at, who) == "open" then
			local zoneName = (saved.zones or {})[tonumber(zone)] or ""
			local entry = result[zoneName] or { casts = 0, counts = {} }
			result[zoneName] = entry
			local castKey = at .. ":" .. who
			if not seenCasts[castKey] then seenCasts[castKey], entry.casts = true, entry.casts + 1 end
			entry.counts[tonumber(itemID)] = (entry.counts[tonumber(itemID)] or 0) + 1
		end
	end
	openWaterCache = { version = saved.version, result = result }
	return result
end

-- Casts and the casts that brought up loot, per character and zone (Planner.CatchChances): { [who] = { [zone] = { casts, landed } } }.
local castLanded = true
local function castCounts()
	local saved = history()
	saved.casts = saved.casts or {}
	local who = whoIndex(UnitGUID("player"))
	saved.casts[who] = saved.casts[who] or {}
	local zone = zoneIndex(GetRealZoneText() or "")
	saved.casts[who][zone] = saved.casts[who][zone] or { 0, 0 }
	return saved.casts[who][zone]
end

-- The End session button: your next cast starts a new one. A cast still out no longer counts as landed.
function Planner.EndFishingSession()
	local values, index = liveSession()
	values[6] = 1
	history().sessions[index] = table.concat(values, ":")
	castLanded = true
	changed()
end

local function onLootWindow()
	watchOpen()
	local isFishing = (IsFishingLoot and IsFishingLoot()) or (lastFishingCastAt ~= nil and GetTime() - lastFishingCastAt < 30)
	if not isFishing then return end
	if not castLanded then
		castLanded = true
		local counts = castCounts()
		counts[2] = counts[2] + 1
		addToSession(false, true)
	end
	-- LOOT_READY and LOOT_OPENED of one window come together; a window later than that is a new cast.
	if not catchAt or time() - catchAt > 2 then catchAt, castSourceID = time(), nil end
	readCastSource()
	fishingUntil = GetTime() + 30
	for _, line in ipairs(recentLoot) do
		if GetTime() - line.at <= 3 then
			saveCatch(line.itemID, line.count)
			line.isSaved = true
		end
	end
	recentLoot = {}
end

local function onLootLine(text, guid)
	if guid and guid ~= UnitGUID("player") then return end
	local itemID = tonumber((text or ""):match("|Hitem:(%d+)"))
	if not itemID then return end
	local count = tonumber(text:match("|rx(%d+)")) or 1
	if GetTime() < fishingUntil then
		saveCatch(itemID, count)
		return
	end
	-- Kept a moment: the loot line can come before the loot window's event.
	local kept = {}
	for _, line in ipairs(recentLoot) do
		if GetTime() - line.at <= 3 then kept[#kept + 1] = line end
	end
	local line = { at = GetTime(), itemID = itemID, count = count }
	kept[#kept + 1] = line
	recentLoot = kept
	-- The last 30 s of other loot lines, for what came out of an opened catch.
	local recent = {}
	for _, logged in ipairs(otherLoot) do
		if GetTime() - logged.at <= 30 then recent[#recent + 1] = logged end
	end
	recent[#recent + 1] = line
	otherLoot = recent
end

-- Your Fishing channel, by the spell's name: the profession's own name in this client.
local function onChannelStart(spellID)
	local spellName = spellID and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
	if not spellName then return end
	for _, profession in ipairs(Planner.ReadProfessions()) do
		if profession.skillLine == fishingSkillLine and profession.name == spellName then
			lastFishingCastAt = GetTime()
			castLanded = false
			-- A new cast: its loot gets its own time and source, never the last cast's.
			catchAt, castSourceID = nil, nil
			local counts = castCounts()
			counts[1] = counts[1] + 1
			addToSession(true, false)
			changed()
			Planner.NoteFishingChannel(true)
			Planner.NoteFishingCast()
		end
	end
end

-- A post of a craft you hold or an item in Selling: its deposit, lost only when the auction comes back (expired or
-- cancelled). A sale returns it.
local function notePost(itemLocation, duration, quantity, isCommodity, unitPrice)
	local isRead, itemID = pcall(C_Item.GetItemID, itemLocation)
	if not (isRead and itemID and quantity and quantity > 0) then return end
	Planner.SellingNotePost(itemID, unitPrice)
	if heldCount(itemID) == 0 and not Planner.SellingIsTracked(itemID) then return end
	local deposit
	if isCommodity then
		deposit = C_AuctionHouse.CalculateCommodityDeposit(itemID, duration, quantity)
	else
		deposit = C_AuctionHouse.CalculateItemDeposit(itemLocation, duration, quantity)
	end
	if not deposit or deposit <= 0 then return end
	local posted = history().posted
	posted[itemID] = posted[itemID] or {}
	table.insert(posted[itemID], { quantity, deposit / quantity })
end

-- Mail: an AH sale's gold (the invoice names the item, the bid and the AH's cut; the sale frees its post and its
-- deposit is not lost), or an expired or cancelled auction back with its item (its deposit is lost: the craft's
-- history and Selling count it). A mail counts once.
local takenMail = {}
local function onTakeMail(index)
	local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(index)
	-- Two auctions of one post can expire in the same second: their mails differ only by place. A taken mail
	-- leaves the inbox, so the next one at its index comes with a smaller count.
	local mailKey = table.concat({ tostring(sender), tostring(subject), tostring(money), tostring(daysLeft), index, GetInboxNumItems() }, "|")
	if takenMail[mailKey] then return end
	-- AH mail is kept 30 days: when it was sent, for the auction results.
	local sentAt = time() - (30 - (daysLeft or 30)) * 86400
	local invoiceType, itemName, _, bid, _, _, consignment, _, _, _, count = GetInboxInvoiceInfo(index)
	if invoiceType == "seller" and itemName and bid then
		takenMail[mailKey] = true
		local earned = bid - (consignment or 0)
		count = count and count > 0 and count or 1
		for itemID in pairs(heldCounts()) do
			if C_Item.GetItemInfo(itemID) == itemName then
				takePosted(itemID, count or 1)
				addSale("a", itemID, count or 1, earned)
				Planner.NoteAuctionMail(itemID, "sold", sentAt, earned, count or 1)
				return
			end
		end
		-- An item in Selling that is not a craft: only its post is freed.
		-- A random suffix ("of Agility") is in the invoice's name, not in the item's.
		local baseName = itemName:match("^(.+) of .+$")
		for itemID in pairs(history().posted) do
			local postedName = C_Item.GetItemInfo(itemID)
			if postedName == itemName or (postedName and postedName == baseName) then
				takePosted(itemID, count or 1)
				Planner.NoteAuctionMail(itemID, "sold", sentAt, earned, count or 1)
				return
			end
		end
		Planner.NoteAuctionMail(C_Item.GetItemInfoInstant(itemName) or C_Item.GetItemInfoInstant(itemName:match("^(.-) of .+$") or ""), "sold", sentAt,
			earned, count)
		return
	end
	local lowerSubject = (subject or ""):lower()
	local kind = lowerSubject:find("expired", 1, true) and "x" or lowerSubject:find("cancel", 1, true) and "c" or nil
	if not kind then return end
	takenMail[mailKey] = true
	-- A player's mail can say "expired" too: only AH's counts as an expired auction.
	local isAuctionExpired = kind == "x" and tostring(sender):lower():find("auction", 1, true) ~= nil
	for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
		local _, itemID, _, itemCount = GetInboxItem(index, slot)
		if isAuctionExpired and itemID then
			Planner.NoteAuctionMail(itemID, "expired", sentAt)
			isAuctionExpired = false
		end
		local deposit, taken = 0, 0
		if itemID then deposit, taken = takePosted(itemID, itemCount or 1) end
		if taken > 0 then
			if heldCounts()[itemID] then
				addOut(kind, itemID, taken, deposit)
				changed()
			end
			Planner.SellingNoteDeposit(itemID, deposit)
		end
	end
end

-- Vendor sales: the vendor's buyback list, newest last. What is new since the last look is sold; what is gone while the
-- list is not full was bought back.
local function buybackList()
	local list = {}
	for index = 1, GetNumBuybackItems() do
		local link = GetBuybackItemLink(index)
		local _, _, price, quantity = GetBuybackItemInfo(index)
		if link then list[#list + 1] = { key = link .. "|" .. (quantity or 1) .. "|" .. (price or 0), link = link, count = quantity or 1, copper = price or 0 } end
	end
	return list
end
local buyback, buybackSales
local function hasHeld()
	for _, count in pairs(heldCounts()) do
		if count > 0 then return true end
	end
	return false
end
local function readBuyback()
	if not buyback then return end
	local list, counts = buybackList(), {}
	for _, entry in ipairs(buyback) do counts[entry.key] = (counts[entry.key] or 0) + 1 end
	for _, entry in ipairs(list) do
		if (counts[entry.key] or 0) > 0 then
			counts[entry.key] = counts[entry.key] - 1
		else
			local itemID = C_Item.GetItemInfoInstant(entry.link)
			local placed, text = 0, nil
			if itemID then placed, text = addSale("v", itemID, entry.count, entry.copper) end
			if placed > 0 then buybackSales[entry.key] = text end
		end
	end
	-- Left in counts: gone from the list. With fewer than 12 it was bought back.
	if #list < 12 then
		local outs = history().outs
		for key, left in pairs(counts) do
			local text = left > 0 and buybackSales[key]
			if text then
				for index = #outs, 1, -1 do
					if outs[index] == text then
						table.remove(outs, index)
						local itemID, count = text:match("^%d+:%a:(%d+):(%d+)")
						adjustHeld(tonumber(itemID), tonumber(count))
						break
					end
				end
				buybackSales[key] = nil
				changed()
			end
		end
	end
	buyback = list
end

-- Crafts no longer on any own character (bags, bank, mail, mailed to one, posted at AH) left another way: the equipped
-- ones at their vendor price, the rest consumed or given away at 0. Not in the 5 s after a craft: it counts before
-- its item is in the bags.
local reconciledBags, reconciledVersion
local function reconcile()
	local saved = history()
	if InCombatLockdown() or (lastCraftAt and GetTime() - lastCraftAt < 5) then return end
	if reconciledBags == Planner.bagsVersion and reconciledVersion == saved.version then return end
	reconciledBags, reconciledVersion = Planner.bagsVersion, saved.version
	local held, wanted = heldCounts(), {}
	for itemID, count in pairs(held) do
		if count > 0 then wanted[itemID] = true end
	end
	if not next(wanted) then return end
	local present, equipped = {}, {}
	local function add(counts, target)
		for itemID, count in pairs(counts or {}) do
			if wanted[itemID] then target[itemID] = (target[itemID] or 0) + count end
		end
	end
	local ownGUID = UnitGUID("player")
	add(Planner.CountBagItems(), present)
	for slot = 1, 19 do
		local itemID = GetInventoryItemID("player", slot)
		if itemID and wanted[itemID] then equipped[itemID] = (equipped[itemID] or 0) + 1 end
	end
	for guid, record in pairs(FikaPlannerDB.characters) do
		if guid ~= ownGUID then
			add(Planner.ItemCounts(record.bags), present)
			for _, worn in ipairs(record.equipment or {}) do
				if wanted[worn.id] then equipped[worn.id] = (equipped[worn.id] or 0) + 1 end
			end
		end
		add(Planner.ItemCounts(record.bank), present)
		add(Planner.ItemCounts(record.mail), present)
		add(Planner.SentMailCounts(guid), present)
	end
	local isChanged = false
	for itemID in pairs(wanted) do
		local posted = 0
		for _, post in ipairs(saved.posted[itemID] or {}) do posted = posted + post[1] end
		local missing = held[itemID] - (present[itemID] or 0) - posted
		if missing > 0 then
			local worn = math.min(missing, equipped[itemID] or 0)
			if worn > 0 then addOut("e", itemID, worn, worn * (select(11, C_Item.GetItemInfo(itemID)) or 0)) end
			if missing > worn then addOut("g", itemID, missing - worn, 0) end
			isChanged = true
		end
	end
	if isChanged then changed() end
end

-- Crafts of the item no own character sold, used or gave away yet: each takes an AH slot from its recipe's AH count.
function Planner.HeldCrafts(itemID)
	reconcile()
	return heldCount(itemID)
end

-- What the path plans for your current step, saved once when it first shows (Professions tab): the done row compares
-- it with what the crafts cost and made. plan: { spellID, from, to, crafts, costEach, auctionNet, restValue,
-- auctionCrafts, once }.
function Planner.NoteStepPlan(plan)
	local saved = history()
	saved.plans = saved.plans or {}
	local who = whoIndex(UnitGUID("player"))
	for _, text in ipairs(saved.plans) do
		local planWho, spellID, from, to = text:match("^%d+:(%d+):(%d+):(%d+):(%d+):")
		if tonumber(planWho) == who and tonumber(spellID) == plan.spellID and tonumber(from) <= plan.from and plan.from < tonumber(to) then return end
	end
	local function copper(value) return math.floor((value or 0) + 0.5) end
	saved.plans[#saved.plans + 1] = table.concat({ time(), who, plan.spellID, plan.from, plan.to, plan.crafts, copper(plan.costEach),
		plan.auctionNet and copper(plan.auctionNet) or -1, copper(plan.restValue), plan.auctionCrafts or 0, copper(plan.once) }, ":")
	changed()
end

----------------------------------------------------------------------------------------------------
-- The History view
----------------------------------------------------------------------------------------------------
local outLabels = { a = "AH", v = "Vendor", u = "Used", e = "Equipped", g = "Gone", o = "Opened", x = "Expired", c = "Cancelled" }

-- A day line: { at, label, count, copper, each = { copper per craft or item } }; crafted ones add from and to.
local function addDayLine(lines, at, label, copper, from, to)
	local key = date("%Y%m%d", at) .. label
	local line = lines[key]
	if not line then
		line = { at = at, label = label, count = 0, copper = 0, each = {}, from = from, to = to }
		lines[key] = line
		lines[#lines + 1] = line
	end
	line.count, line.copper = line.count + 1, line.copper + copper
	line.each[#line.each + 1] = copper
	if from then line.from, line.to = math.min(line.from, from), math.max(line.to, to) end
end

local historyCache = {}
local countFields = { "crafts", "soldAh", "soldVendor", "other", "held", "spent", "madeBack", "depositsLost" }

-- One character's history of a profession: { forGold, ranks = { [rankIndex] = section } } and the totals of every
-- craft. A section: { rows } and the sums of countFields. A recipe row: { kind = "recipe", recipe, from, to, crafts,
-- points, spent, madeBack, depositsLost, soldAh (AH sales and used as a reagent), soldVendor (vendor sales and
-- equipped), other (gone), held, crafted, sold, others, deposits (day lines, oldest first) }. A learned row: { kind =
-- "pattern", "trainer" or "rank", at, source, spent, recipe or rankIndex }. Crafts at 0% skill-up chance, with no
-- point at a rank's cap or with a cooldown (their patterns too) go to For gold; a sale goes to the oldest unsold craft
-- of the item, of any own character.
function Planner.CraftHistory(guid, routeKey)
	reconcile()
	local saved = history()
	local cacheKey = saved.version .. ":" .. guid .. ":" .. routeKey
	if historyCache.key == cacheKey then return historyCache.result end
	local route = Planner.routes[routeKey]
	local who
	for index, known in ipairs(saved.characters) do
		if known == guid then who = index end
	end
	local function newSection()
		local section = { rows = {} }
		for _, field in ipairs(countFields) do section[field] = 0 end
		return section
	end
	local result = newSection()
	result.ranks, result.forGold = {}, newSection()
	local function rankOf(rankIndex)
		result.ranks[rankIndex] = result.ranks[rankIndex] or newSection()
		return result.ranks[rankIndex]
	end
	local groups, unitsByItem, bySpell = {}, {}, recipeIndex(routeKey).bySpell
	local rankTrainedAt = {}
	for _, text in ipairs(saved.learned) do
		local values = fields(text)
		if values[2] == who and values[3] == "r" and values[4] == routeKey then
			rankTrainedAt[values[6]] = math.min(rankTrainedAt[values[6]] or math.huge, values[1])
		end
	end
	for _, text in ipairs(saved.crafts) do
		local at, craftWho, spellID, itemID, skill, points, cost = text:match("^(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+)$")
		at, spellID, itemID, skill, points, cost = tonumber(at), tonumber(spellID), tonumber(itemID), tonumber(skill), tonumber(points), tonumber(cost)
		local recipe = bySpell[spellID]
		local group
		if tonumber(craftWho) == who and recipe then
			local rankIndex = rankIndexAt(route, skill)
			-- No point at a rank's cap before that rank's training: the craft could give no skill.
			local isAtCap = points == 0 and rankIndex > 1 and route.ranks[rankIndex - 1].maxSkill == skill
				and not (rankTrainedAt[rankIndex] and rankTrainedAt[rankIndex] <= at)
			local isForGold = isAtCap or Planner.cooldownSpells[spellID] or skill >= (recipe.colors.gray or math.huge) or skill >= route.ranks[#route.ranks].maxSkill
			local groupKey = (isForGold and "gold" or rankIndex) .. ":" .. spellID
			group = groups[groupKey]
			if not group then
				group = { kind = "recipe", recipe = recipe, isForGold = isForGold, from = skill, to = skill, points = 0, crafted = {}, sold = {}, others = {},
					deposits = {} }
				for _, field in ipairs(countFields) do group[field] = 0 end
				groups[groupKey] = group
				local section = isForGold and result.forGold or rankOf(rankIndex)
				section.rows[#section.rows + 1] = group
			end
			group.from, group.to = math.min(group.from, skill), math.max(group.to, skill + points)
			group.crafts, group.points, group.spent, group.held = group.crafts + 1, group.points + points, group.spent + cost, group.held + 1
			addDayLine(group.crafted, at, "", cost, skill, skill + points)
		end
		unitsByItem[itemID] = unitsByItem[itemID] or { next = 1 }
		table.insert(unitsByItem[itemID], group or false)
	end
	-- Each recipe row's plan: the plans of its steps, a step done only in part by the crafts its done points take.
	for _, text in ipairs(saved.plans or {}) do
		local values = fields(text)
		local recipe = values[2] == who and bySpell[values[3]]
		local group = recipe and groups[rankIndexAt(route, values[4]) .. ":" .. values[3]]
		local from, to, crafts = values[4], values[5], values[6]
		local doneTo = group and math.min(to, group.to)
		if doneTo and doneTo > from then
			if doneTo < to then
				local part, whole = Planner.CraftsFor(recipe.colors, from, doneTo), Planner.CraftsFor(recipe.colors, from, to)
				crafts = part and whole and whole > 0 and math.floor(crafts * part / whole + 0.5) or crafts
			end
			local atAuction = values[8] >= 0 and math.min(crafts, values[10]) or 0
			-- learn: the pattern or training the step paid (in spent). auctionCrafts and auctionEarned: the part sold at AH.
			local plan = group.plan or { crafts = 0, spent = 0, earned = 0, learn = 0, auctionCrafts = 0, auctionEarned = 0 }
			plan.crafts, plan.spent, plan.learn = plan.crafts + crafts, plan.spent + crafts * values[7] + values[11], plan.learn + values[11]
			plan.auctionCrafts, plan.auctionEarned = plan.auctionCrafts + atAuction, plan.auctionEarned + atAuction * math.max(0, values[8])
			plan.earned = plan.earned + atAuction * math.max(0, values[8]) + (crafts - atAuction) * values[9]
			group.plan = plan
		end
	end
	-- Catches of a gathering route: one row per item and rank, its zone on each day line. A rank's casts count every
	-- loot of one cast once (an extra fish from Luremaster or a Fishing Rack): items at most 2 s apart are one cast.
	local lastCastAt
	for _, text in ipairs(saved.catches or {}) do
		local at, catchWho, itemID, skill, zone, mark, openedID = text:match("^(%d+):(%d+):(%d+):(%d+):(%d+):?(%a?)(%d*)$")
		at, itemID, skill, zone, openedID = tonumber(at), tonumber(itemID), tonumber(skill), tonumber(zone), tonumber(openedID)
		local group
		-- What came out of an opened catch is listed on it (OPENED); its coins are earned there.
		local opened = openedID and route.isGathering and tonumber(catchWho) == who and groups[rankIndexAt(route, skill) .. ":" .. openedID]
		if opened then
			opened.opened = opened.opened or { items = {}, byItem = {}, copper = 0 }
			if mark == "m" then
				opened.opened.copper = opened.opened.copper + itemID
				opened.madeBack = opened.madeBack + itemID
			else
				local entry = opened.opened.byItem[itemID]
				if not entry then
					entry = { itemID = itemID, count = 0 }
					opened.opened.byItem[itemID] = entry
					opened.opened.items[#opened.opened.items + 1] = entry
				end
				entry.count = entry.count + 1
			end
		end
		if mark == "m" then
			-- Coins are no item: no row, nothing held.
		elseif route.isGathering and tonumber(catchWho) == who then
			local rankIndex = rankIndexAt(route, skill)
			local groupKey = rankIndex .. ":" .. itemID
			group = groups[groupKey]
			if not group then
				group = { kind = "recipe", recipe = Planner.CatchLook(itemID), isCatch = true, from = skill, to = skill, points = 0, crafted = {}, sold = {},
					others = {}, deposits = {} }
				for _, field in ipairs(countFields) do group[field] = 0 end
				groups[groupKey] = group
				local section = rankOf(rankIndex)
				section.rows[#section.rows + 1] = group
			end
			group.from, group.to = math.min(group.from, skill), math.max(group.to, skill)
			group.crafts, group.held = group.crafts + 1, group.held + 1
			if mark ~= "c" then
				local section = rankOf(rankIndex)
				if not (lastCastAt and at - lastCastAt <= 2) then section.casts = (section.casts or 0) + 1 end
				lastCastAt = at
			end
			addDayLine(group.crafted, at, (saved.zones or {})[zone] or "", 0)
		end
		if mark ~= "m" then
			unitsByItem[itemID] = unitsByItem[itemID] or { next = 1 }
			table.insert(unitsByItem[itemID], group or false)
		end
	end
	for _, text in ipairs(saved.outs) do
		local at, kind, itemID, count, copper = text:match("^(%d+):(%a):(%d+):(%d+):(%d+)$")
		at, itemID, count, copper = tonumber(at), tonumber(itemID), tonumber(count), tonumber(copper)
		local units = unitsByItem[itemID]
		if units and (kind == "x" or kind == "c") then
			-- A lost deposit goes to the oldest craft still held, else the newest.
			local group = units[math.min(units.next, #units)]
			if group then
				for _ = 1, count do addDayLine(group.deposits, at, outLabels[kind], copper / count) end
				group.spent, group.depositsLost = group.spent + copper, group.depositsLost + copper
			end
		elseif units then
			for _ = 1, count do
				local group = units[units.next]
				if units.next <= #units then units.next = units.next + 1 end
				if group then
					addDayLine((kind == "g" or kind == "o") and group.others or group.sold, at, outLabels[kind], copper / count)
					group.madeBack, group.held = group.madeBack + copper / count, group.held - 1
					if kind == "a" or kind == "u" then group.soldAh = group.soldAh + 1
					elseif kind == "v" or kind == "e" then group.soldVendor = group.soldVendor + 1
					else group.other = group.other + 1 end
				end
			end
		end
	end
	for _, text in ipairs(saved.learned) do
		local values = fields(text)
		if values[2] == who and values[4] == routeKey then
			local kind = values[3] == "p" and "pattern" or values[3] == "t" and "trainer" or values[3] == "b" and "tool" or "rank"
			-- A gathering route's lures: one row per item and rank, every buy added up.
			local toolKey = kind == "tool" and ("tool:" .. values[6] .. ":" .. values[7])
			local row = toolKey and groups[toolKey]
			if row then
				row.spent, row.buys, row.at = row.spent + values[8], row.buys + 1, math.max(row.at, values[1])
			else
				row = { kind = kind, at = values[1], spent = values[8], source = values[9], rankIndex = values[6], itemID = values[7] ~= 0 and values[7] or nil,
					buys = 1 }
				row.recipe = recipeIndex(routeKey).bySpell[values[5]]
				if toolKey then groups[toolKey] = row end
				local section = Planner.cooldownSpells[values[5]] and result.forGold or rankOf(values[6])
				section.rows[#section.rows + 1] = row
			end
		end
	end
	-- A section's plan only when every recipe row has one: a sum of some would read as the plan of all.
	local function addUp(section)
		local plan, isPlanned = { crafts = 0, spent = 0, earned = 0, learn = 0, auctionCrafts = 0, auctionEarned = 0 }, true
		for _, row in ipairs(section.rows) do
			for _, field in ipairs(countFields) do
				local value = math.max(0, row[field] or 0)
				section[field], result[field] = section[field] + value, result[field] + value
			end
			if row.kind == "recipe" then
				if row.plan then
					for field, value in pairs(row.plan) do plan[field] = plan[field] + value end
				else
					isPlanned = false
				end
			end
		end
		section.plan = isPlanned and plan.crafts > 0 and plan or nil
	end
	-- Done: every rank's crafts, what was learned and its plan (Gold making apart).
	result.done = { spent = 0, madeBack = 0, crafts = 0, held = 0 }
	local donePlan, isDonePlanned = { crafts = 0, spent = 0, earned = 0, learn = 0, auctionCrafts = 0, auctionEarned = 0 }, true
	for rankIndex, section in pairs(result.ranks) do
		addUp(section)
		section.name, section.rankIndex = route.ranks[rankIndex].name, rankIndex
		for field in pairs(result.done) do result.done[field] = result.done[field] + section[field] end
		if section.plan then
			for field, value in pairs(section.plan) do donePlan[field] = donePlan[field] + value end
		elseif section.crafts > 0 then
			isDonePlanned = false
		end
	end
	result.done.plan = isDonePlanned and donePlan.crafts > 0 and donePlan or nil
	addUp(result.forGold)
	-- Recipes by where they start, then what was learned, oldest first; For gold's recipes by crafts.
	local function byStart(first, second)
		if (first.kind == "recipe") ~= (second.kind == "recipe") then return first.kind == "recipe" end
		if first.kind == "recipe" then return first.from < second.from or (first.from == second.from and first.recipe.name < second.recipe.name) end
		return first.at < second.at
	end
	for _, section in pairs(result.ranks) do table.sort(section.rows, byStart) end
	table.sort(result.forGold.rows, function(first, second)
		if first.kind ~= "recipe" or second.kind ~= "recipe" then return byStart(first, second) end
		if first.crafts ~= second.crafts then return first.crafts > second.crafts end
		return first.recipe.name < second.recipe.name
	end)
	historyCache = { key = cacheKey, result = result }
	return result
end

-- Gold per hour of fishing: every catch at what it sells for today, over the time spent fishing. A catch less than 5 min
-- after the one before adds that gap; the first of a session adds 20 s, about one cast. By rank and by zone.
local sessionGapSeconds, firstCatchSeconds = 300, 20
local ratesCache = {}
-- Your casts and the ones with loot per zone name: { [zone] = { casts, landed } }.
function Planner.CatchChances(guid)
	local saved = history()
	local result = {}
	for who, known in ipairs(saved.characters) do
		if known == guid then
			for zone, counts in pairs((saved.casts or {})[who] or {}) do result[(saved.zones or {})[zone] or ""] = { casts = counts[1], landed = counts[2] } end
		end
	end
	return result
end

function Planner.CatchRates(guid, routeKey)
	local saved = history()
	-- A catch's value can be a disenchant's worth: the disenchant version is part of the key.
	local cacheKey = saved.version .. ":" .. tostring(Planner.priceVersion) .. ":" .. Planner.DisenchantVersion() .. ":" .. guid .. ":" .. routeKey
	if ratesCache.key == cacheKey then return ratesCache.result end
	local route = Planner.routes[routeKey]
	local who
	for index, known in ipairs(saved.characters) do
		if known == guid then who = index end
	end
	-- session: the last run of catches with no gap over 5 min, per zone, and its last catch's time.
	local result = { byRank = {}, byZone = {}, total = { worth = 0, seconds = 0, catches = 0 }, session = { byZone = {} } }
	local function add(map, key, worth, seconds)
		local rate = map[key] or { worth = 0, seconds = 0 }
		rate.worth, rate.seconds = rate.worth + worth, rate.seconds + seconds
		map[key] = rate
	end
	local lastAt
	for _, text in ipairs(saved.catches or {}) do
		local at, catchWho, itemID, skill, zone, mark = text:match("^(%d+):(%d+):(%d+):(%d+):(%d+):?(%a?)%d*$")
		if tonumber(catchWho) == who then
			at = tonumber(at)
			local gap = lastAt and at - lastAt
			local seconds = (gap and gap <= sessionGapSeconds) and gap or firstCatchSeconds
			-- What came out of an opened catch adds its worth to that cast; the opened one is worth what came out.
			local isContent = mark == "c" or mark == "m"
			if not (gap and gap <= sessionGapSeconds) and not isContent then result.session = { byZone = {} } end
			if isContent then seconds = 0 else lastAt = at end
			local worth = mark == "m" and tonumber(itemID) or mark ~= "o" and Planner.CatchValue(tonumber(itemID)) or 0
			add(result.session.byZone, (saved.zones or {})[tonumber(zone)] or "", worth, seconds)
			result.session.lastAt = lastAt
			add(result.byRank, rankIndexAt(route, tonumber(skill)), worth, seconds)
			add(result.byZone, (saved.zones or {})[tonumber(zone)] or "", worth, seconds)
			-- Casts, not items: the items of one loot window share its time (an extra fish is no extra cast).
			local isNewCast = not isContent and not (gap and gap <= 2) and 1 or 0
			result.total.worth, result.total.seconds, result.total.catches = result.total.worth + worth, result.total.seconds + seconds, result.total.catches + isNewCast
		end
	end
	ratesCache = { key = cacheKey, result = result }
	return result
end

-- Fishing sessions, newest first: { startAt, endAt, casts, landed, isEnded, catches (casts with loot), skillFrom, skillTo,
-- zones (most catches first), worth (copper, every catch at today's value), hasNoPrice, loot, activeMinutes (a set of
-- minutes from the start with a catch) }. loot: per item,
-- most first: { itemID, count, worth, opened (count), contents = { { itemID, count, worth } }, coins }. Kept per
-- history and price version.
local sessionsCache = {}
function Planner.FishingSessions(guid)
	local saved = history()
	local cacheKey = table.concat({ saved.version, tostring(Planner.priceVersion), tostring(Planner.priceSearchCount), Planner.DisenchantVersion(), guid }, ":")
	if sessionsCache.key == cacheKey then return sessionsCache.result end
	local who
	for index, known in ipairs(saved.characters) do
		if known == guid then who = index end
	end
	local sessions = {}
	for _, text in ipairs(saved.sessions or {}) do
		local values = fields(text)
		if values[3] == who then
			sessions[#sessions + 1] = { startAt = values[1], endAt = values[2], casts = values[4], landed = values[5], isEnded = values[6] == 1, catches = 0, worth = 0,
				zoneCounts = {}, lootByItem = {}, castTimes = {}, activeMinutes = {} }
		end
	end
	local function sessionAt(at)
		for index = #sessions, 1, -1 do
			local session = sessions[index]
			if session.startAt <= at then return at <= session.endAt and session or nil end
		end
	end
	local function lootOf(map, itemID)
		local loot = map[itemID] or { itemID = itemID, count = 0, worth = 0, opened = 0, contentsByItem = {}, coins = 0 }
		map[itemID] = loot
		return loot
	end
	-- Each item's value is read once per read: a session catches the same few fish hundreds of times.
	local contentValues, catchValues = {}, {}
	for _, text in ipairs(saved.catches or {}) do
		local at, catchWho, itemID, skill, zone, mark, openedID = text:match("^(%d+):(%d+):(%d+):(%d+):(%d+):?(%a?)(%d*)$")
		local session = tonumber(catchWho) == who and sessionAt(tonumber(at))
		if session then
			itemID, skill = tonumber(itemID), tonumber(skill)
			-- A catch not opened yet counts at its average contents (Planner.CatchValue); what came out at its sale value.
			local value
			if mark == "c" then
				value = contentValues[itemID]
				if value == nil then
					value = Planner.SaleValue(itemID) or false
					contentValues[itemID] = value
				end
			elseif mark == "" then
				value = catchValues[itemID]
				if value == nil then
					value = Planner.CatchValue(itemID) or false
					catchValues[itemID] = value
				end
			end
			value = value or nil
			if mark ~= "m" and mark ~= "o" and not value then session.hasNoPrice = true end
			if mark == "c" or mark == "m" then
				local opened = lootOf(session.lootByItem, tonumber(openedID))
				if mark == "m" then
					opened.coins, opened.worth = opened.coins + itemID, opened.worth + itemID
					session.worth = session.worth + itemID
				else
					local content = lootOf(opened.contentsByItem, itemID)
					content.count, content.worth = content.count + 1, content.worth + (value or 0)
					opened.worth = opened.worth + (value or 0)
					session.worth = session.worth + (value or 0)
				end
			else
				local loot = lootOf(session.lootByItem, itemID)
				loot.count, loot.worth = loot.count + 1, loot.worth + (value or 0)
				if mark == "o" then loot.opened = loot.opened + 1 end
				session.worth = session.worth + (value or 0)
				session.skillFrom = session.skillFrom or skill
				session.skillTo = math.max(session.skillTo or skill, skill)
				session.activeMinutes[math.floor((tonumber(at) - session.startAt) / 60)] = true
				local zoneName = (saved.zones or {})[tonumber(zone)] or ""
				session.zoneCounts[zoneName] = (session.zoneCounts[zoneName] or 0) + 1
				-- The items of one loot window share its time: one cast.
				if not session.castTimes[at] then
					session.castTimes[at] = true
					session.catches = session.catches + 1
				end
			end
		end
	end
	local result = {}
	local function byCount(first, second)
		if first.count ~= second.count then return first.count > second.count end
		return first.worth > second.worth
	end
	for index = #sessions, 1, -1 do
		local session = sessions[index]
		-- Your newest session counts from its first cast, before a catch.
		if session.catches > 0 or index == #sessions then
			session.zones = {}
			for zoneName in pairs(session.zoneCounts) do session.zones[#session.zones + 1] = zoneName end
			table.sort(session.zones, function(first, second)
				if session.zoneCounts[first] ~= session.zoneCounts[second] then return session.zoneCounts[first] > session.zoneCounts[second] end
				return first < second
			end)
			session.loot = {}
			for _, loot in pairs(session.lootByItem) do
				loot.contents = {}
				for _, content in pairs(loot.contentsByItem) do loot.contents[#loot.contents + 1] = content end
				table.sort(loot.contents, byCount)
				-- Contents of a catch opened in another session count there, not here.
				if loot.count > 0 then session.loot[#session.loot + 1] = loot end
			end
			table.sort(session.loot, byCount)
			session.zoneCounts, session.lootByItem, session.castTimes = nil, nil, nil
			result[#result + 1] = session
		end
	end
	sessionsCache = { key = cacheKey, result = result }
	return result
end

-- Your live session: its last catch in the last hour and not ended, else nil.
function Planner.LiveFishingSession(guid, now)
	local session = Planner.FishingSessions(guid)[1]
	if session and not session.isEnded and (now or time()) - session.endAt < fishingSessionGap then return session end
end

----------------------------------------------------------------------------------------------------
-- Events and hooks
----------------------------------------------------------------------------------------------------
-- The Craft button stops the game's craft queue at the step's end (Planner.craftStop from Planner.CraftStep). The craft
-- in progress still finishes.
local function checkCraftStop()
	local stop = Planner.craftStop
	if not stop then return end
	for _, profession in ipairs(Planner.ReadProfessions()) do
		if profession.skillLine == stop.skillLine and profession.rank >= stop.skill then
			Planner.craftStop = nil
			if C_TradeSkillUI.StopRecipeRepeat then C_TradeSkillUI.StopRecipeRepeat() end
		end
	end
end

-- AH buys of commodities, by the planner's Buy or any other: the item and count of the purchase started, the server's
-- total for it, the confirm, then the success.
local commodityQuote, commodityBuy, bidBuy
local historyFrame = CreateFrame("Frame")
local watchCrafts
local function onHistoryEvent(_, event, ...)
	if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_CLOSE" then
		-- Crafting belongs to the window it started in: a new or closed window drops its notice.
		Planner.CancelCraftWatch()
		if event == "TRADE_SKILL_CLOSE" then Planner.craftStop = nil end
		watchCrafts(event == "TRADE_SKILL_SHOW")
		return
	end
	-- Weapon skill-ups come in fights; crafting and learning are never in combat.
	-- Fishing loot waits for no fight either: a catch looted in combat is not counted.
	if InCombatLockdown() and (event == "CHAT_MSG_SKILL" or event == "UNIT_SPELLCAST_SUCCEEDED" or event == "NEW_RECIPE_LEARNED" or event == "LOOT_READY"
		or event == "LOOT_OPENED" or event == "CHAT_MSG_LOOT" or event == "UNIT_SPELLCAST_CHANNEL_START") then return end
	if event == "CHAT_MSG_SKILL" then
		noteSkillUp()
		checkCraftStop()
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local _, _, spellID = ...
		Planner.NoteStepCraft(spellID)
		noteCraft(spellID)
	elseif event == "NEW_RECIPE_LEARNED" then
		onRecipeLearned(...)
	elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
		onLootWindow()
	elseif event == "LOOT_CLOSED" then
		if fishingUntil > GetTime() then fishingUntil = GetTime() + 2 end
		-- An opened catch leaves the bags once it is empty.
		local watch = openWatch
		openWatch = nil
		if watch then
			C_Timer.After(2, function()
				checkOpened(watch)
			end)
		end
	elseif event == "CHAT_MSG_LOOT" then
		onLootLine(..., (select(12, ...)))
	elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
		onChannelStart((select(3, ...)))
	elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
		Planner.NoteFishingChannel(false)
	elseif event == "MERCHANT_SHOW" then
		buyback, buybackSales = nil, {}
		if hasHeld() then buyback = buybackList() end
	elseif event == "MERCHANT_UPDATE" then
		readBuyback()
	elseif event == "COMMODITY_PRICE_UPDATED" then
		if commodityQuote then commodityQuote.total = select(2, ...) end
	elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
		local bought = commodityBuy
		commodityBuy = nil
		if bought and bought.total then noteBuy("a", bought.itemID, bought.count, bought.total) end
	elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
		local bought = bidBuy
		if bought and bought.auctionID == ... then
			bidBuy = nil
			noteBuy("a", bought.itemID, 1, bought.total)
		end
	end
end
historyFrame:SetScript("OnEvent", Planner.MeasuredEvents(onHistoryEvent))
for _, eventName in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "CHAT_MSG_SKILL", "NEW_RECIPE_LEARNED", "MERCHANT_SHOW", "MERCHANT_UPDATE",
	"COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_SUCCEEDED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "LOOT_READY", "LOOT_OPENED",
	"LOOT_CLOSED", "CHAT_MSG_LOOT" }) do
	pcall(historyFrame.RegisterEvent, historyFrame, eventName)
end
historyFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
historyFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")

-- Crafts count only while the profession window shows: your planned crafts, the history and the Craft notice.
local isProfessionWindowShown = false
function watchCrafts(isShown)
	if isShown ~= nil then isProfessionWindowShown = isShown end
	if isProfessionWindowShown then
		historyFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	else
		historyFrame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
		skillBySkillLine, lastCraft = {}, nil
	end
end

Planner.WatchHistoryCrafts = watchCrafts

if hooksecurefunc then
	if BuyMerchantItem then hooksecurefunc("BuyMerchantItem", Planner.Measured("hook:history vendor buy", onBuyMerchantItem)) end
	if BuyTrainerService then hooksecurefunc("BuyTrainerService", Planner.Measured("hook:history trainer", onBuyTrainerService)) end
	if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", Planner.Measured("hook:history mail", onTakeMail)) end
	if TakeInboxItem then hooksecurefunc("TakeInboxItem", Planner.Measured("hook:history mail", onTakeMail)) end
	if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", Planner.Measured("hook:history mail", onTakeMail)) end
	if C_AuctionHouse and C_AuctionHouse.PostCommodity then
		hooksecurefunc(C_AuctionHouse, "PostCommodity", Planner.Measured("hook:history post", function(itemLocation, duration, quantity, unitPrice)
			notePost(itemLocation, duration, quantity, true, unitPrice)
		end))
	end
	if C_AuctionHouse and C_AuctionHouse.PostItem then
		hooksecurefunc(C_AuctionHouse, "PostItem", Planner.Measured("hook:history post", function(itemLocation, duration, quantity, _, buyout)
			notePost(itemLocation, duration, quantity, false, buyout)
		end))
	end
	if C_AuctionHouse and C_AuctionHouse.StartCommoditiesPurchase then
		hooksecurefunc(C_AuctionHouse, "StartCommoditiesPurchase", function(itemID, count) commodityQuote = { itemID = itemID, count = count } end)
	end
	if C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase then
		hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, count)
			local quote = commodityQuote
			commodityBuy = quote and quote.itemID == itemID and quote.count == count and quote or nil
		end)
	end
	-- An item bid only from the planner's Buy: the game's own frame does not say which item an auction is.
	if C_AuctionHouse and C_AuctionHouse.PlaceBid then
		hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auctionID, bidAmount)
			local purchase = Planner.Purchase()
			bidBuy = purchase and purchase.auctionID == auctionID and { itemID = purchase.itemID, auctionID = auctionID, total = bidAmount } or nil
		end)
	end
end
