-- The Poisons card's list (Professions tab, a rogue's poisons): a "TO CARRY" caption, then one row per poison family
-- (Planner.PoisonRows): icon, name, have/need under it, the crafts left right ("×28"), "Train" in amber for a recipe not
-- learned, a check when stocked (dim), or "–" for a poison with no count (dim). Hover turns the need into the shared
-- stepper, which sets the Consumables count. The row the button crafts gets a gold frame. Under them a fold with the lower
-- ranks, closed by default: dim rows, the count in the bags right.
local _, Planner = ...
local Style = Planner.Style

local rowHeight, lowerRowHeight, foldHeight, iconSize, captionHeight = 56, 44, 40, 32, 32
local fillColors = { full = "green", short = "amber", low = "redHi" }

-- owner: { ChangeCount(row, count), ShowTooltip(button, row), ToggleLowerRanks() }.
function Planner.CreatePoisonList(parent, owner)
	local list = CreateFrame("Frame", nil, parent)
	local caption = Style.Text(list, Style.size.caption, "gold", true)
	caption:SetPoint("TOPLEFT", 8, -6)
	caption:SetText("TO CARRY")
	local area = Style.ScrollArea(list)
	area:SetPoint("TOPLEFT", 0, -captionHeight)
	area:SetPoint("BOTTOMRIGHT", -12, 0)
	local rows = {}
	local function setHover(button, isHovered)
		local data = button.data
		local isStepper = isHovered or button.stepper.value:HasFocus()
		button.stepper:SetShown(isStepper)
		button.need:SetShown(not isStepper)
		if isStepper then button.stepper:Set(data.need, data.need > 0, true) end
	end
	local function row(index)
		if rows[index] then return rows[index] end
		local button = CreateFrame("Button", nil, area.content)
		button:RegisterForClicks("LeftButtonUp")
		button.frame = Style.RoundedBorder(button, Style.radius.control, "gold", 0)
		button.line = Style.Hairline(button, Style.tableLine.row)
		button.line:SetPoint("BOTTOMLEFT")
		button.line:SetPoint("BOTTOMRIGHT")
		button.icon = Style.Icon(button, iconSize)
		button.icon:SetPoint("LEFT", 8, 0)
		button.name = Style.Text(button, Style.size.body, "text")
		button.name:SetPoint("TOPLEFT", 8 + iconSize + 12, -9)
		button.have = Style.Text(button, Style.size.caption, "text")
		button.have:SetPoint("TOPLEFT", button.name, "BOTTOMLEFT", 0, -2)
		button.need = Style.Text(button, Style.size.caption, "text")
		button.need:SetPoint("LEFT", button.have, "RIGHT", 0, 0)
		button.stepper = Style.Stepper(button, 22, 40, function(delta) owner.ChangeCount(button.data, button.data.need + delta) end, function(value)
			if value ~= button.data.need then owner.ChangeCount(button.data, value) end
		end)
		button.stepper:SetPoint("LEFT", button.have, "RIGHT", 2, 0)
		button.stepper.value:HookScript("OnEditFocusLost", function() setHover(button, button:IsMouseOver()) end)
		button.stepper:Hide()
		button.crafts = Style.Text(button, Style.size.body, "title", true)
		button.crafts:SetPoint("RIGHT", -12, 0)
		button.check = Style.Glyph(button, "check", 16, "green")
		button.check:SetPoint("RIGHT", -12, 0)
		Style.AddHighlight(button, 0.06)
		-- Hover on any part of the row, the stepper too (never OnUpdate): leaving the row for its stepper keeps both.
		button:HookScript("OnEnter", function(self)
			setHover(self, true)
			owner.ShowTooltip(self, self.data)
		end)
		button:SetScript("OnLeave", function(self)
			if self:IsMouseOver() then return end
			setHover(self, false)
			GameTooltip:Hide()
		end)
		for _, part in ipairs({ button.stepper, button.stepper.less, button.stepper.more, button.stepper.value }) do
			part:HookScript("OnLeave", function()
				if button:IsMouseOver() then return end
				setHover(button, false)
				GameTooltip:Hide()
			end)
		end
		button:SetScript("OnClick", function(self)
			if IsModifiedClick("CHATLINK") then HandleModifiedItemClick(select(2, C_Item.GetItemInfo(self.data.recipe.itemID))) end
		end)
		Planner.SearchItemOnRightClick(button, function(self) return self.data.recipe.itemID end)
		rows[index] = button
		return button
	end

	local fold = CreateFrame("Button", nil, area.content)
	fold:SetHeight(foldHeight)
	fold.chevron = Style.Glyph(fold, "chevron", 14, "textDim")
	fold.chevron:SetPoint("LEFT", 8 + (iconSize - 14) / 2, 0)
	fold.label = Style.Text(fold, Style.size.body, "textDim")
	fold.label:SetPoint("LEFT", 8 + iconSize + 12, 0)
	fold.label:SetText("Lower ranks")
	fold.count = Style.Text(fold, Style.size.body, "faint")
	fold.count:SetPoint("LEFT", fold.label, "RIGHT", 8, 0)
	Style.AddHighlight(fold, 0.06)
	fold:SetScript("OnClick", function() owner.ToggleLowerRanks() end)
	local lowerRows = {}
	local function lowerRow(index)
		if lowerRows[index] then return lowerRows[index] end
		local button = CreateFrame("Button", nil, area.content)
		button:SetHeight(lowerRowHeight)
		button.icon = Style.Icon(button, iconSize)
		button.icon:SetPoint("LEFT", 8, 0)
		button.name = Style.Text(button, Style.size.body, "faint")
		button.name:SetPoint("LEFT", 8 + iconSize + 12, 0)
		button.bags = Style.Text(button, Style.size.body, "text")
		button.bags:SetPoint("RIGHT", -12, 0)
		Style.AddHighlight(button, 0.06)
		button:HookScript("OnEnter", function(self) owner.ShowTooltip(self, self.data) end)
		button:HookScript("OnLeave", function() GameTooltip:Hide() end)
		button:SetScript("OnClick", function(self)
			if IsModifiedClick("CHATLINK") then HandleModifiedItemClick(select(2, C_Item.GetItemInfo(self.data.recipe.itemID))) end
		end)
		Planner.SearchItemOnRightClick(button, function(self) return self.data.recipe.itemID end)
		lowerRows[index] = button
		return button
	end

	-- poisonRows, lowerRanks: Planner.PoisonRows; craftStep: the step the button crafts now, framed in gold; nil for none;
	-- isLowerOpen: the fold is open.
	function list.Fill(poisonRows, lowerRanks, width, craftStep, isLowerOpen)
		local rowWidth = width - 12
		local y = 0
		for index, data in ipairs(poisonRows) do
			local button = row(index)
			button.data = data
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", 0, -y)
			button:SetSize(rowWidth, rowHeight)
			local isCarried = data.need > 0
			local isStocked = isCarried and data.crafts == 0
			local isFramed = craftStep ~= nil and data.step == craftStep
			button.frame:SetColor("gold", isFramed and 0.6 or 0)
			button.line:SetShown(not isFramed)
			local itemID = data.recipe.itemID
			button.icon:SetIcon(C_Item.GetItemIconByID(itemID))
			button.icon:SetDone(isStocked or not isCarried)
			button.name:SetText(C_Item.GetItemInfo(itemID) or data.recipe.name)
			button.name:SetWidth(rowWidth - (8 + iconSize + 12) - 80)
			Style.SetTextColor(button.name, (isStocked or not isCarried) and "faint" or "text")
			local haveColor = isCarried and fillColors[Planner.FillState(data)] or "faint"
			button.have:SetText(Style.Colorize(haveColor, tostring(data.have)) .. Style.Colorize("faint", " /"))
			button.need:SetText(isCarried and (" " .. data.need) or " –")
			Style.SetTextColor(button.need, (isStocked or not isCarried) and "faint" or "text")
			button.crafts:SetShown(isCarried and not isStocked)
			button.crafts:SetText(data.isUntrained and "Train" or ("×" .. data.crafts))
			Style.SetTextColor(button.crafts, data.isUntrained and "amber" or "title")
			button.check:SetShown(isStocked)
			setHover(button, button:IsMouseOver())
			-- A count change can move another poison under the mouse.
			if button:IsMouseOver() and GameTooltip:GetOwner() == button then owner.ShowTooltip(button, data) end
			button:Show()
			y = y + rowHeight
		end
		for index = #poisonRows + 1, #rows do rows[index]:Hide() end
		fold:SetShown(#lowerRanks > 0)
		fold:ClearAllPoints()
		fold:SetPoint("TOPLEFT", 0, -y)
		fold:SetWidth(rowWidth)
		fold.count:SetText(#lowerRanks)
		-- The chevron points down; turned to point right while closed.
		fold.chevron:SetRotation(isLowerOpen and 0 or math.pi / 2)
		if #lowerRanks > 0 then y = y + foldHeight end
		local shownLower = isLowerOpen and #lowerRanks or 0
		for index = 1, shownLower do
			local lowerRank = lowerRanks[index]
			local button = lowerRow(index)
			button.data = lowerRank
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", 0, -y)
			button:SetWidth(rowWidth)
			button.icon:SetIcon(C_Item.GetItemIconByID(lowerRank.recipe.itemID))
			button.icon:SetDone(true)
			button.name:SetText(C_Item.GetItemInfo(lowerRank.recipe.itemID) or lowerRank.recipe.name)
			button.name:SetWidth(rowWidth - (8 + iconSize + 12) - 110)
			button.bags:SetText(lowerRank.bags > 0 and (lowerRank.bags .. " in bags") or "")
			button:Show()
			y = y + lowerRowHeight
		end
		for index = shownLower + 1, #lowerRows do lowerRows[index]:Hide() end
		area:SetContentHeight(y)
	end
	return list
end
