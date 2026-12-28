-- The Cooldowns tab: the account's cooldowns as flags on a timeline (CooldownTimeline.lua says where each stands), and
-- under it the shopping list (CooldownShopping.lua) and the profit chart. A click on a flag or a ready icon opens the
-- cooldown guide.

local _, Planner = ...
local Style = Planner.Style
local Chart = Planner.Chart
local sizes = Planner.timelineSizes

-- The timeline's room in its card: 16 at each side, and at most this high, so the chart keeps its room under it.
local cardPadding, timelineMaxHeight = 16, 464
local ringWidth = 2
-- The text's center sits this much lower than a bigger text's beside it, so both stand on one line.
local function baselineShift(bigSize, smallSize) return -math.floor((bigSize - smallSize) * 0.388 + 0.5) end

-- How an entry's reagents stand (Planner.CooldownSupply): the glyph on its icon and the words in its tooltip.
local badgeNames = { toBuy = "cart", unpicked = "cart", toSend = "arrow", inMail = "mail" }
local reagentTexts = { toBuy = "On the shopping list", unpicked = "Not on the shopping list", toSend = "Bought, to send", inMail = "In the mail" }

local function showEntryTooltip(owner)
	local entry = owner.entry
	local place, clockNow = entry.place, time()
	local tooltip
	if place.isWeekly then
		tooltip = Planner.WeeklyTooltip(place.doneUntil, clockNow)
		if place.isDue then tooltip.sub = Style.Colorize("amber", place.timeText) .. " · " .. tooltip.sub end
	else
		tooltip = Planner.CooldownTooltip(place.cooldown.tracked, place.record, place.profession, clockNow)
	end
	-- The timeline shows the class only.
	if not (entry.owners and #entry.owners > 1) then tooltip.characterTitle = Planner.CharacterTitle(entry.classFile, entry.name) end
	local supply = entry.supply
	if supply and badgeNames[supply.reagents] then
		table.insert(tooltip.sections, 1, { caption = "REAGENTS", rows = { { name = reagentTexts[supply.reagents], count = " " } } })
	end
	if entry.isMissing then table.insert(tooltip.sections, 1, { caption = "MISSING", rows = entry.missingRows }) end
	if entry.owners and #entry.owners > 1 then
		local rows = {}
		for index, name in ipairs(entry.owners) do rows[index] = { name = name, count = " " } end
		table.insert(tooltip.sections, 1, { caption = "CHARACTERS", rows = rows })
	end
	Planner.ShowCooldownTooltip(owner, tooltip)
end

-- A button with an entry: its tooltip, its guide on a click (the weekly has none) and its item at AH on a right-click.
local function createEntryButton(parent, openGuide)
	local button = CreateFrame("Button", nil, parent)
	button:RegisterForClicks("LeftButtonUp")
	button:SetScript("OnEnter", showEntryTooltip)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	button:SetScript("OnClick", function(self)
		local place = self.entry.place
		if place.isWeekly then return end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		GameTooltip:Hide()
		openGuide(place, self)
	end)
	Planner.SearchItemOnRightClick(button, function(self)
		local cooldown = self.entry.place.cooldown
		return cooldown and cooldown.tracked.iconItemID
	end)
	return button
end

-- The spot on an icon's top right corner while its reagents need work: a cart on gold (on the shopping list), an arrow
-- (bought, to send) or an envelope (in the crafter's mail) in amber on dark. A running cooldown nothing is bought for has a gray cart. On
-- a running one the cart is a switch: a click puts its reagents on the list or takes them off.
local badgeSize, badgeGlyphSize = 18, 11
local function paintBadge(badge)
	local isHovered = badge.isSwitch and badge.isHovered
	badge.face:SetColor(badge.isOnList and (isHovered and "goldHover" or "gold") or "panel3", 1)
	Style.SetGlyph(badge.glyph, badge.name, badge.isOnList and "ink" or badge.name ~= "cart" and "amber" or isHovered and "text" or "textDim")
end
local function createBadge(icon)
	local badge = CreateFrame("Button", nil, icon)
	badge:SetSize(badgeSize, badgeSize)
	badge:SetPoint("TOPRIGHT", 7, 5)
	badge:SetFrameLevel(icon:GetFrameLevel() + 4)
	-- A bigger target, to the right: the class icon is under it, another flag can be close over it.
	badge:SetHitRectInsets(-3, -7, -3, -2)
	badge.face = Style.Pill(badge, badgeSize, "panel3")
	badge.glyph = Style.Glyph(badge, "cart", badgeGlyphSize, "amber")
	badge.glyph:SetPoint("CENTER")
	badge:SetScript("OnEnter", function(self)
		self.isHovered = true
		paintBadge(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.isOnList and "Remove from the shopping list" or "Buy reagents now", 1, 1, 1)
		Style.ShowTooltip()
	end)
	badge:SetScript("OnLeave", function(self)
		self.isHovered = false
		paintBadge(self)
		GameTooltip:Hide()
	end)
	badge:SetScript("OnHide", function(self) self.isHovered = false end)
	badge:SetScript("OnClick", function(self)
		local entry = self.entry
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		GameTooltip:Hide()
		Planner.ToggleCooldownBoughtAhead(entry.guid, entry.place.cooldown.tracked.key, entry.place.endTime)
	end)
	Planner.SearchItemOnRightClick(badge, function(self) return self.entry.place.cooldown.tracked.iconItemID end)
	return badge
end
local function setBadge(icon, entry)
	local supply = entry.supply
	local name = supply and badgeNames[supply.reagents]
	if not icon.supplyBadge then
		if not name then return end
		icon.supplyBadge = createBadge(icon)
	end
	local badge = icon.supplyBadge
	badge:SetShown(name ~= nil)
	badge.name, badge.entry = name, entry
	badge.isOnList = name == "cart" and supply.reagents == "toBuy"
	badge.isSwitch = name == "cart" and not entry.place.isReady
	-- Without a switch the icon under it keeps its hover and click.
	badge:EnableMouse(badge.isSwitch)
	if name then paintBadge(badge) end
end

-- A ready craft: its icon in a ring, green when it can be made now, amber when it misses something, with its badge. Also in the
-- cooldown pop-up.
function Planner.CreateReadyCraft(parent, onClick)
	local craft = createEntryButton(parent, onClick)
	craft.ring = Style.RoundedFill(craft, Style.radius.box)
	craft.icon = Style.Icon(craft, 36)
	craft.icon:SetPoint("CENTER")
	function craft:Fill(entry, iconSize)
		self.entry = entry
		self:SetSize(iconSize + 2 * ringWidth, iconSize + 2 * ringWidth)
		self.ring:SetColor(entry.isMissing and "amber" or "green", 1)
		self.icon:SetSize(iconSize, iconSize)
		self.icon:SetIcon(entry.place.icon)
		setBadge(self.icon, entry)
	end
	return craft
end

-- What an entry ({ guid, place }) misses and how its reagents stand. supply: Planner.CooldownSupply, worked out before: the
-- missing rows name what your AH character has.
function Planner.AddEntrySupply(entry, supply, clockNow)
	entry.missingRows = Planner.CooldownMissingRows(entry.place, clockNow)
	entry.isMissing = #entry.missingRows > 0
	entry.supply = entry.place.cooldown and supply.states[entry.guid][entry.place.cooldown.tracked.key]
end

local function createTimeline(parent, openGuide)
	local timeline = CreateFrame("Frame", nil, parent)
	timeline.walls = Chart.NewPool(function() return Style.Fill(timeline, "BACKGROUND", "white", 0.14) end)
	timeline.poles = Chart.NewPool(function() return Style.Fill(timeline, "BORDER", "white") end)
	timeline.rails = Chart.NewPool(function() return Style.Fill(timeline, "ARTWORK", "white") end)
	-- A stop on the line: a white pill, hollow but for the next one.
	timeline.stops = Chart.NewPool(function()
		local stop = CreateFrame("Frame", nil, timeline)
		stop:SetHeight(sizes.stop)
		Style.Pill(stop, sizes.stop, "text", 1, "ARTWORK")
		stop.hole = CreateFrame("Frame", nil, stop)
		stop.hole:SetPoint("TOPLEFT", 3, -3)
		stop.hole:SetPoint("BOTTOMRIGHT", -3, 3)
		Style.Pill(stop.hole, sizes.stop - 6, "panel2", 1, "ARTWORK")
		return stop
	end)
	timeline.now = CreateFrame("Frame", nil, timeline)
	timeline.now:SetSize(sizes.now, sizes.now)
	Style.Pill(timeline.now, sizes.now, "green", 1, "ARTWORK")
	timeline.flags = Chart.NewPool(function()
		local flag = createEntryButton(timeline, openGuide)
		flag.icon = Style.Icon(flag, 36)
		flag.icon:SetPoint("LEFT")
		flag.timeLeft = Style.Text(flag, Style.size.heading, "text", true)
		flag.clock = Style.Text(flag, sizes.clock, "textDim")
		-- Whose it is: the class icon on the corner; how many it is for on the weekly of several characters.
		flag.badge = CreateFrame("Frame", nil, flag)
		flag.badge:SetFrameLevel(flag:GetFrameLevel() + 3)
		flag.badge:SetPoint("BOTTOMRIGHT", flag.icon, "BOTTOMRIGHT", sizes.badgeOverhang, -sizes.badgeOverhang)
		-- A dark edge keeps the badge apart from the icon under it.
		flag.badge.edge = flag.badge:CreateTexture(nil, "BACKGROUND")
		flag.badge.edge:SetTexture(Style.media .. "circle")
		flag.badge.edge:SetPoint("TOPLEFT", -2, 2)
		flag.badge.edge:SetPoint("BOTTOMRIGHT", 2, -2)
		local cardColor = Style.color.panel2
		flag.badge.edge:SetVertexColor(cardColor[1], cardColor[2], cardColor[3])
		flag.classRing = Planner.CreateClassIcon(flag.badge, 24)
		flag.classRing:SetPoint("CENTER")
		flag.count = CreateFrame("Frame", nil, flag)
		flag.count:SetFrameLevel(flag:GetFrameLevel() + 3)
		flag.count:SetSize(24, 24)
		flag.count:SetPoint("CENTER", flag.badge)
		Style.Pill(flag.count, 24, "panel3", 1, "ARTWORK")
		flag.count.label = Style.Text(flag.count, Style.size.caption, "text", true)
		flag.count.label:SetPoint("CENTER")
		return flag
	end)
	timeline.owners = Chart.NewPool(function()
		local owner = CreateFrame("Frame", nil, timeline)
		owner.classRing = Planner.CreateClassIcon(owner, sizes.portrait)
		owner.classRing:SetPoint("LEFT")
		owner:EnableMouse(true)
		-- The ring colors know only what the character had then.
		owner:SetScript("OnEnter", function(self)
			local character = self.entry.place.character
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(Planner.CharacterTitle(self.entry.classFile, self.entry.name), 1, 1, 1)
			Style.SetTooltipLineSize(Style.size.heading)
			if not character.isYou and character.record.savedAt then
				local rgb = Style.color[Planner.IsOldData(character.record.savedAt) and "amber" or "textDim"]
				GameTooltip:AddLine("Seen " .. Planner.SavedAgoText(character.record.savedAt), rgb[1], rgb[2], rgb[3])
			end
			Style.ShowTooltip()
		end)
		owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
		return owner
	end)
	timeline.crafts = Chart.NewPool(function() return Planner.CreateReadyCraft(timeline, openGuide) end)
	timeline.labels = Chart.NewPool(function()
		local label = CreateFrame("Frame", nil, timeline)
		label:SetHeight(20)
		label.text = Style.Text(label, sizes.label, "text", true)
		label.text:SetPoint("LEFT")
		label.gold = Style.Text(label, sizes.gold, "green", true)
		label.gold:SetPoint("LEFT", label.text, "RIGHT", sizes.goldGap, baselineShift(sizes.label, sizes.gold))
		return label
	end)
	timeline.measures = {}
	function timeline.WidthOf(text, size, isSemibold)
		local key = size .. (isSemibold and "semibold" or "regular")
		if not timeline.measures[key] then
			timeline.measures[key] = Style.Text(timeline, size, "text", isSemibold)
			timeline.measures[key]:Hide()
		end
		return Style.StringWidth(timeline.measures[key], text)
	end
	return timeline
end

local function drawTimeline(timeline, plan)
	timeline:SetScale(plan.drawScale)
	local function place(region, x, y, width, height)
		region:ClearAllPoints()
		region:SetPoint("TOPLEFT", x, -y)
		region:SetSize(width, height)
	end
	local width, lineY = plan.width, plan.lineY
	timeline:SetSize(width, plan.height)
	local hasReady, hasLater = #plan.ready > 0, plan.hasLater

	-- The line: green up to now, white today, gray after today, dashed after 48 hours.
	local function rail(from, to, colorName)
		if to <= from then return end
		local part = timeline.rails:Take()
		Chart.SetColor(part, colorName)
		place(part, from, lineY - sizes.rail / 2, to - from, sizes.rail)
	end
	if hasReady then rail(0, plan.nowX, "green") end
	rail(plan.nowX, plan.walls[1].x, "text")
	rail(plan.walls[1].x, plan.lineEnd, "gray")
	if hasLater then
		for x = plan.lineEnd + 12, width - 8, 16 do rail(x, x + 8, "gray") end
	end
	timeline.rails:Finish()
	for _, wall in ipairs(plan.walls) do
		if wall.day or hasLater then place(timeline.walls:Take(), wall.x, 0, Style.PixelSize(), plan.height) end
	end
	timeline.walls:Finish()

	if hasReady then
		local pole = timeline.poles:Take()
		Chart.SetColor(pole, "green")
		place(pole, plan.nowX - 1, 0, 2, lineY)
	end
	for _, data in ipairs(plan.poles) do
		local pole, stop = timeline.poles:Take(), timeline.stops:Take()
		Chart.SetColor(pole, data.isNext and "text" or "gray")
		place(pole, data.x, data.y, 2, lineY - data.y)
		place(stop, data.x + 1 - sizes.stop / 2, lineY - sizes.stop / 2, data.stopWidth, sizes.stop)
		stop.hole:SetShown(not data.isNext)
	end
	timeline.poles:Finish()
	timeline.stops:Finish()
	place(timeline.now, plan.nowX - sizes.now / 2, lineY - sizes.now / 2, sizes.now, sizes.now)

	for _, data in ipairs(plan.flags) do
		local flag, size, entry = timeline.flags:Take(), data.size, data.entry
		flag.entry = entry
		place(flag, data.x, data.y - data.grow, data.width, size.icon + 2 * data.grow)
		flag.icon:SetSize(size.icon, size.icon)
		flag.icon:SetIcon(entry.place.icon)
		local isShared = entry.owners ~= nil and #entry.owners > 1
		flag.badge:SetShown(not isShared)
		flag.badge:SetSize(size.badge, size.badge)
		flag.classRing:SetSize(size.badge, size.badge)
		flag.classRing:SetClass(entry.classFile)
		flag.count:SetShown(isShared)
		if isShared then flag.count.label:SetText(#entry.owners) end
		setBadge(flag.icon, entry)
		local textX, middle = size.icon + size.gap, data.grow + size.icon / 2
		flag.timeLeft:SetFontObject(Style.FontObject(size.time, true))
		flag.timeLeft:SetText(data.flag.timeText)
		flag.timeLeft:ClearAllPoints()
		flag.timeLeft:SetPoint("LEFT", flag, "TOPLEFT", textX, -math.floor(middle - size.time * 0.45 + 0.5))
		flag.clock:SetText(data.flag.clockText)
		flag.clock:ClearAllPoints()
		flag.clock:SetPoint("LEFT", flag, "TOPLEFT", textX, -math.floor(middle + 3 + sizes.clock / 2 + 0.5))
	end
	timeline.flags:Finish()

	for _, data in ipairs(plan.ready) do
		local owner, iconSize = timeline.owners:Take(), plan.size.icon
		local classFile = data.entry.classFile
		owner.entry = data.entry
		place(owner, 0, data.y, sizes.portrait, iconSize)
		owner.classRing:SetClass(classFile)
		for _, craftData in ipairs(data.crafts) do
			local craft = timeline.crafts:Take()
			craft:Fill(craftData.entry, iconSize)
			craft:ClearAllPoints()
			craft:SetPoint("TOPLEFT", craftData.x - ringWidth, -(data.y - ringWidth))
		end
	end
	timeline.owners:Finish()
	timeline.crafts:Finish()

	for _, data in ipairs(plan.labels) do
		local label = timeline.labels:Take()
		place(label, data.x, 0, data.width, 20)
		label.text:SetText(data.text)
		Style.SetTextColor(label.text, data.color)
		label.gold:SetText(data.goldText or "")
	end
	timeline.labels:Finish()
end

function Planner.BuildCooldownsTab(panel)
	panel:SetScript("OnSizeChanged", function(self, width)
		if self:IsShown() and self.filledWidth and self.filledWidth ~= width then Planner.RequestRefresh() end
	end)
	local guide = Planner.CreateCooldownGuide(panel)
	local card = Style.Card(panel)
	card:SetPoint("TOPLEFT")
	card:SetPoint("TOPRIGHT")
	local timeline = createTimeline(card, function(place, button)
		guide.Open(place.character, place.cooldown.tracked, place.profession, place.isReady, button)
	end)
	local emptyText = Style.Text(card, Style.size.body, "textDim")
	emptyText:SetPoint("TOPLEFT", cardPadding, -cardPadding)
	emptyText:SetText("No cooldowns yet. A character shows here after a login: transmutes, Mooncloth, Salt Shaker, Dedicated Study.")
	local chartCard = Style.Card(panel)
	chartCard:SetPoint("TOPRIGHT", card, "BOTTOMRIGHT", 0, -Style.gap)
	local chart = Planner.CreateProfitChart(chartCard)
	chart:SetPoint("TOPLEFT", cardPadding, -cardPadding)
	local shoppingCard = Style.Card(panel)
	shoppingCard:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -Style.gap)
	local shopping = Planner.CreateCooldownShopping(shoppingCard)
	shopping:SetPoint("TOPLEFT", cardPadding, -cardPadding)

	-- The times count down: one redraw a minute, only while the tab shows.
	local ticker
	panel:HookScript("OnShow", function()
		ticker = C_Timer.NewTicker(60, function() if not InCombatLockdown() then Planner.RefreshWindow() end end)
	end)
	panel:HookScript("OnHide", function()
		if ticker then ticker:Cancel() end
		ticker = nil
	end)

	local drawnSignature, timelineHeight
	return function()
		local width, clockNow = panel:GetWidth(), time()
		panel.filledWidth = width
		local entries = Planner.AccountCooldownEntries(clockNow)
		Planner.SaveProfitDay(entries, clockNow)
		-- Before the missing rows: they name what your AH character has.
		local supply = Planner.CooldownSupply(clockNow)
		for _, entry in ipairs(entries) do Planner.AddEntrySupply(entry, supply, clockNow) end

		-- The timeline moves only with the minute, the width or a cooldown: most redraws (bag and AH events) skip it.
		local parts = { math.floor(clockNow / 60), width }
		for _, entry in ipairs(entries) do
			local place = entry.place
			parts[#parts + 1] = table.concat({ entry.name, place.name, place.endTime or "", place.timeText, place.isHeld and "held" or "",
				entry.profit and math.floor(entry.profit / 100 + 0.5) or "" }, ":")
			local crafts = entry.supply
			if crafts then parts[#parts + 1] = crafts.reagents or "none" end
			for _, row in ipairs(entry.missingRows) do parts[#parts + 1] = row.name .. row.count end
		end
		local signature = table.concat(parts, "|")
		if signature ~= drawnSignature then
			drawnSignature = signature
			local hasTimeline = false
			for _, entry in ipairs(entries) do hasTimeline = hasTimeline or not entry.place.isHeld end
			timeline:SetShown(hasTimeline)
			emptyText:SetShown(not hasTimeline)
			timelineHeight = 20
			if hasTimeline then
				local plan = Planner.LayOutCooldownTimeline(entries, clockNow, { width = width - 2 * cardPadding, height = timelineMaxHeight }, timeline.WidthOf)
				drawTimeline(timeline, plan)
				-- Anchors of a scaled frame are in its own units.
				timeline:ClearAllPoints()
				timeline:SetPoint("TOPLEFT", cardPadding / plan.drawScale, -cardPadding / plan.drawScale)
				timelineHeight = math.ceil(plan.height * plan.drawScale)
			end
			card:SetHeight(timelineHeight + 2 * cardPadding)
		end

		local hasChart = Planner.HasProfitHistory()
		chartCard:SetShown(hasChart)
		-- Also with nobody who can craft yet: its head reads the prices that say which craft pays.
		local hasShopping = false
		for _, entry in ipairs(entries) do hasShopping = hasShopping or not entry.place.isWeekly end
		shoppingCard:SetShown(hasShopping)
		local room = panel:GetHeight() - timelineHeight - 4 * cardPadding - Style.gap
		local shoppingWidth = hasShopping and math.floor((width - Style.gap) / 2) or 0
		local chartWidth = hasShopping and width - Style.gap - shoppingWidth or width
		local lowerHeight = math.min(room, Planner.profitChartMaxHeight)
		if hasChart then
			lowerHeight = chart:Draw(chartWidth - 2 * cardPadding, room, clockNow)
			chartCard:SetSize(chartWidth, lowerHeight + 2 * cardPadding)
		end
		if hasShopping then
			shoppingCard:SetSize(shoppingWidth, lowerHeight + 2 * cardPadding)
			shopping:Fill(supply, shoppingWidth - 2 * cardPadding, lowerHeight)
		end
		if guide:IsShown() then guide.Redraw() end
	end
end
