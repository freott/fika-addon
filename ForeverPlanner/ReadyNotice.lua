-- Ready craft cooldowns on any character: a toast at login and when one ends (with a button to use your own), one chat
-- line per end, and the count on the minimap button and Characters tab. Also "Refill 3" while resting. Nothing shows or hides in combat.

local _, Planner = ...
local Style = Planner.Style
local toast
local toastRowHeight = 48
-- Notices: the header, then a card from this offset.
local cardTop = 48
local isLoggedIn = false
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

local function createToastRow()
	local row = CreateFrame("Frame", nil, toast.card)
	row:SetHeight(toastRowHeight)
	row.line = Style.Hairline(row, 0.14)
	row.line:SetPoint("TOPLEFT")
	row.line:SetPoint("TOPRIGHT")
	-- The top 48 px hold the row; a step line goes under them.
	row.head = CreateFrame("Frame", nil, row)
	row.head:SetPoint("TOPLEFT")
	row.head:SetPoint("TOPRIGHT")
	row.head:SetHeight(toastRowHeight)
	row.classIcon = row:CreateTexture(nil, "ARTWORK")
	row.classIcon:SetSize(32, 32)
	row.classIcon:SetPoint("LEFT", row.head, "LEFT", 12, 0)
	-- The craft is its icon; the hover shows the item it makes, else the spell.
	row.craftIcon = Style.Icon(row, 32)
	row.craftIcon:EnableMouse(true)
	row.craftIcon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if self.itemID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:SetSpellByID(self.spellID) end
		GameTooltip:Show()
	end)
	row.craftIcon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(row.craftIcon)
	row.name = Style.Text(row, Style.size.body)
	row.name:SetPoint("LEFT", row.head, "LEFT", 56, 0)
	row.name:SetPoint("RIGHT", row.craftIcon, "LEFT", -12, 0)
	row.name:SetJustifyH("LEFT")
	-- What the craft still needs: amber where to go, dim what the button here gets.
	row.stepText = Style.Wrap(Style.Text(row, Style.size.body, "amber"))
	row.stepText:SetPoint("TOPLEFT", 56, -(toastRowHeight - 6))
	row.stepText:SetWidth(Style.noticeWidth - 32 - 56 - 12)
	row.youChip = Style.Chip(row, "gold")
	row.youChip:Set("gold", "You")
	row.youChip:SetPoint("RIGHT", row.head, "RIGHT", -12, 0)
	-- Your own ready craft: the step it needs here (Buy at AH, Take at the mailbox or bank), then Craft in its
	-- profession window, else Open <profession>.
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
				C_TradeSkillUI.OpenTradeSkill(action.skillLine)
			end
		end
	end)
	row.useButton:SetPoint("RIGHT", row.head, "RIGHT", -12, 0)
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

-- Puts the row's secure button over its button for a spell or item, else clears and hides it.
local function setSecureAction(row, action)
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
			if step.isBoundTool and step.where == "none" then return { line = "No " .. step.name } end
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
		return { mode = "mail", label = "Take", attachment = attachment, line = countedName(namesByItemID[attachment.itemID], attachment.count), isHere = true }
	end
	local stack = bankStack(itemIDsOf(shortSteps))
	if stack then
		return { mode = "bank", label = "Take", stack = stack, line = countedName(namesByItemID[stack.itemID], stack.count), isHere = true }
	end
	if Planner.isAuctionHouseOpen and #toBuy > 0 then
		local step = toBuy[1]
		return { mode = "buy", label = "Buy", price = step.price, line = countedName(step, step.buyCount), isHere = true,
			blocker = Planner.BuyBlocker(),
			purchase = { itemID = step.itemID, name = step.name, count = step.buyCount, shownTotal = step.price } }
	end
	if #toBuy > 0 then return { line = stepsText("Buy", toBuy, function(step) return step.buyCount end, "at AH") } end
	local function missing(step) return step.need - step.inBags end
	if #inMail > 0 then return { line = stepsText("Get", inMail, missing, "from the mail") } end
	return { line = stepsText("Take", inBank, missing, "from the bank") }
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
		action = { label = isOpen and "Craft" or ("Open " .. tracked.profession), spellID = guide.craftSpellID, skillLine = skillLine }
	end
	action.itemID = guide.craftItemID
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
	for _, name in ipairs({ "ForeverPlannerReadyToast", "ForeverPlannerCraftNotice", "ForeverPlannerSellingNotice" }) do
		local frame = _G[name]
		if frame and frame:IsShown() then placeAtNoticeSpot(frame) end
	end
	local refillToast = _G.ForeverPlannerRefillToast
	if refillToast and refillToast:IsShown() then
		refillToast:SetScale(Style.NoticeScale())
		if not (toast and toast:IsShown()) then placeAtNoticeSpot(refillToast) end
	end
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
	toast:SetScript("OnShow", function() Planner.isReadyToastShown = true end)
	toast:SetScript("OnHide", function() Planner.isReadyToastShown = false end)
	Style.Notice(toast)
	toast.card = Style.Card(toast)
	toast.card:SetPoint("TOPLEFT", 16, -cardTop)
	toast.card:SetPoint("TOPRIGHT", -16, -cardTop)
	local appIcon = toast:CreateTexture(nil, "ARTWORK")
	appIcon:SetTexture("Interface\\Icons\\INV_Misc_Book_11")
	appIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	appIcon:SetSize(16, 16)
	appIcon:SetPoint("TOPLEFT", 16, -16)
	toast.title = Style.Text(toast, Style.size.body, "title", true)
	toast.title:SetPoint("LEFT", appIcon, "RIGHT", 8, 0)
	local closeButton = Style.GlyphButton(toast, "close", function() toast:Hide() end)
	closeButton:SetPoint("TOPRIGHT", -8, -8)
	toast.openButton = Style.Button(toast, "Open Characters", "primary", function()
		toast:Hide()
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

-- The toast lists who is ready: name and craft icon, and on your own rows the button that uses it ("You" when there is
-- none, and in the test). The icons line up left of the widest button.
local function showToast(readyCooldowns, isTest)
	if not toast then createToast() end
	if toast.isTesting then endNoticeTest() end
	local hasAction, rightWidth = false, 0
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
		local classAtlas = Planner.ClassAtlas(classFile)
		if classAtlas then row.classIcon:SetAtlas(classAtlas) else row.classIcon:SetTexture("Interface\\Icons\\INV_Misc_Book_11") end
		row.name:SetText(character.isYou and Planner.PlayerFullName() or Planner.CharacterName(character.record))
		local action = character.isYou and not isTest and readyAction(cooldown) or nil
		local hasButton = action ~= nil and action.label ~= nil
		row.action = hasButton and action or nil
		local tracked = cooldown.tracked
		row.craftIcon.itemID = action and action.itemID or tracked.iconItemID
		row.craftIcon.spellID = not row.craftIcon.itemID and tracked.spellIDs and tracked.spellIDs[1] or nil
		if row.craftIcon.itemID then
			local _, _, quality = C_Item.GetItemInfo(row.craftIcon.itemID)
			row.craftIcon:SetIcon(C_Item.GetItemIconByID(row.craftIcon.itemID), quality)
		else
			row.craftIcon:SetIcon(row.craftIcon.spellID and C_Spell.GetSpellTexture(row.craftIcon.spellID))
		end
		row.youChip:SetShown(character.isYou == true and not hasButton)
		row.useButton:SetShown(hasButton)
		if hasButton then
			row.useButton:SetLabel(action.label, action.price and Style.GoldText(action.price, "plain"))
			row.useButton:SetEnabled(action.blocker == nil)
			row.useButton.tooltip = action.blocker
			hasAction = true
		end
		local line = action and action.line
		row.stepText:SetText(line or "")
		row.stepText:SetShown(line ~= nil)
		if line then Style.SetTextColor(row.stepText, action.isHere and "textDim" or "amber") end
		row.height = toastRowHeight + (line and (row.stepText:GetStringHeight() + 4) or 0)
		row:SetHeight(row.height)
		local right = hasButton and row.useButton or row.youChip:IsShown() and row.youChip
		if right then rightWidth = math.max(rightWidth, right:GetWidth()) end
		setSecureAction(row, row.action)
		row:Show()
		cardHeight = cardHeight + row.height
	end
	for index = #readyCooldowns + 1, #toast.rows do
		toast.rows[index]:Hide()
		setSecureAction(toast.rows[index], nil)
	end
	for index = 1, #readyCooldowns do
		local craftIcon = toast.rows[index].craftIcon
		craftIcon:ClearAllPoints()
		craftIcon:SetPoint("RIGHT", toast.rows[index].head, "RIGHT", -(12 + rightWidth + (rightWidth > 0 and 12 or 0)), 0)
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
		samples[1] = { character = you, tracked = { name = "Transmute", key = "transmute", iconItemID = 12958 } }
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

-- A toast and a chat line when a cooldown ended since the last notice, and the toast at login (isLogin) while any
-- is ready. After login only, and never in combat.
function Planner.CheckReadyCooldowns(isLogin)
	if not isLoggedIn then return end
	if InCombatLockdown() then return end
	local clockNow = time()
	local cooldowns = Planner.AccountCooldowns(clockNow)
	local readyCooldowns, hasNewEnd = {}, false
	local announced = ForeverPlannerDB.settings.announcedCooldowns
	for _, cooldown in ipairs(cooldowns) do
		if cooldown.isReady then
			readyCooldowns[#readyCooldowns + 1] = cooldown
			local announceKey = cooldown.character.guid .. ":" .. cooldown.tracked.key
			if announced[announceKey] ~= cooldown.endTime then
				announced[announceKey] = cooldown.endTime
				hasNewEnd = true
			end
		end
	end
	-- A shown toast follows the cooldowns: a used one leaves it, and Open becomes Craft once the window is open.
	local isToastShown = toast and toast:IsShown() and not toast.isTesting
	if hasNewEnd or (isLogin and #readyCooldowns > 0) or isToastShown then showToast(readyCooldowns) end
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
