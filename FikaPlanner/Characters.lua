-- The data of the Characters and Cooldowns tabs: gold, craft cooldowns and items of every saved character. No frames here, so the
-- offline test can run all of it.

local _, Planner = ...

-- Every big transmute shares one cooldown, so they are one entry. toolItemID is named in the tooltip only when the
-- character has none. makes: what the item's use makes, for its profit. otherItemIDs: made by transmutes the recipe data misses
-- (Air to Fire, Earth to Water, Elemental Fire).
Planner.trackedCooldowns = {
	{ key = "transmute", name = "Transmute", spellIDs = { 17187, 1317279, 17559, 17560, 17561, 17562, 17563, 17564, 17565, 17566, 25146, 22430 },
		profession = "Alchemy", skill = 275, toolItemID = 9149, cooldownText = "47 h · essence 23 h", note = "one shared cooldown",
		hours = 23, hoursBySpellID = { [17187] = 47, [1317279] = 47, [25146] = 10 / 60, [22430] = 2 }, iconItemID = 12360, otherItemIDs = { 7078, 7080, 7068 } },
	{ key = "mooncloth", name = "Mooncloth", spellIDs = { 18560 }, profession = "Tailoring", skill = 230, cooldownText = "95 h", hours = 95,
		iconItemID = 14342, needsMoonwell = true },
	{ key = "saltShaker", name = "Salt Shaker", itemID = 15846, useSpellID = 19566, profession = "Leatherworking", skill = 250, cooldownText = "71 h", hours = 71,
		makes = { name = "Refined Deeprock Salt", itemID = 15409, reagents = { { itemID = 8150, name = "Deeprock Salt", count = 1 } } },
		note = "engineers make it", iconItemID = 15846 },
	-- Yields only with both primaries and all three secondaries at 300. The game says "a random Elemental Essence";
	-- which ones is not known, so these six are a guess.
	{ key = "dedicatedStudy", name = "Dedicated Study", spellIDs = { 1225469 }, cooldownText = "23 h", hours = 23,
		note = "Legacy perk · +1 skill in the lowest profession", yields = { min = 2, max = 4, noun = "essences", items = {
			{ itemID = 7082, name = "Essence of Air" }, { itemID = 12803, name = "Living Essence" }, { itemID = 7078, name = "Essence of Fire" },
			{ itemID = 12808, name = "Essence of Undeath" }, { itemID = 7076, name = "Essence of Earth" }, { itemID = 7080, name = "Essence of Water" } } } },
	{ key = "essenceOfInnovation", name = "Essence of Innovation", spellIDs = { 1225470 }, cooldownText = "23 h", hours = 23 },
}

-- Every craft with a cooldown: the tracked ones, and Iron to Gold and Mithril to Truesilver (1 h, not tracked).
Planner.cooldownSpells = { [11479] = true, [11480] = true }
for _, tracked in ipairs(Planner.trackedCooldowns) do
	for _, spellID in ipairs(tracked.spellIDs or {}) do Planner.cooldownSpells[spellID] = true end
end

-- A cooldown's icon wherever it stands for the cooldown, not for the one craft picked for it.
function Planner.CooldownIcon(tracked)
	return tracked.iconItemID and C_Item.GetItemIconByID(tracked.iconItemID) or C_Spell.GetSpellTexture(tracked.spellIDs[1])
end

-- Pix Xizzix's weekly in Booty Bay. Which quest is up this week is not known, so a turn-in of any counts.
Planner.weekly = { questIDs = { 96076, 96075 }, name = "Weekly", title = "Booty Bay weekly", icon = "Interface\\Icons\\INV_Misc_Bag_10" }
-- The weekly is ready all week and due in the last 2 days before the reset.
local weeklyDueSeconds = 2 * 86400
local maxLevel = 60

-- Data older than this many days shows in amber.
Planner.oldDataDays = 2

-- GetTime counts from the computer's start, so only clock time holds after a restart. A cooldown from before the last
-- start comes back laps of the 32-bit ms clock (49.7 days) late; it can never have more left than its duration.
local clockLap = 2 ^ 32 / 1000
function Planner.CooldownEndTime(startTime, duration, now, clockNow)
	if not (startTime and duration) or startTime <= 0 or duration <= 2 then return nil end
	local secondsLeft = startTime + duration - now
	while secondsLeft > duration + 1 do secondsLeft = secondsLeft - clockLap end
	if secondsLeft <= 0 then return nil end
	return math.floor(clockNow + secondsLeft + 0.5)
end

-- In a dungeon or raid the game can make cooldowns secret even out of combat: a secret value cannot be compared.
-- Only a positive answer counts: outside the profession window the call may give nothing, and then the spell cooldown
-- answers.
local function recipeSecondsLeft(spellID)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown) then return nil end
	local isFine, secondsLeft = pcall(C_TradeSkillUI.GetRecipeCooldown, spellID)
	if isFine and type(secondsLeft) == "number" and not Fika.IsSecret(secondsLeft) and secondsLeft > 0 then return secondsLeft end
	return nil
end

-- Spells from the spellbook; recipes also from the profession window, saved when it was open.
local function isSpellKnown(record, spellID)
	return C_SpellBook.IsSpellKnown(spellID) or (IsPlayerSpell and IsPlayerSpell(spellID)) or (record.knownRecipes and record.knownRecipes[spellID]) or false
end

-- A cooldown that ran out keeps its end time, so its end is announced once. The API can briefly answer nothing for a
-- running cooldown, so a saved end still to come is kept. Any secret cooldown: nil, nothing read, the saved ends stay.
-- A dropped profession drops its craft cooldown, though its old recipes stay saved. The Salt Shaker is an item: it
-- counts without Leatherworking.
function Planner.ReadCooldowns(record, now, clockNow)
	local cooldowns, ranks = {}, {}
	for _, profession in ipairs(Planner.ReadProfessions()) do ranks[profession.name] = profession.rank end
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		-- The skill alone shows a cooldown: a Salt Shaker or a recipe can come later.
		local hasCraft, endTime = tracked.skill ~= nil and (ranks[tracked.profession] or 0) >= tracked.skill, nil
		local savedEndTime = record.cooldowns and record.cooldowns[tracked.key]
		if tracked.itemID then
			-- The item's cooldown is the character's: a Salt Shaker sent to an alt leaves it running here.
			local startTime, duration = C_Container.GetItemCooldown(tracked.itemID)
			if Fika.IsSecret(startTime, duration) then return nil end
			endTime = Planner.CooldownEndTime(startTime, duration, now, clockNow)
			hasCraft = hasCraft or endTime ~= nil or (savedEndTime or 0) > clockNow
		elseif not tracked.profession or ranks[tracked.profession] then
			for _, spellID in ipairs(tracked.spellIDs) do
				local info = C_Spell.GetSpellCooldown(spellID)
				if info and Fika.IsSecret(info.startTime, info.duration) then return nil end
				local spellEndTime = info and Planner.CooldownEndTime(info.startTime, info.duration, now, clockNow)
				local recipeSeconds = recipeSecondsLeft(spellID)
				if recipeSeconds then spellEndTime = math.floor(clockNow + recipeSeconds + 0.5) end
				if spellEndTime or isSpellKnown(record, spellID) then
					hasCraft = true
					if spellEndTime and spellEndTime > (endTime or 0) then endTime = spellEndTime end
				end
			end
		end
		if hasCraft then
			cooldowns[tracked.key] = endTime or (savedEndTime and savedEndTime > clockNow and savedEndTime) or math.min(savedEndTime or 0, clockNow)
		end
	end
	return cooldowns
end

-- Cooldowns are secret in combat, and can be in an instance: then nothing is saved, and the next read after it saves.
function Planner.SaveCooldowns()
	if InCombatLockdown() then return false end
	local record = Planner.CharacterRecord()
	local cooldowns = Planner.ReadCooldowns(record, GetTime(), time())
	if not cooldowns then return false end
	local isChanged = false
	-- time() is whole seconds and GetTime() is not, so the same end reads a second apart: only a bigger move counts.
	for key, endTime in pairs(cooldowns) do
		local savedEnd = (record.cooldowns or {})[key]
		isChanged = isChanged or savedEnd == nil or math.abs(savedEnd - endTime) > 2
	end
	for key in pairs(record.cooldowns or {}) do isChanged = isChanged or cooldowns[key] == nil end
	record.cooldowns = cooldowns
	local earningKeys, professionByName = {}, {}
	for _, known in ipairs(Planner.ReadProfessions()) do
		if known.isPrimary then professionByName[known.name] = known end
	end
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		if cooldowns[tracked.key] and Planner.CooldownCanEarn(tracked, record, professionByName[tracked.profession or ""]) then
			earningKeys[#earningKeys + 1] = tracked.key
		end
	end
	if UnitLevel("player") >= 60 then earningKeys[#earningKeys + 1] = "weekly" end
	Planner.NoteEarningCooldowns(record, earningKeys, time())
	return isChanged
end

-- Kept for good: the recipe data never changes.
local recipesBySpell = {}
-- The three secondaries, with an icon for one not learned.
Planner.secondaryProfessions = {
	{ name = "Cooking", skillLine = 185, icon = "Interface\\Icons\\INV_Misc_Food_15" },
	{ name = "First Aid", skillLine = 129, icon = "Interface\\Icons\\Spell_Holy_SealOfSacrifice" },
	{ name = "Fishing", skillLine = 356, icon = "Interface\\Icons\\Trade_Fishing" },
}
local secondaryProfessions = Planner.secondaryProfessions
local maxSkill = 300

local function isOwnRecord(record) return record == FikaPlannerDB.characters[UnitGUID("player")] end

local function professionsOf(record) return isOwnRecord(record) and Planner.ReadProfessions() or record.professions or {} end

local function ownsItem(record, itemID)
	if isOwnRecord(record) then return C_Item.GetItemCount(itemID, true) > 0 end
	return (Planner.ItemCounts(record.bags)[itemID] or 0) + (Planner.ItemCounts(record.bank)[itemID] or 0) > 0
end

-- Both primaries and the three secondaries, for Dedicated Study: no essences until all five are at 300.
local function essenceSkillRows(professions)
	local skillRows, isAllMaxed, primaryCount = {}, true, 0
	for _, known in ipairs(professions) do
		if known.isPrimary then
			primaryCount = primaryCount + 1
			skillRows[#skillRows + 1] = { icon = known.icon, name = known.name, skill = known.rank }
		end
	end
	for _ = primaryCount + 1, 2 do skillRows[#skillRows + 1] = { name = "Second profession" } end
	for _, secondary in ipairs(secondaryProfessions) do
		local row = { icon = secondary.icon, name = secondary.name }
		for _, known in ipairs(professions) do
			if known.skillLine == secondary.skillLine then row.icon, row.skill = known.icon or secondary.icon, known.rank end
		end
		skillRows[#skillRows + 1] = row
	end
	for _, row in ipairs(skillRows) do isAllMaxed = isAllMaxed and (row.skill or 0) >= maxSkill end
	return skillRows, isAllMaxed
end

-- Whether a cooldown counts in Profit / day: its skill, its tool, and for Dedicated Study all five at 300. The
-- profit chart's gained and lost icons use the same check, so the icon and the profit move on the same day.
function Planner.CooldownCanEarn(tracked, record, profession)
	-- A profession the character dropped earns nothing, also with its old recipes or a cooldown still running.
	if tracked.skill and (not profession or profession.rank < tracked.skill) then return false end
	if tracked.toolItemID and not ownsItem(record, tracked.toolItemID) then return false end
	if tracked.yields then return (select(2, essenceSkillRows(professionsOf(record)))) end
	return true
end

-- A cooldown craft takes one or two of a reagent: a lowest price newer than the listings counts, not the older price for
-- buying many. A price too low for the rest of the listings is put right once the craft is on the shopping list.
function Planner.CooldownReagentPrice(reagent)
	local lowest = Planner.IsLowestPriceNewer(reagent.itemID) and Planner.IsBoughtAtAuction(reagent) and Planner.ItemAuctionPrice(reagent.itemID)
	if not lowest then return Planner.ReagentPrice(reagent) end
	return math.min(lowest, reagent.vendor and Planner.VendorPrice(reagent.itemID) or lowest)
end

function Planner.CooldownTooltip(tracked, record, profession, clockNow)
	local Style = Planner.Style
	local professionKey = tracked.profession or ""
	local bySpell = recipesBySpell[professionKey]
	if not bySpell then
		bySpell = {}
		for _, candidate in ipairs(Planner.recipes[professionKey] or {}) do
			bySpell[candidate.spellID] = bySpell[candidate.spellID] or {}
			table.insert(bySpell[candidate.spellID], candidate)
		end
		recipesBySpell[professionKey] = bySpell
	end
	-- Each transmute has its own source, so every one is listed.
	local recipes = {}
	for _, spellID in ipairs(tracked.spellIDs or {}) do
		for _, candidate in ipairs(bySpell[spellID] or {}) do recipes[#recipes + 1] = candidate end
	end
	local function isKnown(spellID)
		return (record.knownRecipes and record.knownRecipes[spellID]) or (isOwnRecord(record) and C_SpellBook.IsSpellKnown(spellID)) or false
	end
	local endTime = record.cooldowns and record.cooldowns[tracked.key]
	local canEarn = Planner.CooldownCanEarn(tracked, record, profession)
	local subParts = {}
	if endTime and endTime > clockNow then
		subParts[#subParts + 1] = "Ready " .. Style.Colorize("text", Planner.ClockText(endTime, clockNow))
	elseif endTime and endTime > 0 then
		subParts[#subParts + 1] = "Ready since " .. Planner.ClockText(endTime, clockNow)
	end
	if profession and profession.rank < tracked.skill then subParts[#subParts + 1] = "Skill " .. tracked.skill end
	if tracked.toolItemID then
		if not ownsItem(record, tracked.toolItemID) then subParts[#subParts + 1] = Style.Colorize("amber", "No " .. recipes[1].needs) end
	elseif recipes[1] and recipes[1].needs then
		subParts[#subParts + 1] = recipes[1].needs
	end
	if tracked.note then subParts[#subParts + 1] = tracked.note end
	local tooltip = { title = tracked.name, cooldown = tracked.cooldownText, sub = table.concat(subParts, " · "), sections = {} }
	-- Never the pattern or the tool: those are bought once for many crafts.
	local function craftProfit(recipe)
		local sale = Planner.SaleValue(recipe.itemID)
		if not sale then return nil end
		for _, reagent in ipairs(recipe.reagents or {}) do
			local price = Planner.CooldownReagentPrice(reagent)
			if not price then return nil end
			sale = sale - price * reagent.count
		end
		return sale
	end
	local hoursBySpellID = tracked.hoursBySpellID or {}
	local knownRows, vendorRows, auctionRows = {}, {}, {}
	for _, recipe in ipairs(recipes) do
		local row = { icon = C_Item.GetItemIconByID(recipe.itemID), name = (recipe.name:gsub("^Transmute: ", "")), profit = craftProfit(recipe),
			hours = hoursBySpellID[recipe.spellID] or tracked.hours, spellID = recipe.spellID, itemID = recipe.itemID }
		if isKnown(recipe.spellID) then
			knownRows[#knownRows + 1] = row
		elseif recipe.learn == "ah" then
			local price = Planner.ItemAuctionPrice(recipe.patternItemID)
			row.where = "AH pattern · " .. (price and Planner.Style.GoldText(price) or "no price")
			auctionRows[#auctionRows + 1] = row
		else
			-- "Alchemist Pestlezugg, Gadgetzan, Tanaris 50.9 27.0" -> "Alchemist Pestlezugg, Gadgetzan".
			row.where = recipe.where:gsub(" [%d%.]+ [%d%.]+$", ""):match("^([^,]+,?[^,]*)")
				.. (recipe.cost and (" · " .. Planner.Style.GoldText(recipe.cost)) or "")
			vendorRows[#vendorRows + 1] = row
		end
	end
	local function perHour(row) return row.profit and row.profit / row.hours or -math.huge end
	local function byProfitPerHour(left, right) return perHour(left) > perHour(right) end
	for _, section in ipairs({ { "KNOWN", knownRows }, { "VENDOR", vendorRows }, { "AH PATTERN", auctionRows } }) do
		table.sort(section[2], byProfitPerHour)
		if #section[2] > 0 then table.insert(tooltip.sections, { caption = section[1], rows = section[2] }) end
	end
	local makesRow
	if tracked.makes then
		local row = { icon = C_Item.GetItemIconByID(tracked.makes.itemID), name = tracked.makes.name, profit = craftProfit(tracked.makes), hours = tracked.hours,
			itemID = tracked.makes.itemID }
		if endTime == nil then
			local price = Planner.ItemAuctionPrice(tracked.itemID)
			row.where = tracked.name .. " · AH " .. (price and Planner.Style.GoldText(price) or "no price")
		else
			makesRow = row
		end
		table.insert(tooltip.sections, { caption = "CRAFT", rows = { row } })
	end
	for _, section in ipairs(tooltip.sections) do
		for _, row in ipairs(section.rows) do
			if row.hours and row.profit and (not tooltip.best or row.profit / row.hours > tooltip.best.high / tooltip.best.hours) then
				tooltip.best = { low = row.profit, high = row.profit, hours = row.hours }
			end
		end
	end
	-- Only known crafts count for the day, and only ones that pay: nobody makes one at a loss.
	local function notePerDay(copper, row)
		if canEarn and copper > 0 and copper > (tooltip.perDay and tooltip.perDay.copper or 0) then
			tooltip.perDay = { copper = copper, icon = row.icon, name = row.name, spellID = row.spellID, itemID = row.itemID,
				profit = row.profit, hours = row.hours }
		end
	end
	for _, row in ipairs(knownRows) do
		if row.profit then notePerDay(row.profit * 24 / row.hours, row) end
	end
	if makesRow and makesRow.profit then notePerDay(makesRow.profit * 24 / makesRow.hours, makesRow) end
	local yields = tracked.yields
	if yields then
		local rows, lowest, highest = {}, nil, nil
		for _, item in ipairs(yields.items) do
			local each = Planner.SaleValue(item.itemID)
			rows[#rows + 1] = { icon = C_Item.GetItemIconByID(item.itemID), name = item.name, each = each, hours = tracked.hours, min = yields.min, max = yields.max }
			if each then lowest, highest = math.min(lowest or each, each), math.max(highest or each, each) end
		end
		table.sort(rows, function(left, right) return (left.each or -1) > (right.each or -1) end)
		local skillRows, isAllMaxed = essenceSkillRows(professionsOf(record))
		if not isAllMaxed then table.insert(tooltip.sections, { caption = "ESSENCES AT 300 IN ALL 5", head = "Skill", rows = skillRows }) end
		local priced, sum = 0, 0
		for _, row in ipairs(rows) do
			if row.each then priced, sum = priced + 1, sum + row.each end
		end
		local averagePerDay = priced > 0 and sum / priced * (yields.min + yields.max) / 2 * 24 / tracked.hours
		if averagePerDay then rows[#rows + 1] = { name = "Average", each = sum / priced, averagePerDay = averagePerDay } end
		table.insert(tooltip.sections, { caption = (isAllMaxed and "" or "THEN ") .. yields.min .. " TO " .. yields.max .. " OF ONE", head = "Each · per day", rows = rows })
		if lowest then tooltip.best = { low = lowest * yields.min, high = highest * yields.max, hours = tracked.hours } end
		if canEarn and averagePerDay and endTime ~= nil then
			tooltip.perDay = { copper = averagePerDay,
				icon = C_Spell.GetSpellTexture(tracked.spellIDs[1]), name = yields.min .. " to " .. yields.max .. " essences" }
		end
	end
	return tooltip
end

function Planner.ShowCooldownTooltip(owner, tooltip)
	local Style = Planner.Style
	local dim, text, gold = Style.color.textDim, Style.color.text, Style.color.gold
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	-- characterTitle (Planner.CharacterTitle): whose cooldown it is, first and biggest.
	if tooltip.characterTitle then
		GameTooltip:AddLine(tooltip.characterTitle, 1, 1, 1)
		Style.SetTooltipLineSize(Style.size.heading)
	end
	GameTooltip:AddDoubleLine(tooltip.title, tooltip.cooldown or " ", 1, 1, 1, dim[1], dim[2], dim[3])
	if tooltip.characterTitle then Style.SetTooltipLineSize(Style.size.body) end
	if tooltip.sub ~= "" then GameTooltip:AddLine(tooltip.sub, dim[1], dim[2], dim[3]) end
	local hasProfitHead = false
	for _, section in ipairs(tooltip.sections) do
		GameTooltip:AddLine(" ")
		-- The first section of crafts heads the profit column.
		local isCraftSection = section.rows[1].hours ~= nil and not section.head
		local head = section.head or (isCraftSection and not hasProfitHead and "Per craft · per day") or " "
		GameTooltip:AddDoubleLine(section.caption, head, gold[1], gold[2], gold[3], dim[1], dim[2], dim[3])
		hasProfitHead = hasProfitHead or isCraftSection
		for _, row in ipairs(section.rows) do
			local iconText = row.icon and ("|T" .. row.icon .. ":18:18|t ") or ""
			local rightText = " "
			if row.count then
				rightText = tostring(row.count)
			elseif row.averagePerDay then
				rightText = Style.GoldText(row.each) .. "   " .. Style.GoldText(row.averagePerDay, "profit")
			elseif section.head == "Skill" then
				rightText = row.skill and row.skill >= maxSkill and tostring(row.skill) or Style.Colorize("amber", row.skill and tostring(row.skill) or "–")
			elseif row.min and row.each == nil then
				rightText = Style.Colorize("amber", "no price")
			elseif row.min then
				rightText = Style.GoldText(row.each) .. "   "
					.. Planner.ProfitRangeText(row.each * row.min * 24 / row.hours, row.each * row.max * 24 / row.hours)
			elseif row.hours and row.profit == nil then
				rightText = Style.Colorize("amber", "no price")
			elseif row.hours then
				rightText = Style.GoldText(row.profit, "profit") .. "   " .. Style.GoldText(row.profit * 24 / row.hours, "profit")
			end
			GameTooltip:AddDoubleLine(iconText .. row.name, rightText, text[1], text[2], text[3], text[1], text[2], text[3])
			if row.where then GameTooltip:AddLine("      " .. row.where, dim[1], dim[2], dim[3]) end
		end
	end
	Planner.Style.ShowTooltip()
end

-- "+0.04g", or "+0.02g to +0.38g" for a range.
function Planner.ProfitRangeText(low, high)
	local text = Planner.Style.GoldText(low, "profit")
	if Planner.Style.GoldText(high) ~= Planner.Style.GoldText(low) then text = text .. " to " .. Planner.Style.GoldText(high, "profit") end
	return text
end

-- A quest from last week turned in now counts for this week. Skipped on a client without these calls.
function Planner.SaveWeekly()
	local isQuestDone = C_QuestLog.IsQuestFlaggedCompleted
	local secondsUntilReset = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
	if not (isQuestDone and secondsUntilReset) then return end
	-- The reset call can answer nothing for a moment: then the saved weekly stays.
	local secondsLeft = secondsUntilReset()
	if not secondsLeft then return end
	local record = Planner.CharacterRecord()
	record.weeklyDoneUntil = nil
	for _, questID in ipairs(Planner.weekly.questIDs) do
		if isQuestDone(questID) then record.weeklyDoneUntil = time() + secondsLeft end
	end
end

-- Some old records hold a table here.
function Planner.WeeklyDoneUntil(record, clockNow)
	local doneUntil = record.weeklyDoneUntil
	return type(doneUntil) == "number" and doneUntil > clockNow and doneUntil or nil
end

function Planner.WeeklyTooltip(doneUntil, clockNow)
	local sub = "Pix Xizzix"
	if doneUntil then sub = "Done until " .. Planner.Style.Colorize("text", Planner.ClockText(doneUntil, clockNow)) .. " · " .. sub end
	return { title = Planner.weekly.title, cooldown = "Level 60", sub = sub, sections = {
		{ caption = "REWARD", rows = { { name = "Undermine Satchel", where = "A vendor item worth 10g to 100g" } } },
	} }
end

-- Only while the mailbox is open. A COD mail asks for its money, so it brings none.
function Planner.CollectMail()
	local counts, mailMoney, inbox = {}, 0, {}
	local shownCount, totalCount = GetInboxNumItems()
	for mailIndex = 1, shownCount do
		local _, _, sender, _, money, codAmount, daysLeft, itemCount = GetInboxHeaderInfo(mailIndex)
		if (codAmount or 0) == 0 then mailMoney = mailMoney + (money or 0) end
		if itemCount and itemCount > 0 then
			-- A mail is kept 30 days.
			local mail = { sender = sender, sentAt = time() - (30 - (daysLeft or 30)) * 86400, counts = {} }
			inbox[#inbox + 1] = mail
			for attachmentIndex = 1, ATTACHMENTS_MAX_RECEIVE do
				local _, itemID, _, count = GetInboxItem(mailIndex, attachmentIndex)
				if itemID then
					counts[itemID] = (counts[itemID] or 0) + (count or 1)
					mail.counts[itemID] = (mail.counts[itemID] or 0) + (count or 1)
				end
			end
		end
	end
	local mail = {}
	for itemID, count in pairs(counts) do mail[#mail + 1] = { id = itemID, count = count } end
	local record = Planner.CharacterRecord()
	record.mail, record.mailMoney, record.mailSavedAt = mail, mailMoney, date("!%Y-%m-%dT%H:%M:%SZ")
	Planner.SettleSentMail(inbox, shownCount >= (totalCount or shownCount))
end

-- By calendar day, like Planner.DaysAgoText.
function Planner.DaysAgo(isoTime)
	local text = Planner.DaysAgoText(isoTime)
	return text == "today" and 0 or text == "yesterday" and 1 or tonumber(text:match("^(%d+)"))
end

function Planner.IsOldData(isoTime)
	return isoTime ~= nil and Planner.DaysAgo(isoTime) >= Planner.oldDataDays
end

-- "2d 6h", "14h 20m", "5m".
function Planner.DurationText(seconds)
	local minutes = math.max(1, math.ceil(seconds / 60))
	local days, hours = math.floor(minutes / 1440), math.floor(minutes / 60) % 24
	if days > 0 then return hours > 0 and (days .. "d " .. hours .. "h") or (days .. "d") end
	if hours > 0 then return minutes % 60 > 0 and (hours .. "h " .. minutes % 60 .. "m") or (hours .. "h") end
	return minutes .. "m"
end

-- "Mon 04:12" for a clock time in the next or last 6 days, else "12 Nov".
function Planner.ClockText(clockTime, clockNow)
	if math.abs(clockTime - clockNow) < 6 * 86400 then return date("%a %H:%M", clockTime) end
	return tonumber(date("%d", clockTime)) .. date(" %b", clockTime)
end

-- Every character on the account: this one first, then the others as Planner.OtherCharacters sorts them.
function Planner.AccountCharacters()
	local characters = { { guid = UnitGUID("player"), record = Planner.CharacterRecord(), isYou = true } }
	for _, other in ipairs(Planner.OtherCharacters()) do
		characters[#characters + 1] = { guid = other.guid, record = other.character }
	end
	return characters
end

-- Clears what is saved for a character: the game never tells an addon that one was deleted. The craft history and the
-- profit of past days stay: they are sums of the account.
function Planner.RemoveCharacter(guid)
	local db = FikaPlannerDB
	local settings, record = db.settings, db.characters[guid]
	if not record or guid == UnitGUID("player") then return end
	local isPlanned = Planner.PlanSettings().characterGUID == guid
	if Planner.SavedCharacterGUID(db.mailRecipient) == guid then db.mailRecipient, db.planMailRecipient = nil, nil end
	db.characters[guid], settings.plans[guid] = nil, nil
	settings.neverSellItemIDs[guid], settings.unlockedItemIDs[guid] = nil, nil
	for _, planSettings in pairs(settings.plans) do
		if planSettings.characterGUID == guid then planSettings.characterGUID = nil end
	end
	for index, orderGUID in ipairs(settings.characterOrder or {}) do
		if orderGUID == guid then
			table.remove(settings.characterOrder, index)
			break
		end
	end
	if settings.foldedCharacters then
		settings.foldedCharacters[guid] = nil
		if not next(settings.foldedCharacters) then settings.foldedCharacters, settings.isFoldedOpen = nil, nil end
	end
	for _, tracked in ipairs(Planner.trackedCooldowns) do settings.announcedCooldowns[guid .. ":" .. tracked.key] = nil end
	db.sentMail[guid] = nil
	if settings.auctionCharacterGUID == guid then settings.auctionCharacterGUID = nil end
	for _, tracked in ipairs(Planner.trackedCooldowns) do settings.cooldownsBoughtAhead[guid .. ":" .. tracked.key] = nil end
	if db.countDisenchanting then db.countDisenchanting[guid] = nil end
	Planner.ForgetProfitChanges(record)
	Planner.ForgetFavorites(guid)
	Planner.ForgetAuctions(guid)
	Planner.ResetCharacterCrafts()
	-- Fika HUD's own choices of the character (Reminder.lua).
	for _, field in ipairs({ "reminderSettings", "reminderSlotChoices", "lastSelfBuffs", "reminderPicks", "combatReminderChoices" }) do
		if FikaHUDDB and FikaHUDDB[field] then FikaHUDDB[field][guid] = nil end
	end
	Planner.bagsVersion, Planner.planVersion = Planner.bagsVersion + 1, Planner.planVersion + 1
	Planner.CooldownSupply(time())
	Planner.CheckReadyCooldowns()
	Planner.RequestRefresh("plan")
	if isPlanned then Planner.SelectPlan(nil, nil) else Planner.RefreshWindow() end
end

-- One character's tracked cooldowns, ready ones first, then by end, held last: { tracked, endTime, isReady, isHeld }. A run-out
-- Dedicated Study below 300 in any of the five is held, not ready: a cast now gives no essences.
function Planner.CharacterCooldowns(record, clockNow)
	local cooldowns = {}
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		local endTime = record.cooldowns and record.cooldowns[tracked.key]
		if endTime then
			local isHeld = endTime <= clockNow and tracked.yields ~= nil and not Planner.CooldownCanEarn(tracked, record)
			cooldowns[#cooldowns + 1] = { tracked = tracked, endTime = endTime, isReady = endTime <= clockNow and not isHeld, isHeld = isHeld }
		end
	end
	table.sort(cooldowns, function(left, right)
		if left.isReady ~= right.isReady then return left.isReady end
		if left.isHeld ~= right.isHeld then return right.isHeld end
		return left.endTime < right.endTime
	end)
	return cooldowns
end

-- A character's cooldowns, and at 60 the weekly, as the Characters table and the Cooldowns timeline show them. profession is
-- the learned one the cooldown belongs to; the weekly has no cooldown.
function Planner.CooldownPlaces(character, clockNow)
	local record, places = character.record, {}
	local professionByName, primaryCount = {}, 0
	for _, known in ipairs(character.isYou and Planner.ReadProfessions() or record.professions or {}) do
		if known.isPrimary and primaryCount < 2 then professionByName[known.name], primaryCount = known, primaryCount + 1 end
	end
	for _, cooldown in ipairs(Planner.CharacterCooldowns(record, clockNow)) do
		local tracked = cooldown.tracked
		places[#places + 1] = { character = character, record = record, cooldown = cooldown, profession = professionByName[tracked.profession or ""],
			name = tracked.name, icon = Planner.CooldownIcon(tracked), isReady = cooldown.isReady, isHeld = cooldown.isHeld, endTime = cooldown.endTime,
			timeText = cooldown.isReady and "Ready" or cooldown.isHeld and "Wait for 300" or Planner.DurationText(cooldown.endTime - clockNow) }
	end
	if (character.isYou and UnitLevel("player") or record.level or 0) >= maxLevel then
		local doneUntil = Planner.WeeklyDoneUntil(record, clockNow)
		local place = { character = character, record = record, isWeekly = true, doneUntil = doneUntil, name = Planner.weekly.name, icon = Planner.weekly.icon }
		if doneUntil then
			place.isDone, place.endTime, place.timeText = true, doneUntil, "Done"
		else
			-- A client without the reset call has no deadline.
			local secondsUntilReset = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
			local secondsLeft = secondsUntilReset and secondsUntilReset()
			place.isReady = true
			place.isDue = secondsLeft ~= nil and secondsLeft <= weeklyDueSeconds
			place.timeText = place.isDue and (Planner.DurationText(secondsLeft) .. " left") or "Ready"
		end
		places[#places + 1] = place
	end
	return places
end

-- A place's cooldown profits: CooldownTooltip's perDay and its sections of known crafts, the part Planner.CooldownCraft reads.
-- Worked out again only when prices, bags, the skill or the end changed.
local profitsCache = setmetatable({}, { __mode = "k" })
function Planner.CooldownProfits(place, clockNow)
	local tracked, record = place.cooldown.tracked, place.record
	local version = table.concat({ Planner.priceVersion, Planner.priceSearchCount, Planner.bagsVersion, Planner.planVersion, Planner.itemDataVersion,
		place.profession and place.profession.rank or "", place.endTime }, ":")
	profitsCache[record] = profitsCache[record] or {}
	local cached = profitsCache[record][tracked.key]
	if not cached or cached.version ~= version then
		local tooltip = Planner.CooldownTooltip(tracked, record, place.profession, clockNow)
		cached = { version = version, perDay = tooltip.perDay, sections = {} }
		for _, section in ipairs(tooltip.sections) do
			if section.caption == "KNOWN" or section.caption == "CRAFT" then cached.sections[#cached.sections + 1] = section end
		end
		profitsCache[record][tracked.key] = cached
	end
	return cached
end

-- What a place's cooldown earns a day with its best known craft, or nil.
function Planner.CooldownPerDay(place, clockNow)
	return place.cooldown and Planner.CooldownProfits(place, clockNow).perDay
end

-- Moonwells for Mooncloth, from basics/professions.md "Moonwells". allianceOnly: Alliance guards stand there.
Planner.moonwells = {
	{ zone = "Stormwind City", x = 35.5, y = 65.7, allianceOnly = true },
	{ zone = "Moonglade", x = 46.2, y = 45.4 }, { zone = "Moonglade", x = 52.5, y = 41.5 },
	{ zone = "Ashenvale", x = 60.2, y = 72.9 }, { zone = "Ashenvale", x = 53.8, y = 46.0 }, { zone = "Ashenvale", x = 59.3, y = 60.0 },
	{ zone = "Ashenvale", x = 62.1, y = 51.0, allianceOnly = true },
	{ zone = "Teldrassil", x = 56.0, y = 62.0, allianceOnly = true }, { zone = "Teldrassil", x = 38.4, y = 34.1, allianceOnly = true },
	{ zone = "Teldrassil", x = 42.4, y = 67.1, allianceOnly = true }, { zone = "Teldrassil", x = 59.9, y = 33.1, allianceOnly = true },
	{ zone = "Teldrassil", x = 63.4, y = 58.1, allianceOnly = true }, { zone = "Teldrassil", x = 47.2, y = 63.5, allianceOnly = true },
	{ zone = "Darkshore", x = 37.8, y = 44.0, allianceOnly = true },
	{ zone = "Felwood", x = 35.2, y = 59.8 }, { zone = "Felwood", x = 32.4, y = 66.5 },
	{ zone = "Feralas", x = 89.6, y = 46.3 }, { zone = "Feralas", x = 32.6, y = 43.9 }, { zone = "Feralas", x = 58.0, y = 44.5 },
	{ zone = "Feralas", x = 60.2, y = 46.3 },
	{ zone = "Silithus", x = 49.0, y = 37.7 },
	{ zone = "Duskwood", x = 49.2, y = 33.3 },
	{ zone = "Stonetalon Mountains", x = 36.8, y = 7.9 },
}
local continentNames = { [0] = "Eastern Kingdoms", [1] = "Kalimdor" }

-- The moonwells your faction can use, closest first: { well, yards, continent }. yards only on your continent, so a
-- well across the sea sorts after them, by zone. Without a position (an instance, or for another character) no yards.
function Planner.MoonwellRows(factionGroup, withDistance)
	local playerY, playerX, playerInstanceID, _
	if withDistance then
		playerY, playerX, _, playerInstanceID = UnitPosition("player")
		if Fika.IsSecret(playerY, playerX, playerInstanceID) then playerY, playerX, playerInstanceID = nil, nil, nil end
	end
	local rows = {}
	for _, well in ipairs(Planner.moonwells) do
		if not (well.allianceOnly and factionGroup == "Horde") then
			local position = Planner.PlaceWorldPosition(well)
			local row = { well = well, continent = position and continentNames[position.instanceID] }
			if playerX and position and position.instanceID == playerInstanceID then
				row.yards = math.sqrt((position.x - playerX) ^ 2 + (position.y - playerY) ^ 2)
			end
			rows[#rows + 1] = row
		end
	end
	table.sort(rows, function(left, right)
		if (left.yards ~= nil) ~= (right.yards ~= nil) then return left.yards ~= nil end
		if left.yards and left.yards ~= right.yards then return left.yards < right.yards end
		if left.well.zone ~= right.well.zone then return left.well.zone < right.well.zone end
		return left.well.x < right.well.x
	end)
	return rows
end

-- An item the craft needs: done in the bags; else where the rest is (bank, mail, both, your AH character) or what the rest costs at AH.
-- A bind-on-pickup tool cannot be bought: it is only "Not owned".
local function guideItemStep(places, itemID, name, need, isBoundTool)
	local function countIn(placeName) return places[placeName] and places[placeName].counts[itemID] or 0 end
	local itemName = name or C_Item.GetItemInfo(itemID)
	if not itemName then Planner.RequestItemData(itemID) end
	local step = { kind = "item", itemID = itemID, name = itemName or "", need = need, inBags = countIn("bags"), inBank = countIn("bank"),
		inMail = countIn("mail"), inSend = countIn("toSend"), isBoundTool = isBoundTool }
	step.isDone = step.inBags >= need
	if not step.isDone then
		local missing, inBank, inMail = need - step.inBags, step.inBank, step.inMail
		if inBank >= missing then
			step.where = "bank"
		elseif inMail >= missing then
			step.where = "mail"
		elseif inBank + inMail >= missing then
			step.where = "bankAndMail"
		elseif inBank + inMail + step.inSend >= missing then
			step.where = "toSend"
		elseif isBoundTool then
			step.where = "none"
		else
			step.where, step.buyCount = "ah", missing - inBank - inMail - step.inSend
			step.price = Planner.AuctionCost(itemID, step.buyCount)
		end
	end
	return step
end

-- A character's bags, bank and mail. Its AH buys still in the mail count there before the mailbox is opened, and so do the
-- letters of your other characters on their way.
function Planner.ReagentPlaces(character)
	local places = Planner.ItemPlaces(character)
	local bought = {}
	if character.isYou then
		bought = Planner.ItemsInMail()
	else
		local planSettings = FikaPlannerDB.settings.plans[character.guid]
		for itemID, entry in pairs(planSettings and planSettings.boughtInMail or {}) do bought[itemID] = entry.count end
	end
	local sent = Planner.SentMailCounts(character.guid) or {}
	if next(bought) == nil and next(sent) == nil then return places end
	places.mail = places.mail or { counts = {} }
	local counts = places.mail.counts
	for itemID, count in pairs(bought) do counts[itemID] = math.max(counts[itemID] or 0, count) end
	for itemID, count in pairs(sent) do counts[itemID] = (counts[itemID] or 0) + count end
	return places
end

-- The known craft to make: the best by profit, unless its reagents are short and a known craft that earns at least
-- 80% of it per hour has all of its own: in the bags first, then with the bank and mail, then with what your AH character
-- has. Nobody buys reagents for one craft while another almost as good waits in the bags; essences in the bags never win over a much better bar.
local function pickKnownCraft(tooltip, tracked, places)
	local best = tooltip.perDay and tooltip.perDay.spellID and tooltip.perDay
	local knownRows = {}
	for _, section in ipairs(tooltip.sections) do
		if section.caption == "KNOWN" then knownRows = section.rows end
	end
	best = best or knownRows[1]
	if not best then return nil end
	local reagentsBySpellID = {}
	for _, recipe in ipairs(Planner.recipes[tracked.profession or ""] or {}) do reagentsBySpellID[recipe.spellID] = recipe.reagents end
	local function hasAll(row, placeNames)
		for _, reagent in ipairs(reagentsBySpellID[row.spellID] or {}) do
			local have = 0
			for _, placeName in ipairs(placeNames) do have = have + (places[placeName] and places[placeName].counts[reagent.itemID] or 0) end
			if have < reagent.count then return false end
		end
		return reagentsBySpellID[row.spellID] ~= nil
	end
	local function isCloseToBest(row)
		if not (best.profit and best.hours) then return true end
		return row.profit ~= nil and row.profit > 0 and row.profit / row.hours >= 0.8 * best.profit / best.hours
	end
	for _, placeNames in ipairs({ { "bags" }, { "bags", "bank", "mail" }, { "bags", "bank", "mail", "toSend" } }) do
		if hasAll(best, placeNames) then return best end
		for _, row in ipairs(knownRows) do
			if isCloseToBest(row) and hasAll(row, placeNames) then return row end
		end
	end
	return best
end

-- The craft to make with a cooldown (nil without a known recipe) and its reagents. tooltip: Planner.CooldownTooltip, or
-- Planner.CooldownProfits. places: Planner.ReagentPlaces, with toSend for what your AH character has.
function Planner.CooldownCraft(tooltip, tracked, places)
	local best = pickKnownCraft(tooltip, tracked, places)
	local reagents = tracked.makes and tracked.makes.reagents
	-- With no known recipe yet a one-recipe craft (Mooncloth) still shows its reagents.
	local spellID = best and best.spellID or (#(tracked.spellIDs or {}) == 1 and tracked.spellIDs[1])
	if spellID then
		for _, recipe in ipairs(Planner.recipes[tracked.profession or ""] or {}) do
			if recipe.spellID == spellID then reagents = recipe.reagents end
		end
	end
	return best, reagents or {}
end

-- What a cooldown needs, in order: the tool, the reagents of the known craft to make (pickKnownCraft), a moonwell for
-- Mooncloth, then the craft itself. { title, icon, sub, craftName, craftSpellID, craftItemID, steps }; no craftSpellID
-- without a known recipe.
function Planner.CooldownGuide(character, tracked, profession, clockNow)
	local record = character.record
	local places = Planner.ReagentPlaces(character)
	places.toSend = { counts = Planner.CooldownItemsToSend(character.guid) }
	local tooltip = Planner.CooldownTooltip(tracked, record, profession, clockNow)
	local best, reagents = Planner.CooldownCraft(tooltip, tracked, places)
	-- The moonwell is a step of its own, so the sub line does not say it again.
	local sub = tracked.needsMoonwell and tooltip.sub:gsub(" · Moonwell", ""):gsub("^Moonwell$", "") or tooltip.sub
	local guide = { title = tracked.name, sub = sub, steps = {},
		icon = best and best.itemID and C_Item.GetItemIconByID(best.itemID) or Planner.CooldownIcon(tracked),
		craftSpellID = best and best.spellID, craftItemID = best and best.itemID }
	-- The Philosopher's Stone binds on pickup; the Salt Shaker can be bought.
	if tracked.toolItemID then guide.steps[#guide.steps + 1] = guideItemStep(places, tracked.toolItemID, nil, 1, true) end
	if tracked.itemID then guide.steps[#guide.steps + 1] = guideItemStep(places, tracked.itemID, tracked.name, 1) end
	for _, reagent in ipairs(reagents) do
		guide.steps[#guide.steps + 1] = guideItemStep(places, reagent.itemID, reagent.name, reagent.count)
	end
	if tracked.needsMoonwell then
		guide.steps[#guide.steps + 1] = { kind = "moonwell", rows = Planner.MoonwellRows(UnitFactionGroup("player"), character.isYou) }
	end
	guide.craftName = best and best.name ~= tracked.name and (tracked.name .. ": " .. best.name) or tracked.makes and tracked.makes.name or tracked.name
	return guide
end

-- Where the rest of a guide's item is.
function Planner.GuideStepPlace(step)
	return step.where == "bank" and "in the bank" or step.where == "mail" and "in the mail" or step.where == "bankAndMail" and "in the bank and mail"
		or step.where == "toSend" and "with " .. Planner.AuctionCharacterName() or step.where == "none" and "Not owned" or ("Buy " .. step.buyCount .. " at AH")
end

-- What a ready craft still misses in the character's bags, as tooltip rows; empty when it can be made now. A row says where
-- the rest is: the bank, the mail (also what you just bought or sent), your AH character or AH.
local missingCache = setmetatable({}, { __mode = "k" })
function Planner.CooldownMissingRows(place, clockNow)
	if not (place.isReady and place.cooldown) then return {} end
	local tracked, record = place.cooldown.tracked, place.record
	local bought = {}
	if place.character.isYou then
		for itemID, count in pairs(Planner.ItemsInMail()) do bought[#bought + 1] = itemID .. "x" .. count end
		table.sort(bought)
	end
	local version = table.concat({ Planner.priceVersion, Planner.priceSearchCount, Planner.bagsVersion, Planner.planVersion, Planner.itemDataVersion,
		place.profession and place.profession.rank or "", table.concat(bought, ",") }, ":")
	missingCache[record] = missingCache[record] or {}
	local cached = missingCache[record][tracked.key]
	-- A read of the mailbox makes a new table; its time is to the second only.
	if cached and cached.version == version and cached.mail == record.mail and cached.supply == FikaPlannerDB.cooldownSupply then return cached.rows end
	local Style = Planner.Style
	local guide, rows = Planner.CooldownGuide(place.character, tracked, place.profession, clockNow), {}
	-- A profession's cooldown shows from its skill on, also before a recipe is learned.
	if tracked.profession and not tracked.itemID and not guide.craftSpellID then
		rows[1] = { name = "Recipe", count = Style.Colorize("amber", "Not known") }
	end
	for _, step in ipairs(guide.steps) do
		if step.kind == "item" and not step.isDone then
			rows[#rows + 1] = { icon = C_Item.GetItemIconByID(step.itemID), name = (step.need > 1 and step.need .. " " or "") .. step.name, count = Style.Colorize("amber", Planner.GuideStepPlace(step)) }
		end
	end
	missingCache[record][tracked.key] = { version = version, mail = record.mail, supply = FikaPlannerDB.cooldownSupply, rows = rows }
	return rows
end

-- Every cooldown and weekly of the account for the timeline (CooldownTimeline.lua). profit is one craft's, not a day's.
function Planner.AccountCooldownEntries(clockNow)
	local entries = {}
	for _, character in ipairs(Planner.AccountCharacters()) do
		local name = character.isYou and Planner.PlayerFullName() or Planner.CharacterName(character.record)
		local classFile = character.isYou and select(2, UnitClass("player")) or character.record.class
		for _, place in ipairs(Planner.CooldownPlaces(character, clockNow)) do
			local perDay = Planner.CooldownPerDay(place, clockNow)
			entries[#entries + 1] = { guid = character.guid, name = name, classFile = classFile, place = place, perDay = perDay,
				profit = perDay and perDay.copper * (perDay.hours or place.cooldown.tracked.hours) / 24 }
		end
	end
	return entries
end

-- The tracked cooldowns of every character: { character, tracked, endTime, isReady }, this character's first.
function Planner.AccountCooldowns(clockNow)
	local cooldowns = {}
	for _, character in ipairs(Planner.AccountCharacters()) do
		for _, cooldown in ipairs(Planner.CharacterCooldowns(character.record, clockNow)) do
			cooldown.character = character
			cooldowns[#cooldowns + 1] = cooldown
		end
	end
	return cooldowns
end

-- Gold of every character, with the gold in their mail: this one's now, the others' as last seen.
function Planner.GoldTotal(characters)
	local total = 0
	for _, character in ipairs(characters) do
		total = total + ((character.isYou and GetMoney() or character.record.money) or 0) + (character.record.mailMoney or 0)
	end
	return total
end

-- A saved character's rested XP grows while offline: 5% of a level per 8 hours in a city or an inn, a quarter of that
-- elsewhere, up to 1.5 levels. nil for an old record without XP.
function Planner.CharacterXP(character, clockNow)
	if character.isYou then return UnitXP("player"), UnitXPMax("player"), GetXPExhaustion() or 0 end
	local record = character.record
	if not (record.xpMax and record.xpSavedTime) then return nil end
	local restedPerSecond = record.xpMax * 0.05 / (8 * 3600) * (record.isResting and 1 or 0.25)
	local grown = record.restedXP + restedPerSecond * math.max(0, clockNow - record.xpSavedTime)
	return record.xp, record.xpMax, math.max(record.restedXP, math.min(record.xpMax * 1.5, grown))
end

function Planner.AccountItemCount(itemID, characters)
	local total, rows = 0, {}
	for _, character in ipairs(characters) do
		local count = 0
		for _, place in pairs(Planner.ItemPlaces(character)) do count = count + (place.counts[itemID] or 0) end
		if count > 0 then
			rows[#rows + 1] = { character = character, count = count }
			total = total + count
		end
	end
	return total, rows
end

-- Each place has when it was seen (nil for now). The bank or mail is nil when it was never seen.
function Planner.ItemPlaces(character)
	local record = character.record
	return {
		bags = { counts = character.isYou and Planner.CountBagItems() or Planner.ItemCounts(record.bags), seenAt = not character.isYou and record.savedAt or nil },
		bank = record.bank and { counts = Planner.ItemCounts(record.bank), seenAt = record.bankSavedAt } or nil,
		mail = record.mail and { counts = Planner.ItemCounts(record.mail), seenAt = record.mailSavedAt } or nil,
	}
end

-- Every item for an empty text. An exact name first, then by name. Also returns how many items matched in all.
function Planner.FindItems(searchText, characters, maxItems)
	local query = strtrim(searchText or ""):lower()
	local placesByCharacter, names = {}, {}
	for index, character in ipairs(characters) do
		local places = Planner.ItemPlaces(character)
		placesByCharacter[index] = places
		for _, place in pairs(places) do
			for itemID in pairs(place.counts) do
				if names[itemID] == nil then
					local name = C_Item.GetItemInfo(itemID)
					if not name then Planner.RequestItemData(itemID) end
					names[itemID] = name or false
				end
			end
		end
	end
	local items = {}
	for itemID, name in pairs(names) do
		if name and name:lower():find(query, 1, true) then items[#items + 1] = { itemID = itemID, name = name } end
	end
	table.sort(items, function(left, right)
		local leftExact, rightExact = left.name:lower() == query, right.name:lower() == query
		if leftExact ~= rightExact then return leftExact end
		if left.name ~= right.name then return left.name < right.name end
		return left.itemID < right.itemID
	end)
	local matchCount = #items
	for index = #items, maxItems + 1, -1 do items[index] = nil end
	for _, item in ipairs(items) do
		item.rows, item.total = {}, 0
		for index, character in ipairs(characters) do
			local places = placesByCharacter[index]
			local row = { character = character, places = places, bags = places.bags.counts[item.itemID] or 0 }
			row.bank = places.bank and (places.bank.counts[item.itemID] or 0)
			row.mail = places.mail and (places.mail.counts[item.itemID] or 0)
			row.total = row.bags + (row.bank or 0) + (row.mail or 0)
			if row.total > 0 then
				item.rows[#item.rows + 1] = row
				item.total = item.total + row.total
			end
		end
	end
	return items, matchCount
end
