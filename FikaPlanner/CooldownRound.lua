-- One round of the account's cooldowns, a step at a time: sell the crafts, buy the reagents, take them from the mail or the bank, send them to
-- the crafters, send the crafts back to your AH character. Says what the next step is where you stand and does it at a click.
-- No frames here: the cooldown pop-up (ReadyNotice.lua) shows the step.

local _, Planner = ...

-- What the cooldowns of a character make, by item id; of every character without a record.
local function craftItemIDs(record)
	local itemIDs = {}
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		if not record or (record.cooldowns and record.cooldowns[tracked.key]) then
			if tracked.makes then itemIDs[tracked.makes.itemID] = true end
			for _, item in ipairs(tracked.yields and tracked.yields.items or {}) do itemIDs[item.itemID] = true end
			for _, itemID in ipairs(tracked.otherItemIDs or {}) do itemIDs[itemID] = true end
			local spellIDs = {}
			for _, spellID in ipairs(tracked.spellIDs or {}) do spellIDs[spellID] = true end
			for _, recipe in ipairs(Planner.recipes[tracked.profession or ""] or {}) do
				if spellIDs[recipe.spellID] and recipe.itemID then itemIDs[recipe.itemID] = true end
			end
		end
	end
	return itemIDs
end

-- An empty slot in a plain bag (a profession bag takes only its own kind), or nil.
function Planner.EmptyBagSlot()
	for bag = 0, NUM_BAG_SLOTS do
		local _, bagFamily = C_Container.GetContainerNumFreeSlots(bag)
		if (bagFamily or 0) == 0 then
			for slot = 1, C_Container.GetContainerNumSlots(bag) do
				if not C_Container.GetContainerItemInfo(bag, slot) then return bag, slot end
			end
		end
	end
end

-- Room for a taken stack: a plain bag, or the reagent bag, which holds all of these.
local function hasBagRoom()
	if Planner.EmptyBagSlot() then return true end
	local bag = NUM_BAG_SLOTS + 1
	for slot = 1, C_Container.GetContainerNumSlots(bag) do
		if not C_Container.GetContainerItemInfo(bag, slot) then return true end
	end
	return false
end

-- The reagents the bags still miss, item id to count: what the character's cooldowns take (for your AH character also what the crafters
-- miss) and what its ready crafts need. ownGuides: Planner.CooldownGuide of each of those.
local function missingReagents(ownGuides)
	local wanted, missing, inBags = {}, {}, Planner.CountBagItems()
	for itemID, count in pairs(Planner.CooldownNeeds(UnitGUID("player"))) do wanted[itemID] = count end
	for _, guide in ipairs(ownGuides) do
		for _, step in ipairs(guide.steps) do
			if step.kind == "item" then wanted[step.itemID] = math.max(wanted[step.itemID] or 0, step.need) end
		end
	end
	for itemID, count in pairs(wanted) do
		if count > (inBags[itemID] or 0) then missing[itemID] = count - (inBags[itemID] or 0) end
	end
	return missing
end

-- The attachments to take for these counts (item id to count), never cash on delivery: { mailIndex, attachmentIndex, itemID,
-- count, sender }. isFromCharacters: only from your own characters' letters.
local function mailStacks(wanted, isFromCharacters)
	local left, stacks = {}, {}
	for itemID, count in pairs(wanted) do left[itemID] = count end
	for mailIndex = 1, (GetInboxNumItems()) do
		local _, _, sender, _, _, codAmount, _, itemCount = GetInboxHeaderInfo(mailIndex)
		if (codAmount or 0) == 0 and itemCount and itemCount > 0 and (not isFromCharacters or Planner.SenderCharacter(sender)) then
			for attachmentIndex = 1, ATTACHMENTS_MAX_RECEIVE do
				local _, itemID, _, count = GetInboxItem(mailIndex, attachmentIndex)
				if itemID and (left[itemID] or 0) > 0 then
					left[itemID] = left[itemID] - (count or 1)
					stacks[#stacks + 1] = { mailIndex = mailIndex, attachmentIndex = attachmentIndex, itemID = itemID, count = count or 1, sender = sender }
				end
			end
		end
	end
	return stacks
end

-- The same from the open bank: { bag, slot, itemID, count }. The bank bags are the ones Planner.CollectBank reads.
local function bankStacks(wanted)
	local left, stacks = {}, {}
	for itemID, count in pairs(wanted) do left[itemID] = count end
	local bags = { -1 }
	for bag = NUM_BAG_SLOTS + 2, NUM_BAG_SLOTS + 2 + (NUM_BANKBAGSLOTS or 7) do bags[#bags + 1] = bag end
	for _, bag in ipairs(bags) do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and (left[info.itemID] or 0) > 0 then
				left[info.itemID] = left[info.itemID] - info.stackCount
				stacks[#stacks + 1] = { bag = bag, slot = slot, itemID = info.itemID, count = info.stackCount }
			end
		end
	end
	return stacks
end

local function addItem(items, itemID, count)
	for _, item in ipairs(items) do
		if item.itemID == itemID then
			item.count = item.count + count
			return
		end
	end
	items[#items + 1] = { itemID = itemID, count = count }
end

-- The stacks as letters, one per sender: { name, classFile, items }. A sender that is not one of your characters (AH) has no
-- class.
local function lettersOf(stacks)
	local letters, bySender = {}, {}
	for _, stack in ipairs(stacks) do
		local letter = bySender[stack.sender or ""]
		if not letter then
			local _, guid = Planner.SenderCharacter(stack.sender)
			local record = guid and FikaPlannerDB.characters[guid]
			letter = { name = record and Planner.CharacterName(record) or stack.sender or "", classFile = record and record.class, items = {} }
			bySender[stack.sender or ""], letters[#letters + 1] = letter, letter
		end
		addItem(letter.items, stack.itemID, stack.count)
	end
	for _, letter in ipairs(letters) do table.sort(letter.items, function(left, right) return left.itemID < right.itemID end) end
	return letters
end

local function ownLetter(items)
	return { name = Planner.PlayerFullName(), classFile = select(2, UnitClass("player")), items = items }
end

-- How many of count go into this many slots of a letter, and the slots they take: the biggest stacks first and one split, as
-- stackToAttach picks them.
local function fitSlots(itemID, count, slots)
	local stacks, fitted, used = {}, 0, 0
	for bag = 0, NUM_BAG_SLOTS + 1 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID == itemID and not info.isBound then stacks[#stacks + 1] = info.stackCount end
		end
	end
	table.sort(stacks, function(left, right) return left > right end)
	for _, stack in ipairs(stacks) do
		if used < slots and stack <= count - fitted then fitted, used = fitted + stack, used + 1 end
	end
	if fitted < count and used < slots then fitted, used = count, used + 1 end
	return fitted, used
end

local function isFittingLetter(items)
	local free = ATTACHMENTS_MAX_SEND
	for _, item in ipairs(items) do
		local fitted, used = fitSlots(item.itemID, item.count, free)
		if fitted < item.count then return false end
		free = free - used
	end
	return true
end

-- The letters your AH character can send now: the whole crafts its bags hold beside its own needs, soonest cooldown first, as
-- many as one letter takes.
local function lettersInBags(supply)
	local left, letters, byGUID, bound = {}, {}, {}, Planner.CountBoundBagItems()
	for itemID, count in pairs(Planner.CountBagItems()) do left[itemID] = count - math.max(bound[itemID] or 0, supply.ownNeeds[itemID] or 0) end
	for _, craft in ipairs(supply.wholeCrafts) do
		local isInBags = true
		for _, reagent in ipairs(craft.missing) do isInBags = isInBags and (left[reagent.itemID] or 0) >= reagent.count end
		if isInBags then
			local letter, items = byGUID[craft.guid], {}
			for _, item in ipairs(letter and letter.items or {}) do addItem(items, item.itemID, item.count) end
			for _, reagent in ipairs(craft.missing) do addItem(items, reagent.itemID, reagent.count) end
			if isFittingLetter(items) then
				if not letter then
					letter = { guid = craft.guid, name = craft.name, classFile = craft.classFile, subject = "Reagents" }
					byGUID[craft.guid], letters[#letters + 1] = letter, letter
				end
				letter.items = items
				for _, reagent in ipairs(craft.missing) do left[reagent.itemID] = left[reagent.itemID] - reagent.count end
			end
		end
	end
	return letters
end

-- What this crafter made and nothing of its own keeps (a plan, a set, an enchant, you, a ready craft), as a letter to your AH
-- character, or nil. More than one letter takes goes with the next one.
local function craftsLetter(buyerGUID, ownGuides)
	local ownGUID = UnitGUID("player")
	local record = FikaPlannerDB.characters[buyerGUID]
	if buyerGUID == ownGUID or not record then return nil end
	local inBags, bound, kept, items = Planner.CountBagItems(), Planner.CountBoundBagItems(), Planner.KeptCounts(), {}
	local forReadyCrafts, itemIDs, freeSlots = {}, {}, ATTACHMENTS_MAX_SEND
	for _, guide in ipairs(ownGuides) do
		for _, step in ipairs(guide.steps) do
			if step.kind == "item" then forReadyCrafts[step.itemID] = (forReadyCrafts[step.itemID] or 0) + step.need end
		end
	end
	for itemID in pairs(craftItemIDs(Planner.CharacterRecord())) do itemIDs[#itemIDs + 1] = itemID end
	table.sort(itemIDs)
	for _, itemID in ipairs(itemIDs) do
		local count = (inBags[itemID] or 0) - math.max(bound[itemID] or 0, kept[itemID] or 0, forReadyCrafts[itemID] or 0)
		if count > 0 and freeSlots > 0 and not Planner.KeepReason(itemID) then
			local fitted, used = fitSlots(itemID, count, freeSlots)
			items[#items + 1], freeSlots = { itemID = itemID, count = fitted }, freeSlots - used
		end
	end
	if not items[1] then return nil end
	return { guid = buyerGUID, name = Planner.CharacterName(record), classFile = record.class, items = items, subject = "Crafts" }
end

-- Mail goes to a full name on this realm only: a first name alone can be somebody else, and so can the name here of a character
-- on another realm.
local function sendStep(kind, title, letters)
	local best
	for index, letter in ipairs(letters) do
		local record = FikaPlannerDB.characters[letter.guid]
		if not record.fullName or record.fullName == record.name then
			letter.blocker, letter.blockerText = "Log in on " .. letter.name .. " once", "Its last name is not saved yet."
		elseif record.realm and record.realm ~= GetRealmName() then
			letter.blocker = letter.name .. " is on another realm"
		end
		if not letter.blocker then best = best or index end
	end
	table.insert(letters, 1, table.remove(letters, best or 1))
	return { kind = kind, title = title, label = "Send to " .. letters[1].name, letters = letters, blocker = letters[1].blocker, blockerText = letters[1].blockerText }
end

-- Your crafts for sale in the AH character's bags, with Selling's prices, counts and rules (Planner.SellingRows): { kind = "sell", rows, label, price, blocker }, the
-- first row is next. Nil when none is to post. Until AH answered what one costs the button waits, at most checkSeconds a visit; then a
-- click asks.
local checkSeconds = 10
local checkVisit, checkUntil
-- What this visit asked by itself, by item id.
local askedItemIDs = {}

-- The shown step's crafts without a price: each asked once a visit, also with the planner closed or the AH watch off.
function Planner.ReadCraftPrices(rows)
	if InCombatLockdown() or Planner.IsAuctionBusy() then return end
	for _, row in ipairs(rows) do
		if row.rowAction == "check" and not row.isChecking and not askedItemIDs[row.itemID] then
			askedItemIDs[row.itemID] = true
			Planner.CheckSellingItem(row.itemID)
		end
	end
end

local function sellStep()
	local crafts, toPost, toCheck, isPosting = craftItemIDs(), {}, {}, false
	for _, row in ipairs(Planner.SellingRows().rows) do
		if crafts[row.itemID] then
			if row.isPending then
				-- Without pending AH took it, and the row only waits for the list of your auctions.
				if row.pending and row.pending.kind == "post" then isPosting, toPost[#toPost + 1] = true, row end
			elseif row.nextKind == "post" and row.postCount > 0 then
				toPost[#toPost + 1] = row
			elseif row.rowAction == "check" and (row.perPost ~= 0 or row.isOverridden) then
				toCheck[#toCheck + 1] = row
			end
		end
	end
	if checkVisit ~= Planner.auctionVisit then
		checkVisit, checkUntil, askedItemIDs = Planner.auctionVisit, GetTime() + checkSeconds, {}
		C_Timer.After(checkSeconds, function() Planner.RequestRefresh("sellingAction") end)
	end
	local step = { kind = "sell", title = "Sell crafts" }
	if toPost[1] then
		-- One AH turned down goes after the others, then a post on its way: it leaves when AH answered.
		local function rank(row) return row.isPending and 3 or row.isFailed and 2 or 1 end
		table.sort(toPost, function(left, right)
			if rank(left) ~= rank(right) then return rank(left) < rank(right) end
			return left.itemID < right.itemID
		end)
		local nextRow = toPost[1]
		step.rows, step.isFailed = toPost, rank(nextRow) == 2
		for _, row in ipairs(toCheck) do toPost[#toPost + 1] = row end
		if isPosting then
			step.label, step.blocker = "Posting", "Posting"
		else
			step.label, step.price, step.blocker = "Post " .. nextRow.postCount .. " " .. nextRow.name .. " at", nextRow.postPrice, Planner.PostBlocker()
		end
	elseif toCheck[1] then
		step.rows, step.label = toCheck, "Get the price of " .. toCheck[1].name
		if toCheck[1].isChecking or GetTime() < checkUntil then step.label, step.blocker = "Reading prices", "Reading prices" end
	else
		return nil
	end
	return step
end

-- The next step where you stand, or nil: { kind, title, label, letters (the first one is next), blocker, blockerText }. kind:
-- "sell" (sellStep), "readPrices" (before the visit's first Buy), "buy" (with supply and item: what Planner.CooldownBuyStep
-- returned), "takeReagents", "takeBank", "takeCrafts",
-- "sendReagents" or "sendCrafts". A step that is blocked waits for one that is not. hasOwnBuy: one of your own ready crafts has a Buy.
function Planner.CooldownRoundStep(ownGuides, hasOwnBuy)
	if InCombatLockdown() then return nil end
	local isAtMail, isAtBank = Planner.isMailboxOpen, Planner.isBankOpen
	if not (isAtMail or isAtBank or Planner.isAuctionHouseOpen) then return nil end
	local supply = Planner.CooldownSupply(time())
	local isBuyer = supply.buyerGUID == UnitGUID("player")
	if Planner.isAuctionHouseOpen then
		-- Selling first: its gold pays for the reagents, and what came back is out of the bags.
		local sell = isBuyer and sellStep() or nil
		-- Read while you sell: the prices say which craft to buy for, and whether one pays again.
		local needsPrices = isBuyer and supply.isMissingReagents or hasOwnBuy
		if needsPrices then Planner.RefreshCooldownPrices() end
		-- A post AH turned down does not hold back the Buy.
		if sell and not sell.isFailed then return sell end
		if needsPrices and not Planner.AreCooldownPricesRead() then return { kind = "readPrices", title = "Buy reagents" } end
		if not (isBuyer and supply.items[1]) then return sell end
		local item, total = Planner.CooldownBuyStep(supply)
		return item and { kind = "buy", title = "Buy reagents", supply = supply, item = item, total = total } or sell
	end
	local steps = {}
	local function addTake(kind, title, label, letters)
		if letters[1] then
			steps[#steps + 1] = { kind = kind, title = title, label = label, letters = letters, blocker = not hasBagRoom() and "Your bags are full" or nil }
		end
	end
	if isAtMail then
		addTake("takeReagents", "Reagents in the mail", "Take reagents", lettersOf(mailStacks(missingReagents(ownGuides))))
		if isBuyer then
			local wanted = {}
			for itemID in pairs(craftItemIDs()) do wanted[itemID] = math.huge end
			addTake("takeCrafts", "Crafts in the mail", "Take crafts", lettersOf(mailStacks(wanted, true)))
			local letters = lettersInBags(supply)
			if letters[1] then steps[#steps + 1] = sendStep("sendReagents", "Send reagents", letters) end
		else
			local letter = craftsLetter(supply.buyerGUID, ownGuides)
			if letter then steps[#steps + 1] = sendStep("sendCrafts", "Send crafts", { letter }) end
		end
	else
		local items = {}
		for _, stack in ipairs(bankStacks(missingReagents(ownGuides))) do addItem(items, stack.itemID, stack.count) end
		if items[1] then addTake("takeBank", "Reagents in the bank", "Take reagents", { ownLetter(items) }) end
	end
	for _, step in ipairs(steps) do
		if not step.blocker then return step end
	end
	return steps[1]
end

-- The step a click started, one at a time: { label }. The pop-up holds still until it is over.
local run
local tickSeconds = 0.15

function Planner.CooldownRunLabel() return run and run.label end

local function endRun(message)
	if run.isLetter then ClearCursor() end
	run = nil
	if message then Planner.Print(message) end
	Planner.bagsVersion = Planner.bagsVersion + 1
	if not InCombatLockdown() then Planner.CheckReadyCooldowns() end
	Planner.RequestRefresh("bags")
end

-- Calls tick now and then every tickSeconds until it says it is over, its place closes, the pop-up goes or a fight starts. One server answer
-- at a time: tick returns "wait" until the last one is in, for at most maxWaits ticks.
local maxWaits = 33
local function startRun(label, placeFlag, tick, isLetter)
	local thisRun = { label = label, isLetter = isLetter }
	run = thisRun
	local waits = 0
	local function step()
		if run ~= thisRun then return end
		if InCombatLockdown() or not Planner[placeFlag] or not (Planner.isReadyToastShown or Planner.IsReadyToastSmall()) then
			endRun()
			return
		end
		local state, message = tick(thisRun)
		waits = state == "wait" and waits + 1 or 0
		if state == "over" or waits > maxWaits then
			endRun(message)
			return
		end
		C_Timer.After(tickSeconds, step)
	end
	step()
	if run == thisRun then Planner.CheckReadyCooldowns() end
end

-- Takes the stacks one by one. findStacks(left): what is still to take, read fresh each time, since a mail that is empty
-- leaves the inbox and moves the ones after it. isTaken: the last one is out.
local function takeAll(placeFlag, left, findStacks, take)
	local isTaken
	startRun("Taking", placeFlag, function()
		if isTaken and not isTaken() then return "wait" end
		local stack = findStacks(left)[1]
		if not stack or not hasBagRoom() then return "over" end
		left[stack.itemID] = left[stack.itemID] - stack.count
		isTaken = take(stack)
	end)
end

local function countAttachments()
	local total = 0
	for mailIndex = 1, (GetInboxNumItems()) do total = total + (select(8, GetInboxHeaderInfo(mailIndex)) or 0) end
	return total
end

local function takeFromMail(left, isFromCharacters)
	takeAll("isMailboxOpen", left, function(wanted) return mailStacks(wanted, isFromCharacters) end, function(stack)
		local before, inBags = countAttachments(), C_Item.GetItemCount(stack.itemID)
		TakeInboxItem(stack.mailIndex, stack.attachmentIndex)
		local waits = 0
		-- The inbox and the bags answer one after the other: counted between them, the item is in neither. In a full inbox the
		-- next mail fills the place, so its count can stay the same: a second is enough then.
		return function()
			waits = waits + 1
			return C_Item.GetItemCount(stack.itemID) > inBags and (countAttachments() ~= before or waits > 7)
				and not (C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending())
		end
	end)
end

-- A bank slot used away from the bank does nothing, and a bag slot would use the item: the run ends when the bank closes.
local function takeFromBank(left)
	takeAll("isBankOpen", left, bankStacks, function(stack)
		if not InCombatLockdown() then C_Container.UseContainerItem(stack.bag, stack.slot) end
		return function()
			local info = C_Container.GetContainerItemInfo(stack.bag, stack.slot)
			return not (info and info.itemID == stack.itemID)
		end
	end)
end

-- What Send Mail holds: item id to count, and its first free slot.
local function readSendMail()
	local counts, freeSlot = {}, nil
	for index = 1, ATTACHMENTS_MAX_SEND do
		local _, itemID, _, count = GetSendMailItem(index)
		if itemID then counts[itemID] = (counts[itemID] or 0) + (count or 1) else freeSlot = freeSlot or index end
	end
	return counts, freeSlot
end

-- The bag stack to put in a letter or a trade next for this count: a whole one, the biggest that fits, else the smallest
-- one to split. Never a soulbound one.
function Planner.FindBagStack(itemID, count)
	local whole, toSplit
	for bag = 0, NUM_BAG_SLOTS + 1 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID == itemID and not info.isLocked and not info.isBound then
				local stack = { bag = bag, slot = slot, count = info.stackCount }
				if stack.count <= count then
					if not whole or stack.count > whole.count then whole = stack end
				elseif not toSplit or stack.count < toSplit.count then
					toSplit = stack
				end
			end
		end
	end
	return whole, toSplit
end

-- Fills Send Mail with the letter, one stack at a time (faster pickups lose items), and sends it. The part of a stack goes
-- through an empty bag slot. A letter that is filled already is sent in the click itself, so when the game takes SendMail
-- only from a click, the second click sends it.
local function sendLetter(letter)
	if not (SendMailFrame and MailFrame:IsShown()) or CursorHasItem() or Planner.IsAttachingMail() then return end
	if not SendMailFrame:IsShown() then MailFrameTab_OnClick(nil, 2) end
	local wanted = {}
	for _, item in ipairs(letter.items) do wanted[item.itemID] = item.count end
	-- What it holds beyond the letter: none of that is ours to send.
	local function hasOtherItems(attached)
		for itemID, count in pairs(attached) do if count > (wanted[itemID] or 0) then return true end end
		return false
	end
	local attached, writtenName = readSendMail(), SendMailNameEditBox:GetText() or ""
	local isEmpty = next(attached) == nil and writtenName == "" and (SendMailBodyEditBox:GetText() or "") == ""
	if not isEmpty and (writtenName ~= letter.name or hasOtherItems(attached)) then
		Planner.Print("Send Mail holds another letter. Send it or empty it first.")
		return
	end
	SendMailNameEditBox:SetText(letter.name)
	SendMailSubjectEditBox:SetText(letter.subject)
	local isDone
	startRun("Sending", "isMailboxOpen", function(thisRun)
		if thisRun.isSent ~= nil then
			if not thisRun.isSent then return "over", "the mail was not sent." end
			-- The sent stacks leave the bags a moment after the answer.
			for _, item in ipairs(letter.items) do
				if C_Item.GetItemCount(item.itemID) > thisRun.countsAfter[item.itemID] then return "wait" end
			end
			-- After a letter the game puts the cursor in the name field, where the movement keys would type.
			SendMailNameEditBox:ClearFocus()
			return "over"
		end
		if thisRun.countsAfter then return "wait", "no answer from the mailbox. Click Send again." end
		if not SendMailFrame:IsShown() then return "over", "Send Mail was closed, nothing was sent." end
		if isDone and not isDone() then return "wait", "the letter is not complete. Click Send again." end
		local attached, freeSlot = readSendMail()
		for _, item in ipairs(letter.items) do
			local count = item.count - (attached[item.itemID] or 0)
			if count > 0 then
				local whole, toSplit = Planner.FindBagStack(item.itemID, count)
				if InCombatLockdown() or not (whole or toSplit) or not freeSlot then return "over", "the letter is not complete, nothing was sent." end
				ClearCursor()
				if whole then
					C_Container.PickupContainerItem(whole.bag, whole.slot)
					ClickSendMailItemButton(freeSlot)
					isDone = function() return GetSendMailItem(freeSlot) ~= nil end
				else
					local bag, slot = Planner.EmptyBagSlot()
					if not bag then return "over", "no free bag slot to split a stack in." end
					C_Container.SplitContainerItem(toSplit.bag, toSplit.slot, count)
					C_Container.PickupContainerItem(bag, slot)
					isDone = function()
						local info = C_Container.GetContainerItemInfo(bag, slot)
						return info ~= nil and not info.isLocked
					end
				end
				return
			end
		end
		if hasOtherItems(attached) then return "over", "Send Mail holds other items, nothing was sent." end
		thisRun.countsAfter = {}
		for _, item in ipairs(letter.items) do thisRun.countsAfter[item.itemID] = C_Item.GetItemCount(item.itemID) - item.count end
		-- Gold the player typed in Send Mail never goes with it.
		SetSendMailCOD(0)
		SetSendMailMoney(0)
		SendMail(letter.name, letter.subject, "")
	end, true)
end

-- MAIL_SEND_SUCCESS or MAIL_FAILED: the answer to the letter on its way out.
function Planner.CooldownMailAnswered(isSent)
	if run and run.countsAfter then run.isSent = isSent end
end

local function isSameStep(shown, now)
	if not now or now.kind ~= shown.kind or now.label ~= shown.label or now.blocker then return false end
	local shownItems, items = shown.letters[1].items, now.letters[1].items
	if #shownItems ~= #items then return false end
	for index, item in ipairs(items) do
		if item.itemID ~= shownItems[index].itemID or item.count ~= shownItems[index].count then return false end
	end
	return true
end

-- The click on the step's button, for every kind but "buy".
function Planner.DoCooldownRoundStep(step, ownGuides)
	if InCombatLockdown() or run or step.blocker then return end
	if step.kind == "sell" then
		-- Posting is Selling's own click: it checks the price and count shown here again.
		local row = step.rows[1]
		Planner.DoSellingNext(row.itemID, { row.rowAction, row.postPrice, row.postCount })
		Planner.CheckReadyCooldowns()
		return
	end
	-- The bags, what you keep or the AH character can have changed since it was drawn: then the click only draws the new step.
	local stepNow = Planner.CooldownRoundStep(ownGuides)
	if not isSameStep(step, stepNow) then
		Planner.CheckReadyCooldowns()
		return
	end
	if step.kind == "takeReagents" then
		takeFromMail(missingReagents(ownGuides))
	elseif step.kind == "takeCrafts" then
		local wanted = {}
		for itemID in pairs(craftItemIDs()) do wanted[itemID] = math.huge end
		takeFromMail(wanted, true)
	elseif step.kind == "takeBank" then
		takeFromBank(missingReagents(ownGuides))
	else
		sendLetter(step.letters[1])
	end
end
