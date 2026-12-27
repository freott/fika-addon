-- The card with numbered steps over the Upgrades view: copy a text, click through wowsims, paste its result. Run sims
-- (UpgradesView.lua) and Find best set (BestSetView.lua) fill it.

local _, Planner = ...
local Style = Planner.Style
local stepsWidth, stepsPadding, stepIndent = 780, 20, 40

-- A box whose text is only there to copy: a click selects all of it, and typing puts it back.
local function copyBox(parent)
	local box = Style.EditBox(parent, "")
	box:SetMaxLetters(0)
	box:SetMaxBytes(0)
	box:SetTextInsets(10, 72, 0, 0)
	local key = Style.Text(box, Style.size.caption, "faint")
	key:SetPoint("RIGHT", -10, 0)
	key:SetText("Ctrl+C")
	function box:SetCopyText(text)
		self.copyText = text
		self:SetText(text)
		self:SetCursorPosition(0)
	end
	-- Another text while the box is open: still selected.
	function box:UpdateCopyText(text)
		if text == self.copyText then return end
		self:SetCopyText(text)
		if self:HasFocus() then self:HighlightText() end
	end
	box:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
	box:HookScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
	box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
	box:HookScript("OnTextChanged", function(self, isUserInput)
		if not isUserInput then return end
		self:SetCopyText(self.copyText or "")
		self:HighlightText()
	end)
	return box
end

-- A box that takes a paste of megabytes: the game hands each pasted character to OnChar in one frame, so the text is
-- collected there, and the box itself keeps only its first bytes. The call per character is what freezes the game, so
-- it stops once the text has all that counts: the game drops the rest by itself.
-- newCheck() returns the function that says when.
local function pasteBox(parent, onPaste, newCheck)
	local box = Style.EditBox(parent, "Ctrl+V")
	box:SetMultiLine(true)
	box:SetMaxLetters(0)
	box:SetMaxBytes(64)
	box:SetScript("OnEnterPressed", nil)
	box:SetTextInsets(10, 10, 8, 8)
	box.hint:ClearAllPoints()
	box.hint:SetPoint("TOPLEFT", 10, -8)
	local characters, count, parts, isCollecting, isLastPart = {}, 0, {}, false, false
	local hasAll, collect
	local function finish()
		local text = table.concat(parts) .. table.concat(characters, "", 1, count)
		characters, count, parts, isCollecting, isLastPart = {}, 0, {}, false, false
		box:SetScript("OnChar", collect)
		box:SetText("")
		-- A key typed into the box is no paste.
		if #text > 20 and parent:IsShown() then onPaste(text) end
	end
	function collect(_, character)
		if not isCollecting then
			isCollecting, hasAll = true, newCheck()
			C_Timer.After(0, finish)
		end
		count = count + 1
		characters[count] = character
		if count == 8192 then
			parts[#parts + 1] = table.concat(characters, "", 1, count)
			count = 0
			-- One part more than the last one needed: a row can run into it.
			if isLastPart then
				box:SetScript("OnChar", nil)
			else
				isLastPart = hasAll((parts[#parts - 1] or ""):sub(-10) .. parts[#parts])
			end
		end
	end
	box:SetScript("OnChar", collect)
	return box
end

-- "Import > Addon > Paste": the site's buttons to click, in order.
local function clickPath(parent, labels)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(24)
	local left = 0
	for index, label in ipairs(labels) do
		if index > 1 then
			local arrow = Style.Glyph(row, "chevron", 12, "faint")
			arrow:SetRotation(math.pi / 2)
			arrow:SetPoint("LEFT", left + 6, 0)
			left = left + 24
		end
		local chip = Style.Chip(row, "neutral")
		chip:Set("neutral", label)
		Style.SetTextColor(chip.label, "text")
		chip:SetPoint("LEFT", left, 0)
		left = left + chip:GetWidth()
	end
	row:SetWidth(left)
	return row
end

-- A steps card in parent, hidden. Its maker adds the parts, then calls card.Finish(). card.SetMessage(text) shows what is wrong
-- under the last part; card.Close(isQuiet) closes it and calls card.onClose, unless isQuiet (a draw or a hide closes it).
function Planner.CreateSimSteps(parent, titleText)
	local catcher = CreateFrame("Button", nil, parent)
	catcher:SetAllPoints(parent)
	catcher:SetFrameLevel(parent:GetFrameLevel() + 55)
	Style.Fill(catcher, "BACKGROUND", "ink", 0.5):SetAllPoints(catcher)
	catcher:Hide()
	local card = CreateFrame("Frame", nil, parent)
	card:SetFrameLevel(parent:GetFrameLevel() + 60)
	card:SetWidth(stepsWidth)
	card:SetPoint("TOP", 0, -24)
	card:EnableMouse(true)
	Style.Popover(card)
	card:Hide()
	local caption = Style.Caption(card, titleText)
	caption:SetPoint("TOPLEFT", stepsPadding, -16)
	local close = Style.GlyphButton(card, "close", function() card.Close() end)
	close:SetPoint("TOPRIGHT", -8, -8)
	catcher:SetScript("OnClick", function() card.Close() end)

	local boxes = {}
	function card.CopyBox()
		boxes[#boxes + 1] = copyBox(card)
		return boxes[#boxes]
	end
	function card.PasteBox(onPaste, newCheck)
		boxes[#boxes + 1] = pasteBox(card, onPaste, newCheck)
		boxes[#boxes]:SetHeight(84)
		return boxes[#boxes]
	end
	function card.Path(labels)
		local row = clickPath(card, labels)
		row.isPath = true
		return row
	end
	local y, stepCount = 44, 0
	-- parts: frames with a height, one under the other; one with isPath keeps its own width.
	function card.AddStep(title, parts)
		stepCount = stepCount + 1
		local line = Style.Hairline(card)
		line:SetPoint("TOPLEFT", stepsPadding, -y)
		line:SetPoint("TOPRIGHT", -stepsPadding, -y)
		y = y + 14
		local badge = CreateFrame("Frame", nil, card)
		badge:SetSize(26, 26)
		badge:SetPoint("TOPLEFT", stepsPadding, -y)
		Style.Pill(badge, 26, "gold", 1)
		local digit = Style.Text(badge, Style.size.caption, "ink", true)
		digit:SetPoint("CENTER")
		digit:SetText(stepCount)
		local heading = Style.Text(card, Style.size.body, "text", true)
		heading:SetPoint("TOPLEFT", stepsPadding + stepIndent, -(y + 3))
		heading:SetText(title)
		y = y + 34
		for _, part in ipairs(parts) do
			part:SetPoint("TOPLEFT", stepsPadding + stepIndent, -y)
			if not part.isPath then part:SetPoint("TOPRIGHT", -stepsPadding, -y) end
			y = y + part:GetHeight() + 10
		end
		y = y + 4
	end
	-- The line under the last step takes room only while it says something.
	local message = Style.Wrap(Style.Text(card, Style.size.body, "amber"), 2)
	function card.SetMessage(text)
		message:SetText(text)
		message:SetShown(text ~= "")
		card:SetHeight(y + 4 + (text ~= "" and 48 or 0))
	end
	function card.Finish()
		message:SetPoint("TOPLEFT", stepsPadding + stepIndent, -y)
		message:SetWidth(stepsWidth - 2 * stepsPadding - stepIndent)
		message:SetHeight(44)
		card.SetMessage("")
	end
	function card.ShowCard(canClose)
		close:SetShown(canClose)
		catcher:SetShown(canClose)
		card:Show()
	end
	function card.Close(isQuiet)
		catcher:Hide()
		if not card:IsShown() then return end
		for _, box in ipairs(boxes) do box:ClearFocus() end
		card:Hide()
		if not isQuiet and card.onClose then card.onClose() end
	end
	return card
end

-- An item's icon with its quality. The quality comes with the item's data: asked for once, and the "items" redraw brings it.
function Planner.SetGearIcon(icon, itemID)
	local quality = select(3, C_Item.GetItemInfo(itemID))
	if not quality then Planner.RequestItemData(itemID) end
	icon:SetIcon(C_Item.GetItemIconByID(itemID), quality)
end
