-- The shopping list on the Cooldowns tab: what your AH character buys for the crafters (CooldownSupply.lua), and the
-- letters it can send. One gold button buys the next item.

local _, Planner = ...
local Style = Planner.Style

local headHeight, captionHeight, footerHeight, rowHeight, rowPadding = 40, 32, 46, 45, 8
local itemIconSize, stackIconSize, classIconSize = 29, 25, 26
local buyWidth = 330

-- Shaman blue and warlock purple are too dark for a name on a card.
local nameColors = { SHAMAN = { r = 0.353, g = 0.647, b = 0.969 }, WARLOCK = { r = 0.612, g = 0.616, b = 0.957 } }
local function setNameColor(fontString, classFile)
	local classColor = nameColors[classFile] or RAID_CLASS_COLORS[classFile]
	if classColor then fontString:SetTextColor(classColor.r, classColor.g, classColor.b) else Style.SetTextColor(fontString, "textDim") end
end

local function itemName(item)
	local name = C_Item.GetItemInfo(item.itemID)
	if not name then Planner.RequestItemData(item.itemID) end
	return name or item.name
end

local function showItemTooltip(owner, itemID, blockRows)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(itemID)
	if blockRows then Style.AddTooltipBlock(blockRows) else GameTooltip:Show() end
end

-- An item to buy: its icon, name and count, what the rest costs at the right. The next one to buy at AH has a gold frame.
local function fillItemRow(row, data)
	if not row.icon then
		row.line = Style.Hairline(row, 0.12)
		row.line:SetPoint("TOPLEFT")
		row.line:SetPoint("TOPRIGHT")
		row.frame = Style.RoundedBorder(row, Style.radius.control, "gold", 0)
		row.icon = Style.Icon(row, itemIconSize)
		row.icon:SetPoint("LEFT", rowPadding, 0)
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 12, 5)
		row.count = Style.Text(row, Style.size.caption, "textDim")
		row.count:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
		row.price = Style.Text(row, Style.size.body)
		row.price:SetPoint("RIGHT", -rowPadding, 0)
		row:EnableMouse(true)
		row:SetScript("OnEnter", function(self)
			-- One of your crafts to sell is for nobody.
			local blockRows = self.item.owners and { { "FOR", nil, "gold" } } or nil
			for _, owner in ipairs(self.item.owners or {}) do blockRows[#blockRows + 1] = { owner.name, tostring(owner.count) } end
			showItemTooltip(self, self.item.itemID, blockRows)
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(row, function(self) return self.item.itemID end)
	end
	local item = data.item
	row.item = item
	row.line:SetShown(data.hasLine)
	row.frame:SetColor("gold", data.isNext and 1 or 0)
	row.icon:SetIcon(C_Item.GetItemIconByID(item.itemID))
	row.name:SetText(itemName(item))
	-- A craft to sell (Planner.CooldownRoundStep).
	if item.postCount then
		local count = item.postPrice and item.postCount or item.ahShare
		row.count:SetText(count .. (item.ahCount > 0 and "   " .. item.ahCount .. " at AH" or "") .. (item.isFailed and Style.Colorize("amber", "   Not posted") or ""))
		row.price:SetText(item.isPending and Style.Colorize("textDim", "Posting") or item.postPrice and Style.GoldText(item.postPrice * item.postCount) or Style.Colorize("textDim", "No price yet"))
		return
	end
	local isShort = item.listed ~= nil and item.listed < item.buy
	row.count:SetText(item.have .. "/" .. item.need .. (item.isVendor and "   from a vendor" or isShort and item.listed > 0 and Style.Colorize("amber", "   " .. item.listed .. " at AH") or ""))
	local priceText = item.total and Style.GoldText(item.total) or Style.Colorize("amber", "No price")
	row.price:SetText(isShort and item.listed == 0 and Style.Colorize("amber", "None at AH") or priceText)
end

Planner.FillCooldownItemRow, Planner.SetNameColor = fillItemRow, setNameColor

-- A letter to send: whose, and its items at the right.
local function fillLetterRow(row, data)
	if not row.classRing then
		row.line = Style.Hairline(row, 0.12)
		row.line:SetPoint("TOPLEFT")
		row.line:SetPoint("TOPRIGHT")
		row.classRing = Planner.CreateClassIcon(row, classIconSize)
		row.classRing:SetPoint("LEFT", rowPadding, 0)
		row.name = Style.Text(row, Style.size.body, "text", true)
		row.name:SetPoint("LEFT", rowPadding + classIconSize + 10, 0)
		row.stacks = {}
	end
	local letter = data.letter
	row.line:SetShown(data.hasLine)
	row.classRing:SetClass(letter.classFile)
	row.name:SetText(letter.name)
	setNameColor(row.name, letter.classFile)
	for index, item in ipairs(letter.items) do
		local stack = row.stacks[index]
		if not stack then
			stack = Style.Icon(row, stackIconSize)
			stack:EnableMouse(true)
			stack:SetScript("OnEnter", function(self) showItemTooltip(self, self.itemID) end)
			stack:SetScript("OnLeave", function() GameTooltip:Hide() end)
			Planner.SearchItemOnRightClick(stack)
			stack.count = Style.Text(stack, Style.size.caption, "text", true)
			stack.count:SetPoint("LEFT", stack, "RIGHT", 5, 0)
			row.stacks[index] = stack
		end
		stack.itemID = item.itemID
		stack:SetIcon(C_Item.GetItemIconByID(item.itemID))
		stack.count:SetText(item.count)
		stack:Show()
	end
	for index = #letter.items + 1, #row.stacks do row.stacks[index]:Hide() end
	local right = rowPadding
	for index = #letter.items, 1, -1 do
		local stack = row.stacks[index]
		right = right + Style.StringWidth(stack.count, stack.count:GetText()) + 5 + stackIconSize
		stack:ClearAllPoints()
		stack:SetPoint("LEFT", row, "RIGHT", -right, 0)
		right = right + 14
	end
end

local function createList(parent, fill)
	local area = CreateFrame("Frame", nil, parent)
	area:SetPoint("TOPLEFT", 0, -(headHeight + captionHeight))
	area:SetPoint("BOTTOMRIGHT", 0, footerHeight)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(rowHeight)
	view:SetElementInitializer("Frame", fill)
	area.list = Style.ScrollList(area, view)
	function area:Fill(rows, keys)
		Style.ShowListData(self.list, table.concat(keys, ";"), rows, function() return CreateDataProvider(rows) end, fill)
	end
	return area
end

-- Who buys: a click opens a menu of every character.
local function createPicker(parent)
	local picker = CreateFrame("Button", nil, parent)
	picker:SetHeight(32)
	Style.AddHighlight(picker, 0.06)
	picker.classRing = Planner.CreateClassIcon(picker, classIconSize)
	picker.classRing:SetPoint("LEFT", rowPadding, 0)
	picker.name = Style.Text(picker, Style.size.body, "text", true)
	picker.name:SetPoint("LEFT", rowPadding + classIconSize + 10, 0)
	picker.name.mayShorten = true
	picker.chevron = Style.Glyph(picker, "chevron", 12, "textDim")
	picker.chevron:SetPoint("RIGHT", -6, 0)
	Style.AttachMenu(picker, function(menu)
		local pickedGUID = Planner.AuctionCharacterGUID()
		menu:AddCaption("AH character")
		for _, character in ipairs(Planner.AccountCharacters()) do
			local classFile = character.isYou and select(2, UnitClass("player")) or character.record.class
			menu:AddRadio(character.isYou and Planner.PlayerFullName() or Planner.CharacterName(character.record), character.guid == pickedGUID,
				function() Planner.SetAuctionCharacter(character.guid) end, { atlas = Planner.ClassAtlas(classFile) })
		end
	end, "TOPLEFT", "BOTTOMLEFT", -4)
	Style.SetTooltip(picker, function(self) return "AH character: " .. self.fullName, "Buys the reagents and mails them to the crafters." end)
	function picker:Fill(maxWidth)
		local guid = Planner.AuctionCharacterGUID()
		local record = FikaPlannerDB.characters[guid]
		local classFile = guid == UnitGUID("player") and select(2, UnitClass("player")) or record.class
		self.fullName = Planner.AuctionCharacterName()
		self.classRing:SetClass(classFile)
		setNameColor(self.name, classFile)
		self.name:SetWidth(0)
		self.name:SetText(self.fullName)
		local otherWidth = rowPadding + classIconSize + 10 + 10 + 12 + 6
		local nameWidth = math.ceil(self.name:GetStringWidth())
		if nameWidth > maxWidth - otherWidth then
			nameWidth = maxWidth - otherWidth
			self.name:SetWidth(nameWidth)
		end
		self:SetWidth(nameWidth + otherWidth)
	end
	return picker
end

-- The Buy of the shopping list, also the cooldown pop-up's: what a click buys, held still under the mouse. Returns the item it
-- can buy now, or nil.
function Planner.FillCooldownBuy(buyButton, supply, nextItem, reason)
	local state = { mode = "ah" }
	local isBuyer = supply.buyerGUID == UnitGUID("player")
	if not isBuyer then
		state.blocker, state.blockerText = Planner.AuctionCharacterName() .. " buys for the crafters", "Log in there, or pick this character at the top of this card."
	else
		state.blocker = Planner.BuyBlocker() or reason
	end
	local shownItem = nextItem or supply.items[1]
	local count = nextItem and nextItem.buyNow or shownItem.buy
	state.purchase = { itemID = shownItem.itemID, name = itemName(shownItem), count = count, shownTotal = Planner.AuctionCost(shownItem.itemID, count),
		bagsVersion = Planner.bagsVersion }
	state.isEnabled = state.blocker == nil
	state = Planner.HoldBuyTarget(buyButton, state)
	buyButton.request, buyButton.blocker, buyButton.blockerText = state.purchase, state.blocker, state.blockerText
	buyButton:SetLabel("Buy " .. state.purchase.count .. " " .. state.purchase.name,
		state.purchase.shownTotal and Style.GoldText(state.purchase.shownTotal, "plain") or nil)
	buyButton:SetEnabled(state.isEnabled)
	return isBuyer and Planner.isAuctionHouseOpen and state.isEnabled and state.purchase.itemID or nil
end

function Planner.CreateCooldownShopping(parent)
	local shopping = CreateFrame("Frame", nil, parent)
	local picker = createPicker(shopping)
	picker:SetPoint("TOPLEFT", 0, 2)
	-- At the head's right: when the prices were last read, and a click that reads them now.
	local refreshButton = Style.GlyphButton(shopping, "reset", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		if Planner.StartCooldownScan() then Planner.RefreshWindow() end
	end)
	refreshButton:SetPoint("RIGHT", shopping, "TOPRIGHT", 0, -14)
	if refreshButton.SetMotionScriptsWhileDisabled then refreshButton:SetMotionScriptsWhileDisabled(true) end
	Style.SetTooltip(refreshButton, function() return "Refresh AH prices", "At AH this tab refreshes them by itself every 5 minutes." end)
	local updatedLabel = Style.Text(shopping, Style.size.caption, "textDim")
	local headLine = Style.Hairline(shopping, 0.12)
	headLine:SetPoint("TOPLEFT", 0, -headHeight)
	headLine:SetPoint("TOPRIGHT", 0, -headHeight)
	local caption = Style.Caption(shopping, "Buy at AH")
	caption:SetPoint("LEFT", shopping, "TOPLEFT", rowPadding, -(headHeight + captionHeight / 2))
	local total = Style.Text(shopping, Style.size.title, "text", true)
	total:SetPoint("RIGHT", shopping, "TOPRIGHT", -rowPadding, -(headHeight + captionHeight / 2))
	local emptyText = Style.Text(shopping, Style.size.body, "textDim")
	emptyText:SetPoint("TOPLEFT", rowPadding, -(headHeight + 16))
	emptyText:SetText("Nothing to buy.")
	local itemArea, letterArea = createList(shopping, fillItemRow), createList(shopping, fillLetterRow)
	-- Off while there is something to buy: the letters show by themselves only when nothing is.
	local isLettersPicked = false
	shopping:SetScript("OnHide", function() isLettersPicked = false end)
	local switch = Style.Button(shopping, "Send", "quiet", function()
		isLettersPicked = not isLettersPicked
		Planner.RefreshWindow()
	end)
	local buyButton = Style.Button(shopping, "Buy", "primary", function(self) Planner.StartPurchase(self.request) end, nil, 36)
	buyButton:SetPoint("BOTTOMRIGHT")
	Style.SetTooltip(buyButton, function(self) return self.blocker, self.blockerText end)
	Planner.HoldWhileHovered(buyButton)
	switch:SetPoint("BOTTOMLEFT", 0, 2)
	shopping.picker, shopping.itemArea, shopping.letterArea, shopping.switch, shopping.buyButton, shopping.total, shopping.refreshButton, shopping.updatedLabel = picker, itemArea, letterArea, switch, buyButton, total,
		refreshButton, updatedLabel

	function shopping:Fill(supply, width, height)
		self:SetSize(width, height)
		picker:Fill(width - 220)

		local hasItems, hasLetters = #supply.items > 0, #supply.letters > 0
		if not hasLetters then isLettersPicked = false end
		local isLetters = hasLetters and (isLettersPicked or not hasItems)
		local nextItem, totalCopper, reason = Planner.CooldownBuyStep(supply)
		caption:SetShown(hasItems or hasLetters)
		caption:SetText(isLetters and "SEND" or "BUY AT AH")
		emptyText:SetShown(not (hasItems or hasLetters))
		local lettersText = #supply.letters == 1 and "1 mail" or #supply.letters .. " mails"
		total:SetText(isLetters and lettersText or hasItems and totalCopper and Style.GoldText(totalCopper) or "")
		Planner.RefreshCooldownPrices()
		-- No Buy before the visit's prices are read: they can pick another craft.
		local canBuy = hasItems and (not Planner.isAuctionHouseOpen or Planner.AreCooldownPricesRead())
		buyButton:SetShown(canBuy)
		local nextItemID = canBuy and Planner.FillCooldownBuy(buyButton, supply, nextItem, reason) or nil
		buyButton:SetWidth(math.max(buyWidth, buyButton:GetWidth()))
		switch:SetShown(hasItems and hasLetters)
		if hasItems and hasLetters then switch:SetLabel(isLetters and "Shopping list" or "Send", not isLetters and lettersText or nil) end
		local answered, searched = Planner.CooldownScanProgress()
		local pricesAt = Planner.CooldownPricesAt()
		refreshButton:SetShown(Planner.isAuctionHouseOpen or false)
		refreshButton:SetEnabled(answered == nil and not InCombatLockdown())
		updatedLabel:SetText(answered and ("Reading prices " .. answered .. " / " .. searched) or hasItems and not canBuy and "Reading prices" or pricesAt and "Updated " .. Planner.PeopleAgoText(pricesAt) or "")
		updatedLabel:ClearAllPoints()
		updatedLabel:SetPoint("RIGHT", self, "TOPRIGHT", refreshButton:IsShown() and -32 or -rowPadding, -14)

		itemArea:SetShown(hasItems and not isLetters)
		letterArea:SetShown(isLetters)
		local rows, keys = {}, {}
		if isLetters then
			for index, letter in ipairs(supply.letters) do rows[index], keys[index] = { letter = letter, hasLine = index > 1 }, letter.guid end
			letterArea:Fill(rows, keys)
		elseif hasItems then
			for index, item in ipairs(supply.items) do
				local isNext, isAfterNext = item.itemID == nextItemID, index > 1 and supply.items[index - 1].itemID == nextItemID
				rows[index], keys[index] = { item = item, isNext = isNext, hasLine = index > 1 and not isNext and not isAfterNext }, item.itemID
			end
			itemArea:Fill(rows, keys)
		end
		-- What AH has of each, once a visit, after the visit's prices: they can pick another craft, and an item with a search
		-- of its own waiting would hold the scan open.
		if canBuy and supply.buyerGUID == UnitGUID("player") and Planner.isAuctionHouseOpen then
			local itemIDs = {}
			for index, item in ipairs(supply.items) do itemIDs[index] = item.itemID end
			Planner.CheckListings(itemIDs)
		end
	end
	return shopping
end
