-- The Cooldowns tab's chart: the account's Profit / day by day (ProfitLog.lua), with an icon over the line on each day a character gained (green edge) or lost (red edge) a cooldown, so a move shows whether prices or cooldowns did it.

local _, Planner = ...
local Style = Planner.Style
local Chart = Planner.Chart

local headHeight, headGap, axisHeight, valueRoom = 32, 12, 24, 64
local minPlotHeight, maxPlotHeight = 120, 260
-- Room over the plot for the change icons of a high day.
local markerRoom = 24
-- A change icon: 26 px with a 2 px colored edge, two a line with 4 px between them, over a 14 px stem.
local markerIconSize, markerEdge, markerGap, stemHeight, classBadgeSize = 26, 2, 4, 14, 16
-- The class badge sits this far past the icon's right edge.
local badgeOverhang = 6
local markerSize = markerIconSize + 2 * markerEdge
local markerStep = markerSize + markerGap
local rangeDays = { 7, 21, false }
local plotTop = headHeight + headGap + markerRoom
Planner.profitChartMaxHeight = plotTop + maxPlotHeight + axisHeight

local function cooldownLook(key)
	if key == "weekly" then return Planner.weekly.icon, Planner.weekly.name end
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		if tracked.key == key then return Planner.CooldownIcon(tracked), tracked.name end
	end
	return 134400, key
end

local function classColorText(classFile, text)
	local classColor = RAID_CLASS_COLORS[classFile]
	if not classColor then return text end
	return string.format("|cff%02x%02x%02x%s|r", classColor.r * 255 + 0.5, classColor.g * 255 + 0.5, classColor.b * 255 + 0.5, text)
end

local function classMarkup(classFile, size)
	local classAtlas = Planner.ClassAtlas(classFile)
	return classAtlas and ("|A:" .. classAtlas .. ":" .. size .. ":" .. size .. "|a") or ""
end

-- Gains first, then losses, in the order they happened.
local function sortedChanges(changes)
	local sorted = {}
	for _, change in ipairs(changes or {}) do
		if change.isGained then sorted[#sorted + 1] = change end
	end
	for _, change in ipairs(changes or {}) do
		if not change.isGained then sorted[#sorted + 1] = change end
	end
	return sorted
end

-- The date, who gained and lost which cooldown, then each cooldown's profit with the class icon of each character that
-- has it, and the day's Profit / day.
local function showDayTooltip(owner, history, day)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local text, gold = Style.color.text, Style.color.gold
	GameTooltip:SetText(Chart.DateText(Planner.ProfitDayTime(day)) .. "  " .. Style.Colorize("textDim", Chart.AgoText(history.today - day)), 1, 1, 1)
	for _, part in ipairs({ { true, "GAINED", "green" }, { false, "LOST", "redHi" } }) do
		local isFirst = true
		for _, change in ipairs(history.changes[day] or {}) do
			if change.isGained == part[1] then
				if isFirst then
					local rgb = Style.color[part[3]]
					GameTooltip:AddLine(" ")
					GameTooltip:AddLine(part[2], rgb[1], rgb[2], rgb[3])
					isFirst = false
				end
				local icon, name = cooldownLook(change.key)
				GameTooltip:AddDoubleLine("|T" .. icon .. ":18:18|t " .. name, classMarkup(change.class, 18) .. " " .. classColorText(change.class, change.name),
					text[1], text[2], text[3], text[1], text[2], text[3])
			end
		end
	end
	local saved = history.days[day]
	if saved then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("PER DAY", gold[1], gold[2], gold[3])
		for _, tracked in ipairs(Planner.trackedCooldowns) do
			local kind = saved.kinds[tracked.key]
			if kind then
				local icon, name = cooldownLook(tracked.key)
				local classIcons = {}
				for index, classFile in ipairs(kind.classes) do classIcons[index] = classMarkup(classFile, 16) end
				GameTooltip:AddDoubleLine("|T" .. icon .. ":18:18|t " .. name .. "  " .. table.concat(classIcons, " "), Style.GoldText(kind.copper),
					text[1], text[2], text[3], text[1], text[2], text[3])
			end
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine("Profit / day", Style.GoldText(saved.total), text[1], text[2], text[3], text[1], text[2], text[3])
		Style.SetTooltipLineSize(Style.size.heading)
	end
	Style.ShowTooltip()
end

local function createMarker(chart)
	local marker = CreateFrame("Frame", nil, chart.plot)
	marker:SetSize(markerSize, markerSize)
	marker:SetFrameLevel(chart.plot:GetFrameLevel() + 6)
	marker.edge = Style.Fill(marker, "BACKGROUND", "green")
	marker.edge:SetAllPoints(marker)
	marker.icon = marker:CreateTexture(nil, "ARTWORK")
	marker.icon:SetPoint("TOPLEFT", markerEdge, -markerEdge)
	marker.icon:SetPoint("BOTTOMRIGHT", -markerEdge, markerEdge)
	marker.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	marker.badge = CreateFrame("Frame", nil, marker)
	marker.badge:SetSize(classBadgeSize, classBadgeSize)
	marker.badge:SetPoint("BOTTOMRIGHT", badgeOverhang, -badgeOverhang)
	marker.badge:SetFrameLevel(marker:GetFrameLevel() + 1)
	marker.classRing = Planner.CreateClassIcon(marker.badge, classBadgeSize)
	marker.classRing:SetPoint("CENTER")
	marker:EnableMouse(true)
	marker:SetScript("OnEnter", function(self) showDayTooltip(self, chart.history, self.day) end)
	marker:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return marker
end

function Planner.CreateProfitChart(parent)
	local chart = CreateFrame("Frame", nil, parent)
	chart.rangeIndex = 2
	local caption = Style.Caption(chart, "Profit per day")
	caption:SetPoint("LEFT", chart, "TOPLEFT", 0, -headHeight / 2)
	chart.todayTotal = Style.Text(chart, Style.size.heading, "text", true)
	chart.todayTotal:SetPoint("LEFT", caption, "RIGHT", 12, 0)
	chart.rangeSwitch = Style.Segment(chart, { "7 days", "21 days", "All" }, function(index)
		chart.rangeIndex = index
		Planner.RefreshWindow()
	end)
	chart.plot = CreateFrame("Frame", nil, chart)
	chart.plot:SetPoint("TOPLEFT", valueRoom, -plotTop)
	local plot = chart.plot
	chart.lines = Chart.NewPool(function() return plot:CreateLine(nil, "ARTWORK") end)
	chart.gridLines = Chart.NewPool(function() return plot:CreateLine(nil, "BACKGROUND") end)
	chart.stems = Chart.NewPool(function() return plot:CreateLine(nil, "BORDER") end)
	chart.texts = Chart.NewPool(function() return Style.Text(chart, Style.size.caption, "textDim") end)
	chart.markers = Chart.NewPool(function() return createMarker(chart) end)
	chart.hits = Chart.NewPool(function()
		local hit = CreateFrame("Button", nil, plot)
		hit:SetFrameLevel(plot:GetFrameLevel() + 5)
		hit:SetScript("OnEnter", function(self)
			chart.cursor:ClearAllPoints()
			chart.cursor:SetPoint("TOP", plot, "TOPLEFT", self.x, markerRoom)
			chart.cursor:SetPoint("BOTTOM", plot, "BOTTOMLEFT", self.x, 0)
			chart.cursor:Show()
			chart.hoverDot:ClearAllPoints()
			chart.hoverDot:SetPoint("CENTER", plot, "BOTTOMLEFT", self.x, self.y or 0)
			chart.hoverDot:SetShown(self.y ~= nil)
			showDayTooltip(self, chart.history, self.day)
		end)
		hit:SetScript("OnLeave", function()
			chart.cursor:Hide()
			chart.hoverDot:Hide()
			GameTooltip:Hide()
		end)
		return hit
	end)
	chart.cursor = Style.Fill(plot, "OVERLAY", "white", 0.3)
	chart.cursor:Hide()
	chart.hoverDot = Chart.CreateDot(plot, "green")
	chart.hoverDot:Hide()
	chart.endDot = Chart.CreateDot(plot, "green")

	-- Fills the width, and of the height what the plot may take; returns the height it takes. Draws again only when the
	-- log, the day, the range or the size changed.
	function chart:Draw(width, height, clockNow)
		local plotHeight = math.floor(math.max(minPlotHeight, math.min(maxPlotHeight, height - plotTop - axisHeight)))
		local takenHeight = plotTop + plotHeight + axisHeight
		local history = Planner.ProfitHistory(rangeDays[self.rangeIndex] or nil, clockNow)
		local plotWidth = math.max(1, width - valueRoom - badgeOverhang)
		local key = table.concat({ tostring(history), self.rangeIndex, math.floor(plotWidth), plotHeight }, ":")
		if key == self.drawnKey then return takenHeight end
		self.drawnKey, self.history = key, history
		self.rangeSwitch:Select(self.rangeIndex)
		self.rangeSwitch:ClearAllPoints()
		self.rangeSwitch:SetPoint("RIGHT", self, "TOPLEFT", width, -headHeight / 2)
		self:SetSize(width, takenHeight)
		self.plot:SetSize(plotWidth, plotHeight)
		local savedToday = history.days[history.today]
		self.todayTotal:SetText(savedToday and Style.GoldText(savedToday.total, "profit") or "")
		self.cursor:SetWidth(Style.PixelSize())

		local firstDay, today = history.firstDay, history.today
		local span = math.max(1, today - firstDay)
		local function x(day) return (day - firstDay) / span * plotWidth end
		local high = 0
		for _, saved in pairs(history.days) do high = math.max(high, saved.total) end
		local step = Chart.NiceStep(math.max(high, 100) / 3)
		high = math.max(step, math.ceil(high / step) * step)
		-- A change day's icons stand on its point, or on the next saved day after it when that day has none.
		local function valueOn(day)
			if history.days[day] then return history.days[day].total end
			for later = day + 1, today do
				if history.days[later] then return history.days[later].total end
			end
			for earlier = day - 1, firstDay, -1 do
				if history.days[earlier] then return history.days[earlier].total end
			end
			return 0
		end
		-- The scale grows until every stack of icons fits under the room over the plot (a stack too tall for any scale
		-- stays as it is).
		for day, changes in pairs(history.changes) do
			local room = plotHeight + markerRoom - stemHeight - math.ceil(#changes / 2) * markerStep
			if room > 0 then high = math.max(high, valueOn(day) * plotHeight / room) end
		end
		-- The next nice step (1, 2, 5 times 10^n) until the scale has at most 5, so its 14 px labels do not crowd.
		high = math.ceil(high / step) * step
		while high / step > 5 do
			local magnitude = 10 ^ math.floor(math.log10(step) + 1e-9)
			local lead = step / magnitude
			step = (lead < 1.5 and 2 or lead < 3 and 5 or 10) * magnitude
			high = math.ceil(high / step) * step
		end
		local function y(value) return value / high * plotHeight end
		Chart.DrawAxes(self, high, step, plotWidth, plotHeight, span, function(daysAgo) return x(today - daysAgo) end)

		local lastDay
		for day = firstDay, today do
			local saved = history.days[day]
			if saved then
				if lastDay then
					Chart.DrawLine(self.lines, plot, x(lastDay), y(history.days[lastDay].total), x(day), y(saved.total), "green", 3, 1, true)
				end
				lastDay = day
			end
		end
		self.lines:Finish()
		self.endDot:SetShown(lastDay ~= nil)
		if lastDay then
			self.endDot:ClearAllPoints()
			self.endDot:SetPoint("CENTER", plot, "BOTTOMLEFT", x(lastDay), y(history.days[lastDay].total))
		end

		-- Two icons a line from the bottom left; a lone icon stands on the stem. A stack at the plot's edge moves inside it,
		-- so no icon leaves the card; its stem stays on the day.
		for day, changes in pairs(history.changes) do
			local sorted = sortedChanges(changes)
			local baseX, baseY = x(day), y(valueOn(day))
			local halfStack = (#sorted == 1 and markerSize or markerStep + markerSize) / 2
			local stackX = math.max(halfStack, math.min(baseX, plotWidth - halfStack - badgeOverhang))
			Chart.DrawLine(self.stems, plot, baseX, baseY, baseX, baseY + stemHeight, "white", 1, 0.3)
			for index, change in ipairs(sorted) do
				local marker = self.markers:Take()
				local column, line = (index - 1) % 2, math.floor((index - 1) / 2)
				local offsetX = #sorted == 1 and 0 or (column == 0 and -markerStep / 2 or markerStep / 2)
				local icon = cooldownLook(change.key)
				marker.icon:SetTexture(icon)
				Chart.SetColor(marker.edge, change.isGained and "green" or "redHi")
				marker.classRing:SetClass(change.class)
				marker.day = day
				marker:ClearAllPoints()
				marker:SetPoint("BOTTOM", plot, "BOTTOMLEFT", math.floor(stackX + offsetX + 0.5), math.floor(baseY + stemHeight + line * markerStep + 0.5))
			end
		end
		self.stems:Finish()
		self.markers:Finish()

		local dayWidth = plotWidth / span
		for day = firstDay, today do
			if history.days[day] or history.changes[day] then
				local hit = self.hits:Take()
				hit.day, hit.x = day, x(day)
				hit.y = history.days[day] and y(history.days[day].total) or nil
				hit:ClearAllPoints()
				hit:SetPoint("TOP", plot, "TOPLEFT", x(day), 0)
				hit:SetSize(math.max(4, dayWidth), plotHeight)
			end
		end
		self.hits:Finish()
		return takenHeight
	end
	return chart
end
