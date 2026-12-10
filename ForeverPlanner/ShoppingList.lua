-- The shopping list both the Professions and the Gear tab show: tiles in groups (AH, Vendor, Favor, Craft, In your bags) with
-- their totals, and the footer with the one action button. Rows come from Planner.PriceShoppingRows (Path.lua).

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
-- Returns the height the wrapped pins add under the first line.
function Planner.FillPlaceLine(footer, lineState, width)
	local name, where = lineState.title:match("^([^,]+), (.+)$")
	footer.link.place, footer.link.fullTitle = lineState.place, lineState.title
	footer.link:SetLabel(name or lineState.title)
	footer.linkVerb:SetShown(lineState.placeVerb ~= nil)
	footer.linkVerb:SetText(lineState.placeVerb or "")
	local verbWidth = lineState.placeVerb and (math.ceil(footer.linkVerb:GetStringWidth()) + 8) or 0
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
local shoppingTileWidth, shoppingIconSize, shoppingButtonHeight = 72, 44, 22
local groupTitles = { ah = "AH", vendor = "Vendor", favor = "Favor", craft = "Craft", bags = "In your bags" }
local fillColors = { full = "green", short = "amber", low = "redHi" }

local function createShoppingTile(parent, owner)
	local tile = CreateFrame("Button", nil, parent)
	tile:SetWidth(shoppingTileWidth)
	tile.iconBox = CreateFrame("Frame", nil, tile)
	tile.iconBox:SetSize(shoppingIconSize, shoppingIconSize)
	tile.iconBox:SetPoint("TOP", 0, -4)
	-- The gold ring and glow of the tile the button acts on.
	tile.glow = tile:CreateTexture(nil, "BACKGROUND", nil, 2)
	tile.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	tile.glow:SetBlendMode("ADD")
	tile.glow:SetSize(shoppingIconSize * 1.75, shoppingIconSize * 1.75)
	tile.glow:SetPoint("CENTER", tile.iconBox, "CENTER")
	local gold = Style.color.gold
	tile.glow:SetVertexColor(gold[1], gold[2], gold[3], 0.7)
	-- The 2 px status ring: a fill behind the icon, which sits 2 px inside it.
	tile.edge = Style.Fill(tile.iconBox, "BACKGROUND", "green")
	tile.edge:SetAllPoints(tile.iconBox)
	tile.icon = tile.iconBox:CreateTexture(nil, "ARTWORK")
	tile.icon:SetPoint("TOPLEFT", 2, -2)
	tile.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	tile.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	tile.count = Style.Text(tile, Style.size.caption)
	tile.count:SetPoint("TOP", 0, -(4 + shoppingIconSize + 4))
	tile.price = Style.Text(tile, Style.size.caption)
	tile.price:SetPoint("TOP", 0, -(4 + shoppingIconSize + 22))
	-- A vendor item the AH also sells: "AH +0.16g" buys it there, for that much more on the whole line.
	tile.ahButton = Style.Button(tile, "AH", "secondary", function(self) Planner.StartPurchase(self.request) end, nil, shoppingButtonHeight)
	tile.ahButton:SetPoint("TOP", 0, -(4 + shoppingIconSize + 42))
	-- The closest vendor that sells it: a gold pin badge on the icon's corner.
	tile.pin = CreateFrame("Button", nil, tile.iconBox)
	tile.pin:SetSize(24, 24)
	tile.pin:SetPoint("CENTER", tile.iconBox, "TOPRIGHT", -1, -1)
	tile.pin:SetFrameLevel(tile.iconBox:GetFrameLevel() + 5)
	Style.Pill(tile.pin, 24, "panel2", 1)
	local pinFill = CreateFrame("Frame", nil, tile.pin)
	pinFill:SetSize(20, 20)
	pinFill:SetPoint("CENTER")
	local pinPill = Style.Pill(pinFill, 20, "gold", 1)
	Style.Glyph(pinFill, "pin", 14, "ink"):SetPoint("CENTER")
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
			{ "Vendor", eachAndTotal(self.vendorTotal, "") },
			{ "Extra", eachAndTotal(request.shownTotal - self.vendorTotal, "+") },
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

-- The amber "+85%" badge on a spiked tile's icon, on its bottom edge. Made on the first spiked tile.
local function createSpikeBadge(tile)
	local badge = CreateFrame("Frame", nil, tile.iconBox)
	badge:SetHeight(18)
	badge:SetPoint("CENTER", tile.iconBox, "BOTTOM", 0, 6)
	badge:SetFrameLevel(tile.iconBox:GetFrameLevel() + 5)
	Style.Pill(badge, 18, "amber", 1)
	badge.label = Style.Text(badge, Style.size.caption, "ink", true)
	badge.label:SetPoint("CENTER")
	return badge
end

-- Fills a tile. Returns its height.
local function fillShoppingTile(tile, shoppingRow, isHighlighted)
	tile.shoppingRow = shoppingRow
	showLinkMarks(tile, false, false)
	local itemName = shoppingRow.itemID and C_Item.GetItemInfo(shoppingRow.itemID)
	if shoppingRow.itemID and not itemName then Planner.RequestItemData(shoppingRow.itemID) end
	tile.icon:SetTexture(shoppingRow.icon or C_Item.GetItemIconByID(shoppingRow.itemID) or 134400)
	-- A craft tile counts what is made too: 3/146 bolts.
	local shownNeed = shoppingRow.need + (shoppingRow.section == "craft" and shoppingRow.toMake or 0)
	local fillState = Planner.FillState({ have = shoppingRow.have, need = shownNeed })
	local fillColor = Style.color[fillColors[fillState]]
	tile.edge:SetColorTexture(fillColor[1], fillColor[2], fillColor[3], 1)
	if isHighlighted then
		local gold = Style.color.gold
		tile.edge:SetColorTexture(gold[1], gold[2], gold[3], 1)
	end
	-- Far above AH usual: an amber ring and glow and a "+85%" badge; the tile the button buys keeps its gold ring.
	local spikeUsual = shoppingRow.spikeUsual
	local glowColor = Style.color[(spikeUsual and not isHighlighted) and "amber" or "gold"]
	if spikeUsual and not isHighlighted then tile.edge:SetColorTexture(glowColor[1], glowColor[2], glowColor[3], 1) end
	tile.glow:SetVertexColor(glowColor[1], glowColor[2], glowColor[3], spikeUsual and not isHighlighted and 0.8 or 0.7)
	if spikeUsual then
		tile.spikeBadge = tile.spikeBadge or createSpikeBadge(tile)
		tile.spikeBadge.label:SetText(Planner.SpikePercentText(shoppingRow.unitPrice, spikeUsual))
		tile.spikeBadge:SetWidth(tile.spikeBadge.label:GetStringWidth() + 12)
	end
	if tile.spikeBadge then tile.spikeBadge:SetShown(spikeUsual ~= nil) end
	tile.glow:SetShown(isHighlighted or spikeUsual ~= nil)
	-- With a Professions need for it too, the tile counts both, so it matches the Buy count.
	local professionNeed = shoppingRow.professionNeed or 0
	tile.count:SetText((shoppingRow.have + (shoppingRow.reserved or 0)) .. "/" .. (shownNeed + professionNeed))
	Style.SetTextColor(tile.count, fillColors[fillState])
	local isDone = shoppingRow.buy == 0
	local priceText = ""
	if shoppingRow.priceText then
		priceText = shoppingRow.priceText
	elseif shoppingRow.section == "craft" then
		-- What it is made from: the maker's reagents' icons.
		local icons = {}
		for _, reagent in ipairs(shoppingRow.make.recipe.reagents) do
			icons[#icons + 1] = "|T" .. (C_Item.GetItemIconByID(reagent.itemID) or 134400) .. ":16:16|t"
		end
		priceText = table.concat(icons, " ")
	elseif shoppingRow.section == "favor" then
		priceText = ""
	elseif shoppingRow.section ~= "bags" and not isDone then
		priceText = shoppingRow.total and Style.GoldText(shoppingRow.total) or Style.Colorize("amber", "No price")
	elseif shoppingRow.section ~= "bags" and shoppingRow.inMail > 0 then
		priceText = Style.Colorize("green", "In mail")
	end
	tile.price:SetText(priceText)
	Style.SetTextColor(tile.price, shoppingRow.section == "vendor" and "textDim" or "text")
	local height = 4 + shoppingIconSize + 4 + 18 + (priceText ~= "" and 18 or 0) + 6
	local auctionPrice = shoppingRow.section == "vendor" and not isDone and shoppingRow.auctionPrice
	tile.ahButton:SetShown(auctionPrice and true or false)
	if auctionPrice then
		local count = shoppingRow.buy
		local vendorTotal = (shoppingRow.vendorPrice or 0) * count
		tile.ahButton:SetLabel("AH", "+" .. Style.GoldText(auctionPrice * count - vendorTotal))
		tile.ahButton.request = { itemID = shoppingRow.itemID, name = itemName or shoppingRow.name, count = count, shownTotal = auctionPrice * count }
		tile.ahButton.vendorTotal = vendorTotal
		local blocker = Planner.BuyBlocker()
		tile.ahButton:SetEnabled(blocker == nil)
		tile.ahButton.blocker = blocker
		height = height + shoppingButtonHeight + 2
	end
	local vendor = not isDone and shoppingRow.place
	if shoppingRow.section == "vendor" and not isDone then
		vendor = shoppingRow.isPattern and Planner.PlaceFromWhere(shoppingRow.patternRecipe.where) or not shoppingRow.isPattern and Planner.ClosestVendor({ shoppingRow })
	end
	local place = vendor and vendor.x and vendor
	tile.pin:SetShown(place and true or false)
	tile.pin.place, tile.pin.itemName = place, itemName or shoppingRow.name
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
	footer.button = Style.Button(footer, "", "primary", function() actions.ActionClick() end, nil, 40)
	footer.button:SetPoint("BOTTOMRIGHT")
	-- Buying an item far above AH usual: the button turns amber with the game's alert icon.
	footer.spikeAlert = footer.button:CreateTexture(nil, "OVERLAY")
	footer.spikeAlert:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
	footer.spikeAlert:SetSize(22, 22)
	footer.spikeAlert:SetPoint("LEFT", 12, 0)
	footer.spikeAlert:Hide()
	Style.SetTooltip(footer.button, function() return footer.tooltipTitle, footer.tooltip end)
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
		footer:SetShown(state ~= nil)
		if not state then return end
		-- The line above says where to buy, also when Buy is the second button.
		local lineState = state.second and state.second.mode == "away" and state.second or state
		local isAway = lineState.mode == "away"
		-- A Skill up craft says where it stops: the crafts end there by themselves.
		local hasAwayLine = isAway and (lineState.place ~= nil or lineState.title ~= nil)
		local stopSkill = not hasAwayLine and not state.itemCount and state.stopSkill or nil
		footer.left:SetShown(state.itemCount ~= nil or stopSkill ~= nil or (isAway and not lineState.place and lineState.title ~= nil))
		footer.right:SetShown(state.itemCount ~= nil or stopSkill ~= nil)
		footer.link:SetShown(isAway and lineState.place ~= nil)
		footer.linkVerb:SetShown(false)
		if not (isAway and lineState.place) then Planner.HideMorePlaceLinks(footer) end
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
		elseif isAway and lineState.place then
			footer:SetHeight(88 + Planner.FillPlaceLine(footer, lineState, width))
		elseif isAway and lineState.title then
			footer.left:SetText((lineState.placeVerb and (lineState.placeVerb .. " ") or "") .. lineState.title)
			Style.SetTextColor(footer.left, "amber")
		end
		-- A label with its price; too long for its button, the price goes first (the tile shows it), then the label
		-- gives way to its short form.
		local function fit(buttonState, buttonWidth, moneyLook)
			local label, priceText = buttonState.label or "", buttonState.price and Style.GoldText(buttonState.price, moneyLook) or nil
			local labelWidth = textWidth(measures.bodySemibold, label) + 36 + (buttonState.spikeUsual and 2 * 30 or 0)
			local priceWidth = priceText and (6 + textWidth(measures.body, priceText)) or 0
			if labelWidth + priceWidth > buttonWidth and buttonState.shortLabel then
				if labelWidth <= buttonWidth then priceText = nil else label = buttonState.shortLabel end
			end
			return label, priceText
		end
		-- The second button takes its short label, the primary the rest of the width.
		local second = state.second and state.second.label and state.second
		footer.secondButton:SetShown(second ~= nil)
		local primaryWidth = width
		if second then
			local secondLabel, secondPrice = fit(second, 0)
			footer.secondButton:SetLabel(secondLabel, secondPrice)
			footer.secondButton:SetEnabled(second.isEnabled)
			primaryWidth = width - footer.secondButton:GetWidth() - 8
			footer.secondTooltipTitle = secondLabel ~= second.label and second.label or nil
			footer.secondTooltip = InCombatLockdown() and "Not in combat" or second.blocker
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
	column.groups, column.tiles = {}, {}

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
		local count = shoppingRow.buy > 0 and shoppingRow.buy or shoppingRow.need
		-- The tile shows have and need, so the need gets lines only where it splits: Gear enchants ("Minor Speed 1"),
		-- then the rest, and what the Professions steps to the goal need of it too, per profession.
		local lines, enchantNeed = {}, 0
		for _, use in ipairs(shoppingRow.enchantUses or {}) do
			lines[#lines + 1] = { use.name, use.count }
			enchantNeed = enchantNeed + use.count
		end
		local professionNeed = shoppingRow.professionNeed or 0
		if (enchantNeed > 0 or professionNeed > 0) and shoppingRow.need > enchantNeed then lines[#lines + 1] = { "Need", shoppingRow.need - enchantNeed } end
		if professionNeed > 0 then
			for routeName, needs in pairs(column.reservedByRoute or {}) do
				if needs[shoppingRow.itemID] then lines[#lines + 1] = { routeName .. " plan", needs[shoppingRow.itemID] } end
			end
		end
		-- Where your copies are, only when some are not in the bags.
		if shoppingRow.bank > 0 or shoppingRow.inMail > 0 then
			if shoppingRow.bags > 0 then lines[#lines + 1] = { "In bags", shoppingRow.bags, "textDim" } end
			if shoppingRow.bank > 0 then
				lines[#lines + 1] = { stock.bankSavedAt and ("In bank, " .. Planner.DaysAgoText(stock.bankSavedAt)) or "In bank", shoppingRow.bank, "textDim" }
			end
			if shoppingRow.inMail > 0 then lines[#lines + 1] = { "Bought, in your mail", shoppingRow.inMail, "green" } end
		end
		if professionNeed > 0 then lines[#lines + 1] = { "To buy", shoppingRow.buy } end
		-- The price of one item (a pattern or gear piece is one); the tile has the line's total. A reagent only made has none.
		local isCraft = shoppingRow.section == "craft"
		local vendorPrice, auctionPrice = not isCraft and shoppingRow.vendorPrice, not isCraft and shoppingRow.auctionPrice
		local each = (shoppingRow.isPattern or shoppingRow.isPiece) and "" or Style.Colorize("textDim", " each")
		if shoppingRow.isPattern then count = 1 end
		if vendorPrice then lines[#lines + 1] = { "Vendor", Style.GoldText(vendorPrice) .. each } end
		if auctionPrice then lines[#lines + 1] = { "AH", Style.GoldText(auctionPrice) .. each } end
		if vendorPrice and auctionPrice and auctionPrice > vendorPrice then
			lines[#lines + 1] = { "Vendor saves", Style.GoldText((auctionPrice - vendorPrice) * count), "green" }
		end
		if shoppingRow.isPattern and shoppingRow.patternRecipe.where then lines[#lines + 1] = { shoppingRow.patternRecipe.where, nil, "textDim" } end
		Style.AddTooltipBlock(lines)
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
			if #uses > 1 then columns[3] = { head = "Total" } end
			for _, use in ipairs(uses) do
				rows[#rows + 1] = { icon = Planner.StepIcon(use), name = use.name,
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
		local group = { caption = Style.Caption(area.content, ""), total = Style.Text(area.content, Style.size.caption), tiles = {} }
		group.done = Style.StatusLine(area.content, Style.size.caption)
		column.groups[index] = group
		return group
	end

	-- groups: { key, rows, total, toBuy, inMail, unpriced } each; highlighted: the item ids the button acts on.
	function column.Refresh(info)
		column.stock, column.reservedByRoute = info.stock, info.reservedByRoute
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

		-- The groups: AH, Vendor, Favor, Craft and In your bags, each a caption (with its total where it buys) and a grid of tiles.
		local y, tileIndex = 0, 0
		for groupIndex, shown in ipairs(info.groups) do
			local group = groupAt(groupIndex)
			group.caption:SetText(groupTitles[shown.key]:upper())
			group.caption:ClearAllPoints()
			group.caption:SetPoint("TOPLEFT", 0, -y)
			group.caption:Show()
			local isDone = shown.key ~= "bags" and shown.key ~= "craft" and shown.toBuy == 0
			group.done:Set(isDone and (shown.inMail > 0 and "Bought" or "Done") or nil, "green", "check")
			if isDone then
				group.done:ClearAllPoints()
				group.done:SetPoint("TOPRIGHT", area.content, "TOPLEFT", width, -y + 3)
				group.done:SetWidth(22 + textWidth(measures.caption, group.done.label:GetText()))
			end
			local hasTotal = shown.key ~= "bags" and shown.key ~= "favor" and shown.key ~= "craft" and not isDone
			group.total:SetShown(hasTotal)
			if hasTotal then
				group.total:SetText(Style.GoldText(shown.total) .. (shown.unpriced and Style.Colorize("amber", " · " .. shown.unpriced .. " no price") or ""))
				group.total:ClearAllPoints()
				group.total:SetPoint("TOPRIGHT", area.content, "TOPLEFT", width, -y)
			end
			y = y + 24
			local placed, rowHeight, rowTiles = 0, 0, {}
			local function closeRow()
				for _, tile in ipairs(rowTiles) do tile:SetHeight(rowHeight) end
				y = y + rowHeight
				placed, rowHeight, rowTiles = 0, 0, {}
			end
			-- An "AH +39.60g" button is wider than a tile: the group's tiles widen to the widest one, so buttons never touch.
			local groupTiles, tileWidth = {}, shoppingTileWidth
			for _, shoppingRow in ipairs(shown.rows) do
				tileIndex = tileIndex + 1
				local tile = column.tiles[tileIndex] or createShoppingTile(area.content, column)
				column.tiles[tileIndex] = tile
				tile.shownHeight = fillShoppingTile(tile, shoppingRow, shoppingRow.itemID and info.highlighted[shoppingRow.itemID] or false)
				if tile.ahButton:IsShown() then tileWidth = math.max(tileWidth, tile.ahButton:GetWidth() + 6) end
				groupTiles[#groupTiles + 1] = tile
			end
			local groupColumns = math.max(1, math.floor(width / tileWidth))
			for _, tile in ipairs(groupTiles) do
				if placed == groupColumns then closeRow() end
				tile:SetWidth(tileWidth)
				tile:ClearAllPoints()
				tile:SetPoint("TOPLEFT", placed * tileWidth, -y)
				tile:Show()
				rowTiles[#rowTiles + 1] = tile
				rowHeight = math.max(rowHeight, tile.shownHeight)
				placed = placed + 1
			end
			if placed > 0 then closeRow() end
			y = y + 12
		end
		for index = #info.groups + 1, #column.groups do
			local group = column.groups[index]
			group.caption:Hide()
			group.total:Hide()
			group.done:Hide()
		end
		for index = tileIndex + 1, #column.tiles do column.tiles[index]:Hide() end
		-- A redraw under the mouse: the rings of the tile still hovered come back.
		local hoveredTile = column.hoveredTile
		if hoveredTile and hoveredTile:IsShown() then column.ShowTileLinks(hoveredTile, true) end
		column.tilesHeight = y
		if column.host then area:SetHeight(y + 1) end
		area:SetContentHeight(y)
	end

	-- The list from its rows (Planner.PriceShoppingRows) and the button's state, for both tabs: the groups, the total to
	-- buy (red above your gold on your own plan) and the tiles the button acts on. info: stock, cardWidth, isOwnPlan,
	-- emptyTitle, titleTooltipTitle, titleTooltip, crafts, onCraftLimit, reservedByRoute.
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
		local highlighted = {}
		if barState and barState.mode == "ah" and barState.purchase then highlighted[barState.purchase.itemID] = true end
		if barState and barState.mode == "learn" then highlighted[barState.itemID] = true end
		if barState and barState.mode == "craft" and barState.craftItemID then highlighted[barState.craftItemID] = true end
		if barState and barState.mode == "vendor" then
			for _, offer in ipairs(barState.offers) do highlighted[offer.itemID] = true end
		end
		column.Refresh({ stock = info.stock, cardWidth = info.cardWidth, groups = groups, highlighted = highlighted,
			titleText = titleText, isMoneyTitle = isMoneyTitle, titleTooltipTitle = info.titleTooltipTitle, titleTooltip = info.titleTooltip,
			crafts = info.crafts, onCraftLimit = info.onCraftLimit, reservedByRoute = info.reservedByRoute })
		column.RefreshFooter(barState, info.cardWidth - 32)
	end

	function column.RefreshFooter(state, width) footer.Refresh(state, column.footerWidth or width, column.stock) end
	-- A wide card: the button column stands on the right of the tiles, footerWidth wide, instead of under them.
	function column.SetFooterBeside(footerWidth)
		column.footerWidth = footerWidth
		footer:ClearAllPoints()
		footer:SetPoint("BOTTOMRIGHT", -16, 16)
		footer:SetWidth(footerWidth)
		area:ClearAllPoints()
		area:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
		area:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -(16 + footerWidth + 24), 16)
	end
	return column
end
