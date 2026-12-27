-- The Trends tab: on the left a search field over the groups Cooldowns (Profit per day and the crafts), Essences, Deals
-- and Favorites, or the items found; on the right
-- Profit per day (every cooldown compared) or one item's page: its price by day, recipe, best day, your auctions and
-- the weekday grids (Trends.lua).

local _, Planner = ...
local Style = Planner.Style

local listWidth, rowHeight, sparkWidth, sparkHeight = 336, 56, 64, 24
local searchHeight, maxResults = 36, 30
local groupHeight = 40
-- A list row's price older than this shows its age in amber.
local oldPriceSeconds = 24 * 3600
local chartHeight, axisHeight, valueRoom = 200, 24, 64
local barRowHeight, barHeight, barLabelWidth, barValueWidth = 30, 10, 48, 70
local cellHeight, cellGap, dayLabelWidth, gridMinCell = 30, 4, 36, 58
local boxGap, boxLineHeight = 32, 32
local blockCount = 6
local dayNames = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
local dayPlurals = { "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays", "Sundays" }
local blockNames = { "0-4", "4-8", "8-12", "12-16", "16-20", "20-24" }
local rangeDays = { 7, 21, false }
local compareIcon = "Interface\\Icons\\INV_Misc_PocketWatch_01"
local usualTooltip = "The middle lowest price of the 3 days before and the 3 days after. A centered window, so a rising market favors no weekday."

local Chart = Planner.Chart
local newPool, drawLine, dateText, agoText = Chart.NewPool, Chart.DrawLine, Chart.DateText, Chart.AgoText

local function profitText(copper)
	if not copper then return Style.Colorize("faint", "–") end
	return Style.GoldText(copper, "profit")
end

local function dayTime(trend, day) return trend.dayZero + day * 86400 + 12 * 3600 end

local function blockText(block) return string.format("%02d:00 - %02d:00", (block - 1) * 4, block * 4) end

-- An item icon with the item's tooltip; drawing sets icon.itemID. Inside a clickable row the row stays lit under it and
-- a left click is the row's.
local function itemIcon(parent, size, row)
	local icon = Style.Icon(parent, size)
	icon:EnableMouse(true)
	icon:SetScript("OnEnter", function(self)
		if row then
			row.highlight:SetShown(true)
			row:LockHighlight()
		end
		if not self.itemID then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.itemID)
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", function()
		if row then row:UnlockHighlight() end
		GameTooltip:Hide()
	end)
	if row then
		icon:SetScript("OnMouseUp", function(_, button)
			if button == "LeftButton" then row:Click() end
		end)
	end
	Planner.SearchItemOnRightClick(icon)
	return icon
end

-- "-12%": the last price against AH usual.
local function changeText(trend)
	if not (trend.lastSell and trend.usual) then return nil end
	return Planner.UsualChangeText(trend.lastSell, trend.usual)
end

----------------------------------------------------------------------------------------------------
-- The left list: groups that fold, a row per item
----------------------------------------------------------------------------------------------------
local function createListRow(parent, onClick)
	local row = CreateFrame("Button", nil, parent)
	row.wash = Style.Selection(row)
	Style.AddHighlight(row)
	row.icon = itemIcon(row, 32, row)
	row.icon:SetPoint("TOPLEFT", 12, -12)
	row.spark = CreateFrame("Frame", nil, row)
	row.spark:SetSize(sparkWidth, sparkHeight)
	row.spark:SetPoint("TOPRIGHT", -12, -16)
	row.sparkLines = newPool(function() return row.spark:CreateLine(nil, "ARTWORK") end)
	row.name = Style.Wrap(Style.Text(row, Style.size.body))
	row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 12, 2)
	row.name:SetPoint("RIGHT", row.spark, "LEFT", -8, 0)
	row.value = Style.Wrap(Style.Text(row, Style.size.caption))
	row.value:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
	row.value:SetPoint("RIGHT", row.spark, "LEFT", -8, 0)
	row:SetScript("OnClick", function(self) onClick(self.entry) end)
	Planner.SearchItemOnRightClick(row, function(self) return self.icon.itemID end)
	return row
end

-- Profit per day after the AH cut, for the days that have a sell price; an item's price per day.
local function drawSpark(row, trend, isItem)
	local points = {}
	for day = trend.firstDay, trend.today do
		if isItem and trend.sell[day] then
			points[#points + 1] = { day = day, profit = trend.sell[day] }
		elseif trend.sell[day] and trend.reagents[day] then
			points[#points + 1] = { day = day, profit = trend.sell[day] * (1 - Planner.auctionCut) - trend.reagents[day] }
		end
	end
	if #points >= 2 then
		local low, high = points[1].profit, points[1].profit
		for _, point in ipairs(points) do low, high = math.min(low, point.profit), math.max(high, point.profit) end
		local span = math.max(1, trend.today - trend.firstDay)
		local colorName = isItem and "trendSell" or (points[#points].profit < 0 and "redHi" or "green")
		local function x(point) return (point.day - trend.firstDay) / span * sparkWidth end
		local function y(point) return high > low and 3 + (point.profit - low) / (high - low) * (sparkHeight - 6) or sparkHeight / 2 end
		for index = 2, #points do
			drawLine(row.sparkLines, row.spark, x(points[index - 1]), y(points[index - 1]), x(points[index]), y(points[index]), colorName, 2, 0.85, true)
		end
	end
	row.sparkLines:Finish()
end

-- A group's title row: the name, its count, and on the right a note and a chevron (down folded, up open). A click folds
-- it. SetEmpty(true): nothing to open, so no chevron, no hover fill and no click.
local function createGroupHeader(parent, title, onClick)
	local header = CreateFrame("Button", nil, parent)
	header:SetHeight(groupHeight)
	Style.AddHighlight(header)
	header.chevron = Style.Glyph(header, "chevron", 12, "textDim")
	header.chevron:SetPoint("RIGHT", -12, 0)
	header.title = Style.Text(header, Style.size.body, "textDim", true)
	header.title:SetPoint("LEFT", 12, 0)
	header.title:SetText(title)
	header.count = Style.Text(header, Style.size.caption, "textDim")
	header.count:SetPoint("LEFT", header.title, "RIGHT", 8, 0)
	header.note = Style.Text(header, Style.size.caption, "textDim")
	local function paint(isHovered)
		local colorName = header.isEmpty and "faint" or isHovered and "text" or "textDim"
		Style.SetTextColor(header.title, colorName)
		Style.SetGlyph(header.chevron, "chevron", colorName)
	end
	function header:SetEmpty(isEmpty)
		if self.isEmpty == isEmpty then return end
		self.isEmpty = isEmpty
		self.title:SetFontObject(Style.FontObject(Style.size.body, not isEmpty))
		self.chevron:SetShown(not isEmpty)
		self.highlight:SetColor("white", isEmpty and 0 or 0.06)
		self.note:ClearAllPoints()
		self.note:SetPoint("RIGHT", isEmpty and -12 or -32, 0)
		paint(self:IsMouseOver())
	end
	header:HookScript("OnEnter", function() paint(true) end)
	-- Hidden under the mouse it gets no OnLeave.
	for _, scriptName in ipairs({ "OnLeave", "OnHide" }) do header:HookScript(scriptName, function() paint(false) end) end
	header:SetScript("OnClick", function(self)
		if self.isEmpty then return end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick(self)
	end)
	header:SetEmpty(false)
	return header
end

----------------------------------------------------------------------------------------------------
-- The values row and the chart: price by day, its low to high band and the reagent cost
----------------------------------------------------------------------------------------------------
local createDot = Chart.CreateDot

-- "▬ Sells for 37.00g   ▬ Reagents 9.75g   Profit +27.31g   AH usual 36.10g   Scanned 3 h ago": the last prices, which
-- also name the chart's lines. The parts wrap to a second line when the card is narrow.
local valueParts = { { "Sells for", "trendSell" }, { "Reagents", "trendReagents" }, { "Profit" }, { "AH usual" }, { "Scanned" } }
local function createValues(parent)
	local values = CreateFrame("Frame", nil, parent)
	values:SetHeight(24)
	values.texts, values.parts = {}, {}
	for index, part in ipairs(valueParts) do
		local swatch
		if part[2] then
			swatch = CreateFrame("Frame", nil, values)
			swatch:SetSize(16, 4)
			Style.Pill(swatch, 4, part[2], 1, "ARTWORK")
		end
		local label = Style.Text(values, Style.size.body, "textDim")
		label:SetText(part[1])
		local value = Style.Text(values, Style.size.body, "text", true)
		value:SetPoint("LEFT", label, "RIGHT", 8, 0)
		values.texts[index] = value
		values.parts[index] = { swatch = swatch, label = label, value = value }
	end
	-- AH usual says what it is on hover.
	local usual = values.parts[4]
	local hit = CreateFrame("Frame", nil, values)
	hit:SetPoint("TOPLEFT", usual.label, "TOPLEFT", 0, 4)
	hit:SetPoint("BOTTOMRIGHT", usual.value, "BOTTOMRIGHT", 0, -4)
	hit:EnableMouse(true)
	hit:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("AH usual", 1, 1, 1)
		local dim = Style.color.textDim
		GameTooltip:AddLine(usualTooltip, dim[1], dim[2], dim[3], true)
		Style.ShowTooltip()
	end)
	hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return values
end

-- Places the shown parts left to right, a new line when one does not fit. Returns the height.
local function layoutValues(values, shownParts, width)
	local x, y = 0, 0
	for index, part in ipairs(values.parts) do
		local isShown = shownParts[index]
		if part.swatch then part.swatch:SetShown(isShown) end
		part.label:SetShown(isShown)
		part.value:SetShown(isShown)
		if isShown then
			local partWidth = (part.swatch and 24 or 0) + Style.StringWidth(part.label, part.label:GetText()) + 8
				+ Style.StringWidth(part.value, part.value:GetText())
			if x > 0 and x + partWidth > width then x, y = 0, y + 28 end
			if part.swatch then
				part.swatch:ClearAllPoints()
				part.swatch:SetPoint("LEFT", values, "TOPLEFT", x, -y - 12)
			end
			part.label:ClearAllPoints()
			part.label:SetPoint("LEFT", values, "TOPLEFT", x + (part.swatch and 24 or 0), -y - 12)
			x = x + partWidth + 28
		end
	end
	values:SetHeight(y + 24)
	return y + 24
end

-- "3 h ago" from the planner's own scan times, else the day of the last price ("2 days ago").
local function scannedText(trend)
	if not trend.lastSellDay then return "–" end
	if trend.lastScanAt and math.floor((trend.lastScanAt - trend.dayZero) / 86400) >= trend.lastSellDay then
		local minutes = math.max(0, math.floor((time() - trend.lastScanAt) / 60))
		if minutes < 60 then return minutes .. " min ago" end
		if minutes < 24 * 60 then return math.floor(minutes / 60) .. " h ago" end
	end
	return agoText(trend.today - trend.lastSellDay):lower()
end

local function showDayTooltip(owner, trend, day)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local dim, text = Style.color.textDim, Style.color.text
	GameTooltip:SetText(dateText(dayTime(trend, day)) .. "  " .. Style.Colorize("textDim", agoText(trend.today - day)), 1, 1, 1)
	local sell, high, cost = trend.sell[day], trend.high[day], trend.reagents[day]
	if sell then GameTooltip:AddDoubleLine(high and "Lowest" or "Sells for", Style.GoldText(sell), text[1], text[2], text[3], 1, 1, 1) end
	if high then GameTooltip:AddDoubleLine("Highest", Style.GoldText(high), text[1], text[2], text[3], 1, 1, 1) end
	if cost then GameTooltip:AddDoubleLine("Reagents", Style.GoldText(cost), text[1], text[2], text[3], 1, 1, 1) end
	if sell and cost then GameTooltip:AddDoubleLine("Profit", Style.GoldText(sell * (1 - Planner.auctionCut) - cost, "profit"), text[1], text[2], text[3]) end
	local scans = trend.scans[day]
	if scans then
		local clocks = {}
		for index, at in ipairs(scans) do clocks[index] = date("%H:%M", at) end
		GameTooltip:AddLine("Scanned " .. table.concat(clocks, ", "), dim[1], dim[2], dim[3], true)
	end
	Style.ShowTooltip()
end

local function createChart(parent)
	local chart = CreateFrame("Frame", nil, parent)
	chart:SetHeight(chartHeight + axisHeight)
	chart.plot = CreateFrame("Frame", nil, chart)
	chart.plot:SetPoint("TOPLEFT", valueRoom, 0)
	chart.plot:SetPoint("TOPRIGHT", -8, 0)
	chart.plot:SetHeight(chartHeight)
	local plot = chart.plot
	chart.lines = newPool(function() return plot:CreateLine(nil, "ARTWORK") end)
	chart.gridLines = newPool(function() return plot:CreateLine(nil, "BACKGROUND") end)
	chart.band = newPool(function() return plot:CreateTexture(nil, "BORDER") end)
	chart.texts = newPool(function() return Style.Text(chart, Style.size.caption, "textDim") end)
	chart.hits = newPool(function()
		local hit = CreateFrame("Button", nil, plot)
		hit:SetFrameLevel(plot:GetFrameLevel() + 5)
		hit:SetScript("OnEnter", function(self)
			chart.cursor:ClearAllPoints()
			chart.cursor:SetPoint("TOP", plot, "TOPLEFT", self.x, 0)
			chart.cursor:SetPoint("BOTTOM", plot, "BOTTOMLEFT", self.x, 0)
			chart.cursor:Show()
			for key, dot in pairs(chart.hoverDots) do
				dot:ClearAllPoints()
				dot:SetPoint("CENTER", plot, "BOTTOMLEFT", self.x, self.y[key] or 0)
				dot:SetShown(self.y[key] ~= nil)
			end
			showDayTooltip(self, chart.trend, self.day)
		end)
		hit:SetScript("OnLeave", function()
			chart.cursor:Hide()
			for _, dot in pairs(chart.hoverDots) do dot:Hide() end
			GameTooltip:Hide()
		end)
		return hit
	end)
	chart.cursor = Style.Fill(plot, "OVERLAY", "white", 0.3)
	chart.cursor:SetWidth(Style.PixelSize())
	chart.cursor:Hide()
	chart.hoverDots = { sell = createDot(plot, "trendSell"), reagents = createDot(plot, "trendReagents") }
	chart.endDots = { sell = createDot(plot, "trendSell"), reagents = createDot(plot, "trendReagents") }
	for _, dot in pairs(chart.hoverDots) do dot:Hide() end
	chart.empty = Style.Text(chart, Style.size.body, "faint")
	chart.empty:SetPoint("CENTER", plot)
	chart.empty:SetText("No AH prices yet")
	return chart
end

-- The low to high band between two days with both: thin slices, each as tall as the band at its middle.
local function drawBand(chart, x, y, trend)
	local lastDay
	for day = trend.firstDay, trend.today do
		if trend.high[day] then
			if lastDay then
				local x0, x1 = x(lastDay), x(day)
				local slices = math.max(1, math.ceil((x1 - x0) / 4))
				local sliceWidth = (x1 - x0) / slices
				for slice = 1, slices do
					local share = (slice - 0.5) / slices
					local low = trend.sell[lastDay] + (trend.sell[day] - trend.sell[lastDay]) * share
					local high = trend.high[lastDay] + (trend.high[day] - trend.high[lastDay]) * share
					local texture = chart.band:Take()
					Chart.SetColor(texture, "trendSell", 0.2)
					texture:ClearAllPoints()
					texture:SetPoint("BOTTOMLEFT", chart.plot, "BOTTOMLEFT", x0 + (slice - 1) * sliceWidth, y(low))
					texture:SetSize(sliceWidth + 0.01, math.max(0.01, y(high) - y(low)))
				end
			end
			lastDay = day
		end
	end
	chart.band:Finish()
end

local function drawChart(chart, trend, width)
	chart.trend = trend
	local plotWidth = math.max(1, width - valueRoom - 8)
	local low, high
	for day = trend.firstDay, trend.today do
		for _, value in ipairs({ trend.sell[day] or false, trend.high[day] or false, trend.reagents[day] or false }) do
			if value then low, high = math.min(low or value, value), math.max(high or value, value) end
		end
	end
	chart.empty:SetShown(not low)
	if not low then
		for _, pool in ipairs({ chart.lines, chart.gridLines, chart.band, chart.texts, chart.hits }) do pool:Finish() end
		for _, dot in pairs(chart.endDots) do dot:Hide() end
		return
	end
	-- From 0, so the gap between the lines shows the profit at its true size.
	local step = Chart.NiceStep(high / 3)
	low, high = 0, math.ceil(high / step) * step
	local span = math.max(1, trend.today - trend.firstDay)
	local function x(day) return (day - trend.firstDay) / span * plotWidth end
	local function y(value) return (value - low) / (high - low) * chartHeight end
	local pixel = Style.PixelSize()
	Chart.DrawAxes(chart, high, step, plotWidth, chartHeight, span, function(daysAgo) return x(trend.today - daysAgo) end)
	drawBand(chart, x, y, trend)

	for _, series in ipairs({ { "reagents", "trendReagents" }, { "sell", "trendSell" } }) do
		local key, colorName = series[1], series[2]
		local lastDay
		for day = trend.firstDay, trend.today do
			if trend[key][day] then
				if lastDay then drawLine(chart.lines, chart.plot, x(lastDay), y(trend[key][lastDay]), x(day), y(trend[key][day]), colorName, 3, 1, true) end
				lastDay = day
			end
		end
		local dot = chart.endDots[key]
		dot:SetShown(lastDay ~= nil)
		if lastDay then
			dot:ClearAllPoints()
			dot:SetPoint("CENTER", chart.plot, "BOTTOMLEFT", x(lastDay), y(trend[key][lastDay]))
		end
	end
	chart.lines:Finish()
	chart.cursor:SetWidth(pixel)

	local dayWidth = plotWidth / span
	for day = trend.firstDay, trend.today do
		local hit = chart.hits:Take()
		hit.day, hit.x = day, x(day)
		hit.y = { sell = trend.sell[day] and y(trend.sell[day]), reagents = trend.reagents[day] and y(trend.reagents[day]) }
		hit:ClearAllPoints()
		hit:SetPoint("TOP", chart.plot, "TOPLEFT", x(day), 0)
		hit:SetSize(math.max(4, dayWidth), chartHeight)
	end
	chart.hits:Finish()
end

----------------------------------------------------------------------------------------------------
-- Weekday bars (Best day), the best one green
----------------------------------------------------------------------------------------------------
-- A price of a cell at today's level: the cell's distance from AH usual applied to today's AH usual.
local function cellPrice(normal, cell)
	return normal and cell and cell.change and normal * (1 + cell.change) or nil
end

local function showCellTooltip(owner, title, price, countText)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(title, 1, 1, 1)
	local dim = Style.color.textDim
	if price then GameTooltip:AddLine(Style.GoldText(price), 1, 1, 1) end
	GameTooltip:AddLine(countText, dim[1], dim[2], dim[3], true)
	GameTooltip:AddLine("Each price is compared with its own AH usual, so a price that rose or fell all month counts the same.", dim[1], dim[2], dim[3], true)
	Style.ShowTooltip()
end

local function countText(cell, row)
	if cell.scans then
		local days = cell.dateCount .. (row and (" " .. (cell.dateCount == 1 and dayNames[row] or dayPlurals[row])) or (cell.dateCount == 1 and " day" or " days"))
		return cell.scans .. (cell.scans == 1 and " scan on " or " scans on ") .. days
	end
	return "Lowest price of " .. cell.dateCount .. " " .. (cell.dateCount == 1 and dayNames[row] or dayPlurals[row])
end

local function createBarList(parent, labels)
	local list = CreateFrame("Frame", nil, parent)
	list:SetHeight(#labels * barRowHeight)
	list.rows = {}
	for index, labelText in ipairs(labels) do
		local row = CreateFrame("Frame", nil, list)
		row:SetHeight(barRowHeight)
		row:SetPoint("TOPLEFT", 0, -(index - 1) * barRowHeight)
		row:SetPoint("RIGHT")
		row:EnableMouse(true)
		row.label = Style.Text(row, Style.size.body, "textDim")
		row.label:SetPoint("LEFT")
		row.label:SetText(labelText)
		row.value = Style.Text(row, Style.size.body, "textDim")
		row.value:SetJustifyH("RIGHT")
		row.value:SetPoint("RIGHT")
		row.track = CreateFrame("Frame", nil, row)
		row.track:SetPoint("LEFT", barLabelWidth, 0)
		row.track:SetPoint("RIGHT", -barValueWidth - 12, 0)
		row.track:SetHeight(barHeight)
		row.bar = CreateFrame("Frame", nil, row.track)
		row.bar:SetPoint("TOPLEFT")
		row.bar:SetPoint("BOTTOMLEFT")
		row.barFill = Style.Pill(row.bar, barHeight, "white", 0.14, "ARTWORK")
		row.none = Style.Text(row, Style.size.caption, "faint")
		row.none:SetPoint("LEFT", barLabelWidth, 0)
		row.none:SetText("no scans yet")
		row:SetScript("OnEnter", function(self)
			if self.cell and self.cell.change then showCellTooltip(self, self.title, self.price, countText(self.cell, self.weekdayRow)) end
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		list.rows[index] = row
	end
	return list
end

-- cells: one per row; isBuy: the lowest is best, else the highest.
local function drawBarList(list, cells, normal, isBuy, titles, weekdayRows)
	local prices, best, highest, lowest = {}, nil, 0, math.huge
	for index, cell in ipairs(cells) do
		prices[index] = cellPrice(normal, cell)
		if prices[index] then
			highest, lowest = math.max(highest, prices[index]), math.min(lowest, prices[index])
			if not best or (isBuy and prices[index] < prices[best]) or (not isBuy and prices[index] > prices[best]) then best = index end
		end
	end
	-- No green when every price is within 1%: then no time is better.
	if highest - lowest < 0.01 * highest then best = nil end
	local trackWidth = math.max(1, list:GetWidth() - barLabelWidth - barValueWidth - 12)
	for index, row in ipairs(list.rows) do
		local price, isBest = prices[index], index == best
		row.cell, row.price, row.title, row.weekdayRow, row.isBest = cells[index], price, titles[index], weekdayRows and index or nil, isBest
		row.track:SetShown(price ~= nil)
		row.value:SetShown(price ~= nil)
		row.none:SetShown(price == nil)
		row.label:SetFontObject(Style.FontObject(Style.size.body, isBest))
		Style.SetTextColor(row.label, isBest and "text" or (price and "textDim" or "faint"))
		if price then
			row.bar:SetWidth(math.max(barHeight, math.floor(trackWidth * price / highest + 0.5)))
			row.barFill:SetColor(isBest and "green" or "white", isBest and 1 or 0.14)
			row.value:SetFontObject(Style.FontObject(Style.size.body, isBest))
			Style.SetTextColor(row.value, isBest and "text" or "textDim")
			row.value:SetText(Style.GoldText(price))
		end
	end
end

----------------------------------------------------------------------------------------------------
-- The grid: weekday rows, a column per 4 hours and All day; the 3 best cells green
----------------------------------------------------------------------------------------------------
local function createGrid(parent, title, isBuy)
	local grid = CreateFrame("Frame", nil, parent)
	grid:SetHeight(34 + 22 + 7 * (cellHeight + cellGap))
	grid.isBuy = isBuy
	grid.icon = itemIcon(grid, 24)
	grid.icon:SetPoint("TOPLEFT")
	grid.title = Style.Text(grid, Style.size.body, "text", true)
	grid.title:SetPoint("LEFT", grid.icon, "RIGHT", 10, 0)
	grid.title:SetText(title)
	grid.heads = {}
	for column = 1, blockCount + 1 do
		local head = Style.Text(grid, Style.size.caption, column > blockCount and "textDim" or "faint")
		head:SetJustifyH("CENTER")
		head:SetText(blockNames[column] or "All day")
		grid.heads[column] = head
	end
	grid.cells = {}
	for row = 1, 7 do
		local dayLabel = Style.Text(grid, Style.size.caption, "textDim")
		dayLabel:SetText(dayNames[row])
		dayLabel:SetPoint("LEFT", grid, "TOPLEFT", 0, -(56 + (row - 1) * (cellHeight + cellGap) + cellHeight / 2))
		grid.cells[row] = {}
		for column = 1, blockCount + 1 do
			local cell = CreateFrame("Frame", nil, grid)
			cell:SetHeight(cellHeight)
			cell:EnableMouse(true)
			cell.fill = Style.RoundedFill(cell, Style.radius.control)
			cell.label = Style.Text(cell, Style.size.caption, "textDim")
			cell.label:SetPoint("CENTER")
			cell.weekdayRow, cell.block = row, column
			cell:SetScript("OnEnter", function(self)
				if not (self.data and self.data.change) then return end
				local when = dayPlurals[self.weekdayRow] .. (self.block <= blockCount and ("  " .. blockText(self.block)) or "")
				showCellTooltip(self, when, self.price, countText(self.data, self.weekdayRow))
			end)
			cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
			grid.cells[row][column] = cell
		end
	end
	return grid
end

local function layoutGrid(grid, width)
	local columnWidth = math.floor((width - dayLabelWidth - blockCount * cellGap - 8) / (blockCount + 1))
	for column = 1, blockCount + 1 do
		local left = dayLabelWidth + (column - 1) * (columnWidth + cellGap) + (column > blockCount and 8 or 0)
		grid.heads[column]:ClearAllPoints()
		grid.heads[column]:SetPoint("TOPLEFT", left, -34)
		grid.heads[column]:SetWidth(columnWidth)
		for row = 1, 7 do
			local cell = grid.cells[row][column]
			cell:ClearAllPoints()
			cell:SetPoint("TOPLEFT", left, -(56 + (row - 1) * (cellHeight + cellGap)))
			cell:SetWidth(columnWidth)
		end
	end
end

local function drawGrid(grid, cells, normal, iconItemID)
	grid.icon:SetIcon(C_Item.GetItemIconByID(iconItemID))
	grid.icon.itemID = iconItemID
	local ranked = {}
	for row = 1, 7 do
		for block = 1, blockCount do
			local price = cellPrice(normal, cells[row][block])
			if price then ranked[#ranked + 1] = { row = row, block = block, price = price } end
		end
	end
	table.sort(ranked, function(left, right)
		if grid.isBuy then return left.price < right.price end
		return left.price > right.price
	end)
	local rankOf = {}
	local isSpread = #ranked > 1 and math.abs(ranked[1].price - ranked[#ranked].price) >= 0.01 * math.max(ranked[1].price, ranked[#ranked].price)
	for rank = 1, isSpread and math.min(3, #ranked) or 0 do rankOf[ranked[rank].row .. ":" .. ranked[rank].block] = rank end
	for row = 1, 7 do
		for column = 1, blockCount + 1 do
			local cell, isDay = grid.cells[row][column], column > blockCount
			local data = isDay and cells[row].day or cells[row][column]
			local price = cellPrice(normal, data)
			local rank = not isDay and rankOf[row .. ":" .. column]
			cell.data, cell.price = data, price
			cell.fill:SetShown(price ~= nil and not isDay)
			if rank then
				cell.fill:SetColor("green", ({ 1, 0.7, 0.5 })[rank])
				cell.label:SetFontObject(Style.FontObject(Style.size.caption, true))
				Style.SetTextColor(cell.label, "ink")
				cell.label:SetText(Style.GoldText(price, "plain"))
			elseif price then
				cell.fill:SetColor("white", 0.04)
				cell.label:SetFontObject(Style.FontObject(Style.size.caption, false))
				Style.SetTextColor(cell.label, "textDim")
				cell.label:SetText(Style.GoldText(price))
			else
				cell.label:SetFontObject(Style.FontObject(Style.size.caption, false))
				Style.SetTextColor(cell.label, "faint")
				cell.label:SetText("–")
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Profit per day: every cooldown in one table, best first, and its profit per day by day
----------------------------------------------------------------------------------------------------
local compareRowHeight, compareHeadHeight, compareValueWidth, compareVsWidth = 48, 28, 80, 64

local function rowIcon(row)
	return row.itemID and C_Item.GetItemIconByID(row.itemID) or C_Spell.GetSpellTexture(row.spellID)
end

local function showCompareRowTooltip(owner, row)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local dim, text = Style.color.textDim, Style.color.text
	GameTooltip:AddDoubleLine((row.best or row).name, row.hours .. " h", 1, 1, 1, dim[1], dim[2], dim[3])
	if row.cooldown.key == "transmute" then GameTooltip:AddLine("One shared cooldown for every transmute", dim[1], dim[2], dim[3], true) end
	GameTooltip:AddLine(" ")
	if row.essences then
		GameTooltip:AddLine(row.cooldown.yields.min .. " to " .. row.cooldown.yields.max .. " of one essence, " .. row.count .. " on average",
			dim[1], dim[2], dim[3], true)
		for _, essence in ipairs(row.essences) do
			GameTooltip:AddDoubleLine("|T" .. C_Item.GetItemIconByID(essence.itemID) .. ":18:18|t " .. essence.name,
				essence.price and Style.GoldText(essence.price) or Style.Colorize("faint", "–"), text[1], text[2], text[3], 1, 1, 1)
		end
	else
		local trend = row.trend
		GameTooltip:AddDoubleLine("Sells for", trend.lastSell and Style.GoldText(trend.lastSell) or "–", text[1], text[2], text[3], 1, 1, 1)
		GameTooltip:AddDoubleLine("Reagents", trend.lastCost and Style.GoldText(trend.lastCost) or "–", text[1], text[2], text[3], 1, 1, 1)
	end
	GameTooltip:AddDoubleLine("Profit after the AH cut", profitText(row.profit), text[1], text[2], text[3], 1, 1, 1)
	Style.ShowTooltip()
end

local function createCompareTable(parent)
	local table_ = CreateFrame("Frame", nil, parent)
	table_.heads = {}
	for index, title in ipairs({ "Cooldown", "Profit", "Per day", "vs best" }) do
		local head = Style.Text(table_, Style.size.caption, "faint")
		head:SetJustifyH("RIGHT")
		head:SetText(title)
		table_.heads[index] = head
	end
	table_.headLine = Style.Hairline(table_, Style.tableLine.head)
	table_.headLine:SetPoint("TOPLEFT", 0, -compareHeadHeight)
	table_.headLine:SetPoint("TOPRIGHT", 0, -compareHeadHeight)
	table_.rows = {}
	return table_
end

-- A click opens the craft's page (the Transmute row the best transmute's); Dedicated Study has none.
local function rowCraft(data)
	return data.craft or data.best and data.best.craft
end

local function createCompareRow(table_, onOpen)
	local row = CreateFrame("Button", nil, table_)
	row:SetHeight(compareRowHeight)
	row.hover = Style.RoundedFill(row, Style.radius.control)
	row.hover:SetColor("white", 0.05)
	row.hover:SetShown(false)
	row.swatch = CreateFrame("Frame", nil, row)
	row.swatch:SetSize(16, 4)
	row.swatch:SetPoint("LEFT", 0, 0)
	row.swatchFill = Style.Pill(row.swatch, 4, "white", 1, "ARTWORK")
	row.wash = Style.Fill(row, "BACKGROUND", "white", 0.03)
	row.wash:SetAllPoints(row)
	row.icon = Style.Icon(row, 28)
	row.name = Style.Text(row, Style.size.body)
	Style.Wrap(row.name, 2)
	-- The Transmute row: the best transmute's name under it, and the fold with the count of the other transmutes.
	row.best = Style.Text(row, Style.size.caption, "textDim")
	row.best:SetPoint("TOPLEFT", row.icon, "RIGHT", 12, -3)
	row.fold = CreateFrame("Button", nil, row)
	row.fold:SetHeight(20)
	row.fold.pill = Style.Pill(row.fold, 20, "white", 0.08)
	row.fold.chevron = Style.Glyph(row.fold, "chevron", 12, "textDim")
	row.fold.chevron:SetPoint("LEFT", 9, 0)
	row.fold.count = Style.Text(row.fold, Style.size.caption, "textDim")
	row.fold.count:SetPoint("LEFT", row.fold.chevron, "RIGHT", 4, 0)
	row.fold:SetScript("OnClick", function(self) self.onClick() end)
	row.fold:SetScript("OnEnter", function(self) self.pill:SetColor("white", 0.14) end)
	row.fold:SetScript("OnLeave", function(self) self.pill:SetColor("white", 0.08) end)
	row.vsBest = Style.Text(row, Style.size.caption, "textDim")
	row.vsBest:SetJustifyH("RIGHT")
	row.vsBest:SetPoint("RIGHT")
	row.vsBest:SetWidth(compareVsWidth)
	row.bestChip = Style.Chip(row, "green")
	row.bestChip:Set("green", "Best")
	row.bestChip:SetPoint("RIGHT")
	row.hours = Style.Text(row, Style.size.body, "textDim")
	row.hours:SetJustifyH("RIGHT")
	row.profit = Style.Text(row, Style.size.body)
	row.profit:SetJustifyH("RIGHT")
	row.track = CreateFrame("Frame", nil, row)
	row.track:SetHeight(barHeight)
	row.bar = CreateFrame("Frame", nil, row.track)
	row.bar:SetPoint("TOPLEFT")
	row.bar:SetPoint("BOTTOMLEFT")
	row.barFill = Style.Pill(row.bar, barHeight, "white", 0.14, "ARTWORK")
	row.perDay = Style.Text(row, Style.size.body)
	row.perDay:SetJustifyH("RIGHT")
	row.perDay:SetPoint("RIGHT", -compareVsWidth - 12, 0)
	row.perDay:SetWidth(compareValueWidth)
	row.line = Style.Hairline(row, Style.tableLine.row)
	row.line:SetPoint("BOTTOMLEFT")
	row.line:SetPoint("BOTTOMRIGHT")
	row:SetScript("OnEnter", function(self)
		self.hover:SetShown(rowCraft(self.data) ~= nil)
		showCompareRowTooltip(self, self.data)
	end)
	row:SetScript("OnLeave", function(self)
		self.hover:SetShown(false)
		GameTooltip:Hide()
	end)
	row:SetScript("OnClick", function(self)
		if rowCraft(self.data) then onOpen(rowCraft(self.data)) end
	end)
	Planner.SearchItemOnRightClick(row, function(self) return self.data.itemID, (self.data.best or self.data).name end)
	return row
end

-- The table's rows: every cooldown, and when the Transmute row is open the other transmutes under it.
local function compareTableRows(comparison, isTransmuteOpen)
	local list = {}
	for _, row in ipairs(comparison.rows) do
		list[#list + 1] = row
		if row.transmutes and isTransmuteOpen then
			for index = 2, #row.transmutes do list[#list + 1] = row.transmutes[index] end
		end
	end
	return list
end

-- A transmute that never made a profit in the range has no line on the chart, so no swatch.
local function hasProfitDay(row)
	for _, value in pairs(row.byDay) do
		if value > 0 then return true end
	end
	return false
end

-- The chart's lines: every cooldown; the Transmute row as the best transmute of each day, or when open every transmute.
local function compareChartLines(comparison, isTransmuteOpen)
	local lines = {}
	for _, row in ipairs(comparison.rows) do
		if row.transmutes and isTransmuteOpen then
			for _, transmute in ipairs(row.transmutes) do
				if hasProfitDay(transmute) then lines[#lines + 1] = transmute end
			end
		else
			lines[#lines + 1] = row
		end
	end
	-- Best first, so the chart draws the best on top.
	table.sort(lines, function(left, right)
		if (left.perDay or -math.huge) ~= (right.perDay or -math.huge) then return (left.perDay or -math.huge) > (right.perDay or -math.huge) end
		return left.order < right.order
	end)
	return lines
end

-- Columns from the right: vs best, Per day (bar and value), Profit, Cooldown; the name takes the rest. vs best compares
-- with the top row of the whole table, the transmutes under the Transmute row too.
local function drawCompareTable(table_, comparison, width, isTransmuteOpen, onToggleTransmute, onOpen)
	local perDayRight = width - compareVsWidth - 12
	local perDayWidth = math.max(150, math.floor(perDayRight * 0.27))
	local profitRight = perDayRight - perDayWidth - 24
	local hoursRight = profitRight - 90 - 16
	local columns = { { hoursRight, 80 }, { profitRight, 90 }, { perDayRight, perDayWidth }, { width, compareVsWidth } }
	for index, head in ipairs(table_.heads) do
		head:ClearAllPoints()
		head:SetPoint("BOTTOMRIGHT", table_, "TOPLEFT", columns[index][1], -compareHeadHeight + 6)
		head:SetWidth(columns[index][2])
	end
	-- The longest bar is the best per day; a loss has no bar.
	local best = comparison.rows[1] and comparison.rows[1].perDay
	local isBestAhead = best and best > 0 and #comparison.rows > 1 and best > (comparison.rows[2].perDay or -math.huge) or false
	local trackWidth = math.max(1, perDayWidth - compareValueWidth - 12)
	local list = compareTableRows(comparison, isTransmuteOpen)
	for index, data in ipairs(list) do
		local row = table_.rows[index] or createCompareRow(table_, onOpen)
		table_.rows[index] = row
		row.data = data
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -compareHeadHeight - (index - 1) * compareRowHeight)
		row:SetWidth(width)
		row:Show()
		local isGroup = data.transmutes ~= nil
		local isSub = not isGroup and data.cooldown.key == "transmute"
		-- Open, the Transmute row is the best transmute's own line.
		local lineRow = isGroup and isTransmuteOpen and data.best or data
		row.swatch:SetShown(not (isSub or isGroup and isTransmuteOpen) or hasProfitDay(lineRow))
		row.swatchFill:SetColor(data.colorName, 1)
		row.wash:SetShown(isSub or isGroup and isTransmuteOpen)
		row.icon:SetIcon(rowIcon(data))
		row.icon:ClearAllPoints()
		row.icon:SetPoint("LEFT", isSub and 44 or 28, 0)
		row.name:ClearAllPoints()
		row.name:SetText(data.name)
		row.best:SetShown(isGroup)
		row.fold:SetShown(isGroup)
		if isGroup then
			row.name:SetPoint("BOTTOMLEFT", row.icon, "RIGHT", 12, 1)
			row.best:SetText(data.best.name)
			row.fold.count:SetText(tostring(#data.transmutes - 1))
			row.fold:SetWidth(math.ceil(9 + 12 + 4 + row.fold.count:GetStringWidth() + 10))
			row.fold:ClearAllPoints()
			row.fold:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
			row.fold.chevron:SetRotation(isTransmuteOpen and math.pi or 0)
			row.fold.onClick = onToggleTransmute
		else
			row.name:SetPoint("LEFT", row.icon, "RIGHT", 12, 0)
			row.name:SetPoint("RIGHT", row, "LEFT", hoursRight - 60 - 12, 0)
		end
		row.hours:ClearAllPoints()
		row.hours:SetPoint("RIGHT", row, "LEFT", hoursRight, 0)
		row.hours:SetWidth(60)
		row.hours:SetText(data.hours .. " h")
		row.profit:ClearAllPoints()
		row.profit:SetPoint("RIGHT", row, "LEFT", profitRight, 0)
		row.profit:SetWidth(90)
		row.profit:SetText(profitText(data.profit))
		row.track:ClearAllPoints()
		row.track:SetPoint("LEFT", row, "LEFT", perDayRight - perDayWidth, 0)
		row.track:SetWidth(trackWidth)
		local isBest = index == 1 and isBestAhead
		row.isBest = isBest
		local hasBar = data.perDay ~= nil and data.perDay > 0 and best ~= nil and best > 0
		row.track:SetShown(hasBar)
		if hasBar then
			row.bar:SetWidth(math.max(barHeight, math.floor(trackWidth * math.min(1, data.perDay / best) + 0.5)))
			row.barFill:SetColor(isBest and "green" or "white", isBest and 1 or 0.14)
		end
		row.perDay:SetFontObject(Style.FontObject(Style.size.body, isBest))
		row.perDay:SetText(profitText(data.perDay))
		row.bestChip:SetShown(isBest)
		local isBehind = hasBar and data.perDay < best
		row.vsBest:SetShown(isBehind)
		-- Never "-0%" or "-100%": a row a little behind or a little in profit still reads as such.
		if isBehind then row.vsBest:SetText(string.format("-%d%%", math.min(99, math.max(1, math.floor((1 - data.perDay / best) * 100 + 0.5))))) end
		row.line:SetShown(index < #list)
	end
	for index = #list + 1, #table_.rows do table_.rows[index]:Hide() end
	table_:SetHeight(compareHeadHeight + #list * compareRowHeight)
end

local function showCompareDayTooltip(owner, comparison, day, lines)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local text = Style.color.text
	GameTooltip:SetText(dateText(dayTime(comparison, day)) .. "  " .. Style.Colorize("textDim", agoText(comparison.today - day)), 1, 1, 1)
	local rows = {}
	for _, row in ipairs(lines) do
		if row.byDay[day] then rows[#rows + 1] = row end
	end
	table.sort(rows, function(left, right) return left.byDay[day] > right.byDay[day] end)
	for _, row in ipairs(rows) do
		-- The Transmute line names the transmute that was best that day.
		local shown = row.bestByDay and row.bestByDay[day] or row
		local label = row.bestByDay and ("Transmute: " .. shown.name) or row.name
		GameTooltip:AddDoubleLine("|T" .. rowIcon(shown) .. ":18:18|t " .. label, Style.GoldText(row.byDay[day], "profit"), text[1], text[2], text[3], 1, 1, 1)
	end
	Style.ShowTooltip()
end

local function createCompareChart(parent)
	local chart = CreateFrame("Frame", nil, parent)
	chart:SetHeight(chartHeight + axisHeight)
	chart.plot = CreateFrame("Frame", nil, chart)
	chart.plot:SetPoint("TOPLEFT", valueRoom, 0)
	chart.plot:SetPoint("TOPRIGHT", -8, 0)
	chart.plot:SetHeight(chartHeight)
	local plot = chart.plot
	chart.lines = newPool(function() return plot:CreateLine(nil, "ARTWORK") end)
	chart.gridLines = newPool(function() return plot:CreateLine(nil, "BACKGROUND") end)
	chart.texts = newPool(function() return Style.Text(chart, Style.size.caption, "textDim") end)
	chart.endDots = newPool(function() return createDot(plot, "white") end)
	chart.hits = newPool(function()
		local hit = CreateFrame("Button", nil, plot)
		hit:SetFrameLevel(plot:GetFrameLevel() + 5)
		hit:SetScript("OnEnter", function(self)
			chart.cursor:ClearAllPoints()
			chart.cursor:SetPoint("TOP", plot, "TOPLEFT", self.x, 0)
			chart.cursor:SetPoint("BOTTOM", plot, "BOTTOMLEFT", self.x, 0)
			chart.cursor:Show()
			showCompareDayTooltip(self, chart.comparison, self.day, chart.drawnLines)
		end)
		hit:SetScript("OnLeave", function()
			chart.cursor:Hide()
			GameTooltip:Hide()
		end)
		return hit
	end)
	chart.cursor = Style.Fill(plot, "OVERLAY", "white", 0.3)
	chart.cursor:Hide()
	chart.empty = Style.Text(chart, Style.size.body, "faint")
	chart.empty:SetPoint("CENTER", plot)
	chart.empty:SetText("No AH prices yet")
	return chart
end

-- From 0: a day at a loss sits on the 0 line.
local function drawCompareChart(chart, comparison, width, isTransmuteOpen)
	chart.comparison = comparison
	local lines = compareChartLines(comparison, isTransmuteOpen)
	chart.drawnLines = lines
	local plotWidth = math.max(1, width - valueRoom - 8)
	local high
	for _, row in ipairs(lines) do
		for _, value in pairs(row.byDay) do high = math.max(high or 0, value) end
	end
	chart.empty:SetShown(not high)
	if not (high and high > 0) then
		for _, pool in ipairs({ chart.lines, chart.gridLines, chart.texts, chart.hits, chart.endDots }) do pool:Finish() end
		return
	end
	local step = Chart.NiceStep(high)
	high = math.ceil(high / step) * step
	local span = math.max(1, comparison.today - comparison.firstDay)
	local function x(day) return (day - comparison.firstDay) / span * plotWidth end
	local function y(value) return math.max(0, value) / high * chartHeight end
	Chart.DrawAxes(chart, high, step, plotWidth, chartHeight, span, function(daysAgo) return x(comparison.today - daysAgo) end)
	-- The best last, so it lies on top.
	for index = #lines, 1, -1 do
		local row = lines[index]
		local lastDay
		for day = comparison.firstDay, comparison.today do
			if row.byDay[day] then
				if lastDay then drawLine(chart.lines, chart.plot, x(lastDay), y(row.byDay[lastDay]), x(day), y(row.byDay[day]), row.colorName, 3, 1, true) end
				lastDay = day
			end
		end
		if lastDay then
			local dot = chart.endDots:Take()
			dot.fill:SetColor(row.colorName, 1)
			dot:ClearAllPoints()
			dot:SetPoint("CENTER", chart.plot, "BOTTOMLEFT", x(lastDay), y(row.byDay[lastDay]))
		end
	end
	chart.lines:Finish()
	chart.endDots:Finish()
	chart.cursor:SetWidth(Style.PixelSize())
	local dayWidth = plotWidth / span
	for day = comparison.firstDay, comparison.today do
		local hit = chart.hits:Take()
		hit.day, hit.x = day, x(day)
		hit:ClearAllPoints()
		hit:SetPoint("TOP", chart.plot, "TOPLEFT", x(day), 0)
		hit:SetSize(math.max(4, dayWidth), chartHeight)
	end
	chart.hits:Finish()
end

----------------------------------------------------------------------------------------------------
-- The item page's boxes: Recipe, Best day and Your auctions
----------------------------------------------------------------------------------------------------
-- A label on the left and its value on the right, one line of a box.
local function createBoxLine(parent, labelText)
	local line = CreateFrame("Frame", nil, parent)
	line:SetHeight(boxLineHeight)
	line.label = Style.Text(line, Style.size.body, "textDim")
	line.label:SetPoint("LEFT")
	line.label:SetText(labelText)
	line.value = Style.Text(line, Style.size.body)
	line.value:SetJustifyH("RIGHT")
	line.value:SetPoint("RIGHT")
	return line
end

-- RECIPE: a row per reagent (a click opens its page), then the cooldown and the profit per day.
local function createRecipeBox(parent, onOpen)
	local box = CreateFrame("Frame", nil, parent)
	box.caption = Style.Caption(box, "Recipe")
	box.caption:SetPoint("TOPLEFT")
	box.rows = {}
	box.createRow = function()
		local row = CreateFrame("Button", nil, box)
		Style.AddHighlight(row)
		row.icon = itemIcon(row, 24, row)
		row.icon:SetPoint("TOPLEFT", 4, -6)
		row.chevron = Style.Glyph(row, "chevron", 12, "textDim")
		row.chevron:SetRotation(math.pi / 2)
		row.chevron:SetPoint("TOPRIGHT", -4, -12)
		row.price = Style.Text(row, Style.size.body)
		row.price:SetJustifyH("RIGHT")
		row.price:SetPoint("TOPRIGHT", row.chevron, "TOPLEFT", -8, 3)
		row.name = Style.Wrap(Style.Text(row, Style.size.body))
		row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -2)
		row:SetScript("OnClick", function(self) onOpen(Planner.TrendItem(self.itemID)) end)
		Planner.SearchItemOnRightClick(row)
		return row
	end
	box.cooldown = createBoxLine(box, "Cooldown")
	box.perDay = createBoxLine(box, "Per day")
	box.measure = Style.Text(box, Style.size.body)
	box.measure:Hide()
	return box
end

-- Returns the box's height.
local function drawRecipeBox(box, craft, trend, width)
	local y = 26 + 8
	-- The same prices as Reagents in the values row.
	local lastPrices = trend.lastReagentPrices
	for index, reagent in ipairs(trend.reagentRows) do
		local row = box.rows[index] or box.createRow()
		box.rows[index] = row
		local price = lastPrices[index]
		row.itemID = reagent.itemID
		row.icon.itemID = reagent.itemID
		row.icon:SetIcon(C_Item.GetItemIconByID(reagent.itemID))
		local name = (C_Item.GetItemInfo(reagent.itemID))
		if not name then Planner.RequestItemData(reagent.itemID) end
		name = name or reagent.name or ("Item " .. reagent.itemID)
		row.name:SetText(reagent.count > 1 and (reagent.count .. " x " .. name) or name)
		row.price:SetText(price and Style.GoldText(price * reagent.count) or Style.Colorize("faint", "–"))
		local nameWidth = math.max(40, width - 4 - 24 - 10 - Style.StringWidth(row.price, row.price:GetText()) - 8 - 12 - 4 - 8)
		row.name:SetWidth(nameWidth)
		local height = math.max(36, Style.LineCount(box.measure, row.name:GetText(), nameWidth) * 22 + 14)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -y)
		row:SetSize(width, height)
		row:Show()
		y = y + height
	end
	for index = #trend.reagentRows + 1, #box.rows do box.rows[index]:Hide() end
	local hours = Planner.CraftCooldownHours(craft)
	box.cooldown:SetShown(hours ~= nil)
	box.perDay:SetShown(hours ~= nil)
	if hours then
		y = y + 8
		for _, line in ipairs({ box.cooldown, box.perDay }) do
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", 0, -y)
			line:SetWidth(width)
			y = y + boxLineHeight
		end
		box.cooldown.value:SetText(hours .. " h")
		box.perDay.value:SetText(profitText(trend.lastProfit and trend.lastProfit / hours * 24))
	end
	box:SetSize(width, y)
	return y
end

-- BEST DAY: the weekday bars of Sell, and of Buy reagents for a craft.
local function createBestDayBox(parent, onSide)
	local box = CreateFrame("Frame", nil, parent)
	box.caption = Style.Caption(box, "Best day")
	box.caption:SetPoint("TOPLEFT", 0, -8)
	box.side = Style.Segment(box, { "Sell", "Buy reagents" }, onSide)
	box.side:SetPoint("TOPRIGHT")
	box.bars = createBarList(box, dayNames)
	box.bars:SetPoint("TOPLEFT", 0, -44)
	return box
end

local function drawBestDayBox(box, hasBuy, grids, side, width)
	local isBuy = hasBuy and side == 2
	box.side:SetShown(hasBuy)
	box.side:Select(isBuy and 2 or 1)
	local grid = isBuy and grids.buyGrid or grids.sellGrid
	local cells = {}
	for row = 1, 7 do cells[row] = grid[row].day end
	box.bars:SetWidth(width)
	drawBarList(box.bars, cells, isBuy and grids.reagentNormal or grids.sellNormal, isBuy, dayPlurals, true)
	local height = 44 + 7 * barRowHeight
	box:SetSize(width, height)
	return height
end

local function showChipTooltip(chip)
	if not chip.names then return end
	GameTooltip:SetOwner(chip, "ANCHOR_RIGHT")
	GameTooltip:SetText("Your characters", 1, 1, 1)
	local dim = Style.color.textDim
	for _, name in ipairs(chip.names) do GameTooltip:AddLine(name, dim[1], dim[2], dim[3]) end
	Style.ShowTooltip()
end

-- YOUR AUCTIONS: sold, unsold and the average price of your own (all time), and who starred it.
local function createAuctionsBox(parent)
	local box = CreateFrame("Frame", nil, parent)
	box.caption = Style.Caption(box, "Your auctions")
	box.caption:SetPoint("TOPLEFT")
	box.sold = createBoxLine(box, "Sold")
	box.unsold = createBoxLine(box, "Unsold")
	box.average = createBoxLine(box, "Average price")
	box.starredBy = Style.Text(box, Style.size.body, "textDim")
	box.starredBy:SetText("Starred by")
	box.none = Style.Text(box, Style.size.body, "faint")
	box.none:SetText("Not posted yet")
	box.chips = {}
	return box
end

local function drawAuctionsBox(box, itemID, favorite, width)
	local stats = Planner.AuctionStats(itemID)
	local y = 26 + 8
	local lines = {}
	if stats then
		lines[#lines + 1] = { box.sold, tostring(stats.sold) }
		local unsold = stats.expired + stats.cancelled
		lines[#lines + 1] = { box.unsold, unsold > 0 and Style.Colorize("amber", tostring(unsold)) or "0" }
		if stats.items > 0 and stats.earned > 0 then lines[#lines + 1] = { box.average, Style.GoldText(stats.earned / stats.items) } end
	end
	for _, line in ipairs({ box.sold, box.unsold, box.average }) do
		local shown
		for _, entry in ipairs(lines) do shown = shown or entry[1] == line and entry end
		line:SetShown(shown ~= nil)
		if shown then
			line.value:SetText(shown[2])
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", 0, -y)
			line:SetWidth(width)
			y = y + boxLineHeight
		end
	end
	-- "You" for your characters (their names on hover), then each friend's name. Chips wrap, names are never cut.
	local chipCount = 0
	local function addChip(kind, text, names)
		chipCount = chipCount + 1
		local chip = box.chips[chipCount]
		if not chip then
			chip = Style.Chip(box, kind)
			chip:EnableMouse(true)
			chip:SetScript("OnEnter", showChipTooltip)
			chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
			box.chips[chipCount] = chip
		end
		chip:Set(kind, text)
		chip.names = names
		chip:Show()
	end
	if favorite and favorite.ownNames then addChip("gold", "You", favorite.ownNames) end
	for _, friendName in ipairs(favorite and favorite.friendNames or {}) do addChip("neutral", friendName) end
	for index = chipCount + 1, #box.chips do box.chips[index]:Hide() end
	box.starredBy:SetShown(chipCount > 0)
	if chipCount > 0 then
		box.starredBy:ClearAllPoints()
		box.starredBy:SetPoint("LEFT", box, "TOPLEFT", 0, -y - boxLineHeight / 2)
		local left = Style.StringWidth(box.starredBy, "Starred by") + 16
		local x, chipY = left, y + 4
		for index = 1, chipCount do
			local chip = box.chips[index]
			if x > left and x + chip:GetWidth() > width then x, chipY = left, chipY + 24 + 6 end
			chip:ClearAllPoints()
			chip:SetPoint("TOPLEFT", box, "TOPLEFT", x, -chipY)
			x = x + chip:GetWidth() + 6
		end
		y = chipY + 24 + 4
	end
	box.none:SetShown(#lines == 0 and chipCount == 0)
	if #lines == 0 and chipCount == 0 then
		box.none:ClearAllPoints()
		box.none:SetPoint("LEFT", box, "TOPLEFT", 0, -y - boxLineHeight / 2)
		y = y + boxLineHeight
	end
	box:SetSize(width, y)
	return y
end

----------------------------------------------------------------------------------------------------
-- The tab
----------------------------------------------------------------------------------------------------
function Planner.BuildTrendsTab(panel)
	-- page: the craft or item shown, nil for Profit per day. backPages: the pages a back chip returns to, the last on
	-- top; false is Profit per day. Only a click inside the right card adds one.
	local page, backPages, selectedRange, bestDaySide = nil, {}, 2, 1
	local isTransmuteOpen = false
	local drawnKey, drawnSearch, foldVersion = nil, nil, 0
	-- searchText: the text the list was last searched for; read from the field 0.3 s after the last key (keys come about
	-- every 0.2 s, so a shorter wait searched between them).
	local searchText, searchDue, searchDelay = "", nil, 0.3
	-- How many results the list shows: 30, and 30 more per click on Show more; a new search starts at 30 again.
	local resultLimit = maxResults

	local detail, scroll
	local function openPage(newPage, isFromInside)
		if isFromInside then backPages[#backPages + 1] = page or false else backPages = {} end
		page = newPage
		scroll:ScrollToTop()
		Planner.RefreshWindow()
	end

	-- The left list: a scroll area of group headers and rows.
	local listCard = Style.Card(panel)
	listCard:SetPoint("TOPLEFT")
	listCard:SetPoint("BOTTOMLEFT")
	listCard:SetWidth(listWidth)
	local listScroll = Style.ScrollArea(listCard)
	listScroll:SetPoint("TOPLEFT", 8, -12 - searchHeight - 8)
	listScroll:SetPoint("BOTTOMRIGHT", -14, 8)
	local searchBox = Style.EditBox(listCard, "Search AH items")
	searchBox:SetHeight(searchHeight)
	searchBox:SetPoint("TOPLEFT", 12, -12)
	searchBox:SetPoint("TOPRIGHT", -12, -12)
	searchBox:SetTextInsets(36, 10, 0, 0)
	searchBox.hint:ClearAllPoints()
	searchBox.hint:SetPoint("LEFT", 36, 0)
	Style.Glyph(searchBox, "search", 16, "faint"):SetPoint("LEFT", 12, 0)
	local function search()
		searchDue = nil
		local text = searchBox:GetText():lower():match("^%s*(.-)%s*$")
		if text == searchText then return end
		searchText, resultLimit = text, maxResults
		if text ~= "" then Planner.PrepareAHItemSearch() end
		listScroll:ScrollToTop()
		Planner.RefreshWindow()
	end
	-- One timer for a burst of keys; it waits again while keys keep coming. A text set by code (Escape) shows at once.
	local function searchWhenDue()
		if searchDue and GetTime() < searchDue - 0.01 then
			C_Timer.After(searchDue - GetTime(), searchWhenDue)
			return
		end
		search()
	end
	searchBox:HookScript("OnTextChanged", function(_, isUserInput)
		if not isUserInput then
			search()
			return
		end
		local isWaiting = searchDue ~= nil
		searchDue = GetTime() + searchDelay
		if not isWaiting then C_Timer.After(searchDelay, searchWhenDue) end
	end)
	searchBox:HookScript("OnEscapePressed", function(self) self:SetText("") end)
	searchBox:HookScript("OnEnterPressed", search)
	-- The item names are read in the background from the focus on, so they are ready by the first search.
	searchBox:HookScript("OnEditFocusGained", function() Planner.PrepareAHItemSearch() end)
	-- What the list was drawn for: the text, and the names read so far while it has one.
	local function searchKey()
		return searchText == "" and "" or (searchText .. ":" .. Planner.SearchIndexVersion())
	end
	local listContent = listScroll.content
	-- Semibold: the open row's name is, and it is the wider.
	local measures = { name = Style.Text(listCard, Style.size.body, "text", true), value = Style.Text(listCard, Style.size.caption),
		heading = Style.Text(listCard, Style.size.heading, "text", true) }
	for _, measure in pairs(measures) do measure:Hide() end
	local listRows = {}
	local function onListClick(entry)
		searchBox:ClearFocus()
		openPage(entry.craft, false)
	end
	local function onFold(header)
		local folds = ForeverPlannerDB.settings.trendFolds
		folds[header.key] = not folds[header.key] or nil
		foldVersion = foldVersion + 1
		Planner.RefreshWindow()
	end
	local headers = {}
	for _, group in ipairs({ { "cooldowns", "Cooldowns" }, { "essences", "Essences" }, { "deals", "Deals" }, { "favorites", "Favorites" }, { "results", "Results" } }) do
		local header = createGroupHeader(listContent, group[2], onFold)
		header.key = group[1]
		headers[group[1]] = header
	end
	-- While names are still read: a 2 px bar of names read in the header's bottom gap (no row moves), and the count
	-- says "so far".
	headers.results.loader = Style.Bar(headers.results, 2)
	headers.results.loader:SetPoint("BOTTOMLEFT", 12, 2)
	headers.results.loader:SetPoint("BOTTOMRIGHT", -12, 2)
	headers.results.loader:Hide()
	-- Deals: what the scan saw, so no deals and too few days of prices differ.
	headers.deals:HookScript("OnEnter", function(self)
		local dealScan = self.dealScan
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Deals")
		GameTooltip:AddLine("At least 20% under AH usual, AH usual 50s or more.", 1, 1, 1, true)
		if dealScan and not dealScan.counts then
			GameTooltip:AddLine("The last full scan is older than a day.", 1, 1, 1, true)
		elseif dealScan then
			local counts = dealScan.counts
			GameTooltip:AddDoubleLine("Seen in the scan", counts.seen, 1, 1, 1, 1, 1, 1)
			GameTooltip:AddDoubleLine("With prices on 2 of the 3 days before", counts.judged, 1, 1, 1, 1, 1, 1)
			GameTooltip:AddDoubleLine("AH usual 50s or more", counts.worth, 1, 1, 1, 1, 1, 1)
			GameTooltip:AddDoubleLine("20% or more under", counts.under, 1, 1, 1, 1, 1, 1)
		end
		Style.ShowTooltip()
	end)
	headers.deals:HookScript("OnLeave", function() GameTooltip:Hide() end)
	-- Results do not fold.
	headers.results:EnableMouse(false)
	headers.results.chevron:Hide()
	local noMatch = Style.Text(listContent, Style.size.body, "textDim")
	noMatch:SetText("No AH item found")
	local moreButton = Style.Button(listContent, "", "quiet", function()
		resultLimit = resultLimit + maxResults
		drawnSearch = nil
		Planner.RefreshWindow()
	end)
	moreButton:Hide()

	detail = Style.Card(panel)
	detail:SetPoint("TOPLEFT", listCard, "TOPRIGHT", Style.gap, 0)
	detail:SetPoint("BOTTOMRIGHT")
	detail:SetScript("OnSizeChanged", function(self, width)
		if self:IsVisible() and self.drawnWidth and self.drawnWidth ~= width then Planner.RequestRefresh() end
	end)
	-- Header: back chip, icon, name, Favorite, range switch.
	local backChip = Style.Button(detail, "", "quiet", function()
		local previous = table.remove(backPages)
		page = previous or nil
		scroll:ScrollToTop()
		Planner.RefreshWindow()
	end, "chevron")
	backChip.glyph:SetRotation(-math.pi / 2)
	backChip:SetPoint("LEFT", detail, "TOPLEFT", 20, -40)
	local icon = itemIcon(detail, 40)
	local name = Style.Wrap(Style.Text(detail, Style.size.heading, "text", true))
	name:SetPoint("LEFT", icon, "RIGHT", 14, 0)
	local favoriteButton = Style.Button(detail, "Favorite", "quiet", function()
		if page then Planner.ToggleFavorite(page.itemID) end
		Planner.RefreshWindow()
	end, "star")
	favoriteButton:SetPoint("LEFT", name, "RIGHT", 16, 0)
	local rangeSwitch = Style.Segment(detail, { "7 days", "21 days", "All" }, function(index)
		selectedRange = index
		Planner.RefreshWindow()
	end)
	rangeSwitch:SetPoint("RIGHT", detail, "TOPRIGHT", -20, -40)
	-- Profit per day only: Scan cooldowns at AH, and the age of its last scan while no full scan is newer. While it runs
	-- the button counts the answers at the same width, over a 2 px gold bar.
	local scanButton = Style.Button(detail, "Scan cooldowns", "quiet", function()
		if Planner.StartCooldownScan() then Planner.RefreshWindow() end
	end, "reset")
	scanButton:SetPoint("RIGHT", rangeSwitch, "LEFT", -24, 0)
	local scannedLabel = Style.Text(detail, Style.size.caption, "textDim")
	local scanBar = Style.Bar(detail, 2)
	scanBar:SetPoint("TOPLEFT", 20, -70)
	scanBar:SetPoint("TOPRIGHT", -20, -70)
	scanBar:Hide()
	scanButton:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if InCombatLockdown() then
			GameTooltip:AddLine("Not in combat", 1, 1, 1)
		else
			local groups = Planner.CooldownScanGroups()
			GameTooltip:AddLine("Scans " .. (#groups.crafts + #groups.essences) .. " items")
			GameTooltip:AddDoubleLine("Crafts and reagents", #groups.crafts, 1, 1, 1, 1, 1, 1)
			GameTooltip:AddDoubleLine("Essences", #groups.essences, 1, 1, 1, 1, 1, 1)
		end
		Style.ShowTooltip()
	end)
	scanButton:HookScript("OnLeave", function() GameTooltip:Hide() end)
	-- Every refresh, also one that redraws nothing else: the answers come one by one and the AH opens and closes.
	local function drawScan()
		local isShown, isAtAuction = page == nil, Planner.isAuctionHouseOpen or false
		local answered, total = Planner.CooldownScanProgress()
		scanButton:SetShown(isShown and isAtAuction)
		scanBar:SetShown(isShown and answered ~= nil)
		if answered then scanBar:SetProgress(answered / total) end
		-- Measured on every draw: at login the font may not be loaded yet.
		scanButton:SetLabel("Scan cooldowns")
		if answered then
			local width = scanButton:GetWidth()
			scanButton:SetLabel(answered .. " / " .. total)
			scanButton:SetWidth(width)
		end
		scanButton:SetEnabled(answered == nil and not InCombatLockdown())
		local scanAt = Planner.CooldownScanAt()
		scannedLabel:SetShown(isShown and answered == nil and scanAt ~= nil)
		if scanAt then scannedLabel:SetText("Scanned " .. Planner.PeopleAgoText(scanAt)) end
		scannedLabel:ClearAllPoints()
		scannedLabel:SetPoint("RIGHT", isAtAuction and scanButton or rangeSwitch, "LEFT", -12, 0)
	end

	scroll = Style.ScrollArea(detail)
	scroll:SetPoint("TOPLEFT", 20, -76)
	scroll:SetPoint("BOTTOMRIGHT", -20, 16)
	-- One box per view in the one scroll area, so only one scroll bar is ever there.
	local content = CreateFrame("Frame", nil, scroll.content)
	content:SetPoint("TOPLEFT")
	content:SetPoint("BOTTOMRIGHT")
	local compareBox = CreateFrame("Frame", nil, scroll.content)
	compareBox:SetPoint("TOPLEFT")
	compareBox:SetPoint("BOTTOMRIGHT")
	local values = createValues(content)
	local chart = createChart(content)
	local recipeBox = createRecipeBox(content, function(reagentPage) openPage(reagentPage, true) end)
	local bestDayBox = createBestDayBox(content, function(index)
		bestDaySide = index
		Planner.RefreshWindow()
	end)
	local auctionsBox = createAuctionsBox(content)
	local gridCaption = Style.Caption(content, "Weekday and time of day")
	local buyGrid = createGrid(content, "Buy reagents", true)
	local sellGrid = createGrid(content, "Sell", false)

	local function toggleTransmute()
		isTransmuteOpen = not isTransmuteOpen
		Planner.RefreshWindow()
	end
	local compareTable = createCompareTable(compareBox)
	compareTable:SetPoint("TOPLEFT", 0, -4)
	compareTable:SetPoint("RIGHT")
	local compareChart = createCompareChart(compareBox)
	compareChart:SetPoint("TOPLEFT", compareTable, "BOTTOMLEFT", 0, -32)
	compareChart:SetPoint("RIGHT")

	-- An item's name can load after its page opened.
	local function pageName(shownPage)
		if not shownPage then return "Profit per day" end
		if shownPage.isItem then
			local itemName = C_Item.GetItemInfo(shownPage.itemID) or Planner.SearchItemName(shownPage.itemID)
			if not itemName then Planner.RequestItemData(shownPage.itemID) end
			shownPage.name = itemName or shownPage.name
		end
		return shownPage.name
	end

	-- The left list: Cooldowns (Profit per day, then the crafts), Essences, Deals (after a full scan), Favorites (each
	-- starred item).
	local function drawList(favorites)
		local folds = ForeverPlannerDB.settings.trendFolds
		local crafts, essences, starred = {}, {}, {}
		for _, craft in ipairs(Planner.trendCrafts) do
			local list = craft.isItem and essences or crafts
			list[#list + 1] = { craft = craft }
		end
		for _, favorite in ipairs(favorites) do starred[#starred + 1] = { craft = Planner.TrendItem(favorite.itemID), favorite = favorite } end
		table.insert(crafts, 1, { isCompare = true })
		local groups = { { "cooldowns", crafts }, { "essences", essences }, { "deals", {} }, { "favorites", starred } }
		-- A search shows only the items found, the best 30: names that start with the text first.
		local found
		if searchText == "" then
			local dealScan = Planner.AHDeals()
			for index, itemID in ipairs(dealScan and dealScan.itemIDs or {}) do groups[3][2][index] = { craft = Planner.TrendItem(itemID), isDeal = true } end
			headers.deals.note:SetText(dealScan and ("scan " .. Planner.PeopleAgoText(dealScan.scanAt)) or "no full scan")
			headers.deals.dealScan = dealScan
		else
			found = Planner.SearchAHItems(searchText, resultLimit)
			local results = {}
			for index, itemID in ipairs(found.itemIDs) do results[index] = { craft = Planner.TrendItem(itemID), isResult = true } end
			groups = { { "results", results } }
		end
		-- Only the headers this list has no use for: one hidden and shown again loses its hover color.
		for key, header in pairs(headers) do
			if (key == "results") ~= (found ~= nil) then header:Hide() end
		end
		local rowWidth = listWidth - 8 - 14
		local textWidth = rowWidth - 12 - 32 - 12 - 8 - sparkWidth - 12
		local y, used = 0, 0
		-- While names are still read, no match yet is not "none": the list fills when they are.
		local isNoMatch = found ~= nil and found.total == 0 and not found.isReading
		noMatch:SetShown(isNoMatch)
		if isNoMatch then
			noMatch:ClearAllPoints()
			noMatch:SetPoint("TOPLEFT", 12, -12)
			noMatch:SetWidth(rowWidth - 24)
			y = 12 + 20
		end
		for _, group in ipairs(groups) do
			local header, entries = headers[group[1]], group[2]
			local isFolded = folds[group[1]] == true
			-- An empty Favorites group shows nothing. Deals shows its header: a scan with no deals and no scan differ.
			local isReading = group[1] == "results" and found.isReading
			local hasHeader = #entries > 0 or group[1] == "deals" or isReading
			header:SetShown(hasHeader)
			if hasHeader then
				header.chevron:SetRotation(isFolded and 0 or math.pi)
				if group[1] == "deals" then header:SetEmpty(#entries == 0) end
				local countText = group[1] ~= "cooldowns" and (group[1] ~= "deals" or headers.deals.dealScan) and tostring(#entries) or ""
				if found and found.total > #entries then countText = #entries .. " of " .. found.total end
				if isReading then countText = countText .. Style.Colorize("faint", " so far") end
				if group[1] == "results" then
					header.loader:SetShown(isReading)
					if isReading then
						local pending, total = Planner.SearchNamesPending()
						header.loader:SetProgress(total > 0 and (total - pending) / total or 0)
					end
				end
				header.count:SetText(countText)
				header:ClearAllPoints()
				header:SetPoint("TOPLEFT", 0, -y)
				header:SetWidth(rowWidth)
				y = y + groupHeight
			end
			for _, entry in ipairs(isFolded and {} or entries) do
				used = used + 1
				local row = listRows[used] or createListRow(listContent, onListClick)
				listRows[used] = row
				row.entry = entry
				local isSelected = entry.isCompare and page == nil or entry.craft ~= nil and entry.craft == page
				row.wash:SetShown(isSelected)
				row.name:SetFontObject(Style.FontObject(Style.size.body, isSelected))
				local nameText, valueText
				if entry.isCompare then
					local bestRow = Planner.CooldownComparison(14).rows[1]
					row.icon:SetIcon(compareIcon)
					row.icon.itemID = nil
					nameText = "Profit per day"
					valueText = bestRow and bestRow.perDay and (profitText(bestRow.perDay) .. "  " .. Style.Colorize("textDim", (bestRow.best or bestRow).name))
						or Style.Colorize("faint", "–")
					row.sparkLines:Finish()
				else
					local craft = entry.craft
					local trend = Planner.PriceTrend(craft, 14)
					row.icon:SetIcon(C_Item.GetItemIconByID(craft.itemID))
					row.icon.itemID = craft.itemID
					nameText = pageName(craft)
					local isItem = craft.isItem or entry.favorite ~= nil or entry.isResult == true or entry.isDeal == true
					if isItem then
						local change = changeText(trend)
						valueText = trend.lastSell and (Style.GoldText(trend.lastSell) .. (change and ("  " .. change) or "")) or Style.Colorize("faint", "–")
					else
						valueText = profitText(trend.lastProfit)
					end
					drawSpark(row, trend, isItem)
					-- The age of the value the row shows: an item's own price, a craft's profit from it and its reagents.
					local shownSeenAt = isItem and trend.lastSell and trend.sellSeenAt or not isItem and trend.lastProfit and trend.seenAt
					local priceAge = shownSeenAt and time() - shownSeenAt
					if priceAge and priceAge >= oldPriceSeconds then
						local days = math.floor(priceAge / 86400)
						valueText = valueText .. "  " .. Style.Colorize("amber", days == 1 and "1 day" or (days .. " days"))
					end
				end
				row.name:SetText(nameText)
				row.value:SetText(valueText)
				local plainValue = valueText:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
				local height = math.max(rowHeight, 18 + Style.LineCount(measures.name, nameText, textWidth) * 20
					+ Style.LineCount(measures.value, plainValue, textWidth) * 18)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 0, -y)
				row:SetSize(rowWidth, height)
				row:Show()
				y = y + height
			end
			if #entries > 0 and not isFolded then y = y + 8 end
		end
		for index = used + 1, #listRows do listRows[index]:Hide() end
		local moreCount = found and math.min(maxResults, found.total - #found.itemIDs) or 0
		moreButton:SetShown(moreCount > 0)
		if moreCount > 0 then
			moreButton:SetLabel("Show " .. moreCount .. " more")
			moreButton:ClearAllPoints()
			moreButton:SetPoint("TOPLEFT", 12, -y)
			moreButton:SetWidth(rowWidth - 24)
			y = y + moreButton:GetHeight() + 12
		end
		listScroll:SetContentHeight(y)
	end

	-- The header of the page: the back chip when a click inside the card opened it, the icon, the name, Favorite for an
	-- item, and the range switch.
	local function drawHeader(width)
		local hasBack = #backPages > 0
		backChip:SetShown(hasBack)
		local left = 20
		if hasBack then
			backChip:SetLabel(pageName(backPages[#backPages] or nil))
			left = left + backChip:GetWidth() + 12
		end
		icon:ClearAllPoints()
		icon:SetPoint("LEFT", detail, "TOPLEFT", left, -40)
		if page then
			icon:SetIcon(C_Item.GetItemIconByID(page.itemID))
			icon.itemID = page.itemID
		else
			icon:SetIcon(compareIcon)
			icon.itemID = nil
		end
		favoriteButton:SetShown(page ~= nil)
		local isFavorite = page ~= nil and Planner.IsFavorite(page.itemID)
		favoriteButton:SetActive(isFavorite)
		favoriteButton:SetGlyph("star", isFavorite and "gold" or "textDim")
		local nameText = pageName(page)
		name:SetText(nameText)
		rangeSwitch:Select(selectedRange)
		local room = width - left - 40 - 14 - 20 - rangeSwitch:GetWidth() - 16 - (page and (favoriteButton:GetWidth() + 16) or 0)
		name:SetWidth(math.max(80, math.min(room, Style.StringWidth(measures.heading, nameText) + 1)))
	end

	local function drawItemPage(contentWidth, favoriteByItem)
		local range = rangeDays[selectedRange] or nil
		local trend = Planner.PriceTrend(page, range)
		local hasReagents = #trend.reagentRows > 0
		values.texts[1]:SetText(trend.lastSell and Style.GoldText(trend.lastSell) or "–")
		values.texts[2]:SetText(trend.lastCost and Style.GoldText(trend.lastCost) or "–")
		values.texts[3]:SetText(profitText(trend.lastProfit))
		values.texts[4]:SetText(trend.usual and Style.GoldText(trend.usual) or "–")
		values.texts[5]:SetText(scannedText(trend))
		local y = 4
		values:ClearAllPoints()
		values:SetPoint("TOPLEFT", 0, -y)
		values:SetWidth(contentWidth)
		y = y + layoutValues(values, { true, hasReagents, hasReagents, true, true }, contentWidth) + 16
		chart:ClearAllPoints()
		chart:SetPoint("TOPLEFT", 0, -y)
		chart:SetWidth(contentWidth)
		drawChart(chart, trend, contentWidth)
		y = y + chartHeight + axisHeight + 32

		-- The boxes side by side, as wide as each other.
		local grids = Planner.PriceGrids(page)
		local boxes = hasReagents and { recipeBox, bestDayBox, auctionsBox } or { bestDayBox, auctionsBox }
		recipeBox:SetShown(hasReagents)
		local boxWidth = math.floor((contentWidth - (#boxes - 1) * boxGap) / #boxes)
		local boxesHeight = 0
		for index, box in ipairs(boxes) do
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", (index - 1) * (boxWidth + boxGap), -y)
			local height
			if box == recipeBox then
				height = drawRecipeBox(recipeBox, page, trend, boxWidth)
			elseif box == bestDayBox then
				height = drawBestDayBox(bestDayBox, hasReagents, grids, bestDaySide, boxWidth)
			else
				height = drawAuctionsBox(auctionsBox, page.itemID, favoriteByItem[page.itemID], boxWidth)
			end
			boxesHeight = math.max(boxesHeight, height)
		end
		y = y + boxesHeight + 32

		gridCaption:ClearAllPoints()
		gridCaption:SetPoint("TOPLEFT", 0, -y)
		y = y + 18 + 16
		-- The buy grid wears the icon of the reagent that costs the most.
		local costliest, costliestPrice = page.itemID, -1
		for _, reagent in ipairs(trend.reagentRows) do
			local price = (Planner.ReagentPrice(reagent) or 0) * reagent.count
			if price > costliestPrice then costliest, costliestPrice = reagent.itemID, price end
		end
		-- The grids side by side when each column fits a price, else one under the other.
		local sideBySide = (contentWidth - 32) / 2 >= dayLabelWidth + (blockCount + 1) * (gridMinCell + cellGap) + 8
		local gridWidth = sideBySide and math.floor((contentWidth - 32) / 2) or contentWidth
		buyGrid:SetShown(hasReagents)
		buyGrid:ClearAllPoints()
		buyGrid:SetPoint("TOPLEFT", 0, -y)
		buyGrid:SetWidth(gridWidth)
		sellGrid:ClearAllPoints()
		if not hasReagents then
			sellGrid:SetPoint("TOPLEFT", 0, -y)
		elseif sideBySide then
			sellGrid:SetPoint("TOPLEFT", buyGrid, "TOPRIGHT", 32, 0)
		else
			sellGrid:SetPoint("TOPLEFT", buyGrid, "BOTTOMLEFT", 0, -24)
		end
		sellGrid:SetWidth(gridWidth)
		layoutGrid(buyGrid, gridWidth)
		layoutGrid(sellGrid, gridWidth)
		if hasReagents then drawGrid(buyGrid, grids.buyGrid, grids.reagentNormal, costliest) end
		drawGrid(sellGrid, grids.sellGrid, grids.sellNormal, page.itemID)
		local gridsHeight = (sideBySide or not hasReagents) and buyGrid:GetHeight() or (2 * buyGrid:GetHeight() + 24)
		scroll:SetContentHeight(y + gridsHeight + 8)
	end

	return function()
		drawScan()
		local width = detail:GetWidth()
		local pageKey = page and (page.itemID .. ":" .. tostring(page.spellID)) or "compare"
		local key = table.concat({ pageKey, #backPages, selectedRange, bestDaySide, Planner.priceVersion, Planner.priceLogVersion, math.floor(width),
			-- The hour keeps the Deals scan's "3 h ago" current.
			date("%j %H"), Planner.favoritesVersion, Planner.itemDataVersion, Planner.auctionResultsVersion, tostring(isTransmuteOpen), foldVersion, Planner.gameReagentsVersion }, ":")
		-- A new search, or more names read, redraws only the list.
		if key == drawnKey then
			if searchKey() ~= drawnSearch then
				drawnSearch = searchKey()
				drawList(Planner.FavoriteItems())
			end
			return
		end
		drawnKey, drawnSearch = key, searchKey()
		detail.drawnWidth = width
		local favorites = Planner.FavoriteItems()
		local favoriteByItem = {}
		for _, favorite in ipairs(favorites) do favoriteByItem[favorite.itemID] = favorite end
		drawList(favorites)
		drawHeader(width)
		content:SetShown(page ~= nil)
		compareBox:SetShown(page == nil)
		local contentWidth = math.max(1, width - 40 - 12)
		if page then
			drawItemPage(contentWidth, favoriteByItem)
			return
		end
		local comparison = Planner.CooldownComparison(rangeDays[selectedRange] or nil)
		drawCompareTable(compareTable, comparison, contentWidth, isTransmuteOpen, toggleTransmute, function(craft) openPage(craft, true) end)
		drawCompareChart(compareChart, comparison, contentWidth, isTransmuteOpen)
		scroll:SetContentHeight(4 + compareTable:GetHeight() + 32 + chartHeight + axisHeight + 8)
	end
end
