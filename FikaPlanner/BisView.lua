-- The Gear tab's Best in Slot view: the best set of a build, the same whatever you wear (left), and the ranking of the picked slot (right).
-- A switch on top: wowsims' set with its sims, or the one of Wowhead's guide with its ranks. The logic is BisList.lua.

local _, Planner = ...
local Style = Planner.Style
local columnHead = Planner.SimColumnHead
local gap = Style.gap
local setWidth, setRowHeight, itemRowHeight, noteHeight = 720, 40, 52, 36
local chanceWidth, gainWidth, guideRankWidth = 100, 72, 150
local lineHeight = 18
-- The room of the ranking's rows: the window has one size.
local rankingWidth = 1400 - 2 * gap - setWidth - gap - 20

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
	buildMenu:SetSize(260, 32)
	buildMenu:SetPoint("LEFT", viewSwitch, "RIGHT", 16, 0)
	local sourceSwitch = Style.Segment(view, { "wowsims", "Wowhead" }, function(index)
		Planner.WindowState().isBisGuide = index == 2 or nil
		Planner.RefreshWindow()
	end)
	sourceSwitch:SetPoint("LEFT", buildMenu, "RIGHT", 16, 0)
	-- How old the list is.
	local status = CreateFrame("Frame", nil, view)
	status:SetSize(1, 32)
	status:SetPoint("LEFT", sourceSwitch, "RIGHT", 16, 0)
	status.dps = Style.Text(status, Style.size.body, "text", true)
	status.dps:SetPoint("LEFT")
	status.age = Style.Text(status, Style.size.body, "textDim")

	local setCaption = Style.Caption(setCard, "BiS set")
	setCaption:SetPoint("TOPLEFT", 16, -18)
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
	local gainHead = columnHead(rankingCard, "DPS", 16 + chanceWidth, gainWidth,
		"What wowsims' set gains or loses with this item instead, of two rings the better swap. One item at a time: two gains do not add up.")
	local guideHead = columnHead(rankingCard, "Rank", 16 + chanceWidth, guideRankWidth, "What the guide calls it. Its ranks leave set bonuses out.")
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
	-- Hidden: counting lines writes each piece of the text into its font string.
	local nameMeasure, detailMeasure = Style.Text(rankingCard, Style.size.body), Style.Text(rankingCard, Style.size.caption)
	nameMeasure:Hide()
	detailMeasure:Hide()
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
		row.name = Style.Wrap(Style.Text(row, Style.size.body), 2, 0)
		row.name:SetPoint("TOPLEFT", 86, -6)
		row.detail = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"), 2, 0)
		row.detail:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
		row.chance = Style.Text(row, Style.size.body, "textDim")
		row.chance:SetPoint("RIGHT", -4, 0)
		row.gain = Style.Text(row, Style.size.body, "text", true)
		row.percent = Style.Text(row, Style.size.caption, "faint")
		row.percent:SetPoint("RIGHT", -(4 + chanceWidth), -10)
		row.guideRank = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"), 3, 0)
		row.guideRank:SetPoint("RIGHT", -(4 + chanceWidth), 0)
		row.guideRank:SetWidth(guideRankWidth)
		row.guideRank:SetJustifyH("RIGHT")
		row.wornChip = Style.Chip(row, "neutral")
		row.wornChip:Set("neutral", "Worn")
		rankingRows[index] = row
		return row
	end

	local function draw(plan)
		if shownPlan and shownPlan.classFile ~= plan.classFile then rankingArea:ScrollToTop() end
		shownPlan = plan
		local windowState = Planner.WindowState()
		local build = Planner.ShownBisBuild(plan)
		-- The switch stays on Wowhead for the next build that has a guide.
		local isGuide = windowState.isBisGuide == true and build ~= nil and build.guide ~= nil
		local list = Planner.BisList(plan, Planner.CollectOwnership(plan), isGuide and build.guide or build)
		buildMenu:SetShown(build ~= nil)
		sourceSwitch:SetShown(build ~= nil)
		for _, part in ipairs({ setCard, rankingCard, status }) do part:SetShown(list ~= nil) end
		emptyText:SetShown(list == nil)
		if build then
			buildMenu:SetValue(build.name)
			sourceSwitch:Select(isGuide and 2 or 1)
			sourceSwitch:SetOff(2, not build.guide and "Wowhead has no gear guide for this build" or nil)
		end
		if not list then return end
		setCaption:SetText(isGuide and "WOWHEAD'S BIS SET" or "WOWSIMS' BIS SET")
		status.dps:SetShown(not isGuide)
		status.dps:SetText((BreakUpLargeNumbers and BreakUpLargeNumbers(build.dps) or build.dps) .. " DPS")
		status.age:ClearAllPoints()
		status.age:SetPoint("LEFT", isGuide and status or status.dps, isGuide and "LEFT" or "RIGHT", isGuide and 0 or 6, 0)
		if isGuide then
			local year, month, dayOfMonth = build.guide.updated:match("(%d+)-(%d+)-(%d+)")
			local updatedAt = time({ year = tonumber(year), month = tonumber(month), day = tonumber(dayOfMonth), hour = 12 })
			status.age:SetText("guide from " .. date("%d %b", updatedAt):gsub("^0", "") .. ", fetched " .. Fika.AgoText(time() - build.guide.readAt))
		else
			status.age:SetText("· simmed " .. Fika.AgoText(time() - build.simmedAt))
		end
		gainHead:SetShown(not isGuide)
		guideHead:SetShown(isGuide)
		local picked = list.slotByName[windowState.bisSlot or ""] or list.slots[1]

		local rowCount = 0
		for _, slot in ipairs(list.slots) do
			local isFirst = true
			for _, item in ipairs(slot.items) do
				if item.isBis then
					rowCount = rowCount + 1
					local row = setRowAt(rowCount)
					row.slot = slot
					row.selection:SetShown(slot == picked)
					row.slotName:SetText(isFirst and slot.name or "")
					isFirst = false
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
			local rankWidth = isGuide and guideRankWidth or gainWidth
			local textRoom = rankingWidth - 86 - (4 + chanceWidth + rankWidth + 12)
			local nameRoom = textRoom - (item.isWorn and row.wornChip:GetWidth() + 8 or 0)
			row.name:SetWidth(nameRoom)
			row.detail:SetWidth(textRoom)
			row.wornChip:SetPoint("TOPRIGHT", -(4 + chanceWidth + rankWidth + 12), -6)
			local hasPercent = item.gain ~= nil and item.gain ~= 0
			row.gain:SetShown(not isGuide)
			row.percent:SetShown(hasPercent)
			row.guideRank:SetShown(isGuide)
			row.gain:SetPoint("RIGHT", -(4 + chanceWidth), hasPercent and 8 or 0)
			if isGuide then
				row.guideRank:SetText(item.rankText)
				Style.SetTextColor(row.guideRank, item.isBis and "text" or "textDim")
			else
				row.gain:SetText(item.isBis and "In set" or hasPercent and Planner.GainText(item.gain) or "0")
				row.percent:SetText(string.format("%.1f%%", 100 * math.abs(item.gain) / build.dps))
				Style.SetTextColor(row.gain, item.isBis and "text" or item.gain > 0 and "green" or "textDim")
			end
			local extraLines = Style.LineCount(nameMeasure, itemName(item), nameRoom) - 1 + Style.LineCount(detailMeasure, Planner.ItemSourceText(item.source), textRoom) - 1
			row:SetHeight(itemRowHeight + extraLines * lineHeight)
			row.chance:SetText(Planner.DropChanceText(item.source))
			row.wornChip:SetShown(item.isWorn)
			row:Show()
			y = y + itemRowHeight + extraLines * lineHeight
		end
		for index = #picked.items + 1, #rankingRows do rankingRows[index]:Hide() end
		rankingArea:SetContentHeight(y)
	end
	return view, draw
end
