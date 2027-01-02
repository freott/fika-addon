-- The Gear tab's Upgrades view: what to buy for the level you are now. Left: a row per slot with its best buy, each with Buy.
-- Right: every piece for the picked slot that beats the worn one, for your level and the next five. No picks: the shopping
-- for later levels is the Leveling view's. The logic is GearUpgrades.lua.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
local panelWidth = 610
local headHeight, columnsHeight, padding = 48, 28, 14
local slotRowHeight, groupHeight, offerRowHeight, titleHeight, jumpHeight = 38, 28, 31, 29, 33
local buyWidth, priceWidth, gainWidth = Planner.gearBuyWidth, 64, 64
-- The bar of a slot is full from this upgrade: one empty slot would make the other bars dots.
local slotsFullGain = 1
-- The most slots a class has, and one frame's share of making the rows.
local slotRowCount, buildMs = 17, 4
-- A row of the right list: the card less its edge and the scroll bar's room, which is most of the row's right margin.
local offerRowWidth = panelWidth - 2 - 14
-- The columns from the right edge of a row: Buy, the cost (a bar and the price), the upgrade (a bar and the percent).
-- The left list ends that much before the card's edge: its scroll bar stands there.
local slotsRight = 10
local slotColumns = { right = padding - slotsRight, costBar = 42, gainBar = 66, name = 146, priceWidth = priceWidth, gainWidth = gainWidth, hasBuy = true }
local offerColumns = { right = 2, costBar = 58, gainBar = 84, name = 74, priceWidth = priceWidth, gainWidth = gainWidth, hasBuy = true }
for _, columns in ipairs({ slotColumns, offerColumns }) do
	columns.cost = columns.right + buyWidth + 10
	columns.gain = columns.cost + columns.costBar + 8 + priceWidth + 12
	columns.nameEnd = columns.gain + columns.gainBar + 8 + gainWidth + 12
end

-- A column title of a card, x from its left edge.
local function columnHead(parent, text, x)
	local head = Style.Text(parent, Style.size.caption, "textDim")
	head:SetPoint("LEFT", parent, "TOPLEFT", x, -headHeight - columnsHeight / 2)
	head:SetText(text)
	return head
end

-- A warrior's weapon styles (Planner.GearWeaponStyle) in the order of their switch.
local weaponStyles, weaponLabels = { "twoHand", "shield", "dualWield" }, { "Two-Hand", "One-Hand + Shield", "Dual Wield" }

-- Builds the view in parent; Check AH goes on the switch's line above it. Returns the view and draw(plan).
function Planner.BuildUpgradesView(parent)
	local view = CreateFrame("Frame", nil, parent)
	local slotsCard, offersCard = Style.Card(view), Style.Card(view)
	offersCard:SetPoint("TOPRIGHT")
	offersCard:SetPoint("BOTTOMRIGHT")
	offersCard:SetWidth(panelWidth)
	slotsCard:SetPoint("TOPLEFT")
	slotsCard:SetPoint("BOTTOMRIGHT", offersCard, "BOTTOMLEFT", -gap, 0)
	-- What lives for one visit: the picked slot, the folded titles, the sort, and the most a piece may cost.
	local state
	local function resetVisit() state = { folded = {}, sort = { key = "gain", isUp = false } } end
	resetVisit()

	local check = Style.Button(view, "Check AH", "secondary", function(self) self.checkState.Start() end, "reset")
	check:SetPoint("BOTTOMRIGHT", view, "TOPRIGHT", 0, gap)
	Style.SetTooltip(check, function(self) return "Check AH", self.checkState and self.checkState.GetTooltip() end)

	-- Right of the view switch's widest state, a class plan's five views.
	local weaponSwitch = Style.Segment(view, weaponLabels, function(index)
		Planner.PickGearWeaponStyle(state.plan, weaponStyles[index])
		state.isScrollToTop, state.rowKey = true, "MainHand"
		Planner.RefreshWindow()
	end)
	weaponSwitch:SetPoint("BOTTOMLEFT", offersCard, "TOPLEFT", 0, gap)
	weaponSwitch:Hide()
	local function drawWeaponSwitch(plan, ownership)
		local weaponStyle, canDualWield = Planner.GearWeaponStyle(plan, ownership)
		weaponSwitch:SetShown(weaponStyle ~= nil)
		if not weaponStyle then return end
		for index, style in ipairs(weaponStyles) do
			weaponSwitch:SetOptionShown(index, style ~= "dualWield" or canDualWield)
			if style == weaponStyle then weaponSwitch:Select(index) end
		end
	end

	----------------------------------------------------------------------------------------------------
	-- Left: a row per slot
	----------------------------------------------------------------------------------------------------
	local maxPerItem = Style.MaxPerItem(slotsCard, function() Planner.RefreshWindow() end)
	maxPerItem:SetPoint("TOPLEFT", padding, -8)
	local money = Style.Text(slotsCard, Style.size.body, "text", true)
	money:SetPoint("RIGHT", slotsCard, "TOPRIGHT", -padding, -headHeight / 2)
	local moneyLabel = Style.Text(slotsCard, Style.size.body, "textDim")
	moneyLabel:SetPoint("RIGHT", money, "LEFT", -8, 0)
	moneyLabel:SetText("Your gold")
	columnHead(slotsCard, "Slot", padding)
	columnHead(slotsCard, "Best buy", slotColumns.name - 38)
	-- The bars of the rows start under their titles; the card is as wide as the room beside the right one.
	local gainHead, costHead = columnHead(slotsCard, "Upgrade", 0), columnHead(slotsCard, "Cost", 0)
	local function placeHeads(width)
		gainHead:SetPoint("LEFT", slotsCard, "TOPLEFT", width - slotColumns.gain - gainWidth - 8 - slotColumns.gainBar, -headHeight - columnsHeight / 2)
		costHead:SetPoint("LEFT", slotsCard, "TOPLEFT", width - slotColumns.cost - priceWidth - 8 - slotColumns.costBar, -headHeight - columnsHeight / 2)
	end
	local slotsArea = Style.ScrollArea(slotsCard)
	slotsArea:SetPoint("TOPLEFT", 0, -headHeight - columnsHeight)
	slotsArea:SetPoint("BOTTOMRIGHT", -slotsRight, 4)
	-- The first draw can come before the cards have their size.
	slotsCard:SetScript("OnSizeChanged", function() Planner.RequestRefresh("layout") end)
	-- While the rows are made and the pieces compared; the items of a full AH take seconds the first time after a patch.
	local loadingText = Style.Text(slotsCard, Style.size.body, "textDim")
	loadingText:SetPoint("TOPLEFT", slotsArea, "TOPLEFT", padding, -padding)
	loadingText:SetText("Loading items...")
	local slotRows, groupTexts = {}, {}
	local function slotRowAt(index)
		local row = slotRows[index]
		if row then return row end
		row = CreateFrame("Button", nil, slotsArea.content)
		row.isUpgradeSlotRow, row.tooltipAnchor = true, "ANCHOR_RIGHT"
		row:SetHeight(slotRowHeight)
		row.selection = Style.Selection(row, "white", 0.15)
		Style.AddHighlight(row, 0.05)
		row.label = Style.Text(row, Style.size.body, "textDim")
		row.label:SetPoint("LEFT", padding, 0)
		Planner.AddGearOfferParts(row, slotColumns, 28, Style.size.body)
		row.soon = Style.Text(row, Style.size.caption, "amber")
		row.soon:SetPoint("RIGHT", -slotColumns.nameEnd, 0)
		row.none = Style.Text(row, Style.size.body, "faint")
		row.none:SetPoint("LEFT", slotColumns.name - 38, 0)
		row.none:SetText("No upgrade")
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if self.offer and Planner.HandleGearOfferClick(self.offer, button) or button == "RightButton" then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			state.isScrollToTop = state.rowKey ~= self.rowKey
			state.rowKey = self.rowKey
			Planner.RefreshWindow()
		end)
		slotRows[index] = row
		return row
	end
	local groupTitles = { { "best", "Best buys" }, { "soon", "Much better soon" }, { "small", "Small upgrades" }, { "none", "Nothing at AH" } }
	local function drawSlots(upgrades, groups, classFile)
		local width = slotsCard:GetWidth() - slotsRight
		placeHeads(width)
		local y, rowCount = 0, 0
		for index, title in ipairs(groupTitles) do
			local entries = groups[title[1]]
			local text = groupTexts[index]
			if not text then
				text = CreateFrame("Frame", nil, slotsArea.content)
				text:SetHeight(groupHeight)
				local line = Style.Hairline(text, 0.065)
				line:SetPoint("TOPLEFT")
				line:SetPoint("TOPRIGHT")
				text.label = Style.Text(text, Style.size.caption, "gold", true)
				text.label:SetPoint("LEFT", padding, 0)
				text.label:SetText(title[2])
				text.count = Style.Text(text, Style.size.caption, "faint")
				text.count:SetPoint("LEFT", text.label, "RIGHT", 8, 0)
				groupTexts[index] = text
			end
			text:SetShown(#entries > 0)
			if #entries > 0 then
				text:ClearAllPoints()
				text:SetPoint("TOPLEFT", 0, -y)
				text:SetWidth(width)
				text.count:SetText(tostring(#entries))
				y = y + groupHeight
			end
			for _, entry in ipairs(entries) do
				rowCount = rowCount + 1
				local row = slotRowAt(rowCount)
				local isPicked = entry.row.key == state.rowKey
				row.rowKey = entry.row.key
				row:Show()
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 0, -y)
				row:SetWidth(width)
				row.label:SetText(Planner.GearSlotLabel(entry.row.key, classFile))
				row.label:SetFontObject(Style.FontObject(Style.size.body, isPicked))
				Style.SetTextColor(row.label, isPicked and "gold" or "textDim")
				row.selection:SetShown(isPicked)
				row.none:SetShown(entry.offer == nil)
				local isSoon = entry.offer ~= nil and entry.offer.isNext
				row.soon:SetShown(isSoon)
				if isSoon then row.soon:SetText("level " .. entry.offer.start) end
				if entry.offer then
					row:FillOffer(entry.offer, upgrades, width - slotColumns.name - slotColumns.nameEnd - (isSoon and 64 or 0), slotsFullGain)
				else
					row:HideOffer()
				end
				y = y + slotRowHeight
			end
		end
		for index = rowCount + 1, #slotRows do slotRows[index]:Hide() end
		slotsArea:SetContentHeight(y)
	end

	----------------------------------------------------------------------------------------------------
	-- Right: every piece of the picked slot
	----------------------------------------------------------------------------------------------------
	local slotCaption = Style.Text(offersCard, Style.size.body, "gold", true)
	slotCaption:SetPoint("LEFT", offersCard, "TOPLEFT", padding, -headHeight / 2)
	local wornText = Style.Text(offersCard, Style.size.body, "textDim")
	wornText.mayShorten = true
	wornText:SetPoint("LEFT", slotCaption, "RIGHT", 14, 0)
	local sortHeads = Planner.CreateGearSortHeads(offersCard, -headHeight, columnsHeight, { { "level", "Level", padding, false },
		{ "gain", "Upgrade", offerRowWidth - offerColumns.gain - gainWidth - 8 - offerColumns.gainBar, false },
		{ "cost", "Cost", offerRowWidth - offerColumns.cost - priceWidth - 8 - offerColumns.costBar, true } }, function(sort)
		state.sort, state.isScrollToTop = sort, true
		Planner.RefreshWindow()
	end)

	local listArea = CreateFrame("Frame", nil, offersCard)
	listArea:SetPoint("TOPLEFT", 0, -headHeight - columnsHeight)
	listArea:SetPoint("BOTTOMRIGHT", -2, 4)
	local shownUpgrades, biggestGain
	local function fillRow(row, data)
		if not row.columns then
			row.isUpgradeOfferRow, row.tooltipAnchor = true, "ANCHOR_LEFT"
			Style.AddHighlight(row, 0.05)
			Planner.AddGearOfferParts(row, offerColumns, 24, Style.size.caption)
			row.level = Style.Text(row, Style.size.caption, "textDim")
			row.level:SetPoint("LEFT", padding, 0)
			row.fold = Style.Glyph(row, "chevron", 12, "gold")
			row.title = Style.Text(row, Style.size.caption, "gold", true)
			row.count = Style.Text(row, Style.size.caption, "faint")
			row.count:SetPoint("LEFT", row.title, "RIGHT", 8, 0)
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row:SetScript("OnClick", function(self, button)
				if self.offer then Planner.HandleGearOfferClick(self.offer, button) return end
				if button ~= "LeftButton" or not self.foldKey then return end
				PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
				state.folded[self.foldKey] = not state.folded[self.foldKey] or nil
				Planner.RefreshWindow()
			end)
		end
		-- Unseen, but a click would still reach its Buy.
		if data.isBlank then
			row:HideOffer()
			return
		end
		row.foldKey = data.foldKey
		local isTitle = data.offer == nil
		for _, part in ipairs({ row.fold, row.title, row.count }) do part:SetShown(isTitle) end
		row.level:SetShown(not isTitle)
		if isTitle then
			row:HideOffer()
			local left = data.isPart and 34 or padding
			local colorName = data.isPart and "textDim" or "gold"
			Style.SetGlyph(row.fold, "chevron", colorName)
			row.fold:SetRotation(state.folded[data.foldKey] and math.pi / 2 or 0)
			row.fold:SetPoint("LEFT", left, 0)
			row.title:SetPoint("LEFT", left + 20, 0)
			row.title:SetText(data.title)
			Style.SetTextColor(row.title, data.isPart and "text" or "gold")
			row.count:SetText(tostring(data.count))
		else
			row.level:SetText(tostring(data.offer.start))
			row:FillOffer(data.offer, shownUpgrades, offerRowWidth - offerColumns.name - offerColumns.nameEnd, biggestGain)
		end
	end
	local listView = CreateScrollBoxListLinearView()
	listView:SetElementExtentCalculator(function(_, data) return data.height end)
	listView:SetElementInitializer("Button", fillRow)
	local list = Style.ScrollList(listArea, listView, true)

	-- The next levels' title while it is below the view: at the bottom edge, a click jumps to it.
	local jump = CreateFrame("Button", nil, offersCard)
	jump:SetHeight(jumpHeight)
	jump:SetPoint("BOTTOMLEFT", 1, 1)
	jump:SetPoint("BOTTOMRIGHT", -1, 1)
	jump:SetFrameLevel(offersCard:GetFrameLevel() + 20)
	-- Round at the bottom like the card, square at the top.
	Style.RoundedFill(jump, Style.radius.card):SetColor("panel", 1)
	local jumpTop = Style.Fill(jump, "BACKGROUND", "panel", 1)
	jumpTop:SetPoint("TOPLEFT")
	jumpTop:SetPoint("BOTTOMRIGHT", 0, Style.radius.card)
	Style.AddHighlight(jump, 0.06)
	local jumpLine = Style.Hairline(jump, 0.16)
	jumpLine:SetPoint("TOPLEFT")
	jumpLine:SetPoint("TOPRIGHT")
	local jumpArrow = Style.Glyph(jump, "arrow", 14, "gold")
	jumpArrow:SetRotation(-math.pi / 2)
	jumpArrow:SetPoint("LEFT", padding, 0)
	jump.title = Style.Text(jump, Style.size.caption, "gold", true)
	jump.title:SetPoint("LEFT", padding + 20, 0)
	jump.count = Style.Text(jump, Style.size.caption, "faint")
	jump.count:SetPoint("LEFT", jump.title, "RIGHT", 8, 0)
	jump:Hide()
	local nextTitleTop
	local function placeJump()
		jump:SetShown(nextTitleTop ~= nil and nextTitleTop + titleHeight > (list:GetDerivedScrollOffset() or 0) + listArea:GetHeight())
	end
	jump:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		list:ScrollToElementDataByPredicate(function(data) return data.foldKey == "next" end, ScrollBoxConstants.AlignBegin, nil, ScrollBoxConstants.NoScrollInterpolation)
		placeJump()
	end)
	list:RegisterCallback("OnScroll", placeJump, jump)

	-- The pieces of the picked slot in the order of the sort, in four parts, made once per change of what they read.
	local partNames = { "nowBoe", "nowBop", "nextBoe", "nextBop" }
	local parts
	local function partsOf(upgrades, row)
		local key = table.concat({ row.key, state.sort.key, tostring(state.sort.isUp), tostring(maxPerItem.maxCopper) }, ":")
		if parts and parts.upgrades == upgrades and parts.key == key then return parts end
		parts = { upgrades = upgrades, key = key, nowBoe = {}, nowBop = {}, nextBoe = {}, nextBop = {} }
		for _, offer in ipairs(Planner.GearRowOffers(upgrades, row)) do
			if offer.place or not (maxPerItem.maxCopper and offer.price and offer.price > maxPerItem.maxCopper) then
				table.insert(parts[(offer.isNext and "next" or "now") .. (offer.isBoe and "Boe" or "Bop")], offer)
			end
		end
		for _, name in ipairs(partNames) do Planner.SortGearOffers(parts[name], state.sort) end
		parts.biggestGain = Planner.BiggestGearGain(parts.nowBoe, parts.nowBop, parts.nextBoe, parts.nextBop)
		return parts
	end
	local function wornNameOf(worn) return worn and (worn.link and worn.link:match("%[(.-)%]") or C_Item.GetItemInfo(worn.itemID)) or nil end
	local function drawOffers(upgrades, classFile)
		local row = upgrades.rowByKey[state.rowKey]
		sortHeads.Show(state.sort)
		slotCaption:SetShown(row ~= nil)
		wornText:SetShown(row ~= nil)
		if row then
			slotCaption:SetText(Planner.GearSlotLabel(row.key, classFile):upper())
			local wornNames = { wornNameOf(row.worn) }
			-- A two-hander is compared with both hands.
			if row.key == "MainHand" and not upgrades.rowByKey.OffHand then wornNames[#wornNames + 1] = wornNameOf(upgrades.wornOffHand.worn) end
			wornText:SetText(#wornNames > 0 and "You wear " .. table.concat(wornNames, " + ") or "")
			wornText:SetWidth(panelWidth - 2 * padding - 14 - math.ceil(slotCaption:GetStringWidth()))
		end
		local rows, signature, y = {}, { state.rowKey or "", state.sort.key, tostring(state.sort.isUp) }, 0
		nextTitleTop = nil
		local function add(data)
			rows[#rows + 1] = data
			signature[#signature + 1] = data.foldKey and data.foldKey .. (state.folded[data.foldKey] and "-" or "+") or tostring(data.offer.key)
			y = y + data.height
		end
		local shown = row and partsOf(upgrades, row)
		local function addLevels(foldKey, title, boe, bop)
			if #boe + #bop == 0 then return end
			if foldKey == "next" then
				nextTitleTop = y
				jump.title:SetText(title)
				jump.count:SetText(tostring(#boe + #bop))
			end
			add({ foldKey = foldKey, title = title, count = #boe + #bop, height = titleHeight })
			if state.folded[foldKey] then return end
			for _, part in ipairs({ { "BoE", boe }, { "BoP", bop } }) do
				if #part[2] > 0 then
					local partKey = foldKey .. part[1]
					add({ foldKey = partKey, title = part[1], count = #part[2], height = groupHeight, isPart = true })
					for _, offer in ipairs(state.folded[partKey] and {} or part[2]) do add({ offer = offer, height = offerRowHeight }) end
				end
			end
		end
		if shown then
			addLevels("now", "Current level", shown.nowBoe, shown.nowBop)
			addLevels("next", upgrades.to > upgrades.level + 1 and ("Level " .. upgrades.level + 1 .. " to " .. upgrades.to) or ("Level " .. upgrades.to), shown.nextBoe, shown.nextBop)
		end
		shownUpgrades, biggestGain = upgrades, shown and shown.biggestGain
		Style.ShowListData(list, table.concat(signature, ","), rows, function() return CreateDataProvider(rows) end, fillRow)
		if state.isScrollToTop then list:ScrollToBegin(ScrollBoxConstants.NoScrollInterpolation) end
		state.isScrollToTop = nil
		placeJump()
	end

	-- The rows of both lists, made a few ms per frame at the first show: all at once (3000 textures and texts) froze the game.
	-- The right list makes its own, so it gets blank ones, unseen, and uses them again for the pieces.
	local isBuilding, areRowsBuilt, blankRows = false, false, {}
	local function buildRows()
		-- Hidden: the next draw goes on.
		isBuilding = view:IsVisible()
		if not isBuilding then return end
		if InCombatLockdown() then
			C_Timer.After(1, buildRows)
			return
		end
		local stopAt, offerRowCount = debugprofilestop() + buildMs, math.ceil(listArea:GetHeight() / offerRowHeight) + 1
		while #slotRows < slotRowCount or #blankRows < offerRowCount do
			if #slotRows < slotRowCount then
				slotRowAt(#slotRows + 1):Hide()
			else
				blankRows[#blankRows + 1] = { isBlank = true, height = offerRowHeight }
				list:SetDataProvider(CreateDataProvider(blankRows))
			end
			if debugprofilestop() >= stopAt then
				C_Timer.After(0, buildRows)
				return
			end
		end
		isBuilding, areRowsBuilt = false, true
		Planner.RefreshWindow()
	end
	buildRows = Planner.Measured("timer:gear rows", buildRows)

	view:HookScript("OnHide", function()
		resetVisit()
		maxPerItem:Reset()
	end)

	return view, function(plan)
		local planKey = tostring(Planner.GearPlanKey(plan)) .. ":" .. tostring(plan.classFile) .. ":" .. tostring(plan.specName)
		if state.isDrawn and state.planKey == planKey and Planner.SkipsGearRedraw() then return end
		if not areRowsBuilt then
			-- Only the titles; the pieces are compared after it, so the two never share a frame.
			placeHeads(slotsCard:GetWidth() - slotsRight)
			sortHeads.Show(state.sort)
			money:SetText(Style.GoldText(GetMoney()))
			check:SetEnabled(false)
			if not isBuilding then
				isBuilding = true
				listArea:SetAlpha(0)
				C_Timer.After(0, buildRows)
			end
			return
		end
		local upgrades = Planner.GearUpgrades(plan)
		drawWeaponSwitch(plan, upgrades.ownership)
		if state.planKey ~= planKey or not state.isDrawn then
			if state.isDrawn then maxPerItem:Reset() end
			resetVisit()
			state.planKey, state.isDrawn, state.isScrollToTop = planKey, true, true
			slotsArea:ScrollToTop()
		end
		state.plan = plan
		money:SetText(Style.GoldText(GetMoney()))
		local groups = Planner.GearBestBuys(upgrades, maxPerItem.maxCopper)
		-- The first row, until the player picks one.
		if not upgrades.rowByKey[state.rowKey] then
			state.rowKey = nil
			for _, title in ipairs(groupTitles) do
				if not state.rowKey and groups[title[1]][1] then state.rowKey = groups[title[1]][1].row.key end
			end
		end
		loadingText:SetShown(not upgrades.isReady)
		drawSlots(upgrades, groups, plan.classFile)
		drawOffers(upgrades, plan.classFile)
		listArea:SetAlpha(1)
		check.checkState = Planner.GearCheckState("upgrades", upgrades.isReady and function() return Planner.GearUpgradeRequests(upgrades) end or nil)
		check:SetLabel(check.checkState.label)
		check:SetEnabled(check.checkState.isEnabled)
	end
end
