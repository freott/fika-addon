-- The Poisons card's list (Professions tab, a rogue's poisons): a "TO CARRY" caption, then one row per poison of the
-- Consumables plan (Planner.PoisonRows): icon, name, have/need under it, the crafts left right ("×28"), "Train" in amber
-- for a recipe not learned, or a check when stocked (dim). Hover turns the need into the shared stepper, which sets the Consumables count. The row the button
-- crafts gets a gold frame.
local _, Planner = ...
local Style = Planner.Style

local rowHeight, iconSize, captionHeight = 56, 32, 32
local fillColors = { full = "green", short = "amber", low = "redHi" }

-- owner: { ChangeCount(row, count), ShowTooltip(button, row) }.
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

	-- poisonRows: Planner.PoisonRows; craftStep: the step the button crafts now, framed in gold; nil for none.
	function list.Fill(poisonRows, width, craftStep)
		local rowWidth = width - 12
		local y = 0
		for index, data in ipairs(poisonRows) do
			local button = row(index)
			button.data = data
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", 0, -y)
			button:SetSize(rowWidth, rowHeight)
			local isStocked = data.crafts == 0
			local isFramed = craftStep ~= nil and data.step == craftStep
			button.frame:SetColor("gold", isFramed and 0.6 or 0)
			button.line:SetShown(not isFramed)
			local itemID = data.recipe.itemID
			button.icon:SetIcon(C_Item.GetItemIconByID(itemID))
			button.icon:SetDone(isStocked)
			button.name:SetText(C_Item.GetItemInfo(itemID) or data.recipe.name)
			button.name:SetWidth(rowWidth - (8 + iconSize + 12) - 80)
			Style.SetTextColor(button.name, isStocked and "faint" or "text")
			button.have:SetText(Style.Colorize(fillColors[Planner.FillState(data)], tostring(data.have)) .. Style.Colorize("faint", " /"))
			button.need:SetText(" " .. data.need)
			Style.SetTextColor(button.need, isStocked and "faint" or "text")
			button.crafts:SetShown(not isStocked)
			button.crafts:SetText(data.isUntrained and "Train" or ("×" .. data.crafts))
			Style.SetTextColor(button.crafts, data.isUntrained and "amber" or "title")
			button.check:SetShown(isStocked)
			setHover(button, button:IsMouseOver())
			button:Show()
			y = y + rowHeight
		end
		for index = #poisonRows + 1, #rows do rows[index]:Hide() end
		area:SetContentHeight(y)
	end
	return list
end
