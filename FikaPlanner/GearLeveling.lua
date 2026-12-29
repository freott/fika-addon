-- The plan for the levels to come (spec/gear.md, Leveling): per slot what you wear, what you picked and the good buys, level
-- by level, and every piece AH sells for a slot against that plan. The Leveling view (LevelingView.lua) shows it.
-- A full AH has thousands of pieces for the levels to come. So the best ones of each level are worked out in the background, a few ms per
-- frame (the market below), and a redraw walks only those.

local _, Planner = ...
local Pieces = Planner.GearPieces
local siblingRows, dpsOf = Pieces.siblingRows, Pieces.dpsOf

local marketMs = 4
-- A buy for now is more than this better, one for later this much; and one a few levels away that is this much better than
-- today's is worth the wait.
local bestGain, laterGain, soonGain, soonLevels = 0.10, 0.25, 0.25, 3
-- Less is noise.
local listedGain = 0.005
-- With its cost a buy for later still has to be worth this much more than what you have on, and a piece within two levels
-- that is worth this much more goes before it.
local worthMore, laterWorthMore, laterLevels = 1.15, 1.05, 2
-- A good buy is worn at least this many levels, more where many levels show; none for the last levels.
local wornLevels, wornLevelsWide, wideRange, lastLevels = 3, 5, 24, 3
-- The levels to shop for until the player sets them: yours and the next ones.
local shoppedLevels = 4

----------------------------------------------------------------------------------------------------
-- The picks: plans[key].gearTicks[row key][pick key] = the level it was picked at (true from older versions), or "worn" once you
-- put it on: it is no pick to get any more, also when you outgrow and sell it. Pick keys: "item:<id>", or "listing:<id>:<item level>:<suffix id>" with a random suffix.
----------------------------------------------------------------------------------------------------
local function pickKeyOf(pieceKey) return (type(pieceKey) == "number" and "item:" or "listing:") .. pieceKey end
local function pieceKeyOf(pickKey) return tonumber(pickKey:match("^item:(%d+)$")) or pickKey:match("^listing:(%d+:%d+:%d+)$") end
local function isToGet(state) return state == true or type(state) == "number" end
local noTicks = {}
local function ticksOf(plan) return Planner.PlanSettings(Planner.GearPlanKey(plan)).gearTicks or noTicks end

-- A picked piece, also one no list has any more (sold out, or a quest reward picked in an older version).
local function pickedPiece(upgrades, slot, pieceKey)
	upgrades.pickedPieces = upgrades.pickedPieces or {}
	local keptKey = slot .. ":" .. pieceKey
	local piece = upgrades.pickedPieces[keptKey]
	if piece then return piece end
	local itemID, suffixID = pieceKey, 0
	if type(pieceKey) == "string" then
		local id, suffix = pieceKey:match("^(%d+):%d+:(%d+)$")
		itemID, suffixID = tonumber(id), tonumber(suffix)
	else
		local _, bySlotAndID = Pieces.PlanPieces(upgrades.bands)
		-- A one-hander in the off hand is a main hand piece of the plan.
		local planPiece = bySlotAndID[keptKey] or slot == "OffHand" and bySlotAndID["MainHand:" .. itemID]
		-- One the plan has from a vendor or a drop counts as AH's while AH sells it.
		local kind = planPiece and planPiece.source.kind
		if planPiece and kind ~= "ah" and kind ~= "crafted" then
			upgrades.readItemIDs[itemID] = true
			local price, _, isNoneListed = Planner.NamedGearPrice(itemID)
			if price and not isNoneListed then planPiece = nil end
		end
		piece = planPiece and Pieces.PlanPiece(upgrades, planPiece)
	end
	if not piece then
		local _, start, score, dps = Planner.GearListingPiece(itemID, suffixID, upgrades.bands, upgrades.extras, upgrades.level)
		local stats
		if not start then
			-- One that binds on pickup, from an older version.
			local _, link, _, _, requiredLevel = C_Item.GetItemInfo(itemID)
			if not link then Planner.RequestItemData(itemID) end
			start, stats = requiredLevel and math.max(1, requiredLevel) or upgrades.level, link and C_Item.GetItemStats(link) or {}
			dps = slot == "Ranged" and stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or nil
			local weights = upgrades.weightsByBand[upgrades.bandByLevel[math.min(upgrades.to, math.max(upgrades.level, start))]]
			score = Planner.GearScore(stats, weights) - (dps or 0) * (weights.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0)
		end
		piece = { key = pieceKey, itemID = itemID, start = start, score = score, dps = dps, isTwoHand = Planner.IsTwoHander(itemID), stats = stats, isPick = true }
	end
	upgrades.pickedPieces[keptKey] = piece
	return piece
end

local gainOver
-- The picks of a row that are not on you yet: { piece, at (the level it is worn first, or yours), place }.
local function picksOf(leveling, row)
	local upgrades, picks = leveling.upgrades, {}
	for pickKey, state in pairs(leveling.ticks[row.key] or noTicks) do
		local pieceKey = isToGet(state) and pieceKeyOf(pickKey)
		local piece = pieceKey and pickedPiece(upgrades, row.slot, pieceKey)
		local place = piece and Pieces.PlaceOf(upgrades, piece)
		if piece and place ~= "equipped" and not upgrades.ownership.otherProfessionGear[piece.itemID] then
			local at = math.max(upgrades.level, piece.start)
			-- Picked at a lower level and never bought: what you wear now is better.
			local isPast = not place and at == upgrades.level and state ~= upgrades.level and row.worn ~= nil and gainOver(leveling, row, piece, row.worn, at) < 0
			if not isPast then picks[#picks + 1] = { piece = piece, at = at, place = place, state = state } end
		end
	end
	table.sort(picks, function(left, right)
		if left.at ~= right.at then return left.at < right.at end
		-- One still to get was picked after the one you have.
		if (left.place == nil) ~= (right.place == nil) then return left.place == nil end
		if (left.piece.dps or 0) ~= (right.piece.dps or 0) then return (left.piece.dps or 0) > (right.piece.dps or 0) end
		if left.piece.score ~= right.piece.score then return left.piece.score > right.piece.score end
		return tostring(left.piece.key) < tostring(right.piece.key)
	end)
	-- Of the ones to get for your level only the best: you leveled past the others.
	local isBestSeen = false
	for index = 1, #picks do
		local pick = picks[index]
		if pick and pick.at == upgrades.level and not pick.place then
			if isBestSeen then pick.isPast = true end
			isBestSeen = true
		end
	end
	for index = #picks, 1, -1 do if picks[index].isPast then table.remove(picks, index) end end
	return picks
end

-- A pick you put on is done; the one before it in its row is forgotten, so the bags no longer keep it. Called at login and
-- after the worn gear changed, for the logged-in character.
function Planner.NoteWornGearPicks()
	local plan = Planner.ResolvePlan(true)
	local ownership
	for _, rowTicks in pairs(ticksOf(plan)) do
		for pickKey, state in pairs(rowTicks) do
			local pieceKey = isToGet(state) and pieceKeyOf(pickKey)
			if pieceKey then
				ownership = ownership or Planner.CollectOwnership(plan)
				local itemID = tonumber(tostring(pieceKey):match("^%d+"))
				if Pieces.KeyPlace(itemID, pieceKey, ownership) == "equipped" then
					for otherKey, otherState in pairs(rowTicks) do if otherState == "worn" then rowTicks[otherKey] = nil end end
					rowTicks[pickKey] = "worn"
				end
			end
		end
	end
end

-- What older versions saved for the Leveling view, moved once. A piece added by its name is a pick; an untick says nothing any more. The enchants
-- of the old Enchants card go to the picks of the Enchants view, but for one that is on the worn piece. character: the saved
-- record of the plan's character, if any.
function Planner.MoveOldGearPicks(planSettings, character)
	for rowKey, added in pairs(planSettings.gearAdded or {}) do
		planSettings.gearTicks = planSettings.gearTicks or {}
		local rowTicks = planSettings.gearTicks[rowKey] or {}
		planSettings.gearTicks[rowKey] = rowTicks
		for itemID in pairs(added) do if rowTicks["item:" .. itemID] ~= false then rowTicks["item:" .. itemID] = true end end
	end
	for rowKey, rowTicks in pairs(planSettings.gearTicks or {}) do
		local listings = {}
		for pickKey, state in pairs(rowTicks) do
			-- "Any green of the Gorilla" is no pick any more; the listing chosen for it is.
			local level = pickKey:match("^any:(%d+):")
			for choiceKey, choice in pairs(level and state and planSettings.keptGear or {}) do
				local slot = choiceKey:match("^" .. level .. ":([^:]+):")
				if slot == rowKey:gsub("2$", "") and tostring(choice):find("^listing:") then listings[#listings + 1] = choice end
			end
			if level or state == false then rowTicks[pickKey] = nil end
		end
		for _, pickKey in ipairs(listings) do rowTicks[pickKey] = true end
	end
	local wornEnchantIDs = {}
	for _, worn in ipairs(character and character.equipment or {}) do
		wornEnchantIDs[Planner.gearRowKeyByInventorySlot[worn.slot] or ""] = Planner.LinkEnchantID(worn.link)
	end
	local choices = planSettings.gearEnchants or {}
	-- Older still: a choice per piece ("24:Wrist:6583").
	for pickKey, choice in pairs(planSettings.keptEnchants or {}) do
		local slot = pickKey:match("^%d+:([^:]+):")
		if slot and choice ~= "none" and choices[slot] == nil then choices[slot] = choice end
	end
	local isPicked = {}
	for _, pick in ipairs(planSettings.enchantShopPicks or {}) do isPicked[pick.key] = true end
	for slot, choice in pairs(choices) do
		local key = slot .. ":" .. choice
		-- A weapon in the off hand takes the one-hand enchants.
		if slot == "OffHand" and not Planner.EnchantEntry(key) and choices.MainHand ~= choice then key = "MainHand:" .. choice end
		local entry = Planner.EnchantEntry(key)
		-- The same one in both hands: two.
		if entry and not isPicked[key] and entry.option.enchantID ~= wornEnchantIDs[slot] then
			Planner.SetEnchantPickCount(planSettings, key, slot == "MainHand" and choices.OffHand == choice and 2 or 1)
		end
	end
	planSettings.gearAdded, planSettings.gearEnchants, planSettings.keptEnchants, planSettings.enchantSkips, planSettings.kitEnchants = nil, nil, nil, nil, nil
	if planSettings.window then planSettings.window.gearTimelineFrom, planSettings.window.gearEnchantView, planSettings.window.gearPlanKey = nil, nil, nil end
end

----------------------------------------------------------------------------------------------------
-- The market: per row and level the pieces for sale that no cheaper one beats, worked out in the background after each
-- change of a price. What is worth its cost, for any gold and any limit, is among them.
----------------------------------------------------------------------------------------------------
-- The finished one and the one being worked out: { upgrades, frontiers (row key to level to a list of { piece, price, rank, beatenBy }),
-- owned (row key to the pieces you have) }.
local market, marketJob

-- needed: how many must beat a piece before it goes: two rings are worn, so one stays until two are as good.
-- Whether a piece costs no more than another and is as good; of equal ones the first key.
local function beats(price, rank, piece, otherPrice, otherRank, other)
	return price <= otherPrice and rank >= otherRank and piece.isTwoHand == other.isTwoHand
		and (price < otherPrice or rank > otherRank or tostring(piece.key) < tostring(other.key))
end
local function addToFrontier(frontier, piece, price, rank, needed)
	local beatenBy = 0
	for _, other in ipairs(frontier) do
		if beats(other.price, other.rank, other.piece, price, rank, piece) then
			beatenBy = beatenBy + 1
			if beatenBy >= needed then return end
		end
	end
	for index = #frontier, 1, -1 do
		local other = frontier[index]
		if beats(price, rank, piece, other.price, other.rank, other.piece) then
			other.beatenBy = other.beatenBy + 1
			if other.beatenBy >= needed then table.remove(frontier, index) end
		end
	end
	frontier[#frontier + 1] = { piece = piece, price = price, rank = rank, beatenBy = beatenBy }
end

local function stepMarket()
	local job = marketJob
	if not job then return end
	if InCombatLockdown() then
		C_Timer.After(1, stepMarket)
		return
	end
	local upgrades, stopAt, steps = job.upgrades, debugprofilestop() + marketMs, 0
	while job.buckets[job.bucketAt] do
		local bucket = job.buckets[job.bucketAt]
		local piece = bucket.pieces[job.at]
		if piece then
			job.at = job.at + 1
			if Pieces.PlaceOf(upgrades, piece) then
				local owned = job.owned[bucket.row.key] or {}
				job.owned[bucket.row.key] = owned
				owned[#owned + 1] = piece
			else
				local price = Pieces.PriceOf(upgrades, piece)
				if price then addToFrontier(bucket.frontier, piece, price, bucket.row.slot == "Ranged" and piece.dps or piece.score, bucket.needed) end
			end
		else
			job.bucketAt, job.at = job.bucketAt + 1, 1
		end
		steps = steps + 1
		if steps % 10 == 0 and debugprofilestop() >= stopAt then
			C_Timer.After(0, stepMarket)
			return
		end
	end
	job.buckets = nil
	-- The first one shows at once: a redraw for listings alone waits up to 2 s at AH.
	local isFirst = not (market and market.upgrades.bands == job.upgrades.bands)
	market, marketJob = job, nil
	Planner.RequestRefresh(isFirst and "layout" or "listings")
end

-- The market of the pieces, or the last one for the same plan while the new one is worked out; nil before the first.
local function isSamePlan(upgrades, other)
	return other.bands == upgrades.bands and other.level == upgrades.level and Planner.GearPlanKey(other.plan) == Planner.GearPlanKey(upgrades.plan)
end
local function marketOf(upgrades)
	-- A running one for the same plan ends first: at AH new prices come faster than it is done.
	if not (market and market.upgrades == upgrades) and not (marketJob and isSamePlan(upgrades, marketJob.upgrades)) then
		local isRunning = marketJob ~= nil
		marketJob = { upgrades = upgrades, frontiers = {}, owned = {}, buckets = {}, bucketAt = 1, at = 1 }
		for _, row in ipairs(upgrades.rows) do
			local frontiers = {}
			marketJob.frontiers[row.key] = frontiers
			local isPaired = siblingRows[row.key] or upgrades.offHandWeaponLevel and (row.key == "MainHand" or row.key == "OffHand")
			for level, pieces in pairs(row.piecesByLevel) do
				frontiers[level] = {}
				marketJob.buckets[#marketJob.buckets + 1] = { row = row, pieces = pieces, frontier = frontiers[level], needed = isPaired and 2 or 1 }
			end
		end
		if not isRunning then C_Timer.After(0, stepMarket) end
	end
	return market and isSamePlan(upgrades, market.upgrades) and market or nil
end

----------------------------------------------------------------------------------------------------
-- The plan, level by level
----------------------------------------------------------------------------------------------------
-- The score of a piece at a level, also of one you put on levels before it.
local function scoreAt(upgrades, row, piece, level)
	if not piece then return 0 end
	local bandIndex = upgrades.bandByLevel[level]
	if piece == row.worn then return Pieces.WornScore(row, bandIndex, upgrades.weightsByBand) end
	upgrades.laterScores = upgrades.laterScores or {}
	local scores = upgrades.laterScores[piece]
	if not scores then
		scores = { [upgrades.bandByLevel[math.max(upgrades.level, piece.start)]] = piece.score }
		upgrades.laterScores[piece] = scores
	end
	if not scores[bandIndex] then
		local weights, score = upgrades.weightsByBand[bandIndex], nil
		if piece.scores then
			score = Planner.GearScoreAt(piece, bandIndex)
		elseif piece.stats then
			score = Planner.GearScore(piece.stats, weights) - (piece.dps or 0) * (weights.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0)
		else
			local suffixID = type(piece.key) == "string" and tonumber(piece.key:match(":(%d+)$")) or 0
			score = select(2, Planner.GearListingScore(piece.itemID, suffixID, upgrades.bands[bandIndex], upgrades.extras))
		end
		scores[bandIndex] = score or piece.score
	end
	return scores[bandIndex]
end
local function dpsAt(row, piece)
	if not piece then return 0 end
	if piece == row.worn then return dpsOf(piece) end
	return piece.dps or 0
end
local function isTwoHand(piece) return piece ~= nil and Planner.IsTwoHander(piece.itemID) end

-- What the off hand has on at a level by your own choice: a two-hander takes its place too.
local function offHandScore(leveling, level)
	local row = leveling.upgrades.rowByKey.OffHand
	local had = row.worn
	for _, pick in ipairs(leveling.picksByRow.OffHand or {}) do if pick.at <= level then had = pick.piece end end
	return scoreAt(leveling.upgrades, row, had, level)
end

-- How much better a piece is than another one of its row at a level.
function gainOver(leveling, row, piece, had, level)
	local hadScore = scoreAt(leveling.upgrades, row, had, level)
	if row.key == "MainHand" and piece.isTwoHand and not isTwoHand(had) then hadScore = hadScore + offHandScore(leveling, level) end
	return Pieces.GainOver(leveling.upgrades, row, piece, hadScore, dpsAt(row, had))
end

-- A row's steps: { piece, from, to, over, gain, state }. over: what you have on before it by your own choice (worn, picked or in your
-- bags, no good buy you did not take), gain: how much better it is than that. state: "worn", "picked", "got" (one you have, but do not wear)
-- or "buy" (a good buy). taken: the piece keys the other ring, trinket or hand has. mainSteps: for the off hand.
local function stepsOf(leveling, row, taken, mainSteps)
	local upgrades, level, last = leveling.upgrades, leveling.level, leveling.last
	local frontiers, money = leveling.market.frontiers[row.key] or {}, GetMoney()
	local limit = math.min(money, leveling.maxCopper or money)
	local isRanged = row.slot == "Ranged"
	-- had: what is on when every good buy is taken, so each one is worth it after the one before.
	local steps, had, chosen, isOpen = {}, row.worn, row.worn, row.worn ~= nil
	if isOpen then steps[1] = { piece = had, from = level, state = "worn" } end
	local function push(piece, at, state)
		local previous = steps[#steps]
		local step = { piece = piece, from = at, state = state, over = chosen, gain = gainOver(leveling, row, piece, chosen, at) }
		if state ~= "buy" then chosen = piece end
		if isOpen then
			if previous.from == at then steps[#steps] = nil else previous.to = at - 1 end
		end
		steps[#steps + 1] = step
		had, isOpen = piece, true
	end
	-- What is on by your own choice or in your bags, by level.
	local pickByLevel, ownedByLevel = {}, {}
	for _, pick in ipairs(leveling.picksByRow[row.key]) do pickByLevel[pick.at] = pickByLevel[pick.at] or pick end
	for _, piece in ipairs(leveling.market.owned[row.key] or {}) do
		local place, at = Pieces.PlaceOf(upgrades, piece), math.max(level, piece.start)
		local other = ownedByLevel[at]
		if place and place ~= "equipped" and not taken[piece.key] and (not other or dpsAt(row, piece) > dpsAt(row, other) or dpsAt(row, piece) == dpsAt(row, other) and piece.score > other.score) then
			ownedByLevel[at] = piece
		end
	end
	local function valueOf(entry, at)
		local value = (isRanged and entry.piece.dps and entry.piece.dps * leveling.dpsWeight or entry.piece.score) - entry.price * leveling.copperWeight
		if entry.piece.isTwoHand and not isTwoHand(had) then value = value - offHandScore(leveling, at) end
		return value
	end
	local function isAllowed(entry) return entry.price <= limit and not taken[entry.piece.key] and not Pieces.PlaceOf(upgrades, entry.piece) end
	-- The most value of a level's pieces that are more than a gain better.
	local function bestOf(at, minGain)
		local best, bestValue
		for _, entry in ipairs(frontiers[at] or {}) do
			if isAllowed(entry) then
				local value = valueOf(entry, at)
				if not best or value > bestValue then
					if gainOver(leveling, row, entry.piece, had, at) > minGain then best, bestValue = entry.piece, value end
				end
			end
		end
		return best, bestValue
	end
	local function buyNow()
		local best, value = bestOf(level, bestGain)
		if not best then return end
		-- A much better piece soon: no buy now.
		for at = level + 1, math.min(last, level + soonLevels) do
			for _, entry in ipairs(frontiers[at] or {}) do
				if isAllowed(entry) and valueOf(entry, at) > value and gainOver(leveling, row, entry.piece, best, at) >= soonGain then return end
			end
		end
		return best
	end
	local function buyLater(at)
		local best, value = bestOf(at, laterGain - 0.0001)
		if not best then return end
		local hadValue = math.max(scoreAt(upgrades, row, had, at), Pieces.WhiteScore(upgrades, row.slot, at))
		if isRanged and best.dps then hadValue = dpsAt(row, had) * leveling.dpsWeight end
		if value < hadValue * worthMore then return end
		for later = at + 1, math.min(last, at + laterLevels) do
			for _, entry in ipairs(frontiers[later] or {}) do
				if isAllowed(entry) and valueOf(entry, later) > value * laterWorthMore then return end
			end
		end
		return best
	end
	-- lastPush: the level of the last pick or buy. lastStep: what is on, also while a two-hander hides the off hand.
	-- isPickOverTwoHand: picked for a level with a two-hander on, so it shows all the same.
	local mainAt, lastPush, lastStep, isPickOverTwoHand = 1, nil, steps[1], false
	for at = level, last do
		while mainSteps and mainSteps[mainAt + 1] and mainSteps[mainAt + 1].from <= at do mainAt = mainAt + 1 end
		local isHidden = mainSteps ~= nil and mainSteps[mainAt] ~= nil and mainSteps[mainAt].from <= at and isTwoHand(mainSteps[mainAt].piece)
		local pick, owned = pickByLevel[at], ownedByLevel[at]
		local ownedGain = owned and not pick and gainOver(leveling, row, owned, had, at)
		if pick then
			push(pick.piece, at, pick.place and "got" or "picked")
			lastPush, isPickOverTwoHand = at, isHidden
		elseif ownedGain and ownedGain > listedGain and not isHidden then
			push(owned, at, "got")
		elseif isHidden then
			-- With a two-hander on, the off hand is empty, unless you picked a piece for it.
			if isOpen and not isPickOverTwoHand then
				if steps[#steps].from == at then steps[#steps] = nil else steps[#steps].to = at - 1 end
				isOpen = false
			end
		end
		if not pick and not isHidden then
			if not isOpen and had then
				-- It goes on again.
				steps[#steps + 1] = { piece = had, from = at, state = lastStep and lastStep.state or "worn", gain = lastStep and lastStep.gain, over = lastStep and lastStep.over }
				isOpen = true
			end
			local isPickSoon = false
			for later = at + 1, at + leveling.wornLevels - 1 do isPickSoon = isPickSoon or pickByLevel[later] ~= nil end
			if not isPickSoon and (at == level or at <= last - lastLevels and (not lastPush or at - lastPush >= leveling.wornLevels)) then
				local buy
				if at == level then buy = buyNow() else buy = buyLater(at) end
				if buy then
					push(buy, at, "buy")
					lastPush = at
				end
			end
		end
		if isOpen then lastStep = steps[#steps] end
	end
	if isOpen then steps[#steps].to = last end
	return steps
end

-- The weaker ring or trinket chooses first; the main hand before the off hand.
local function planRows(leveling)
	local upgrades, stepsByRow = leveling.upgrades, {}
	leveling.stepsByRow = stepsByRow
	local function fill(row, sibling, mainSteps)
		local taken = {}
		for _, pick in ipairs(sibling and leveling.picksByRow[sibling.key] or {}) do taken[pick.piece.key] = true end
		for _, step in ipairs(sibling and stepsByRow[sibling.key] or {}) do if step.piece.key then taken[step.piece.key] = true end end
		stepsByRow[row.key] = stepsOf(leveling, row, taken, mainSteps)
	end
	for _, row in ipairs(upgrades.rows) do
		local sibling = upgrades.rowByKey[siblingRows[row.key]]
		if row.key == "OffHand" then
			fill(row, upgrades.rowByKey.MainHand, stepsByRow.MainHand)
		elseif row.key == "MainHand" then
			fill(row, upgrades.rowByKey.OffHand)
		elseif not sibling then
			fill(row)
		elseif row.key == row.slot then
			local isSiblingWeaker = scoreAt(upgrades, sibling, sibling.worn, leveling.level) < scoreAt(upgrades, row, row.worn, leveling.level)
			fill(isSiblingWeaker and sibling or row, isSiblingWeaker and row or sibling)
			fill(isSiblingWeaker and row or sibling, isSiblingWeaker and sibling or row)
		end
	end
end

-- The level to shop up to: the gold handle's (windowState.gearLevel).
function Planner.GearShopLevel(plan)
	local last = Planner.lastGearLevel
	return math.max(math.min(plan.level, last), math.min(last, Planner.WindowState().gearLevel or plan.level + shoppedLevels))
end

-- The plan of the levels to come: { upgrades, plan, level, last, ticks, picksByRow, stepsByRow }. Kept until the pieces, the market, a pick,
-- your gold, the limit (maxCopper, or nil) or the levels shown (to) change. isReady false: still being worked out. Nil without a gear plan.
local kept
function Planner.GearLeveling(plan, maxCopper, to)
	local upgrades = Planner.GearLevelingPieces(plan)
	if not upgrades then return nil end
	-- After a level up the pieces of the old level wait for the new ones.
	local shownMarket = upgrades.isReady and upgrades.level == math.min(plan.level, Planner.lastGearLevel) and marketOf(upgrades)
	if not shownMarket then return { upgrades = upgrades, plan = plan, isReady = false } end
	local worn = to - upgrades.level > wideRange and wornLevelsWide or wornLevels
	local key = table.concat({ Planner.planVersion, GetMoney(), tostring(maxCopper), worn }, ":")
	if kept and kept.upgrades == upgrades and kept.market == shownMarket and kept.key == key then return kept end
	kept = { upgrades = upgrades, market = shownMarket, key = key, plan = plan, level = upgrades.level, last = upgrades.to, maxCopper = maxCopper, wornLevels = worn,
		ticks = ticksOf(plan), picksByRow = {}, offers = {}, offersByRow = {}, isReady = true }
	kept.copperWeight, kept.dpsWeight = Pieces.BuyWeights(upgrades)
	for _, row in ipairs(upgrades.rows) do kept.picksByRow[row.key] = picksOf(kept, row) end
	planRows(kept)
	return kept
end

----------------------------------------------------------------------------------------------------
-- What the view shows of it
----------------------------------------------------------------------------------------------------
-- A piece as the view shows it (Planner.GearRowOffers), with its gain over the plan and whether it is picked.
local function offerOf(leveling, row, piece, gain)
	local offer = Pieces.OfferOf(leveling.upgrades, row, piece, gain)
	offer.gain, offer.isPicked = gain, leveling.pickedKeys[row.key .. ":" .. tostring(piece.key)] == true
	return offer
end
local function notePickedKeys(leveling)
	if leveling.pickedKeys then return end
	leveling.pickedKeys = {}
	for rowKey, picks in pairs(leveling.picksByRow) do
		for _, pick in ipairs(picks) do leveling.pickedKeys[rowKey .. ":" .. tostring(pick.piece.key)] = true end
	end
end

-- The offer of a step (nil for the worn piece).
function Planner.GearStepOffer(leveling, row, step)
	if step.state == "worn" then return nil end
	notePickedKeys(leveling)
	step.offer = step.offer or offerOf(leveling, row, step.piece, step.gain)
	return step.offer
end

-- What a row has on at a level by your own choice.
local function chosenAt(leveling, row, level)
	local had = row.worn
	for _, step in ipairs(leveling.stepsByRow[row.key]) do if step.from <= level and step.state ~= "buy" then had = step.piece end end
	return had
end

-- The pieces of one level of a row against the plan, kept: { better (offers), weaker ({ piece, gain }) }.
local function levelOffers(leveling, row, at, had)
	local byLevel = leveling.offersByRow[row.key]
	if not byLevel then
		byLevel = {}
		leveling.offersByRow[row.key] = byLevel
	end
	if byLevel[at] then return byLevel[at] end
	local kept = { better = {}, weaker = {} }
	byLevel[at] = kept
	local upgrades, limit, stepByKey, seenKeys, seenOwnIDs = leveling.upgrades, leveling.maxCopper, {}, {}, {}
	local siblingKey = siblingRows[row.key] or row.key == "OffHand" and "MainHand" or row.key == "MainHand" and "OffHand"
	for _, step in ipairs(leveling.stepsByRow[row.key]) do
		if step.piece.key and step.state ~= "worn" and not stepByKey[step.piece.key] then stepByKey[step.piece.key] = step end
	end
	local function add(piece)
		local isPicked = leveling.pickedKeys[row.key .. ":" .. tostring(piece.key)]
		local place = Pieces.PlaceOf(upgrades, piece)
		-- On you, or picked for the other ring.
		if place == "equipped" or siblingKey and not isPicked and leveling.pickedKeys[siblingKey .. ":" .. tostring(piece.key)] then return end
		if not place and not isPicked then
			local price, kind = Pieces.PriceOf(upgrades, piece)
			if kind ~= "buy" and kind ~= "craft" or limit and price and price > limit then return end
		end
		-- A pick against the one before it.
		local step = stepByKey[piece.key]
		local before = had
		if step then before = step.over end
		local gain = gainOver(leveling, row, piece, before, at)
		if gain > listedGain or isPicked then
			kept.better[#kept.better + 1] = offerOf(leveling, row, piece, gain)
		else
			kept.weaker[#kept.weaker + 1] = { piece = piece, gain = gain }
		end
	end
	for _, piece in ipairs(row.piecesByLevel[at] or {}) do
		seenKeys[piece.key] = true
		if piece.place then seenOwnIDs[piece.itemID] = true end
		add(piece)
	end
	-- A pick no list has any more. One in your bags is listed as yours.
	for _, pick in ipairs(leveling.picksByRow[row.key]) do
		if pick.at == at and not seenKeys[pick.piece.key] and not (pick.place and seenOwnIDs[pick.piece.itemID]) then add(pick.piece) end
	end
	return kept
end

-- Every piece for sale of a row up to a level, against what you have on at that level by your own choice, a pick against
-- the one before it. better: a list of offers, picks and pieces you have too. weaker: { piece, gain } of
-- the rest; Planner.GearWeakerOffers makes them offers.
function Planner.GearLevelingOffers(leveling, row, to)
	local kept = leveling.offers[row.key]
	if kept and kept.to == to then return kept end
	notePickedKeys(leveling)
	kept = { to = to, better = {}, weaker = {} }
	leveling.offers[row.key] = kept
	for at = leveling.level, to do
		local ofLevel = levelOffers(leveling, row, at, chosenAt(leveling, row, at))
		for _, offer in ipairs(ofLevel.better) do kept.better[#kept.better + 1] = offer end
		for _, entry in ipairs(ofLevel.weaker) do kept.weaker[#kept.weaker + 1] = entry end
	end
	return kept
end
function Planner.GearWeakerOffers(leveling, row, offers)
	if not offers.weakerOffers then
		offers.weakerOffers = {}
		for index, entry in ipairs(offers.weaker) do offers.weakerOffers[index] = offerOf(leveling, row, entry.piece, entry.gain) end
	end
	return offers.weakerOffers
end

-- The off hand shows while a one-hander is on at some level, or it holds something.
function Planner.IsGearRowShown(leveling, row)
	if row.key ~= "OffHand" or #leveling.stepsByRow.OffHand > 0 then return true end
	local hasMainHand = false
	for _, step in ipairs(leveling.stepsByRow.MainHand) do
		hasMainHand = true
		if not isTwoHand(step.piece) then return true end
	end
	return not hasMainHand
end

-- For sale at AH now or later, or a craft.
local function isShopped(offer) return offer.kind == nil or offer.kind == "buy" or offer.kind == "craft" end

-- The picks up to a level for the shopping list and the bar: { offers (by level, then the biggest upgrade; what you have last), toBuy, got
-- (their counts), rows (Planner.GearShoppingRows of what is still to get, nil without picks) }.
function Planner.GearLevelingShopping(leveling, to)
	-- The bags count for what a craft still takes.
	if leveling.shopping and leveling.shopping.to == to and leveling.shopping.ownership == leveling.upgrades.ownership then return leveling.shopping end
	notePickedKeys(leveling)
	local upgrades, shopping = leveling.upgrades, { to = to, ownership = leveling.upgrades.ownership, offers = {}, toBuy = 0, got = 0 }
	leveling.shopping = shopping
	for _, row in ipairs(upgrades.rows) do
		for _, pick in ipairs(leveling.picksByRow[row.key]) do
			if pick.at <= to then
				local gain
				for _, step in ipairs(leveling.stepsByRow[row.key]) do if step.piece == pick.piece then gain = gain or step.gain end end
				local offer = offerOf(leveling, row, pick.piece, gain or gainOver(leveling, row, pick.piece, chosenAt(leveling, row, pick.at), pick.at))
				shopping.offers[#shopping.offers + 1] = offer
				-- A quest, drop or vendor piece picked in an older version is nothing to buy.
				if pick.place then shopping.got = shopping.got + 1 elseif isShopped(offer) then shopping.toBuy = shopping.toBuy + 1 end
			end
		end
	end
	table.sort(shopping.offers, function(left, right)
		if (left.place ~= nil) ~= (right.place ~= nil) then return left.place == nil end
		if left.start ~= right.start then return left.start < right.start end
		if left.gain ~= right.gain then return left.gain > right.gain end
		return tostring(left.key) .. left.rowKey < tostring(right.key) .. right.rowKey
	end)
	if not shopping.offers[1] then return shopping end
	-- The bar buys what you can wear now first, the biggest upgrade first.
	local entries, buyOrder = {}, { unpack(shopping.offers) }
	table.sort(buyOrder, function(left, right)
		local leftAt, rightAt = math.max(leveling.level, left.start), math.max(leveling.level, right.start)
		if leftAt ~= rightAt then return leftAt < rightAt end
		if left.gain ~= right.gain then return left.gain > right.gain end
		return tostring(left.key) .. left.rowKey < tostring(right.key) .. right.rowKey
	end)
	for _, offer in ipairs(buyOrder) do
		-- One AH has none of now waits for the next price.
		if not offer.place and (offer.kind == "buy" or offer.kind == "craft") then
			local option = { key = pickKeyOf(offer.key), kind = "alt", itemID = offer.itemID, itemKey = offer.itemKey, suffix = offer.listingSuffix, entry = offer.planItem,
				source = offer.source, price = offer.price, isCraft = offer.kind == "craft", isSold = offer.kind == "buy" }
			entries[#entries + 1] = { item = option, slot = { chosen = option, shown = option } }
		end
	end
	shopping.rows = {}
	for _, row in ipairs(Planner.GearShoppingRows({ isRange = true, entries = entries }, upgrades.ownership, upgrades.favor)) do
		-- Favor is no gold: the craft's tooltip has it.
		if row.section ~= "favor" then shopping.rows[#shopping.rows + 1] = row end
	end
	return shopping
end

-- The good buys up to a level that "Pick" takes: { rowKey, piece }. By the price now known: the market can be a moment behind.
function Planner.GearGoodBuys(leveling, to)
	local buys, limit = {}, math.min(GetMoney(), leveling.maxCopper or math.huge)
	for _, row in ipairs(leveling.upgrades.rows) do
		local seen = {}
		for _, step in ipairs(leveling.stepsByRow[row.key]) do
			local price = step.state == "buy" and step.from <= to and not seen[step.piece] and Pieces.PriceOf(leveling.upgrades, step.piece)
			seen[step.piece] = true
			if price and price <= limit then buys[#buys + 1] = { rowKey = row.key, piece = step.piece } end
		end
	end
	return buys
end

-- What Check AH searches: the picks, the good buys and the plan's pieces that beat them, what the crafts take, and each slot's greens and blues of
-- any suffix (Planner.GearCheckRequests).
function Planner.GearLevelingRequests(leveling, to)
	local upgrades, itemIDs, browsedRows, exampleBySlot = leveling.upgrades, {}, {}, {}
	for _, band in ipairs(upgrades.bands) do
		for _, item in ipairs(band.items) do exampleBySlot[item.slot] = exampleBySlot[item.slot] or item end
	end
	local function add(offer)
		if offer.place or not isShopped(offer) then return end
		if offer.kind ~= "craft" then itemIDs[#itemIDs + 1] = offer.itemID end
		for _, itemID in ipairs(offer.craft and Pieces.CraftItemIDs(offer.craft) or {}) do itemIDs[#itemIDs + 1] = itemID end
		if offer.kind == "craft" and Planner.IsSoldAtAuction(offer.itemID, offer.source) then itemIDs[#itemIDs + 1] = offer.itemID end
	end
	for _, offer in ipairs(Planner.GearLevelingShopping(leveling, to).offers) do add(offer) end
	for _, row in ipairs(upgrades.rows) do
		for _, step in ipairs(leveling.stepsByRow[row.key]) do if step.state == "buy" and step.from <= to then add(Planner.GearStepOffer(leveling, row, step)) end end
		-- Also the ones without a price yet: nothing else finds a trinket.
		for at = leveling.level, to do
			local had = chosenAt(leveling, row, at)
			for _, piece in ipairs(row.piecesByLevel[at] or {}) do
				if piece.item and gainOver(leveling, row, piece, had, at) > listedGain then add(offerOf(leveling, row, piece, gainOver(leveling, row, piece, had, at))) end
			end
		end
		if Planner.IsGearRowShown(leveling, row) then browsedRows[#browsedRows + 1] = { item = exampleBySlot[row.slot] } end
	end
	return Planner.GearCheckRequests({ isRange = true, entries = {} }, upgrades.ownership, nil,
		{ itemIDs = itemIDs, rows = browsedRows, wearLevel = to, from = math.max(1, leveling.level - 9), to = to })
end

----------------------------------------------------------------------------------------------------
-- The player's clicks
----------------------------------------------------------------------------------------------------
local function savePicks(leveling, change)
	local planSettings = Planner.PlanSettings(Planner.GearPlanKey(leveling.plan))
	planSettings.gearTicks = planSettings.gearTicks or {}
	change(function(rowKey)
		planSettings.gearTicks[rowKey] = planSettings.gearTicks[rowKey] or {}
		return planSettings.gearTicks[rowKey]
	end)
	Planner.planVersion = Planner.planVersion + 1
	-- The sell marks keep what you picked.
	Planner.RequestRefresh("plan")
end

-- Puts a piece on the plan or takes it off. A piece goes on in place of the one picked for the same level, unless you have that one.
function Planner.ToggleGearPick(leveling, offer)
	local pickKey = pickKeyOf(offer.key)
	savePicks(leveling, function(ticksOfRow)
		local ticks = ticksOfRow(offer.rowKey)
		if isToGet(ticks[pickKey]) and offer.isPicked then
			ticks[pickKey] = nil
			return
		end
		local at = math.max(leveling.level, offer.start)
		for _, pick in ipairs(leveling.picksByRow[offer.rowKey]) do
			if pick.at == at and not pick.place then ticks[pickKeyOf(pick.piece.key)] = nil end
		end
		ticks[pickKey] = leveling.level
	end)
end
function Planner.PickGoodGearBuys(leveling, to)
	savePicks(leveling, function(ticksOfRow)
		for _, buy in ipairs(Planner.GearGoodBuys(leveling, to)) do ticksOfRow(buy.rowKey)[pickKeyOf(buy.piece.key)] = leveling.level end
	end)
end
-- Every pick you do not have yet, of all levels.
function Planner.ClearGearPicks(leveling)
	savePicks(leveling, function(ticksOfRow)
		for rowKey, picks in pairs(leveling.picksByRow) do
			for _, pick in ipairs(picks) do if not pick.place then ticksOfRow(rowKey)[pickKeyOf(pick.piece.key)] = nil end end
		end
	end)
end
