-- The AH watch (spec/selling.md, AH watch): its control (status and switch) on the Selling tab, the shopping list and
-- the mini planner's AH view; the shopping lists' AH items it searches; each item's lowest price over the last 12
-- minutes for the Last 12 min column; and a sound once per new dip. The search loop is Selling.lua's.

local _, Planner = ...
local Style = Planner.Style

local lineSeconds = 12 * 60
-- Green and a dip: 5% or more under AH usual. The line's band: +-12% around AH usual, wider when a price goes further.
local dipRatio, bandRatio = 0.95, 0.12
-- Several dips in one pass play one sound.
local soundGapSeconds = 3
local lastSoundAt = -math.huge

-- The AH usual the item tooltip and Trends show (Planner.ItemUsualNow), so the numbers match everywhere.
local function usualOf(itemID)
	local entry = Planner.ItemUsualNow(itemID)
	return entry and entry.usual or nil
end
Planner.WatchUsualPrice = usualOf

function Planner.IsAuctionWatchOn()
	return Planner.isAuctionHouseOpen and not ForeverPlannerDB.settings.isAuctionChecksOff
end

----------------------------------------------------------------------------------------------------
-- The items it watches
----------------------------------------------------------------------------------------------------
-- The lists that set items, in the order they first did (so the search order never depends on table order): { owner
-- (the list's frame, ShoppingList.lua and MiniPlanner.lua), itemIDs } each; only lists still shown count.
local watchedLists, isWatchedItem = {}, {}

function Planner.SetWatchedShoppingItems(owner, itemIDs)
	local list
	for _, candidate in ipairs(watchedLists) do
		if candidate.owner == owner then list = candidate end
	end
	if not list then
		list = { owner = owner }
		watchedLists[#watchedLists + 1] = list
	end
	list.itemIDs = itemIDs
	isWatchedItem = {}
	for _, watchedList in ipairs(watchedLists) do
		for _, itemID in ipairs(watchedList.itemIDs) do isWatchedItem[itemID] = true end
	end
	if #itemIDs > 0 and Planner.IsAuctionWatchOn() then Planner.StartAuctionWatchLoop() end
end

function Planner.WatchedShoppingItemIDs()
	local itemIDs, isAdded = {}, {}
	for _, list in ipairs(watchedLists) do
		if list.owner:IsVisible() then
			for _, itemID in ipairs(list.itemIDs) do
				if not isAdded[itemID] then itemIDs[#itemIDs + 1], isAdded[itemID] = itemID, true end
			end
		end
	end
	return itemIDs
end

----------------------------------------------------------------------------------------------------
-- Prices since the watch went on
----------------------------------------------------------------------------------------------------
-- itemID to { times, prices (the lowest at each answer, oldest first, the last 12 min and the one before), low, high,
-- isDipped }. Cleared when the AH closes or the watch is turned off or on.
local watched = {}

function Planner.ResetAuctionWatch()
	watched = {}
end

-- Only a list still shown counts: with the planner closed an Auctionator search plays no sound.
local function isShownWatchedItem(itemID)
	if not isWatchedItem[itemID] then return false end
	for _, list in ipairs(watchedLists) do
		if list.owner:IsVisible() then
			for _, watchedID in ipairs(list.itemIDs) do
				if watchedID == itemID then return true end
			end
		end
	end
	return false
end

-- Auction.lua, on each answer of an item it searched (lowest nil: none listed). True when the line changed, so the
-- caller redraws for it.
function Planner.NoteWatchPrice(itemID, lowest)
	if not (Planner.IsAuctionWatchOn() and isShownWatchedItem(itemID)) then return false end
	local item = watched[itemID]
	-- Sold out: the line and the tooltip lines go until a listing comes, and the next dip plays its sound again.
	if not lowest then
		if not item or item.isEmpty then return false end
		item.isEmpty, item.isDipped = true, false
		return true
	end
	if not item then
		item = { times = {}, prices = {}, low = lowest, high = lowest }
		watched[itemID] = item
	end
	local now = GetTime()
	local times, prices = item.times, item.prices
	-- The same price as the last answer only moves the line's end: one step per change.
	local isNewStep = prices[#prices] ~= lowest or item.isEmpty
	if isNewStep then times[#times + 1], prices[#prices + 1] = now, lowest end
	item.isEmpty = nil
	-- Keeps the last price before the window: it is where the line starts.
	while times[2] and times[2] < now - lineSeconds do
		table.remove(times, 1)
		table.remove(prices, 1)
	end
	item.low, item.high = math.min(item.low, lowest), math.max(item.high, lowest)
	local usual = usualOf(itemID)
	local isDipped = usual ~= nil and lowest <= usual * dipRatio
	if isDipped and not item.isDipped and now - lastSoundAt >= soundGapSeconds then
		lastSoundAt = now
		PlaySound(SOUNDKIT.MAP_PING or 3175)
	end
	item.isDipped = isDipped
	return isNewStep
end

-- The item's watch: { times, prices, low, high, usual, underPercent (5 or more under AH usual now, else nil) }, nil
-- before its first answer.
function Planner.AuctionWatchItem(itemID)
	local item = watched[itemID]
	if not item or item.isEmpty or not Planner.IsAuctionWatchOn() then return nil end
	local usual, now = usualOf(itemID), item.prices[#item.prices]
	local underPercent = usual and now <= usual * dipRatio and math.floor((1 - now / usual) * 100 + 0.5) or nil
	return { times = item.times, prices = item.prices, low = item.low, high = item.high, usual = usual, underPercent = underPercent }
end

-- The row tooltip's lines after its price: Under AH usual, AH usual, low and high since the watch went on.
function Planner.AuctionWatchLines(itemID)
	local item = Planner.AuctionWatchItem(itemID)
	if not item then return {} end
	local lines = {}
	if item.underPercent then lines[#lines + 1] = { "Under AH usual", "-" .. item.underPercent .. "%", "green" } end
	if item.usual then lines[#lines + 1] = { "AH usual", Style.GoldText(item.usual) } end
	lines[#lines + 1] = { "Low since watch on", Style.GoldText(item.low) }
	lines[#lines + 1] = { "High since watch on", Style.GoldText(item.high) }
	return lines
end

----------------------------------------------------------------------------------------------------
-- The Last 12 min line
----------------------------------------------------------------------------------------------------
-- The lowest price as steps: a faint line at AH usual, green where 5% or more under it, a dot at now, and the % under
-- AH usual beside it. Textures only, made as the steps need them.
local lineThickness, dotSize = 2, 6
local watchLines = {}
function Planner.CreateWatchLine(parent)
	local line = CreateFrame("Frame", nil, parent)
	watchLines[#watchLines + 1] = line
	line.usualLine = Style.Fill(line, "BORDER", "white", 0.14)
	line.usualLine:SetHeight(1)
	line.pieces = {}
	line.dot = line:CreateTexture(nil, "OVERLAY")
	line.dot:SetTexture(Style.media .. "circle")
	line.dot:SetSize(dotSize, dotSize)
	line.percent = Style.Text(line, Style.size.caption, "green")

	local function piece(index)
		local texture = line.pieces[index]
		if not texture then
			texture = line:CreateTexture(nil, "ARTWORK")
			line.pieces[index] = texture
		end
		texture:Show()
		return texture
	end

	-- No item: hidden, and the watch's redraw leaves it hidden.
	function line:Clear()
		self.itemID = nil
		self:Hide()
	end

	-- width: the line alone; the % stands right of it. Returns false without a price yet.
	function line:Fill(itemID, width, height)
		self.itemID, self.lineWidth, self.lineHeight = itemID, width, height
		local item = Planner.AuctionWatchItem(itemID)
		self:SetShown(item ~= nil)
		if not item then return false end
		self:SetSize(width, height)
		local times, prices, usual = item.times, item.prices, item.usual
		local low, high = prices[1], prices[1]
		for _, price in ipairs(prices) do low, high = math.min(low, price), math.max(high, price) end
		local center = usual or (low + high) / 2
		local band = math.max(bandRatio * center, high - center, center - low, 1)
		local halfHeight = height / 2 - dotSize / 2
		local function yOf(price) return -height / 2 + (price - center) / band * halfHeight end
		local now = GetTime()
		local startAt = math.max(times[1], now - lineSeconds)
		local span = math.max(1, now - startAt)
		local function xOf(at) return math.max(0, (at - startAt) / span * width) end
		self.usualLine:SetShown(usual ~= nil)
		if usual then
			self.usualLine:ClearAllPoints()
			self.usualLine:SetPoint("LEFT", self, "TOPLEFT", 0, yOf(usual))
			self.usualLine:SetWidth(width)
		end
		local function colorOf(price) return usual and price <= usual * dipRatio and Style.color.green or Style.color.text end
		local used = 0
		for index, price in ipairs(prices) do
			local x, nextX = xOf(times[index]), index < #prices and xOf(times[index + 1]) or width
			local y, rgb = yOf(price), colorOf(price)
			used = used + 1
			local flat = piece(used)
			flat:SetColorTexture(rgb[1], rgb[2], rgb[3], 0.9)
			flat:ClearAllPoints()
			flat:SetPoint("LEFT", self, "TOPLEFT", x, y)
			flat:SetSize(math.max(lineThickness, nextX - x), lineThickness)
			if index < #prices then
				local nextY, nextRgb = yOf(prices[index + 1]), colorOf(prices[index + 1])
				used = used + 1
				local rise = piece(used)
				rise:SetColorTexture(nextRgb[1], nextRgb[2], nextRgb[3], 0.9)
				rise:ClearAllPoints()
				rise:SetPoint("BOTTOM", self, "TOPLEFT", nextX, math.min(y, nextY) - lineThickness / 2)
				rise:SetSize(lineThickness, math.abs(nextY - y) + lineThickness)
			end
		end
		for index = used + 1, #self.pieces do self.pieces[index]:Hide() end
		local lastRgb = colorOf(prices[#prices])
		self.dot:SetVertexColor(lastRgb[1], lastRgb[2], lastRgb[3], 1)
		self.dot:ClearAllPoints()
		self.dot:SetPoint("CENTER", self, "TOPLEFT", width, yOf(prices[#prices]))
		self.percent:SetShown(item.underPercent ~= nil)
		if item.underPercent then
			self.percent:SetText("-" .. item.underPercent .. "%")
			self.percent:ClearAllPoints()
			self.percent:SetPoint("LEFT", self, "RIGHT", 10, 0)
		end
		return true
	end
	return line
end

----------------------------------------------------------------------------------------------------
-- The control: status, then the switch and "AH watch"
----------------------------------------------------------------------------------------------------
-- Off: the switch and label only. On: a gold dot, LIVE and the seconds to the next check; while a pass runs "3 of 6"
-- and a thin bar; AH busy: an amber PAUSED. The dot sends out a ring on each answer (an animation, no OnUpdate).
local barWidth, controls = 60, {}
local isSecondDue = false
local scheduleSecond

local function anyCountdown()
	for _, control in ipairs(controls) do
		if control.isCountingDown and control:IsVisible() then return true end
	end
	return false
end

-- The seconds tick once a second, only while a shown control counts down. A test stub runs a timer at once, inside
-- the call that starts it: that call returns (isScheduling).
local isScheduling = false
function scheduleSecond()
	if isSecondDue or isScheduling or not anyCountdown() then return end
	isSecondDue, isScheduling = true, true
	local scheduledAt = GetTime()
	C_Timer.After(1, function()
		isSecondDue = false
		if InCombatLockdown() then return end
		-- Only a control whose seconds changed draws again; its Fill schedules the next second. A timer early by a hair
		-- tries again, but never while the time stands still.
		local nextIn, isFilled = Planner.AuctionWatchState().nextIn, false
		for _, control in ipairs(controls) do
			if control.isCountingDown and control.shownNextIn ~= nextIn and control:IsVisible() then
				control:Fill()
				isFilled = true
			end
		end
		if not isFilled and GetTime() > scheduledAt then scheduleSecond() end
	end)
	isScheduling = false
end

-- After a fight (ForeverPlanner.lua): the seconds stood still, so their timer starts again; nothing is drawn now.
function Planner.ResumeAuctionWatchSeconds()
	scheduleSecond()
end

function Planner.CreateAuctionWatch(parent)
	local control = CreateFrame("Frame", nil, parent)
	control:SetHeight(24)
	control.label = Style.Text(control, Style.size.body, "title")
	control.label:SetText("AH watch")
	control.label:SetPoint("RIGHT")
	control.switch = Style.Switch(control, function() Planner.ToggleAuctionChecks() end)
	control.switch:SetPoint("RIGHT", control.label, "LEFT", -10, 0)
	-- The label is part of the click.
	control.labelHit = CreateFrame("Button", nil, control)
	control.labelHit:SetPoint("TOPLEFT", control.label, "TOPLEFT", -2, 4)
	control.labelHit:SetPoint("BOTTOMRIGHT", control.label, "BOTTOMRIGHT", 2, -4)
	control.labelHit:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Planner.ToggleAuctionChecks()
	end)
	local function tooltip()
		local status = Planner.sellingStatus
		if status == "paused" then return "AH watch paused", "Waits while AH shows listings, Auctionator searches or a Buy runs." end
		return "AH watch", "Checks the shopping list and your Selling items at AH every 10 s."
	end
	Style.SetTooltip(control.switch, tooltip)
	Style.SetTooltip(control.labelHit, tooltip)
	control.status = CreateFrame("Frame", nil, control)
	control.status:SetHeight(24)
	control.status:SetPoint("RIGHT", control.switch, "LEFT", -14, 0)
	Style.SetTooltip(control.status, tooltip)
	control.status:EnableMouse(true)
	control.dot = control.status:CreateTexture(nil, "ARTWORK")
	control.dot:SetTexture(Style.media .. "circle")
	control.dot:SetSize(10, 10)
	control.dot:SetPoint("LEFT", 2, 0)
	control.ring = control.status:CreateTexture(nil, "BORDER")
	control.ring:SetTexture(Style.media .. "circle")
	control.ring:SetSize(10, 10)
	control.ring:SetPoint("CENTER", control.dot)
	control.ring:SetVertexColor(unpack(Style.color.gold))
	control.ring:SetAlpha(0)
	control.pulse = control.ring:CreateAnimationGroup()
	local grow = control.pulse:CreateAnimation("Scale")
	grow:SetScaleFrom(1, 1)
	grow:SetScaleTo(2.4, 2.4)
	grow:SetDuration(0.7)
	grow:SetSmoothing("OUT")
	local fade = control.pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.6)
	fade:SetToAlpha(0)
	fade:SetDuration(0.7)
	fade:SetSmoothing("OUT")
	control.word = Style.Text(control.status, Style.size.body, "gold", true)
	control.word:SetPoint("LEFT", 20, 0)
	control.detail = Style.Text(control.status, Style.size.body, "textDim")
	control.bar = Style.Bar(control.status, 4, "gold")
	control.bar:SetWidth(barWidth)
	-- Answers while it was hidden do not pulse the dot when it shows again.
	control:SetScript("OnHide", function(self) self.answers = nil end)

	-- room: the width it may take (the mini planner); too narrow, the bar goes first, then the count. Returns its width.
	function control:Fill(room)
		room = room or self.room
		self.room = room
		local state = Planner.AuctionWatchState()
		local isOn = not ForeverPlannerDB.settings.isAuctionChecksOff
		self.switch:SetOn(isOn)
		local labelWidth = math.ceil(self.label:GetStringWidth())
		local width = labelWidth + 10 + self.switch:GetWidth()
		local status = isOn and state.status or nil
		local isPaused, isChecking = status == "paused", status == "live" and state.total > 0
		self.isCountingDown = status == "live" and not isChecking and state.nextIn > 0
		self.shownNextIn = state.nextIn
		self.status:SetShown(status ~= nil)
		if status then
			if self.answers and state.answers > self.answers and not isPaused and not self.pulse:IsPlaying() then self.pulse:Play() end
			self.answers = state.answers
			local colorName = isPaused and "amber" or "gold"
			local rgb = Style.color[colorName]
			self.dot:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
			self.word:SetText(isPaused and "PAUSED" or "LIVE")
			Style.SetTextColor(self.word, colorName)
			local detail = isChecking and (state.done .. " of " .. state.total) or self.isCountingDown and (state.nextIn .. " s") or nil
			local statusWidth = 20 + math.ceil(self.word:GetStringWidth())
			if detail then self.detail:SetText(detail) end
			local detailWidth = detail and 10 + math.ceil(self.detail:GetStringWidth()) or 0
			local isBar = isChecking and (not room or width + 14 + statusWidth + detailWidth + 12 + barWidth <= room)
			if room and not isBar and width + 14 + statusWidth + detailWidth > room then detail = nil end
			self.detail:SetShown(detail ~= nil)
			if detail then
				self.detail:ClearAllPoints()
				self.detail:SetPoint("LEFT", self.word, "RIGHT", 10, 0)
				statusWidth = statusWidth + detailWidth
			end
			self.bar:SetShown(isBar)
			if isBar then
				self.bar:ClearAllPoints()
				self.bar:SetPoint("LEFT", self.detail, "RIGHT", 12, 0)
				self.bar:SetProgress(state.done / state.total)
				statusWidth = statusWidth + 12 + barWidth
			end
			self.status:SetWidth(statusWidth)
			width = width + 14 + statusWidth
		end
		self:SetWidth(width)
		scheduleSecond()
		return width
	end
	controls[#controls + 1] = control
	return control
end

-- Redraws the shown controls and 12 min lines alone: a click, the checks' answers (Selling.lua, one per burst), so a
-- line's now moves on without a redraw of its list.
function Planner.RefreshAuctionWatch()
	-- Away from AH every control and line is hidden: the window's own redraws hide them.
	if InCombatLockdown() or not Planner.isAuctionHouseOpen then return end
	for _, control in ipairs(controls) do
		if control:IsVisible() then control:Fill() end
	end
	for _, line in ipairs(watchLines) do
		if line.itemID and line:GetParent():IsVisible() then line:Fill(line.itemID, line.lineWidth, line.lineHeight) end
	end
end
Planner.RefreshAuctionWatch = Planner.Measured("timer:AH watch control", Planner.RefreshAuctionWatch)
