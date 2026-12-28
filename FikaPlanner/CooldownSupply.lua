-- The reagents of the account's cooldowns: your AH character buys what the ready and picked ones miss, and mails it. No frames here, so the offline test can run all of it.

local _, Planner = ...

-- How many crafts of reagents each crafter keeps, by cooldown key: only the one that is ready, more is the player's pick.
Planner.cooldownStockDefaults = { transmute = 1, mooncloth = 1, saltShaker = 1 }
Planner.cooldownStockMax = 9

function Planner.CooldownStock(key)
	return FikaPlannerDB.settings.cooldownStock[key] or Planner.cooldownStockDefaults[key]
end

function Planner.SetCooldownStock(key, count)
	FikaPlannerDB.settings.cooldownStock[key] = count ~= Planner.cooldownStockDefaults[key] and count or nil
	Planner.RefreshWindow()
	-- An open pop-up can have a letter for the old choice.
	Planner.RequestRefresh("cooldownSupply")
end

-- Reagents are bought for ready cooldowns, and for a running one the player picked (settings.cooldownsBoughtAhead: GUID and
-- key to the end it was picked at). The next cooldown has another end, so a pick is for one craft. A saved end reads up to 2 s apart.
local function isBoughtAhead(guid, key, endTime)
	local pickedEnd = FikaPlannerDB.settings.cooldownsBoughtAhead[guid .. ":" .. key]
	return pickedEnd ~= nil and math.abs(pickedEnd - endTime) <= 2
end

-- Moves with each pick, for the cached supply.
local pickVersion = 0
function Planner.ToggleCooldownBoughtAhead(guid, key, endTime)
	local isPicked = isBoughtAhead(guid, key, endTime)
	FikaPlannerDB.settings.cooldownsBoughtAhead[guid .. ":" .. key] = not isPicked and endTime or nil
	pickVersion = pickVersion + 1
	Planner.RefreshWindow()
	Planner.RequestRefresh("cooldownSupply")
end

-- The character that buys for the crafters: your pick, else the one with the most auctions, kept from then on. Before any
-- auction it is the logged-in one.
function Planner.AuctionCharacterGUID()
	local settings, counts, best = FikaPlannerDB.settings, {}, nil
	local ownGUID = UnitGUID("player")
	local function isUsable(guid)
		local record = FikaPlannerDB.characters[guid]
		return guid == ownGUID or record ~= nil and record.class ~= nil and record.level ~= nil and (record.fullName or record.name) ~= nil
	end
	if settings.auctionCharacterGUID and isUsable(settings.auctionCharacterGUID) then return settings.auctionCharacterGUID end
	for _, auction in pairs(FikaPlannerDB.selling and FikaPlannerDB.selling.auctions or {}) do
		local guid = auction[5]
		if guid and isUsable(guid) then
			counts[guid] = (counts[guid] or 0) + 1
			if not best or counts[guid] > counts[best] or counts[guid] == counts[best] and guid < best then best = guid end
		end
	end
	settings.auctionCharacterGUID = best
	return best or ownGUID
end

function Planner.SetAuctionCharacter(guid)
	FikaPlannerDB.settings.auctionCharacterGUID = guid
	Planner.RefreshWindow()
	Planner.RequestRefresh("cooldownSupply")
end

function Planner.AuctionCharacterName()
	local guid = Planner.AuctionCharacterGUID()
	return guid == UnitGUID("player") and Planner.PlayerFullName() or Planner.CharacterName(FikaPlannerDB.characters[guid])
end

-- Saved from the last look, for the bags' tags and the guide: { needs = GUID to item id to how many stay for cooldowns,
-- toSend = GUID to item id to how many your AH character has for that crafter, also for a craft that still misses a part }.
local noCounts = {}
function Planner.CooldownNeeds(guid)
	local saved = FikaPlannerDB.cooldownSupply
	return saved and saved.needs[guid] or noCounts
end

function Planner.CooldownItemsToSend(guid)
	local saved = FikaPlannerDB.cooldownSupply
	return saved and saved.toSend[guid] or noCounts
end

local function add(counts, itemID, count) counts[itemID] = (counts[itemID] or 0) + count end

local function isSameCounts(before, now)
	for itemID, count in pairs(before) do if now[itemID] ~= count then return false end end
	for itemID in pairs(now) do if not before[itemID] then return false end end
	return true
end
local function isSameByGUID(before, now)
	for guid, counts in pairs(before) do if not isSameCounts(counts, now[guid] or noCounts) then return false end end
	for guid, counts in pairs(now) do if not isSameCounts(before[guid] or noCounts, counts) then return false end end
	return true
end

local function saveSupply(needs, toSend)
	local before, ownGUID = FikaPlannerDB.cooldownSupply, UnitGUID("player")
	if before and isSameByGUID(before.needs, needs) and isSameByGUID(before.toSend, toSend) then return end
	local isOwnSame = isSameCounts(Planner.CooldownNeeds(ownGUID), needs[ownGUID] or noCounts)
	FikaPlannerDB.cooldownSupply = { needs = needs, toSend = toSend }
	-- An open pop-up names what your AH character has.
	Planner.RequestRefresh("cooldownSupply")
	if isOwnSame then return end
	-- The bags' tags, Selling and the vendor list read the logged-in character's needs with this version.
	Planner.professionNeedsVersion = Planner.professionNeedsVersion + 1
	Planner.RequestRefresh("bags")
end

-- The craft a crafter's cooldown is stocked for, or nil: it can be made (skill, tool, recipe). isLosing: it costs more than it
-- sells for now, so nothing is bought for it, but what is there stays and goes to the crafter.
local function stockedCraft(place, places, own, clockNow)
	local tracked, record = place.cooldown.tracked, place.record
	if not Planner.CooldownCanEarn(tracked, record, place.profession) then return nil end
	local profits = Planner.CooldownProfits(place, clockNow)
	local best, reagents = Planner.CooldownCraft(profits, tracked, places)
	if tracked.itemID then
		-- A Salt Shaker that goes around between characters left its cooldown here.
		if place.endTime == 0 and (own[tracked.itemID] or 0) == 0 then return nil end
	elseif not best then
		return nil
	end
	local isLosing = false
	if best then
		isLosing = best.profit ~= nil and best.profit <= 0
	else
		for _, section in ipairs(profits.sections) do
			if section.caption == "CRAFT" then isLosing = section.rows[1].profit ~= nil and section.rows[1].profit <= 0 end
		end
	end
	return { reagents = reagents, hours = best and best.hours or tracked.hours, isLosing = isLosing }
end

-- Works out who misses what. Every craft of every crafter's stock takes from its own bags, bank and mail first; then,
-- soonest cooldown first, from what your AH character has, only whole crafts; the rest is to buy, for the ready and picked
-- cooldowns. Returns
-- { buyerGUID, items = { itemID, name, need, have, buy, owners } in the order to buy, crafts = the crafts to buy for
-- (each item id to count), letters = { guid, name, classFile, items }, wholeCrafts = the same craft by craft, soonest first, states = GUID to cooldown key to { stock, atCrafter,
-- inMail, toSend, toBuy, unpicked (crafts of a running cooldown nothing is bought for), isPicked, badge }, nextEnd = when the next
-- running cooldown is ready, ownNeeds = item id to count of your AH character's own stock, kinds = cooldown key to true, losing = the same for crafts that lose gold }.
local function workOut(clockNow)
	local buyerGUID = Planner.AuctionCharacterGUID()
	local characters, buyer = Planner.AccountCharacters(), nil
	for index, character in ipairs(characters) do
		if character.guid == buyerGUID then
			buyer = table.remove(characters, index)
			break
		end
	end
	-- What is bought for comes first, in a character and between them: what is there goes to those before anything is bought.
	local stockedByGUID, isBoughtFor, ordered = {}, {}, {}
	for _, character in ipairs({ buyer, unpack(characters) }) do
		local bought, running = {}, {}
		for _, place in ipairs(Planner.CooldownPlaces(character, clockNow)) do
			local key = place.cooldown and place.cooldown.tracked.key
			if key and Planner.cooldownStockDefaults[key] then
				local isBought = place.isReady or isBoughtAhead(character.guid, key, place.endTime)
				table.insert(isBought and bought or running, place)
				isBoughtFor[place] = isBought
			end
		end
		stockedByGUID[character.guid] = { hasBought = bought[1] ~= nil, places = bought }
		for _, place in ipairs(running) do bought[#bought + 1] = place end
	end
	-- Your AH character takes for its own cooldowns first; what is left is for the others.
	for _, hasBought in ipairs({ true, false }) do
		for _, character in ipairs(characters) do
			if stockedByGUID[character.guid].hasBought == hasBought then ordered[#ordered + 1] = character end
		end
	end
	characters = { buyer, unpack(ordered) }
	local supply = { buyerGUID = buyerGUID, items = {}, crafts = {}, letters = {}, states = {}, kinds = {}, losing = {}, ownNeeds = {}, wholeCrafts = {} }
	-- freeForPick: the pool less what the crafts picked so far take, so one essence is no reason for two characters to make its craft.
	-- ownRunning: what your AH character has for its own running cooldowns; it goes to a ready craft before that is bought for.
	local needs, toSend, pool, freeForPick, waiting, ownRunning = {}, {}, {}, {}, {}, {}
	for _, character in ipairs(characters) do
		local guid = character.guid
		local stockedPlaces = stockedByGUID[guid].places
		local places = (character == buyer or stockedPlaces[1]) and Planner.ReagentPlaces(character) or {}
		local own, near = {}, {}
		for placeName, place in pairs(places) do
			for itemID, count in pairs(place.counts) do
				add(own, itemID, count)
				if placeName ~= "mail" then add(near, itemID, count) end
			end
		end
		if character ~= buyer then places.toSend = { counts = freeForPick } end
		local crafterName = character.isYou and Planner.PlayerFullName() or Planner.CharacterName(character.record)
		local classFile = character.isYou and select(2, UnitClass("player")) or character.record.class
		needs[guid], supply.states[guid] = {}, {}
		for _, place in ipairs(stockedPlaces) do
			local key = place.cooldown.tracked.key
			local craft = stockedCraft(place, places, own, clockNow)
			if craft then
				supply.kinds[key], supply.losing[key] = true, craft.isLosing or supply.losing[key]
				local stock = Planner.CooldownStock(key)
				local isPicked = not place.isReady and isBoughtFor[place]
				local state = { stock = stock, atCrafter = 0, inMail = 0, toSend = 0, toBuy = 0, unpicked = 0, isPicked = isPicked }
				if not place.isReady then supply.nextEnd = math.min(supply.nextEnd or place.endTime, place.endTime) end
				supply.states[guid][key] = state
				for index = 1, stock do
					local missing, isMissing, isNear = {}, false, true
					for _, reagent in ipairs(craft.reagents) do
						local itemID, count = reagent.itemID, reagent.count
						add(needs[guid], itemID, count)
						if (near[itemID] or 0) < count then isNear = false end
						near[itemID] = math.max(0, (near[itemID] or 0) - count)
						local taken = math.min(own[itemID] or 0, count)
						own[itemID] = (own[itemID] or 0) - taken
						if character == buyer then add(isBoughtFor[place] and supply.ownNeeds or ownRunning, itemID, isBoughtFor[place] and count or taken) end
						if taken < count then missing[#missing + 1], isMissing = { itemID = itemID, name = reagent.name, count = count - taken, reagent = reagent }, true end
					end
					if isMissing then
						for _, reagent in ipairs(missing) do freeForPick[reagent.itemID] = math.max(0, (freeForPick[reagent.itemID] or 0) - reagent.count) end
						waiting[#waiting + 1] = { guid = guid, name = crafterName, classFile = classFile, state = state, missing = missing, order = #waiting, isLosing = craft.isLosing, isBought = not craft.isLosing and isBoughtFor[place],
							needAt = math.max(place.endTime, clockNow) + (index - 1) * craft.hours * 3600 }
					else
						local field = isNear and "atCrafter" or "inMail"
						state[field] = state[field] + 1
					end
				end
				state.isNextInMail = state.atCrafter == 0 and state.inMail > 0
			end
		end
		if character == buyer then
			-- Its professions' reagents too: held back, a bought one would never count and be bought again.
			for itemID, count in pairs(own) do pool[itemID], freeForPick[itemID] = count, count end
			for itemID, count in pairs(ownRunning) do add(pool, itemID, count) end
		end
	end
	table.sort(waiting, function(left, right)
		if left.isBought ~= right.isBought then return left.isBought end
		if left.needAt ~= right.needAt then return left.needAt < right.needAt end
		return left.order < right.order
	end)
	local itemByID, letterByGUID = {}, {}
	local isOwnHeld = false
	-- After the crafts that are bought for: the rest of its own stays with your AH character.
	local function holdOwn()
		isOwnHeld = true
		for itemID, count in pairs(ownRunning) do
			local held = math.min(count, pool[itemID] or 0)
			pool[itemID] = (pool[itemID] or 0) - held
			add(supply.ownNeeds, itemID, held)
		end
	end
	for _, craft in ipairs(waiting) do
		if not craft.isBought and not isOwnHeld then holdOwn() end
		local isForBuyer, isWhole = craft.guid == buyerGUID, true
		for _, reagent in ipairs(craft.missing) do isWhole = isWhole and not isForBuyer and (pool[reagent.itemID] or 0) >= reagent.count end
		local toBuy = {}
		if not isForBuyer then
			for _, reagent in ipairs(craft.missing) do add(needs[buyerGUID], reagent.itemID, reagent.count) end
		end
		local isListed = isWhole or craft.isBought
		for _, reagent in ipairs(craft.missing) do
			local itemID, count = reagent.itemID, reagent.count
			local have = isForBuyer and 0 or math.min(pool[itemID] or 0, count)
			pool[itemID] = (pool[itemID] or 0) - have
			if have > 0 then
				toSend[craft.guid] = toSend[craft.guid] or {}
				add(toSend[craft.guid], itemID, have)
			end
			if isListed then
				local item = itemByID[itemID]
				if not item then
					item = { itemID = itemID, name = reagent.name, reagent = reagent.reagent, need = 0, have = 0, buy = 0, owners = {} }
					itemByID[itemID] = item
				end
				item.need, item.have, item.buy = item.need + count, item.have + have, item.buy + count - have
				local owner
				for _, known in ipairs(item.owners) do if known.guid == craft.guid then owner = known end end
				if not owner then
					owner = { guid = craft.guid, name = craft.name, classFile = craft.classFile, count = 0 }
					item.owners[#item.owners + 1] = owner
				end
				owner.count = owner.count + count
				if count > have then
					toBuy[#toBuy + 1] = { itemID = itemID, count = count - have }
					if not item.isToBuy then item.isToBuy, supply.items[#supply.items + 1] = true, item end
				end
				if isWhole then
					local letter = letterByGUID[craft.guid]
					if not letter then
						letter = { guid = craft.guid, name = craft.name, classFile = craft.classFile, items = {} }
						letterByGUID[craft.guid], supply.letters[#supply.letters + 1] = letter, letter
					end
					local stack
					for _, known in ipairs(letter.items) do if known.itemID == itemID then stack = known end end
					if not stack then
						stack = { itemID = itemID, name = reagent.name, count = 0 }
						letter.items[#letter.items + 1] = stack
					end
					stack.count = stack.count + count
				end
			end
		end
		if isWhole then
			craft.state.toSend = craft.state.toSend + 1
			table.insert(supply.wholeCrafts, craft)
		elseif craft.isBought then
			craft.state.toBuy = craft.state.toBuy + 1
			supply.crafts[#supply.crafts + 1] = toBuy
		elseif not craft.isLosing then
			craft.state.unpicked = craft.state.unpicked + 1
		end
	end
	for _, states in pairs(supply.states) do
		for _, state in pairs(states) do
			state.badge = (state.toBuy > 0 or state.unpicked > 0) and "cart" or state.toSend > 0 and "arrow" or state.isNextInMail and "mail" or nil
		end
	end
	if not isOwnHeld then holdOwn() end
	saveSupply(needs, toSend)
	return supply
end

-- Worked out again only when something it reads changed; the hour because the order of the crafts follows the clock.
local cached = {}
function Planner.CooldownSupply(clockNow)
	local settings, record = FikaPlannerDB.settings, Planner.CharacterRecord()
	local function keyNow()
		local parts = { Planner.AuctionCharacterGUID(), Planner.priceVersion, Planner.priceSearchCount, Planner.bagsVersion, Planner.planVersion, Planner.itemDataVersion,
			Planner.professionNeedsVersion, Planner.keepVersion, pickVersion, math.floor(clockNow / 3600), UnitGUID("player") }
		for _, tracked in ipairs(Planner.trackedCooldowns) do
			parts[#parts + 1] = settings.cooldownStock[tracked.key] or ""
			parts[#parts + 1] = record.cooldowns and record.cooldowns[tracked.key] or ""
		end
		return table.concat(parts, ":")
	end
	if cached.key ~= keyNow() or cached.mail ~= record.mail or cached.characters ~= FikaPlannerDB.characters
		or cached.supply.nextEnd and clockNow >= cached.supply.nextEnd then
		cached.supply = workOut(clockNow)
		-- Its own save moves professionNeedsVersion.
		cached.key, cached.mail, cached.characters = keyNow(), record.mail, FikaPlannerDB.characters
	end
	return cached.supply
end

-- What to buy now at AH, for whole crafts only, soonest first: a craft counts when AH has all it still needs (an item not
-- read yet this visit counts as there) and your gold pays for it. Fills each item's total (what the rest costs), buyNow and
-- isVendor (a vendor is cheaper); returns the item to buy, the total of all (nil without a price) and, without an item, why.
function Planner.CooldownBuyStep(supply)
	local itemByID, taken = {}, {}
	local function costOf(item, count)
		return item.isVendor and Planner.VendorPrice(item.itemID) * count or Planner.AuctionCost(item.itemID, count)
	end
	local total, nextItem
	for _, item in ipairs(supply.items) do
		itemByID[item.itemID] = item
		local vendorPrice = item.reagent.vendor and Planner.VendorPrice(item.itemID)
		item.isVendor = vendorPrice ~= nil and vendorPrice ~= false and Planner.ReagentPrice(item.reagent) == vendorPrice
		item.listed = not item.isVendor and Planner.ListedCount(item.itemID) or nil
		item.total = costOf(item, item.buy)
		if item.total then total = (total or 0) + item.total end
	end
	-- Another character's gold is not known here, and it cannot buy.
	local goldLeft = supply.buyerGUID == UnitGUID("player") and GetMoney() or math.huge
	local hasListed, hasPriced = false, false
	for _, craft in ipairs(supply.crafts) do
		local cost, isListed, isPriced = 0, true, true
		for _, reagent in ipairs(craft) do
			local item, before = itemByID[reagent.itemID], taken[reagent.itemID] or 0
			local costNow = costOf(item, before + reagent.count)
			isListed = isListed and (item.listed == nil or item.listed >= before + reagent.count)
			isPriced = isPriced and costNow ~= nil
			cost = cost + (costNow or 0) - (before > 0 and costOf(item, before) or 0)
		end
		hasListed, hasPriced = hasListed or isListed, hasPriced or isListed and isPriced
		if isListed and isPriced and cost <= goldLeft then
			goldLeft = goldLeft - cost
			for _, reagent in ipairs(craft) do add(taken, reagent.itemID, reagent.count) end
		end
	end
	local hasVendorItem = false
	for _, item in ipairs(supply.items) do
		item.buyNow = taken[item.itemID] or 0
		if item.buyNow > 0 and item.isVendor then hasVendorItem = true elseif item.buyNow > 0 then nextItem = nextItem or item end
	end
	if nextItem then return nextItem, total end
	return nil, total, hasVendorItem and "A vendor sells the rest" or not hasListed and "AH has too few for a whole craft" or not hasPriced and "No AH price yet" or "Not enough gold"
end
