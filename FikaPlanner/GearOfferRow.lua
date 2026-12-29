-- A gear piece as a row: its name with the suffix kept, a hammer on a craft, the upgrade, the cost and Buy, and the heads that
-- sort such a list. The Upgrades view, the Leveling view and the mini planner's Gear view use them.

local _, Planner = ...
local Style = Planner.Style
Planner.gearBuyWidth = 56

local slotLabels = { Finger = "Ring", Finger2 = "Ring", Trinket2 = "Trinket", MainHand = "Main Hand", OffHand = "Off Hand" }

function Planner.GearSlotLabel(rowKey, classFile)
	if rowKey == "Ranged" then return Planner.bowClasses[classFile] and "Ranged" or "Wand" end
	return slotLabels[rowKey] or rowKey
end

-- A piece's name in its quality color. One that does not fit keeps its suffix, the part that tells the stats: "Durable Gl... of
-- Agility", in a narrow list "Vital S... Agility".
local measures = {}
local function createName(parent, size, isNarrow)
	local name = CreateFrame("Frame", nil, parent)
	name:SetHeight(20)
	name.base = Style.Text(name, size)
	name.base.mayShorten = true
	name.base:SetPoint("LEFT")
	name.suffix = Style.Text(name, size)
	name.suffix:SetPoint("LEFT", name.base, "RIGHT")
	-- One hidden text per size, so every row shares its kept widths.
	if not measures[size] then
		measures[size] = Style.Text(name, size)
		measures[size]:Hide()
	end
	local measure = measures[size]
	-- room: the width it may take. Returns the width it takes.
	function name:Fill(offer, room)
		local base, suffix, quality = Planner.GearOfferName(offer)
		local suffixWidth = suffix ~= "" and Style.StringWidth(measure, suffix) or 0
		local baseWidth = Style.StringWidth(measure, base)
		if isNarrow and suffix ~= "" and baseWidth + suffixWidth > room then
			suffix = suffix:gsub("^ of the ", " "):gsub("^ of ", " ")
			suffixWidth = Style.StringWidth(measure, suffix)
		end
		local fits = baseWidth + suffixWidth <= room
		if not fits then baseWidth = math.max(1, room - suffixWidth) end
		self.base:SetText(base)
		-- A width only when it is cut: the game cuts a text of exactly its own width too.
		self.base:SetWidth(fits and 0 or baseWidth)
		self.suffix:SetText(suffix)
		Style.SetQualityColor(self.base, quality)
		Style.SetQualityColor(self.suffix, quality)
		self:SetWidth(baseWidth + suffixWidth)
		return baseWidth + suffixWidth
	end
	return name
end

-- A click on Buy or Craft: Buy asks AH for the piece, Craft buys the next thing the craft still needs.
local function onBuyClick(button)
	local state = button.craftState
	if state then
		if state.mode == "ah" then
			Planner.StartPurchase(state.purchase)
		elseif state.mode == "vendor" then
			Planner.BuyFromMerchant(state.offers)
			-- Off until the bags show it, so a second click never buys it twice.
			button.craftState = nil
			button:SetEnabled(false)
		end
		Planner.RequestRefresh("buy")
	elseif button.offer.kind == "buy" then
		Planner.StartPurchase(button.request)
	end
end

-- New prices sort the lists again. While the mouse is on a Buy that can still be clicked they wait, so a click never lands on
-- another piece: the views skip that redraw, and the mouse leaving asks for it.
local hoveredBuy, isDrawSkipped = nil, false
function Planner.SkipsGearRedraw()
	if not (hoveredBuy and hoveredBuy:IsVisible() and hoveredBuy:IsEnabled()) or Planner.BuyBlocker()
		or hoveredBuy.waitingFor and Planner.IsBoughtSince(hoveredBuy.waitingFor) then return false end
	isDrawSkipped = true
	return true
end

function Planner.CreateGearBuyButton(parent, height)
	local button = Style.Button(parent, "Buy", "outline", onBuyClick, nil, height)
	button:SetWidth(Planner.gearBuyWidth)
	Style.SetTooltip(button, function(self) return self.tooltipTitle, self.tooltipText end)
	button:HookScript("OnEnter", function(self) hoveredBuy = self end)
	button:HookScript("OnLeave", function(self)
		if hoveredBuy == self then hoveredBuy = nil end
		if isDrawSkipped then
			isDrawSkipped = false
			Planner.RequestRefresh("listings")
		end
	end)
	function button:Fill(offer, upgrades)
		self.offer, self.craftState, self.request, self.tooltipTitle, self.tooltipText = offer, nil, nil, nil, nil
		local blocker
		if offer.kind == "craft" then
			self.craftState = Planner.GearCraftBuyState(offer, upgrades)
			self.waitingFor = self.craftState and self.craftState.purchase
			blocker = not self.craftState and "You have all it takes" or not self.craftState.isEnabled and (self.craftState.blocker or self.craftState.title) or nil
			self.tooltipTitle = self.craftState and self.craftState.label or "Craft"
			self.tooltipText = blocker
			self:SetLabel("Craft")
			self:SetEnabled(self.craftState ~= nil and self.craftState.isEnabled)
		else
			self.request = Planner.GearOfferPurchase(offer, Planner.GearOfferFullName(offer))
			self.waitingFor = self.request
			blocker = Planner.BuyBlocker()
			self.tooltipTitle, self.tooltipText = blocker and "Buy" or nil, blocker
			self:SetLabel("Buy")
			self:SetEnabled(blocker == nil)
		end
		self:SetWidth(Planner.gearBuyWidth)
	end
	return button
end

-- The parts of a row that shows a piece, their places from the row's right edge in columns: right, cost and gain, costBar, priceWidth,
-- gainBar (none: no upgrade) and gainWidth, hasBuy, name (from the left) and isNarrow. row:FillOffer(offer, upgrades, nameRoom, fullGain)
-- and row:HideOffer(). offer.isPicked: a gold row.
function Planner.AddGearOfferParts(row, columns, iconSize, nameSize)
	row.columns = columns
	-- A piece you got: a green fill and edge. One you picked: gold.
	local function tint(colorName, alpha)
		local frame = CreateFrame("Frame", nil, row)
		frame:SetAllPoints(row)
		frame:SetFrameLevel(row:GetFrameLevel())
		Style.Fill(frame, "BACKGROUND", colorName, alpha):SetAllPoints(frame)
		Style.Border(frame, colorName, 0.55)
		frame:Hide()
		return frame
	end
	row.got, row.picked = tint("green", 0.13), tint("gold", 0.2)
	row.line = Style.Hairline(row, 0.065)
	row.line:SetPoint("TOPLEFT")
	row.line:SetPoint("TOPRIGHT")
	row.icon = Style.Icon(row, iconSize)
	row.icon:SetPoint("LEFT", columns.name - iconSize - 10, 0)
	row.name = createName(row, nameSize, columns.isNarrow)
	row.name:SetPoint("LEFT", columns.name, 0)
	row.hammer = Style.Glyph(row, "hammer", 14, "textDim")
	local parts = { row.icon, row.name }
	if columns.gainBar then
		row.gainBar = Style.Bar(row, 8, "upgradeSmall")
		row.gainBar:SetWidth(columns.gainBar)
		row.gainBar:SetPoint("RIGHT", -(columns.gain + columns.gainWidth + 8), 0)
		row.gain = Style.Text(row, Style.size.body, "upgradeSmall", true)
		row.gain:SetPoint("RIGHT", -columns.gain, 0)
		parts[3], parts[4] = row.gainBar, row.gain
	end
	row.cost = Style.CostBar(row, columns.costBar, columns.priceWidth)
	row.cost:SetPoint("RIGHT", -columns.cost, 0)
	if columns.hasBuy then
		row.buy = Planner.CreateGearBuyButton(row, 26)
		row.buy:SetPoint("RIGHT", -columns.right, 0)
	end
	row.tail = Style.Text(row, nameSize, "textDim")
	row.tail:SetPoint("RIGHT", -columns.right, 0)
	row:HookScript("OnEnter", function(self) if self.offer then Planner.ShowGearOfferTooltip(self, self.offer, self.tooltipAnchor) end end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)

	function row:HideOffer()
		self.offer = nil
		for _, part in ipairs(parts) do part:Hide() end
		for _, part in ipairs({ self.hammer, self.cost, self.tail, self.got, self.picked }) do part:Hide() end
		if self.buy then self.buy:Hide() end
	end
	-- nameRoom: the width for the name and what stands after it. fullGain: the upgrade whose bar is full.
	function row:FillOffer(offer, upgrades, nameRoom, fullGain)
		self.offer = offer
		for _, part in ipairs(parts) do part:Show() end
		self.icon:SetIcon(C_Item.GetItemIconByID(offer.itemID), (select(3, Planner.GearOfferName(offer))))
		local isCraft = offer.kind == "craft" and not offer.place
		local nameWidth = self.name:Fill(offer, nameRoom - (isCraft and 22 or 0))
		self.hammer:SetShown(isCraft)
		self.hammer:SetPoint("LEFT", columns.name + nameWidth + 8, 0)
		if self.gain then
			local gainColor = Planner.GearGainColor(offer.gain)
			-- A longer bar is always better: a worse piece has none.
			self.gainBar:SetShown(offer.gain >= 0)
			self.gainBar:SetFillColor(gainColor)
			self.gainBar:SetProgress(math.max(0.04, fullGain > 0 and offer.gain / fullGain or 0))
			self.gain:SetText(Planner.GearGainText(offer.gain))
			Style.SetTextColor(self.gain, gainColor)
		end
		self.got:SetShown(offer.place ~= nil)
		self.picked:SetShown(offer.isPicked == true and offer.place == nil)
		local isForSale = not offer.place and (offer.kind == "buy" or offer.kind == "craft")
		self.cost:SetShown(isForSale)
		if self.buy then self.buy:SetShown(isForSale) end
		self.tail:SetShown(not isForSale)
		if isForSale then
			self.cost:Set(offer.price, GetMoney(), offer.price and Style.GoldText(offer.price) or Style.Colorize("amber", "No price yet"))
			if self.buy then self.buy:Fill(offer, upgrades) end
		else
			self.tail:SetText(offer.place and Planner.GearPlaceText(offer.place) or Planner.GearSourceLabel(offer) or Style.Colorize("amber", "None at AH"))
			Style.SetTextColor(self.tail, offer.place and "green" or "textDim")
		end
	end
end

-- The biggest upgrade of lists of pieces.
function Planner.BiggestGearGain(...)
	local biggest = 0
	for _, offers in ipairs({ ... }) do
		for _, offer in ipairs(offers) do biggest = math.max(biggest, offer.gain) end
	end
	return biggest
end

-- The sorts of a list of pieces: a click on a head sorts by it, another click turns it around. A sort: { key, isUp }.
local sorts = {
	level = { value = function(offer) return offer.start end },
	gain = { value = function(offer) return math.floor(offer.gain * 100 + 0.5) end },
	cost = { value = function(offer) return offer.price end },
}
function Planner.SortGearOffers(offers, sort)
	local valueOf, isUp = sorts[sort.key].value, sort.isUp
	for _, offer in ipairs(offers) do offer.sortValue = valueOf(offer) end
	table.sort(offers, function(left, right)
		local leftValue, rightValue = left.sortValue, right.sortValue
		if leftValue ~= rightValue then
			-- What has no price goes last, whichever way the sort goes.
			if not leftValue or not rightValue then return leftValue ~= nil end
			if isUp then return leftValue < rightValue end
			return leftValue > rightValue
		end
		local leftGain, rightGain = sorts.gain.value(left), sorts.gain.value(right)
		if leftGain ~= rightGain then return leftGain > rightGain end
		if left.price ~= right.price then return (left.price or math.huge) < (right.price or math.huge) end
		return tostring(left.key) < tostring(right.key)
	end)
end

-- The heads over such a list: columns = { { sort key, text, x, whether its first click sorts up } }, onSort(sort) at a click. Show(sort) draws the arrows.
function Planner.CreateGearSortHeads(parent, y, height, columns, onSort)
	local heads, shown = {}, nil
	for index, column in ipairs(columns) do
		local head = CreateFrame("Button", nil, parent)
		head.sortKey = column[1]
		head:SetHeight(height)
		head.label = Style.Text(head, Style.size.caption, "textDim")
		head.label:SetPoint("LEFT")
		head.label:SetText(column[2])
		head.arrow = Style.Glyph(head, "chevron", 12, "title")
		head.arrow:SetPoint("LEFT", head.label, "RIGHT", 5, 0)
		-- Not sorted by it: a small arrow both ways.
		head.upArrow, head.downArrow = Style.Glyph(head, "chevron", 9, "faint"), Style.Glyph(head, "chevron", 9, "faint")
		head.upArrow:SetRotation(math.pi)
		head.upArrow:SetPoint("LEFT", head.label, "RIGHT", 6, 3)
		head.downArrow:SetPoint("LEFT", head.label, "RIGHT", 6, -3)
		head:SetWidth(math.ceil(head.label:GetStringWidth()) + 17)
		head:SetPoint("TOPLEFT", column[3], y)
		head:SetScript("OnEnter", function(self) Style.SetTextColor(self.label, "title") end)
		head:SetScript("OnLeave", function(self) Style.SetTextColor(self.label, shown.key == self.sortKey and "title" or "textDim") end)
		head:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			if shown.key == self.sortKey then onSort({ key = self.sortKey, isUp = not shown.isUp }) else onSort({ key = self.sortKey, isUp = column[4] }) end
		end)
		heads[index] = head
	end
	function heads.Show(sort)
		shown = sort
		for _, head in ipairs(heads) do
			local isSorted = head.sortKey == sort.key
			Style.SetTextColor(head.label, isSorted and "title" or "textDim")
			head.arrow:SetShown(isSorted)
			head.upArrow:SetShown(not isSorted)
			head.downArrow:SetShown(not isSorted)
			head.arrow:SetRotation(sort.isUp and math.pi or 0)
		end
	end
	return heads
end
