-- The Talents tab: the class plan's talent order, one row per point, with what the character has. On the right the
-- next talent, Learn, the talents not in the plan and the edits.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
local rightWidth = 340
local rowHeight, problemRowHeight = 40, 60

-- The talents the logged-in character has, when the plan is for it (not for another character).
local function liveFor(plan)
	if plan.character or plan.isClassPlan then return nil end
	return Planner.ReadTalentState(plan.classFile)
end

local function talentText(talent, rank)
	return string.format("%s %d/%d", talent and talent.name or "?", rank or 0, talent and talent.maxRank or 0)
end

----------------------------------------------------------------------------------------------------
-- A point row: number, icon, name with rank, status, and move up, move down, remove
----------------------------------------------------------------------------------------------------
local function createPointRow(row, onSelect, onMove, onRemove)
	row.selection = Style.Selection(row)
	Style.AddHighlight(row)
	row.number = Style.Text(row, Style.size.caption, "faint")
	row.number:SetJustifyH("RIGHT")
	row.number:SetPoint("TOPLEFT", 4, -12)
	row.number:SetWidth(28)
	row.icon = Style.Icon(row, 24)
	row.icon:SetPoint("TOPLEFT", 40, -8)
	row.removeButton = Style.GlyphButton(row, "close", function(self) onRemove(self:GetParent().data) end)
	row.removeButton:SetPoint("TOPRIGHT", -4, -6)
	Style.SetTooltip(row.removeButton, function() return "Remove this point" end)
	row.downButton = Style.GlyphButton(row, "chevron", function(self) onMove(self:GetParent().data, 1) end)
	row.downButton:SetPoint("RIGHT", row.removeButton, "LEFT", 0, 0)
	Style.SetTooltip(row.downButton, function() return "Take it one point later" end)
	row.upButton = Style.GlyphButton(row, "chevron", function(self) onMove(self:GetParent().data, -1) end)
	row.upButton.glyph:SetRotation(math.pi)
	row.upButton:SetPoint("RIGHT", row.downButton, "LEFT", 0, 0)
	Style.SetTooltip(row.upButton, function() return "Take it one point earlier" end)
	row.status = Style.Text(row, Style.size.caption)
	row.status:SetJustifyH("RIGHT")
	row.status:SetPoint("RIGHT", row.upButton, "LEFT", -8, 0)
	row.status:SetPoint("TOP", 0, -13)
	row.statusGlyph = Style.Glyph(row, "check", 12, "green")
	row.statusGlyph:SetPoint("RIGHT", row.status, "LEFT", -4, 0)
	row.name = Style.Text(row, Style.size.body, "text")
	row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -3)
	row.name:SetPoint("RIGHT", row.status, "LEFT", -24, 0)
	row.problem = Style.Wrap(Style.Text(row, Style.size.caption, "amber"), 1)
	row.problem:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
	row.problem:SetPoint("RIGHT", row.upButton, "LEFT", -8, 0)
	row:SetScript("OnClick", function(self) onSelect(self.data) end)
	row:HookScript("OnEnter", function(self)
		local data = self.data
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(data.title, 1, 1, 1)
		local dim = Style.color.textDim
		GameTooltip:AddLine(data.treeName .. " · point " .. data.index, dim[1], dim[2], dim[3], true)
		if data.problemText then GameTooltip:AddLine(data.problemText, Style.color.amber[1], Style.color.amber[2], Style.color.amber[3], true) end
		Style.ShowTooltip()
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	row.isCreated = true
end

local function fillPointRow(row, data)
	row.data = data
	row.number:SetText(data.index)
	row.icon.texture:SetTexture(data.icon)
	row.name:SetText(data.title)
	row.status:SetText(data.statusText)
	Style.SetTextColor(row.status, data.statusColor)
	row.statusGlyph:SetShown(data.isDone)
	row.problem:SetText(data.problemText or "")
	row.problem:SetShown(data.problemText ~= nil)
	row.selection:SetShown(data.isSelected)
	-- Hidden, not disabled: a disabled glyph looks the same and eats the row's click.
	row.upButton:SetShown(data.index > 1)
	row.downButton:SetShown(not data.isLast)
end

----------------------------------------------------------------------------------------------------
-- The tab
----------------------------------------------------------------------------------------------------
function Planner.BuildTalentsTab(panel)
	local rightCard, listCard = Style.Card(panel), Style.Card(panel)
	rightCard:SetPoint("TOPRIGHT")
	rightCard:SetPoint("BOTTOMRIGHT")
	rightCard:SetWidth(rightWidth)
	listCard:SetPoint("TOPLEFT")
	listCard:SetPoint("BOTTOMLEFT")
	listCard:SetPoint("RIGHT", rightCard, "LEFT", -gap, 0)

	local shownBuildByClass, selectedIndex = {}, nil
	local current = {}

	local listCaption = Style.Caption(listCard, "Talent order")
	listCaption:SetPoint("TOPLEFT", 16, -16)
	local summary = Style.Text(listCard, Style.size.caption, "textDim")
	summary:SetPoint("LEFT", listCaption, "RIGHT", 12, 0)
	-- Each recommended plan is a guide's order; edits stay with the plan they were made in.
	-- An edit also changes the game talent window when it is open: its glow, badges and tooltip lines.
	local function redrawPlan()
		Planner.RefreshWindow()
		Planner.StopTalentPath()
		Planner.UpdateTalentHighlight()
	end
	local planChoice = Style.Dropdown(listCard, "Plan", function(menu)
		for _, choice in ipairs(Planner.TalentPlanChoices(current.classFile) or {}) do
			menu:AddRadio(choice.name, current.planKey == choice.key, function()
				Planner.ChooseTalentPlan(current.classFile, choice.key)
				selectedIndex = nil
				redrawPlan()
			end, { detail = choice.source })
		end
	end)
	planChoice:SetSize(330, 32)
	planChoice:SetPoint("TOPRIGHT", -16, -10)
	Style.SetTooltip(planChoice, function()
		return "Recommended plans", "Your changes stay with each plan."
	end)
	local segments = {}
	local function onMove(data, delta)
		if Planner.MoveTalentPoint(current.classFile, current.buildIndex, data.index, delta) and selectedIndex == data.index then
			selectedIndex = data.index + delta
		end
		redrawPlan()
	end
	local function onRemove(data)
		Planner.RemoveTalentPoint(current.classFile, current.buildIndex, data.index)
		if selectedIndex and selectedIndex >= data.index then selectedIndex = selectedIndex > 1 and selectedIndex - 1 or nil end
		redrawPlan()
	end
	local function onSelect(data)
		selectedIndex = selectedIndex ~= data.index and data.index or nil
		Planner.RefreshWindow()
	end
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtentCalculator(function(_, data) return data.height end)
	view:SetElementInitializer("Button", function(row, data)
		if not row.isCreated then createPointRow(row, onSelect, onMove, onRemove) end
		fillPointRow(row, data)
	end)
	local listArea = CreateFrame("Frame", nil, listCard)
	listArea:SetPoint("TOPLEFT", 16, -96)
	listArea:SetPoint("BOTTOMRIGHT", -16, 64)
	local footerLine = Style.Hairline(listCard)
	footerLine:SetPoint("BOTTOMLEFT", 16, 56)
	footerLine:SetPoint("BOTTOMRIGHT", -16, 56)
	local addLabel = Style.Text(listCard, Style.size.body, "textDim")
	addLabel:SetText("Add")
	addLabel:SetPoint("BOTTOMLEFT", 16, 22)
	local list = Style.ScrollList(listArea, view)

	-- The right card: the next talent, Learn, not in the plan, change the plan.
	local nextCaption = Style.Caption(rightCard, "Next talent")
	nextCaption:SetPoint("TOPLEFT", 16, -16)
	local nextIcon = Style.Icon(rightCard, 36)
	nextIcon:SetPoint("TOPLEFT", 16, -42)
	nextIcon:EnableMouse(true)
	nextIcon:SetScript("OnEnter", function(self)
		if not current.nextSpellID then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetSpellByID(current.nextSpellID)
		GameTooltip:Show()
	end)
	nextIcon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local nextName = Style.Wrap(Style.Text(rightCard, Style.size.title, "title", true), 2)
	nextName:SetPoint("TOPLEFT", nextIcon, "TOPRIGHT", 12, 0)
	nextName:SetPoint("RIGHT", -16, 0)
	local nextDetail = Style.Text(rightCard, Style.size.caption, "textDim")
	nextDetail:SetPoint("TOPLEFT", nextName, "BOTTOMLEFT", 0, -4)
	local statusText = Style.Wrap(Style.Text(rightCard, Style.size.body, "text"), 4)
	-- Under the name, which can take two lines; back at the card's left edge.
	statusText:SetPoint("TOPLEFT", nextDetail, "BOTTOMLEFT", -48, -14)
	statusText:SetPoint("RIGHT", -16, 0)
	local learnButton = Style.Button(rightCard, "Learn", "primary", function()
		local isLearned, reason = Planner.LearnTalent(current.nextSpellID, current.live)
		if not isLearned then print("|cffd4b06bFika Planner:|r " .. reason .. ".") end
		Planner.RefreshWindow()
	end)
	learnButton:SetPoint("TOPLEFT", statusText, "BOTTOMLEFT", 0, -12)
	Style.SetTooltip(learnButton, function() return InCombatLockdown() and "Not in combat" or nil end)
	local offCaption = Style.Caption(rightCard, "Not in this plan")
	local offText = Style.Wrap(Style.Text(rightCard, Style.size.body, "amber"), 4)
	offText:SetPoint("TOPLEFT", offCaption, "BOTTOMLEFT", 0, -6)
	offText:SetPoint("RIGHT", rightCard, "RIGHT", -16, 0)
	local useMineButton = Style.Button(rightCard, "Use my talents", "secondary", function()
		Planner.UseMyTalents(current.classFile, current.buildIndex, current.live)
		redrawPlan()
	end)
	useMineButton:SetPoint("TOPLEFT", offText, "BOTTOMLEFT", 0, -10)
	Style.SetTooltip(useMineButton, function() return "Starts the build with your talents now" end)
	local treeButtons = {}
	local sourceText = Style.Wrap(Style.Text(rightCard, Style.size.caption, "faint"), 3)
	sourceText:SetPoint("BOTTOMLEFT", 16, 16)
	sourceText:SetPoint("RIGHT", -16, 0)
	local resetLink = Style.Link(listCard, "Reset to recommended", nil, function()
		Planner.ResetTalentPlan(current.classFile)
		selectedIndex = nil
		redrawPlan()
	end)
	resetLink:SetPoint("BOTTOMRIGHT", -16, 21)
	Style.SetTooltip(resetLink, function() return "Your changes are lost" end)

	-- The tree menus: every talent of the tree with the ranks the build has, added after the selected point.
	local function fillTreeMenu(menu, treeIndex)
		local tree = Planner.talentTrees[current.classFile][treeIndex]
		local ranks = {}
		for _, spellID in ipairs(current.build.points) do ranks[spellID] = (ranks[spellID] or 0) + 1 end
		menu:AddCaption(tree.name)
		for _, talent in ipairs(tree.talents) do
			local rank = ranks[talent.spellID] or 0
			if rank < talent.maxRank then
				menu:AddButton(string.format("%s  %d/%d", talent.name, rank, talent.maxRank), function()
					local isAdded, reason = Planner.AddTalentPoint(current.classFile, current.buildIndex, talent.spellID, selectedIndex)
					if isAdded then
						selectedIndex = selectedIndex and selectedIndex + 1 or #current.build.points + 1
					else
						print("|cffd4b06bFika Planner:|r " .. reason .. ".")
					end
					redrawPlan()
				end)
			end
		end
	end

	-- No plan for the class: the plans there are, as buttons.
	local empty = CreateFrame("Frame", nil, listCard)
	empty:SetAllPoints(listCard)
	local emptyText = Style.Wrap(Style.Text(empty, Style.size.body, "textDim"))
	emptyText:SetJustifyH("CENTER")
	emptyText:SetPoint("LEFT", 48, 24)
	emptyText:SetPoint("RIGHT", -48, 24)
	local emptyButtons = {}

	local function showEmpty(plan)
		local classFiles = {}
		for classFile in pairs(Planner.talentPlans or {}) do classFiles[#classFiles + 1] = classFile end
		table.sort(classFiles)
		emptyText:SetText("No talent plan for " .. Planner.ClassName(plan.classFile) .. " yet")
		-- Centered rows that fit the card, so more class plans never run off its edge.
		local gap, maxWidth = 8, empty:GetWidth() - 96
		local rows, row, rowWidth, rowHeight = {}, {}, 0, 0
		for index, classFile in ipairs(classFiles) do
			local button = emptyButtons[index] or Style.Button(empty, "", "quiet", function(self) Planner.SelectPlan(nil, self.classFile) end)
			emptyButtons[index] = button
			button.classFile = classFile
			button:SetLabel("Plan as " .. Planner.ClassName(classFile))
			rowHeight = math.max(rowHeight, button:GetHeight())
			local width = button:GetWidth()
			if #row > 0 and maxWidth > 0 and rowWidth + gap + width > maxWidth then
				rows[#rows + 1] = { buttons = row, width = rowWidth }
				row, rowWidth = {}, 0
			end
			rowWidth = rowWidth + (#row > 0 and gap or 0) + width
			row[#row + 1] = button
		end
		if #row > 0 then rows[#rows + 1] = { buttons = row, width = rowWidth } end
		for rowIndex, buttonRow in ipairs(rows) do
			local left = -buttonRow.width / 2
			for _, button in ipairs(buttonRow.buttons) do
				button:ClearAllPoints()
				button:SetPoint("TOPLEFT", emptyText, "BOTTOM", left, -16 - (rowIndex - 1) * (rowHeight + gap))
				button:Show()
				left = left + button:GetWidth() + gap
			end
		end
		for index = #classFiles + 1, #emptyButtons do emptyButtons[index]:Hide() end
		empty:Show()
	end

	local planRegions = { listCaption, summary, planChoice, listArea, nextCaption, nextIcon, nextName, nextDetail, statusText, learnButton,
		offCaption, offText, useMineButton, sourceText, resetLink, footerLine, addLabel }

	return function(plan)
		local talentPlan = Planner.TalentPlan(plan.classFile)
		if not talentPlan then
			for _, region in ipairs(planRegions) do region:Hide() end
			for _, segment in pairs(segments) do segment:Hide() end
			for _, button in pairs(treeButtons) do button:Hide() end
			rightCard:Hide()
			listCard:ClearAllPoints()
			listCard:SetAllPoints(panel)
			showEmpty(plan)
			return
		end
		empty:Hide()
		rightCard:Show()
		listCard:ClearAllPoints()
		listCard:SetPoint("TOPLEFT")
		listCard:SetPoint("BOTTOMLEFT")
		listCard:SetPoint("RIGHT", rightCard, "LEFT", -gap, 0)
		for _, region in ipairs({ listCaption, summary, planChoice, listArea, nextCaption, statusText, sourceText, footerLine, addLabel }) do region:Show() end

		local classFile = plan.classFile
		local live = liveFor(plan)
		if current.classFile ~= classFile then selectedIndex = nil end
		local activeIndex = Planner.ActiveTalentBuild(talentPlan.builds, live and live.available or 0)
		local shownIndex = shownBuildByClass[classFile] or activeIndex
		if not talentPlan.builds[shownIndex] then shownIndex = activeIndex end
		local status = Planner.TalentStatus(classFile, talentPlan, live, shownIndex)
		current.classFile, current.buildIndex, current.build, current.live = classFile, shownIndex, status.build, live
		if current.planKey ~= talentPlan.key then selectedIndex = nil end
		current.planKey = talentPlan.key
		planChoice:SetValue(talentPlan.name)
		if selectedIndex and selectedIndex > #status.build.points then selectedIndex = nil end

		-- The build switch, one per class and build names.
		local labels = {}
		for index, build in ipairs(talentPlan.builds) do
			local lastPoint = talentPlan.builds[index + 1] and (talentPlan.builds[index + 1].fromPoint - 1) or #build.points
			labels[index] = string.format("%s · points %d-%d", build.name, build.fromPoint, math.max(build.fromPoint, lastPoint))
		end
		local segmentKey = classFile .. ":" .. talentPlan.key .. ":" .. table.concat(labels, "|")
		for key, segment in pairs(segments) do segment:SetShown(key == segmentKey) end
		if not segments[segmentKey] then
			local segment = Style.Segment(listCard, labels, function(index)
				shownBuildByClass[current.classFile] = index
				selectedIndex = nil
				Planner.RefreshWindow()
			end)
			segment:SetPoint("TOPLEFT", 16, -50)
			segments[segmentKey] = segment
		end
		segments[segmentKey]:Select(shownIndex)

		local index = Planner.TalentIndex(classFile)
		local trees = Planner.talentTrees[classFile]
		local rows, signature = {}, { shownIndex }
		for _, row in ipairs(status.rows) do
			local statusTextValue, statusColor = "", "faint"
			if live then
				local level = Planner.TalentPointLevel(row.index, live, plan.level)
				if row.isDone then
					statusTextValue, statusColor = "Done", "green"
				elseif status.next == row and shownIndex == activeIndex and not status.needsRespec and row.index <= live.available then
					statusTextValue, statusColor = "Next", "gold"
				elseif row.index <= live.spent then
					statusTextValue, statusColor = "Skipped", "amber"
				elseif level then
					statusTextValue = "Level " .. level
				else
					statusTextValue = "Ready"
				end
			end
			local talent = row.talent or index[row.spellID]
			local data = {
				index = row.index, spellID = row.spellID, title = talentText(talent, row.rank),
				treeName = talent and trees[talent.tree].name or "", icon = C_Spell.GetSpellTexture(row.spellID),
				statusText = statusTextValue, statusColor = statusColor, isDone = row.isDone or false,
				problemText = row.problem, isSelected = selectedIndex == row.index, isLast = row.index == #status.rows,
				height = row.problem and problemRowHeight or rowHeight,
			}
			rows[#rows + 1] = data
			signature[#signature + 1] = row.spellID .. ":" .. data.height
		end
		Style.ShowListData(list, table.concat(signature, "|"), rows, function() return CreateDataProvider(rows) end, fillPointRow)
		local plannedCount = #status.build.points
		summary:SetText(live and string.format("%d of %d points spent", live.spent, live.available) or string.format("%d points", plannedCount))

		local nextRow = status.next
		current.nextSpellID = nextRow and nextRow.spellID
		nextIcon:SetShown(nextRow ~= nil)
		nextName:SetShown(nextRow ~= nil)
		nextDetail:SetShown(nextRow ~= nil)
		if nextRow then
			nextIcon.texture:SetTexture(C_Spell.GetSpellTexture(nextRow.spellID))
			nextName:SetText(talentText(nextRow.talent, nextRow.rank))
			nextDetail:SetText(string.format("%s · point %d", nextRow.talent and trees[nextRow.talent.tree].name or "", nextRow.index))
		else
			local firstRow = status.rows[1]
			nextName:SetShown(true)
			nextName:SetText(firstRow and "Build done" or "No points yet")
		end
		local message
		if not live then
			message = plan.character and ("Talents not saved for " .. Planner.CharacterName(plan.character)) or ""
		elseif shownIndex ~= activeIndex then
			message = string.format("%s build until point %d", talentPlan.builds[activeIndex].name, status.build.fromPoint - 1)
		elseif status.needsRespec then
			message = "Respec at a trainer"
		elseif status.isDone and live.available > #status.build.points and not talentPlan.builds[shownIndex + 1] then
			message = string.format("Plan ends at point %d", #status.build.points)
		elseif status.isDone or (live.unspent or 0) > 0 then
			-- "Build done" and "22 of 23 points spent" say it already.
			message = ""
		else
			local level = Planner.TalentPointLevel(live.available + 1, live, plan.level)
			message = level and string.format("Next point at level %d", level) or "No points to spend"
		end
		statusText:SetText(message)
		local canLearn = live ~= nil and (live.unspent or 0) > 0 and nextRow ~= nil and not nextRow.problem and not status.needsRespec
			and shownIndex == activeIndex and nextRow.index <= live.available
		learnButton:SetShown(canLearn)
		if canLearn then learnButton:SetLabel("Learn") end
		local below = canLearn and learnButton or statusText

		local offParts = {}
		for _, off in ipairs(status.offPlan) do offParts[#offParts + 1] = string.format("%s %d/%d", off.talent.name, off.rank, off.talent.maxRank) end
		-- Skipped points only while no respec is due (after one, every point of the new build is still to take).
		if not status.needsRespec then
			for skippedIndex, row in ipairs(status.skipped) do
				if skippedIndex <= 3 then offParts[#offParts + 1] = "skipped " .. talentText(row.talent, row.rank) end
			end
			if #status.skipped > 3 then offParts[#offParts + 1] = string.format("%d more skipped", #status.skipped - 3) end
		end
		local hasOff = live ~= nil and #offParts > 0 and shownIndex == activeIndex
		offCaption:SetShown(hasOff)
		offText:SetShown(hasOff)
		useMineButton:SetShown(hasOff)
		if hasOff then
			offCaption:ClearAllPoints()
			offCaption:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -20)
			offText:SetText(table.concat(offParts, ", "))
			below = useMineButton
		end

		-- Add a talent: one menu per tree, in the list's footer.
		local previous = addLabel
		for treeIndex, tree in ipairs(trees) do
			local key = classFile .. ":" .. treeIndex
			if not treeButtons[key] then
				local button = Style.MenuButton(listCard, tree.name, "plus", function(menu) fillTreeMenu(menu, treeIndex) end)
				-- A menu button takes the width its caller gives: the glyph, the label and the padding.
				button:SetWidth(math.ceil(button.label:GetStringWidth()) + 56)
				Style.SetTooltip(button, function()
					return "Add a " .. tree.name .. " talent", selectedIndex and string.format("After point %d", selectedIndex) or "At the end"
				end)
				treeButtons[key] = button
			end
			local button = treeButtons[key]
			button:ClearAllPoints()
			button:SetPoint("LEFT", previous, "RIGHT", previous == addLabel and 12 or 8, 0)
			button:Show()
			previous = button
		end
		for key, button in pairs(treeButtons) do
			if not key:find("^" .. classFile .. ":") then button:Hide() end
		end

		sourceText:SetText(talentPlan.isEdited and ("Your own order, from: " .. (talentPlan.source or "the recommended plan"))
			or ("Recommended: " .. (talentPlan.source or "")))
		resetLink:SetShown(talentPlan.isEdited)
	end
end
