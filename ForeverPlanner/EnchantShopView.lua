-- The Gear tab's Enchant shop view: every enchant and armor kit of every slot, picked with a count, apart from the gear
-- plan and what is worn. Left: search, the slots and their enchants in sections by what they give. Right: the picks,
-- then the shopping list of their reagents (ShoppingList.lua, the Gear buy rules). The picks are kept per planned
-- character until Clear.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
-- The picks card, the slot list, a row's count column, a section head, "Show N more", a picked row.
local picksWidth, slotListWidth, countWidth, sectionHeight, moreHeight, pickHeight = 460, 180, 88, 30, 28, 50
local reagentIconSize, shownPerSection, maxPicksShown = 18, 3, 4

local slotLabel = Planner.EnchantShopSlotLabel
local slotIcons = {
	Neck = "Interface\\Icons\\INV_Jewelry_Necklace_07", Back = "Interface\\Icons\\INV_Misc_Cape_18", Chest = "Interface\\Icons\\INV_Chest_Leather_09",
	Wrist = "Interface\\Icons\\INV_Bracer_07", Hands = "Interface\\Icons\\INV_Gauntlets_19", Legs = "Interface\\Icons\\INV_Pants_Mail_15",
	Feet = "Interface\\Icons\\INV_Boots_08", MainHand = "Interface\\Icons\\INV_Sword_04", OffHand = "Interface\\Icons\\INV_Shield_04",
}

-- A two-hand enchant says so: the Main Hand lists both kinds.
local function effectText(option)
	return option.twoHand and (option.effect .. ", two-hand") or option.effect
end
local function showOptionTooltip(owner, option, ownership)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if option.isKit then GameTooltip:SetItemByID(option.itemID) else GameTooltip:SetSpellByID(option.spellID) end
	Style.AddTooltipBlock(Planner.EnchantTooltipLines(option, Planner.GearEnchantCost(option, ownership), Planner.Enchanters()))
	GameTooltip:Show()
end
-- A modified click links the kit or the spell; a kit whose item is not loaded yet has no link.
local function linkOption(option)
	local link
	if option.isKit then link = select(2, C_Item.GetItemInfo(option.itemID)) else link = C_Spell.GetSpellLink(option.spellID) end
	if link then HandleModifiedItemClick(link) end
end

-- Builds the view in parent. Returns the view frame and its draw function: draw(plan, plannedGUID).
function Planner.BuildEnchantShop(parent)
	local view = CreateFrame("Frame", nil, parent)
	local listCard, picksCard = Style.Card(view), Style.Card(view)
	picksCard:SetPoint("TOPRIGHT")
	picksCard:SetPoint("BOTTOMRIGHT")
	picksCard:SetWidth(picksWidth)
	listCard:SetPoint("TOPLEFT")
	listCard:SetPoint("BOTTOMRIGHT", picksCard, "BOTTOMLEFT", -gap, 0)
	local measure = Style.Text(view, Style.size.body)
	measure:Hide()
	local captionMeasure = Style.Text(view, Style.size.caption)
	captionMeasure:Hide()
	local function widthOf(fontMeasure, text)
		return math.ceil(Style.StringWidth(fontMeasure, (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))))
	end

	-- For one visit of the tab: the typed search and the sections opened with "Show N more" ("folded" for the folded ones).
	-- state.visit: for one look at a slot or a search, the picks at its start (they fold and order the sections) and the
	-- rows shown so far, which stay until the slot or the search changes: a row never hides or moves under the mouse.
	local expanded, state = {}, { visitCount = 0 }
	local function newVisit()
		state.visit, state.visitCount = nil, state.visitCount + 1
	end
	local function redraw() Planner.RefreshWindow() end
	-- The picks are plan settings: the sell marks keep their reagents (planVersion).
	local function setCount(key, count)
		Planner.SetEnchantShopCount(Planner.PlanSettings(state.plannedGUID), key, math.max(0, math.min(9999, count)))
		Planner.planVersion = Planner.planVersion + 1
		redraw()
	end

	local search = Style.EditBox(listCard, "Search enchants")
	search:SetPoint("TOPLEFT", 16, -16)
	search:SetPoint("TOPRIGHT", -16, -16)
	search:HookScript("OnTextChanged", function(_, isUserInput)
		if not isUserInput then return end
		newVisit()
		state.isScrollToTop = true
		redraw()
	end)
	local divider = Style.Fill(listCard, "BORDER", "white", 0.07)
	divider:SetWidth(Style.PixelSize())
	divider:SetPoint("TOPLEFT", 16 + slotListWidth, -60)
	divider:SetPoint("BOTTOMLEFT", 16 + slotListWidth, 12)

	-- The slots: All and each slot with enchants, with the count of its picks.
	local slotRows = {}
	local function slotRowAt(index)
		if slotRows[index] then return slotRows[index] end
		local row = CreateFrame("Button", nil, listCard)
		row:SetHeight(36)
		row:SetPoint("TOPLEFT", 8, -60 - (index - 1) * 36)
		row:SetWidth(slotListWidth)
		row.selection = Style.Selection(row, "gold", 0.12)
		Style.AddHighlight(row, 0.05)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(24, 24)
		row.icon:SetPoint("LEFT", 8, 0)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.label = Style.Text(row, Style.size.body)
		row.label:SetPoint("LEFT", 40, 0)
		row.badge = CreateFrame("Frame", nil, row)
		row.badge:SetHeight(20)
		row.badge:SetPoint("RIGHT", -8, 0)
		row.badge.pill = Style.Pill(row.badge, 20, "gold", 0.18)
		row.badge.label = Style.Text(row.badge, Style.size.caption, "goldHover", true)
		row.badge.label:SetPoint("CENTER")
		row:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			Planner.WindowState().enchantShopSlot = self.slot or "All"
			expanded = {}
			newVisit()
			state.isScrollToTop = true
			redraw()
		end)
		slotRows[index] = row
		return row
	end

	local list = Style.ScrollArea(listCard)
	list:SetPoint("TOPLEFT", 16 + slotListWidth + 8, -60)
	list:SetPoint("BOTTOMRIGHT", -16, 12)
	-- The first show lays out before the list has its width: lay out again once it has it.
	list:HookScript("OnSizeChanged", function(self, width)
		if view:IsVisible() and width ~= self.drawnWidth then Planner.RequestRefresh("layout") end
	end)
	local content = list.content
	local headers, rows, moreLinks = {}, {}, {}
	local emptyText = Style.Text(listCard, Style.size.body, "textDim")
	emptyText:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -12)
	emptyText:SetText("Nothing found")

	local function headerAt(index)
		if headers[index] then return headers[index] end
		local header = CreateFrame("Frame", nil, content)
		header:SetHeight(sectionHeight)
		header.line = Style.Hairline(header)
		header.line:SetPoint("TOPLEFT")
		header.line:SetPoint("TOPRIGHT")
		header.label = Style.Caption(header, "")
		header.label:SetPoint("BOTTOMLEFT", 8, 4)
		headers[index] = header
		return header
	end
	local function moreLinkAt(index)
		if moreLinks[index] then return moreLinks[index] end
		local link = CreateFrame("Button", nil, content)
		link:SetHeight(moreHeight)
		link.label = Style.Wrap(Style.Text(link, Style.size.caption, "gold"))
		link.label:SetPoint("LEFT", 8, 0)
		link.label:SetPoint("RIGHT", -8, 0)
		link:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			expanded[self.sectionKey] = true
			redraw()
		end)
		link:SetScript("OnEnter", function(self) Style.SetTextColor(self.label, "goldHover") end)
		link:SetScript("OnLeave", function(self) Style.SetTextColor(self.label, "gold") end)
		moreLinks[index] = link
		return link
	end

	-- A row: name, then the effect and the reagent icons with their counts; the count (a gold badge, "- N +" while the
	-- mouse is on the row or the count is typed) and the price of one on the right. A click adds one.
	local function setRowHover(row, isHovered)
		local isEditing = isHovered or row.stepper.value:HasFocus()
		row.stepper:SetShown(isEditing)
		row.badge:SetShown(not isEditing and row.count > 0)
		-- The row stays lit while the mouse is on its stepper or a reagent.
		if isHovered then row:LockHighlight() else row:UnlockHighlight() end
	end
	local function leaveRow(row)
		GameTooltip:Hide()
		if not row:IsMouseOver() then setRowHover(row, false) end
	end
	local function reagentAt(row, index)
		if row.reagents[index] then return row.reagents[index] end
		local reagent = CreateFrame("Button", nil, row)
		reagent:SetHeight(reagentIconSize)
		reagent.icon = Style.Icon(reagent, reagentIconSize)
		reagent.icon:SetPoint("LEFT")
		reagent.count = Style.Text(reagent, Style.size.caption, "textDim")
		reagent.count:SetPoint("LEFT", reagentIconSize + 4, 0)
		reagent:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		reagent:SetScript("OnClick", function(_, button)
			if button ~= "LeftButton" then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			setCount(row.entry.key, row.count + 1)
		end)
		reagent:SetScript("OnEnter", function(self)
			setRowHover(row, true)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			GameTooltip:Show()
		end)
		reagent:SetScript("OnLeave", function() leaveRow(row) end)
		Planner.SearchItemOnRightClick(reagent, function(self) return self.itemID end)
		row.reagents[index] = reagent
		return reagent
	end
	local function rowAt(index)
		if rows[index] then return rows[index] end
		local row = CreateFrame("Button", nil, content)
		row.isShopRow = true
		row.wash = Style.Selection(row, "white", 0.06)
		row.pickedEdge = Style.RoundedBorder(row, Style.radius.control, "gold", 0)
		Style.AddHighlight(row, 0.04)
		row.name = Style.Wrap(Style.Text(row, Style.size.body))
		row.name:SetPoint("TOPLEFT", 8, -6)
		row.effect = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
		row.price = Style.Text(row, Style.size.body)
		row.price:SetJustifyH("RIGHT")
		row.price:SetPoint("TOPRIGHT", -8, -16)
		row.badge = CreateFrame("Frame", nil, row)
		row.badge:SetHeight(24)
		row.badge.pill = Style.Pill(row.badge, 24, "gold", 0.18)
		row.badge.label = Style.Text(row.badge, Style.size.caption, "gold", true)
		row.badge.label:SetPoint("CENTER")
		row.stepper = Style.Stepper(row, 24, 36, function(delta) setCount(row.entry.key, row.count + delta) end,
			function(value) setCount(row.entry.key, value) end)
		row.stepper:Hide()
		row.reagents = {}
		row.count = 0
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			local option = self.entry.option
			if button == "RightButton" then
				if option.isKit then Planner.SearchItemAtAuction(option.itemID) end
			elseif IsModifiedClick() then
				linkOption(option)
			else
				PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
				setCount(self.entry.key, self.count + 1)
			end
		end)
		for _, part in ipairs({ row, row.stepper.less, row.stepper.more, row.stepper.value }) do
			part:HookScript("OnEnter", function()
				setRowHover(row, true)
				showOptionTooltip(row, row.entry.option, state.ownership)
			end)
			part:HookScript("OnLeave", function() leaveRow(row) end)
		end
		row.stepper.value:HookScript("OnEditFocusLost", function() if not row:IsMouseOver() then setRowHover(row, false) end end)
		rows[index] = row
		return row
	end

	-- The price column: room for a wide price from the start, and as wide as the widest price shown so far, never
	-- narrower again, so names do not move when prices come in at AH.
	local priceColumnWidth = math.max(widthOf(measure, Style.GoldText(99999999)), widthOf(measure, "No price yet"))
	local function fillRow(row, entry, width, count, priceText)
		-- A count typed on the row's last entry is dropped, never set on the new one.
		if row.entry ~= entry and row.stepper.value:HasFocus() then
			row.stepper.value:SetText(row.stepper.text or "")
			row.stepper.value:ClearFocus()
		end
		row.entry, row.count = entry, count
		local option = entry.option
		row.wash:SetShown(count > 0)
		row.pickedEdge:SetColor("gold", count > 0 and 0.6 or 0)
		row.badge.label:SetText(count)
		row.badge:SetWidth(math.max(24, widthOf(captionMeasure, tostring(count)) + 14))
		row.stepper:Set(count, count > 0, count < 9999)
		row.price:SetText(priceText)
		row.price:SetWidth(priceColumnWidth)
		local countRight = 8 + priceColumnWidth + 8
		row.badge:ClearAllPoints()
		row.badge:SetPoint("CENTER", row, "TOPRIGHT", -(countRight + countWidth / 2), -26)
		row.stepper:ClearAllPoints()
		row.stepper:SetPoint("CENTER", row, "TOPRIGHT", -(countRight + countWidth / 2), -26)
		setRowHover(row, row:IsMouseOver())
		local textRoom = width - 8 - countRight - countWidth
		row.name:SetText(option.name)
		row.name:SetWidth(textRoom)
		local nameLines = Style.LineCount(measure, option.name, textRoom)
		local y = 6 + nameLines * 20 - Style.lineSpacing + 4
		-- The effect wraps; the reagents follow it on its line when they fit, else on the lines under it.
		local effect = effectText(option)
		local effectLines = Style.LineCount(captionMeasure, effect, textRoom)
		local effectWidth = effectLines == 1 and widthOf(captionMeasure, effect) or textRoom
		row.effect:SetText(effect)
		row.effect:SetWidth(effectWidth)
		row.effect:ClearAllPoints()
		row.effect:SetPoint("TOPLEFT", 8, -y)
		local bottom = y + effectLines * 20 - Style.lineSpacing
		local reagentList = option.isKit and {} or option.reagents
		local x, reagentY = 8 + effectWidth + 10, y + (effectLines - 1) * 20
		for index, reagent in ipairs(reagentList) do
			local button = reagentAt(row, index)
			local reagentWidth = reagentIconSize + 4 + widthOf(captionMeasure, tostring(reagent.count))
			if x + reagentWidth > 8 + textRoom then x, reagentY = 8, reagentY + 22 end
			button.itemID = reagent.itemID
			button.icon:SetIcon(C_Item.GetItemIconByID(reagent.itemID))
			button.count:SetText(reagent.count)
			button.count:SetWidth(reagentWidth - reagentIconSize - 4)
			button:SetWidth(reagentWidth)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", x, -(reagentY - 1))
			button:Show()
			x = x + reagentWidth + 10
			bottom = math.max(bottom, reagentY + reagentIconSize)
		end
		for index = #reagentList + 1, #row.reagents do row.reagents[index]:Hide() end
		return math.max(52, bottom + 8)
	end

	local function place(frame, y, height)
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", 0, -y)
		frame:SetPoint("TOPRIGHT", 0, -y)
		frame:SetHeight(height)
		frame:Show()
		return y + height
	end

	-- The prices of one: each enchant's reagents, or the kit, at their price (owned ones too, so the bags do not count),
	-- kept until prices move.
	local costs, costsKey = {}, nil
	local function pricesKey()
		return tostring(Planner.priceVersion) .. ":" .. tostring(Planner.priceSearchCount) .. ":" .. tostring(state.plannedGUID)
	end
	local function priceOf(option)
		local key = pricesKey()
		if key ~= costsKey then costs, costsKey = {}, key end
		if costs[option] == nil then costs[option] = Planner.GearEnchantCost(option, state.ownership).total or false end
		return costs[option] or nil
	end
	local function priceText(option, count)
		local price = priceOf(option)
		return price and Style.GoldText(price * (count or 1)) or Style.Colorize("amber", "No price yet")
	end

	local function scrollToTopIfAsked()
		if not state.isScrollToTop then return end
		list:ScrollToTop()
		state.isScrollToTop = nil
	end
	-- The list is laid out again only when what it shows can change: the slot, the search, the picks, the opened
	-- sections, the prices or the width. A redraw for anything else (the bags at AH) leaves it.
	local lastListKey
	local function drawList(pickCounts, weights, classFile)
		local selected = Planner.WindowState().enchantShopSlot
		if not state.visit then
			local visitPicks = {}
			for key, count in pairs(pickCounts) do visitPicks[key] = count end
			state.visit = { picks = visitPicks, shownKeys = {} }
		end
		local visit = state.visit
		local keyParts = {}
		for key, count in pairs(pickCounts) do keyParts[#keyParts + 1] = key .. "=" .. count end
		for key in pairs(expanded) do keyParts[#keyParts + 1] = "+" .. key end
		table.sort(keyParts)
		local listKey = table.concat({ tostring(selected), search:GetText(), state.visitCount, pricesKey(), tostring(weights), tostring(list:GetWidth()),
			table.concat(keyParts, ",") }, "|")
		if listKey == lastListKey then
			scrollToTopIfAsked()
			return
		end
		lastListKey = listKey
		list.drawnWidth = list:GetWidth()
		local slots = Planner.EnchantShopSlots()
		local slotOfList
		for _, slot in ipairs(slots) do if slot == selected then slotOfList = slot end end
		local slotEntries = { false }
		for _, slot in ipairs(slots) do slotEntries[#slotEntries + 1] = slot end
		local slotPicks = {}
		for key, count in pairs(pickCounts) do
			local entry = Planner.EnchantShopEntry(key)
			slotPicks[entry.slot] = (slotPicks[entry.slot] or 0) + count
		end
		for index, slot in ipairs(slotEntries) do
			local row = slotRowAt(index)
			row.slot = slot or nil
			row.label:SetText(slot and slotLabel(slot) or "All")
			row.icon:SetShown(slot ~= false)
			if slot then row.icon:SetTexture(slotIcons[slot]) end
			local isSelected = (slot or nil) == slotOfList
			row.selection:SetShown(isSelected)
			Style.SetTextColor(row.label, isSelected and "gold" or "text")
			local picked = slot and slotPicks[slot] or 0
			row.badge:SetShown(picked > 0)
			row.badge.label:SetText(picked)
			row.badge:SetWidth(math.max(20, widthOf(captionMeasure, tostring(picked)) + 12))
			row:Show()
		end
		for index = #slotEntries + 1, #slotRows do slotRows[index]:Hide() end

		local sections = Planner.EnchantShopSections(slotOfList, weights, search:GetText(), visit.picks, classFile)
		local width = list:GetWidth()
		-- Widen the price column for any price shown, before the rows lay out their names.
		for _, section in ipairs(sections) do
			for _, entry in ipairs(section.entries) do
				priceColumnWidth = math.max(priceColumnWidth, widthOf(measure, priceText(entry.option)))
			end
		end
		local y, headerCount, rowCount, linkCount = 0, 0, 0, 0
		local foldedTitles, foldedCount, isFoldedTitle = {}, 0, {}
		for _, section in ipairs(sections) do
			if section.isFolded and not expanded.folded then
				foldedCount = foldedCount + #section.entries
				if not isFoldedTitle[section.title] then
					isFoldedTitle[section.title] = true
					foldedTitles[#foldedTitles + 1] = section.title
				end
			else
				-- On All each title starts with its slot ("WRIST · AGILITY"); a search lists by slot.
				local title = section.kind == "search" and (slotOfList == nil and slotLabel(section.slot) or nil)
					or (slotOfList == nil and (slotLabel(section.slot) .. " · " .. section.title) or section.title)
				if title then
					headerCount = headerCount + 1
					local header = headerAt(headerCount)
					header.label:SetText(title:upper())
					header.line:SetShown(y > 0)
					y = place(header, y, sectionHeight)
				end
				local isOpen = section.kind == "search" or expanded[section.key]
				local hiddenCount = 0
				for index, entry in ipairs(section.entries) do
					local count = pickCounts[entry.key] or 0
					if isOpen or index <= shownPerSection or count > 0 or (visit.picks[entry.key] or 0) > 0 or visit.shownKeys[entry.key] then
						visit.shownKeys[entry.key] = true
						rowCount = rowCount + 1
						local row = rowAt(rowCount)
						place(row, y, 52)
						local height = fillRow(row, entry, width, count, priceText(entry.option))
						row:SetHeight(height)
						y = y + height
					else
						hiddenCount = hiddenCount + 1
					end
				end
				if hiddenCount > 0 then
					linkCount = linkCount + 1
					local link = moreLinkAt(linkCount)
					link.sectionKey = section.key
					link.label:SetText("Show " .. hiddenCount .. " more")
					y = place(link, y, moreHeight)
				end
			end
		end
		if foldedCount > 0 then
			linkCount = linkCount + 1
			local link = moreLinkAt(linkCount)
			link.sectionKey = "folded"
			local text = "Show " .. foldedCount .. " more: " .. table.concat(foldedTitles, ", ")
			link.label:SetText(text)
			local linkHeight = math.max(moreHeight, Style.LineCount(captionMeasure, text, width - 16) * 20 + 8)
			y = place(link, y, linkHeight)
		end
		for index = headerCount + 1, #headers do headers[index]:Hide() end
		for index = rowCount + 1, #rows do
			-- A count typed on a row that goes is dropped with it.
			if rows[index].stepper.value:HasFocus() then
				rows[index].stepper.value:SetText(rows[index].stepper.text or "")
				rows[index].stepper.value:ClearFocus()
			end
			rows[index]:Hide()
		end
		for index = linkCount + 1, #moreLinks do moreLinks[index]:Hide() end
		emptyText:SetShown(rowCount == 0 and foldedCount == 0)
		list:SetContentHeight(y)
		scrollToTopIfAsked()
	end

	-- The picks: slot icon, name, effect, the count above 1 and the total; Clear empties them.
	local picksCaption = Style.Caption(picksCard, "Picked")
	picksCaption:SetPoint("TOPLEFT", 16, -22)
	-- Check AH on the Picked line, at the right; Clear left of the room Check AH takes while it counts ("Checking 99 /
	-- 99"), so neither moves.
	local shopHost = CreateFrame("Frame", nil, picksCard)
	local checkButton = Style.Button(picksCard, "Check AH", "secondary", function() shopHost.onCheck() end, "auction")
	checkButton:SetPoint("TOPRIGHT", -16, -12)
	Style.SetTooltip(checkButton, function() return "Check AH", shopHost.checkTooltip end)
	checkButton:SetLabel("Checking 99 / 99")
	local checkRoom = checkButton:GetWidth()
	checkButton:SetLabel("Check AH")
	local clearLink = Style.Link(picksCard, "Clear", nil, function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		Planner.PlanSettings(state.plannedGUID).enchantShopPicks = nil
		Planner.planVersion = Planner.planVersion + 1
		redraw()
	end)
	clearLink:SetPoint("TOPRIGHT", -(16 + checkRoom + 16), -16)
	Style.SetTooltip(clearLink, function() return "Clear", "Empties the picks." end)
	local noPicks = Style.Text(picksCard, Style.size.body, "textDim")
	noPicks:SetPoint("TOPLEFT", 16, -52)
	noPicks:SetText("Nothing picked")
	local picksArea = Style.ScrollArea(picksCard)
	picksArea:SetPoint("TOPLEFT", 16, -48)
	picksArea:SetPoint("TOPRIGHT", -16, -48)
	local pickRows = {}
	local function pickRowAt(index)
		if pickRows[index] then return pickRows[index] end
		local row = CreateFrame("Button", nil, picksArea.content)
		row:SetHeight(pickHeight)
		row.isPickRow = true
		Style.AddHighlight(row, 0.04)
		row.icon = Style.Icon(row, 30)
		row.icon:SetPoint("LEFT", 0, 0)
		row.name = Style.Wrap(Style.Text(row, Style.size.body))
		row.name:SetPoint("TOPLEFT", 42, -5)
		row.effect = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
		row.total = Style.Text(row, Style.size.body)
		row.total:SetJustifyH("RIGHT")
		row.total:SetPoint("RIGHT", 0, 0)
		row.count = Style.Text(row, Style.size.body)
		row.count:SetJustifyH("RIGHT")
		row.line = Style.Hairline(row)
		row.line:SetPoint("BOTTOMLEFT")
		row.line:SetPoint("BOTTOMRIGHT")
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			local option = self.entry.option
			if button == "RightButton" then
				if option.isKit then Planner.SearchItemAtAuction(option.itemID) end
			elseif IsModifiedClick() then
				linkOption(option)
			end
		end)
		row:HookScript("OnEnter", function(self) showOptionTooltip(self, self.entry.option, state.ownership) end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		pickRows[index] = row
		return row
	end
	local function drawPicks(picks)
		local width = picksWidth - 32
		local y, shownHeight = 0, 0
		for index, pick in ipairs(picks) do
			local row = pickRowAt(index)
			local option = pick.entry.option
			row.entry = pick.entry
			row.icon:SetIcon(slotIcons[pick.entry.slot])
			local totalText = priceText(option, pick.count)
			local totalWidth = widthOf(measure, totalText)
			row.total:SetText(totalText)
			row.total:SetWidth(totalWidth)
			local countText = pick.count > 1 and (pick.count .. "x") or ""
			local countTextWidth = countText ~= "" and widthOf(measure, countText) or 0
			row.count:SetText(countText)
			row.count:SetWidth(countTextWidth)
			row.count:ClearAllPoints()
			row.count:SetPoint("RIGHT", -(totalWidth + 16), 0)
			local textRoom = width - 42 - totalWidth - 16 - (countTextWidth > 0 and countTextWidth + 16 or 0)
			row.name:SetText(option.name)
			row.name:SetWidth(textRoom)
			local nameLines = Style.LineCount(measure, option.name, textRoom)
			local effect = slotLabel(pick.entry.slot) .. " · " .. effectText(option)
			row.effect:SetText(effect)
			row.effect:SetWidth(textRoom)
			row.effect:ClearAllPoints()
			row.effect:SetPoint("TOPLEFT", 42, -(5 + nameLines * 20))
			local height = math.max(pickHeight, 5 + nameLines * 20 + Style.LineCount(captionMeasure, effect, textRoom) * 20 + 4)
			row:SetHeight(height)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			row:SetPoint("TOPRIGHT", 0, -y)
			row.line:SetShown(index < #picks)
			row:Show()
			y = y + height
			if index <= maxPicksShown then shownHeight = y end
		end
		for index = #picks + 1, #pickRows do pickRows[index]:Hide() end
		picksArea:SetContentHeight(y)
		if #picks == 0 then shownHeight = 28 end
		picksArea:SetHeight(shownHeight)
		picksArea:SetShown(#picks > 0)
		noPicks:SetShown(#picks == 0)
		clearLink:SetShown(#picks > 0)
		return 48 + shownHeight + 8
	end

	-- The shopping list of the picks' reagents, under the picks: its tiles, groups, row Buy and button are the
	-- Professions and Gear list's.
	shopHost:SetPoint("BOTTOMRIGHT")
	local measures = {}
	for name, spec in pairs({ body = { Style.size.body }, bodySemibold = { Style.size.body, true }, caption = { Style.size.caption },
		heading = { Style.size.heading, true } }) do
		measures[name] = Style.Text(view, spec[1], "text", spec[2])
		measures[name]:Hide()
	end
	local actions, barState = {}, nil
	function actions.ActionClick(buttonState)
		buttonState = buttonState or barState
		if not buttonState or not buttonState.isEnabled then return end
		if buttonState.mode == "ah" then Planner.StartPurchase(buttonState.purchase)
		elseif buttonState.mode == "vendor" then Planner.BuyFromMerchant(buttonState.offers) end
		Planner.RequestRefresh()
	end
	function actions.SecondClick()
		if barState and barState.second then actions.ActionClick(barState.second) end
	end
	local shopping = Planner.BuildShoppingColumn(shopHost, actions, measures)

	-- The visit's state goes when the tab hides.
	view:HookScript("OnHide", function()
		expanded = {}
		newVisit()
		search:SetText("")
		search:ClearFocus()
	end)

	local function draw(plan, plannedGUID)
		-- Another planned character: a new visit with its own picks.
		if plannedGUID ~= state.plannedGUID then
			expanded = {}
			newVisit()
		end
		state.plannedGUID = plannedGUID
		local ownership = Planner.CollectOwnership(plan)
		state.ownership = ownership
		local planSettings = Planner.PlanSettings(plannedGUID)
		local picks = Planner.EnchantShopPicks(planSettings)
		local pickCounts = {}
		for _, pick in ipairs(picks) do pickCounts[pick.entry.key] = pick.count end
		drawList(pickCounts, ownership.weights, ownership.classFile)
		shopHost:SetPoint("TOPLEFT", 0, -drawPicks(picks))

		local enchantRows = Planner.EnchantShopRows(picks)
		local noRange = { isRange = true, entries = {} }
		local requests = Planner.GearCheckRequests(noRange, ownership, enchantRows)
		-- Only the shop's own check: the Gear view's has its own owner.
		local answered, total = Planner.GearCheckProgress("shop")
		local isChecking = answered ~= nil and answered < total
		checkButton:SetLabel(isChecking and ("Checking " .. answered .. " / " .. total) or "Check AH")
		local checkBlocker = not Planner.isAuctionHouseOpen and "Open the Auction House"
			or #requests.itemIDs == 0 and "Nothing to check" or nil
		checkButton:SetEnabled(checkBlocker == nil and not isChecking)
		shopHost.checkTooltip = checkBlocker or string.format("Searches %d %s.", #requests.itemIDs, #requests.itemIDs == 1 and "item" or "items")
		function shopHost.onCheck()
			if Planner.StartGearCheck(requests, "shop") then Planner.RefreshWindow() end
		end

		local rows = Planner.GearShoppingRows(noRange, ownership, nil, enchantRows)
		barState = Planner.BuyActionBarState(rows)
		local ownerName = plan.character and Planner.CharacterName(plan.character)
		local bankNote = not ownership.bankSavedAt and (ownerName and (ownerName .. "'s bank is not saved yet.") or "Bank not seen yet: open your bank once.")
		shopping.ShowRows(rows, barState, { stock = ownership, cardWidth = picksWidth, isOwnPlan = plan.character == nil,
			titleTooltipTitle = "The reagents of your picks", titleTooltip = "Less what your bags, bank and mail hold." .. (bankNote and ("\n" .. bankNote) or "") })
	end
	return view, draw
end
