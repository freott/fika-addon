-- The Characters tab: every character in one table (level, gold, what the cooldowns made and make a day, professions
-- with skill, and craft cooldowns as tiles),
-- and "Find an item" over the bags, bank and mail of all of them. Names, ages, end times and profits are in tooltips;
-- old data shows in amber. A click on a character plans for it in the other tabs; a drag puts it in another place.

local addonName, Planner = ...
local Style = Planner.Style
-- The same gap between every column. Professions and Cooldowns grow into spare width while their tiles or the Total's
-- counts need it; the rest stays at the right end.
local columnGap = 24
-- Table rows: 12 left of the content, 8 right of it.
local rowLeft, rowRight = 12, 8
-- The character: the class icon in a 2 px class color edge, the level on a tag across its foot, the name beside it.
local portraitSize, levelTagHeight = 40, 18
local nameX = rowLeft + portraitSize + 12
-- Past this width a name wraps to two lines (first and last name).
local nameMaxWidth = 130
local characterRowHeight, totalRowHeight, foldedRowHeight = 60, 52, 44
-- Professions on one line: the primaries, then the secondaries in their own columns, each highest skill first.
local chipWidth, chipHeight, chipIconSize, chipGap = 56, 28, 24, 8
-- Cooldowns: the icon and the time left (the name is in the tooltip), as many a line as the column holds.
local tileHeight, tileIconSize, tileGap = 32, 26, 6
local tileTextX = 3 + tileIconSize + 8
-- The folded characters' row: their class icons overlapping, the count and a chevron.
local foldedIconSize, foldedIconStep, foldedIconMax = 28, 20, 6
-- Room at the right end of a row for the fold and remove buttons.
local rowButtonSize, rowButtonsRoom = 24, 60
local maxSkill = 300
-- Herbalism, Mining and Skinning by skill line: their ranks need other levels.
local gatheringSkillLines = { [182] = true, [186] = true, [393] = true }
-- The next rank by the skill's cap, and the level it needs (basics/professions.md, rank gates).
local craftingRanks = { [75] = { "Journeyman", 10 }, [150] = { "Expert", 20 }, [225] = { "Artisan", 35 } }
local gatheringRanks = { [75] = { "Journeyman" }, [150] = { "Expert", 10 }, [225] = { "Artisan", 25 } }
-- The three secondaries on every row's second line.
local secondaryProfessions = Planner.secondaryProfessions
local headHeight = 36
-- Find an item: the popup's size, its category list and rows.
local popupWidth, popupHeight, categoryListWidth, itemRowHeight = 620, 460, 170, 52
-- Item classes (GetItemInfoInstant): 0 consumable, 2 weapon, 4 armor, 5 reagent, 7 trade goods, 9 recipe.
local itemCategories = {
	{ name = "All" },
	{ name = "Trade goods", classIDs = { [5] = true, [7] = true } },
	{ name = "Consumables", classIDs = { [0] = true } },
	{ name = "Gear", classIDs = { [2] = true, [4] = true } },
	{ name = "Recipes", classIDs = { [9] = true } },
	{ name = "Other" },
}

local function plain(text)
	return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function characterName(character)
	return character.isYou and Planner.PlayerFullName() or Planner.CharacterName(character.record)
end

local setClassIcon, createClassIcon = Planner.SetClassIcon, Planner.CreateClassIcon

local function showTooltip(owner, title, lines)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(title, 1, 1, 1)
	for _, line in ipairs(lines) do
		local rgb = Style.color[line[2] or "textDim"]
		GameTooltip:AddLine(line[1], rgb[1], rgb[2], rgb[3], true)
	end
	Style.ShowTooltip()
end

-- An invisible frame over a part of a row that shows lines in a tooltip: hover.title and hover.lines.
local function createHover(parent)
	local hover = CreateFrame("Button", nil, parent)
	hover:SetScript("OnEnter", function(self)
		if self.tooltip then
			Planner.ShowCooldownTooltip(self, self.tooltip)
		elseif self.lines then
			showTooltip(self, self.title, self.lines)
		end
	end)
	hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return hover
end

-- A part of a character row with its own tooltip: the row stays lit under it, and a click or drag on it is the row's.
-- The drag dots and the fold button show while the mouse is over a character row or one of its parts.
local function showRowControls(row, isShown)
	local isCharacter = row.data and row.data.kind == "character"
	row.grip:SetShown(isShown and isCharacter and not row.data.isFolded)
	row.foldButton:SetShown(isShown and isCharacter)
	row.removeButton:SetShown(isShown and isCharacter and not row.data.isYou)
end

local function isOverRowControls(row)
	return row:IsMouseOver() or row.foldButton:IsMouseOver() or row.removeButton:IsMouseOver()
end

local function joinRow(part, row)
	part:HookScript("OnEnter", function()
		if not row:IsMouseEnabled() then return end
		row.highlight:SetShown(true)
		row:LockHighlight()
		showRowControls(row, true)
	end)
	part:HookScript("OnLeave", function()
		row:UnlockHighlight()
		if not isOverRowControls(row) then showRowControls(row, false) end
	end)
	part:RegisterForClicks("LeftButtonUp")
	part:SetScript("OnClick", function(_, button) row:Click(button) end)
	part:RegisterForDrag("LeftButton")
	part:SetScript("OnDragStart", function() row:GetScript("OnDragStart")(row) end)
	part:SetScript("OnDragStop", function() row:GetScript("OnDragStop")(row) end)
end

----------------------------------------------------------------------------------------------------
-- The character table
----------------------------------------------------------------------------------------------------
-- A cooldown or weekly tile: the icon with the game's clock swipe while it runs and the time left; when ready green
-- with a glow and "Ready". The name is in the tooltip. A craft with a reagent shows how many the account has.
local function createCooldownTile(parent)
	local tile = CreateFrame("Button", nil, parent)
	tile:SetHeight(tileHeight)
	tile.background = Style.RoundedFill(tile, Style.radius.control)
	tile.icon = Style.Icon(tile, tileIconSize)
	tile.icon:SetPoint("LEFT", 3, 0)
	tile.glow = tile:CreateTexture(nil, "BACKGROUND", nil, 2)
	tile.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	tile.glow:SetBlendMode("ADD")
	tile.glow:SetSize(tileIconSize * 1.75, tileIconSize * 1.75)
	tile.glow:SetPoint("CENTER", tile.icon, "CENTER")
	local green = Style.color.green
	tile.glow:SetVertexColor(green[1], green[2], green[3], 0.6)
	tile.swipe = CreateFrame("Cooldown", nil, tile.icon, "CooldownFrameTemplate")
	tile.swipe:SetAllPoints(tile.icon)
	tile.swipe:SetHideCountdownNumbers(true)
	tile.swipe:SetDrawEdge(true)
	-- The count sits above the swipe.
	tile.countFrame = CreateFrame("Frame", nil, tile)
	tile.countFrame:SetAllPoints(tile.icon)
	tile.countFrame:SetFrameLevel(tile.swipe:GetFrameLevel() + 2)
	tile.count = Style.Text(tile.countFrame, Style.size.caption, "text", true)
	tile.count:SetPoint("BOTTOMRIGHT", 1, -1)
	tile.timeLeft = Style.Text(tile, Style.size.body, "text", true)
	tile.clock = Style.Glyph(tile, "clock", 16, "amber")
	tile.clock:SetPoint("LEFT", tileTextX, 0)
	tile:SetScript("OnEnter", function(self)
		local place = self.place
		if place.isWeekly then
			Planner.ShowCooldownTooltip(self, Planner.WeeklyTooltip(place.doneUntil, time()))
			return
		end
		local tooltip = Planner.CooldownTooltip(place.cooldown.tracked, place.record, place.profession, time())
		if place.reagentRows and #place.reagentRows > 0 then
			local rows = {}
			for _, entry in ipairs(place.reagentRows) do rows[#rows + 1] = { name = characterName(entry.character), count = entry.count } end
			table.insert(tooltip.sections, { caption = place.reagentName:upper(), rows = rows })
		end
		Planner.ShowCooldownTooltip(self, tooltip)
	end)
	tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
	joinRow(tile, parent)
	-- After joinRow: its row click would replace this one. Any cooldown opens its guide, running or ready.
	tile:SetScript("OnClick", function(self, button)
		local place = self.place
		if place.isWeekly or not Planner.OpenCooldownGuide then
			parent:Click(button)
			return
		end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		GameTooltip:Hide()
		Planner.OpenCooldownGuide(place.character, place.cooldown.tracked, place.profession, place.isReady, self)
	end)
	return tile
end

-- The swipe's length: the shortest cooldown of the craft that still holds the time left (a transmute is 47 or 23 h).
local function swipeSeconds(tracked, secondsLeft)
	local best
	for _, hours in pairs(tracked.hoursBySpellID or {}) do
		if hours * 3600 >= secondsLeft and (not best or hours * 3600 < best) then best = hours * 3600 end
	end
	if tracked.hours * 3600 >= secondsLeft and (not best or tracked.hours * 3600 < best) then best = tracked.hours * 3600 end
	return best or secondsLeft
end

-- A due weekly (its last 2 days): amber, a clock and the time left. Ready: green with a glow. Held (Dedicated Study
-- below 300): no swipe, "Wait for 300" in amber.
local function fillCooldownTile(tile, place, x, y, width)
	tile.place = place
	tile.icon:SetIcon(place.icon)
	local isGreen = place.isReady and not place.isDue
	-- Only a ready or due tile has a fill: the others are the icon and the time on the row.
	tile.background:SetColor(isGreen and "green" or place.isDue and "amber" or "white", (isGreen or place.isDue) and 0.12 or 0)
	if isGreen then Style.SetBorderColor(tile.icon.border, "green", 1) end
	if place.isDue then Style.SetBorderColor(tile.icon.border, "amber", 1) end
	tile.glow:SetShown(isGreen)
	if place.isReady or place.isHeld then
		tile.swipe:SetCooldown(0, 0)
	else
		tile.swipe:SetCooldown(GetTime() - (place.swipeSeconds - place.secondsLeft), place.swipeSeconds)
	end
	tile.clock:SetShown(place.isDue or false)
	tile.timeLeft:ClearAllPoints()
	tile.timeLeft:SetPoint("LEFT", tileTextX + (place.isDue and 20 or 0), 0)
	tile.timeLeft:SetText(place.timeText)
	Style.SetTextColor(tile.timeLeft, (place.isDue or place.isHeld) and "amber" or isGreen and "green" or place.isDone and "faint" or "text")
	tile.countFrame:SetShown(place.reagentCount ~= nil)
	if place.reagentCount then
		tile.count:SetText(place.reagentCount)
		Style.SetTextColor(tile.count, place.reagentCount == 0 and "textDim" or "text")
	end
	tile:SetSize(width, tileHeight)
	tile:ClearAllPoints()
	tile:SetPoint("TOPLEFT", x, y)
	tile:Show()
end

-- A profession chip: the icon and the skill, a soft green check at 300; the name and what to train are in its tooltip.
-- Secondaries are dim.
local function createProfessionChip(row)
	local chip = createHover(row)
	joinRow(chip, row)
	chip:SetSize(chipWidth, chipHeight)
	chip.icon = chip:CreateTexture(nil, "ARTWORK")
	chip.icon:SetSize(chipIconSize, chipIconSize)
	chip.icon:SetPoint("LEFT")
	chip.skill = Style.Text(chip, Style.size.body)
	chip.skill:SetPoint("LEFT", chipIconSize + 6, 0)
	chip.check = Style.Glyph(chip, "check", 16, "green")
	chip.check:SetPoint("LEFT", chipIconSize + 6, 0)
	chip.check:SetAlpha(0.7)
	return chip
end

local function fillProfessionChip(chip, profession, x, y)
	chip:ClearAllPoints()
	chip:SetPoint("TOPLEFT", x, y)
	chip.icon:SetTexture(profession.icon)
	local isMaxed = profession.rank == maxSkill
	chip.check:SetShown(isMaxed)
	chip.skill:SetShown(not isMaxed)
	chip.skill:SetText(tostring(profession.rank))
	Style.SetTextColor(chip.skill, profession.isSecondary and "textDim" or "text")
	chip.title = profession.name
	chip.lines = profession.rankText and { { profession.rankText, "amber" } } or {}
	chip:Show()
end

-- The class icon in a 2 px class color edge, with the level on a dark tag across its foot.
local function createPortrait(row)
	local portrait = CreateFrame("Frame", nil, row)
	portrait:SetSize(portraitSize, portraitSize)
	portrait.edge = portrait:CreateTexture(nil, "ARTWORK", nil, 1)
	portrait.edge:SetAllPoints()
	portrait.icon = portrait:CreateTexture(nil, "ARTWORK", nil, 2)
	portrait.icon:SetPoint("TOPLEFT", 2, -2)
	portrait.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	portrait.tag = CreateFrame("Frame", nil, portrait)
	portrait.tag:SetHeight(levelTagHeight)
	portrait.tag:SetPoint("CENTER", portrait, "BOTTOM", 0, 1)
	portrait.tag:SetFrameLevel(portrait:GetFrameLevel() + 2)
	Style.RoundedFill(portrait.tag, Style.radius.control):SetColor("panel3", 1)
	portrait.tagBorder = Style.RoundedBorder(portrait.tag, Style.radius.control, "white", 1)
	portrait.level = Style.Text(portrait.tag, Style.size.caption, "text", true)
	portrait.level:SetPoint("CENTER")
	return portrait
end

local function fillPortrait(portrait, data)
	local classColor = data.classColor
	portrait.edge:SetColorTexture(classColor.r, classColor.g, classColor.b, 1)
	setClassIcon(portrait.icon, data.classFile)
	for _, texture in ipairs(portrait.tagBorder.parts) do texture:SetVertexColor(classColor.r, classColor.g, classColor.b, 1) end
	portrait.level:SetText(data.levelText)
	portrait.tag:SetWidth(data.levelTagWidth)
end

local function createCharacterRowParts(row)
	-- Your row: a lighter wash.
	row.youFill = Style.RoundedFill(row, Style.radius.control)
	row.youFill:SetShown(false)
	row.youFill:SetColor("white", 0.045)
	row.line = Style.Hairline(row, Style.tableLine.row)
	row.line:SetPoint("BOTTOMLEFT")
	row.line:SetPoint("BOTTOMRIGHT")
	-- The Total row's line above it, as bright as the line under the column heads. It sits on the row above's last
	-- pixel, where every other row line is, so the row above keeps its height.
	row.totalLine = Style.Hairline(row, Style.tableLine.head)
	row.totalLine:SetPoint("BOTTOMLEFT", row, "TOPLEFT")
	row.totalLine:SetPoint("BOTTOMRIGHT", row, "TOPRIGHT")
	-- Six dots on the left while the mouse is over the row: it can be dragged.
	row.grip = CreateFrame("Frame", nil, row)
	row.grip:SetSize(8, 12)
	row.grip:SetPoint("LEFT", 1, 0)
	for index = 0, 5 do
		local dot = Style.Fill(row.grip, "ARTWORK", "textDim")
		dot:SetSize(2, 2)
		dot:SetPoint("TOPLEFT", (index % 2) * 5, -math.floor(index / 2) * 5)
	end
	row.grip:Hide()
	row.portrait = createPortrait(row)
	row.name = Style.Wrap(Style.Text(row, Style.size.body, "text", true), 2)
	row.gold = Style.Text(row, Style.size.body)
	row.gold:SetJustifyH("RIGHT")
	row.goldHover = createHover(row)
	joinRow(row.goldHover, row)
	row.goldHover:SetPoint("TOPLEFT", row.gold, "TOPLEFT")
	row.goldHover:SetPoint("BOTTOMRIGHT", row.gold, "BOTTOMRIGHT")
	row.mailGold = Style.Text(row, Style.size.body, "textDim")
	row.mailGold:SetJustifyH("RIGHT")
	row.chips = {}
	for index = 1, 5 do row.chips[index] = createProfessionChip(row) end
	-- What the cooldowns made and make a day, each with its rows in a cooldown-style tooltip.
	for _, key in ipairs({ "made", "perDay" }) do
		local text = Style.Text(row, Style.size.body, "text", true)
		text:SetJustifyH("RIGHT")
		local hover = createHover(row)
		hover:SetAllPoints(text)
		joinRow(hover, row)
		row[key], row[key .. "Hover"] = text, hover
	end
	row.totalLabel = Style.Text(row, Style.size.title, "text", true)
	row.totalLabel:SetText("Total")
	row.tiles = {}
	-- The folded row: the class icons of the folded characters, their count and a chevron.
	row.foldedRings = {}
	row.foldedCount = Style.Text(row, Style.size.body, "textDim")
	row.foldedChevron = Style.Glyph(row, "chevron", 14, "textDim")
	row.foldedChevron:SetPoint("LEFT", row.foldedCount, "RIGHT", 6, 0)
	-- At the right end while the mouse is over the row: fold the character into the folded row, or back out of it, and
	-- remove it (never your own).
	local function createRowButton(glyphName, right, getTooltip, onClick)
		local button = CreateFrame("Button", nil, row)
		button:SetSize(rowButtonSize, rowButtonSize)
		button:SetPoint("RIGHT", -right, 0)
		button:SetFrameLevel(row:GetFrameLevel() + 5)
		button.fill = Style.RoundedFill(button, Style.radius.control)
		button.fill:SetColor("white", 0.06)
		button.glyph = Style.Glyph(button, glyphName, 14, "textDim")
		button.glyph:SetPoint("CENTER")
		button:Hide()
		button:SetScript("OnEnter", function(self)
			self.fill:SetColor("white", 0.12)
			local title, text = getTooltip()
			showTooltip(self, title, { { text } })
		end)
		button:SetScript("OnLeave", function(self)
			self.fill:SetColor("white", 0.06)
			GameTooltip:Hide()
			if not isOverRowControls(row) then showRowControls(row, false) end
		end)
		-- Hidden under the mouse it gets no OnLeave.
		button:SetScript("OnHide", function(self) self.fill:SetColor("white", 0.06) end)
		button:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			onClick()
		end)
		return button
	end
	row.removeButton = createRowButton("close", 6, function() return "Remove", "For a character you deleted: clears what is saved for it." end,
		function() Planner.ShowRemoveCharacterDialog(row.data.key) end)
	row.foldButton = createRowButton("shrink", 6 + rowButtonSize + 4, function()
		if row.data.isFolded then return "Unfold", "Back to a row of its own." end
		return "Fold", "Into one row at the bottom with the others you fold: their gold in one sum."
	end, function() row.data.onFold(row.data) end)
	Style.AddHighlight(row, 0.03)
	row:RegisterForDrag("LeftButton")
	row:HookScript("OnEnter", function(self)
		if self.data.kind == "character" then
			showRowControls(self, true)
			showTooltip(self, self.data.name, self.data.isFolded and { { "Click: plan for this character" } }
				or { { "Click: plan for this character" }, { "Drag: move the row" } })
		end
	end)
	row:SetScript("OnLeave", function(self)
		if not isOverRowControls(self) then showRowControls(self, false) end
		GameTooltip:Hide()
	end)
	row:SetScript("OnClick", function(self)
		if self.data.kind == "folded" then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			self.data.onToggle()
			return
		end
		if self.data.kind ~= "character" then return end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Planner.SelectPlan(not self.data.isYou and self.data.key or nil, nil)
	end)
	row:SetScript("OnDragStart", function(self) if self.data.kind == "character" and self.data.onDragStart then self.data.onDragStart(self) end end)
	row:SetScript("OnDragStop", function(self) if self.data.onDragStop then self.data.onDragStop(self) end end)
end

-- The folded row: the folded characters' class icons overlapping, their count, a chevron (up while open) and the gold.
local function fillFoldedRow(row, data)
	local centerY = -data.height / 2
	for index, classFile in ipairs(data.classFiles) do
		local ring = row.foldedRings[index]
		if not ring then
			ring = createClassIcon(row, foldedIconSize)
			ring:SetDrawLayer("ARTWORK", index * 2 - 8)
			ring.icon:SetDrawLayer("ARTWORK", index * 2 - 7)
			row.foldedRings[index] = ring
		end
		ring:SetClass(classFile, RAID_CLASS_COLORS[classFile])
		ring:ClearAllPoints()
		ring:SetPoint("LEFT", row, "TOPLEFT", rowLeft + (index - 1) * foldedIconStep, centerY)
		ring:Show()
		ring.icon:Show()
	end
	for index = #data.classFiles + 1, #row.foldedRings do
		row.foldedRings[index]:Hide()
		row.foldedRings[index].icon:Hide()
	end
	row.foldedCount:ClearAllPoints()
	row.foldedCount:SetPoint("LEFT", row, "TOPLEFT", rowLeft + (#data.classFiles - 1) * foldedIconStep + foldedIconSize + 12, centerY)
	row.foldedCount:SetText(tostring(data.count))
	row.foldedChevron:SetRotation(data.isOpen and math.pi or 0)
end

-- A character ({ kind = "character" }), the folded characters ({ kind = "folded" }) or the gold total
-- ({ kind = "total" }). data.layout has the column places; every cell is centered on the row.
local function fillCharacterRow(row, data)
	if not row.name then createCharacterRowParts(row) end
	row.data = data
	local layout = data.layout
	local isCharacter, isFoldedRow = data.kind == "character", data.kind == "folded"
	local centerY = -data.height / 2
	row:EnableMouse(isCharacter or isFoldedRow)
	-- A recycled row keeps its controls only for a character under the mouse.
	showRowControls(row, row:IsMouseOver())
	Style.SetGlyph(row.foldButton.glyph, data.isFolded and "expand" or "shrink", "textDim")
	if not isFoldedRow then
		for _, ring in ipairs(row.foldedRings) do
			ring:Hide()
			ring.icon:Hide()
		end
	end
	row.foldedCount:SetShown(isFoldedRow)
	row.foldedChevron:SetShown(isFoldedRow)
	for _, region in ipairs({ row.portrait, row.name }) do region:SetShown(isCharacter) end
	row.goldHover:Show()
	row.line:SetShown(not data.isLast and data.kind ~= "total")
	row.youFill:SetShown(isCharacter and data.isYou)
	row.mailGold:SetShown(isCharacter and data.mailGoldText ~= nil)
	row.totalLabel:SetShown(data.kind == "total")
	row.totalLine:SetShown(data.kind == "total")
	row:SetAlpha(data.isDragged and 0.4 or 1)
	-- The Total's money is larger, on the same center as its label.
	local isTotal = data.kind == "total"
	local moneySize = isTotal and Style.size.title or Style.size.body
	row.gold:SetFontObject(Style.FontObject(moneySize, isTotal))
	row.gold:ClearAllPoints()
	row.gold:SetPoint("RIGHT", row, "TOPLEFT", layout.goldRight, centerY + (data.mailGoldText and 10 or 0))
	row.gold:SetText(data.goldText)
	Style.SetTextColor(row.gold, data.goldColor)
	row.goldHover.title, row.goldHover.lines, row.goldHover.tooltip = data.name, data.goldLines, data.goldTooltip
	for _, key in ipairs({ "made", "perDay" }) do
		local text, hover = row[key], row[key .. "Hover"]
		text:SetShown(layout.perDayRight ~= nil)
		text:SetFontObject(Style.FontObject(moneySize, true))
		text:ClearAllPoints()
		text:SetPoint("RIGHT", row, "TOPLEFT", layout[key .. "Right"] or 0, centerY)
		text:SetText(data[key .. "Text"] or "")
		hover.tooltip = data[key .. "Tooltip"]
		hover:SetShown(hover.tooltip ~= nil)
	end
	if not isCharacter then
		row.totalLabel:ClearAllPoints()
		row.totalLabel:SetPoint("LEFT", row, "TOPLEFT", rowLeft, centerY)
		for _, chip in ipairs(row.chips) do chip:Hide() end
		for _, tile in ipairs(row.tiles) do tile:Hide() end
		if isFoldedRow then fillFoldedRow(row, data) end
		return
	end
	local portraitTop = -math.floor((data.height - portraitSize - levelTagHeight / 2) / 2)
	row.portrait:ClearAllPoints()
	row.portrait:SetPoint("TOPLEFT", rowLeft, portraitTop)
	fillPortrait(row.portrait, data)
	row.name:ClearAllPoints()
	row.name:SetWidth(layout.nameWidth)
	row.name:SetPoint("LEFT", row, "TOPLEFT", nameX, portraitTop - portraitSize / 2)
	row.name:SetText(data.name)
	row.name:SetTextColor(data.classColor.r, data.classColor.g, data.classColor.b)
	if data.mailGoldText then
		row.mailGold:ClearAllPoints()
		row.mailGold:SetPoint("RIGHT", row, "TOPLEFT", layout.goldRight, centerY - 10)
		row.mailGold:SetText(data.mailGoldText)
	end
	local chipsTop = -math.floor((data.height - chipHeight) / 2)
	for index, chip in ipairs(row.chips) do
		local shown = data.chips[index]
		if shown then
			fillProfessionChip(chip, shown.profession, layout.professionX + shown.column * (chipWidth + chipGap), chipsTop)
		else
			chip:Hide()
		end
	end
	local perLine = layout.tilesPerLine
	local tileLines = math.ceil(#data.tilePlaces / perLine)
	local tilesTop = -math.floor((data.height - (tileLines * tileHeight + (tileLines - 1) * tileGap)) / 2)
	for index, place in ipairs(data.tilePlaces) do
		local tile = row.tiles[index] or createCooldownTile(row)
		row.tiles[index] = tile
		local column, line = (index - 1) % perLine, math.floor((index - 1) / perLine)
		fillCooldownTile(tile, place, layout.cooldownX + column * (layout.tileWidth + tileGap), tilesTop - line * (tileHeight + tileGap), layout.tileWidth)
	end
	for index = #data.tilePlaces + 1, #row.tiles do row.tiles[index]:Hide() end
end

----------------------------------------------------------------------------------------------------
-- Find an item: a popup with every item of every character, by category, and a search box
----------------------------------------------------------------------------------------------------
local function categoryOf(itemID)
	local classID = select(6, C_Item.GetItemInfoInstant(itemID))
	for index = 2, #itemCategories - 1 do
		if classID and itemCategories[index].classIDs[classID] then return index end
	end
	return #itemCategories
end

-- An item row: icon, name in its quality color, each character's class icon with its count, and the total.
local function fillItemRow(row, data)
	if not row.itemName then
		row.icon = Style.Icon(row, 32)
		row.icon:SetPoint("LEFT", 8, 0)
		row.itemName = Style.Text(row, Style.size.body)
		row.itemName:SetPoint("TOPLEFT", 50, -6)
		row.itemName:SetPoint("RIGHT", -60, 0)
		row.total = Style.Text(row, Style.size.body, "text", true)
		row.total:SetJustifyH("RIGHT")
		row.total:SetPoint("RIGHT", -10, 0)
		row.owners = {}
		Planner.SearchItemOnRightClick(row, function(self) return self.data.item.itemID end)
		row:HookScript("OnEnter", function(self)
			local item = self.data.item
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(item.itemID)
			GameTooltip:AddLine(" ")
			for _, itemRow in ipairs(item.rows) do
				local parts, isOld = {}, false
				for _, placeName in ipairs({ "bags", "bank", "mail" }) do
					local count, place = itemRow[placeName], itemRow.places[placeName]
					if count and count > 0 then
						parts[#parts + 1] = count .. " " .. placeName
						isOld = isOld or (place.seenAt and Planner.IsOldData(place.seenAt))
					end
				end
				local rgb = Style.color[isOld and "amber" or "text"]
				GameTooltip:AddDoubleLine(characterName(itemRow.character), table.concat(parts, ", "), 1, 1, 1, rgb[1], rgb[2], rgb[3])
			end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row:SetScript("OnClick", function(self)
			if IsModifiedClick() then HandleModifiedItemClick(select(2, C_Item.GetItemInfo(self.data.item.itemID))) end
		end)
	end
	row.data = data
	local item = data.item
	local name, _, quality = C_Item.GetItemInfo(item.itemID)
	row.icon:SetIcon(C_Item.GetItemIconByID(item.itemID), quality)
	row.itemName:SetText(name or item.name)
	local qualityColor = quality and ITEM_QUALITY_COLORS[quality]
	if qualityColor then row.itemName:SetTextColor(qualityColor.r, qualityColor.g, qualityColor.b) else Style.SetTextColor(row.itemName, "text") end
	row.total:SetText(item.total)
	local x = 50
	for index, itemRow in ipairs(item.rows) do
		local owner = row.owners[index]
		if not owner then
			owner = { classRing = createClassIcon(row, 18), count = Style.Text(row, Style.size.caption) }
			row.owners[index] = owner
		end
		local record = itemRow.character.record
		local classFile = itemRow.character.isYou and select(2, UnitClass("player")) or record.class
		owner.classRing:SetClass(classFile, RAID_CLASS_COLORS[classFile])
		owner.classRing:ClearAllPoints()
		owner.classRing:SetPoint("TOPLEFT", x, -28)
		owner.count:ClearAllPoints()
		owner.count:SetPoint("LEFT", owner.classRing, "RIGHT", 4, 0)
		owner.count:SetText(itemRow.total)
		for _, region in ipairs({ owner.classRing, owner.classRing.icon, owner.count }) do region:Show() end
		x = x + 18 + 4 + Style.StringWidth(owner.count, tostring(itemRow.total)) + 12
	end
	for index = #item.rows + 1, #row.owners do
		local owner = row.owners[index]
		for _, region in ipairs({ owner.classRing, owner.classRing.icon, owner.count }) do region:Hide() end
	end
end

local function createFindPopup(card, button)
	local popup = CreateFrame("Frame", nil, card)
	popup:SetFrameLevel(card:GetFrameLevel() + 50)
	popup:EnableMouse(true)
	popup:SetSize(popupWidth, popupHeight)
	popup:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -6)
	Style.Popover(popup)
	popup:Hide()
	popup.searchBox = Style.EditBox(popup, "Item name")
	popup.searchBox:SetPoint("TOPLEFT", 12, -12)
	popup.searchBox:SetPoint("TOPRIGHT", -12, -12)
	local divider = Style.Fill(popup, "BORDER", "white", 0.07)
	divider:SetWidth(Style.PixelSize())
	divider:SetPoint("TOPLEFT", categoryListWidth, -56)
	divider:SetPoint("BOTTOMLEFT", categoryListWidth, 8)
	popup.categoryIndex = 1
	popup.categoryRows = {}
	for index, category in ipairs(itemCategories) do
		local row = CreateFrame("Button", nil, popup)
		row:SetHeight(32)
		row:SetPoint("TOPLEFT", 8, -56 - (index - 1) * 32)
		row:SetPoint("TOPRIGHT", popup, "TOPLEFT", categoryListWidth - 8, -56 - (index - 1) * 32)
		row.selection = Style.Selection(row, "gold", 0.15)
		Style.AddHighlight(row, 0.05)
		row.label = Style.Text(row, Style.size.body)
		row.label:SetPoint("LEFT", 10, 0)
		row.label:SetText(category.name)
		row.categoryIndex = index
		row:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			popup.categoryIndex = self.categoryIndex
			popup.Redraw()
		end)
		popup.categoryRows[index] = row
	end
	local listArea = CreateFrame("Frame", nil, popup)
	listArea:SetPoint("TOPLEFT", categoryListWidth + 8, -56)
	listArea:SetPoint("BOTTOMRIGHT", -8, 8)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(itemRowHeight)
	view:SetElementInitializer("Button", fillItemRow)
	popup.list = Style.ScrollList(listArea, view)
	popup.emptyText = Style.Text(listArea, Style.size.body, "textDim")
	popup.emptyText:SetPoint("TOPLEFT", 10, -14)

	function popup.Redraw()
		local items = Planner.FindItems(popup.searchBox:GetText(), Planner.AccountCharacters(), math.huge)
		local elements, keys = {}, {}
		for _, item in ipairs(items) do
			if popup.categoryIndex == 1 or categoryOf(item.itemID) == popup.categoryIndex then
				elements[#elements + 1] = { kind = "item", key = item.itemID, item = item }
				keys[#keys + 1] = item.itemID
			end
		end
		for index, row in ipairs(popup.categoryRows) do
			local isOn = index == popup.categoryIndex
			row.selection:SetShown(isOn)
			Style.SetTextColor(row.label, isOn and "goldHover" or "text")
		end
		popup.emptyText:SetShown(#elements == 0)
		popup.emptyText:SetText("Nothing found")
		Style.ShowListData(popup.list, table.concat(keys, ","), elements, function() return CreateDataProvider(elements) end, fillItemRow)
	end

	-- Typing searches 0.15 s after the last key.
	local searchDue, searchScheduledFor
	local function searchWhenDue()
		if searchDue > searchScheduledFor then
			C_Timer.After(searchDue - searchScheduledFor, searchWhenDue)
			searchScheduledFor = searchDue
			return
		end
		searchDue = nil
		if popup:IsShown() then popup.Redraw() end
	end
	popup.searchBox:HookScript("OnTextChanged", function(_, isUserInput)
		if not isUserInput then
			if popup:IsShown() then popup.Redraw() end
			return
		end
		local due = GetTime() + 0.15
		if searchDue then
			searchDue = math.max(searchDue, due)
			return
		end
		searchDue, searchScheduledFor = due, due
		C_Timer.After(0.15, searchWhenDue)
	end)
	popup.searchBox:HookScript("OnEscapePressed", function() popup:Hide() end)
	popup:SetScript("OnShow", function(self)
		self:RegisterEvent("GLOBAL_MOUSE_DOWN")
		button:SetActive(true)
		self.Redraw()
		self.searchBox:SetFocus()
	end)
	popup:SetScript("OnHide", function(self)
		self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
		button:SetActive(false)
		self.searchBox:ClearFocus()
	end)
	Style.MakeMovable(popup)
	popup:SetScript("OnEvent", function(self)
		if not self:IsMouseOver() and not button:IsMouseOver() then self:Hide() end
	end)
	card:HookScript("OnHide", function() popup:Hide() end)
	return popup
end

----------------------------------------------------------------------------------------------------
-- The tab
----------------------------------------------------------------------------------------------------
-- Cooldowns: whole tiles, as many a line as the room holds (at least one, at most every tile of the widest row).
local function cooldownColumn(room, slotCount, tileWidth)
	local tilesPerLine = math.max(1, math.min(slotCount, math.floor((room + tileGap) / (tileWidth + tileGap))))
	return tilesPerLine * (tileWidth + tileGap) - tileGap, tilesPerLine
end

-- A character row is 60 high, or taller when its tiles need more lines.
local function characterRowHeightFor(tileCount, tilesPerLine)
	local tileLines = math.ceil(tileCount / tilesPerLine)
	return math.max(characterRowHeight, tileLines * tileHeight + (tileLines - 1) * tileGap + 16)
end

function Planner.BuildCharactersTab(panel)
	local tableCard = CreateFrame("Frame", nil, panel)
	tableCard:SetAllPoints(panel)
	Style.RoundedFill(tableCard, Style.radius.card):SetColor("panel2", 1)
	Style.RoundedBorder(tableCard, Style.radius.card, "white", 0.10)
	-- A wider or narrower window gives the columns another place.
	panel:SetScript("OnSizeChanged", function(self, width)
		if self:IsShown() and self.filledWidth and self.filledWidth ~= width then Planner.RequestRefresh() end
	end)
	local measureName, measureBody, measureCaption = Style.Text(panel, Style.size.body, "text", true), Style.Text(panel, Style.size.body), Style.Text(panel, Style.size.caption)
	local measureTotal, measureTotalLabel, measureLevel = Style.Text(panel, Style.size.title, "text", true), Style.Text(panel, Style.size.title, "text", true),
		Style.Text(panel, Style.size.caption, "text", true)
	for _, measure in ipairs({ measureName, measureBody, measureCaption, measureTotal, measureTotalLabel, measureLevel }) do measure:Hide() end
	local widthOf = Style.StringWidth
	local settings = FikaPlannerDB.settings

	-- At the right of the column heads: "Sort by level" after a drag, and "Find an item" with the class icons of the
	-- characters it searches.
	local findPopup
	local findButton = Style.Button(tableCard, "Find an item", "quiet", function()
		if findPopup:IsShown() then findPopup:Hide() else findPopup:Show() end
	end, "search")
	findButton:SetLabel("Find an item")
	findPopup = createFindPopup(tableCard, findButton)
	local guidePopover = Planner.CreateCooldownGuide(tableCard)
	function Planner.OpenCooldownGuide(character, tracked, profession, isReady, tile)
		guidePopover.Open(character, tracked, profession, isReady, tile)
	end
	local sortButton = Style.Button(tableCard, "Sort by level", "quiet", function()
		settings.characterOrder = nil
		Planner.RefreshWindow()
	end)
	sortButton:SetPoint("RIGHT", findButton, "LEFT", -8, 0)

	-- The table scrolls sideways when the window is narrower than its columns: heads and rows sit in body, the
	-- scroll child, with a thin bar under it.
	local sideScroll = CreateFrame("ScrollFrame", nil, tableCard)
	sideScroll:SetPoint("BOTTOMRIGHT", -16, 16)
	local body = CreateFrame("Frame", nil, sideScroll)
	body:SetSize(1, 1)
	sideScroll:SetScrollChild(body)
	sideScroll:SetScript("OnSizeChanged", function(_, _, height) body:SetHeight(height) end)
	local sideTrack = CreateFrame("Button", nil, tableCard)
	sideTrack:SetHeight(8)
	sideTrack:SetPoint("BOTTOMLEFT", 16, 8)
	sideTrack:SetPoint("BOTTOMRIGHT", -16, 8)
	Style.Fill(sideTrack, "BACKGROUND", "white", 0.05):SetAllPoints(sideTrack)
	local sideThumb = Style.Fill(sideTrack, "ARTWORK", "white", 0.22)
	sideThumb:SetPoint("TOP")
	sideThumb:SetPoint("BOTTOM")
	sideTrack:Hide()

	local heads = CreateFrame("Frame", nil, body)
	heads:SetPoint("TOPLEFT")
	heads:SetPoint("TOPRIGHT")
	heads:SetHeight(headHeight)
	local headTexts = {}
	for _, key in ipairs({ "Character", "Gold", "Earned", "Profit / day", "Professions", "Cooldowns" }) do
		local head = Style.Text(heads, Style.size.caption, "textDim", true)
		head:SetText(key)
		headTexts[key] = head
	end
	for _, key in ipairs({ "Gold", "Earned", "Profit / day" }) do headTexts[key]:SetJustifyH("RIGHT") end
	local headTooltips = {
		Earned = "What cooldown crafts and the weekly's satchels brought in since the log started: sale value on the day, minus reagents.",
		["Profit / day"] = "What the cooldowns make a day with the best known craft, at today's prices.",
	}
	for key, text in pairs(headTooltips) do
		local hover = createHover(heads)
		hover:SetAllPoints(headTexts[key])
		hover.title, hover.lines = key, { { text } }
	end
	local tableView = CreateScrollBoxListLinearView()
	tableView:SetElementExtentCalculator(function(_, data) return data.height end)
	tableView:SetElementInitializer("Button", fillCharacterRow)
	local tableArea = CreateFrame("Frame", nil, body)
	tableArea:SetPoint("TOPLEFT", 0, -headHeight)
	tableArea:SetPoint("BOTTOMRIGHT")
	-- The columns already leave the bar's room: a folded row opening past the card's height moves nothing.
	local tableList = Style.ScrollList(tableArea, tableView, true)
	-- Where a dragged row goes: a gold line between rows.
	local dropLine = Style.Fill(body, "OVERLAY", "gold")
	dropLine:SetHeight(2)
	dropLine:Hide()

	local sideRange, viewWidth = 0, 1
	local function layoutSideThumb()
		sideTrack:SetShown(sideRange > 0)
		if sideRange <= 0 then
			sideScroll:SetHorizontalScroll(0)
			return
		end
		local trackWidth = sideTrack:GetWidth()
		local thumbWidth = math.max(24, trackWidth * viewWidth / (viewWidth + sideRange))
		sideThumb:SetWidth(thumbWidth)
		sideThumb:ClearAllPoints()
		sideThumb:SetPoint("TOPLEFT", sideScroll:GetHorizontalScroll() / sideRange * (trackWidth - thumbWidth), 0)
		sideThumb:SetPoint("BOTTOMLEFT", sideScroll:GetHorizontalScroll() / sideRange * (trackWidth - thumbWidth), 0)
	end

	-- The rows in their order: the saved order (a drag), the rest by level, highest first.
	local shownRows, shownOrderKeys, shownFoldedKeys = {}, {}, {}
	local function orderedCharacters(characters)
		local savedIndex = {}
		for index, guid in ipairs(settings.characterOrder or {}) do savedIndex[guid] = index end
		local levelOf = {}
		for _, character in ipairs(characters) do levelOf[character] = character.isYou and UnitLevel("player") or character.record.level or 0 end
		local ordered = {}
		for index, character in ipairs(characters) do ordered[index] = character end
		local nameOf = {}
		for _, character in ipairs(characters) do nameOf[character] = characterName(character) end
		local function byLevel(left, right)
			if levelOf[left] ~= levelOf[right] then return levelOf[left] > levelOf[right] end
			return nameOf[left] < nameOf[right]
		end
		table.sort(ordered, function(left, right)
			local leftIndex, rightIndex = savedIndex[left.guid], savedIndex[right.guid]
			if leftIndex and rightIndex then return leftIndex < rightIndex end
			if leftIndex or rightIndex then return leftIndex ~= nil end
			return byLevel(left, right)
		end)
		local byLevelOrder = {}
		for index, character in ipairs(ordered) do byLevelOrder[index] = character end
		table.sort(byLevelOrder, byLevel)
		local isCustom = false
		for index, character in ipairs(ordered) do isCustom = isCustom or byLevelOrder[index] ~= character end
		return ordered, isCustom
	end

	-- Dragging a row: the gold line follows the cursor between rows; the drop saves the order.
	local dragDriver = CreateFrame("Frame", nil, body)
	local draggedKey, dropIndex
	-- The row index the dragged row would take, and how far down the list its line is.
	local function dropPlaceAtCursor()
		local _, cursorY = GetCursorPosition()
		local scrollOffset = tableList:GetDerivedScrollOffset() or 0
		local y = (tableList:GetTop() or 0) - cursorY / tableList:GetEffectiveScale() + scrollOffset
		local top = 0
		for index, data in ipairs(shownRows) do
			if data.kind ~= "character" or y < top + data.height / 2 then return index, top - scrollOffset end
			top = top + data.height
		end
		return #shownRows, top - scrollOffset
	end
	local function followCursor()
		-- A fight ends the drag without a drop.
		if InCombatLockdown() then
			dragDriver:SetScript("OnUpdate", nil)
			dropLine:Hide()
			draggedKey, dropIndex = nil, nil
			return
		end
		local index, lineTop = dropPlaceAtCursor()
		dropIndex = index
		dropLine:ClearAllPoints()
		dropLine:SetPoint("TOPLEFT", tableArea, "TOPLEFT", 0, -lineTop + 1)
		dropLine:SetPoint("RIGHT", tableArea, "RIGHT", -14, 0)
		dropLine:Show()
	end
	local function startDrag(row)
		if InCombatLockdown() then return end
		draggedKey = row.data.key
		row:SetAlpha(0.4)
		GameTooltip:Hide()
		followCursor()
		dragDriver:SetScript("OnUpdate", followCursor)
	end
	local function stopDrag()
		dragDriver:SetScript("OnUpdate", nil)
		dropLine:Hide()
		if not draggedKey then return end
		dropIndex = dropPlaceAtCursor()
		local unfoldedOrder = {}
		for index, data in ipairs(shownRows) do
			if index == dropIndex then unfoldedOrder[#unfoldedOrder + 1] = draggedKey end
			if data.kind == "character" and not data.isFolded and data.key ~= draggedKey then unfoldedOrder[#unfoldedOrder + 1] = data.key end
		end
		-- Folded characters keep their places; the others fill the rest in their new order.
		local isFolded, order, nextUnfolded = {}, {}, 1
		for _, key in ipairs(shownFoldedKeys) do isFolded[key] = true end
		for _, key in ipairs(shownOrderKeys) do
			if isFolded[key] then
				order[#order + 1] = key
			else
				order[#order + 1] = unfoldedOrder[nextUnfolded]
				nextUnfolded = nextUnfolded + 1
			end
		end
		settings.characterOrder = order
		draggedKey, dropIndex = nil, nil
		Planner.RefreshWindow()
	end

	-- The best known craft of each cooldown, with a tooltip row each.
	local function perDayOf(tilePlaces, clockNow)
		local copper, rows = 0, {}
		for _, place in ipairs(tilePlaces) do
			local perDay = Planner.CooldownPerDay(place, clockNow)
			if perDay then
				copper = copper + perDay.copper
				rows[#rows + 1] = { icon = perDay.icon, name = place.name .. ": " .. perDay.name, count = Style.GoldText(perDay.copper, "profit") }
			end
		end
		return #rows > 0 and copper or nil, rows
	end

	-- What a character's cooldowns and satchels made (MadeLog.lua): the sum and a row per item, best first.
	local function madeOf(record)
		local made = record.made
		if not made then return nil end
		local copper, rows = made.gold, {}
		for itemID, entry in pairs(made.items) do
			copper = copper + entry.profit
			local itemName = C_Item.GetItemInfo(itemID)
			if not itemName then Planner.RequestItemData(itemID) end
			rows[#rows + 1] = { icon = C_Item.GetItemIconByID(itemID), name = (itemName or ("Item " .. itemID)) .. Style.Colorize("textDim", " x" .. entry.count),
				profit = entry.profit }
		end
		if made.gold > 0 then rows[#rows + 1] = { icon = "Interface\\MoneyFrame\\UI-GoldIcon", name = "Gold", profit = made.gold } end
		table.sort(rows, function(left, right) return left.profit > right.profit end)
		for _, row in ipairs(rows) do row.count, row.profit = Style.GoldText(row.profit, "profit"), nil end
		return copper, rows, "since " .. tonumber(date("%d", made.since)) .. date(" %b", made.since)
	end

	local function refresh(characters, clockNow, width)
		local ordered, isCustomOrder = orderedCharacters(characters)
		sortButton:SetShown(isCustomOrder)
		local rows, hasCooldowns, slotCount = {}, false, 0
		local perDayTotal, madeTotal, perDayRows, madeRows, goldRows = 0, 0, {}, {}, {}
		local nameWidth, goldWidth, timeWidth = 0, widthOf(measureCaption, "Gold"), 0
		-- Professions on one line: the secondaries start in the same column on every row.
		local primaryColumns, secondaryColumns = 0, 0
		local folded = settings.foldedCharacters or {}
		local function toggleFold(data)
			settings.foldedCharacters = settings.foldedCharacters or {}
			settings.foldedCharacters[data.key] = not data.isFolded or nil
			if not next(settings.foldedCharacters) then settings.foldedCharacters, settings.isFoldedOpen = nil, nil end
			Planner.RefreshWindow()
		end
		for _, character in ipairs(ordered) do
			local record = character.record
			local classFile = character.isYou and select(2, UnitClass("player")) or record.class
			local level = character.isYou and UnitLevel("player") or record.level
			local gold = character.isYou and GetMoney() or record.money
			local data = { kind = "character", key = character.guid, name = characterName(character), isYou = character.isYou, classFile = classFile,
				classColor = RAID_CLASS_COLORS[classFile], levelText = tostring(level), isFolded = folded[character.guid] == true, onFold = toggleFold }
			if not data.isFolded then data.onDragStart, data.onDragStop = startDrag, stopDrag end
			data.gold = gold or 0
			data.levelTagWidth = math.max(30, 2 * math.ceil((widthOf(measureLevel, data.levelText) + 12) / 2))
			data.goldText = gold and Style.GoldText(gold) or "–"
			data.goldColor = gold and "text" or "faint"
			if not gold then
				data.goldLines = { { "Not seen yet. Log in once on this character." } }
			elseif not character.isYou and record.moneySavedAt then
				data.goldLines = { { "Seen " .. Planner.SavedAgoText(record.moneySavedAt), Planner.IsOldData(record.moneySavedAt) and "amber" or nil } }
			end
			goldRows[#goldRows + 1] = { name = data.name, count = Style.GoldText((gold or 0) + (record.mailMoney or 0)) }
			if (record.mailMoney or 0) > 0 then
				data.mailGoldText = "+" .. Style.GoldText(record.mailMoney) .. " mail"
				goldWidth = math.max(goldWidth, widthOf(measureBody, data.mailGoldText))
			end
			local known = character.isYou and Planner.ReadProfessions() or record.professions or {}
			local primaries = {}
			for _, profession in ipairs(known) do
				if profession.isPrimary and #primaries < 2 then
					local isGathering = gatheringSkillLines[profession.skillLine] or false
					local shown = { name = profession.name, icon = profession.icon, rank = profession.rank }
					local nextRank = profession.rank == profession.max and profession.max < maxSkill and (isGathering and gatheringRanks or craftingRanks)[profession.max]
					if nextRank then
						shown.rankText = nextRank[2] and level < nextRank[2] and (nextRank[1] .. " at level " .. nextRank[2]) or ("Train " .. nextRank[1])
					end
					primaries[#primaries + 1] = shown
				end
			end
			local secondaries = {}
			for _, secondary in ipairs(secondaryProfessions) do
				for _, profession in ipairs(known) do
					if profession.skillLine == secondary.skillLine then
						local shown = { name = secondary.name, icon = profession.icon or secondary.icon, rank = profession.rank, isSecondary = true }
						if profession.rank == profession.max and profession.max < maxSkill and craftingRanks[profession.max] then
							local nextRank = craftingRanks[profession.max]
							shown.rankText = level < nextRank[2] and (nextRank[1] .. " at level " .. nextRank[2]) or ("Train " .. nextRank[1])
						end
						secondaries[#secondaries + 1] = shown
					end
				end
			end
			-- Each line highest skill first, packed from the left.
			local function bySkill(left, right)
				if left.rank ~= right.rank then return left.rank > right.rank end
				return left.name < right.name
			end
			-- The columns are set once every row is read: the secondaries' first column is after the most primaries.
			data.chips = {}
			for group, professions in ipairs({ primaries, secondaries }) do
				local sorted = {}
				for _, profession in ipairs(professions) do
					if profession.rank then sorted[#sorted + 1] = profession end
				end
				table.sort(sorted, bySkill)
				for index, profession in ipairs(sorted) do
					data.chips[#data.chips + 1] = { profession = profession, isSecondary = group == 2, column = index - 1 }
				end
				if group == 1 then primaryColumns = math.max(primaryColumns, #sorted) else secondaryColumns = math.max(secondaryColumns, #sorted) end
			end
			data.tilePlaces = Planner.CooldownPlaces(character, clockNow)
			for _, place in ipairs(data.tilePlaces) do
				hasCooldowns = true
				if place.isDone then
					place.secondsLeft, place.swipeSeconds = place.endTime - clockNow, 7 * 86400
				elseif place.cooldown and not place.isReady and not place.isHeld then
					place.secondsLeft = place.endTime - clockNow
					place.swipeSeconds = swipeSeconds(place.cooldown.tracked, place.secondsLeft)
				end
				local makes = place.cooldown and place.cooldown.tracked.makes
				if makes then
					place.reagentName = makes.reagents[1].name
					place.reagentCount, place.reagentRows = Planner.AccountItemCount(makes.reagents[1].itemID, characters)
				end
			end
			-- Ready first, then the soonest, held last.
			for index, place in ipairs(data.tilePlaces) do place.order = index end
			table.sort(data.tilePlaces, function(left, right)
				if left.isReady ~= right.isReady then return left.isReady end
				if left.isHeld ~= right.isHeld then return right.isHeld end
				if not left.isReady and left.endTime ~= right.endTime then return left.endTime < right.endTime end
				return left.order < right.order
			end)
			slotCount = math.max(slotCount, #data.tilePlaces)
			for _, place in ipairs(data.tilePlaces) do
				timeWidth = math.max(timeWidth, widthOf(measureName, place.timeText) + (place.isDue and 20 or 0))
			end
			local perDay, perDayLines = perDayOf(data.tilePlaces, clockNow)
			local made, madeLines, madeSince = madeOf(record)
			local noneText = #data.tilePlaces > 0 and Style.Colorize("faint", "–") or nil
			data.perDayText, data.madeText = perDay and Style.GoldText(perDay, "profit") or noneText, made and Style.GoldText(made, "profit") or noneText
			if perDay then
				perDayTotal = perDayTotal + perDay
				perDayRows[#perDayRows + 1] = { name = data.name, count = data.perDayText }
				data.perDayTooltip = { title = data.name, sub = "", sections = { { caption = "BEST CRAFT", head = "Per day", rows = perDayLines } } }
			end
			if made then
				madeTotal = madeTotal + made
				madeRows[#madeRows + 1] = { name = data.name, count = data.madeText }
				data.madeTooltip = { title = data.name, cooldown = madeSince, sub = "Sale value on the day, minus reagents",
					sections = { { caption = "ITEMS", head = "Profit", rows = madeLines } } }
			end
			-- A name past nameMaxWidth wraps: its widest word sets the width.
			local fullWidth = widthOf(measureName, data.name)
			if fullWidth > nameMaxWidth then
				fullWidth = 0
				for word in data.name:gmatch("%S+") do fullWidth = math.max(fullWidth, widthOf(measureName, word)) end
			end
			nameWidth = math.max(nameWidth, fullWidth)
			goldWidth = math.max(goldWidth, widthOf(measureBody, data.goldText))
			rows[#rows + 1] = data
		end
		local goldTotal = Planner.GoldTotal(characters)
		local goldTotalText = Style.GoldText(goldTotal)
		goldWidth = math.max(goldWidth, widthOf(measureTotal, goldTotalText))
		nameWidth = math.max(nameWidth, widthOf(measureTotalLabel, "Total") - (nameX - rowLeft), widthOf(measureCaption, "Character") - (nameX - rowLeft))
		-- The folded row's icons, count and chevron stay left of the Gold column.
		local foldedCount = 0
		for _, data in ipairs(rows) do if data.isFolded then foldedCount = foldedCount + 1 end end
		if foldedCount > 0 then
			local iconsWidth = (math.min(foldedCount, foldedIconMax) - 1) * foldedIconStep + foldedIconSize
			nameWidth = math.max(nameWidth, iconsWidth + 12 + widthOf(measureBody, tostring(foldedCount)) + 6 + 14 - (nameX - rowLeft))
		end
		for _, data in ipairs(rows) do
			for _, chip in ipairs(data.chips) do
				if chip.isSecondary then chip.column = chip.column + primaryColumns end
			end
		end
		local professionColumns = primaryColumns + secondaryColumns
		local professionWidth = math.max(widthOf(measureCaption, "Professions"), professionColumns * chipWidth + math.max(0, professionColumns - 1) * chipGap)
		local layout = { nameWidth = nameWidth, goldRight = nameX + nameWidth + columnGap + goldWidth, tileWidth = tileTextX + timeWidth + 8 }
		local moneyRight = layout.goldRight
		if hasCooldowns then
			local madeWidth = math.max(widthOf(measureCaption, "Earned"), widthOf(measureTotal, plain(Style.GoldText(madeTotal, "profit"))))
			local perDayWidth = math.max(widthOf(measureCaption, "Profit / day"), widthOf(measureTotal, plain(Style.GoldText(perDayTotal, "profit"))))
			for _, data in ipairs(rows) do
				madeWidth = math.max(madeWidth, widthOf(measureName, plain(data.madeText or "")))
				perDayWidth = math.max(perDayWidth, widthOf(measureName, plain(data.perDayText or "")))
			end
			layout.madeRight = layout.goldRight + columnGap + madeWidth
			layout.perDayRight = layout.madeRight + columnGap + perDayWidth
			moneyRight = layout.perDayRight
		end
		layout.professionX = moneyRight + columnGap
		viewWidth = width - 32
		layout.cooldownX = layout.professionX + professionWidth + columnGap
		local cooldownWidth
		cooldownWidth, layout.tilesPerLine = cooldownColumn(viewWidth - layout.cooldownX - rowButtonsRoom - 14, slotCount, layout.tileWidth)
		local contentWidth = (slotCount > 0 and (layout.cooldownX + cooldownWidth) or (layout.professionX + professionWidth)) + rowButtonsRoom + 14

		-- The table scrolls sideways when the card is narrower than its columns.
		sideRange = math.max(0, contentWidth - viewWidth)
		body:SetWidth(viewWidth + sideRange)
		sideScroll:ClearAllPoints()
		sideScroll:SetPoint("TOPLEFT", 16, -16)
		sideScroll:SetPoint("BOTTOMRIGHT", -16, sideRange > 0 and 24 or 16)
		body:SetHeight(sideScroll:GetHeight())
		findButton:ClearAllPoints()
		findButton:SetPoint("TOPRIGHT", -16, -16 - (headHeight - 32) / 2)
		if sideScroll:GetHorizontalScroll() > sideRange then sideScroll:SetHorizontalScroll(sideRange) end
		layoutSideThumb()

		-- The folded characters sit in one row under the others; a click on it shows their rows under it.
		local listRows, foldedRows = {}, {}
		shownFoldedKeys, shownOrderKeys = {}, {}
		for _, data in ipairs(rows) do
			data.height = characterRowHeightFor(#data.tilePlaces, layout.tilesPerLine)
			data.layout = layout
			data.isDragged = data.key == draggedKey
			shownOrderKeys[#shownOrderKeys + 1] = data.key
			if data.isFolded then
				foldedRows[#foldedRows + 1] = data
				shownFoldedKeys[#shownFoldedKeys + 1] = data.key
			else
				listRows[#listRows + 1] = data
			end
		end
		if #foldedRows > 0 then
			local foldedGold, classFiles, foldedGoldRows = 0, {}, {}
			for _, data in ipairs(foldedRows) do
				foldedGold = foldedGold + data.gold
				if #classFiles < foldedIconMax then classFiles[#classFiles + 1] = data.classFile end
				foldedGoldRows[#foldedGoldRows + 1] = { name = data.name .. Style.Colorize("textDim", "  " .. data.levelText), count = data.goldText }
			end
			local isOpen = settings.isFoldedOpen == true
			listRows[#listRows + 1] = { kind = "folded", key = "folded", height = foldedRowHeight, layout = layout, classFiles = classFiles,
				count = #foldedRows, isOpen = isOpen, goldText = Style.GoldText(foldedGold), goldColor = "text",
				goldTooltip = { title = "Folded", sub = "", sections = { { caption = "CHARACTERS", head = "Gold", rows = foldedGoldRows } } },
				onToggle = function()
					settings.isFoldedOpen = not isOpen or nil
					Planner.RefreshWindow()
				end }
			if isOpen then
				for _, data in ipairs(foldedRows) do listRows[#listRows + 1] = data end
			end
		end
		local signatureParts = {}
		for index, data in ipairs(listRows) do
			data.isLast = index == #listRows
			signatureParts[#signatureParts + 1] = data.key .. ":" .. data.height .. (data.isFolded and ":folded" or "") .. (data.isOpen and ":open" or "")
		end
		rows = listRows
		local total = { kind = "total", key = "total", goldText = goldTotalText, goldColor = "text", height = totalRowHeight, layout = layout,
			goldTooltip = { title = "Total", sub = "Gold and mail", sections = { { caption = "CHARACTERS", head = "Gold", rows = goldRows } } } }
		if #perDayRows > 0 then
			total.perDayText = Style.GoldText(perDayTotal, "profit")
			total.perDayTooltip = { title = "Total", sub = "", sections = { { caption = "CHARACTERS", head = "Per day", rows = perDayRows } } }
		end
		if #madeRows > 0 then
			total.madeText = Style.GoldText(madeTotal, "profit")
			total.madeTooltip = { title = "Total", sub = "", sections = { { caption = "CHARACTERS", head = "Earned", rows = madeRows } } }
		end
		rows[#rows + 1] = total
		shownRows = rows
		signatureParts[#signatureParts + 1] = table.concat({ layout.nameWidth, layout.goldRight, layout.professionX, layout.cooldownX, layout.perDayRight or 0, layout.tileWidth, layout.tilesPerLine }, ",")

		headTexts.Character:ClearAllPoints()
		headTexts.Character:SetPoint("LEFT", rowLeft, 0)
		headTexts.Gold:ClearAllPoints()
		headTexts.Gold:SetPoint("RIGHT", heads, "LEFT", layout.goldRight, 0)
		for key, right in pairs({ Earned = layout.madeRight, ["Profit / day"] = layout.perDayRight }) do
			headTexts[key]:ClearAllPoints()
			headTexts[key]:SetPoint("RIGHT", heads, "LEFT", right or 0, 0)
			headTexts[key]:SetShown(hasCooldowns)
		end
		if not hasCooldowns then
			headTexts.Earned:Hide()
			headTexts["Profit / day"]:Hide()
		end
		headTexts.Professions:ClearAllPoints()
		headTexts.Professions:SetPoint("LEFT", layout.professionX, 0)
		headTexts.Cooldowns:ClearAllPoints()
		headTexts.Cooldowns:SetPoint("LEFT", layout.cooldownX, 0)
		headTexts.Cooldowns:SetShown(hasCooldowns)
		Style.ShowListData(tableList, table.concat(signatureParts, "|"), rows, function() return CreateDataProvider(rows) end, fillCharacterRow)
	end

	-- The side bar: a click or a drag on it moves the table.
	local function scrollToCursor()
		if InCombatLockdown() then
			dragDriver:SetScript("OnUpdate", nil)
			return
		end
		local cursorX = GetCursorPosition() / sideTrack:GetEffectiveScale()
		local fraction = (cursorX - (sideTrack:GetLeft() or 0)) / math.max(1, sideTrack:GetWidth())
		sideScroll:SetHorizontalScroll(math.max(0, math.min(sideRange, fraction * sideRange)))
		layoutSideThumb()
	end
	sideTrack:SetScript("OnMouseDown", function()
		if InCombatLockdown() then return end
		scrollToCursor()
		dragDriver:SetScript("OnUpdate", scrollToCursor)
	end)
	sideTrack:SetScript("OnMouseUp", function() dragDriver:SetScript("OnUpdate", nil) end)

	-- The time left on the tiles counts down: one redraw a minute, only while the tab shows.
	local ticker
	panel:HookScript("OnShow", function()
		ticker = C_Timer.NewTicker(60, function() if not InCombatLockdown() then Planner.RefreshWindow() end end)
	end)
	panel:HookScript("OnHide", function()
		if ticker then ticker:Cancel() end
		ticker = nil
		-- A drag the hide cut off ends without a drop; the next draw shows the row in full again.
		dragDriver:SetScript("OnUpdate", nil)
		dropLine:Hide()
		draggedKey, dropIndex = nil, nil
	end)

	return function()
		local width = panel:GetWidth()
		panel.filledWidth = width
		refresh(Planner.AccountCharacters(), time(), width)
		if findPopup:IsShown() then findPopup.Redraw() end
		if guidePopover:IsShown() then guidePopover.Redraw() end
	end
end
