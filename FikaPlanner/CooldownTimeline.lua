-- Where everything on the Cooldowns tab's timeline stands: flags on one line. No frames here, so the offline test can
-- run all of it. The picture it comes from is addon/design/next/cooldowns-page/page.png.
--
-- Left: what is ready, a row per character. Middle: the next 48 hours, a flag per cooldown on a pole at its own time.
-- Right: what comes later, a list.

local _, Planner = ...

local windowHours, poleHours = 48, 1
-- head: the day names over the flags. ground: from the lowest flag to the line. below: under the line.
local pad, head, ground, below = 13, 29, 13, 9
local stopSize, rowIconGap = 14, 11
-- A flag: its icon, the gap to its text, the sizes of its three texts, and the height it takes on its pole. The first
-- of comingSizes that fits the card is used.
local nextSize = { icon = 48, gap = 14, time = 28, clock = 14, name = 16, row = 58, lift = 3 }
local comingSizes = {
	{ icon = 36, gap = pad, time = 20, clock = 14, name = 14, row = 48 },
	{ icon = 36, gap = pad, time = 20, clock = 14, name = 14, row = 44 },
	{ icon = 33, gap = pad, time = 18, clock = 14, name = 14, row = 39 },
	{ icon = 29, gap = pad, time = 16, clock = 14, name = 14, row = 35 },
}
-- The fullest accounts get the smallest flags drawn a little smaller: 14 units at 0.9 are 14 screen pixels.
local drawScales = { 0.95, 0.9, 0.85, 0.8, 0.7 }
local laterSize = { icon = 29, gap = pad, time = 16, clock = 14, name = 14 }
local clockGap = 8
-- A longer name (at the small size) shows its first name only, or its last when another character has the same first.
local nameMaxWidth = 130
Planner.timelineSizes = { stop = stopSize, rail = 6, now = 18, portrait = 29, nameX = 38, label = 16, gold = 14, goldGap = 8, name = 14, clockGap = clockGap }
local sizes = Planner.timelineSizes

local function shownNames(entries, widthOf)
	local firstNames, isCounted, shown = {}, {}, {}
	for _, entry in ipairs(entries) do
		if not isCounted[entry.guid] then
			isCounted[entry.guid] = true
			local first = entry.name:match("^%S+") or entry.name
			firstNames[first] = (firstNames[first] or 0) + 1
		end
	end
	for _, entry in ipairs(entries) do
		local first, last = entry.name:match("^(%S+)%s+(.+)$")
		local isLong = first and widthOf(entry.name, sizes.name, true) > nameMaxWidth
		shown[entry.guid] = not isLong and entry.name or firstNames[first] == 1 and first or last
	end
	return shown
end

-- entries: { name, guid, classFile, place, profit, isMissing } (Planner.AccountCooldownEntries), room: { width, height }, widthOf(text, size, isSemibold).
-- Returns { width, height, lineY, nowX, lineEnd, ready, flags, poles, walls, labels, drawScale }, every y down from the top, in units
-- of a frame drawn at drawScale.
function Planner.LayOutCooldownTimeline(entries, clockNow, room, widthOf)
	local coming, later, ready = {}, {}, {}
	local today = date("*t", clockNow)
	local midnights = {}
	for dayOffset = 1, 3 do
		midnights[dayOffset] = time({ year = today.year, month = today.month, day = today.day + dayOffset, hour = 0 })
	end
	local readyByGUID, weekly, nameByGUID = {}, nil, shownNames(entries, widthOf)
	for index, entry in ipairs(entries) do
		local place = entry.place
		if place.isReady then
			local row = readyByGUID[entry.guid]
			if not row then
				row = { entry = entry, name = nameByGUID[entry.guid], crafts = {}, order = index }
				readyByGUID[entry.guid], ready[#ready + 1] = row, row
			end
			row.crafts[#row.crafts + 1] = entry
		elseif place.isWeekly and weekly then
			-- The weekly comes back for everybody at the same time: one flag.
			weekly.owners[#weekly.owners + 1] = entry.name
			weekly.name, weekly.classFile = #weekly.owners .. " characters", nil
			weekly.flag.name = weekly.name
		elseif not place.isHeld then
			if place.isWeekly then
				weekly = { name = entry.name, classFile = entry.classFile, guid = entry.guid, place = place, owners = { entry.name } }
				entry = weekly
			end
			local hours = (place.endTime - clockNow) / 3600
			local day = 0
			for dayOffset, midnight in ipairs(midnights) do
				if place.endTime >= midnight then day = dayOffset end
			end
			local flag = { entry = entry, name = nameByGUID[entry.guid], hours = hours, day = day, order = index, timeText = Planner.DurationText(place.endTime - clockNow),
				clockText = hours < windowHours and date("%H:%M", place.endTime) or Planner.ClockText(place.endTime, clockNow) }
			if place.isWeekly then weekly.flag = flag end
			table.insert(hours < windowHours and coming or later, flag)
		end
	end
	local function bySoonest(left, right)
		if left.hours ~= right.hours then return left.hours < right.hours end
		return left.order < right.order
	end
	table.sort(coming, bySoonest)
	table.sort(later, bySoonest)
	-- What can be crafted now comes first, in a row and between the rows.
	for _, row in ipairs(ready) do
		local sorted = {}
		for _, isMissing in ipairs({ false, true }) do
			for _, entry in ipairs(row.crafts) do
				if (entry.isMissing or false) == isMissing then sorted[#sorted + 1] = entry end
			end
		end
		row.crafts, row.isMissing = sorted, sorted[1].isMissing or false
	end
	table.sort(ready, function(left, right)
		if left.isMissing ~= right.isMissing then return right.isMissing end
		return left.order < right.order
	end)

	local function goldOf(list)
		local copper = 0
		for _, item in ipairs(list) do copper = copper + ((item.entry or item).profit or 0) end
		return copper > 0 and copper or nil
	end
	local comingOn = {}
	for dayOffset = 0, 3 do comingOn[dayOffset] = {} end
	for _, flag in ipairs(coming) do table.insert(comingOn[flag.day], flag) end
	local function dayName(day) return day == 0 and "Today" or day == 1 and "Tomorrow" or date("%A", midnights[day]) end
	local function goldText(copper) return "+" .. Planner.Style.GoldText(copper, "plain") end
	local function labelWidth(text, copper)
		return widthOf(text, sizes.label, true) + (copper and sizes.goldGap + widthOf(goldText(copper), sizes.gold, true) or 0)
	end
	local function flagWidth(flag, size)
		return size.icon + size.gap + math.max(widthOf(flag.timeText, size.time, true) + clockGap + widthOf(flag.clockText, size.clock, false),
			widthOf(flag.name, size.name, true)) + pad
	end
	local readyCrafts, nameWidth, mostCrafts = {}, 0, 0
	for _, row in ipairs(ready) do
		nameWidth, mostCrafts = math.max(nameWidth, widthOf(row.name, sizes.name, true)), math.max(mostCrafts, #row.crafts)
		for _, entry in ipairs(row.crafts) do readyCrafts[#readyCrafts + 1] = entry end
	end
	local craftsLeft = sizes.nameX + nameWidth + pad
	-- isPacked: with small flags a pole takes no more than the card is high, and what is left stands beside it.
	local function layOut(size, isPacked, roomWidth, roomHeight)
		local most = roomHeight - head - ground - below
		local function sizeOf(flag) return flag == coming[1] and nextSize or size end
		local perPole = isPacked and math.floor((most - nextSize.row) / size.row) + 1 or math.huge
		local nowX = #ready > 0 and math.max(craftsLeft + mostCrafts * (size.icon + rowIconGap) + rowIconGap, labelWidth("Ready", goldOf(readyCrafts)) + pad) or 8
		local laterRows = isPacked and math.floor(most / size.row) or math.huge
		local laterWidth = 0
		for _, flag in ipairs(later) do laterWidth = math.max(laterWidth, flagWidth(flag, laterSize)) end
		local laterColumns = math.max(1, math.ceil(#later / laterRows))
		local lineEnd = roomWidth - (#later > 0 and math.max(pad + laterWidth * laterColumns, labelWidth("After 48 h") + 2 * pad) or 0)

		-- What comes within an hour of the first hangs on the same pole. A pole that isClear stands to the right of every
		-- text before it.
		local poles = {}
		for _, flag in ipairs(coming) do
			local pole = poles[#poles]
			if not pole or pole.day ~= flag.day or flag.hours - pole.hours > poleHours or #pole.flags == perPole then
				pole = { hours = flag.hours, day = flag.day, flags = {}, width = 0, isClear = pole ~= nil and #pole.flags == perPole }
				poles[#poles + 1] = pole
			end
			pole.flags[#pole.flags + 1] = flag
			pole.span = flag.hours - pole.hours
			pole.width = math.max(pole.width, flagWidth(flag, sizeOf(flag)))
		end
		local walls = {}
		for dayOffset, midnight in ipairs(midnights) do
			local hours = (midnight - clockNow) / 3600
			if hours < windowHours then walls[#walls + 1] = { hours = hours, isWall = true, day = dayOffset } end
		end
		walls[#walls + 1] = { hours = windowHours, isWall = true }
		-- The few hours of the last day go without a name when nothing comes in them.
		local last = walls[#walls - 1]
		if last and windowHours - last.hours < 6 and #comingOn[last.day] == 0 then table.remove(walls, #walls - 1) end
		local marks = {}
		for _, pole in ipairs(poles) do marks[#marks + 1] = pole end
		for _, wall in ipairs(walls) do marks[#marks + 1] = wall end
		table.sort(marks, function(left, right)
			if left.hours ~= right.hours then return left.hours < right.hours end
			return left.isWall == true and not right.isWall
		end)

		-- One scale for the whole line. Only behind the last flag of a day it gets longer, so the text stays inside its day.
		local function place(scale)
			local x, hours, day = nowX, 0, 0
			local left, right = nowX + (#ready > 0 and 18 or 24), nowX
			local function labelEnd()
				if not day then return 0 end
				return (day == 0 and #ready == 0 and 0 or x + pad) + labelWidth(dayName(day), goldOf(comingOn[day])) + pad
			end
			local labelRight = labelEnd()
			for _, mark in ipairs(marks) do
				x, hours = x + (mark.hours - hours) * scale, mark.hours
				if mark.isWall then
					x = math.max(x, right, labelRight)
					left, right, day = x + pad, x + pad, mark.day
					labelRight = labelEnd()
				else
					x = math.max(x, left, mark.isClear and right or 0)
					right = math.max(right, x + mark.width)
					left = x + mark.span * scale + stopSize + 4
				end
				mark.x = math.floor(x + 0.5)
			end
			return x
		end
		-- A flag stands over every later flag its text would touch.
		local function stack()
			local scale, step = 0, 32
			while step > 0.01 do
				if place(scale + step) <= lineEnd then scale = scale + step end
				step = step / 2
			end
			local isInside = place(scale) <= lineEnd
			local top = 0
			for index = #poles, 1, -1 do
				local pole = poles[index]
				pole.foot = 0
				for nextIndex = index + 1, #poles do
					if poles[nextIndex].x < pole.x + pole.width then pole.foot = math.max(pole.foot, poles[nextIndex].top) end
				end
				pole.top = pole.foot
				for _, flag in ipairs(pole.flags) do pole.top = pole.top + sizeOf(flag).row end
				top = math.max(top, pole.top)
			end
			return scale, isInside, top
		end
		local scale, isInside, top = stack()
		-- Too high even with small flags: the widest pause of that day becomes a new stair.
		while isPacked and top > most do
			local highDay
			for _, pole in ipairs(poles) do
				if not highDay and pole.top > most then highDay = pole.day end
			end
			local widest, widestHours
			for index = 2, #poles do
				local before, pole = poles[index - 1], poles[index]
				if before.day == highDay and pole.day == highDay and not pole.isClear and pole.hours - before.hours > (widestHours or 0) then
					widest, widestHours = pole, pole.hours - before.hours
				end
			end
			if not widest then break end
			widest.isClear = true
			scale, isInside, top = stack()
		end
		local flagsHeight = math.max(#ready * size.row, math.min(#later, laterRows) * size.row, top)
		return { size = size, nowX = nowX, lineEnd = lineEnd, laterRows = laterRows, laterWidth = laterWidth, poles = poles, walls = walls, scale = scale,
			flagsHeight = flagsHeight, isFitting = flagsHeight <= most and isInside }
	end
	local plan
	for index, size in ipairs(comingSizes) do
		plan = layOut(size, index >= 3, room.width, room.height)
		if plan.isFitting then break end
	end
	for _, drawScale in ipairs(drawScales) do
		if plan.isFitting then break end
		plan = layOut(comingSizes[#comingSizes], true, room.width / drawScale, room.height / drawScale)
		plan.drawScale = drawScale
	end

	local size, lineY = plan.size, head + plan.flagsHeight + ground
	plan.lineY, plan.height, plan.width, plan.hasLater = lineY, lineY + below, room.width / (plan.drawScale or 1), #later > 0
	plan.flags, plan.ready, plan.labels = {}, {}, {}
	plan.drawScale = plan.drawScale or 1
	-- grow: the room between two rows goes to the flags, so a flag's button holds its texts.
	local function addFlag(flag, x, foot, flagSize)
		plan.flags[#plan.flags + 1] = { flag = flag, entry = flag.entry, x = x, y = lineY - ground - foot - flagSize.icon - (flagSize.lift or 0),
			width = flagWidth(flag, flagSize) - pad, size = flagSize,
			grow = math.floor(((flagSize.row or size.row) - flagSize.icon) / 2) }
	end
	for _, pole in ipairs(plan.poles) do
		local first = pole.flags[1]
		local firstSize = first == coming[1] and nextSize or size
		pole.isNext = first == coming[1]
		pole.y = lineY - ground - (pole.top - firstSize.row + firstSize.icon / 2)
		pole.stopWidth = stopSize + math.floor(pole.span * plan.scale + 0.5)
		local foot = pole.top
		for _, flag in ipairs(pole.flags) do
			local flagSize = flag == coming[1] and nextSize or size
			foot = foot - flagSize.row
			addFlag(flag, pole.x, foot, flagSize)
		end
	end
	-- Ready and After 48 h are lists without a time scale: they hang under their names, on the same rows as the flags.
	local function listFoot(index) return (math.floor(plan.flagsHeight / size.row) - 1 - index) * size.row end
	for index, flag in ipairs(later) do
		local column, row = 0, index - 1
		if plan.laterRows < math.huge then column, row = math.floor(row / plan.laterRows), row % plan.laterRows end
		addFlag(flag, plan.lineEnd + pad + column * plan.laterWidth, listFoot(row) + (size.icon - laterSize.icon) / 2, laterSize)
	end
	for index, row in ipairs(ready) do
		local crafts = {}
		for spot, entry in ipairs(row.crafts) do crafts[spot] = { entry = entry, x = craftsLeft + (spot - 1) * (size.icon + rowIconGap) } end
		plan.ready[index] = { entry = row.entry, name = row.name, y = lineY - ground - listFoot(index - 1) - size.icon, crafts = crafts, nameWidth = widthOf(row.name, sizes.name, true) }
	end
	local function addLabel(x, text, copper, colorName)
		plan.labels[#plan.labels + 1] = { x = x, text = text, goldText = copper and goldText(copper), color = colorName, width = labelWidth(text, copper) }
	end
	if #ready > 0 then addLabel(0, "Ready", goldOf(readyCrafts), "green") end
	addLabel(#ready > 0 and plan.nowX + pad or 0, "Today", goldOf(comingOn[0]), "text")
	for _, wall in ipairs(plan.walls) do
		if wall.day then addLabel(wall.x + pad, dayName(wall.day), goldOf(comingOn[wall.day]), "textDim") end
	end
	if #later > 0 then addLabel(plan.lineEnd + pad, "After 48 h", nil, "textDim") end
	return plan
end
