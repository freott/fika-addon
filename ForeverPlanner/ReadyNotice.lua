-- Ready craft cooldowns on any character: a toast at login and when one ends (with a button to use your own), one chat
-- line per end, and the count on the minimap button and Characters tab. Also "Refill 3" while resting. Nothing shows or hides in combat.

local _, Planner = ...
local Style = Planner.Style
local toast
local toastHeadHeight, craftIconSize, classBadgeSize, stepIconSize = 56, 36, 20, 24
-- Where the row's texts start: right of the craft icon and its class badge.
local textLeft = 12 + craftIconSize + 16
-- Notices: the header, then a card from this offset.
local cardTop = 48
local isLoggedIn = false
-- Asked for in combat (the login, the ready button): shown at the first check after it.
local isToastAsked = false
-- The logged-in character's own ready cooldowns, for the ready buttons.
local ownReadyCooldowns = {}
-- A place the pop-up can help at opened while it was closed: it comes back once this visit when your own row has a
-- button to use there. Planner.RequestRefresh reads it.
Planner.isReadyReturnDue = false
-- The cooldown end the one waiting timer is for, so a check never starts a second timer for the same end.
local timerEndTime

-- The first mail attachment of one of these items that the click can take (not cash on delivery): { mailIndex,
-- attachmentIndex, itemID, count }. The mailbox must be open.
local function mailAttachment(itemIDs)
	if not Planner.isMailboxOpen then return nil end
	for mailIndex = 1, (GetInboxNumItems()) do
		local _, _, _, _, _, codAmount, _, itemCount = GetInboxHeaderInfo(mailIndex)
		if (codAmount or 0) == 0 and itemCount and itemCount > 0 then
			for attachmentIndex = 1, ATTACHMENTS_MAX_RECEIVE do
				local _, itemID, _, count = GetInboxItem(mailIndex, attachmentIndex)
				if itemID and itemIDs[itemID] then return { mailIndex = mailIndex, attachmentIndex = attachmentIndex, itemID = itemID, count = count or 1 } end
			end
		end
	end
end

-- The first bank stack of one of these items: { bagID, slot, itemID, count }. The bank must be open: a bank slot used
-- away from it does nothing, a bag slot would use the item. The bank bags are the ones Planner.CollectBank reads.
local function bankStack(itemIDs)
	if not Planner.isBankOpen then return nil end
	local bagIDs = { -1 }
	for bagID = NUM_BAG_SLOTS + 2, NUM_BAG_SLOTS + 2 + (NUM_BANKBAGSLOTS or 7) do bagIDs[#bagIDs + 1] = bagID end
	for _, bagID in ipairs(bagIDs) do
		for slot = 1, C_Container.GetContainerNumSlots(bagID) do
			local info = C_Container.GetContainerItemInfo(bagID, slot)
			if info and itemIDs[info.itemID] then return { bagID = bagID, slot = slot, itemID = info.itemID, count = info.stackCount } end
		end
	end
end

-- The click takes the stack the row named, if it is still there.
local function takeFromMail(attachment)
	if not Planner.isMailboxOpen then return end
	local _, itemID = GetInboxItem(attachment.mailIndex, attachment.attachmentIndex)
	if itemID == attachment.itemID then TakeInboxItem(attachment.mailIndex, attachment.attachmentIndex) end
end

local function takeFromBank(stack)
	if InCombatLockdown() or not Planner.isBankOpen then return end
	local info = C_Container.GetContainerItemInfo(stack.bagID, stack.slot)
	if info and info.itemID == stack.itemID then C_Container.UseContainerItem(stack.bagID, stack.slot) end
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
	-- The icon only shows a tooltip: a drag on it moves the notice.
	icon:RegisterForDrag("LeftButton")
	icon:SetScript("OnDragStart", function() toast:GetScript("OnDragStart")(toast) end)
	icon:SetScript("OnDragStop", function() toast:GetScript("OnDragStop")(toast) end)
	return icon
end

local function createToastRow()
	local row = CreateFrame("Frame", nil, toast.card)
	row:SetHeight(toastHeadHeight)
	row.line = Style.Hairline(row, 0.14)
	row.line:SetPoint("TOPLEFT")
	row.line:SetPoint("TOPRIGHT")
	-- The head holds the craft and who it is for; the reagent step goes under it.
	row.head = CreateFrame("Frame", nil, row)
	row.head:SetPoint("TOPLEFT")
	row.head:SetPoint("TOPRIGHT")
	row.head:SetHeight(toastHeadHeight)
	-- The craft leads the row with the character's class icon on its corner, so the step under it reads as its reagent.
	row.craftIcon = createGameIcon(row, craftIconSize)
	row.craftIcon:SetPoint("LEFT", row.head, "LEFT", 12, 0)
	row.badge = CreateFrame("Frame", nil, row.craftIcon)
	row.badge:SetSize(classBadgeSize, classBadgeSize)
	row.badge:SetPoint("BOTTOMRIGHT", 8, -6)
	row.badge:SetFrameLevel(row.craftIcon:GetFrameLevel() + 2)
	row.classRing = Planner.CreateClassIcon(row.badge, classBadgeSize)
	row.classRing:SetPoint("CENTER")
	row.craftName = Style.Wrap(Style.Text(row, Style.size.body))
	row.craftName:SetJustifyH("LEFT")
	row.name = Style.Wrap(Style.Text(row, Style.size.body, "textDim"))
	row.name:SetJustifyH("LEFT")
	row.name:SetPoint("TOPLEFT", row.craftName, "BOTTOMLEFT", 0, -2)
	-- What the craft still needs: its reagent's icon, then amber where to go, or white what the button beside it gets.
	row.stepIcon = createGameIcon(row, stepIconSize)
	row.stepText = Style.Wrap(Style.Text(row, Style.size.body, "amber"))
	row.stepText:SetJustifyH("LEFT")
	row.youChip = Style.Chip(row, "gold")
	row.youChip:Set("gold", "You")
	row.youChip:SetPoint("RIGHT", row.head, "RIGHT", -12, 0)
	-- Your own ready craft: the step it needs here (Buy at AH, Take at the mailbox or bank) on the step line, else
	-- Craft in its profession window or Open <profession> on the head.
	row.useButton = Style.Button(row, "", "primary", function()
		local action = row.action
		if InCombatLockdown() or not action then return end
		if action.mode == "buy" then
			Planner.StartPurchase(action.purchase)
		elseif action.mode == "mail" then
			takeFromMail(action.attachment)
		elseif action.mode == "bank" then
			takeFromBank(action.stack)
		elseif action.skillLine then
			if Planner.OpenProfessionSkillLine() == action.skillLine then
				C_TradeSkillUI.CraftRecipe(action.spellID, 1)
			else
				Planner.PickGoldCraft(action.professionName, action.spellID)
				C_TradeSkillUI.OpenTradeSkill(action.skillLine)
			end
		end
	end)
	Style.SetTooltip(row.useButton, function(self) return self.tooltip end)
	return row
end

-- Casting a spell or using an item is protected: a secure button over Cast and Use, like the craft notice's. Made the
-- first time the row needs it.
local function createSecureButton(row)
	row.secure = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	row.secure:RegisterForClicks("AnyUp", "AnyDown")
	row.secure:Hide()
	Planner.secureButtons[row.secure] = row.useButton
	for _, scriptName in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		row.secure:SetScript(scriptName, function() row.useButton:GetScript(scriptName)(row.useButton) end)
	end
end

-- Puts the row's secure button over its button for a spell or item, else clears and hides it. Craft gets the button
-- that leaves a druid form.
local function setSecureAction(row, action)
	Planner.SetLeaveForm(row.useButton, action ~= nil and action.isCraft == true)
	local isSecure = action and (action.spell or action.item) and true or false
	if not (isSecure or row.secure) then return end
	if not row.secure then createSecureButton(row) end
	row.secure:SetAttribute("type", isSecure and (action.spell and "spell" or "item") or nil)
	row.secure:SetAttribute("spell", isSecure and action.spell or nil)
	row.secure:SetAttribute("item", isSecure and action.item or nil)
	row.secure:SetParent(isSecure and row.useButton or UIParent)
	row.secure:ClearAllPoints()
	if isSecure then row.secure:SetAllPoints() end
	row.secure:SetShown(isSecure)
end

local function countedName(step, count)
	return count .. " " .. step.name
end

-- "Buy 1 Thorium Bar and 1 Arcane Crystal at AH"; "Buy 4 items at AH" past 3.
local function stepsText(verb, steps, countOf, placeText)
	local entries = {}
	for _, step in ipairs(steps) do entries[#entries + 1] = { count = countOf(step), name = step.name } end
	return verb .. " " .. Planner.AllItemsText(entries) .. " " .. placeText
end

-- The reagents' step, like a profession's footer: what can be done where you stand first (take from the open mailbox
-- or bank, buy at the open AH, one item a click), else where to go, in amber: buy at AH, then the mail, then the bank.
-- Nil when the bags hold every reagent.
local function reagentAction(guide)
	local shortSteps = {}
	for _, step in ipairs(guide.steps) do
		if step.kind == "item" and not step.isDone then
			-- A bind-on-pickup tool cannot be bought or taken: nothing to click.
			if step.isBoundTool and step.where == "none" then return { line = "No " .. step.name, stepItemID = step.itemID } end
			shortSteps[#shortSteps + 1] = step
		end
	end
	if #shortSteps == 0 then return nil end
	local function itemIDsOf(steps)
		local itemIDs = {}
		for _, step in ipairs(steps) do itemIDs[step.itemID] = true end
		return itemIDs
	end
	local inMail, inBank, toBuy = {}, {}, {}
	for _, step in ipairs(shortSteps) do
		if step.inMail > 0 then inMail[#inMail + 1] = step end
		if step.inBank > 0 then inBank[#inBank + 1] = step end
		if step.buyCount then toBuy[#toBuy + 1] = step end
	end
	local namesByItemID = {}
	for _, step in ipairs(shortSteps) do namesByItemID[step.itemID] = step end
	local attachment = mailAttachment(itemIDsOf(shortSteps))
	if attachment then
		return { mode = "mail", label = "Take", attachment = attachment, stepItemID = attachment.itemID, line = countedName(namesByItemID[attachment.itemID], attachment.count), isHere = true }
	end
	local stack = bankStack(itemIDsOf(shortSteps))
	if stack then
		return { mode = "bank", label = "Take", stack = stack, stepItemID = stack.itemID, line = countedName(namesByItemID[stack.itemID], stack.count), isHere = true }
	end
	if Planner.isAuctionHouseOpen and #toBuy > 0 then
		local step = toBuy[1]
		return { mode = "buy", label = "Buy", price = step.price, stepItemID = step.itemID, line = countedName(step, step.buyCount), isHere = true,
			blocker = Planner.BuyBlocker(),
			purchase = { itemID = step.itemID, name = step.name, count = step.buyCount, shownTotal = step.price, bagsVersion = Planner.bagsVersion } }
	end
	-- Away: where to go, with the reagent's icon when the line names one.
	local function awayAction(verb, steps, countOf, placeText)
		return { line = stepsText(verb, steps, countOf, placeText), stepItemID = #steps == 1 and steps[1].itemID or nil }
	end
	if #toBuy > 0 then return awayAction("Buy", toBuy, function(step) return step.buyCount end, "at AH") end
	local function missing(step) return step.need - step.inBags end
	if #inMail > 0 then return awayAction("Get", inMail, missing, "from the mail") end
	return awayAction("Take", inBank, missing, "from the bank")
end

-- What your own ready row does: cast the spell, use the item, or for a profession craft the known one to make
-- (Planner.CooldownGuide): its reagents' step, then Craft in its profession window or Open <profession>. line: the
-- step's text under the name. Nil when there is nothing to show (no known recipe).
local function readyAction(cooldown)
	local tracked = cooldown.tracked
	if tracked.itemID then return { label = "Use", item = "item:" .. tracked.itemID } end
	if not tracked.profession then return { label = "Cast", spell = tracked.spellIDs[1] } end
	local guide = Planner.CooldownGuide(cooldown.character, tracked, nil, time())
	local skillLine = Planner.ProfessionSkillLine(tracked.profession)
	if not (guide.craftSpellID and skillLine and C_TradeSkillUI.OpenTradeSkill) then return nil end
	local action = reagentAction(guide)
	if not action then
		local isOpen = Planner.OpenProfessionSkillLine() == skillLine
		action = { label = isOpen and "Craft" or ("Open " .. tracked.profession), spellID = guide.craftSpellID, skillLine = skillLine,
			professionName = tracked.profession, isCraft = isOpen }
	end
	action.itemID, action.craftName = guide.craftItemID, guide.craftName
	return action
end

-- The notice scale and the saved spot (settings.noticePosition, the top left corner in screen pixels), else the top
-- middle of the screen. The corner lands on a whole pixel, so the text stays sharp.
-- One unit of a notice (Style.NoticeScale) is this many screen pixels.
local function noticePixelsPerUnit()
	return Style.baseScale * ForeverPlannerDB.settings.windowScale
end
local function placeAtNoticeSpot(frame)
	frame:SetScale(Style.NoticeScale())
	frame:ClearAllPoints()
	local pixelsPerUnit = noticePixelsPerUnit()
	local position = ForeverPlannerDB.settings.noticePosition
	local left, top
	if position then
		left, top = position.left, position.top
	else
		local screenWidth, screenHeight = GetPhysicalScreenSize()
		left, top = math.floor((screenWidth - frame:GetWidth() * pixelsPerUnit) / 2), screenHeight - 140
	end
	frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / pixelsPerUnit, top / pixelsPerUnit)
end
Planner.PlaceAtNoticeSpot = placeAtNoticeSpot

-- A notice dropped after a drag: its top left corner is the spot of every notice from now on.
function Planner.SaveNoticeSpot(frame)
	local pixelsPerUnit = noticePixelsPerUnit()
	ForeverPlannerDB.settings.noticePosition = { left = math.floor(frame:GetLeft() * pixelsPerUnit + 0.5), top = math.floor(frame:GetTop() * pixelsPerUnit + 0.5) }
	placeAtNoticeSpot(frame)
end

-- A new window scale: the shown notices take it at once.
function Planner.RescaleNotices()
	for _, name in ipairs({ "ForeverPlannerReadyToast", "ForeverPlannerCraftNotice", "ForeverPlannerSellingNotice", "ForeverPlannerUpgradeNotice" }) do
		local frame = _G[name]
		if frame and frame:IsShown() then placeAtNoticeSpot(frame) end
	end
	local refillToast = _G.ForeverPlannerRefillToast
	if refillToast and refillToast:IsShown() then
		refillToast:SetScale(Style.NoticeScale())
		if not (toast and toast:IsShown()) then placeAtNoticeSpot(refillToast) end
	end
	Planner.RestackCheapNotice()
end

local endNoticeTest

local function createToast()
	toast = CreateFrame("Frame", "ForeverPlannerReadyToast", UIParent)
	toast:SetFrameStrata("DIALOG")
	toast:SetWidth(Style.noticeWidth)
	placeAtNoticeSpot(toast)
	Style.MakeMovable(toast, Planner.SaveNoticeSpot)
	toast:Hide()
	-- Planner.RequestRefresh redraws the shown toast on the reasons its step reads.
	toast:SetScript("OnShow", function()
		Planner.isReadyToastShown, Planner.isReadyReturnDue = true, false
		Planner.RefreshReadyButtons()
	end)
	toast:SetScript("OnHide", function()
		Planner.isReadyToastShown = false
		Planner.RefreshReadyButtons()
	end)
	Style.Notice(toast)
	toast.card = Style.Card(toast)
	toast.card:SetPoint("TOPLEFT", 16, -cardTop)
	toast.card:SetPoint("TOPRIGHT", -16, -cardTop)
	local appIcon = toast:CreateTexture(nil, "ARTWORK")
	appIcon:SetTexture(Planner.APP_ICON)
	appIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	appIcon:SetSize(16, 16)
	appIcon:SetPoint("TOPLEFT", 16, -16)
	toast.title = Style.Text(toast, Style.size.body, "title", true)
	toast.title:SetPoint("LEFT", appIcon, "RIGHT", 8, 0)
	local closeButton = Style.GlyphButton(toast, "close", function() toast:Hide() end)
	closeButton:SetPoint("TOPRIGHT", -8, -8)
	toast.openButton = Style.Button(toast, "Open Characters", "primary", function()
		-- Your own ready craft still needs its row.
		if #ownReadyCooldowns == 0 then toast:Hide() end
		Planner.ShowCharacters()
	end)
	toast.openButton:SetPoint("BOTTOMLEFT", 16, 16)
	-- The test: a line that says what to do, Done and Reset position in place of Open Characters.
	toast.testHint = Style.Text(toast, Style.size.caption, "goldHover")
	toast.testHint:SetPoint("BOTTOMRIGHT", -16, 24)
	toast.testHint:SetText("Drag to move")
	toast.doneButton = Style.Button(toast, "Done", "primary", function() endNoticeTest() end)
	toast.doneButton:SetPoint("BOTTOMLEFT", 16, 16)
	toast.resetButton = Style.Button(toast, "Reset position", "quiet", function()
		ForeverPlannerDB.settings.noticePosition = nil
		placeAtNoticeSpot(toast)
	end)
	toast.resetButton:SetPoint("LEFT", toast.doneButton, "RIGHT", 8, 0)
	Style.SetTooltip(toast.resetButton, function() return "Reset position", "Back to the top middle of the screen." end)
	for _, region in ipairs({ toast.testHint, toast.doneButton, toast.resetButton }) do region:Hide() end
	toast.rows = {}
end

-- The toast lists what is ready: the craft with the character's class icon on its corner, its name and whose it is;
-- on your own rows the button that uses it ("You" when there is none, and in the test), and under the head the
-- reagent step with its icon and, where you stand, the button that gets it.
local function showToast(readyCooldowns, isTest)
	if not toast then createToast() end
	if toast.isTesting then endNoticeTest() end
	local hasAction = false
	local cardWidth = Style.noticeWidth - 32
	local cardHeight = 0
	for index, cooldown in ipairs(readyCooldowns) do
		local row = toast.rows[index] or createToastRow()
		toast.rows[index] = row
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -cardHeight)
		row:SetPoint("TOPRIGHT", 0, -cardHeight)
		row.line:SetShown(index > 1)
		local character = cooldown.character
		local classFile = character.isYou and select(2, UnitClass("player")) or character.record.class
		row.classRing:SetClass(classFile, RAID_CLASS_COLORS[classFile])
		row.name:SetText(character.isYou and Planner.PlayerFullName() or Planner.CharacterName(character.record))
		local action = character.isYou and not isTest and readyAction(cooldown) or nil
		local hasButton = action ~= nil and action.label ~= nil
		row.action = hasButton and action or nil
		local tracked = cooldown.tracked
		row.craftIcon.itemID = action and action.itemID or tracked.iconItemID
		row.craftIcon.spellID = not row.craftIcon.itemID and tracked.spellIDs and tracked.spellIDs[1] or nil
		if action and action.itemID then
			local _, _, quality = C_Item.GetItemInfo(row.craftIcon.itemID)
			row.craftIcon:SetIcon(C_Item.GetItemIconByID(row.craftIcon.itemID), quality)
		else
			row.craftIcon:SetIcon(Planner.CooldownIcon(tracked))
		end
		-- Your craft by the item it makes ("Arcanite Bar"), until it loads by the craft ("Transmute: Arcanite"); the
		-- others' by the cooldown. The load's "items" reason redraws the toast.
		local craftItemName = action and action.itemID and C_Item.GetItemInfo(action.itemID)
		if action and action.itemID and not craftItemName then Planner.RequestItemData(action.itemID) end
		row.craftName:SetText(craftItemName or action and action.craftName or tracked.name)
		-- A button that gets a reagent sits on the step line, one that crafts, casts or uses on the head.
		local isStepButton = hasButton and action.isHere == true
		row.youChip:SetShown(character.isYou == true and not hasButton)
		row.useButton:SetShown(hasButton)
		row.useButton:ClearAllPoints()
		if hasButton then
			row.useButton:SetLabel(action.label, action.price and Style.GoldText(action.price, "plain"))
			row.useButton:SetEnabled(action.blocker == nil)
			row.useButton.tooltip = action.blocker
			hasAction = true
		end
		local headRight = 12
		if hasButton and not isStepButton then
			row.useButton:SetPoint("RIGHT", row.head, "RIGHT", -12, 0)
			headRight = 12 + row.useButton:GetWidth() + 12
		elseif row.youChip:IsShown() then
			headRight = 12 + row.youChip:GetWidth() + 12
		end
		row.craftName:SetWidth(cardWidth - textLeft - headRight)
		row.name:SetWidth(cardWidth - textLeft - headRight)
		local namesHeight = math.ceil(row.craftName:GetStringHeight()) + 2 + math.ceil(row.name:GetStringHeight())
		local headHeight = math.max(toastHeadHeight, namesHeight + 16)
		row.head:SetHeight(headHeight)
		row.craftName:ClearAllPoints()
		row.craftName:SetPoint("TOPLEFT", row.head, "TOPLEFT", textLeft, -math.floor((headHeight - namesHeight) / 2))
		local line = action and action.line
		local hasStepIcon = line ~= nil and action.stepItemID ~= nil
		row.stepText:SetShown(line ~= nil)
		row.stepIcon:SetShown(hasStepIcon)
		local stepHeight = 0
		if line then
			if hasStepIcon then
				row.stepIcon.itemID = action.stepItemID
				local stepItemName, _, quality = C_Item.GetItemInfo(action.stepItemID)
				if not stepItemName then Planner.RequestItemData(action.stepItemID) end
				row.stepIcon:SetIcon(C_Item.GetItemIconByID(action.stepItemID), quality)
			end
			local stepLeft = textLeft + (hasStepIcon and stepIconSize + 8 or 0)
			row.stepText:SetWidth(cardWidth - stepLeft - 12 - (isStepButton and row.useButton:GetWidth() + 12 or 0))
			row.stepText:SetText(line)
			Style.SetTextColor(row.stepText, action.isHere and "text" or "amber")
			stepHeight = math.max(isStepButton and 32 or stepIconSize, math.ceil(row.stepText:GetStringHeight()))
			local stepCenterY = -(headHeight + math.floor(stepHeight / 2))
			row.stepText:ClearAllPoints()
			row.stepText:SetPoint("LEFT", row, "TOPLEFT", stepLeft, stepCenterY)
			row.stepIcon:ClearAllPoints()
			row.stepIcon:SetPoint("LEFT", row, "TOPLEFT", textLeft, stepCenterY)
			if isStepButton then row.useButton:SetPoint("RIGHT", row, "TOPRIGHT", -12, stepCenterY) end
		end
		row.height = headHeight + (line and stepHeight + 12 or 0)
		row:SetHeight(row.height)
		setSecureAction(row, row.action)
		row:Show()
		cardHeight = cardHeight + row.height
	end
	for index = #readyCooldowns + 1, #toast.rows do
		toast.rows[index]:Hide()
		setSecureAction(toast.rows[index], nil)
	end
	toast.title:SetText(#readyCooldowns == 1 and "Cooldown ready" or (#readyCooldowns .. " cooldowns ready"))
	-- One primary per view: the row's button when there is one.
	toast.openButton:SetKind(hasAction and "secondary" or "primary")
	local firstRow = toast.rows[1]
	if #readyCooldowns == 0 or not Style.HasText(firstRow.name) then
		toast:Hide()
		return
	end
	toast.card:SetHeight(cardHeight)
	toast:SetHeight(cardTop + cardHeight + 16 + 32 + 16)
	placeAtNoticeSpot(toast)
	toast:Show()
	Planner.RestackCheapNotice()
end

function endNoticeTest()
	toast.isTesting = false
	for _, region in ipairs({ toast.testHint, toast.doneButton, toast.resetButton }) do region:Hide() end
	toast.openButton:Show()
	toast:Hide()
end

-- "Test and move notices": the ready toast with this account's tracked crafts (or Transmute when none is tracked),
-- to drag where it should go. Out of combat only.
function Planner.TestNotices()
	if InCombatLockdown() then
		Planner.Print("test the notices after combat.")
		return false
	end
	local samples = {}
	for _, cooldown in ipairs(Planner.AccountCooldowns(time())) do
		if #samples < 3 then samples[#samples + 1] = cooldown end
	end
	if #samples == 0 then
		local you
		for _, character in ipairs(Planner.AccountCharacters()) do
			if character.isYou then you = character end
		end
		samples[1] = { character = you, tracked = Planner.trackedCooldowns[1] }
	end
	showToast(samples, true)
	toast.isTesting = true
	toast.openButton:Hide()
	for _, region in ipairs({ toast.testHint, toast.doneButton, toast.resetButton }) do region:Show() end
	return true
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

-- Whether one of your own rows has a button for where you stand: Buy, Take, or Craft with its profession open.
local function hasActionHere(cooldowns)
	for _, cooldown in ipairs(cooldowns) do
		local action = readyAction(cooldown)
		if action and (action.isCraft or action.isHere) then return true end
	end
	return false
end

-- AH, the mailbox, the bank or a profession window opened or closed. The game can close one window after it opened the
-- next, so a close ends the wait only when no other place is open.
function Planner.NoteReadyPlace(isOpen)
	if isOpen then
		Planner.isReadyReturnDue = #ownReadyCooldowns > 0 and not Planner.isReadyToastShown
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
	local announced = ForeverPlannerDB.settings.announcedCooldowns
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
	local isToastShown = toast and toast:IsShown() and not toast.isTesting
	local isReturning = Planner.isReadyReturnDue and not isToastShown and hasActionHere(ownReadyCooldowns)
	if hasNewEnd or (isToastAsked and #readyCooldowns > 0) or isToastShown or isReturning then showToast(readyCooldowns) end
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
	Planner.SetCharactersBadge(#readyCooldowns)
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
local refillIconSize, refillIconGap = 40, 10
-- The icons' inset in their card, and how far a badge reaches past its icon's corner.
local refillPadding, badgeOverhang = 12, 6
-- Later, the close and Open Consumables keep the toast away until the character leaves rest and comes back.
local isRefillSnoozed = false

local function snoozeRefill()
	isRefillSnoozed = true
	refillToast:Hide()
end

-- An item icon with a red "have/need" badge on its corner.
local function createRefillIcon()
	local icon = Style.Icon(refillToast.card, refillIconSize)
	icon:EnableMouse(true)
	icon.badge = CreateFrame("Frame", nil, icon)
	icon.badge:SetHeight(18)
	icon.badge:SetPoint("BOTTOMRIGHT", badgeOverhang, -badgeOverhang)
	Style.Pill(icon.badge, 18, "ink", 1)
	Style.Pill(icon.badge, 18, "redHi", 0.28, "BORDER")
	icon.badge.label = Style.Text(icon.badge, Style.size.caption, "redHi")
	icon.badge.label:SetPoint("CENTER")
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

local function createRefillToast()
	refillToast = CreateFrame("Frame", "ForeverPlannerRefillToast", UIParent)
	refillToast:SetFrameStrata("DIALOG")
	refillToast:SetScale(Style.NoticeScale())
	refillToast:SetWidth(Style.noticeWidth)
	-- Under the ready toast it moves on its own; alone it moves the notice spot.
	Style.MakeMovable(refillToast, function(self)
		if not (toast and toast:IsShown()) then Planner.SaveNoticeSpot(self) end
	end)
	refillToast:Hide()
	Style.Notice(refillToast)
	refillToast.card = Style.Card(refillToast)
	refillToast.card:SetPoint("TOPLEFT", 16, -cardTop)
	refillToast.card:SetPoint("TOPRIGHT", -16, -cardTop)
	refillToast.title = Style.Text(refillToast, Style.size.body, "title", true)
	refillToast.title:SetPoint("TOPLEFT", 16, -16)
	local closeButton = Style.GlyphButton(refillToast, "close", snoozeRefill)
	closeButton:SetPoint("TOPRIGHT", -8, -8)
	refillToast.openButton = Style.Button(refillToast, "Open Consumables", "primary", function()
		snoozeRefill()
		Planner.ShowConsumables()
	end)
	refillToast.openButton:SetPoint("BOTTOMLEFT", 16, 16)
	refillToast.laterButton = Style.Button(refillToast, "Later", "quiet", snoozeRefill)
	refillToast.laterButton:SetPoint("LEFT", refillToast.openButton, "RIGHT", 8, 0)
	Style.SetTooltip(refillToast.laterButton, function() return "Hidden until your next rest" end)
	refillToast.icons = {}
end

-- The toast lists the rows under half as icons with "have/need"; below the ready toast when that one shows.
local function showRefillToast(refillRows)
	if not refillToast then createRefillToast() end
	if #refillRows == 0 then return end
	refillToast.title:SetText("Refill " .. #refillRows)
	local iconsWidth = Style.noticeWidth - 32 - 2 * refillPadding - badgeOverhang
	local perLine = math.floor((iconsWidth + refillIconGap) / (refillIconSize + refillIconGap))
	for index, row in ipairs(refillRows) do
		local icon = refillToast.icons[index] or createRefillIcon()
		refillToast.icons[index] = icon
		icon.itemID = row.camp and row.camp.itemID or row.pick.itemIDs[1]
		local _, _, quality = C_Item.GetItemInfo(icon.itemID)
		icon:SetIcon(C_Item.GetItemIconByID(icon.itemID), quality)
		icon.badge.label:SetText(row.have .. "/" .. row.need)
		icon.badge:SetWidth(math.max(18, math.ceil(icon.badge.label:GetStringWidth()) + 12))
		local line, place = math.floor((index - 1) / perLine), (index - 1) % perLine
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", refillPadding + place * (refillIconSize + refillIconGap), -(refillPadding + line * (refillIconSize + refillIconGap)))
		icon:Show()
	end
	for index = #refillRows + 1, #refillToast.icons do refillToast.icons[index]:Hide() end
	local lines = math.ceil(#refillRows / perLine)
	local cardHeight = 2 * refillPadding + lines * (refillIconSize + refillIconGap) - refillIconGap + badgeOverhang
	refillToast.card:SetHeight(cardHeight)
	refillToast:SetHeight(cardTop + cardHeight + 16 + 32 + 16)
	refillToast:ClearAllPoints()
	if toast and toast:IsShown() then
		refillToast:SetScale(Style.NoticeScale())
		refillToast:SetPoint("TOP", toast, "BOTTOM", 0, -8)
	else
		placeAtNoticeSpot(refillToast)
	end
	refillToast:Show()
	Planner.RestackCheapNotice()
end

-- The six capitals' map ids (Forever added no capitals, basics/world.md). Resting at a camp or an inn is not a city.
local capitalMapIDs = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }

-- In a capital and out of combat: the toast when the current band has rows under half. Leaving rest ends a snooze.
function Planner.CheckRefill()
	if not isLoggedIn or InCombatLockdown() then return end
	if not (IsResting() and capitalMapIDs[C_Map.GetBestMapForUnit("player")]) then
		isRefillSnoozed = false
		if refillToast then refillToast:Hide() end
		return
	end
	if isRefillSnoozed then return end
	local refillRows = Planner.RefillRowsNow()
	if #refillRows == 0 then
		if refillToast then refillToast:Hide() end
		return
	end
	showRefillToast(refillRows)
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
