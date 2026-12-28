-- The account's Profit / day by day, and the days a character gained or lost a cooldown, for the chart on the
-- Cooldowns tab. No frames here, so the offline test can run all of it.

local _, Planner = ...

local keptDays = 180
-- Local day numbers from 1 Jan 2020, by the computer's clock.
local dayZero = time({ year = 2020, month = 1, day = 1, hour = 12 })

Planner.profitLogVersion = 0

local function profitLog()
	FikaPlannerDB.profitLog = FikaPlannerDB.profitLog or { days = {}, changes = {} }
	return FikaPlannerDB.profitLog
end

function Planner.ProfitDay(clockTime)
	local parts = date("*t", clockTime)
	return math.floor((time({ year = parts.year, month = parts.month, day = parts.day, hour = 12 }) - dayZero) / 86400 + 0.5)
end

function Planner.ProfitDayTime(day)
	local parts = date("*t", dayZero + day * 86400)
	return time({ year = parts.year, month = parts.month, day = parts.day, hour = 12 })
end

-- total = copper a day, kinds = cooldown key -> { copper, classes } with a
-- class file per character that has it. The last one of a day stays.
local lastSignature
function Planner.RecordProfitDay(total, kinds, clockNow)
	local parts = { Planner.ProfitDay(clockNow), math.floor(total + 0.5) }
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		local kind = kinds[tracked.key]
		if kind then parts[#parts + 1] = tracked.key .. math.floor(kind.copper + 0.5) .. table.concat(kind.classes, ",") end
	end
	local signature = table.concat(parts, ":")
	local log = profitLog()
	if signature == lastSignature and log.days[parts[1]] then return end
	lastSignature = signature
	local saved = { total = math.floor(total + 0.5), kinds = {} }
	for key, kind in pairs(kinds) do saved.kinds[key] = { copper = math.floor(kind.copper + 0.5), classes = kind.classes } end
	log.days[parts[1]] = saved
	Planner.profitLogVersion = Planner.profitLogVersion + 1
end

-- Saves the account's Profit / day of today: with every redraw of the Cooldowns tab, and by itself (CheckProfitDay) on the
-- days nobody opens it. entries: Planner.AccountCooldownEntries.
local savedKey
-- What the profit reads: the prices, the recipes and skills (planVersion), and the cooldowns gained and lost.
local function profitKey(clockNow)
	return table.concat({ Planner.ProfitDay(clockNow), Planner.priceVersion, Planner.priceSearchCount, Planner.planVersion, Planner.profitLogVersion }, ":")
end
function Planner.SaveProfitDay(entries, clockNow)
	local total, kinds = 0, {}
	for _, entry in ipairs(entries) do
		if entry.perDay then
			local key = entry.place.cooldown.tracked.key
			kinds[key] = kinds[key] or { copper = 0, classes = {} }
			kinds[key].copper = kinds[key].copper + entry.perDay.copper
			table.insert(kinds[key].classes, entry.classFile)
			total = total + entry.perDay.copper
		end
	end
	if next(kinds) then Planner.RecordProfitDay(total, kinds, clockNow) end
	savedKey = profitKey(clockNow)
end

-- After a cooldown read (AH closing asks for one too): saves on the first of a day, and when the profit can have changed.
-- Not before StartProfitLog: the skills are not filled in yet right after a login.
local isStarted = false
function Planner.CheckProfitDay()
	-- At AH every answer changes a price: its closing asks once.
	if not isStarted or InCombatLockdown() or Planner.isAuctionHouseOpen then return end
	local clockNow = time()
	if savedKey == profitKey(clockNow) then return end
	Planner.SaveProfitDay(Planner.AccountCooldownEntries(clockNow), clockNow)
end

function Planner.StartProfitLog()
	isStarted = true
	Planner.CheckProfitDay()
end

-- The cooldowns that count in this character's Profit / day (Planner.CooldownCanEarn), and the Weekly, as sorted keys:
-- "mooncloth,transmute,weekly". A change against the saved list is a change on the chart. The first list saved is no
-- change. A key that comes back the same day (the game can answer nothing for a moment at login) takes its change back.
function Planner.NoteEarningCooldowns(record, earningKeys, clockNow)
	table.sort(earningKeys)
	local shown = table.concat(earningKeys, ",")
	local before = record.earningCooldowns
	record.earningCooldowns = shown
	-- Saved by the Cooldowns column before, which also held crafts that did not count yet.
	record.shownCooldowns = nil
	if before == nil or before == shown then return end
	local wasShown, isShown = {}, {}
	for key in before:gmatch("[^,]+") do wasShown[key] = true end
	for _, key in ipairs(earningKeys) do isShown[key] = true end
	local changes, today = profitLog().changes, Planner.ProfitDay(clockNow)
	local name, classFile = Planner.PlayerFullName(), select(2, UnitClass("player"))
	local function note(key, isGained)
		for index = #changes, 1, -1 do
			local change = changes[index]
			if change.name == name and change.key == key then
				if change.isGained ~= isGained and Planner.ProfitDay(change.time) == today then
					table.remove(changes, index)
					return
				end
				break
			end
		end
		changes[#changes + 1] = { time = clockNow, name = name, class = classFile, key = key, isGained = isGained }
	end
	for key in pairs(isShown) do
		if not wasShown[key] then note(key, true) end
	end
	for key in pairs(wasShown) do
		if not isShown[key] then note(key, false) end
	end
	Planner.profitLogVersion = Planner.profitLogVersion + 1
end

-- A removed character's gained and lost cooldowns leave the chart.
function Planner.ForgetProfitChanges(record)
	local log, kept = profitLog(), {}
	for _, change in ipairs(log.changes) do
		if not (change.name == Planner.CharacterName(record) and change.class == record.class) then kept[#kept + 1] = change end
	end
	log.changes = kept
	Planner.profitLogVersion = Planner.profitLogVersion + 1
end

-- At login: days and changes older than keptDays go.
function Planner.PruneProfitLog(clockNow)
	local log = profitLog()
	local oldestDay = Planner.ProfitDay(clockNow) - keptDays
	for day in pairs(log.days) do
		if day < oldestDay then log.days[day] = nil end
	end
	local kept = {}
	for _, change in ipairs(log.changes) do
		if change.time >= clockNow - keptDays * 86400 then kept[#kept + 1] = change end
	end
	log.changes = kept
end

-- The chart's data: the saved days and the changes by day from firstDay (rangeDays back, or the first saved day for
-- All, at least a week) to today. Cached until the log or the day changes.
local cachedKey, cachedHistory
function Planner.ProfitHistory(rangeDays, clockNow)
	local today = Planner.ProfitDay(clockNow)
	local key = table.concat({ Planner.profitLogVersion, rangeDays or "all", today }, ":")
	if key == cachedKey then return cachedHistory end
	local log = profitLog()
	local firstDay = rangeDays and (today - rangeDays + 1) or (today - 6)
	if not rangeDays then
		for day in pairs(log.days) do firstDay = math.min(firstDay, day) end
		for _, change in ipairs(log.changes) do firstDay = math.min(firstDay, Planner.ProfitDay(change.time)) end
	end
	local history = { firstDay = firstDay, today = today, days = {}, changes = {}, dayCount = 0 }
	for day, saved in pairs(log.days) do
		if day >= firstDay and day <= today then
			history.days[day] = saved
			history.dayCount = history.dayCount + 1
		end
	end
	for _, change in ipairs(log.changes) do
		local day = Planner.ProfitDay(change.time)
		if day >= firstDay and day <= today then
			history.changes[day] = history.changes[day] or {}
			table.insert(history.changes[day], change)
		end
	end
	cachedKey, cachedHistory = key, history
	return history
end

-- Whether there is anything to chart at all.
function Planner.HasProfitHistory()
	return next(profitLog().days) ~= nil
end
