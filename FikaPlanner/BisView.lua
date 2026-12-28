-- The Gear tab's BiS view: the best set of a wowsims build, the same whatever you wear (left), and the ranking of the picked
-- slot (right). The logic is BisList.lua.

local _, Planner = ...
local Style = Planner.Style
local columnHead = Planner.SimColumnHead
local gap = Style.gap
local setWidth, setRowHeight, itemRowHeight, noteHeight = 720, 40, 52, 36
local chanceWidth, behindWidth = 100, 64

local function itemName(item)
	return Planner.GearItemName(item.itemID) .. (item.suffix and " " .. item.suffix or "")
end

-- A row's right-click searches its item at AH, a modified click links it, another click is onClick.
local function setRowClicks(row, onClick)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			Planner.SearchItemAtAuction(self.item.itemID)
		elseif IsModifiedClick() then
			local link = select(2, C_Item.GetItemInfo(self.item.itemID))
			if link then HandleModifiedItemClick(link) end
		elseif onClick then
			onClick(self)
		end
	end)
end

-- Builds the view in parent; the build's menu goes on viewSwitch's line. Returns the view and draw(plan).
function Planner.BuildBisView(parent, viewSwitch)
	local view = CreateFrame("Frame", nil, parent)
	local setCard, rankingCard = Style.Card(view), Style.Card(view)
	setCard:SetPoint("TOPLEFT")
	setCard:SetPoint("BOTTOMLEFT")
	setCard:SetWidth(setWidth)
	rankingCard:SetPoint("TOPLEFT", setCard, "TOPRIGHT", gap, 0)
	rankingCard:SetPoint("BOTTOMRIGHT")
	local emptyText = Style.Text(view, Style.size.body, "textDim")
	emptyText:SetPoint("TOP", 0, -64)
	emptyText:SetText("wowsims has no BiS set for this class yet")
	local shownPlan

	local buildMenu = Style.Dropdown(view, "Build", function(menu)
		local shownBuild = Planner.ShownBisBuild(shownPlan)
		for _, build in ipairs(Planner.BisBuilds(shownPlan.classFile)) do
			menu:AddRadio(build.name, build == shownBuild, function()
				Planner.PickBisBuild(shownPlan.classFile, build.name)
				Planner.RefreshWindow()
			end)
		end
	end)
	buildMenu:SetSize(320, 32)
	buildMenu:SetPoint("LEFT", viewSwitch, "RIGHT", 16, 0)
	local dps = Style.Text(view, Style.size.body, "text", true)
	dps:SetPoint("LEFT", buildMenu, "RIGHT", 16, 0)
	local day = Style.Text(view, Style.size.body, "textDim")
	day:SetPoint("LEFT", dps, "RIGHT", 6, 0)

	Style.Caption(setCard, "BiS set"):SetPoint("TOPLEFT", 16, -18)
	columnHead(setCard, "Drop chance", 16, chanceWidth)
	local setArea = Style.ScrollArea(setCard)
	setArea:SetPoint("TOPLEFT", 8, -44)
	setArea:SetPoint("BOTTOMRIGHT", -12, 12)
	local setRows = {}
	local function setRowAt(index)
		if setRows[index] then return setRows[index] end
		local row = CreateFrame("Button", nil, setArea.content)
		row.isBisSetRow = true
		row:SetHeight(setRowHeight)
		row:SetPoint("TOPLEFT", 0, -(index - 1) * setRowHeight)
		row:SetPoint("TOPRIGHT", 0, -(index - 1) * setRowHeight)
		row.selection = Style.Selection(row, "white", 0.06)
		Style.AddHighlight(row, 0.05)
		row.slotName = Style.Text(row, Style.size.body)
		row.slotName:SetPoint("LEFT", 8, 0)
		row.icon = Planner.GearItemIcon(row, 28)
		row.icon:SetPoint("LEFT", 108, 0)
		row.name = Style.Wrap(Style.Text(row, Style.size.body), 2, 0)
		row.name:SetPoint("LEFT", 148, 0)
		row.name:SetPoint("RIGHT", -(4 + chanceWidth + 176), 0)
		row.place = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"), 2, 0)
		row.place:SetPoint("RIGHT", -(4 + chanceWidth), 0)
		row.place:SetWidth(168)
		row.place:SetJustifyH("LEFT")
		row.chance = Style.Text(row, Style.size.body, "textDim")
		row.chance:SetPoint("RIGHT", -4, 0)
		setRowClicks(row, function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			Planner.WindowState().bisSlot = self.slot.name
			Planner.RefreshWindow()
		end)
		setRows[index] = row
		return row
	end

	local rankingCaption = Style.Caption(rankingCard, "Head")
	rankingCaption:SetPoint("TOPLEFT", 16, -18)
	columnHead(rankingCard, "Drop chance", 16, chanceWidth)
	columnHead(rankingCard, "DPS", 16 + chanceWidth, behindWidth, "What the BiS set loses with this item in the slot instead.")
	local rankingArea = Style.ScrollArea(rankingCard)
	rankingArea:SetPoint("TOPLEFT", 8, -44)
	rankingArea:SetPoint("BOTTOMRIGHT", -12, 12)
	-- Over the first item that breaks the set bonus the best one counts with.
	local bonusNote = CreateFrame("Frame", nil, rankingArea.content)
	bonusNote.isBonusNote = true
	bonusNote:SetHeight(noteHeight)
	bonusNote:EnableMouse(true)
	bonusNote.label = Style.Text(bonusNote, Style.size.caption, "faint")
	bonusNote.label:SetPoint("LEFT", 8, -4)
	local bonusNoteLine = Style.Hairline(bonusNote)
	bonusNoteLine:SetPoint("TOPLEFT", 8, -4)
	bonusNoteLine:SetPoint("TOPRIGHT", -4, -4)
	Style.SetTooltip(bonusNote, function() return bonusNote.label:GetText(), "The BiS set wears the whole armor set. An item from here on also costs its bonus, so compare these with each other." end)
	local rankingRows = {}
	local function rankingRowAt(index)
		if rankingRows[index] then return rankingRows[index] end
		local row = CreateFrame("Button", nil, rankingArea.content)
		row.isBisItemRow = true
		Style.AddHighlight(row, 0.05)
		setRowClicks(row)
		row:SetHeight(itemRowHeight)
		row.rank = Style.Text(row, Style.size.body, "faint")
		row.rank:SetPoint("RIGHT", row, "LEFT", 26, 0)
		row.icon = Planner.GearItemIcon(row, 36)
		row.icon:SetPoint("LEFT", 38, 0)
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("TOPLEFT", 86, -6)
		row.detail = Style.Text(row, Style.size.caption, "textDim")
		row.detail:SetPoint("TOPLEFT", 86, -29)
		row.chance = Style.Text(row, Style.size.body, "textDim")
		row.chance:SetPoint("RIGHT", -4, 0)
		row.behind = Style.Text(row, Style.size.body, "text", true)
		row.behind:SetPoint("RIGHT", -(4 + chanceWidth), 0)
		row.wornChip = Style.Chip(row, "neutral")
		row.wornChip:Set("neutral", "Worn")
		row.wornChip:SetPoint("RIGHT", -(4 + chanceWidth + behindWidth), 0)
		rankingRows[index] = row
		return row
	end

	local function draw(plan)
		if shownPlan and shownPlan.classFile ~= plan.classFile then rankingArea:ScrollToTop() end
		shownPlan = plan
		local list = Planner.BisList(plan, Planner.CollectOwnership(plan), Planner.ShownBisBuild(plan))
		for _, part in ipairs({ setCard, rankingCard, buildMenu, dps, day }) do part:SetShown(list ~= nil) end
		emptyText:SetShown(list == nil)
		if not list then return end
		buildMenu:SetValue(list.build.name)
		dps:SetText((BreakUpLargeNumbers and BreakUpLargeNumbers(list.build.dps) or list.build.dps) .. " DPS")
		local year, month, dayOfMonth = list.build.date:match("(%d+)-(%d+)-(%d+)")
		day:SetText("wowsims, " .. date("%d %b", time({ year = tonumber(year), month = tonumber(month), day = tonumber(dayOfMonth), hour = 12 })):gsub("^0", ""))
		local windowState = Planner.WindowState()
		local picked = list.slotByName[windowState.bisSlot or ""] or list.slots[1]

		local rowCount = 0
		for _, slot in ipairs(list.slots) do
			for index, item in ipairs(slot.items) do
				if item.isBis then
					rowCount = rowCount + 1
					local row = setRowAt(rowCount)
					row.slot = slot
					row.selection:SetShown(slot == picked)
					row.slotName:SetText(index == 1 and slot.name or "")
					Style.SetTextColor(row.slotName, slot == picked and "gold" or "textDim")
					row.item = item
					row.icon:SetItem(item.itemID)
					row.icon:SetOwned(item.isOwned)
					row.name:SetText(itemName(item))
					row.place:SetText(item.source.place)
					row.chance:SetText(Planner.DropChanceText(item.source))
					row:Show()
				end
			end
		end
		for index = rowCount + 1, #setRows do setRows[index]:Hide() end
		setArea:SetContentHeight(rowCount * setRowHeight)

		rankingCaption:SetText(picked.name:upper())
		bonusNote:SetShown(picked.bonusLostFrom ~= nil)
		local y = 0
		for index, item in ipairs(picked.items) do
			if index == picked.bonusLostFrom then
				bonusNote.label:SetText("Without the bonus of " .. picked.setName)
				bonusNote:ClearAllPoints()
				bonusNote:SetPoint("TOPLEFT", 0, -y)
				bonusNote:SetPoint("TOPRIGHT", 0, -y)
				y = y + noteHeight
			end
			local row = rankingRowAt(index)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			row:SetPoint("TOPRIGHT", 0, -y)
			row.rank:SetText(item.rank)
			row.item = item
			row.icon:SetItem(item.itemID)
			-- What you wear says so by itself.
			row.icon:SetOwned(item.isOwned and not item.isWorn)
			row.name:SetText(itemName(item))
			row.detail:SetText(Planner.ItemSourceText(item.source))
			row.behind:SetText(item.isBis and "BiS" or item.behind == 0 and "0" or string.format("-%.1f", item.behind))
			Style.SetTextColor(row.behind, item.isBis and "text" or "textDim")
			row.chance:SetText(Planner.DropChanceText(item.source))
			row.wornChip:SetShown(item.isWorn)
			row:Show()
			y = y + itemRowHeight
		end
		for index = #picked.items + 1, #rankingRows do rankingRows[index]:Hide() end
		rankingArea:SetContentHeight(y)
	end
	return view, draw
end
