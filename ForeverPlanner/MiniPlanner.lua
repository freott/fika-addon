-- The mini planner: a small window for the profession window, AH, a vendor or a trainer. It shows the Professions tab's
-- state (Planner.ProfessionsNextAction) in one of four views, with the tab's action footer.
-- It never docks and never scales itself; Window.lua decides when it opens.

local _, Planner = ...
local Style = Planner.Style

local windowWidth, padding, cardPadding, gap = 352, 16, 14, 12
local cardWidth = windowWidth - 2 * padding
-- The footer sits in a card like the Professions tab's, so its buttons keep the full window's bottom and right edges.
local footerWidth = cardWidth - 2 * cardPadding
local rowIconSize, stepIconSize, miniBuyWidth = 24, 40, 80
-- The profession starts under the row with the plan picker and the buttons.
local headerTop = 46
local maxSkill = 300
local mini, header, area, body
-- Which window opened it ("profession", "auctionHouse", "vendor" or "trainer"); nil when the player opened it. Only
-- an automatic open closes again with its window.
local autoOpenedBy
-- The view the player picked in the switch, and the view of the window that opened last.
local pickedView, newestView
local viewOrder = { "craft", "ah", "gear", "vendor", "trainer" }
local viewLabels = { craft = "Craft", ah = "AH", gear = "Gear", vendor = "Vendor", trainer = "Trainer" }
local viewBySource = { profession = "craft", auctionHouse = "ah", vendor = "vendor", trainer = "trainer" }
local sourceByView = { craft = "profession", ah = "auctionHouse", gear = "auctionHouse", vendor = "vendor", trainer = "trainer" }
local measures = {}
-- The view the last draw showed.
local shownView

----------------------------------------------------------------------------------------------------
-- The open-profession button: the profession icon with a small gold arrow badge
----------------------------------------------------------------------------------------------------
-- Casting the profession's spell is protected, so a secure spell button lies over the icon; in combat it moves away
-- (Planner.secureButtons) and the icon does nothing. SetProfession({ name, icon }) out of combat.
function Planner.CreateOpenProfessionButton(parent, size)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(size, size)
	holder.icon = Style.Icon(holder, size)
	holder.icon:SetPoint("CENTER")
	-- A smaller badge on a small icon (the slim profession cards), so it covers little of it.
	local badgeSize = size >= 32 and 16 or 12
	local badge = CreateFrame("Frame", nil, holder)
	badge:SetSize(badgeSize, badgeSize)
	badge:SetPoint("CENTER", holder, "BOTTOMRIGHT", -2, 2)
	badge:SetFrameLevel(holder:GetFrameLevel() + 2)
	Style.Pill(badge, badgeSize, "gold", 1, "ARTWORK")
	local arrow = Style.Glyph(badge, "arrow", badgeSize - 4, "ink", "OVERLAY")
	arrow:SetPoint("CENTER")
	arrow:SetRotation(math.pi / 4)
	local secure = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
	secure:SetAllPoints()
	secure:SetFrameLevel(holder:GetFrameLevel() + 3)
	secure:RegisterForClicks("AnyUp", "AnyDown")
	secure:SetAttribute("type1", "spell")
	Style.AddHighlight(secure, 0.10)
	Style.SetTooltip(secure, function() return holder.professionName and ("Open " .. holder.professionName) end)
	Planner.secureButtons[secure] = holder
	function holder:SetProfession(profession)
		self.icon:SetIcon(profession.icon)
		self.professionName = profession.name
		if not InCombatLockdown() then secure:SetAttribute("spell", profession.name) end
	end
	return holder
end

----------------------------------------------------------------------------------------------------
-- Parts
----------------------------------------------------------------------------------------------------
-- The measures are made on first use: the Professions tab's skill-up bar measures before the mini exists.
local measureSpecs = { body = { Style.size.body }, caption = { Style.size.caption }, captionSemibold = { Style.size.caption, true },
	titleSemibold = { Style.size.title, true }, bodySemibold = { Style.size.body, true } }
setmetatable(measures, { __index = function(_, measureName)
	local spec = measureSpecs[measureName]
	local measure = Style.Text(UIParent, spec[1], "text", spec[2])
	measure:Hide()
	measures[measureName] = measure
	return measure
end })
local function textWidth(measureName, text)
	return Style.StringWidth(measures[measureName], text)
end

local function percentText(chance)
	return math.floor(chance * 100 + 0.5) .. "%"
end

-- "236–240".
local function rangeText(from, to)
	return from .. "–" .. to
end

-- A text without its color codes, for its width.
local function plainText(text)
	return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function haveNeedText(have, need)
	return Style.Colorize(have >= need and "green" or "amber", have .. " / " .. need)
end

local function showItemTooltip(row)
	if not row.itemID then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(row.itemID)
	GameTooltip:Show()
end

-- A list row: icon, name (wraps), a middle and a right column. Fill returns its height.
local function createRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row.selection = Style.Selection(row)
	row.icon = Style.Icon(row, rowIconSize)
	row.icon:SetPoint("TOPLEFT", 8, -6)
	row.name = Style.Wrap(Style.Text(row, Style.size.body, "text"))
	row.name:SetPoint("TOPLEFT", 8 + rowIconSize + 12, -8)
	row.mid = Style.Text(row, Style.size.body, "text")
	row.mid:SetJustifyH("RIGHT")
	row.right = Style.Text(row, Style.size.body, "text")
	row.right:SetJustifyH("RIGHT")
	row.chip = Style.Chip(row)
	row:SetScript("OnEnter", showItemTooltip)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(row)
	-- data: { itemID, icon, name, mid, right, chipKind and chipText (in place of right), isSelected }; midWidth and
	-- rightWidth: the card's column widths.
	-- An AH row still to buy, at AH: have/need under the name, Buy under the total, the listings under both when open.
	local function fillBuyRow(self, data, width)
		local shoppingRow = data.shoppingRow
		local isOpen = shoppingRow.itemKey == nil and Planner.OpenBuyItemID() == shoppingRow.itemID
		self.rowBuy = self.rowBuy or Planner.CreateRowBuy(self, miniBuyWidth)
		if isOpen and not self.close then
			self.close = Style.GlyphButton(self, "chevron", function(button) Planner.ToggleBuyListings(button.itemID) end)
			self.close.glyph:SetRotation(math.pi)
			Style.Border(self.close, "white", 0.16)
			self.listings = Planner.CreateBuyListings(self)
		end
		self.rowBuy:SetShown(not isOpen)
		if self.close then
			self.close:SetShown(isOpen)
			self.listings:SetShown(isOpen)
		end
		self.right:SetText(data.right or "")
		self.right:ClearAllPoints()
		self.right:SetPoint("TOPRIGHT", -8, -8)
		local rightWidth = textWidth("body", plainText(data.right or ""))
		self.mid:SetText(data.mid or "")
		self.mid:ClearAllPoints()
		local nameWidth = width - (8 + rowIconSize + 12) - (8 + rightWidth + 16)
		self.name:SetWidth(nameWidth)
		self.name:SetText(data.name)
		local lines = Style.LineCount(measures.body, data.name, nameWidth)
		self.name:SetHeight(lines * 20)
		self.mid:SetPoint("TOPLEFT", 8 + rowIconSize + 12, -(8 + lines * 20 + 4))
		local buttonTop = 8 + math.max(lines * 20, 20) + 2
		local height = buttonTop + 28 + 8
		local button = isOpen and self.close or self.rowBuy
		if isOpen then self.close.itemID = shoppingRow.itemID else self.rowBuy:Fill(shoppingRow) end
		button:ClearAllPoints()
		button:SetPoint("TOPRIGHT", -8, -buttonTop)
		if isOpen then
			local panelWidth = width - 16
			self.listings:ClearAllPoints()
			self.listings:SetPoint("TOPLEFT", 8, -height)
			height = height + self.listings:Fill(shoppingRow, { width = panelWidth, eachRight = panelWidth - 80, eachWidth = 64,
				totalRight = panelWidth, buyWidth = miniBuyWidth, isNarrow = true })
		end
		self:SetSize(width, height)
		self:Show()
		return height
	end

	function row:Fill(data, width, midWidth, rightWidth)
		self.itemID = data.itemID
		local hasBuy = data.shoppingRow ~= nil
		-- Hidden only when this row shows no Buy: a click in progress would be lost.
		if self.rowBuy and not hasBuy then self.rowBuy:Hide() end
		if self.close and not hasBuy then
			self.close:Hide()
			self.listings:Hide()
		end
		local icon = data.icon or (data.itemID and C_Item.GetItemIconByID(data.itemID))
		local quality = data.itemID and select(3, C_Item.GetItemInfo(data.itemID))
		self.icon:SetIcon(icon, quality)
		self.selection:SetShown(data.isSelected)
		self.right:SetText(data.right or "")
		self.right:ClearAllPoints()
		self.right:SetPoint("TOPRIGHT", -8, -8)
		self.chip:SetShown(data.chipText ~= nil)
		if data.chipText then
			self.chip:Set(data.chipKind, data.chipText)
			self.chip:ClearAllPoints()
			self.chip:SetPoint("TOPRIGHT", -8, -6)
		end
		if hasBuy then return fillBuyRow(self, data, width) end
		self.mid:SetText(data.mid or "")
		self.mid:ClearAllPoints()
		self.mid:SetPoint("TOPRIGHT", -(8 + (rightWidth > 0 and rightWidth + 16 or 0)), -8)
		local nameRight = 8 + (rightWidth > 0 and rightWidth + 16 or 0) + (midWidth > 0 and midWidth + 16 or 0)
		local nameWidth = width - (8 + rowIconSize + 12) - nameRight
		self.name:SetWidth(nameWidth)
		self.name:SetText(data.name)
		local lines = Style.LineCount(measures.body, data.name, nameWidth)
		local height = math.max(36, lines * 20 + 16 - Style.lineSpacing)
		self.name:SetHeight(lines * 20)
		self:SetSize(width, height)
		self:Show()
		return height
	end
	return row
end

-- A card with a caption line (glyph, caption, right text) and rows. Fill returns its height.
local function createListCard(parent)
	local card = Style.Card(parent)
	card:SetWidth(cardWidth)
	card.glyph = Style.Glyph(card, "auction", 14, "textDim")
	card.glyph:SetPoint("TOPLEFT", cardPadding, -cardPadding - 2)
	card.classIcon = card:CreateTexture(nil, "ARTWORK")
	card.classIcon:SetSize(18, 18)
	card.classIcon:SetPoint("CENTER", card.glyph, "CENTER")
	card.caption = Style.Text(card, Style.size.body, "textDim")
	card.caption:SetPoint("TOPLEFT", cardPadding + 22, -cardPadding)
	card.captionRight = Style.Text(card, Style.size.body, "text")
	card.captionRight:SetPoint("TOPRIGHT", -cardPadding, -cardPadding)
	card.rows = {}
	-- list: { glyph, classFile, caption, captionRight, rows }; without a caption the rows start at the top. classFile:
	-- that class's icon in place of the glyph.
	function card:Fill(list)
		local hasCaption = list.caption ~= nil
		self.glyph:SetShown(hasCaption and list.classFile == nil)
		self.classIcon:SetShown(hasCaption and list.classFile ~= nil)
		self.caption:SetShown(hasCaption)
		self.captionRight:SetShown(hasCaption)
		if hasCaption then
			if list.classFile then Planner.SetClassIcon(self.classIcon, list.classFile) else Style.SetGlyph(self.glyph, list.glyph, "textDim") end
			self.caption:SetText(list.caption)
			self.captionRight:SetText(list.captionRight or "")
		end
		local rowWidth = cardWidth - 2 * (cardPadding - 8)
		local midWidth, rightWidth = 0, 0
		for _, data in ipairs(list.rows) do
			midWidth = math.max(midWidth, data.mid and textWidth("body", plainText(data.mid)) or 0)
			rightWidth = math.max(rightWidth, data.right and textWidth("body", plainText(data.right)) or 0,
				data.chipText and (textWidth("caption", data.chipText) + 20) or 0)
		end
		local y = hasCaption and (cardPadding + 20 + 8) or (cardPadding - 8)
		for index, data in ipairs(list.rows) do
			local row = self.rows[index] or createRow(self)
			self.rows[index] = row
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", cardPadding - 8, -y)
			y = y + row:Fill(data, rowWidth, math.ceil(midWidth), math.ceil(rightWidth))
		end
		for index = #list.rows + 1, #self.rows do self.rows[index]:Hide() end
		local height = y + (hasCaption and cardPadding - 4 or cardPadding - 8)
		self:SetHeight(height)
		self:Show()
		return height
	end
	return card
end

-- The skill-up bar (mini planner and the Professions tab's open step): the step's range, its start and end at both
-- ends, the same colors as the step's row (orange to the last sure point). Marks: your skill (white, its chance above)
-- and the step's last craft (dim, its chance above). Hover: a cream mark at the nearest skill and "Skill 247 · 18% chance to skill up" over it, from one hit
-- frame per skill, so nothing runs while the mouse moves.
local skillColors = { { "orange", "orange", "yellow" }, { "yellow", "yellow", "green" }, { "skillGreen", "green", "gray" } }
function Planner.CreateSkillBar(parent)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetHeight(44)
	bar.startText = Style.Text(bar, Style.size.caption, "faint")
	bar.endText = Style.Text(bar, Style.size.caption, "faint")
	bar.parts = {}
	for index, colorEntry in ipairs(skillColors) do
		bar.parts[index] = Style.Fill(bar, "ARTWORK", colorEntry[1])
		bar.parts[index]:SetHeight(6)
	end
	bar.markerEdge = Style.Fill(bar, "OVERLAY", "ink")
	bar.markerEdge:SetSize(5, 16)
	bar.marker = bar:CreateTexture(nil, "OVERLAY", nil, 1)
	bar.marker:SetColorTexture(1, 1, 1)
	bar.marker:SetSize(3, 14)
	bar.marker:SetPoint("CENTER", bar.markerEdge)
	bar.markerChance = Style.Text(bar, Style.size.caption, "text", true)
	bar.lastMark = Style.Fill(bar, "OVERLAY", "white", 0.67)
	bar.lastMark:SetSize(2, 10)
	bar.lastChance = Style.Text(bar, Style.size.caption, "textDim")
	bar.hoverMark = bar:CreateTexture(nil, "OVERLAY", nil, 2)
	local cream = Style.color.title
	bar.hoverMark:SetColorTexture(cream[1], cream[2], cream[3], 1)
	bar.hoverMark:SetSize(3, 14)
	bar.hoverMark:Hide()
	bar.hoverLabel = CreateFrame("Frame", nil, bar)
	bar.hoverLabel:SetHeight(20)
	bar.hoverLabel:SetFrameLevel(bar:GetFrameLevel() + 3)
	Style.RoundedFill(bar.hoverLabel, Style.radius.control):SetColor("panel", 1)
	bar.hoverLabel.text = Style.Text(bar.hoverLabel, Style.size.caption, "text")
	bar.hoverLabel.text:SetPoint("CENTER")
	bar.hoverLabel:Hide()
	bar.hits = {}
	-- The row the bar lies on (the Professions tab's open step), if any: the hits keep it lit and pass it their clicks.
	local function hostRow()
		local frame = bar:GetParent()
		while frame and frame ~= UIParent do
			if frame:IsObjectType("Button") and frame:GetScript("OnClick") then return frame end
			frame = frame:GetParent()
		end
	end
	local function showHover(hit)
		local host = hostRow()
		if host and host.highlight then
			host.highlight:SetShown(true)
			host:LockHighlight()
		end
		local x, atSkill = hit.centerX, hit.skill
		bar.hoverMark:ClearAllPoints()
		bar.hoverMark:SetPoint("CENTER", bar, "TOPLEFT", x, -27)
		bar.hoverMark:Show()
		local chance = percentText(Planner.SkillUpChance(bar.step, atSkill))
		bar.hoverLabel.text:SetText(Style.Colorize("textDim", "Skill ") .. Style.Colorize("text", atSkill) .. Style.Colorize("textDim", " · ")
			.. Style.Colorize("text", chance) .. Style.Colorize("textDim", " chance to skill up"))
		local labelWidth = math.ceil(textWidth("caption", "Skill " .. atSkill .. " · " .. chance .. " chance to skill up")) + 16
		bar.hoverLabel:SetWidth(labelWidth)
		bar.hoverLabel:ClearAllPoints()
		bar.hoverLabel:SetPoint("TOPLEFT", math.max(0, math.min(bar.width - labelWidth, x - labelWidth / 2)), 1)
		bar.hoverLabel:Show()
	end
	local function hideHover()
		bar.hoverMark:Hide()
		bar.hoverLabel:Hide()
		local host = hostRow()
		if host then host:UnlockHighlight() end
	end
	local function hitAt(index)
		local hit = bar.hits[index]
		if not hit then
			hit = CreateFrame("Frame", nil, bar)
			hit:EnableMouse(true)
			hit:SetScript("OnEnter", showHover)
			hit:SetScript("OnLeave", hideHover)
			hit:SetScript("OnMouseUp", function(self, button)
				local host = hostRow()
				if host and self:IsMouseOver() then host:Click(button) end
			end)
			bar.hits[index] = hit
		end
		return hit
	end
	function bar:Set(step, skill, width)
		self.step, self.width = step, width
		local colors = step.colors
		local from, to = step.from, math.max(step.to, step.from + 1)
		self.startText:SetText(tostring(from))
		self.endText:SetText(tostring(to))
		local trackLeft = math.ceil(textWidth("caption", tostring(from))) + 8
		local trackWidth = width - trackLeft - math.ceil(textWidth("caption", tostring(to))) - 8
		self.startText:ClearAllPoints()
		self.startText:SetPoint("LEFT", self, "TOPLEFT", 0, -27)
		self.endText:ClearAllPoints()
		self.endText:SetPoint("RIGHT", self, "TOPRIGHT", 0, -27)
		local function xAt(atSkill)
			return trackLeft + (math.max(from, math.min(to, atSkill)) - from) / (to - from) * trackWidth
		end
		local starts = { orange = colors.orange, yellow = Planner.SureSkillEnd(colors), green = colors.green, gray = colors.gray }
		for index, colorEntry in ipairs(skillColors) do
			local partFrom, partTo = math.max(from, starts[colorEntry[2]]), math.min(to, starts[colorEntry[3]])
			local part = self.parts[index]
			part:SetShown(partTo > partFrom)
			if partTo > partFrom then
				part:ClearAllPoints()
				part:SetPoint("TOPLEFT", xAt(partFrom), -24)
				part:SetWidth(xAt(partTo) - xAt(partFrom))
			end
		end
		local markerX = xAt(skill)
		self.markerEdge:ClearAllPoints()
		self.markerEdge:SetPoint("CENTER", self, "TOPLEFT", markerX, -27)
		self.markerChance:SetText(percentText(Planner.SkillUpChance(step, skill)))
		local chanceWidth = textWidth("captionSemibold", self.markerChance:GetText())
		local chanceLeft = math.max(0, math.min(width - chanceWidth, markerX - chanceWidth / 2))
		self.markerChance:ClearAllPoints()
		self.markerChance:SetPoint("TOPLEFT", chanceLeft, 0)
		-- The last craft is made one below the step's end; it shows only while under 100%.
		local lastSkill = step.to - 1
		local lastChance = Planner.SkillUpChance(step, lastSkill)
		local hasLast = lastSkill > skill and lastChance < 1
		self.lastMark:SetShown(hasLast)
		self.lastChance:SetShown(hasLast)
		if hasLast then
			local lastX = xAt(lastSkill)
			self.lastMark:ClearAllPoints()
			self.lastMark:SetPoint("CENTER", self, "TOPLEFT", lastX, -27)
			self.lastChance:SetText(percentText(lastChance))
			local lastWidth = textWidth("caption", self.lastChance:GetText())
			self.lastChance:ClearAllPoints()
			self.lastChance:SetPoint("TOPLEFT", math.min(width - lastWidth, math.max(chanceLeft + chanceWidth + 6, lastX - lastWidth / 2)), 0)
		end
		-- One hit frame per skill from the start to the end, each as wide as its share of the track.
		local count = to - from + 1
		local slot = trackWidth / (to - from)
		for index = 1, count do
			local hit = hitAt(index)
			hit.skill = from + index - 1
			hit.centerX = xAt(hit.skill)
			hit:ClearAllPoints()
			hit:SetPoint("TOPLEFT", hit.centerX - slot / 2, -14)
			hit:SetSize(slot, 26)
			hit:Show()
		end
		for index = count + 1, #self.hits do self.hits[index]:Hide() end
		hideHover()
		self:SetWidth(width)
	end
	return bar
end

-- The current step: icon, name and range, crafts and profit, the skill-up bar and the reagents with have / need.
-- The current step's card: the mini's Craft view, and the Professions tab's footer over a Skill up Craft (isBare: no card
-- background, no padding, in the footer's own width).
function Planner.CreateStepCard(parent, isBare)
	local card = isBare and CreateFrame("Frame", nil, parent) or Style.Card(parent)
	local cardWidth = isBare and 0 or cardWidth
	local cardPadding = isBare and 0 or cardPadding
	local innerWidth
	card.icon = Style.Icon(card, stepIconSize)
	card.icon:SetPoint("TOPLEFT", cardPadding, -cardPadding)
	card.crafts = Style.Text(card, Style.size.title, "text", true)
	card.crafts:SetPoint("TOPRIGHT", -cardPadding, -cardPadding)
	card.profit = Style.Text(card, Style.size.body, "text")
	card.profit:SetPoint("TOPRIGHT", card.crafts, "BOTTOMRIGHT", 0, -2)
	card.name = Style.Wrap(Style.Text(card, Style.size.title, "text", true))
	card.name:SetPoint("TOPLEFT", cardPadding + stepIconSize + 12, -cardPadding)
	card.range = Style.Text(card, Style.size.body, "textDim")
	card.skillBar = Planner.CreateSkillBar(card)
	card.rows = {}
	-- width: the bare card's width.
	function card:Fill(state, width)
		if isBare then cardWidth = width end
		self:SetWidth(cardWidth)
		innerWidth = cardWidth - 2 * cardPadding
		-- A reagent made before the step (Planner.ActionBarState) shows in its place.
		local step, skill = state.barState and state.barState.step or state.currentStep, state.skill
		local isPathStep = not state.isGold
		self.icon:SetIcon(Planner.StepIcon(step))
		local crafts = isPathStep and Planner.CraftsLeft(step, skill) or step.crafts
		self.crafts:SetText("×" .. crafts)
		local cost = isPathStep and step.money and Planner.StepCost(step, skill)
		-- A reagent made first has no money of its own: its steps have it.
		self.profit:SetShown(isPathStep and step.money ~= nil)
		self.profit:SetText(cost and Style.GoldText(-cost, "profit") or Style.Colorize("amber", "No price"))
		local rightWidth = math.max(textWidth("titleSemibold", self.crafts:GetText()), self.profit:IsShown() and textWidth("body", plainText(self.profit:GetText())) or 0)
		local nameWidth = innerWidth - stepIconSize - 12 - math.ceil(rightWidth) - 12
		local title = Planner.StepTitle(step)
		local nameLines = Style.LineCount(measures.titleSemibold, title, nameWidth)
		self.name:SetWidth(nameWidth)
		self.name:SetHeight(nameLines * 22)
		self.name:SetText(title)
		self.range:SetShown(isPathStep)
		self.range:SetText(rangeText(step.from, step.to))
		self.range:ClearAllPoints()
		self.range:SetPoint("TOPLEFT", self.name, "BOTTOMLEFT", 0, -2)
		local y = cardPadding + math.max(stepIconSize, nameLines * 22 + (isPathStep and 22 or 0), isPathStep and 46 or 22) + 12
		local hasBar = isPathStep and step.colors ~= nil
		self.skillBar:SetShown(hasBar)
		if hasBar then
			self.skillBar:ClearAllPoints()
			self.skillBar:SetPoint("TOPLEFT", cardPadding, -y)
			self.skillBar:Set(step, skill, innerWidth)
			y = y + 44 + 4
		end
		-- Have: bags, bank and mail, like the shopping list.
		local rowWidth = cardWidth - 2 * (cardPadding - 8)
		local reagentRows, midWidth = {}, 0
		for _, reagent in ipairs(step.reagents or {}) do
			local mid = haveNeedText(Planner.HaveCount(state.ownership, reagent.itemID), crafts * reagent.count)
			midWidth = math.max(midWidth, textWidth("body", plainText(mid)))
			reagentRows[#reagentRows + 1] = { itemID = reagent.itemID, name = C_Item.GetItemInfo(reagent.itemID) or reagent.name, mid = mid }
		end
		for index, data in ipairs(reagentRows) do
			local row = self.rows[index] or createRow(self)
			self.rows[index] = row
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", cardPadding - 8, -y)
			y = y + row:Fill(data, rowWidth, math.ceil(midWidth), 0)
		end
		for index = #reagentRows + 1, #self.rows do self.rows[index]:Hide() end
		local height = y + cardPadding - (#reagentRows > 0 and 0 or 12)
		self:SetHeight(height)
		self:Show()
		return height
	end
	return card
end

-- One line of text in a card: the path is done, no path yet, nothing to train.
local function createMessageCard(parent)
	local card = Style.Card(parent)
	card:SetWidth(cardWidth)
	card.text = Style.Wrap(Style.Text(card, Style.size.body, "textDim"))
	card.text:SetPoint("TOPLEFT", cardPadding, -cardPadding)
	card.text:SetWidth(cardWidth - 2 * cardPadding)
	function card:Fill(text, colorName)
		self.text:SetText(text)
		Style.SetTextColor(self.text, colorName or "textDim")
		local lines = Style.LineCount(measures.body, text, cardWidth - 2 * cardPadding)
		self.text:SetHeight(lines * 20)
		local height = 2 * cardPadding + lines * 20 - Style.lineSpacing
		self:SetHeight(height)
		self:Show()
		return height
	end
	return card
end

-- The expand button: the title bar's glyph button, the same as the full window's shrink button.
local function createExpandButton(parent, onClick)
	return Style.GlyphButton(parent, "expand", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick()
	end)
end


-- The Professions tab's action footer, the same parts and rules: the line (where to buy, or "Item 1 of 3" and what is
-- left), the second button with its short label, the primary in the rest. Fill(barState) returns whether it shows.
local function createFooter(parent)
	local footer = CreateFrame("Frame", nil, parent)
	footer:SetSize(footerWidth, 88)
	footer.left = Style.Text(footer, Style.size.caption, "textDim")
	footer.left:SetPoint("LEFT", footer, "TOPLEFT", 0, -24)
	footer.right = Style.Text(footer, Style.size.caption, "textDim")
	footer.right:SetPoint("RIGHT", footer, "TOPRIGHT", 0, -24)
	Planner.CreatePlaceLine(footer)
	-- The state again first: the craft notice may have read the tab for another "Plan for" since.
	footer.button = Style.Button(footer, "", "primary", function()
		if footer.isGear then
			local state = footer.heldState or footer.shownState
			if state and state.mode == "ah" then Planner.StartPurchase(state.purchase) end
		elseif footer.isVendorSell then
			Planner.SellVendorItems()
		elseif footer.isVendorBuy then
			Planner.BuyFromMerchant(footer.shownState.offers)
		elseif footer.isSelling then
			Planner.DoSellingNext()
		elseif Planner.ProfessionsNextAction(true) then
			-- While held, the click buys what the button shows.
			Planner.ProfessionsActionClick(false, footer.heldState)
		end
	end, nil, 40)
	footer.button:SetPoint("BOTTOMRIGHT")
	Style.SetTooltip(footer.button, function() return footer.tooltipTitle, footer.tooltip end)
	Planner.HoldWhileHovered(footer.button)
	footer.craftBar = Planner.CreateCraftBar(footer.button)
	footer.secondButton = Style.Button(footer, "", "secondary", function()
		if Planner.ProfessionsNextAction(true) then Planner.ProfessionsActionClick(true) end
	end, nil, 40)
	footer.secondButton:SetPoint("BOTTOMLEFT")
	Style.SetTooltip(footer.secondButton, function() return footer.secondTooltipTitle, footer.secondTooltip end)
	-- Using a pattern or book is protected: a secure item button over the primary, like the tab's.
	footer.useItem = CreateFrame("Button", nil, footer.button, "SecureActionButtonTemplate")
	footer.useItem:RegisterForClicks("AnyUp", "AnyDown")
	footer.useItem:SetAttribute("type1", "item")
	footer.useItem:Hide()
	Planner.secureButtons[footer.useItem] = footer.button
	for _, scriptName in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		footer.useItem:SetScript(scriptName, function() footer.button:GetScript(scriptName)(footer.button) end)
	end
	-- Selling's Disenchant: the tab's secure button, over this primary.
	footer.disenchant = Planner.CreateDisenchantButton(footer.button)
	local function fit(buttonState, buttonWidth, moneyLook)
		local label, priceText = buttonState.label or "", buttonState.price and Style.GoldText(buttonState.price, moneyLook) or nil
		local labelWidth = textWidth("bodySemibold", label) + 36
		local priceWidth = priceText and (6 + textWidth("body", priceText)) or 0
		-- Like the tab's footer: the price goes first, then the label gives way to its short form,
		-- the other way round for a vendor item at AH.
		if labelWidth + priceWidth > buttonWidth and buttonState.shortLabel then
			if labelWidth <= buttonWidth and not buttonState.vendorTotal then priceText = nil else label = buttonState.shortLabel end
			if buttonWidth > 0 and textWidth("bodySemibold", label) + 36 + priceWidth > buttonWidth then priceText = nil end
		end
		return label, priceText
	end
	-- state: a bar state of the Professions tab, or the Selling button (isSelling).
	function footer:Fill(state)
		self.heldState = state and state.isHeld and state or nil
		Planner.SetDisenchantTarget(self.disenchant, state and state.disenchantRow or nil)
		if not (state and (state.label or state.second)) then return false end
		self.isSelling = state.isSelling or false
		self.isVendorSell = state.isVendorSell or false
		self.isVendorBuy = state.isVendorBuy or false
		self.isGear = state.isGear or false
		self.shownState = state
		local lineState = state.second and state.second.mode == "away" and state.second or state
		-- A Skill up craft says where it stops, as on the tab.
		local stopSkill = not lineState.title and not state.itemCount and state.stopSkill or nil
		self.left:SetShown(state.itemCount ~= nil or stopSkill ~= nil or (lineState.title ~= nil and not lineState.place))
		self.right:SetShown(state.itemCount ~= nil or stopSkill ~= nil)
		self.link:SetShown(lineState.place ~= nil)
		self.linkVerb:SetShown(false)
		if not lineState.place then Planner.HideMorePlaceLinks(self) end
		-- Without the line its card wraps only the buttons.
		local height = (self.left:IsShown() or self.link:IsShown()) and 88 or 40
		self:SetHeight(height)
		parent:SetHeight(height + 2 * cardPadding)
		if stopSkill then
			self.left:SetText("Skill " .. Style.Colorize("text", state.skillNow) .. " / " .. state.skillMax)
			Style.SetTextColor(self.left, "textDim")
			self.right:SetText("Stops at " .. Style.Colorize("text", stopSkill))
		elseif state.itemCount then
			self.left:SetText("Item " .. state.itemIndex .. " of " .. state.itemCount)
			Style.SetTextColor(self.left, "textDim")
			self.right:SetText(state.leftTotal and (Style.GoldText(state.leftTotal) .. " left") or "")
		elseif lineState.place then
			local moreHeight = Planner.FillPlaceLine(self, lineState, footerWidth)
			self:SetHeight(height + moreHeight)
			parent:SetHeight(height + moreHeight + 2 * cardPadding)
		elseif lineState.title then
			self.left:SetText(Planner.PlaceLineText(lineState))
			Style.SetTextColor(self.left, "amber")
		end
		-- At AH each row of its list has its own Buy, so the second button keeps only what no row does (Craft, Open).
		local second = state.second and state.second.label and not (self.hasRowBuy and state.second.mode == "ah" and not state.second.title) and state.second or nil
		self.secondButton:SetShown(second ~= nil)
		local primaryWidth = footerWidth
		if second then
			local secondLabel, secondPrice = fit(second, 0)
			Planner.SetSecondLabel(self.secondButton, second, secondLabel, secondPrice)
			self.secondButton:SetEnabled(second.isEnabled)
			primaryWidth = footerWidth - self.secondButton:GetWidth() - 8
			self.secondTooltipTitle = secondLabel ~= second.label and second.label or nil
			self.secondTooltip = InCombatLockdown() and "Not in combat" or second.blocker or (second.stopSkill and Planner.CraftStopTooltip(second)) or nil
			self.secondTooltipTitle = self.secondTooltipTitle or (self.secondTooltip and secondLabel) or nil
		end
		local label, priceText = fit(state, primaryWidth, "plain")
		self.craftBar:SetButtonWanted(state.label ~= nil, not self.isSelling and not self.isGear and not self.isVendorBuy)
		self.button:SetLabel(label, priceText)
		self.button:SetWidth(primaryWidth)
		self.button:SetEnabled(state.isEnabled)
		if not InCombatLockdown() then
			self.useItem:SetAttribute("item", state.mode == "learn" and ("item:" .. state.itemID) or nil)
			-- Combat may have left it on UIParent: anchored there it would cover the screen.
			self.useItem:SetParent(self.button)
			self.useItem:SetAllPoints()
			self.useItem:SetShown(state.mode == "learn")
		end
		Planner.SetLeaveForm(self.button, state.mode == "craft" and state.isEnabled == true)
		Planner.SetLeaveForm(self.secondButton, second ~= nil and second.mode == "craft" and second.isEnabled == true)
		self.tooltipTitle = label ~= state.label and state.label or nil
		self.tooltip = state.blocker or (state.mode == "train" and "Stops when your money runs out.")
			or (state.stopSkill and Planner.CraftStopTooltip(state))
			or (state.mode == "vendor" and "Stops when bags are full or money runs out.") or nil
		if InCombatLockdown() then self.tooltip = "Not in combat" end
		self.tooltipTitle = self.tooltipTitle or (self.tooltip and label) or nil
		self:Show()
		return true
	end
	return footer
end

----------------------------------------------------------------------------------------------------
-- What the views list
----------------------------------------------------------------------------------------------------
-- The open windows' views, in a fixed order.
local function openViews()
	local views = {}
	local plan = Planner.isAuctionHouseOpen and Planner.ResolvePlan()
	local isOpen = { craft = Planner.OpenProfessionSkillLine() ~= nil, ah = Planner.isAuctionHouseOpen,
		gear = plan and Planner.GearBands(plan.classFile, plan.specName) ~= nil, vendor = Planner.isMerchantOpen,
		trainer = Planner.isTrainerOpen }
	for _, view in ipairs(viewOrder) do
		if isOpen[view] then views[#views + 1] = view end
	end
	return views
end

-- The AH reagents: bought ones stay, in the mail, so the count goes up as you buy.
local function auctionList(state)
	local section = Planner.ShoppingSection(state.rows, "ah")
	if #section.rows == 0 then return nil end
	local purchase = state.barState and state.barState.mode == "ah" and state.barState.purchase
	local rows, watchedItemIDs = {}, {}
	for _, row in ipairs(section.rows) do
		if row.buy > 0 and row.itemID and not row.itemKey then watchedItemIDs[#watchedItemIDs + 1] = row.itemID end
		rows[#rows + 1] = { itemID = row.itemID, name = Planner.ItemName(row), mid = haveNeedText(row.have, row.need),
			right = row.buy > 0 and (row.total and Style.GoldText(row.total) or Style.Colorize("amber", "No price")) or nil,
			isSelected = purchase and purchase.itemID == row.itemID or false,
			-- Buy on the row, at AH only: the mini shows this list away from it too.
			shoppingRow = Planner.isAuctionHouseOpen and row.buy > 0 and row.itemID and row or nil }
	end
	return { glyph = "auction", caption = "Buy", captionRight = section.total > 0 and Style.GoldText(section.total) or nil, rows = rows,
		watchedItemIDs = watchedItemIDs }
end

-- What this vendor sells of your short consumables (Restock) and of the path's reagents still to buy ("Cooking
-- reagents"), each its own list so a row says what it is for, and the footer's button for both. A reagent that is also
-- a consumable to restock is bought once, for the carry count.
local function vendorBuyLists(state)
	local restockOffers, countsByItemID = Planner.RestockOffers()
	local offers, offeredIDs, reagentOffers = {}, {}, {}
	for _, offer in ipairs(restockOffers) do
		offers[#offers + 1], offeredIDs[offer.itemID] = offer, true
	end
	local rowByItemID = {}
	for _, row in ipairs(state and state.rows or {}) do rowByItemID[row.itemID] = row end
	for _, offer in ipairs(state and state.barState and state.barState.mode == "vendor" and state.barState.offers or {}) do
		if not offeredIDs[offer.itemID] then
			offers[#offers + 1] = offer
			reagentOffers[#reagentOffers + 1] = offer
		end
	end
	if #offers == 0 then return nil, nil, nil end
	local function list(caption, listOffers, countsOf)
		if #listOffers == 0 then return nil end
		local rows, total = {}, 0
		for _, offer in ipairs(listOffers) do
			local counts = countsOf[offer.itemID]
			rows[#rows + 1] = { itemID = offer.itemID, name = offer.name, mid = counts and haveNeedText(counts.have, counts.need) or nil, right = Style.GoldText(offer.total) }
			total = total + offer.total
		end
		return { glyph = "vendor", caption = caption, captionRight = Style.GoldText(total), rows = rows }
	end
	-- The path's Craft keeps its place beside Buy.
	local buyState = Planner.VendorBuyState(offers)
	buyState.second = state and state.barState and state.barState.mode == "vendor" and state.barState.second or nil
	return list("Restock", restockOffers, countsByItemID), list(state and (state.profession.name .. " reagents") or "Reagents", reagentOffers, rowByItemID), buyState
end

local function trainerList(state)
	local services = Planner.TrainerServices(state.route, state.profession, state.steps)
	local iconByName = {}
	for _, step in ipairs(state.steps) do iconByName[step.recipe] = Planner.StepIcon(step) end
	local rows, total = {}, 0
	for _, service in ipairs(services) do
		rows[#rows + 1] = { icon = service.isRank and state.profession.icon or iconByName[service.name] or 134400, name = service.name,
			right = service.cost > 0 and Style.GoldText(service.cost) or nil }
		total = total + service.cost
	end
	return { glyph = "pin", caption = UnitName("npc") or "Trainer", captionRight = total > 0 and Style.GoldText(total) or nil, rows = rows }, #services
end

----------------------------------------------------------------------------------------------------
-- The Gear view: the Gear tab's upgrades at AH as a list, the biggest first
----------------------------------------------------------------------------------------------------
local gearRowHeight, gearMarkSize, gearGainWidth = 52, 28, 58
local function createGearCard(parent)
	local card = Style.Card(parent)
	card:SetWidth(cardWidth)
	card.caption = Style.Caption(card, "Upgrades at AH")
	card.caption:SetPoint("TOPLEFT", cardPadding, -cardPadding - 5)
	card.check = Style.Button(card, "Check AH", "secondary", function() card.checkState.Start() end, "auction", 28)
	card.check:SetPoint("TOPRIGHT", -cardPadding, -cardPadding)
	Style.SetTooltip(card.check, function() return "Check AH", card.checkState.tooltip end)
	card.empty = Style.Wrap(Style.Text(card, Style.size.body, "textDim"))
	card.empty:SetPoint("TOPLEFT", cardPadding, -cardPadding - 40)
	card.empty:SetWidth(cardWidth - 2 * cardPadding)
	card.empty:SetText("Nothing better at AH, or no prices yet.")
	card.rows = {}
	local nameWidth = cardWidth - 2 * cardPadding - 32 - 10 - gearGainWidth - 8 - gearMarkSize - 8
	local function rowAt(index)
		local row = card.rows[index]
		if row then return row end
		row = CreateFrame("Button", nil, card)
		row.isMiniGearRow = true
		row:SetWidth(cardWidth - 2 * (cardPadding - 6))
		Style.AddHighlight(row, 0.05)
		row.icon = Style.Icon(row, 32)
		row.icon:SetPoint("LEFT", 6, 0)
		row.name = Style.Wrap(Style.Text(row, Style.size.body))
		row.name:SetWidth(nameWidth)
		row.detail = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
		row.detail:SetWidth(nameWidth)
		row.mark = Style.PickMark(row, gearMarkSize)
		row.mark:SetPoint("RIGHT", -4, 0)
		row.gain = Style.Text(row, Style.size.body, "text", true)
		row.gain:SetJustifyH("RIGHT")
		row.gain:SetWidth(gearGainWidth)
		row.gain:SetPoint("RIGHT", row.mark, "LEFT", -8, 0)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if button == "RightButton" then Planner.SearchGearOption(self.offer.option) return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			Planner.ToggleAuctionUpgrade(card.guid, self.offer)
			Planner.RefreshMini()
		end)
		row:HookScript("OnEnter", function(self) Planner.ShowGearOptionTooltip(self, self.offer.option, self.offer.entry.item, "ANCHOR_RIGHT") end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		card.rows[index] = row
		return row
	end
	function card:Fill(shopping, offers)
		self.guid = Planner.GearPlanKey(shopping.plan)
		self.checkState = Planner.GearCheckState(shopping)
		self.check:SetLabel(self.checkState.shortLabel)
		self.check:SetEnabled(self.checkState.isEnabled)
		self.empty:SetShown(#offers == 0)
		local y = cardPadding + 36
		for index, offer in ipairs(offers) do
			local row = rowAt(index)
			local look = Planner.AuctionUpgradeLook(offer, shopping.plan.classFile)
			row.offer = offer
			row.icon:SetIcon(C_Item.GetItemIconByID(offer.entry.item.itemID), look.quality)
			row.name:SetText(look.name)
			Style.SetQualityColor(row.name, look.quality)
			local detail = look.slotLabel .. " · Level " .. offer.start .. " · " .. look.priceText
			row.detail:SetText(detail)
			row.gain:SetText(look.gainText)
			Style.SetTextColor(row.gain, look.gainColor)
			row.mark:SetPicked(offer.isPicked)
			local nameHeight = 20 * Style.LineCount(measures.body, look.name, nameWidth)
			local detailHeight = 18 * Style.LineCount(measures.caption, plainText(detail), nameWidth)
			local height = math.max(gearRowHeight, nameHeight + detailHeight + 12)
			local top = math.floor((height - nameHeight - detailHeight) / 2)
			row.name:ClearAllPoints()
			row.name:SetPoint("TOPLEFT", 48, -top)
			row.detail:ClearAllPoints()
			row.detail:SetPoint("TOPLEFT", 48, -top - nameHeight)
			row:SetHeight(height)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", cardPadding - 6, -y)
			row:Show()
			y = y + height
		end
		for index = #offers + 1, #self.rows do self.rows[index]:Hide() end
		if #offers == 0 then y = y + 28 end
		self:SetHeight(y + cardPadding - 6)
		self:Show()
		return y + cardPadding - 6
	end
	return card
end

----------------------------------------------------------------------------------------------------
-- The window
----------------------------------------------------------------------------------------------------
local stepCard, nextCard, messageCard, listCard, restockCard, sellingCard, vendorCard, switchByKey, footerCard, footer, sessionCard, castCard, watchRow, gearCard

local function savePosition()
	local point, _, relativePoint, x, y = mini:GetPoint()
	ForeverPlannerDB.settings.miniPosition = { point = point, relativePoint = relativePoint, x = x, y = y }
end

local function createMini()
	mini = CreateFrame("Frame", "ForeverPlannerMini", UIParent)
	mini:SetSize(windowWidth, 200)
	mini:SetFrameStrata("MEDIUM")
	mini:SetToplevel(true)
	mini:SetClampedToScreen(true)
	mini:SetMovable(true)
	mini:EnableMouse(true)
	mini:RegisterForDrag("LeftButton")
	mini:SetScript("OnDragStart", mini.StartMoving)
	mini:SetScript("OnDragStop", function()
		mini:StopMovingOrSizing()
		Style.SnapWindow(mini)
		savePosition()
	end)
	tinsert(UISpecialFrames, "ForeverPlannerMini")
	mini.background = Style.RoundedFill(mini, Style.radius.window)
	mini.background:SetColor("window", 1)
	Style.RoundedBorder(mini, Style.radius.window, "white", 0.09)
	Style.Shadow(mini, 32, Style.radius.window)
	local position = ForeverPlannerDB.settings.miniPosition
	if position then
		mini:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
	else
		mini:SetPoint("CENTER", 360, 80)
	end
	mini:Hide()

	header = {}
	header.openButton = Planner.CreateOpenProfessionButton(mini, 40)
	header.openButton:SetPoint("TOPLEFT", padding, -headerTop)
	header.appIcon = Style.Icon(mini, 40)
	header.appIcon:SetPoint("TOPLEFT", padding, -headerTop)
	header.appIcon:SetIcon(Planner.APP_ICON)
	header.close = Style.GlyphButton(mini, "close", function() mini:Hide() end)
	-- Where the full window has its close button, so both windows line up when they switch.
	header.close:SetPoint("TOPRIGHT", -6, -6)
	mini.closeButton = header.close
	-- The full window hides the mini and takes its place.
	header.expand = createExpandButton(mini, function()
		local source = autoOpenedBy
		if source then
			-- Only AH remembers it: the other windows always open the mini.
			if source == "auctionHouse" then ForeverPlannerDB.settings.openFullWith.auctionHouse = true end
			local frames = { profession = ProfessionsFrame, auctionHouse = AuctionHouseFrame, vendor = MerchantFrame, trainer = ClassTrainerFrame }
			Planner.OpenFullWith(source, frames[source], source == "profession" and Planner.WindowState().professionName or nil)
		else
			Planner.ShowProfessions()
		end
		-- From the Gear view to the Gear tab.
		if shownView == "gear" and ForeverPlannerFrame:IsShown() then Planner.ShowGear() end
		if ForeverPlannerFrame:IsShown() then Planner.SwitchWindow(ForeverPlannerFrame, ForeverPlannerFrame.closeButton, mini, header.close) end
	end)
	header.expand:SetPoint("RIGHT", header.close, "LEFT", -4, 0)
	Style.SetTooltip(header.expand, function() return "Full planner" end)
	header.name = Style.Text(mini, Style.size.title, "title", true)
	header.ready = Planner.CreateReadyButton(mini, false)
	header.ready:SetPoint("TOPRIGHT", -padding, -headerTop)
	-- The name ends where the ready button starts; without a skill under it, it stands at the icon's middle.
	function header.PlaceName()
		local top = -headerTop - (header.skill:IsShown() and 0 or 9)
		header.name:SetPoint("TOPLEFT", padding + 40 + 12, top)
		header.name:SetPoint("TOPRIGHT", header.ready:IsShown() and -padding - 28 - 12 or -padding, top)
	end
	header.ready:HookScript("OnShow", header.PlaceName)
	header.ready:HookScript("OnHide", header.PlaceName)
	-- Whom the mini plans for, the same pick as the full window's, up to the expand button.
	header.planFor = Planner.CreatePlanPicker(mini, windowWidth - padding - 6 - 28 - 4 - 28 - 8)
	header.planFor:SetPoint("TOPLEFT", padding, -6)
	header.skill = Style.Text(mini, Style.size.body, "textDim")
	header.skill:SetPoint("TOPLEFT", header.name, "BOTTOMLEFT", 0, -2)
	header.bar = Style.Bar(mini, 3, "gold")
	header.bar:SetPoint("TOPLEFT", padding, -headerTop - 52)
	header.bar:SetPoint("TOPRIGHT", -padding, -headerTop - 52)

	-- As tall as the full planner; what does not fit scrolls, the footer stays at the bottom.
	footerCard = Style.Card(mini)
	footerCard:SetPoint("BOTTOMLEFT", padding, padding)
	footerCard:SetSize(cardWidth, 88 + 2 * cardPadding)
	footer = createFooter(footerCard)
	footer:SetPoint("BOTTOMLEFT", cardPadding, cardPadding)
	area = Style.ScrollArea(mini)
	area:SetPoint("TOPLEFT", padding, -headerTop - 67)
	area:SetWidth(cardWidth)
	body = area.content
	body:SetWidth(cardWidth)
	stepCard = Planner.CreateStepCard(body)
	nextCard = createListCard(body)
	messageCard = createMessageCard(body)
	listCard = createListCard(body)
	restockCard = createListCard(body)
	sellingCard = createListCard(body)
	-- At the head of the AH view: Quick Buy (QuickBuy.lua) on the left, the AH watch (AuctionWatch.lua) on the right.
	watchRow = CreateFrame("Frame", nil, body)
	watchRow:SetSize(cardWidth, 28)
	watchRow.control = Planner.CreateAuctionWatch(watchRow)
	watchRow.control:SetPoint("RIGHT", -4, 0)
	watchRow.quickBuy = Style.Button(watchRow, "Quick Buy", "quiet", function() Planner.ShowQuickBuy() end, "coin", 24)
	watchRow.quickBuy:SetPoint("LEFT")
	Style.SetTooltip(watchRow.quickBuy, function() return "Buy one item under your price, one press at a time" end)
	-- At a vendor: the Selling tab's icons of the items with a V (Planner.CreateVendorCard).
	vendorCard = Style.Card(body)
	vendorCard:SetWidth(cardWidth)
	vendorCard.caption = Style.Text(vendorCard, Style.size.caption, "gold", true)
	vendorCard.caption:SetPoint("TOPLEFT", cardPadding, -cardPadding)
	vendorCard.caption:SetText("TO VENDOR")
	vendorCard.content = CreateFrame("Frame", nil, vendorCard)
	vendorCard.content:SetPoint("TOPLEFT", cardPadding, -cardPadding - 26)
	vendorCard.content:SetSize(cardWidth - 2 * cardPadding, 1)
	vendorCard.Fill = Planner.CreateVendorCard(vendorCard.content, "ANCHOR_RIGHT")
	switchByKey = {}

	mini:SetScript("OnShow", function()
		-- "Saved 2 h ago" in the picker's tooltip is read again.
		header.planVersion = nil
		Planner.RefreshMini()
	end)
	mini:SetScript("OnHide", function() autoOpenedBy = nil end)
end

-- The view switch for these views, made once per set.
local function switchFor(views)
	local key = table.concat(views, ",")
	if not switchByKey[key] then
		local labels = {}
		for index, view in ipairs(views) do labels[index] = viewLabels[view] end
		local segment = Style.Segment(body, labels, function(index)
			pickedView = views[index]
			Planner.RefreshMini()
		end)
		switchByKey[key] = segment
	end
	return switchByKey[key]
end

-- At a vendor the mini is Vendor, in the Gear view it is Gear: no profession in the header.
local function fillPlainHeader(title)
	header.openButton:Hide()
	header.appIcon:Show()
	header.appIcon:SetIcon(Planner.APP_ICON)
	header.name:SetText(title)
	header.skill:Hide()
	header.PlaceName()
	header.bar:Hide()
end

-- maxText: what the skill counts up to, the trained cap unless given (Fishing's session shows its rank's cap).
local function fillHeader(state, maxText)
	local profession = state and state.profession
	if not profession then
		local plan = Planner.ResolvePlan()
		local professionName = Planner.WindowState().professionName
		for _, candidate in ipairs(plan.professions) do
			if candidate.name == professionName then profession = candidate end
		end
	end
	-- You can open only your own profession; the picker hides for a fishing session, which is yours.
	local isOpenable = profession ~= nil and not profession.isPlanned and (Planner.IsPlanForThisCharacter() or not header.planFor:IsShown())
	header.openButton:SetShown(isOpenable)
	header.appIcon:SetShown(not isOpenable)
	if isOpenable then header.openButton:SetProfession(profession) end
	if profession then header.appIcon:SetIcon(profession.icon) else header.appIcon:SetIcon(Planner.APP_ICON) end
	header.name:SetText(profession and profession.name or "Fika Planner")
	header.skill:SetShown(profession ~= nil and not profession.isPoisons)
	header.PlaceName()
	header.skill:SetText(profession and (profession.rank .. " / " .. (maxText or (profession.max or 0) > 0 and profession.max or maxSkill)) or "")
	header.bar:SetShown(profession ~= nil and not profession.isPoisons)
	header.bar:SetProgress(profession and math.min(1, profession.rank / maxSkill) or 0)
	return profession
end

-- The next steps after the current one: up to two.
local function nextStepsList(state)
	local rows = {}
	for index = 2, math.min(3, #state.steps) do
		local step = state.steps[index]
		rows[#rows + 1] = { itemID = step.itemID, icon = Planner.StepIcon(step), name = Planner.StepTitle(step), mid = rangeText(step.from, step.to),
			right = "×" .. step.crafts }
	end
	if #rows == 0 then return nil end
	return { rows = rows }
end

-- At AH: only your items to post or disenchant (Selling.lua), the button's row picked.
local function sellingList(selling)
	if selling.actionCount == 0 then return nil end
	local rows = {}
	for _, row in ipairs(selling.actionRows) do
		rows[#rows + 1] = { itemID = row.itemID, name = row.name, chipKind = row.chipKind, chipText = row.chipText, isSelected = row == selling.target }
	end
	return { glyph = "auction", caption = "Selling", rows = rows }
end

local function drawMini()
	-- A live fishing session shows when no profession window, AH, vendor or trainer is open.
	local fishing, fishingProfession
	if #openViews() == 0 and Planner.LiveFishingInfo then fishing, fishingProfession = Planner.LiveFishingInfo() end
	local state = Planner.ProfessionsNextAction and Planner.ProfessionsNextAction(true)
	local views, view = openViews(), "none"
	local trainerView, trainerCount = nil, 0
	if Planner.isTrainerOpen and state then trainerView, trainerCount = trainerList(state) end
	if #views > 0 then
		view = views[1]
		for _, candidate in ipairs(views) do
			if candidate == newestView then view = candidate end
		end
		-- A trainer with nothing to train comes first only when the player picks it.
		if view == "trainer" and trainerCount == 0 then view = views[1] ~= "trainer" and views[1] or "none" end
		for _, candidate in ipairs(views) do
			if candidate == pickedView then view = candidate end
		end
	end
	shownView = view
	if header.planVersion ~= Planner.planVersion then
		header.planVersion = Planner.planVersion
		header.planFor:Fill(Planner.ResolvePlan())
	end
	-- A fishing session is always the logged-in character's.
	header.planFor:SetShown(not fishing)
	-- The Gear view needs no profession.
	local gearShopping = view == "gear" and not fishing and Planner.GearShopping(Planner.ResolvePlan()) or nil
	local profession
	if gearShopping then
		fillPlainHeader("Gear")
	elseif view == "vendor" and not fishing then
		fillPlainHeader("Vendor")
	else
		profession = fillHeader(fishing and fishingProfession and { profession = fishingProfession } or state,
			fishing and fishingProfession and fishingProfession.max or nil)
	end
	-- The switch, the vendor rows and the footer take clicks, drags and typing: hidden only when this draw does not show them.
	local shownSegment, isVendorCardShown, isFooterShown, isListCardShown, isRestockCardShown
	if sessionCard then sessionCard:Hide() end
	if castCard then castCard:Hide() end
	stepCard:Hide()
	nextCard:Hide()
	messageCard:Hide()
	sellingCard:Hide()
	watchRow:Hide()
	-- Its rows take clicks: hidden only when this draw does not show them.
	if gearCard and not gearShopping then gearCard:Hide() end
	local isAuctionListShown = false
	local selling, sale, vendorBuyState
	local y = 0
	local function place(frame, height)
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", 0, -y)
		y = y + height + gap
	end
	-- Fishing shows only with no window open, so never with the switch.
	if #views > 1 then
		shownSegment = switchFor(views)
		for index, candidate in ipairs(views) do
			if candidate == view then shownSegment:Select(index) end
			if candidate == "trainer" then shownSegment:SetBadge(index, trainerCount) end
			if candidate == "gear" then shownSegment:SetBadge(index, Planner.HugeAuctionUpgradeCount(view == "gear")) end
		end
		shownSegment:Show()
		place(shownSegment, shownSegment:GetHeight())
	end
	if fishing then
		-- A live fishing session's panel (FishingSession.lua) in a card, built on its first draw.
		if not sessionCard then
			sessionCard = Style.Card(body)
			sessionCard:SetWidth(cardWidth)
			sessionCard.panel = Planner.CreateFishingSessionPanel(sessionCard)
			sessionCard.panel:SetPoint("TOPLEFT", cardPadding, -cardPadding)
		end
		sessionCard:Show()
		local height = sessionCard.panel.Fill(fishing, cardWidth - 2 * cardPadding)
		sessionCard:SetHeight(height + 2 * cardPadding)
		place(sessionCard, height + 2 * cardPadding)
		-- The cast in its own card at the bottom, where the footer is.
		if not castCard then
			castCard = Style.Card(mini)
			castCard:SetPoint("BOTTOMLEFT", padding, padding)
			castCard.cast = Planner.CreateFishingCast(castCard)
			castCard:SetSize(cardWidth, castCard.cast:GetHeight() + 2 * cardPadding)
			castCard.cast:SetPoint("BOTTOMLEFT", cardPadding, cardPadding)
			castCard.cast:SetPoint("BOTTOMRIGHT", -cardPadding, cardPadding)
		end
		castCard:Show()
		castCard.cast:Show()
		castCard.cast.Update(fishing.action)
		if not InCombatLockdown() then footer.useItem:Hide() end
		Planner.SetDisenchantTarget(footer.disenchant, nil)
	elseif gearShopping then
		gearCard = gearCard or createGearCard(body)
		local _, offers = Planner.AuctionUpgrades(gearShopping)
		place(gearCard, gearCard:Fill(gearShopping, offers))
		-- The gold button buys the picks one after another, like the Gear tab's shopping list.
		local rows = Planner.GearShoppingRows(gearShopping.range, gearShopping.ownership, Planner.PlanFavor(gearShopping.plan), gearShopping.enchantRows)
		local buyState = Planner.BuyActionBarState(rows)
		if buyState and buyState.mode == "ah" then
			buyState.isGear, footer.hasRowBuy = true, false
			isFooterShown = footer:Fill(Planner.HoldBuyTarget(footer, buyState))
		end
		if not InCombatLockdown() then footer.useItem:Hide() end
		Planner.SetDisenchantTarget(footer.disenchant, nil)
	elseif not state and view ~= "vendor" then
		place(messageCard, messageCard:Fill(profession and ("No path for " .. profession.name .. " yet") or "No crafting profession"))
		if not InCombatLockdown() then footer.useItem:Hide() end
		Planner.SetDisenchantTarget(footer.disenchant, nil)
	else
		local function placeList(list)
			if list then
				isListCardShown = true
				place(listCard, listCard:Fill(list))
			end
		end
		-- At AH and a vendor the picked character's list stands under your own (Selling, To vendor, Restock): its class
		-- icon says whose it is.
		local function markPlanned(list)
			if list and not Planner.IsPlanForThisCharacter() then list.classFile = header.planFor.classFile end
			return list
		end
		if view == "craft" or view == "none" then
			if state.currentStep then
				place(stepCard, stepCard:Fill(state))
			else
				place(messageCard, messageCard:Fill("Done", "green"))
			end
			if view == "craft" then
				local nextList = state.currentStep and not state.isGold and nextStepsList(state)
				if nextList then place(nextCard, nextCard:Fill(nextList)) end
			else
				placeList(auctionList(state))
			end
		elseif view == "ah" then
			watchRow:Show()
			place(watchRow, watchRow:GetHeight())
			watchRow.control:Fill(cardWidth - 8 - watchRow.quickBuy:GetWidth() - 12)
			selling = Planner.SellingRows()
			local list = sellingList(selling)
			if list then place(sellingCard, sellingCard:Fill(list)) end
			local buyList = auctionList(state)
			-- The AH watch searches its rows while this card shows.
			isAuctionListShown = buyList ~= nil
			Planner.SetWatchedShoppingItems(listCard, buyList and buyList.watchedItemIDs or {})
			placeList(markPlanned(buyList))
		elseif view == "vendor" then
			-- What to sell first, like the Selling tab at a vendor; then what this vendor sells to restock and for the path.
			sale = Planner.VendorSale()
			local restockList, reagentList
			restockList, reagentList, vendorBuyState = vendorBuyLists(state)
			local rowsHeight = vendorCard.Fill(sale, cardWidth - 2 * cardPadding)
			if rowsHeight > 0 then
				vendorCard.content:SetHeight(rowsHeight)
				isVendorCardShown = true
				vendorCard:SetHeight(rowsHeight + 26 + 2 * cardPadding)
				vendorCard:Show()
				place(vendorCard, rowsHeight + 26 + 2 * cardPadding)
			elseif not vendorBuyState then
				place(messageCard, messageCard:Fill("Nothing to sell"))
			end
			if restockList then
				isRestockCardShown = true
				place(restockCard, restockCard:Fill(restockList))
			end
			placeList(markPlanned(reagentList))
		elseif view == "trainer" then
			if trainerCount > 0 then placeList(trainerView) else place(messageCard, messageCard:Fill("Nothing to train for " .. state.profession.name)) end
		end
		local button = view == "ah" and selling and selling.button
		-- Read now, like the tab's footer: combat changes it without a new view.
		local blocker = button and Planner.SellingActionBlocker(button.row)
		local footerState = button and { label = button.label, shortLabel = button.shortLabel, price = button.price, isEnabled = blocker == nil,
			blocker = blocker, isSelling = true, disenchantRow = button.isDisenchant and button.row or nil } or state and state.barState
		if view == "vendor" then
			-- At a vendor the footer sells first, then buys here: never the next step at another place.
			if sale.count > 0 then
				footerState = { label = Planner.VendorSellLabel(sale), shortLabel = "Sell " .. sale.count, price = sale.copper, isEnabled = not InCombatLockdown() and not Planner.IsVendorSaleRunning(),
					isSelling = true, isVendorSell = true }
			elseif vendorBuyState then
				footerState = vendorBuyState
				footerState.isVendorBuy = true
			else
				footerState = nil
			end
		end
		footer.hasRowBuy = view == "ah" or view == "none"
		if footerState and not footerState.isSelling then footerState = Planner.HoldBuyTarget(footer, footerState) end
		isFooterShown = footer:Fill(footerState)
		if not isFooterShown and not InCombatLockdown() then footer.useItem:Hide() end
	end
	for _, segment in pairs(switchByKey) do
		if segment ~= shownSegment then segment:Hide() end
	end
	if not isVendorCardShown then vendorCard:Hide() end
	if not isListCardShown then listCard:Hide() end
	if not isRestockCardShown then restockCard:Hide() end
	if not isAuctionListShown then Planner.SetWatchedShoppingItems(listCard, {}) end
	if not isFooterShown then footer:Hide() end
	mini:SetHeight(Planner.windowHeight)
	footerCard:SetShown(footer:IsShown())
	local bottomCard = footer:IsShown() and footerCard or castCard and castCard:IsShown() and castCard
	area:SetPoint("BOTTOMLEFT", padding, padding + (bottomCard and bottomCard:GetHeight() + gap or 0))
	area:SetContentHeight(math.max(0, y - gap))
end

-- Redraws the shown mini planner. In combat a failed redraw keeps the last drawing, like the window.
function Planner.RefreshMini()
	if not (mini and mini:IsShown()) then return end
	if not pcall(drawMini) and not InCombatLockdown() then drawMini() end
end
Planner.RefreshMini = Planner.Measured("redraw:mini", Planner.RefreshMini)

-- The mini shows that profession's action button (or the craft bar in its place), not Selling's.
function Planner.IsMiniButtonShown(professionName)
	return footer ~= nil and footer:IsVisible() and not footer.isSelling and not footer.isGear and not footer.isVendorBuy and Planner.WindowState().professionName == professionName
		and (footer.button:IsVisible() or footer.secondButton:IsVisible() or footer.craftBar:IsVisible())
end

-- The Gear view also reads what the Gear tab reads.
function Planner.IsMiniGearShown()
	return Planner.IsMiniShown() and shownView == "gear"
end

function Planner.IsMiniShown()
	return mini ~= nil and mini:IsShown()
end

-- The window that opened it, nil when the player did.
function Planner.MiniOpenedBy()
	return mini and mini:IsShown() and autoOpenedBy or nil
end

-- source: the window that just opened ("profession", "auctionHouse", "vendor", "trainer"), its view comes first.
-- isAutomatic: opened by that window, so it closes with it; a mini the player opened stays the player's.
function Planner.ShowMini(source, isAutomatic)
	if not mini then createMini() end
	if source then
		newestView, pickedView = viewBySource[source], nil
		area:ScrollToTop()
	end
	if not isAutomatic then
		autoOpenedBy = nil
	elseif not mini:IsShown() or autoOpenedBy then
		autoOpenedBy = source
	end
	-- The levels to shop for start at yours again when you passed the picked one, like at the window's open.
	local windowState = Planner.WindowState()
	if not mini:IsShown() and windowState.gearLevel and windowState.gearLevel < Planner.ResolvePlan().level then windowState.gearLevel = nil end
	-- An open mini keeps its size and place, also while it slides in after a shrink.
	if mini:IsShown() then
		Planner.RefreshMini()
		return
	end
	mini:SetScale(ForeverPlannerDB.settings.windowScale * Style.PixelScale())
	Style.SnapWindow(mini)
	mini:Show()
end

-- Every Fishing cast opens the mini planner on the session when no planner window is open. Never in combat. A moment
-- later, so a new session is saved first.
function Planner.NoteFishingCast()
	if InCombatLockdown() or not Planner.OpensByItselfWith("openWhileFishing") then return end
	C_Timer.After(0.2, function()
		if InCombatLockdown() or Planner.IsMiniShown() or (ForeverPlannerFrame and ForeverPlannerFrame:IsShown()) then return end
		-- Before the window was ever opened (after login or a reload) the tab the mini reads is not built yet.
		Planner.BuildWindowHidden()
		Planner.ShowMini(nil, false)
	end)
end

function Planner.HideMini()
	if mini then mini:Hide() end
end

-- A window closed. Opened by it, the mini goes on with another open window, or closes. The redraw waits for the
-- throttle: the vendor, trainer and AH events ask for it, the profession window here.
function Planner.CloseMiniWith(source)
	if not (mini and mini:IsShown()) then return end
	if autoOpenedBy == source then
		local views = openViews()
		if #views == 0 then
			mini:Hide()
			return
		end
		autoOpenedBy = sourceByView[views[#views]]
	end
	if source == "profession" then Planner.RequestRefresh() end
end
