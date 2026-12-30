-- The cooldown pop-up: which crafts are ready on any character, at login and when one ends, and the round's next step where you
-- stand (CooldownRound.lua), with one gold button. Also one chat line per end, the count on the minimap button and Cooldowns
-- tab, and "Refill" while resting. Small, both wait in Fika's bar. Nothing shows or hides in combat.

local _, Planner = ...
local Style = Planner.Style
local toast
-- Notices: the header, then a card from this offset; the cooldown pop-up has its button between them.
local cardTop = 48
local buttonHeight = 38
local rowHeight, rowInset, rowPadding, wellButtonHeight = 50, 8, 8, 28
local classIconSize, craftIconSize, stackIconSize, stackGap = 26, 31, 28, 14
local isLoggedIn = false
-- Asked for in combat (the login, the ready button): shown at the first check after it.
local isToastAsked = false
-- The logged-in character's own ready cooldowns, for the ready buttons.
local ownReadyCooldowns = {}
-- A place the pop-up can help at opened while it was closed: it comes back once this visit when there is a click to do
-- there. Planner.RequestRefresh reads it.
Planner.isReadyReturnDue = false
-- The pop-up came by itself for a place, not for a ready craft.
local isForPlace = false
-- It was small when it came for a place, and gets small again after it.
local isSmallAfterPlace = false
-- The cooldown end the one waiting timer is for, so a check never starts a second timer for the same end.
local timerEndTime

function Planner.IsReadyToastSmall() return toast ~= nil and toast.isSmall end

-- Planner.RequestRefresh keeps it up to date: open, or small and to go when its place has nothing left to do.
function Planner.IsReadyToastFollowed()
	return Planner.isReadyToastShown or isForPlace and Planner.IsReadyToastSmall()
end

-- A drag on a part of the pop-up that takes the mouse moves the pop-up.
local function passDrag(part)
	part:RegisterForDrag("LeftButton")
	part:SetScript("OnDragStart", function() toast:GetScript("OnDragStart")(toast) end)
	part:SetScript("OnDragStop", function() toast:GetScript("OnDragStop")(toast) end)
end

-- An item or spell icon with its game tooltip; right-click searches it at AH.
local function createGameIcon(parent, size)
	local icon = Style.Icon(parent, size)
	icon:EnableMouse(true)
	icon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if self.itemID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:SetSpellByID(self.spellID) end
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(icon)
	passDrag(icon)
	return icon
end

-- An item with its count on the corner.
local function createStack(row)
	local stack = createGameIcon(row, stackIconSize)
	stack.badge = CreateFrame("Frame", nil, stack)
	stack.badge:SetHeight(18)
	stack.badge:SetPoint("BOTTOMRIGHT", 6, -6)
	stack.badge:SetFrameLevel(stack:GetFrameLevel() + 2)
	Style.RoundedFill(stack.badge, Style.radius.box):SetColor("panel3", 1)
	stack.count = Style.Text(stack.badge, Style.size.caption, "text", true)
	stack.count:SetPoint("CENTER")
	function stack:Fill(item)
		self.itemID = item.itemID
		self:SetIcon(C_Item.GetItemIconByID(item.itemID))
		self.count:SetText(item.count)
		self.badge:SetWidth(math.max(18, math.ceil(self.count:GetStringWidth()) + 8))
	end
	return stack
end

-- The line above a row and the gold frame of the next one.
local function addRowFrame(row)
	row.line = Style.Hairline(row, 0.12)
	row.line:SetPoint("TOPLEFT")
	row.line:SetPoint("TOPRIGHT")
	row.frame = Style.RoundedBorder(row, Style.radius.control, "gold", 0)
end

local rowWidth = Style.noticeWidth - 32 - 2 * rowInset

-- Puts icons at the right of a row's name, or in lines under it when they do not fit beside it. Returns the row's height.
local function placeIcons(row, icons, iconSize, nameLeft, nameWidth)
	-- The last icon's badge reaches past it.
	local right = rowPadding + 6
	local width = #icons * (iconSize + stackGap) - stackGap
	local room = rowWidth - nameLeft - right
	if nameWidth + 12 + width <= room then
		for index, icon in ipairs(icons) do
			icon:ClearAllPoints()
			icon:SetPoint("RIGHT", row, "TOPRIGHT", -(right + (#icons - index) * (iconSize + stackGap)), -rowHeight / 2)
		end
		return rowHeight
	end
	local perLine = math.floor((room + stackGap) / (iconSize + stackGap))
	for index, icon in ipairs(icons) do
		local line, place = math.floor((index - 1) / perLine), (index - 1) % perLine
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", nameLeft + place * (iconSize + stackGap), -(rowHeight - 6 + line * (iconSize + 10)))
	end
	return rowHeight - 6 + math.ceil(#icons / perLine) * (iconSize + 10) + 6
end

-- A character: its class icon (an envelope for a sender that is none of yours), its name, and a letter's items or its
-- ready crafts.
local function createCharacterRow()
	local row = CreateFrame("Frame", nil, toast.card)
	addRowFrame(row)
	row.classRing = Planner.CreateClassIcon(row, classIconSize)
	row.classRing:SetPoint("LEFT", row, "TOPLEFT", rowPadding, -rowHeight / 2)
	row.envelope = Style.Glyph(row, "mail", 16, "textDim")
	row.envelope:SetPoint("CENTER", row, "TOPLEFT", rowPadding + classIconSize / 2, -rowHeight / 2)
	row.name = Style.Text(row, Style.size.body, "text", true)
	row.name:SetPoint("LEFT", row, "TOPLEFT", rowPadding + classIconSize + 10, -rowHeight / 2)
	row.stacks = Planner.Chart.NewPool(function() return createStack(row) end)
	-- A click on another character's ready craft opens Cooldowns.
	row.crafts = Planner.Chart.NewPool(function()
		local craft = Planner.CreateReadyCraft(row, function() Planner.ShowCooldowns() end)
		passDrag(craft)
		return craft
	end)
	function row:Fill(name, classFile, items, entries)
		self.classRing:SetShown(classFile ~= nil)
		self.classRing:SetClass(classFile)
		self.envelope:SetShown(classFile == nil)
		self.name:SetText(name)
		if classFile then Planner.SetNameColor(self.name, classFile) else Style.SetTextColor(self.name, "text") end
		local icons, iconSize = {}, stackIconSize
		for _, item in ipairs(items or {}) do
			local stack = self.stacks:Take()
			stack:Fill(item)
			icons[#icons + 1] = stack
		end
		self.stacks:Finish()
		for _, entry in ipairs(entries or {}) do
			local craft = self.crafts:Take()
			craft:Fill(entry, stackIconSize)
			icons[#icons + 1], iconSize = craft, craft:GetWidth()
		end
		self.crafts:Finish()
		return placeIcons(self, icons, iconSize, rowPadding + classIconSize + 10, math.ceil(self.name:GetStringWidth()))
	end
	return row
end

-- Your own ready craft: its icon, name and reagents; under them where to get what is missing, or the closest moonwell. A click
-- makes it the next one.
local function createCraftRow()
	local row = CreateFrame("Button", nil, toast.card)
	addRowFrame(row)
	Style.AddHighlight(row, 0.04)
	passDrag(row)
	row.ring = CreateFrame("Frame", nil, row)
	row.ring:SetSize(craftIconSize + 4, craftIconSize + 4)
	row.ring:SetPoint("LEFT", row, "TOPLEFT", rowPadding - 2, -rowHeight / 2)
	row.ring.fill = Style.RoundedFill(row.ring, Style.radius.box)
	row.craftIcon = createGameIcon(row.ring, craftIconSize)
	row.craftIcon:SetPoint("CENTER")
	row.craftName = Style.Text(row, Style.size.body)
	row.craftName:SetPoint("LEFT", row, "TOPLEFT", rowPadding + craftIconSize + 12, -rowHeight / 2)
	row.stacks = Planner.Chart.NewPool(function() return createStack(row) end)
	row.stepText = Style.Wrap(Style.Text(row, Style.size.body, "amber"))
	row.stepText:SetJustifyH("LEFT")
	row.wellButton = Style.PinButton(row, function(self) Planner.PinPlace(self.well) end)
	Style.SetTooltip(row.wellButton, function(self) return self.well.zone .. " " .. self.well.x .. ", " .. self.well.y, "Stand in the water" end)
	row:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		toast.pickedKey = self.trackedKey
		Planner.CheckReadyCooldowns()
	end)
	return row
end

-- Casting a spell or using an item is protected: a secure button over the pop-up's button, like the craft notice's. Made the
-- first time it is needed.
local function createSecureButton(button)
	button.secure = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	button.secure:RegisterForClicks("AnyUp", "AnyDown")
	button.secure:Hide()
	Planner.secureButtons[button.secure] = button
	for _, scriptName in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		button.secure:SetScript(scriptName, function() button:GetScript(scriptName)(button) end)
	end
end

-- Puts the secure button over the button for a spell or item, else clears and hides it. Craft gets the button that leaves a
-- druid form.
local function setSecureAction(button, action)
	Planner.SetLeaveForm(button, action ~= nil and action.isCraft == true)
	local isSecure = action and (action.spell or action.item) and true or false
	if not (isSecure or button.secure) then return end
	if not button.secure then createSecureButton(button) end
	button.secure:SetAttribute("type", isSecure and (action.spell and "spell" or "item") or nil)
	button.secure:SetAttribute("spell", isSecure and action.spell or nil)
	button.secure:SetAttribute("item", isSecure and action.item or nil)
	button.secure:SetParent(isSecure and button or UIParent)
	button.secure:ClearAllPoints()
	if isSecure then button.secure:SetAllPoints() end
	button.secure:SetShown(isSecure)
end

-- "Buy 1 Thorium Bar and 1 Arcane Crystal at AH"; "Buy 4 items at AH" past 3.
local function stepsText(verb, steps, countOf, placeText)
	local entries = {}
	for _, step in ipairs(steps) do entries[#entries + 1] = { count = countOf(step), name = step.name } end
	return verb .. " " .. Planner.AllItemsText(entries) .. " " .. placeText
end

-- What a ready craft still misses: Buy at the open AH, one item a click; else where to go, in amber: buy at AH, then the mail,
-- then the bank, then your AH character. Nil when the bags hold every reagent. The open mailbox and bank are the round's step.
local function reagentAction(guide)
	local shortSteps = {}
	for _, step in ipairs(guide.steps) do
		if step.kind == "item" and not step.isDone then
			-- A bind-on-pickup tool cannot be bought or taken: nothing to click.
			if step.isBoundTool and step.where == "none" then return { line = "No " .. step.name } end
			shortSteps[#shortSteps + 1] = step
		end
	end
	if #shortSteps == 0 then return nil end
	local inMail, inBank, toBuy, toSend = {}, {}, {}, {}
	for _, step in ipairs(shortSteps) do
		if step.inMail > 0 then inMail[#inMail + 1] = step end
		if step.inBank > 0 then inBank[#inBank + 1] = step end
		if step.buyCount then toBuy[#toBuy + 1] = step end
		if step.where == "toSend" then toSend[#toSend + 1] = step end
	end
	if #toBuy > 0 then
		local line = stepsText("Buy", toBuy, function(step) return step.buyCount end, "at AH")
		if not Planner.isAuctionHouseOpen then return { line = line } end
		for _, step in ipairs(toBuy) do
			-- One reagent AH has not enough of: the others alone make no craft.
			local listed = Planner.ListedCount(step.itemID)
			if listed and listed < step.buyCount then return { line = "AH has too few: " .. step.name } end
		end
		local step, buyItemIDs = toBuy[1], {}
		for index, bought in ipairs(toBuy) do buyItemIDs[index] = bought.itemID end
		return { buyItemIDs = buyItemIDs, label = "Buy " .. step.buyCount .. " " .. step.name, price = step.price, line = line, isHere = true, blocker = Planner.BuyBlocker(),
			purchase = { itemID = step.itemID, name = step.name, count = step.buyCount, shownTotal = step.price, bagsVersion = Planner.bagsVersion } }
	end
	local function missing(step) return step.need - step.inBags end
	if #inMail > 0 then return { line = stepsText("Get", inMail, function(step) return math.min(missing(step), step.inMail) end, "from the mail") } end
	if #inBank > 0 then return { line = stepsText("Take", inBank, function(step) return math.min(missing(step), step.inBank) end, "from the bank") } end
	return { line = stepsText("Get", toSend, missing, "from " .. Planner.AuctionCharacterName()) }
end

-- The guide of your own ready craft, or nil for a spell without reagents.
local function ownGuide(cooldown)
	local tracked = cooldown.tracked
	return (tracked.profession or tracked.itemID) and Planner.CooldownGuide(cooldown.character, tracked, nil, time()) or nil
end

-- What your own ready row does: cast the spell, use the item, or for a profession craft the known one to make
-- (Planner.CooldownGuide): what it misses, then Craft in its profession window or Open <profession>. label: the button's,
-- none when there is nothing to click here. Nil when there is nothing to show (no known recipe).
local function readyAction(cooldown, guide)
	local tracked = cooldown.tracked
	if not guide then return { label = "Cast", spell = tracked.spellIDs[1], isHere = true } end
	if tracked.itemID then return reagentAction(guide) or { label = "Use", item = "item:" .. tracked.itemID, isHere = true } end
	local skillLine = Planner.ProfessionSkillLine(tracked.profession)
	if not (guide.craftSpellID and skillLine and C_TradeSkillUI.OpenTradeSkill) then return nil end
	local action = reagentAction(guide)
	if not action then
		local isOpen = Planner.OpenProfessionSkillLine() == skillLine
		action = { label = isOpen and "Craft" or ("Open " .. tracked.profession), spellID = guide.craftSpellID, skillLine = skillLine,
			professionName = tracked.profession, isCraft = isOpen, needsMoonwell = tracked.needsMoonwell }
	end
	action.itemID, action.craftName = guide.craftItemID, guide.craftName
	return action
end

-- Your own ready crafts: { cooldown, guide, action } each.
local function ownCrafts(ownCooldowns)
	local crafts = {}
	for index, cooldown in ipairs(ownCooldowns) do
		local guide = ownGuide(cooldown)
		crafts[index] = { cooldown = cooldown, guide = guide, action = readyAction(cooldown, guide) }
	end
	return crafts
end

local function guidesOf(crafts)
	local guides = {}
	for _, craft in ipairs(crafts) do guides[#guides + 1] = craft.guide end
	return guides
end

-- The craft the button is for: the one you clicked, else one with its profession window open, else one that can be used or
-- bought for here, else one to open its window for, a moonwell's last.
local function nextCraft(crafts)
	local best, bestRank
	for _, craft in ipairs(crafts) do
		local action = craft.action
		if action and action.label then
			local rank = craft.cooldown.tracked.key == toast.pickedKey and 0 or action.isCraft and 1 or action.isHere and 2 or action.needsMoonwell and 4 or 3
			if not best or rank < bestRank then best, bestRank = craft, rank end
		end
	end
	return best
end

local function createToast()
	toast = CreateFrame("Frame", "ForeverPlannerReadyToast", UIParent)
	toast:SetFrameStrata("DIALOG")
	toast:SetWidth(Style.noticeWidth)
	toast:Hide()
	-- Planner.RequestRefresh redraws the shown toast on the reasons its step reads.
	toast:SetScript("OnShow", function()
		Planner.isReadyToastShown, Planner.isReadyReturnDue = true, false
		Planner.RefreshReadyButtons()
	end)
	toast:SetScript("OnHide", function()
		Planner.isReadyToastShown, toast.pickedKey = false, nil
		Planner.RefreshReadyButtons()
	end)
	Fika.AddNotice(toast)
	Fika.AddToBar(toast, "Cooldowns", function() Planner.CheckReadyCooldowns(true) end, function() isForPlace, isSmallAfterPlace = false, false end)
	Style.Notice(toast)
	toast.card = Style.Card(toast)
	toast.card:SetPoint("TOPLEFT", 16, -(cardTop + buttonHeight + 12))
	toast.card:SetPoint("TOPRIGHT", -16, -(cardTop + buttonHeight + 12))
	toast.title = Style.NoticeHeader(toast)
	-- The one button: the next click of the round, always in this spot.
	toast.button = Style.Button(toast, "Open Cooldowns", "primary", function(self)
		if InCombatLockdown() then return end
		if self.request then
			Planner.StartPurchase(self.request)
		elseif self.step then
			Planner.DoCooldownRoundStep(self.step, self.guides)
		elseif self.action then
			local action = self.action
			if not action.skillLine then return end
			if Planner.OpenProfessionSkillLine() == action.skillLine then
				C_TradeSkillUI.CraftRecipe(action.spellID, 1)
			else
				Planner.PickGoldCraft(action.professionName, action.spellID)
				C_TradeSkillUI.OpenTradeSkill(action.skillLine)
			end
		else
			-- Your own ready craft still needs its row.
			if #ownReadyCooldowns == 0 then toast:MakeSmall() end
			Planner.ShowCooldowns()
		end
	end, nil, buttonHeight)
	toast.button:SetPoint("TOPLEFT", 16, -cardTop)
	toast.button:SetPoint("TOPRIGHT", -16, -cardTop)
	Style.SetTooltip(toast.button, function(self) return self.blocker, self.blockerText end)
	Planner.HoldWhileHovered(toast.button)
	toast.craftRows = Planner.Chart.NewPool(createCraftRow)
	toast.characterRows = Planner.Chart.NewPool(createCharacterRow)
	toast.itemRows = Planner.Chart.NewPool(function()
		local row = CreateFrame("Frame", nil, toast.card)
		passDrag(row)
		return row
	end)
	toast.readyCaption = Style.Caption(toast.card, "Ready on other characters")
	toast.readyLine = Style.Hairline(toast.card, 0.12)
	toast.totalLabel = Style.Text(toast.card, Style.size.body)
	toast.totalLabel:SetText("Total")
	toast.total = Style.Text(toast.card, Style.size.body, "text", true)
	toast.totalLine = Style.Hairline(toast.card, 0.12)
end

-- The other characters with something ready, for the READY part: { name, classFile, entries }. Worked out again only when a
-- cooldown, a price or what your AH character has for them (a new saved table then) changed, not for every bag change.
local readyCache = {}
local function readyCharacters(readyCooldowns)
	local parts = { Planner.priceVersion, Planner.priceSearchCount, Planner.planVersion, Planner.itemDataVersion, Planner.AuctionCharacterGUID() }
	for _, cooldown in ipairs(readyCooldowns) do parts[#parts + 1] = cooldown.character.guid .. cooldown.tracked.key .. (cooldown.endTime or "") end
	local key = table.concat(parts, ":")
	if readyCache.key == key and readyCache.saved == FikaPlannerDB.cooldownSupply then return readyCache.characters end
	local characters, seen, clockNow = {}, {}, time()
	local supply = Planner.CooldownSupply(clockNow)
	for _, cooldown in ipairs(readyCooldowns) do
		local character = cooldown.character
		if not character.isYou and not seen[character.guid] then
			seen[character.guid] = true
			local name, entries = Planner.CharacterName(character.record), {}
			for _, place in ipairs(Planner.CooldownPlaces(character, clockNow)) do
				if place.cooldown and place.isReady then
					local entry = { guid = character.guid, name = name, classFile = character.record.class, place = place }
					Planner.AddEntrySupply(entry, supply, clockNow)
					entries[#entries + 1] = entry
				end
			end
			if name ~= "" and entries[1] then characters[#characters + 1] = { name = name, classFile = character.record.class, entries = entries } end
		end
	end
	readyCache = { key = key, saved = FikaPlannerDB.cooldownSupply, characters = characters }
	return characters
end

local function fillCraftRow(row, craft)
	local tracked, action, guide = craft.cooldown.tracked, craft.action, craft.guide
	row.trackedKey = tracked.key
	row.craftIcon.itemID = action and action.itemID or tracked.iconItemID
	row.craftIcon.spellID = not row.craftIcon.itemID and tracked.spellIDs and tracked.spellIDs[1] or nil
	if action and action.itemID then
		local _, _, quality = C_Item.GetItemInfo(action.itemID)
		row.craftIcon:SetIcon(C_Item.GetItemIconByID(action.itemID), quality)
	else
		row.craftIcon:SetIcon(Planner.CooldownIcon(tracked))
	end
	-- Your craft by the item it makes ("Arcanite Bar"), until it loads by the craft ("Transmute: Arcanite"). The load's
	-- "items" reason redraws the pop-up.
	local craftItemName = action and action.itemID and C_Item.GetItemInfo(action.itemID)
	if action and action.itemID and not craftItemName then Planner.RequestItemData(action.itemID) end
	row.craftName:SetText(craftItemName or action and action.craftName or tracked.name)
	local isMissing = not action or action.line ~= nil
	row.ring.fill:SetColor(isMissing and "amber" or "green", 1)
	local icons = {}
	for _, step in ipairs(guide and guide.steps or {}) do
		if step.kind == "item" and step.itemID ~= tracked.toolItemID and step.itemID ~= tracked.itemID then
			local stack = row.stacks:Take()
			stack:Fill({ itemID = step.itemID, count = step.need })
			icons[#icons + 1] = stack
		end
	end
	row.stacks:Finish()
	local nameLeft = rowPadding + craftIconSize + 12
	local height = placeIcons(row, icons, stackIconSize, nameLeft, math.ceil(row.craftName:GetStringWidth()))
	local line = action and action.line or not action and "Recipe not known" or nil
	row.stepText:SetShown(line ~= nil)
	if line then
		row.stepText:ClearAllPoints()
		row.stepText:SetPoint("TOPLEFT", nameLeft, -(height - 10))
		row.stepText:SetWidth(rowWidth - nameLeft - rowPadding)
		row.stepText:SetText(line)
		height = height - 10 + math.ceil(row.stepText:GetStringHeight()) + 10
	end
	local well
	for _, step in ipairs(guide and not line and guide.steps or {}) do
		if step.kind == "moonwell" then well = step.rows[1] and step.rows[1].well end
	end
	row.wellButton:SetShown(well ~= nil)
	if well then
		row.wellButton.well = { name = "Moonwell", zone = well.zone, x = well.x, y = well.y }
		row.wellButton:SetLabel(well.zone .. " moonwell")
		row.wellButton:ClearAllPoints()
		row.wellButton:SetPoint("TOPLEFT", nameLeft, -(height - 12))
		height = height - 12 + wellButtonHeight + 8
	end
	-- With a moonwell under the name the icons stand in the middle of both.
	local middle = well and #icons * (stackIconSize + stackGap) < rowWidth / 3 and height / 2 or rowHeight / 2
	row.ring:SetPoint("LEFT", row, "TOPLEFT", rowPadding - 2, -middle)
	if middle ~= rowHeight / 2 then
		for index, icon in ipairs(icons) do
			icon:SetPoint("RIGHT", row, "TOPRIGHT", -(rowPadding + 6 + (#icons - index) * (stackIconSize + stackGap)), -middle)
		end
	end
	return height
end

-- Fills the button: a Buy (request), a step of the round, your craft's action, or Open Cooldowns. detailText: a price or a count.
local function setButton(label, detailText, blocker, blockerText)
	local button = toast.button
	button:SetLabel(label, detailText)
	button:SetEnabled(blocker == nil)
	button.blocker, button.blockerText = blocker, blockerText
end

-- Your own ready craft first; the first tracked one when it came for a place with none ready.
local function setToastPicture(readyCooldowns)
	local cooldown = ownReadyCooldowns[1] or readyCooldowns[1]
	toast:SetBarPicture(Planner.CooldownIcon(cooldown and cooldown.tracked or Planner.trackedCooldowns[1]))
end

-- The pop-up: the round's step where you stand (step, from Planner.CooldownRoundStep), else what is ready, yours first. The next
-- row has a gold frame. crafts: ownCrafts.
local function showToast(readyCooldowns, crafts, step)
	if not toast then createToast() end
	local button, y, itemIDs = toast.button, rowInset, {}
	local isAfterNext, hasRow = false, false
	button.request, button.step, button.action, button.guides = nil, nil, nil, guidesOf(crafts)
	local function place(row, height, isNext)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", rowInset, -y)
		row:SetSize(rowWidth, height)
		row.line:SetShown(hasRow and not isNext and not isAfterNext)
		row.frame:SetColor("gold", isNext and 1 or 0)
		isAfterNext, hasRow = isNext, true
		y = y + height
	end
	local isBuying, isReading, nextOwn = step ~= nil and step.kind == "buy", step ~= nil and step.kind == "readPrices", nil
	Planner.SetReadyToastPriced(Planner.isAuctionHouseOpen == true and (step ~= nil or #crafts > 0 or Planner.CooldownSupply(time()).isMissingReagents == true))
	if isBuying then
		local nextItemID = Planner.FillCooldownBuy(button, step.supply, step.item)
		for index, item in ipairs(step.supply.items) do
			local row = toast.itemRows:Take()
			Planner.FillCooldownItemRow(row, { item = item, isNext = false })
			place(row, rowHeight, item.itemID == nextItemID)
			itemIDs[index] = item.itemID
		end
	elseif isReading then
		-- No rows: the new prices can pick another craft.
		local answered, searched = Planner.CooldownScanProgress()
		setButton("Reading prices", answered and answered .. " / " .. searched, "Reading prices")
	elseif step and step.kind == "sell" then
		button.step = step
		setButton(step.label, step.price and Style.GoldText(step.price, "plain"), step.blocker)
		for index, craft in ipairs(step.rows) do
			local row = toast.itemRows:Take()
			Planner.FillCooldownItemRow(row, { item = craft, isNext = false })
			place(row, rowHeight, index == 1 and not step.blocker)
		end
	elseif step then
		button.step = step
		-- Off it says why, without a hover.
		setButton(step.blocker or step.label, nil, step.blocker, step.blockerText)
		-- A send is one letter a click; a take is all of them.
		local isOneRow = step.kind == "sendReagents" or step.kind == "sendCrafts" or #step.letters == 1
		for index, letter in ipairs(step.letters) do
			local row = toast.characterRows:Take()
			place(row, row:Fill(letter.name, letter.classFile, letter.items), isOneRow and index == 1)
		end
	else
		nextOwn = nextCraft(crafts)
		if nextOwn then
			local action = nextOwn.action
			button.action = action
			if action.purchase then
				-- Held still under the mouse, like every Buy.
				local state = Planner.HoldBuyTarget(button, { mode = "ah", purchase = action.purchase, isEnabled = action.blocker == nil, blocker = action.blocker })
				button.request = state.purchase
				-- How many AH has of each reagent: the scan reads only the lowest price.
				itemIDs = action.buyItemIDs
				setButton("Buy " .. state.purchase.count .. " " .. state.purchase.name, state.purchase.shownTotal and Style.GoldText(state.purchase.shownTotal, "plain"), state.blocker)
			else
				setButton(action.label)
			end
		else
			setButton("Open Cooldowns")
		end
		for _, craft in ipairs(crafts) do
			local row = toast.craftRows:Take()
			place(row, fillCraftRow(row, craft), craft == nextOwn)
		end
	end
	-- The hold is for one Buy after another, never over a step between them.
	if not button.request and not isBuying then button.heldBuyState = nil end
	local isTotalShown = isBuying and step.total ~= nil
	for _, part in ipairs({ toast.totalLabel, toast.total, toast.totalLine }) do part:SetShown(isTotalShown) end
	if isTotalShown then
		toast.total:SetText(Style.GoldText(step.total))
		toast.totalLine:SetPoint("TOPLEFT", rowInset, -y)
		toast.totalLine:SetPoint("TOPRIGHT", -rowInset, -y)
		toast.totalLabel:SetPoint("LEFT", toast.card, "TOPLEFT", rowInset + rowPadding, -(y + rowHeight / 2))
		toast.total:SetPoint("RIGHT", toast.card, "TOPRIGHT", -(rowInset + rowPadding), -(y + rowHeight / 2))
		y = y + rowHeight
	end
	-- Who to log in to next: with your own ready crafts, and with your last letter.
	local others = (not step or step.kind == "sendCrafts") and readyCharacters(readyCooldowns) or {}
	local hasCaption = hasRow and others[1] ~= nil
	toast.readyCaption:SetShown(hasCaption)
	toast.readyLine:SetShown(hasCaption and not isAfterNext)
	if hasCaption then
		toast.readyLine:SetPoint("TOPLEFT", rowInset, -y)
		toast.readyLine:SetPoint("TOPRIGHT", -rowInset, -y)
		toast.readyCaption:SetPoint("LEFT", toast.card, "TOPLEFT", rowInset + rowPadding, -(y + 18))
		y, isAfterNext, hasRow = y + 34, false, false
	end
	for _, character in ipairs(others) do
		local row = toast.characterRows:Take()
		place(row, row:Fill(character.name, character.classFile, nil, character.entries), false)
	end
	for _, pool in ipairs({ toast.craftRows, toast.characterRows, toast.itemRows }) do pool:Finish() end
	setSecureAction(button, nextOwn and nextOwn.action)
	-- Gold only for the next thing to do: Open Cooldowns is optional, and so is a profession window before you are at a moonwell.
	local isOptional = not step and (not nextOwn or nextOwn.action.needsMoonwell and not nextOwn.action.isCraft)
	local buttonKind = isOptional and "secondary" or "primary"
	if button.kind ~= buttonKind then button:SetKind(buttonKind) end
	-- Your own when you have any: the others have their own part.
	local readyCount = #crafts > 0 and #crafts or #readyCooldowns
	toast.title:SetText(step and step.title or readyCount == 1 and "Cooldown ready" or (readyCount .. " cooldowns ready"))
	if y == rowInset and not isReading then
		toast:Dismiss()
		isForPlace = false
		return
	end
	setToastPicture(readyCooldowns)
	toast.card:SetShown(not isReading)
	toast.card:SetHeight(y + rowInset)
	toast:SetHeight(cardTop + buttonHeight + (isReading and 0 or 12 + y + rowInset) + 16)
	toast:Show()
	if step and step.kind == "sell" then Planner.ReadCraftPrices(step.rows) end
	-- Only for a shown planner or pop-up.
	if itemIDs[1] then Planner.CheckListings(itemIDs) end
end

local function nameAndCraft(cooldown)
	local character = cooldown.character
	return (character.isYou and Planner.PlayerFullName() or Planner.CharacterName(character.record)) .. ", " .. cooldown.tracked.name
end

-- Checks again a second after the next cooldown end; one timer at a time.
local function scheduleNextCheck(cooldowns, clockNow)
	local nextEndTime
	for _, cooldown in ipairs(cooldowns) do
		if not cooldown.isReady and not cooldown.isHeld and (not nextEndTime or cooldown.endTime < nextEndTime) then nextEndTime = cooldown.endTime end
	end
	if not nextEndTime or nextEndTime == timerEndTime then return end
	timerEndTime = nextEndTime
	C_Timer.After(nextEndTime - clockNow + 1, function()
		if timerEndTime ~= nextEndTime then return end
		-- Nothing runs in combat: the cooldown read when it ends checks again.
		if InCombatLockdown() then
			timerEndTime = nil
			return
		end
		Planner.CheckReadyCooldowns()
		Planner.RefreshWindow()
	end)
end

-- Whether one of your own crafts has a button for where you stand: Buy, or Craft with its profession open. Cast and Use work
-- anywhere, so they are no reason to come back.
local function hasActionHere(crafts)
	for _, craft in ipairs(crafts) do
		local action = craft.action
		if action and (action.isCraft or action.purchase) then return true end
	end
	return false
end

-- AH, the mailbox, the bank or a profession window opened or closed. The game can close one window after it opened the
-- next, so a close ends the wait only when no other place is open.
function Planner.NoteReadyPlace(isOpen)
	if isOpen then
		Planner.isReadyReturnDue = not Planner.isReadyToastShown
	elseif not (Planner.isAuctionHouseOpen or Planner.isMailboxOpen or Planner.isBankOpen or (ProfessionsFrame and ProfessionsFrame:IsShown())) then
		Planner.isReadyReturnDue = false
	end
	Planner.RequestRefresh("readyPlace")
end

-- The ready buttons: the way back to a closed pop-up, in the full window's title bar and the mini's header.
local readyButtons = {}
local readyIconSize = 20
function Planner.RefreshReadyButtons()
	local isShown = #ownReadyCooldowns > 0 and not Planner.isReadyToastShown
	for _, button in ipairs(readyButtons) do
		if isShown then
			local names = {}
			for _, cooldown in ipairs(ownReadyCooldowns) do names[#names + 1] = cooldown.tracked.name end
			button.icon:SetIcon(Planner.CooldownIcon(ownReadyCooldowns[1].tracked))
			button.tooltipText = Planner.PlayerFullName() .. ": " .. table.concat(names, ", ")
			if button.label then
				button.label:SetText(#names == 1 and (names[1] .. " ready") or (#names .. " cooldowns ready"))
				button:SetWidth(4 + readyIconSize + 8 + Style.StringWidth(button.label, button.label:GetText()) + 10)
			end
		end
		button:SetShown(isShown)
	end
end

-- hasLabel: the full window names the cooldown, the mini shows only its icon.
function Planner.CreateReadyButton(parent, hasLabel)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(28, 28)
	Style.RoundedFill(button, Style.radius.control):SetColor("green", 0.12)
	Style.RoundedBorder(button, Style.radius.control, "green", 0.6)
	Style.AddHighlight(button, 0.08)
	button.icon = Style.Icon(button, readyIconSize)
	button.icon:SetPoint("LEFT", 4, 0)
	if hasLabel then
		button.label = Style.Text(button, Style.size.body, "green", true)
		button.label:SetPoint("LEFT", button.icon, "RIGHT", 8, 0)
	end
	button:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		if InCombatLockdown() then Planner.Print("the cooldown pop-up opens after combat.") end
		Planner.CheckReadyCooldowns(true)
	end)
	Style.SetTooltip(button, function(self) return "Open the cooldown pop-up", self.tooltipText end)
	readyButtons[#readyButtons + 1] = button
	Planner.RefreshReadyButtons()
	return button
end

-- A toast and a chat line when a cooldown ended since the last notice, and the toast while any is ready when asked for
-- (isAsked: the login, a ready button). After login only; asked for in combat it waits for the end.
function Planner.CheckReadyCooldowns(isAsked)
	if not isLoggedIn then return end
	isToastAsked = isToastAsked or isAsked or false
	if InCombatLockdown() then return end
	local clockNow = time()
	local cooldowns = Planner.AccountCooldowns(clockNow)
	local readyCooldowns, hasNewEnd = {}, false
	ownReadyCooldowns = {}
	local announced = FikaPlannerDB.settings.announcedCooldowns
	for _, cooldown in ipairs(cooldowns) do
		if cooldown.isReady then
			readyCooldowns[#readyCooldowns + 1] = cooldown
			if cooldown.character.isYou then ownReadyCooldowns[#ownReadyCooldowns + 1] = cooldown end
			local announceKey = cooldown.character.guid .. ":" .. cooldown.tracked.key
			if announced[announceKey] ~= cooldown.endTime then
				announced[announceKey] = cooldown.endTime
				hasNewEnd = true
			end
		end
	end
	-- A shown toast follows the cooldowns: a used one leaves it, and Open becomes Craft once the window is open.
	local isToastShown, isToastSmall = toast and toast:IsShown() or false, Planner.IsReadyToastSmall()
	local isWanted = hasNewEnd or isToastAsked and (#readyCooldowns > 0 or isToastSmall)
	if Planner.CooldownRunLabel() then
		-- A step runs: the pop-up holds still until all its answers are in.
		if isToastAsked and isToastSmall then toast:Show() end
		if toast and toast:IsShown() then
			toast.button:SetLabel(Planner.CooldownRunLabel())
			toast.button:SetEnabled(false)
		end
	elseif isToastSmall and not (isWanted or isForPlace or Planner.isReadyReturnDue) then
		if readyCooldowns[1] then setToastPicture(readyCooldowns) else toast:Dismiss() end
	elseif isWanted or isToastShown or isToastSmall or Planner.isReadyReturnDue then
		local crafts = ownCrafts(ownReadyCooldowns)
		local hasOwnBuy = false
		for _, craft in ipairs(crafts) do hasOwnBuy = hasOwnBuy or craft.action ~= nil and craft.action.purchase ~= nil end
		local step = Planner.CooldownRoundStep(guidesOf(crafts), hasOwnBuy)
		if isWanted then
			-- A click on its button in the bar leaves it what it was.
			isForPlace = isForPlace and isToastSmall and not hasNewEnd
		end
		-- One that came by itself goes when nothing is left to do there, but for your own ready craft.
		if (isToastShown or isToastSmall) and isForPlace and not step and #crafts == 0 then
			isForPlace = false
			if isSmallAfterPlace and readyCooldowns[1] then toast:MakeSmall() else toast:Dismiss() end
			-- Not closed by you: it comes back when there is something to do here again.
			Planner.isReadyReturnDue = Planner.isAuctionHouseOpen or Planner.isMailboxOpen or Planner.isBankOpen
		elseif isWanted or isToastShown or Planner.isReadyReturnDue and (step or hasActionHere(crafts)) then
			if not (isWanted or isToastShown or isForPlace) then isForPlace, isSmallAfterPlace = true, isToastSmall end
			showToast(readyCooldowns, crafts, step)
		elseif isToastSmall and not isForPlace and not readyCooldowns[1] then
			toast:Dismiss()
		end
	end
	isToastAsked = false
	Planner.RefreshReadyButtons()
	if hasNewEnd then
		local texts = {}
		for _, cooldown in ipairs(readyCooldowns) do texts[#texts + 1] = nameAndCraft(cooldown) end
		Planner.Print("ready: " .. table.concat(texts, ". ") .. ".")
	end
	local minimapLines = {}
	for _, cooldown in ipairs(readyCooldowns) do minimapLines[#minimapLines + 1] = "Ready: " .. nameAndCraft(cooldown) end
	Planner.ShowReadyOnMinimap(minimapLines)
	Planner.SetCooldownsBadge(#readyCooldowns)
	scheduleNextCheck(cooldowns, clockNow)
end

-- 5 seconds after login, when this character's state is read.
function Planner.StartReadyNotices()
	isLoggedIn = true
	Planner.CheckReadyCooldowns(true)
	Planner.CheckRefill()
end

----------------------------------------------------------------------------------------------------
-- Refill N
----------------------------------------------------------------------------------------------------
local refillToast
local refillIconSize, refillIconGap = 40, 14
-- A line of icons with their counts and the gap to the next one, and the icons' inset in their card.
local refillLineGap, refillPadding = 8, 12
local refillLineHeight = refillIconSize + 2 + 20 + refillLineGap
-- Hidden with the X, until the character leaves rest and comes back.
local isRefillHidden = false

-- An item icon with a red "have/need" under it.
local function createRefillIcon()
	local icon = Style.Icon(refillToast.card, refillIconSize)
	icon:EnableMouse(true)
	icon.count = Style.Text(icon, Style.size.body, "redHi")
	icon.count:SetPoint("TOP", icon, "BOTTOM", 0, -2)
	icon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.itemID)
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(icon)
	-- The icon only shows a tooltip: a drag on it moves the notice.
	icon:RegisterForDrag("LeftButton")
	icon:SetScript("OnDragStart", function() refillToast:GetScript("OnDragStart")(refillToast) end)
	icon:SetScript("OnDragStop", function() refillToast:GetScript("OnDragStop")(refillToast) end)
	return icon
end

local fillRefillToast
local function createRefillToast()
	refillToast = CreateFrame("Frame", "ForeverPlannerRefillToast", UIParent)
	refillToast:SetFrameStrata("DIALOG")
	refillToast:SetWidth(Style.noticeWidth)
	refillToast:Hide()
	Fika.AddNotice(refillToast)
	Fika.AddToBar(refillToast, "Refill", function()
		local refillRows = Planner.RefillRowsNow()
		if #refillRows == 0 then return end
		fillRefillToast(refillRows)
		refillToast:Show()
	end, function() isRefillHidden = true end)
	Style.Notice(refillToast)
	refillToast.card = Style.Card(refillToast)
	refillToast.card:SetPoint("TOPLEFT", 16, -cardTop)
	refillToast.card:SetPoint("TOPRIGHT", -16, -cardTop)
	Style.NoticeHeader(refillToast, "Refill")
	refillToast.openButton = Style.Button(refillToast, "Open Consumables", "primary", function()
		refillToast:MakeSmall()
		Planner.ShowConsumables()
	end)
	refillToast.openButton:SetPoint("BOTTOMLEFT", 16, 16)
	refillToast.openButton:SetPoint("BOTTOMRIGHT", -16, 16)
	refillToast.icons = {}
end

-- The toast lists the rows under half as icons with "have/need".
function fillRefillToast(refillRows)
	if not refillToast then createRefillToast() end
	local iconsWidth = Style.noticeWidth - 32 - 2 * refillPadding
	local perLine = math.floor((iconsWidth + refillIconGap) / (refillIconSize + refillIconGap))
	for index, row in ipairs(refillRows) do
		local icon = refillToast.icons[index] or createRefillIcon()
		refillToast.icons[index] = icon
		icon.itemID = row.camp and row.camp.itemID or row.pick.itemIDs[1]
		local _, _, quality = C_Item.GetItemInfo(icon.itemID)
		icon:SetIcon(C_Item.GetItemIconByID(icon.itemID), quality)
		icon.count:SetText(row.have .. "/" .. row.need)
		local line, place = math.floor((index - 1) / perLine), (index - 1) % perLine
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", refillPadding + place * (refillIconSize + refillIconGap), -(refillPadding + line * refillLineHeight))
		icon:Show()
	end
	for index = #refillRows + 1, #refillToast.icons do refillToast.icons[index]:Hide() end
	local lines = math.ceil(#refillRows / perLine)
	local cardHeight = 2 * refillPadding + lines * refillLineHeight - refillLineGap
	refillToast.card:SetHeight(cardHeight)
	refillToast:SetHeight(cardTop + cardHeight + 16 + 32 + 16)
	refillToast:SetBarPicture(C_Item.GetItemIconByID(refillToast.icons[1].itemID))
end

-- The six capitals' map ids (Forever added no capitals, basics/world.md). Resting at a camp or an inn is not a city.
local capitalMapIDs = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }

-- In a capital and out of combat: the toast when the current band has rows under half. Leaving rest brings back a hidden one.
function Planner.CheckRefill()
	if not isLoggedIn or InCombatLockdown() then return end
	if not (IsResting() and capitalMapIDs[C_Map.GetBestMapForUnit("player")]) then
		isRefillHidden = false
		if refillToast then refillToast:Dismiss() end
		return
	end
	if isRefillHidden then return end
	local refillRows = Planner.RefillRowsNow()
	if #refillRows == 0 then
		if refillToast then refillToast:Dismiss() end
		return
	end
	-- Small, its button keeps the icon of what is low.
	fillRefillToast(refillRows)
	if not refillToast.isSmall then refillToast:Show() end
end

-- Bag changes come in bursts; one check a moment later covers them.
local isRefillCheckPending = false
function Planner.RequestRefillCheck()
	if isRefillCheckPending then return end
	isRefillCheckPending = true
	C_Timer.After(1, function()
		isRefillCheckPending = false
		Planner.CheckRefill()
	end)
end
