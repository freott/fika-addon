-- The shopping list both the Professions and the Gear tab show: rows in groups (AH, Vendor, Favor, Craft, In your bags), and the footer with the one action button. Rows come from Planner.PriceShoppingRows (Path.lua).

local _, Planner = ...
local Style = Planner.Style

local function textWidth(measure, text)
	return math.ceil(Style.StringWidth(measure, text))
end

function Planner.PinPlace(place)
	if Planner.ShowPlaceOnMap(place) then
		Planner.Print("map pin set on " .. place.name .. ", " .. place.zone .. ".")
	else
		Planner.Print(string.format("no map pin here. %s is in %s at %s, %s.", place.name, place.zone, place.x, place.y))
	end
end

-- The second button's label. A craft of another item than the step's shows its icon: "Craft 24" alone does not say what.
function Planner.SetSecondLabel(button, state, label, priceText)
	button:SetLabel(label, priceText)
	local isOtherItem = state.mode == "craft" and state.craftItemID ~= nil
	if isOtherItem then
		if not button.itemIcon then
			button.itemIcon = Style.Icon(button, 20)
			button.itemIcon:SetPoint("RIGHT", button.label, "LEFT", -8, 0)
		end
		button.itemIcon:SetIcon(C_Item.GetItemIconByID(state.craftItemID) or 134400)
		button.label:SetPoint("CENTER", 14, 0)
		-- The icon and its gap, less 6 px of padding on each side: beside it "Train Journeyman" needs the room.
		button:SetWidth(button:GetWidth() + 28 - 12)
	end
	if button.itemIcon then button.itemIcon:SetShown(isOtherItem) end
end

-- The footer's place line over its buttons: "Train at [pin Arnok] Orgrimmar", from a bar state's title ("Arnok,
-- Orgrimmar"), place and placeVerb. The town is dropped when the line is too narrow; the pin's tooltip has it.
-- Several trainers (lineState.places): "Train at [pin Undercity] [pin Felwood]", the NPC in each pin's tooltip.
local placeLineY, placeLineStep = -24, 32
local function showPlaceTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText(self.fullTitle, 1, 1, 1)
	Style.ShowTooltip()
end
function Planner.CreatePlaceLine(footer)
	footer.linkVerb = Style.Text(footer, Style.size.caption, "textDim")
	footer.linkVerb:SetPoint("LEFT", footer, "TOPLEFT", 0, placeLineY)
	footer.link = Style.PinButton(footer, function(self) Planner.PinPlace(self.place) end)
	footer.link:HookScript("OnEnter", showPlaceTooltip)
	footer.moreLinks = {}
end
-- Hides the extra pins from the first one not shown; each shown one stays up through the redraw.
function Planner.HideMorePlaceLinks(footer, shownCount)
	for index = (shownCount or 0) + 1, #footer.moreLinks do footer.moreLinks[index]:Hide() end
end
-- What stands before the place: what to do there ("Buy at"), or a vendor's price beside a Buy at AH ("0.02g at").
local function placeVerb(lineState)
	return lineState.placeVerb or lineState.vendorTotal and (Style.GoldText(lineState.vendorTotal) .. " at") or nil
end
-- The line as text, for a place without a map spot.
function Planner.PlaceLineText(lineState)
	local verb = placeVerb(lineState)
	return (verb and (verb .. " ") or "") .. lineState.title
end
-- Returns the height the wrapped pins add under the first line.
function Planner.FillPlaceLine(footer, lineState, width)
	local verb = placeVerb(lineState)
	local name, where = lineState.title:match("^([^,]+), (.+)$")
	footer.link.place, footer.link.fullTitle = lineState.place, lineState.title
	footer.link:SetLabel(name or lineState.title)
	footer.linkVerb:SetShown(verb ~= nil)
	footer.linkVerb:SetText(verb or "")
	local verbWidth = verb and (math.ceil(footer.linkVerb:GetStringWidth()) + 8) or 0
	footer.link:ClearAllPoints()
	footer.link:SetPoint("LEFT", footer, "TOPLEFT", verbWidth, placeLineY)
	Planner.HideMorePlaceLinks(footer, lineState.places and #lineState.places - 1)
	if lineState.places then
		footer.right:Hide()
		local x, y = verbWidth, placeLineY
		for index, place in ipairs(lineState.places) do
			local link = footer.link
			if index > 1 then
				if not footer.moreLinks[index - 1] then
					footer.moreLinks[index - 1] = Style.PinButton(footer, function(self) Planner.PinPlace(self.place) end)
					footer.moreLinks[index - 1]:HookScript("OnEnter", showPlaceTooltip)
				end
				link = footer.moreLinks[index - 1]
				link:Show()
			end
			link.place, link.fullTitle = place, place.name .. ", " .. place.where
			link:SetLabel(Planner.TrainerTown(place))
			if x > verbWidth and x + link:GetWidth() > width then x, y = 0, y - placeLineStep end
			link:ClearAllPoints()
			link:SetPoint("LEFT", footer, "TOPLEFT", x, y)
			x = x + link:GetWidth() + 8
		end
		return placeLineY - y
	end
	local town = where and where:match("^([^,]+)")
	footer.right:SetText(town or "")
	local townWidth = town and (12 + math.ceil(footer.right:GetStringWidth())) or 0
	footer.right:SetShown(town ~= nil and verbWidth + footer.link:GetWidth() + townWidth <= width)
	return 0
end

-- "Pawani, The Crossroads, The Barrens 49.6 29.7" as a place a pin can go to; nil without a map spot.
function Planner.PlaceFromWhere(where)
	local name, zone, x, y = (where or ""):match("^([^,]+), .-([^,]+) ([%d%.]+),? ([%d%.]+)$")
	if not name then return nil end
	-- "Gadgetzan, Tanaris 50.9 27.0": the zone after the last comma, without its space.
	zone = zone:match("^%s*(.-)$")
	return { name = name, zone = zone, x = tonumber(x), y = tonumber(y) }
end

----------------------------------------------------------------------------------------------------
-- The shopping list
----------------------------------------------------------------------------------------------------
-- One grid for every group: icon, name over have/need, Lowest, Total, and Buy at AH. Rows are 52 px; a name that
-- wraps makes its row taller.
local rowIconSize, rowMinHeight, columnGap, buyWidth, moreWidth, buyHeight = 32, 52, 10, 96, 26, 28
local lowestMinWidth, totalMinWidth = 64, 70
-- At AH, compact AH rows (placeShoppingTile): 44 px, the name at caption size, a Buy as wide as "Buy 1440".
local compactHeight, compactBuyWidth, compactTotalMinWidth, compactGapMinWidth = 44, 116, 56, 44
-- A dip's glow: 2 s, and only when drawn within 10 s of the dip. itemID to the dip it showed.
local flashSeconds, flashWindowSeconds, flashShownAt = 2, 10, {}
-- A row bought at AH moves to the Bought line once the mouse has been off the list this long.
local releaseSeconds = 1
-- The Last 12 min chart in an AH row's hover.
local tooltipChartHeight = 44
-- A green gap: 5% or more under AH usual (the AH watch's dip), as shown.
local gapDealPercent = 5
local groupTitles = { ah = "AH", vendor = "Vendor", favor = "Favor", craft = "Craft", bags = "In your bags" }
local groupHeads = { ah = { "Each", "Total" }, vendor = { "Each", "Total" } }

-- The open Buy of a shopping row: one at a time, shared by the window and the mini planner. amount: the stepper's
-- count, nil for what is missing.
local openBuy = { itemID = nil, amount = nil }

function Planner.OpenBuyItemID()
	return openBuy.itemID
end

-- AH close (Auction.lua): the open row and its amount belong to one visit.
function Planner.CloseBuyListings()
	openBuy.itemID, openBuy.amount = nil, nil
end

-- Opens or closes a row's listings. Each open searches the item, through the queue the checks use; while it is open the
-- AH watch searches it again every pass (Selling.lua). A click redraws at once.
function Planner.ToggleBuyListings(itemID)
	if InCombatLockdown() then return end
	if openBuy.itemID == itemID then itemID = nil end
	openBuy.itemID, openBuy.amount = itemID, nil
	if itemID and Planner.isAuctionHouseOpen then Planner.SearchLowestListings({ itemID }, true) end
	Planner.RefreshWindow()
end

-- What Buy buys: what is missing, a pattern or a gear listing once. bagsVersion: a kept row (Cheap at AH) has its own. The footer's AH Buy (Planner.ActionBarState) buys the same.
-- A vendor row bought at AH: its total is the vendor's, and the Buy dialog says how much less that is.
function Planner.RowPurchase(shoppingRow)
	local isVendorRow = shoppingRow.section == "vendor"
	return { itemID = shoppingRow.itemID, itemKey = shoppingRow.itemKey, name = Planner.ItemName(shoppingRow),
		count = shoppingRow.isPattern and 1 or shoppingRow.buy, shownTotal = isVendorRow and shoppingRow.auctionTotal or shoppingRow.total,
		vendorTotal = isVendorRow and shoppingRow.total or nil,
		bagsVersion = shoppingRow.bagsVersion or Planner.bagsVersion }
end

-- The Buy target holds still while a Buy button is hovered or a Buy runs, so the AH watch's new prices never move it
-- under the mouse: they show once the mouse leaves or the Buy ends. A bought item is never held.
local hoveredBuy
local function holdWhileHovered(button)
	button:HookScript("OnEnter", function(self) hoveredBuy = self end)
	button:HookScript("OnLeave", function(self) if hoveredBuy == self then hoveredBuy = nil end end)
end
Planner.HoldWhileHovered = holdWhileHovered

local function isBuyHeld(request)
	if Planner.IsBoughtSince(request) then return false end
	local purchase = Planner.Purchase()
	return hoveredBuy ~= nil and hoveredBuy:IsVisible() or purchase ~= nil and purchase.state ~= "failed"
end

-- The footer's AH target: the last one while held, with today's enabled state. holder keeps the shown one.
function Planner.HoldBuyTarget(holder, state)
	local held = holder.heldBuyState
	if held and state and held.mode == "ah" and state.mode == "ah" and isBuyHeld(held.purchase) then
		local copy = {}
		for key, value in pairs(held) do copy[key] = value end
		copy.isEnabled, copy.blocker, copy.isHeld = state.isEnabled, state.blocker, true
		return copy
	end
	holder.heldBuyState = state
	return state
end

-- A row's Buy at AH: "Buy" buys what is missing, the arrow on its right opens the listings. A gear listing with a
-- suffix has no arrow: the item's search lists the other suffixes too. Cheap at AH: isCountShown labels it "Buy 8",
-- the count it buys, and isGold makes it gold (a row still short of its carry count). hasCountColumn: "Buy" on the left
-- and the count on the right, so the counts of a list line up.
function Planner.CreateRowBuy(parent, width, hasCountColumn)
	local rowBuy = Style.Button(parent, "Buy", "quiet", function(self) Planner.StartPurchase(self.request) end, nil, buyHeight)
	if hasCountColumn then rowBuy.detail:SetJustifyH("RIGHT") end
	rowBuy.more = CreateFrame("Button", nil, rowBuy)
	rowBuy.more:SetPoint("TOPRIGHT")
	rowBuy.more:SetPoint("BOTTOMRIGHT")
	rowBuy.more:SetWidth(moreWidth)
	-- Square on the divider side, so the chevron's hover reads as half of one button.
	Style.AddHighlight(rowBuy.more, 0.08, true)
	rowBuy.more.glyph = Style.Glyph(rowBuy.more, "chevron", 12, "textDim")
	rowBuy.more.glyph:SetPoint("CENTER")
	rowBuy.more:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Planner.ToggleBuyListings(self.itemID)
	end)
	rowBuy.separator = Style.Fill(rowBuy, "OVERLAY", "white", 0.14)
	rowBuy.separator:SetSize(1, 14)
	rowBuy.separator:SetPoint("RIGHT", -moreWidth, 0)
	Style.SetTooltip(rowBuy, function(self) return self.blocker and "Buy " .. self.request.count or nil, self.blocker end)
	holdWhileHovered(rowBuy)
	holdWhileHovered(rowBuy.more)
	function rowBuy:Fill(shoppingRow, shownWidth, isCountShown, isGold)
		local hasMore = shoppingRow.itemKey == nil
		local blocker = Planner.BuyBlocker()
		local isHeld = self.request and self.request.itemID == shoppingRow.itemID and isBuyHeld(self.request)
		if not isHeld then self.request = Planner.RowPurchase(shoppingRow) end
		self.blocker = blocker
		if self.kind ~= (isGold and "buy" or "quiet") then self:SetKind(isGold and "buy" or "quiet") end
		if hasCountColumn then
			self:SetLabel("Buy", tostring(self.request.count))
			self.label:ClearAllPoints()
			self.label:SetPoint("LEFT", 8, 0)
			self.detail:ClearAllPoints()
			self.detail:SetPoint("RIGHT", -moreWidth - 7, 0)
		else
			self:SetLabel(isCountShown and ("Buy " .. self.request.count) or "Buy")
			self.label:SetPoint("CENTER", hasMore and -moreWidth / 2 or 0, 0)
		end
		self:SetWidth(shownWidth or width)
		self:SetEnabled(blocker == nil)
		self.more:SetShown(hasMore)
		self.more:SetEnabled(blocker == nil)
		self.more.itemID = shoppingRow.itemID
		Style.SetGlyph(self.more.glyph, "chevron", blocker and "faint" or isGold and "ink" or "textDim")
		local separatorColor = Style.color[isGold and "ink" or "white"]
		self.separator:SetColorTexture(separatorColor[1], separatorColor[2], separatorColor[3], isGold and 0.3 or 0.14)
		self.separator:SetShown(hasMore)
		self:Show()
	end
	return rowBuy
end

-- The listings an amount takes, cheapest first: { listing, taken, amountEnd (the amount up to its end) } each, and
-- their cost.
local function takenListings(listings, amount)
	local taken, left, cost, amountEnd = {}, amount, 0, 0
	for _, listing in ipairs(listings) do
		if left <= 0 then break end
		local count = math.min(left, listing.count)
		amountEnd = amountEnd + listing.count
		taken[#taken + 1] = { listing = listing, taken = count, amountEnd = amountEnd }
		cost, left = cost + count * listing.price, left - count
	end
	return taken, cost
end

-- The open Buy under a row: a sub-head (Listed, Each), the listings the amount takes (green under AH usual; a click
-- sets the amount up to its end), then the amount line: the stepper, the average each, the cost and its own Buy.
-- layout: { width, eachRight, eachWidth, totalRight, buyWidth } from the left edge. isNarrow (the mini planner): Listed
-- and the stepper start at the left edge, the cost stands left of Buy, and no average.
local listingLineHeight, amountLineHeight = 26, 44
function Planner.CreateBuyListings(parent)
	local panel = CreateFrame("Frame", nil, parent)
	panel.listedHead = Style.Text(panel, Style.size.caption, "faint")
	panel.listedHead:SetText("Listed")
	panel.eachHead = Style.Text(panel, Style.size.caption, "faint")
	panel.eachHead:SetText("Each")
	panel.status = Style.Text(panel, Style.size.caption, "textDim")
	panel.lines = {}
	panel.sumLine = Style.Hairline(panel, 0.14)
	local function setAmount(value)
		openBuy.amount = math.max(1, math.min(panel.listedCount, value))
		Planner.RefreshWindow()
	end
	panel.stepper = Style.Stepper(panel, buyHeight, 56, function(direction) setAmount(panel.amount + direction) end, setAmount)
	-- Up to 99999: an amount can take thousands of cloth.
	panel.stepper.value:SetMaxLetters(5)
	panel.average = Style.Text(panel, Style.size.body, "text", true)
	panel.average:SetJustifyH("RIGHT")
	panel.cost = Style.Text(panel, Style.size.body, "text", true)
	panel.cost:SetJustifyH("RIGHT")
	panel.buy = Style.Button(panel, "", "secondary", function(self)
		openBuy.amount = nil
		Planner.StartPurchase(self.request)
	end, nil, buyHeight)
	Style.SetTooltip(panel.buy, function(self) return self.blocker and Style.ButtonText(self) or nil, self.blocker end)
	holdWhileHovered(panel.buy)

	local function lineAt(index)
		local line = panel.lines[index]
		if line then return line end
		line = CreateFrame("Button", nil, panel)
		line:SetHeight(listingLineHeight)
		Style.AddHighlight(line, 0.05)
		line.listed = Style.Text(line, Style.size.caption, "textDim")
		line.listed:SetJustifyH("RIGHT")
		line.each = Style.Text(line, Style.size.caption, "textDim")
		line.each:SetJustifyH("RIGHT")
		line.total = Style.Text(line, Style.size.caption, "textDim")
		line.total:SetJustifyH("RIGHT")
		line:SetScript("OnClick", function(self) setAmount(self.amountEnd) end)
		panel.lines[index] = line
		return line
	end

	-- Returns its height.
	function panel:Fill(shoppingRow, layout)
		local entry = Planner.BuyListings(shoppingRow.itemID)
		local listings = entry and entry.listings or {}
		local listedCount = 0
		for _, listing in ipairs(listings) do listedCount = listedCount + listing.count end
		-- A pattern or another item buys its cheapest listing, one at a time.
		local isCommodity = Planner.IsCommodityItem(shoppingRow.itemID)
		if not isCommodity then listedCount = math.min(1, listedCount) end
		self.listedCount = listedCount
		local amount = math.max(1, math.min(listedCount, openBuy.amount or (shoppingRow.isPattern and 1 or math.max(1, shoppingRow.buy))))
		self.amount = amount
		local hasListings = listedCount > 0
		self.status:SetShown(not hasListings)
		self.listedHead:SetShown(hasListings)
		self.eachHead:SetShown(hasListings)
		self.sumLine:SetShown(hasListings)
		self.stepper:SetShown(hasListings)
		self.average:SetShown(hasListings)
		self.cost:SetShown(hasListings)
		self.buy:SetShown(hasListings)
		local width, totalRight, eachRight = layout.width, layout.totalRight, layout.eachRight
		if not hasListings then
			for _, line in ipairs(self.lines) do line:Hide() end
			local answered = Planner.ListingSearchProgress({ shoppingRow.itemID })
			self.totalCost = nil
			self.status:SetText((entry or answered > 0) and "None listed now" or "Searching AH")
			self.status:ClearAllPoints()
			self.status:SetPoint("TOPRIGHT", self, "TOPLEFT", totalRight, -4)
			self:SetSize(width, 30)
			return 30
		end
		local isNarrow = layout.isNarrow
		local listedRight = not isNarrow and eachRight - layout.eachWidth - columnGap
		self.listedHead:ClearAllPoints()
		if isNarrow then self.listedHead:SetPoint("TOPLEFT", 0, -2) else self.listedHead:SetPoint("TOPRIGHT", self, "TOPLEFT", listedRight, -2) end
		self.eachHead:ClearAllPoints()
		self.eachHead:SetPoint("TOPRIGHT", self, "TOPLEFT", eachRight, -2)
		local taken, cost = takenListings(listings, amount)
		self.totalCost = cost
		-- A Cheap at AH row greens what is under the price its % is against (a poison's craft cost).
		local usual = shoppingRow.deal and shoppingRow.deal.comparedPrice or Planner.WatchUsualPrice(shoppingRow.itemID)
		local y = 22
		for index, part in ipairs(taken) do
			local line = lineAt(index)
			local listing = part.listing
			local colorName = usual and listing.price < usual and "green" or "textDim"
			line.listed:SetText(part.taken == listing.count and listing.count or (part.taken .. " of " .. listing.count))
			line.each:SetText(Style.GoldText(listing.price))
			line.total:SetText(Style.GoldText(listing.price * part.taken))
			for _, text in ipairs({ line.listed, line.each, line.total }) do Style.SetTextColor(text, colorName) end
			line.amountEnd = isCommodity and part.amountEnd or 1
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", 0, -y)
			line:SetWidth(width)
			line.listed:ClearAllPoints()
			if isNarrow then line.listed:SetPoint("LEFT") else line.listed:SetPoint("RIGHT", line, "LEFT", listedRight, 0) end
			line.each:ClearAllPoints()
			line.each:SetPoint("RIGHT", line, "LEFT", eachRight, 0)
			line.total:ClearAllPoints()
			line.total:SetPoint("RIGHT", line, "LEFT", totalRight, 0)
			line:Show()
			y = y + listingLineHeight
		end
		for index = #taken + 1, #self.lines do self.lines[index]:Hide() end
		y = y + 4
		self.sumLine:ClearAllPoints()
		self.sumLine:SetPoint("TOPLEFT", 0, -y)
		self.sumLine:SetPoint("TOPRIGHT", 0, -y)
		local middle = y + amountLineHeight / 2
		self.stepper:Set(amount, isCommodity and amount > 1, isCommodity and amount < listedCount)
		self.stepper:ClearAllPoints()
		if isNarrow then self.stepper:SetPoint("LEFT", self, "TOPLEFT", 0, -middle) else self.stepper:SetPoint("RIGHT", self, "TOPLEFT", listedRight, -middle) end
		self.average:SetShown(not isNarrow)
		self.average:SetText(Style.GoldText(math.floor(cost / amount + 0.5)))
		self.average:ClearAllPoints()
		self.average:SetPoint("RIGHT", self, "TOPLEFT", eachRight, -middle)
		local blocker = Planner.BuyBlocker()
		local held = self.buy.request
		if not (held and held.itemID == shoppingRow.itemID and held.count == amount and isBuyHeld(held)) then
			self.buy.request = { itemID = shoppingRow.itemID, name = Planner.ItemName(shoppingRow), count = amount, shownTotal = cost,
				bagsVersion = shoppingRow.bagsVersion or Planner.bagsVersion }
		end
		self.buy.blocker = blocker
		self.buy:SetLabel("Buy " .. amount)
		local buyShownWidth = math.max(layout.buyWidth, self.buy:GetWidth())
		self.buy:SetWidth(buyShownWidth)
		self.cost:SetText(Style.GoldText(cost))
		self.cost:ClearAllPoints()
		self.cost:SetPoint("RIGHT", self, "TOPLEFT", isNarrow and (width - buyShownWidth - columnGap) or totalRight, -middle)
		self.buy:SetEnabled(blocker == nil)
		self.buy:ClearAllPoints()
		self.buy:SetPoint("RIGHT", self, "TOPLEFT", width, -middle)
		local height = y + amountLineHeight + 8
		self:SetSize(width, height)
		return height
	end
	return panel
end

local function createShoppingTile(parent, owner)
	local tile = CreateFrame("Button", nil, parent)
	tile.line = Style.Hairline(tile, 0.06)
	tile.line:SetPoint("BOTTOMLEFT")
	tile.line:SetPoint("BOTTOMRIGHT")
	tile.iconBox = CreateFrame("Frame", nil, tile)
	tile.iconBox:SetSize(rowIconSize, rowIconSize)
	tile.iconBox:SetPoint("TOPLEFT", 0, -(rowMinHeight - rowIconSize) / 2)
	-- The gold ring and glow of the row the footer button acts on.
	tile.glow = tile:CreateTexture(nil, "BACKGROUND", nil, 2)
	tile.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	tile.glow:SetBlendMode("ADD")
	tile.glow:SetSize(rowIconSize * 1.75, rowIconSize * 1.75)
	tile.glow:SetPoint("CENTER", tile.iconBox, "CENTER")
	-- The ring: a fill behind the icon, which sits inside it.
	tile.edge = Style.Fill(tile.iconBox, "BACKGROUND", "white", 0.18)
	tile.edge:SetAllPoints(tile.iconBox)
	tile.icon = tile.iconBox:CreateTexture(nil, "ARTWORK")
	tile.icon:SetPoint("TOPLEFT", 1, -1)
	tile.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	tile.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	tile.name = Style.Wrap(Style.Text(tile, Style.size.body, "text"))
	tile.name:SetPoint("TOPLEFT", rowIconSize + 12, -6)
	tile.count = Style.Text(tile, Style.size.body)
	tile.lowest = Style.Text(tile, Style.size.body)
	tile.lowest:SetJustifyH("RIGHT")
	tile.price = Style.Text(tile, Style.size.body)
	tile.price:SetJustifyH("RIGHT")
	-- A vendor item the AH also sells: "AH +0.16g" buys it there, for that much more on the whole line.
	tile.ahButton = Style.Button(tile, "AH", "secondary", function(self) Planner.StartPurchase(self.request) end, nil, buyHeight)
	-- The closest vendor that sells it: a gold pin badge on the icon's corner.
	tile.pin = CreateFrame("Button", nil, tile.iconBox)
	tile.pin:SetSize(20, 20)
	tile.pin:SetPoint("CENTER", tile.iconBox, "TOPRIGHT", -1, -1)
	tile.pin:SetFrameLevel(tile.iconBox:GetFrameLevel() + 5)
	Style.Pill(tile.pin, 20, "panel2", 1)
	local pinFill = CreateFrame("Frame", nil, tile.pin)
	pinFill:SetSize(16, 16)
	pinFill:SetPoint("CENTER")
	local pinPill = Style.Pill(pinFill, 16, "gold", 1)
	Style.Glyph(pinFill, "pin", 12, "ink"):SetPoint("CENTER")
	tile.pin:SetScript("OnClick", function(self) Planner.PinPlace(self.place) end)
	-- Brighter on hover, like every pin.
	tile.pin:SetScript("OnEnter", function(self)
		pinPill:SetColor("goldHover", 1)
		local place = self.place
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(place.name, 1, 1, 1)
		local dim, goldColor = Style.color.textDim, Style.color.gold
		GameTooltip:AddLine(place.zone .. " · closest that sells", dim[1], dim[2], dim[3])
		GameTooltip:AddLine(self.itemName, dim[1], dim[2], dim[3])
		GameTooltip:AddLine("Click: set the map pin", goldColor[1], goldColor[2], goldColor[3])
		Style.ShowTooltip()
	end)
	tile.pin:SetScript("OnLeave", function()
		pinPill:SetColor("gold", 1)
		GameTooltip:Hide()
	end)
	tile:SetScript("OnClick", function(self)
		if not self.shoppingRow.itemID then return end
		local _, itemLink = C_Item.GetItemInfo(self.shoppingRow.itemID)
		HandleModifiedItemClick(itemLink)
	end)
	Planner.SearchItemOnRightClick(tile, function(self) return self.shoppingRow.itemID end)
	tile:SetScript("OnEnter", function(self)
		owner.ShowTileTooltip(self)
		owner.ShowTileLinks(self, true)
	end)
	tile:SetScript("OnLeave", function(self)
		GameTooltip:Hide()
		owner.ShowTileLinks(self, false)
	end)
	tile.ahButton:HookScript("OnEnter", function(self)
		local request = self.request
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Buy " .. request.count .. " at AH", 1, 1, 1)
		local function eachAndTotal(total, sign)
			local each = Style.Colorize("textDim", sign .. Style.GoldText(total / request.count, "plain") .. " each")
			return each .. "   " .. sign .. Style.GoldText(total)
		end
		local lines = {
			{ "AH", eachAndTotal(request.shownTotal, "") },
			{ "Vendor", eachAndTotal(request.vendorTotal, "") },
			{ "Extra", eachAndTotal(request.shownTotal - request.vendorTotal, "+") },
		}
		if self.blocker then lines[#lines + 1] = { self.blocker, nil, "redHi" } end
		Style.AddTooltipBlock(lines)
		Style.ShowTooltip()
	end)
	tile.ahButton:HookScript("OnLeave", function() GameTooltip:Hide() end)
	return tile
end

-- While a linked tile is hovered (a made reagent and what it is made from): a white ring 2 px outside the status ring,
-- and a faint fill on the hovered tile. Made on a tile's first link.
local function showLinkMarks(tile, isRinged, isFilled)
	if not tile.linkRing then
		if not (isRinged or isFilled) then return end
		tile.hoverFill = Style.Fill(tile, "BACKGROUND", "white", 0.06)
		tile.hoverFill:SetAllPoints()
		tile.linkRing = CreateFrame("Frame", nil, tile)
		tile.linkRing:SetPoint("TOPLEFT", tile.iconBox, "TOPLEFT", -4, 4)
		tile.linkRing:SetPoint("BOTTOMRIGHT", tile.iconBox, "BOTTOMRIGHT", 4, -4)
		for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
			local edge = Style.Fill(tile.linkRing, "BORDER", "white", 0.85)
			local isAcross = side == "TOP" or side == "BOTTOM"
			edge:SetPoint(isAcross and (side .. "LEFT") or ("TOP" .. side))
			edge:SetPoint(isAcross and (side .. "RIGHT") or ("BOTTOM" .. side))
			if isAcross then edge:SetHeight(2) else edge:SetWidth(2) end
		end
	end
	tile.linkRing:SetShown(isRinged)
	tile.hoverFill:SetShown(isFilled)
end

-- The amber "+85%" badge of a spiked row, after its have/need. Made on the first spiked row.
local function createSpikeBadge(tile)
	local badge = CreateFrame("Frame", nil, tile)
	badge:SetHeight(18)
	badge:SetPoint("LEFT", tile.count, "RIGHT", 8, 0)
	Style.Pill(badge, 18, "amber", 1)
	badge.label = Style.Text(badge, Style.size.caption, "ink", true)
	badge.label:SetPoint("CENTER")
	return badge
end

-- The texts of a row's Lowest and Total columns.
local function columnTexts(shoppingRow)
	local isDone = shoppingRow.buy == 0
	local priceText, lowestText = "", ""
	if shoppingRow.priceText then
		priceText = shoppingRow.priceText
	elseif shoppingRow.section == "favor" then
		priceText = ""
	elseif shoppingRow.section ~= "bags" and not isDone then
		priceText = shoppingRow.total and Style.GoldText(shoppingRow.total) or Style.Colorize("amber", "No price")
		lowestText = shoppingRow.unitPrice and Style.GoldText(shoppingRow.unitPrice) or ""
	elseif shoppingRow.section ~= "bags" and shoppingRow.inMail > 0 then
		priceText = Style.Colorize("green", "In mail")
	end
	return lowestText, priceText
end

-- The Craft row's switch, made on the first row that has one. Its tooltip: your path's cost each way.
local function createMakeSwitch(tile)
	local switch = Style.Switch(tile, function(isOn) tile.makeSwitch.data.onToggle(isOn) end)
	switch:SetScript("OnEnter", function(self)
		local data = self.data
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(data.make.name, 1, 1, 1)
		if data.saving then
			-- A path that ends in profit shows it green.
			local function costText(cost) return cost >= 0 and Style.GoldText(cost) or Style.GoldText(-cost, "profit") end
			local makeCost = data.isOn and data.pathCost or data.pathCost - data.saving
			Style.AddTooltipBlock({
				{ "Cost to your goal", nil, "textDim" },
				{ "Making", costText(makeCost) },
				{ "Buying", costText(makeCost + data.saving) },
			})
		end
		Style.ShowTooltip()
	end)
	switch:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return switch
end

-- Fills a row's icon, name, have/need, the vendor's AH button and pin. The grid places the columns (placeShoppingTile).
local function fillShoppingTile(tile, shoppingRow, isHighlighted)
	tile.shoppingRow = shoppingRow
	showLinkMarks(tile, false, false)
	local itemName = shoppingRow.itemID and C_Item.GetItemInfo(shoppingRow.itemID)
	if shoppingRow.itemID and not itemName then Planner.RequestItemData(shoppingRow.itemID) end
	tile.icon:SetTexture(shoppingRow.icon or C_Item.GetItemIconByID(shoppingRow.itemID) or 134400)
	tile.name:SetText(shoppingRow.shownName or itemName or shoppingRow.name)
	-- A craft row counts what is made too: 3/146 bolts.
	local shownNeed = shoppingRow.need + (shoppingRow.section == "craft" and shoppingRow.toMake or 0)
	local fillState = Planner.FillState({ have = shoppingRow.have, need = shownNeed })
	-- The row the footer button buys: a gold ring and glow. Far above AH usual: an amber one and a "+85%" badge.
	local spikeUsual = shoppingRow.spikeUsual
	local ringColor = isHighlighted and "gold" or spikeUsual and "amber" or nil
	if ringColor then
		local rgb = Style.color[ringColor]
		tile.edge:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
		tile.glow:SetVertexColor(rgb[1], rgb[2], rgb[3], spikeUsual and not isHighlighted and 0.8 or 0.7)
	else
		tile.edge:SetColorTexture(1, 1, 1, 0.18)
	end
	if spikeUsual then
		tile.spikeBadge = tile.spikeBadge or createSpikeBadge(tile)
		tile.spikeBadge.label:SetText(Planner.SpikePercentText(shoppingRow.unitPrice, spikeUsual))
		tile.spikeBadge:SetWidth(tile.spikeBadge.label:GetStringWidth() + 12)
	end
	-- At AH an AH row shows its gap to AH usual instead (placeShoppingTile).
	local isCompactRow = Planner.isAuctionHouseOpen and shoppingRow.section == "ah"
	if tile.spikeBadge then tile.spikeBadge:SetShown(spikeUsual ~= nil and not isCompactRow) end
	tile.glow:SetShown(ringColor ~= nil)
	tile.count:SetText(shoppingRow.have .. "/" .. shownNeed)
	Style.SetTextColor(tile.count, fillState == "full" and "green" or "text")
	-- A craft row: what it is made from, a chip after have/need.
	local isCraft = shoppingRow.section == "craft"
	if isCraft then
		tile.madeFrom = tile.madeFrom or Style.Chip(tile, "neutral")
		local parts = {}
		for _, reagent in ipairs(shoppingRow.make.recipe.reagents) do
			parts[#parts + 1] = "|T" .. (C_Item.GetItemIconByID(reagent.itemID) or 134400) .. ":16:16|t " .. Planner.ItemName(reagent)
		end
		local madeFromText = table.concat(parts, "  ")
		tile.madeFrom:Set("neutral", shoppingRow.makeSwitch and not shoppingRow.makeSwitch.isOn and Style.Colorize("faint", madeFromText) or madeFromText)
	end
	if tile.madeFrom then tile.madeFrom:SetShown(isCraft) end
	-- The Craft row's switch (Professions): make it, or buy it. Off, the row stays here dimmed, its count is in the AH
	-- list, and the money says what making saves on your path, in both states.
	local makeSwitch = isCraft and shoppingRow.makeSwitch
	if makeSwitch then
		tile.makeSwitch = tile.makeSwitch or createMakeSwitch(tile)
		tile.makeSwitch:SetOn(makeSwitch.isOn)
		tile.makeSwitch.data = makeSwitch
	end
	if tile.makeSwitch then tile.makeSwitch:SetShown(makeSwitch and true or false) end
	-- Only a change of state recolors: this runs for every row on every redraw.
	local isMakeOff = makeSwitch and not makeSwitch.isOn or false
	if isMakeOff ~= (tile.isMakeOff or false) then
		Style.SetTextColor(tile.name, isMakeOff and "faint" or "text")
		tile.icon:SetDesaturated(isMakeOff)
		tile.icon:SetAlpha(isMakeOff and 0.5 or 1)
	end
	tile.isMakeOff = isMakeOff
	local isDone = shoppingRow.buy == 0
	tile.lowestText, tile.priceText = columnTexts(shoppingRow)
	if makeSwitch and makeSwitch.saving then tile.priceText = Style.GoldText(makeSwitch.saving, "profit") end
	local auctionPrice = shoppingRow.section == "vendor" and not isDone and shoppingRow.auctionPrice
	tile.ahButton:SetShown(auctionPrice and true or false)
	if auctionPrice then
		tile.ahButton:SetLabel("AH", "+" .. Style.GoldText(shoppingRow.auctionTotal - shoppingRow.total))
		tile.ahButton.request = Planner.RowPurchase(shoppingRow)
		local blocker = Planner.BuyBlocker()
		tile.ahButton:SetEnabled(blocker == nil)
		tile.ahButton.blocker = blocker
	end
	local vendor = not isDone and shoppingRow.place
	if shoppingRow.section == "vendor" and not isDone then
		vendor = shoppingRow.isPattern and Planner.PlaceFromWhere(shoppingRow.patternRecipe.where) or not shoppingRow.isPattern and Planner.ClosestVendor({ shoppingRow })
	end
	local place = vendor and vendor.x and vendor
	tile.pin:SetShown(place and true or false)
	tile.pin.place, tile.pin.itemName = place, itemName or shoppingRow.name
	-- Buy at AH: on every AH row still to buy, while the AH is open.
	tile.hasRowBuy = Planner.isAuctionHouseOpen and shoppingRow.section == "ah" and not isDone and shoppingRow.itemID ~= nil
	tile.isOpen = tile.hasRowBuy and shoppingRow.itemKey == nil and Planner.OpenBuyItemID() == shoppingRow.itemID
	-- At AH (compact rows): a pattern's name without "Pattern:", its scroll icon says it; and the gap to AH usual.
	local shownName = tile.name:GetText() or ""
	tile.compactName = shoppingRow.isPattern and shownName:gsub("^[^:]+: ", "") or shownName
	tile.gap = Planner.isAuctionHouseOpen and shoppingRow.section == "ah" and not isDone and Planner.ShoppingGap(shoppingRow) or nil
end

-- A row's total against AH usual for the same count (Planner.ItemUsualNow, as the item tooltip and Trends):
-- { percentText "-22%", goldText "-21.0g", isDeal (5% or more under), isAtLow (and at the AH watch's low) }, nil
-- without a total or AH usual, or under 1% off.
function Planner.ShoppingGap(shoppingRow)
	-- A gear listing with a suffix: AH usual is the item's over every suffix, so no gap.
	if shoppingRow.itemKey then return nil end
	local count = shoppingRow.isPattern and 1 or shoppingRow.buy
	local usual = shoppingRow.itemID and Planner.WatchUsualPrice(shoppingRow.itemID)
	if not (shoppingRow.total and usual and usual > 0 and count > 0) then return nil end
	local usualTotal = usual * count
	local difference = shoppingRow.total - usualTotal
	local percent = math.floor(math.abs(difference) / usualTotal * 100 + 0.5)
	if percent == 0 then return nil end
	local sign = difference < 0 and "-" or "+"
	local isDeal = difference < 0 and percent >= gapDealPercent
	local watch = Planner.AuctionWatchItem(shoppingRow.itemID)
	return { percentText = sign .. percent .. "%", goldText = sign .. Style.GoldText(math.abs(difference), "plain"), isDeal = isDeal,
		isAtLow = isDeal and watch ~= nil and watch.isAtLow }
end

-- At AH an AH row is compact (spec/professions.md, Shopping list): the name small with have/need under it, the total,
-- the gap to AH usual in % and gold, then Buy with its count. Made on the first compact row.
local function createCompactParts(tile)
	tile.smallName = Style.Text(tile, Style.size.caption, "textDim")
	tile.smallName.mayShorten = true
	tile.gapPill = CreateFrame("Frame", nil, tile)
	tile.gapPill:SetHeight(18)
	tile.gapPillShape = Style.Pill(tile.gapPill, 18, "green", 1)
	tile.gapPercent = Style.Text(tile.gapPill, Style.size.caption, "faint")
	tile.gapPercent:SetPoint("CENTER")
	tile.gapGold = Style.Text(tile, Style.size.caption, "faint")
	tile.gapGold:SetJustifyH("RIGHT")
end

-- A new dip under AH usual (AuctionWatch.lua): a green glow that fades in 2 s, an animation, no OnUpdate. Made on the
-- row's first dip.
local function createFlash(tile)
	tile.flash = Style.Fill(tile, "BACKGROUND", "green", 0.22)
	tile.flash:SetAllPoints()
	tile.flash:Hide()
	tile.flashFade = tile.flash:CreateAnimationGroup()
	local fade = tile.flashFade:CreateAnimation("Alpha")
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0)
	fade:SetDuration(flashSeconds)
	tile.flashFade:SetScript("OnFinished", function() tile.flash:Hide() end)
	tile.flashFade:SetScript("OnStop", function() tile.flash:Hide() end)
end

local function hideCompactParts(tile)
	if not tile.smallName then return end
	tile.smallName:Hide()
	tile.gapPill:Hide()
	tile.gapGold:Hide()
	if tile.flashItemID then
		tile.flashItemID = nil
		tile.flashFade:Stop()
		tile.flash:Hide()
	end
end

-- The row glows once per dip, only when drawn within 10 s of it (the list was not hidden), also after a redraw.
local function flashOnDip(tile, itemID)
	local watch = itemID and Planner.AuctionWatchItem(itemID)
	local dippedAt = watch and watch.dippedAt
	if tile.flashItemID and tile.flashItemID ~= itemID then
		tile.flashItemID = nil
		tile.flashFade:Stop()
		tile.flash:Hide()
	end
	if not dippedAt or flashShownAt[itemID] == dippedAt or GetTime() - dippedAt > flashWindowSeconds then return end
	if not tile.flash then createFlash(tile) end
	flashShownAt[itemID], tile.flashItemID = dippedAt, itemID
	tile.flashFade:Stop()
	tile.flash:Show()
	tile.flashFade:Play()
end

-- Places a filled row in the grid and returns its height. grid: { width, lowestRight, totalRight, buyWidth, lowestWidth,
-- and at AH compact = { nameRight, totalRight, gapRight } }.
local function placeShoppingTile(tile, grid, measures)
	local shoppingRow = tile.shoppingRow
	local isCompact = grid.compact ~= nil and shoppingRow.section == "ah"
	local topHeight, middle
	if isCompact then
		if not tile.smallName then createCompactParts(tile) end
		tile.name:Hide()
		tile.lowest:Hide()
		local nameLeft = rowIconSize + 12
		topHeight = compactHeight
		middle = topHeight / 2
		tile.smallName:SetText(tile.compactName)
		tile.smallName:SetWidth(math.max(40, grid.compact.nameRight - nameLeft))
		tile.smallName:ClearAllPoints()
		tile.smallName:SetPoint("BOTTOMLEFT", tile, "TOPLEFT", nameLeft, -middle + 1)
		tile.smallName:Show()
		tile.count:ClearAllPoints()
		tile.count:SetPoint("TOPLEFT", nameLeft, -middle - 1)
		tile.price:SetText(tile.priceText)
		Style.SetTextColor(tile.price, "text")
		tile.price:ClearAllPoints()
		-- Bought this visit, held in place until the mouse leaves the list: "In mail" where Buy was.
		tile.price:SetPoint("RIGHT", tile, "TOPLEFT", shoppingRow.buy > 0 and grid.compact.totalRight or grid.width, -middle)
		local gap = tile.gap
		tile.gapPill:SetShown(gap ~= nil)
		tile.gapGold:SetShown(gap ~= nil)
		if gap then
			tile.gapPercent:SetText(gap.percentText)
			Style.SetTextColor(tile.gapPercent, gap.isAtLow and "ink" or gap.isDeal and "green" or "faint")
			tile.gapPillShape:SetColor("green", gap.isAtLow and 1 or 0)
			tile.gapPill:SetWidth(math.ceil(tile.gapPercent:GetStringWidth()) + 12)
			tile.gapPill:ClearAllPoints()
			tile.gapPill:SetPoint("BOTTOMRIGHT", tile, "TOPLEFT", grid.compact.gapRight + 6, -middle + 1)
			tile.gapGold:SetText(gap.goldText)
			Style.SetTextColor(tile.gapGold, gap.isDeal and "green" or "faint")
			tile.gapGold:ClearAllPoints()
			tile.gapGold:SetPoint("TOPRIGHT", tile, "TOPLEFT", grid.compact.gapRight, -middle - 1)
		end
		flashOnDip(tile, shoppingRow.buy > 0 and shoppingRow.itemID or nil)
	else
		hideCompactParts(tile)
		tile.name:Show()
		tile.lowest:Show()
		local nameRight = grid.lowestRight - grid.lowestWidth - columnGap
		local nameWidth = math.max(40, nameRight - (rowIconSize + 12))
		local nameText = tile.name:GetText() or ""
		local lines = Style.LineCount(measures.body, nameText, nameWidth)
		tile.name:SetWidth(nameWidth)
		tile.name:SetHeight(lines * 20)
		tile.count:ClearAllPoints()
		tile.count:SetPoint("TOPLEFT", rowIconSize + 12, -(6 + lines * 20))
		if tile.madeFrom and tile.madeFrom:IsShown() then
			tile.madeFrom:ClearAllPoints()
			tile.madeFrom:SetPoint("LEFT", tile.count, "RIGHT", 8, 0)
		end
		topHeight = math.max(rowMinHeight, 6 + lines * 20 + 20 + 6)
		middle = topHeight / 2
		tile.lowest:SetText(tile.lowestText)
		tile.lowest:ClearAllPoints()
		tile.lowest:SetPoint("RIGHT", tile, "TOPLEFT", grid.lowestRight, -middle)
		tile.price:SetText(tile.priceText)
		Style.SetTextColor(tile.price, shoppingRow.section == "vendor" and "textDim" or "text")
		tile.price:ClearAllPoints()
		tile.price:SetPoint("RIGHT", tile, "TOPLEFT", grid.totalRight, -middle)
	end
	tile.count:Show()
	if tile.makeSwitch and tile.makeSwitch:IsShown() then
		tile.makeSwitch:ClearAllPoints()
		tile.makeSwitch:SetPoint("RIGHT", tile, "TOPLEFT", grid.width, -middle)
		-- Off: the count is the AH row's, so the chip takes its place.
		if tile.isMakeOff then
			tile.count:Hide()
			tile.madeFrom:ClearAllPoints()
			tile.madeFrom:SetPoint("LEFT", tile.count, "LEFT", 0, 0)
		end
	end
	tile.ahButton:ClearAllPoints()
	tile.ahButton:SetPoint("RIGHT", tile, "TOPLEFT", grid.width, -middle)
	-- Made on the first row that needs them: most rows never show the AH.
	if tile.hasRowBuy and not tile.isOpen then
		tile.rowBuy = tile.rowBuy or Planner.CreateRowBuy(tile, compactBuyWidth, true)
		tile.rowBuy:Fill(tile.shoppingRow)
		tile.rowBuy:ClearAllPoints()
		tile.rowBuy:SetPoint("RIGHT", tile, "TOPLEFT", grid.width, -middle)
	elseif tile.rowBuy then
		tile.rowBuy:Hide()
	end
	if tile.isOpen and not tile.close then
		tile.close = Style.GlyphButton(tile, "chevron", function(self) Planner.ToggleBuyListings(self.itemID) end)
		tile.close.glyph:SetRotation(math.pi)
		Style.Border(tile.close, "white", 0.16)
		tile.listings = Planner.CreateBuyListings(tile)
	end
	if tile.close then
		tile.close:SetShown(tile.isOpen)
		tile.listings:SetShown(tile.isOpen)
	end
	local height = topHeight
	if tile.isOpen then
		tile.close.itemID = tile.shoppingRow.itemID
		tile.close:ClearAllPoints()
		tile.close:SetPoint("RIGHT", tile, "TOPLEFT", grid.width, -middle)
		tile.listings:ClearAllPoints()
		tile.listings:SetPoint("TOPLEFT", 0, -topHeight)
		-- A compact row's listings use the full row's columns: Each, Total and a Buy wide enough for "Buy 1440".
		local layout = isCompact
			and { width = grid.width, eachRight = grid.width - buyWidth - totalMinWidth - 2 * columnGap, eachWidth = lowestMinWidth,
				totalRight = grid.width - buyWidth - columnGap, buyWidth = buyWidth }
			or { width = grid.width, eachRight = grid.lowestRight, eachWidth = grid.lowestWidth, totalRight = grid.totalRight, buyWidth = buyWidth }
		height = height + tile.listings:Fill(tile.shoppingRow, layout)
		tile.openHeight, tile.openItemID = height, shoppingRow.itemID
	elseif isCompact and grid.isHeld and shoppingRow.buy == 0 and tile.openItemID == shoppingRow.itemID then
		-- Bought from its open listings with the mouse on the list: its room stays until the list lets go.
		height = math.max(height, tile.openHeight)
	else
		tile.openItemID = nil
	end
	tile.iconBox:ClearAllPoints()
	tile.iconBox:SetPoint("TOPLEFT", 0, -(topHeight - rowIconSize) / 2)
	tile:SetSize(grid.width, height)
	return height
end

-- The action footer under a list: the line above (where to go, "Item 1 of 3"), the gold button and the quieter one
-- beside it. The shopping list and the Consumables tab. actions: ActionClick, SecondClick.
function Planner.CreateActionFooter(card, actions, measures)
	local footer = CreateFrame("Frame", nil, card)
	footer:SetPoint("BOTTOMLEFT", 16, 16)
	footer:SetPoint("BOTTOMRIGHT", -16, 16)
	footer:SetHeight(88)
	footer.isActionFooter = true
	local footerLine = Style.Hairline(footer)
	footerLine:SetPoint("TOPLEFT")
	footerLine:SetPoint("TOPRIGHT")
	-- The line sits 24 over the buttons' 64: the step card above it makes the footer taller.
	footer.left = Style.Text(footer, Style.size.caption, "textDim")
	footer.left:SetPoint("LEFT", footer, "BOTTOMLEFT", 0, 64)
	footer.right = Style.Text(footer, Style.size.caption, "textDim")
	footer.right:SetPoint("RIGHT", footer, "BOTTOMRIGHT", 0, 64)
	Planner.CreatePlaceLine(footer)
	-- Over a Skill up Craft: the mini planner's step card (icon, crafts left, skill bar, reagents with have / need).
	footer.stepCard = Planner.CreateStepCard(footer, true)
	footer.stepCard:SetPoint("TOPLEFT", 0, -14)
	footer.stepCard:Hide()
	-- While held, the click buys what the button shows (footer.heldState), not the state now.
	footer.button = Style.Button(footer, "", "primary", function() actions.ActionClick(footer.heldState) end, nil, 40)
	footer.button:SetPoint("BOTTOMRIGHT")
	-- Buying an item far above AH usual: the button turns amber with the game's alert icon.
	footer.spikeAlert = footer.button:CreateTexture(nil, "OVERLAY")
	footer.spikeAlert:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
	footer.spikeAlert:SetSize(22, 22)
	footer.spikeAlert:SetPoint("LEFT", 12, 0)
	footer.spikeAlert:Hide()
	Style.SetTooltip(footer.button, function() return footer.tooltipTitle, footer.tooltip end)
	holdWhileHovered(footer.button)
	-- The quieter action beside it: Buy beside Craft, Craft beside Buy.
	footer.secondButton = Style.Button(footer, "", "secondary", function() actions.SecondClick() end, nil, 40)
	footer.secondButton:SetPoint("BOTTOMLEFT")
	Style.SetTooltip(footer.secondButton, function() return footer.secondTooltipTitle, footer.secondTooltip end)
	-- Using a pattern is protected: a secure item button lies over the footer's and passes it the hover and press.
	footer.useItem = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	footer.useItem:RegisterForClicks("AnyUp", "AnyDown")
	footer.useItem:SetAttribute("type1", "item")
	footer.useItem:Hide()
	Planner.secureButtons[footer.useItem] = footer.button
	for _, scriptName in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		footer.useItem:SetScript(scriptName, function() footer.button:GetScript(scriptName)(footer.button) end)
	end

	-- state: Planner.ActionBarState, nil without a route step. stock: the step card's have / need.
	function footer.Refresh(state, width, stock)
		footer.heldState = state and state.isHeld and state or nil
		footer:SetShown(state ~= nil)
		if not state then return end
		-- The line above says where to buy, also when Buy is the second button.
		local lineState = state.second and state.second.mode == "away" and state.second or state
		-- A Skill up craft says where it stops: the crafts end there by themselves.
		local stopSkill = not lineState.title and not state.itemCount and state.stopSkill or nil
		footer.left:SetShown(state.itemCount ~= nil or stopSkill ~= nil or (lineState.title ~= nil and not lineState.place))
		footer.right:SetShown(state.itemCount ~= nil or stopSkill ~= nil)
		footer.link:SetShown(lineState.place ~= nil)
		footer.linkVerb:SetShown(false)
		if not lineState.place then Planner.HideMorePlaceLinks(footer) end
		local hasStepCard = stopSkill ~= nil and state.step ~= nil
		footer.stepCard:SetShown(hasStepCard)
		footer:SetHeight(88 + (hasStepCard and (14 + footer.stepCard:Fill({ currentStep = state.step, skill = state.skillNow,
			ownership = stock }, width)) or 0))
		if stopSkill then
			footer.left:SetText("Skill " .. Style.Colorize("text", state.skillNow) .. " / " .. state.skillMax)
			Style.SetTextColor(footer.left, "textDim")
			footer.right:SetText("Stops at " .. Style.Colorize("text", stopSkill))
		elseif state.itemCount then
			footer.left:SetText("Item " .. state.itemIndex .. " of " .. state.itemCount)
			Style.SetTextColor(footer.left, "textDim")
			footer.right:SetText(state.leftTotal and (Style.GoldText(state.leftTotal) .. " left") or "")
		elseif lineState.place then
			footer:SetHeight(88 + Planner.FillPlaceLine(footer, lineState, width))
		elseif lineState.title then
			footer.left:SetText(Planner.PlaceLineText(lineState))
			Style.SetTextColor(footer.left, "amber")
		end
		-- A label with its price; too long for its button, the price goes first (the tile shows it), then the label
		-- gives way to its short form. A vendor item at AH keeps its price: the line above has the vendor's to compare.
		local function fit(buttonState, buttonWidth, moneyLook)
			local label, priceText = buttonState.label or "", buttonState.price and Style.GoldText(buttonState.price, moneyLook) or nil
			local labelWidth = textWidth(measures.bodySemibold, label) + 36 + (buttonState.spikeUsual and 2 * 30 or 0)
			local priceWidth = priceText and (6 + textWidth(measures.body, priceText)) or 0
			if labelWidth + priceWidth > buttonWidth and buttonState.shortLabel then
				if labelWidth <= buttonWidth and not buttonState.vendorTotal then priceText = nil else label = buttonState.shortLabel end
				-- Beside a wide second button even the short form leaves no room for the price (buttonWidth 0: as wide as it needs).
				if buttonWidth > 0 and textWidth(measures.bodySemibold, label) + 36 + priceWidth > buttonWidth then priceText = nil end
			end
			return label, priceText
		end
		-- The second button takes its short label, the primary the rest of the width.
		-- At AH each row has its own Buy, so the second button keeps only what no row does (Craft, Open).
		local second = state.second and state.second.label and not (footer.hasRowBuy and state.second.mode == "ah" and not state.second.title) and state.second or nil
		footer.secondButton:SetShown(second ~= nil)
		local primaryWidth = width
		if second then
			local secondLabel, secondPrice = fit(second, 0)
			Planner.SetSecondLabel(footer.secondButton, second, secondLabel, secondPrice)
			footer.secondButton:SetEnabled(second.isEnabled)
			primaryWidth = width - footer.secondButton:GetWidth() - 8
			footer.secondTooltipTitle = secondLabel ~= second.label and second.label or nil
			footer.secondTooltip = InCombatLockdown() and "Not in combat" or second.blocker or (second.stopSkill and Planner.CraftStopTooltip(second)) or nil
			footer.secondTooltipTitle = footer.secondTooltipTitle or (footer.secondTooltip and secondLabel) or nil
		end
		local label, priceText = fit(state, primaryWidth, "plain")
		-- A crafting footer's bar stands in for the button while crafts run (Planner.CreateCraftBar).
		if footer.craftBar then footer.craftBar:SetButtonWanted(state.label ~= nil) else footer.button:SetShown(state.label ~= nil) end
		local isSpike = state.spikeUsual ~= nil
		if (footer.button.kind == "warning") ~= isSpike then footer.button:SetKind(isSpike and "warning" or "primary") end
		footer.spikeAlert:SetShown(isSpike)
		footer.button:SetLabel(label, priceText)
		footer.button:SetWidth(primaryWidth)
		footer.button:SetEnabled(state.isEnabled)
		if not InCombatLockdown() then
			footer.useItem:SetAttribute("item", state.mode == "learn" and ("item:" .. state.itemID) or nil)
			footer.useItem:SetParent(footer.button)
			footer.useItem:SetAllPoints()
			footer.useItem:SetShown(state.mode == "learn")
		end
		Planner.SetLeaveForm(footer.button, state.mode == "craft" and state.isEnabled == true)
		Planner.SetLeaveForm(footer.secondButton, second ~= nil and second.mode == "craft" and second.isEnabled == true)
		footer.tooltipTitle = label ~= state.label and state.label or nil
		footer.tooltip = state.blocker or (state.mode == "train" and "Stops when your money runs out.")
			or (state.stopSkill and Planner.CraftStopTooltip(state))
			or (state.mode == "vendor" and "Stops when bags are full or money runs out.") or nil
		if isSpike and not footer.tooltip then
			footer.tooltip = Style.GoldText(state.unitPrice) .. " each now, AH usual " .. Style.GoldText(state.spikeUsual) .. " ("
				.. Planner.SpikePercentText(state.unitPrice, state.spikeUsual) .. ")"
		end
		if InCombatLockdown() then footer.tooltip = "Not in combat" end
		footer.tooltipTitle = footer.tooltipTitle or (footer.tooltip and label) or nil
	end
	return footer
end

function Planner.BuildShoppingColumn(card, actions, measures)
	local column = {}
	local headerHeight = 76
	local header = CreateFrame("Frame", nil, card)
	header:SetPoint("TOPLEFT", 16, -16)
	header:SetPoint("TOPRIGHT", -16, -16)
	header:SetHeight(headerHeight)
	column.header = header
	column.caption = Style.Caption(header, "Shopping list")
	column.caption:SetPoint("TOPLEFT")
	-- The AH watch at AH, on the caption's line (AuctionWatch.lua).
	column.watch = Planner.CreateAuctionWatch(header)
	column.watch:SetPoint("RIGHT", header, "TOPRIGHT", 0, -8)
	column.watch:Hide()
	column.title = Style.Text(header, Style.size.heading, "text", true)
	column.title:SetPoint("TOPLEFT", 0, -24)
	column.titleSub = Style.Text(header, Style.size.caption, "textDim")
	column.titleSub:SetText("to buy")
	column.titleHover = CreateFrame("Frame", nil, header)
	column.titleHover:EnableMouse(true)
	column.titleHover:SetPoint("TOPLEFT", 0, -22)
	column.titleHover:SetSize(160, 28)
	Style.SetTooltip(column.titleHover, function() return column.titleTooltipTitle, column.titleTooltip end)
	-- How many crafts to buy for: "– 15 +", typed or stepped by 1, up to the crafts to the goal. Fishing: minutes of
	-- fishing, stepped to the next multiple of 10 (crafts.step, crafts.minimum, crafts.label).
	local function setCraftLimit(value)
		column.onCraftLimit(math.max(column.crafts.minimum or 1, math.min(column.crafts.total, value)))
	end
	local function stepCraftLimit(direction)
		local limit, size = column.crafts.limit, column.crafts.step or 1
		setCraftLimit(direction > 0 and (math.floor(limit / size) + 1) * size or (math.ceil(limit / size) - 1) * size)
	end
	column.stepper = Style.Stepper(header, 28, 44, stepCraftLimit, function(value)
		if value ~= column.crafts.limit then setCraftLimit(value) end
	end)
	local stepperOnlyWidth = column.stepper:GetWidth()
	column.stepperLabel = Style.Text(header, Style.size.caption, "textDim")
	-- What the count is, before the stepper ("Fishing time").
	column.stepperPrefix = Style.Text(header, Style.size.caption, "textDim")
	column.stepperPrefix:SetPoint("RIGHT", header, "RIGHT")
	column.stepperPrefix:Hide()

	local footer = Planner.CreateActionFooter(card, actions, measures)
	footer.hasRowBuy = true
	column.footer = footer

	local area = Style.ScrollArea(card)
	area:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
	area:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 8)
	column.area = area
	-- Inside a scroll area of the tab's own (Fishing), under what it shows there: the tiles take their full height and
	-- the host scrolls. Without a host the list stands in its card and scrolls by itself.
	function column.SetHost(host)
		if column.host == host then return end
		column.host = host
		header:SetParent(host or card)
		area:SetParent(host or card)
		area:EnableMouseWheel(host == nil)
		header:ClearAllPoints()
		area:ClearAllPoints()
		area:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
		if host then
			area:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -4)
		else
			header:SetPoint("TOPLEFT", 16, -16)
			header:SetPoint("TOPRIGHT", -16, -16)
			area:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 8)
		end
	end
	-- Places the hosted list top under the host's top edge. Returns where it ends.
	function column.PlaceInHost(top)
		header:SetPoint("TOPLEFT", 0, -top)
		header:SetPoint("TOPRIGHT", 0, -top)
		return top + column.headHeight + 4 + column.tilesHeight
	end
	column.groups, column.tiles, column.unfolded = {}, {}, {}

	function column.ShowTileTooltip(tile)
		local shoppingRow, stock = tile.shoppingRow, column.stock
		GameTooltip:SetOwner(tile, "ANCHOR_LEFT")
		if shoppingRow.isFavor then
			GameTooltip:SetText(shoppingRow.name, 1, 1, 1)
			local lines = { { "Need", shoppingRow.need }, { "Have", shoppingRow.isFavorKnown and shoppingRow.have or "Not saved yet", "textDim" } }
			if shoppingRow.turnIn then lines[#lines + 1] = { "Crates: " .. shoppingRow.turnIn.name .. ", " .. shoppingRow.turnIn.zone, nil, "textDim" } end
			Style.AddTooltipBlock(lines)
			return
		end
		if shoppingRow.isFavorPattern then
			if shoppingRow.itemID then GameTooltip:SetItemByID(shoppingRow.itemID) else GameTooltip:SetText(shoppingRow.name, 1, 1, 1) end
			local source = shoppingRow.source
			Style.AddTooltipBlock({ { shoppingRow.priceText, nil, "gold" }, { source.npc .. ", " .. source.where, nil, "textDim" } })
			return
		end
		GameTooltip:SetItemByID(shoppingRow.itemID)
		-- The item's own tooltip has no suffix, and at AH the row's name can be cut before it.
		if shoppingRow.itemKey and shoppingRow.shownName then Style.AddTooltipBlock({ { shoppingRow.shownName, nil, "textDim" } }) end
		-- The tile shows have and need, so the need gets lines only where it splits: Gear enchants ("Minor Speed 1"),
		-- then the rest.
		local lines, enchantNeed = {}, 0
		for _, use in ipairs(shoppingRow.enchantUses or {}) do
			lines[#lines + 1] = { use.name, use.count }
			enchantNeed = enchantNeed + use.count
		end
		if enchantNeed > 0 and shoppingRow.need > enchantNeed and not shoppingRow.uses then lines[#lines + 1] = { "Need", shoppingRow.need - enchantNeed } end
		-- Where your copies are, only when some are not in the bags.
		if shoppingRow.bank > 0 or shoppingRow.inMail > 0 then
			if shoppingRow.bags > 0 then lines[#lines + 1] = { "In bags", shoppingRow.bags, "textDim" } end
			if shoppingRow.bank > 0 then
				lines[#lines + 1] = { stock.bankSavedAt and ("In bank, " .. Planner.DaysAgoText(stock.bankSavedAt)) or "In bank", shoppingRow.bank, "textDim" }
			end
			if shoppingRow.inMail > 0 then lines[#lines + 1] = { "Bought, in your mail", shoppingRow.inMail, "green" } end
		end
		-- The price of one item (a pattern or gear piece is one); the tile has the line's total. A reagent only made has none.
		local isCraft = shoppingRow.section == "craft"
		local vendorPrice, auctionPrice = not isCraft and shoppingRow.vendorPrice, not isCraft and shoppingRow.auctionPrice
		local each = (shoppingRow.isPattern or shoppingRow.isPiece) and "" or Style.Colorize("textDim", " each")
		-- At AH the average of what the row takes.
		if auctionPrice and shoppingRow.auctionTotal and shoppingRow.buy > 0 then auctionPrice = math.ceil(shoppingRow.auctionTotal / shoppingRow.buy) end
		-- With the AH watch on: the price each now, at watch start, the low since then and AH usual, then the chart.
		local watch = shoppingRow.section == "ah" and shoppingRow.itemID and Planner.AuctionWatchItem(shoppingRow.itemID)
		if vendorPrice then lines[#lines + 1] = { "Vendor", Style.GoldText(vendorPrice) .. each } end
		if auctionPrice and not watch then lines[#lines + 1] = { "AH", Style.GoldText(auctionPrice) .. each } end
		-- The path counts on this price, not on the cheap ones up now.
		local planPrice = auctionPrice and not shoppingRow.isPattern and not shoppingRow.isPiece and shoppingRow.buy > 0
			and Planner.IsBuyCostKnown(shoppingRow.itemID) and Planner.AuctionPlanPrice(shoppingRow.itemID)
		if planPrice and planPrice > auctionPrice then lines[#lines + 1] = { "The path plans with", Style.GoldText(planPrice) .. each, "textDim" } end
		if watch then
			for _, line in ipairs(Planner.AuctionWatchLines(shoppingRow.itemID)) do lines[#lines + 1] = line end
		end
		if vendorPrice and shoppingRow.auctionTotal and shoppingRow.auctionTotal > vendorPrice * shoppingRow.buy then
			lines[#lines + 1] = { "Vendor saves", Style.GoldText(shoppingRow.auctionTotal - vendorPrice * shoppingRow.buy), "green" }
		end
		if shoppingRow.isPattern and shoppingRow.patternRecipe.where then lines[#lines + 1] = { shoppingRow.patternRecipe.where, nil, "textDim" } end
		Style.AddTooltipBlock(lines)
		if watch then
			local itemID, minutes = shoppingRow.itemID, math.min(12, math.max(1, math.ceil((GetTime() - watch.times[1]) / 60)))
			Style.AddTooltipChart("LAST " .. minutes .. " MIN", tooltipChartHeight, function(frame, chartWidth, chartHeight)
				frame.line = frame.line or Planner.CreateWatchLine(frame)
				frame.line:ClearAllPoints()
				frame.line:SetPoint("TOPLEFT")
				frame.line:Fill(itemID, chartWidth, chartHeight)
			end, minutes .. " min ago", "now")
		end
		-- A reagent you make: what the crafts still to make take.
		local toMake = shoppingRow.toMake or 0
		if toMake > 0 then
			local rows = {}
			for _, inner in ipairs(shoppingRow.make.recipe.reagents) do
				rows[#rows + 1] = { icon = C_Item.GetItemIconByID(inner.itemID) or 134400, name = Planner.ItemName(inner),
					cells = { inner.count, inner.count * toMake } }
			end
			Style.AddTooltipTable("REAGENTS", { { head = "Per craft" }, { head = toMake .. (toMake == 1 and " craft" or " crafts") } }, rows)
		end
		-- What it is for: each step and each reagent you make from it. Total only when several share it: the tile has
		-- the need.
		local uses = shoppingRow.uses
		if uses then
			local columns, rows = { { head = "Crafts" }, { head = "Per craft" } }, {}
			if #uses > 1 or #(shoppingRow.enchantUses or {}) > 0 then columns[3] = { head = "Total" } end
			for _, use in ipairs(uses) do
				rows[#rows + 1] = { icon = use.icon or Planner.StepIcon(use), name = use.name,
					cells = { { use.crafts, use.spare > 0 and ("(" .. use.spare .. " spare)") or nil }, use.perCraft, use.count } }
			end
			Style.AddTooltipTable("USED IN", columns, rows)
		end
		Style.ShowTooltip()
	end

	-- Hovering a reagent you make lights up what it is made from, and the other way round.
	function column.ShowTileLinks(tile, isShown)
		column.hoveredTile = isShown and tile or nil
		local shoppingRow, linked = tile.shoppingRow, {}
		local isMaking = (shoppingRow.toMake or 0) > 0
		for _, reagent in ipairs(isMaking and shoppingRow.make.recipe.reagents or {}) do linked[reagent.itemID] = true end
		for _, use in ipairs(shoppingRow.uses or {}) do
			if use.isMade then linked[use.itemID] = true end
		end
		if not next(linked) then return end
		local hasLink = false
		for _, other in ipairs(column.tiles) do
			local isLinked = other ~= tile and other:IsShown() and linked[other.shoppingRow.itemID] or false
			hasLink = hasLink or isLinked
			showLinkMarks(other, isShown and isLinked, false)
		end
		showLinkMarks(tile, isShown and hasLink, isShown and hasLink)
	end

	local function groupAt(index)
		if column.groups[index] then return column.groups[index] end
		local group = { caption = Style.Caption(area.content, ""), lowestHead = Style.Text(area.content, Style.size.caption, "faint"),
			totalHead = Style.Text(area.content, Style.size.caption, "faint"), line = Style.Hairline(area.content, 0.10) }
		group.lowestHead:SetJustifyH("RIGHT")
		group.totalHead:SetJustifyH("RIGHT")
		group.done = Style.StatusLine(area.content, Style.size.caption)
		-- At AH a group with nothing to buy there folds to its head: the count and a chevron, a click opens it.
		group.count = Style.Text(area.content, Style.size.caption, "faint")
		group.foldHit = CreateFrame("Button", nil, area.content)
		group.foldHit:SetHeight(28)
		group.chevron = Style.Glyph(group.foldHit, "chevron", 12, "textDim")
		group.chevron:SetPoint("RIGHT", -2, 0)
		Style.AddHighlight(group.foldHit, 0.04)
		group.foldHit:SetScript("OnClick", function(self)
			if InCombatLockdown() then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			column.unfolded[self.key] = not column.unfolded[self.key] or nil
			Planner.RefreshWindow()
		end)
		column.groups[index] = group
		return group
	end

	-- The Bought line under the AH rows at AH: a check, "Bought", then a chip per item (icon and count; hover: the item).
	local function boughtStrip()
		if column.boughtStrip then return column.boughtStrip end
		local strip = CreateFrame("Frame", nil, area.content)
		strip.glyph = Style.Glyph(strip, "check", 14, "green")
		strip.glyph:SetPoint("TOPLEFT", 0, -11)
		strip.label = Style.Text(strip, Style.size.caption, "green")
		strip.label:SetText("Bought")
		strip.label:SetPoint("LEFT", strip.glyph, "RIGHT", 6, 0)
		strip.chips = {}
		column.boughtStrip = strip
		return strip
	end
	local function boughtChip(strip, index)
		local chip = strip.chips[index]
		if chip then return chip end
		chip = CreateFrame("Button", nil, strip)
		chip:SetHeight(24)
		Style.Pill(chip, 24, "white", 0.06)
		chip.icon = chip:CreateTexture(nil, "ARTWORK")
		chip.icon:SetSize(20, 20)
		chip.icon:SetPoint("LEFT", 2, 0)
		chip.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		chip.count = Style.Text(chip, Style.size.caption, "textDim")
		chip.count:SetPoint("LEFT", chip.icon, "RIGHT", 5, 0)
		chip:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			Style.ShowTooltip()
		end)
		chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(chip)
		strip.chips[index] = chip
		return chip
	end
	-- Places the Bought line at y and returns its height.
	local function placeBoughtStrip(rows, y, width)
		local strip = boughtStrip()
		strip:ClearAllPoints()
		strip:SetPoint("TOPLEFT", 0, -y)
		local x, line = 20 + math.ceil(strip.label:GetStringWidth()) + 12, 0
		for index, shoppingRow in ipairs(rows) do
			local chip = boughtChip(strip, index)
			chip.itemID = shoppingRow.itemID
			chip.icon:SetTexture(shoppingRow.icon or C_Item.GetItemIconByID(shoppingRow.itemID) or 134400)
			chip.count:SetText(shoppingRow.inMail > 0 and shoppingRow.inMail or shoppingRow.need)
			local chipWidth = 2 + 20 + 5 + math.ceil(chip.count:GetStringWidth()) + 8
			if x + chipWidth > width and x > 0 then x, line = 0, line + 1 end
			chip:SetWidth(chipWidth)
			chip:ClearAllPoints()
			chip:SetPoint("TOPLEFT", x, -(6 + line * 30))
			chip:Show()
			x = x + chipWidth + 8
		end
		for index = #rows + 1, #strip.chips do strip.chips[index]:Hide() end
		local height = 36 + line * 30
		strip:SetSize(width, height)
		strip:Show()
		return height
	end

	-- groups: { key, rows, total, toBuy, inMail, unpriced } each; highlighted: the item ids the button acts on.
	function column.Refresh(info)
		column.stock = info.stock
		local width = info.cardWidth - 32 - (column.footerWidth and column.footerWidth + 24 or 0)
		-- The head: the total to buy, and the crafts stepper beside it or under it when they do not fit.
		local crafts = info.crafts
		column.crafts, column.onCraftLimit = crafts, info.onCraftLimit
		column.title:SetText(info.titleText)
		local titleWidth = textWidth(measures.heading, info.titleText)
		column.titleSub:SetShown(info.isMoneyTitle)
		column.titleSub:ClearAllPoints()
		column.titleSub:SetPoint("BOTTOMLEFT", column.title, "BOTTOMRIGHT", 8, 2)
		local titleBlockWidth = titleWidth + (info.isMoneyTitle and (8 + textWidth(measures.caption, "to buy")) or 0)
		column.titleHover:SetWidth(titleBlockWidth)
		column.titleTooltipTitle, column.titleTooltip = info.titleTooltipTitle, info.titleTooltip
		column.stepper:SetShown(crafts ~= nil)
		column.stepperLabel:SetShown(crafts ~= nil)
		local prefix = crafts and crafts.prefix
		if prefix or column.isPrefixShown then
			column.stepperPrefix:SetShown(prefix ~= nil)
			column.isPrefixShown = prefix ~= nil
		end
		local headHeight = 56
		if crafts then
			local label = crafts.label or "crafts"
			column.stepperLabel:SetText(label)
			column.stepper:Set(crafts.limit, crafts.limit > (crafts.minimum or 1), crafts.limit < crafts.total, crafts.isOwn and "goldHover" or nil)
			local prefixWidth = prefix and (textWidth(measures.caption, prefix) + 8) or 0
			local stepperWidth = prefixWidth + stepperOnlyWidth + 8 + textWidth(measures.caption, label)
			local isBeside = titleBlockWidth + 16 + stepperWidth <= width
			column.stepper:ClearAllPoints()
			if isBeside then
				column.stepper:SetPoint("TOPRIGHT", -(stepperWidth - stepperOnlyWidth - prefixWidth), -22)
			else
				column.stepper:SetPoint("TOPLEFT", prefixWidth, -58)
				headHeight = 92
			end
			if prefix then
				column.stepperPrefix:SetText(prefix)
				column.stepperPrefix:ClearAllPoints()
				column.stepperPrefix:SetPoint("RIGHT", column.stepper, "LEFT", -8, 0)
			end
			column.stepperLabel:ClearAllPoints()
			column.stepperLabel:SetPoint("LEFT", column.stepper, "RIGHT", 8, 0)
		end
		header:SetHeight(headHeight)
		column.headHeight = headHeight

		-- The groups: AH, Vendor, Favor, Craft and In your bags, one grid: the group's name heads its first column.
		local tileIndex, groupRows = 0, {}
		local lowestWidth, totalWidth, buyColumnWidth = lowestMinWidth, totalMinWidth, 0
		-- At AH the AH rows are compact, with their own columns: total, then the gap.
		local isCompact = Planner.isAuctionHouseOpen
		local compactTotalWidth, compactGapWidth = compactTotalMinWidth, compactGapMinWidth
		for groupIndex, shown in ipairs(info.groups) do
			groupRows[groupIndex] = {}
			for _, shoppingRow in ipairs(shown.isFolded and {} or shown.rows) do
				tileIndex = tileIndex + 1
				local tile = column.tiles[tileIndex] or createShoppingTile(area.content, column)
				column.tiles[tileIndex] = tile
				fillShoppingTile(tile, shoppingRow, shoppingRow.itemID and info.highlighted[shoppingRow.itemID] or false)
				groupRows[groupIndex][#groupRows[groupIndex] + 1] = tile
				if isCompact and shoppingRow.section == "ah" then
					if shoppingRow.buy > 0 then
						compactTotalWidth = math.max(compactTotalWidth, textWidth(measures.body, tile.priceText))
					end
					if tile.gap then
						compactGapWidth = math.max(compactGapWidth, textWidth(measures.caption, tile.gap.percentText) + 6, textWidth(measures.caption, tile.gap.goldText))
					end
				else
					lowestWidth = math.max(lowestWidth, textWidth(measures.body, tile.lowestText))
					totalWidth = math.max(totalWidth, textWidth(measures.body, tile.priceText))
				end
				if tile.ahButton:IsShown() then buyColumnWidth = math.max(buyColumnWidth, tile.ahButton:GetWidth()) end
				if tile.makeSwitch and tile.makeSwitch:IsShown() then buyColumnWidth = math.max(buyColumnWidth, tile.makeSwitch:GetWidth()) end
			end
		end
		local totalRight = width - (buyColumnWidth > 0 and buyColumnWidth + columnGap or 0)
		local grid = { width = width, totalRight = totalRight, lowestRight = totalRight - totalWidth - columnGap, lowestWidth = lowestWidth }
		-- While the list is held the columns keep their widths, so nothing moves under the mouse.
		local shownWidths = column.compactWidths
		if isCompact and info.isHeld and shownWidths and shownWidths.width == width then
			compactTotalWidth, compactGapWidth = shownWidths.total, shownWidths.gap
		end
		column.compactWidths = isCompact and { width = width, total = compactTotalWidth, gap = compactGapWidth } or nil
		grid.isHeld = info.isHeld
		if isCompact then
			local gapRight = width - compactBuyWidth - columnGap
			local compactTotalRight = gapRight - math.ceil(compactGapWidth) - columnGap
			grid.compact = { gapRight = gapRight, totalRight = compactTotalRight, nameRight = compactTotalRight - math.ceil(compactTotalWidth) - columnGap }
		end
		local y, isStripShown = 0, false
		for groupIndex, shown in ipairs(info.groups) do
			local group = groupAt(groupIndex)
			group.caption:SetText(groupTitles[shown.key]:upper())
			group.caption:ClearAllPoints()
			group.caption:SetPoint("TOPLEFT", 0, -(y + 6))
			group.caption:Show()
			-- A fold head has its count, and the Bought line says Bought: no Done or Bought status beside them.
			local isDone = shown.key ~= "bags" and shown.key ~= "craft" and shown.toBuy == 0 and shown.isFolded == nil
				and not (shown.bought and #shown.bought > 0)
			local heads = not isDone and not shown.isFolded and not (isCompact and shown.key == "ah") and groupHeads[shown.key]
			group.lowestHead:SetShown(heads and true or false)
			group.totalHead:SetShown(heads and true or false)
			if heads then
				group.lowestHead:SetText(heads[1])
				group.lowestHead:ClearAllPoints()
				group.lowestHead:SetPoint("TOPRIGHT", area.content, "TOPLEFT", grid.lowestRight, -(y + 7))
				group.totalHead:SetText(heads[2])
				group.totalHead:ClearAllPoints()
				group.totalHead:SetPoint("TOPRIGHT", area.content, "TOPLEFT", grid.totalRight, -(y + 7))
			end
			group.done:Set(isDone and (shown.inMail > 0 and "Bought" or "Done") or nil, "green", "check")
			if isDone then
				group.done:ClearAllPoints()
				group.done:SetPoint("TOPRIGHT", area.content, "TOPLEFT", width, -(y + 9))
				group.done:SetWidth(22 + textWidth(measures.caption, group.done.label:GetText()))
			end
			local isFoldable = shown.isFolded ~= nil
			group.count:SetShown(isFoldable)
			group.foldHit:SetShown(isFoldable)
			if isFoldable then
				group.count:SetText(#shown.rows)
				group.count:ClearAllPoints()
				group.count:SetPoint("LEFT", group.caption, "RIGHT", 10, 0)
				group.foldHit.key = shown.key
				group.foldHit:ClearAllPoints()
				group.foldHit:SetPoint("TOPLEFT", 0, -y)
				group.foldHit:SetWidth(width)
				group.chevron:SetRotation(shown.isFolded and 0 or math.pi)
			end
			y = y + 32
			group.line:ClearAllPoints()
			group.line:SetPoint("TOPLEFT", 0, -y)
			group.line:SetWidth(width)
			group.line:SetShown(not shown.isFolded)
			for _, tile in ipairs(groupRows[groupIndex]) do
				tile:ClearAllPoints()
				tile:SetPoint("TOPLEFT", 0, -y)
				tile:Show()
				y = y + placeShoppingTile(tile, grid, measures)
			end
			if shown.bought and #shown.bought > 0 then
				y = y + placeBoughtStrip(shown.bought, y, width)
				isStripShown = true
			end
			y = y + (shown.isFolded and 4 or 20)
		end
		if column.boughtStrip and not isStripShown then column.boughtStrip:Hide() end
		for index = #info.groups + 1, #column.groups do
			local group = column.groups[index]
			group.caption:Hide()
			group.lowestHead:Hide()
			group.totalHead:Hide()
			group.line:Hide()
			group.done:Hide()
			group.count:Hide()
			group.foldHit:Hide()
		end
		for index = tileIndex + 1, #column.tiles do column.tiles[index]:Hide() end
		-- A redraw under the mouse: the rings of the row still hovered come back.
		local hoveredTile = column.hoveredTile
		if hoveredTile and hoveredTile:IsShown() then column.ShowTileLinks(hoveredTile, true) end
		column.tilesHeight = y
		if column.host then area:SetHeight(y + 1) end
		area:SetContentHeight(y)
	end

	-- At AH the AH rows keep one order per visit (spec/professions.md, Shopping list): fewest left to buy first, then by
	-- name, set at the visit's first view; a new row comes last. A row bought up moves to the Bought line, but while the
	-- mouse is over the list or a Buy runs it stays in place, and the list redraws once after the mouse has left it.
	local function rowKey(shoppingRow)
		local itemKey = shoppingRow.itemKey
		return (shoppingRow.itemID or 0) .. (itemKey and (":" .. (itemKey.itemLevel or 0) .. ":" .. (itemKey.itemSuffix or 0)) or "")
	end
	local isReleaseDue, isReleaseScheduling = false, false
	local function releaseLater()
		-- A test stub runs a timer inside the call that starts it: that call returns (isReleaseScheduling).
		if isReleaseDue or isReleaseScheduling then return end
		isReleaseDue, isReleaseScheduling = true, true
		C_Timer.After(releaseSeconds, function()
			isReleaseDue = false
			-- In combat nothing redraws; the first redraw after it moves the rows.
			if not (column.isHeldBehind and Planner.isAuctionHouseOpen and area:IsVisible()) or InCombatLockdown() then return end
			if area:IsMouseOver() or Planner.Purchase() ~= nil then
				releaseLater()
				return
			end
			column.isHeldBehind = false
			Planner.RefreshWindow()
		end)
		isReleaseScheduling = false
	end
	-- listKey: one order per list (each view and route of the Professions tab, the Gear tab) and visit.
	local function orderAtAuction(rows, isHeld, listKey)
		if not column.auctionOrders or column.auctionOrders.visit ~= Planner.auctionVisit then column.auctionOrders = { visit = Planner.auctionVisit } end
		local order = column.auctionOrders[listKey or ""]
		if not order then
			order = { place = {}, count = 0, isBought = {} }
			column.auctionOrders[listKey or ""] = order
			local toBuy = {}
			for _, shoppingRow in ipairs(rows) do
				if shoppingRow.buy > 0 then toBuy[#toBuy + 1] = shoppingRow else order.isBought[rowKey(shoppingRow)] = true end
			end
			table.sort(toBuy, function(left, right)
				if left.buy ~= right.buy then return left.buy < right.buy end
				return (Planner.ItemName(left) or "") < (Planner.ItemName(right) or "")
			end)
			for _, shoppingRow in ipairs(toBuy) do
				order.count = order.count + 1
				order.place[rowKey(shoppingRow)] = order.count
			end
		end
		column.isHeldBehind = false
		local shown, bought = {}, {}
		for _, shoppingRow in ipairs(rows) do
			local key = rowKey(shoppingRow)
			if not order.place[key] and not order.isBought[key] then
				if shoppingRow.buy > 0 then
					order.count = order.count + 1
					order.place[key] = order.count
				else
					order.isBought[key] = true
				end
			end
			-- Bought up, or needed again: moves only while nothing holds the list.
			local isNowBought = shoppingRow.buy == 0
			if isNowBought ~= (order.isBought[key] == true) then
				if isHeld then
					column.isHeldBehind = true
				else
					order.isBought[key] = isNowBought or nil
					if not isNowBought and not order.place[key] then
						order.count = order.count + 1
						order.place[key] = order.count
					end
				end
			end
			if order.isBought[key] then bought[#bought + 1] = shoppingRow else shown[#shown + 1] = shoppingRow end
		end
		table.sort(shown, function(left, right) return order.place[rowKey(left)] < order.place[rowKey(right)] end)
		if column.isHeldBehind then releaseLater() end
		return shown, bought
	end

	-- The list from its rows (Planner.PriceShoppingRows) and the button's state, for both tabs: the groups, the total to
	-- buy (red above your gold on your own plan) and the tiles the button acts on. info: stock, cardWidth, isOwnPlan,
	-- emptyTitle, titleTooltipTitle, titleTooltip, crafts, onCraftLimit.
	function column.ShowRows(rows, barState, info)
		local groups, toBuy, total, unpriced = {}, 0, 0, 0
		for _, key in ipairs({ "ah", "vendor", "favor", "craft", "bags" }) do
			local section = Planner.ShoppingSection(rows, key)
			section.key = key
			if #section.rows > 0 then groups[#groups + 1] = section end
			if key == "ah" or key == "vendor" then toBuy, total, unpriced = toBuy + section.toBuy, total + section.total, unpriced + (section.unpriced or 0) end
		end
		local titleText, isMoneyTitle = info.emptyTitle, false
		if not titleText and toBuy == 0 then titleText = "Nothing to buy"
		elseif not titleText then
			local parts = {}
			if total > 0 then parts[1] = (info.isOwnPlan and total > GetMoney()) and Style.Colorize("redHi", Style.GoldText(total)) or Style.GoldText(total) end
			if unpriced > 0 then parts[#parts + 1] = Style.Colorize("amber", unpriced .. " no price") end
			titleText, isMoneyTitle = table.concat(parts, " · "), total > 0
		end
		-- The AH watch searches the AH rows still to buy; a gear listing with a suffix is not an item search.
		local watchedItemIDs = {}
		for _, row in ipairs(groups[1] and groups[1].key == "ah" and groups[1].rows or {}) do
			if row.buy > 0 and row.itemID and not row.itemKey then watchedItemIDs[#watchedItemIDs + 1] = row.itemID end
		end
		Planner.SetWatchedShoppingItems(header, watchedItemIDs)
		local isHeld = Planner.isAuctionHouseOpen and (area:IsMouseOver() or Planner.Purchase() ~= nil)
		if Planner.isAuctionHouseOpen then
			for _, group in ipairs(groups) do
				if group.key == "ah" then
					group.rows, group.bought = orderAtAuction(group.rows, isHeld, info.listKey)
				elseif group.key == "craft" or group.key == "bags" or group.toBuy == 0 then
					group.isFolded = not column.unfolded[group.key]
				end
			end
		end
		column.watch:SetShown(Planner.isAuctionHouseOpen)
		-- Right of the caption: too narrow, the bar goes first, then the count.
		local headWidth = info.cardWidth - 32 - (column.footerWidth and column.footerWidth + 24 or 0)
		if Planner.isAuctionHouseOpen then column.watch:Fill(headWidth - math.ceil(column.caption:GetStringWidth()) - 16) end
		barState = Planner.HoldBuyTarget(column, barState)
		local highlighted = {}
		if barState and barState.mode == "ah" and barState.purchase then highlighted[barState.purchase.itemID] = true end
		if barState and barState.mode == "learn" then highlighted[barState.itemID] = true end
		if barState and barState.mode == "craft" and barState.craftItemID then highlighted[barState.craftItemID] = true end
		if barState and barState.mode == "vendor" then
			for _, offer in ipairs(barState.offers) do highlighted[offer.itemID] = true end
		end
		column.Refresh({ stock = info.stock, cardWidth = info.cardWidth, groups = groups, highlighted = highlighted,
			titleText = titleText, isMoneyTitle = isMoneyTitle, titleTooltipTitle = info.titleTooltipTitle, titleTooltip = info.titleTooltip,
			crafts = info.crafts, onCraftLimit = info.onCraftLimit, isHeld = isHeld })
		column.RefreshFooter(barState, info.cardWidth - 32)
	end

	function column.RefreshFooter(state, width) footer.Refresh(state, column.footerWidth or width, column.stock) end
	-- A wide card: the button column stands on the right of the tiles, footerWidth wide, instead of under them.
	function column.SetFooterBeside(footerWidth)
		column.footerWidth = footerWidth
		-- Over the rows, clear of the button column (Gear's Check AH sits over it).
		column.watch:ClearAllPoints()
		column.watch:SetPoint("RIGHT", header, "TOPRIGHT", -(footerWidth + 24), -8)
		footer:ClearAllPoints()
		footer:SetPoint("BOTTOMRIGHT", -16, 16)
		footer:SetWidth(footerWidth)
		area:ClearAllPoints()
		area:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
		area:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -(16 + footerWidth + 24), 16)
	end
	return column
end
