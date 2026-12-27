-- What cooldown crafts and the Undermine Satchel brought in: made = { since, gold, items = { [itemID] = { count, profit } } }.
-- Profit is the sale value on the day minus the reagents then. Loot lines can come just before or after the cast's event.
local _, Planner = ...

local satchelItemID = 271994
-- Loot lines this close to a cast belong to it.
local castWindowSeconds = 1.5

-- Cast spell id -> { reagents } for each tracked craft that makes something worth gold; Essence of Innovation teaches
-- a recipe, so it is left out.
local craftsBySpell
local function trackedCrafts()
	if craftsBySpell then return craftsBySpell end
	craftsBySpell = {}
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		if tracked.makes then craftsBySpell[tracked.useSpellID] = { reagents = tracked.makes.reagents } end
		if tracked.yields then craftsBySpell[tracked.spellIDs[1]] = { reagents = {} } end
		if tracked.profession then
			local spellIDs = {}
			for _, spellID in ipairs(tracked.spellIDs or {}) do spellIDs[spellID] = true end
			for _, recipe in ipairs(Planner.recipes[tracked.profession] or {}) do
				if spellIDs[recipe.spellID] and not craftsBySpell[recipe.spellID] then craftsBySpell[recipe.spellID] = { reagents = recipe.reagents or {} } end
			end
		end
	end
	return craftsBySpell
end

-- The own loot lines of the last few seconds: { at, itemID, count }.
local lootLines = {}
local function takeLootLines(from, to)
	local taken, kept = {}, {}
	for _, line in ipairs(lootLines) do
		if line.at >= from and line.at <= to then taken[#taken + 1] = line elseif line.at > GetTime() - 10 then kept[#kept + 1] = line end
	end
	lootLines = kept
	return taken
end

-- Adds what came in to this character's log: the reagents' cost comes off the first item.
local function logMade(lines, reagents, gold)
	if #lines == 0 and (gold or 0) <= 0 then return end
	local record = Planner.CharacterRecord()
	record.made = record.made or { since = time(), gold = 0, items = {} }
	local made = record.made
	local cost = 0
	for _, reagent in ipairs(reagents) do cost = cost + (Planner.ReagentPrice(reagent) or 0) * reagent.count end
	for index, line in ipairs(lines) do
		local entry = made.items[line.itemID] or { count = 0, profit = 0 }
		made.items[line.itemID] = entry
		entry.count = entry.count + line.count
		entry.profit = entry.profit + (Planner.SaleValue(line.itemID) or 0) * line.count - (index == 1 and cost or 0)
	end
	made.gold = made.gold + math.max(0, gold or 0)
	Planner.RequestRefresh("money")
end

local lootStart
local madeFrame = CreateFrame("Frame")
local function onMadeEvent(_, event, ...)
	-- Crafts and the satchel are never in combat.
	if InCombatLockdown() then return end
	if event == "CHAT_MSG_LOOT" then
		local text, guid = ..., select(12, ...)
		if guid and guid ~= UnitGUID("player") then return end
		local itemID = tonumber(text:match("|Hitem:(%d+)"))
		if itemID then lootLines[#lootLines + 1] = { at = GetTime(), itemID = itemID, count = tonumber(text:match("|rx(%d+)")) or 1 } end
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local craft = trackedCrafts()[select(3, ...)]
		if not craft then return end
		local castAt = GetTime()
		C_Timer.After(castWindowSeconds, function()
			logMade(takeLootLines(castAt - castWindowSeconds, castAt + castWindowSeconds), craft.reagents)
		end)
	elseif event == "LOOT_OPENED" then
		lootStart = { at = GetTime(), satchels = C_Item.GetItemCount(satchelItemID), gold = GetMoney() }
	elseif event == "LOOT_CLOSED" and lootStart then
		-- The satchel leaves the bags once it is empty; another loot window keeps the count.
		local started = lootStart
		lootStart = nil
		C_Timer.After(1, function()
			if C_Item.GetItemCount(satchelItemID) >= started.satchels then return end
			logMade(takeLootLines(started.at, GetTime()), {}, GetMoney() - started.gold)
		end)
	end
end
madeFrame:SetScript("OnEvent", Planner.MeasuredEvents(onMadeEvent))
madeFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
for _, eventName in ipairs({ "CHAT_MSG_LOOT", "LOOT_OPENED", "LOOT_CLOSED" }) do madeFrame:RegisterEvent(eventName) end
