-- Fika Planner's own widgets, on top of the Fika design system (Fika.Style: tokens, text, fills, cards,
-- buttons, chips, check box, switch, slider, scroll area). The design is in addon/design/design.md.

local _, Planner = ...
-- Its own table, so the planner's widgets never change what the other addons see.
local Style = setmetatable({}, { __index = Fika.Style })
Planner.Style = Style
local media = Style.media
local white8 = "Interface\\Buttons\\WHITE8X8"
local color = Style.color
local fontObject, evenWidth, pillLabel, fitLabel = Style.FontObject, Style.EvenWidth, Style.PillLabel, Style.FitLabel

Style.rowHeight = { step = 36, current = 52, patternStep = 60, currentPatternStep = 72, header = 48, reagent = 52, ownedReagent = 36, band = 44 }
-- Table lines: under every row, and a brighter one under the column heads.
Style.tableLine = { row = 0.14, head = 0.22 }


-- Cached per measure and text, as the measure's font never changes. A new effective scale clears it, as widths can
-- round differently, and so does a full cache, since texts with prices keep changing.
local measuredTexts = setmetatable({}, { __mode = "k" })
local maxMeasuredTexts = 2000
local function measuredFor(measure)
	local scale = measure:GetEffectiveScale()
	local measured = measuredTexts[measure]
	if not measured or measured.scale ~= scale or measured.count > maxMeasuredTexts then
		measured = { scale = scale, count = 0, widths = {}, lines = {} }
		measuredTexts[measure] = measured
	end
	return measured
end
local function widthIn(measured, measure, text)
	local width = measured.widths[text]
	if not width then
		measure:SetText(text)
		-- Whole units, so the columns and chips placed from it start on whole pixels.
		width = math.ceil(measure:GetStringWidth() - 0.01)
		measured.widths[text], measured.count = width, measured.count + 1
	end
	return width
end

function Style.StringWidth(measure, text)
	return widthIn(measuredFor(measure), measure, text)
end

-- Lines a text takes at this width, broken between words like the client does. measure is a hidden font string in the
-- text's font.
function Style.LineCount(measure, text, width)
	local measured = measuredFor(measure)
	local key = width .. ":" .. text
	local lines = measured.lines[key]
	if not lines then
		local line = ""
		lines = 1
		for word in text:gmatch("%S+") do
			local candidate = line == "" and word or (line .. " " .. word)
			if widthIn(measured, measure, candidate) <= width or line == "" then line = candidate else lines, line = lines + 1, word end
		end
		measured.lines[key], measured.count = lines, measured.count + 1
	end
	return lines
end


-- A notice shows only with its text: a font string with nothing but color codes or spaces counts as empty.
function Style.HasText(fontString)
	local text = fontString:GetText()
	return text ~= nil and text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find("%S") ~= nil
end


-- Money in gold only: "2.03g" with a gold "g", under 1 silver every copper shows ("0.0035g"). look "profit" makes it green with its g, or red with a minus below 0; "plain" has
-- no colors, for text on a gold fill. Spent and earned amounts have no sign. Nested color codes do not stack here.
function Style.GoldText(copper, look)
	local amount = math.floor(math.abs(copper) + 0.5)
	local hundredths = math.floor(amount / 100 + 0.5)
	local text = (amount > 0 and amount < 100) and string.format("%.4f", amount / 10000):gsub("0+$", "")
		or string.format("%d.%02d", math.floor(hundredths / 100), hundredths % 100)
	if look == "plain" then return text .. "g" end
	-- A profit is one color, its g too: green with "+", red with "-".
	if look == "profit" and amount > 0 then
		return copper < 0 and Style.Colorize("redHi", "-" .. text .. "g") or Style.Colorize("green", "+" .. text .. "g")
	end
	return text .. Style.Colorize("gold", "g")
end



-- Drag a popup anywhere with the left mouse button. It goes back to its own spot when it hides, so it opens by its button
-- again. Notices have their own drag (NoticeStack.lua).
function Style.MakeMovable(frame)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		if not self.homePoints then
			self.homePoints = {}
			for index = 1, self:GetNumPoints() do self.homePoints[index] = { self:GetPoint(index) } end
		end
		self:StartMoving()
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if self:GetParent() == UIParent then Style.SnapWindow(self) end
	end)
	frame:HookScript("OnHide", function(self)
		local homePoints = self.homePoints
		if not homePoints then return end
		self.homePoints = nil
		self:ClearAllPoints()
		for _, anchor in ipairs(homePoints) do self:SetPoint(unpack(anchor)) end
	end)
end

-- A floating panel (menus, popovers, popups): a panel fill, a 1 px border and a shadow.
function Style.Popover(frame)
	Style.RoundedFill(frame, Style.radius.card):SetColor("panel", 1)
	Style.RoundedBorder(frame, Style.radius.card, "white", 0.10)
	Style.Shadow(frame, nil, Style.radius.card)
end

-- A notice is a small planner window: the window fill, its border and shadow, its content in cards.
Style.noticeWidth = 420
function Style.Notice(frame)
	Style.RoundedFill(frame, Style.radius.window):SetColor("window", 1)
	Style.RoundedBorder(frame, Style.radius.window, "white", 0.09)
	Style.Shadow(frame, nil, Style.radius.window)
end

-- The scale of a notice: like the windows, so the Scale slider makes notices bigger too.
function Style.NoticeScale()
	return FikaPlannerDB.settings.windowScale * Style.PixelScale()
end

-- The rounded gold wash of a selected row. Returns an object with SetShown and SetColor.
function Style.Selection(frame, colorName, alpha)
	local selection = Style.RoundedFill(frame, Style.radius.control)
	selection:SetShown(false)
	selection:SetColor(colorName or "gold", alpha or 0.10)
	return selection
end


-- The planner's own tooltips get bigger fonts. GameTooltip's lines are shared with the game and other addons, so every
-- line gets its own font back when the tooltip is cleared or hides.
local tooltipFontsToRestore, tooltipLineSizes, hasTooltipFontChanges = {}, {}, false

-- Tables a planner tooltip adds (Style.AddTooltipTable): their value cells and hairlines sit on GameTooltip itself, so
-- each clear hides them and gives the tooltip its own width back.
local tooltipTables, tableCells, tableHairlines, hasTooltipTables = {}, {}, {}, false

-- A chart a planner tooltip adds (Style.AddTooltipChart): one frame on GameTooltip, over blank lines it keeps free.
local tooltipChart, chartFrame

local function hideTooltipTables()
	tooltipTables, hasTooltipTables, tooltipChart = {}, false, nil
	if chartFrame then chartFrame:Hide() end
	for _, cell in ipairs(tableCells) do cell:Hide() end
	for _, hairline in ipairs(tableHairlines) do hairline:Hide() end
	GameTooltip:SetMinimumWidth(0)
end

local function restoreTooltipFonts()
	if hasTooltipTables then hideTooltipTables() end
	if not hasTooltipFontChanges then return end
	-- Reset first, so an error on one line cannot make every later clear fail again.
	local fontsToRestore = tooltipFontsToRestore
	tooltipFontsToRestore, tooltipLineSizes, hasTooltipFontChanges = {}, {}, false
	-- The exact font too, only for a line a tooltip addon pinned with SetFont: the others follow their font object again,
	-- so they take a later Tooltip text size.
	for line, saved in pairs(fontsToRestore) do
		line:SetFontObject(saved.font)
		if saved.file then line:SetFont(saved.file, saved.height, saved.flags) end
	end
end
GameTooltip:HookScript("OnTooltipCleared", restoreTooltipFonts)
GameTooltip:HookScript("OnHide", restoreTooltipFonts)

-- Tooltip text size (General page) sets the game's shared tooltip fonts, so every tooltip follows, other addons' too.
-- The game's heights are read at the first call, so each size scales from them and a change never adds up. Face and
-- outline are read on every call, so a face another addon set later stays.
local gameTooltipHeights
function Style.SetGameTooltipTextSize(size)
	if not gameTooltipHeights then
		gameTooltipHeights = {}
		for _, name in ipairs({ "GameTooltipText", "GameTooltipHeaderText", "GameTooltipTextSmall" }) do
			local font = _G[name]
			local height = font and select(2, font:GetFont())
			if height and height > 0 then gameTooltipHeights[font] = height end
		end
	end
	local textHeight = GameTooltipText and gameTooltipHeights[GameTooltipText]
	if not textHeight then return end
	for font, gameHeight in pairs(gameTooltipHeights) do
		local file, _, flags = font:GetFont()
		if file then font:SetFont(file, math.floor(gameHeight * size / textHeight + 0.5), flags) end
	end
	-- A shown tooltip keeps its old box until it shows again.
	if ItemRefTooltip and ItemRefTooltip:IsShown() then ItemRefTooltip:Show() end
end

-- Icons in the text (|T path:18:18|t, |A:atlas:16:16|a) grow with it, so lines still line up.
local function scaleTextIcons(text, ratio)
	return (text:gsub("|([TA])([^|]*)|([ta])", function(kind, body, close)
		local fields = {}
		for field in (body .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
		local first = kind == "T" and 2 or 3
		for index = first, first + 1 do
			local value = tonumber(fields[index])
			if value and value > 0 then fields[index] = tostring(math.floor(value * ratio + 0.5)) end
		end
		return "|" .. kind .. table.concat(fields, ":") .. "|" .. close
	end))
end

-- A section head is only capitals, digits and spaces: GAINED, PER DAY, ESSENCES AT 300.
local function isSectionHead(text)
	local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|[TA][^|]*|[ta]", "")
	return plain:match("^[%u%d%s]+$") ~= nil and select(2, plain:gsub("%u", "")) >= 3
end

-- Icon sizes in the text were picked for the game's tooltip fonts: 14 on the first line, 12 below it.
local function setTooltipLineFont(line, size, isSemibold, authoredHeight)
	local font, file, height, flags = line:GetFontObject(), line:GetFont()
	local saved = { font = font }
	local objectFile, objectHeight, objectFlags
	if font then objectFile, objectHeight, objectFlags = font:GetFont() end
	local isPinned = file and height and height > 0 and (file ~= objectFile or math.abs(height - (objectHeight or 0)) > 0.01 or flags ~= objectFlags)
	if isPinned then saved.file, saved.height, saved.flags = file, height, flags end
	tooltipFontsToRestore[line] = saved
	line:SetFontObject(fontObject(size, isSemibold))
	local text = line:GetText()
	if text and text:find("|[TA]") then line:SetText(scaleTextIcons(text, size / authoredHeight)) end
end

-- The last line added gets this size, semibold, instead of the usual one (Profit / day).
function Style.SetTooltipLineSize(size)
	tooltipLineSizes[GameTooltip:NumLines()] = size
	hasTooltipFontChanges = true
end

-- Shows a tooltip the planner wrote: title 18 semibold, section heads 14 semibold, the rest 16. A game item, spell
-- or unit tooltip keeps the game's size, also the lines the planner adds to it.
local layoutTooltipTables

function Style.ShowTooltip()
	local itemName, itemLink, itemID = GameTooltip:GetItem()
	local spellName, spellID = GameTooltip:GetSpell()
	if itemName or itemLink or itemID or spellName or spellID or GameTooltip:GetUnit() then
		GameTooltip:Show()
		if hasTooltipTables then layoutTooltipTables() end
		return
	end
	hasTooltipFontChanges = true
	for index = 1, GameTooltip:NumLines() do
		local left, right = _G["GameTooltipTextLeft" .. index], _G["GameTooltipTextRight" .. index]
		if left and not tooltipFontsToRestore[left] then
			local text = left:GetText() or ""
			local size, isSemibold = tooltipLineSizes[index], true
			if not size then
				if index == 1 then
					size = Style.size.title
				elseif text:find("^%s*$") then
					size, isSemibold = Style.size.caption, false
				elseif isSectionHead(text) then
					size = Style.size.caption
				else
					size, isSemibold = Style.size.body, false
				end
			end
			local authoredHeight = index == 1 and 14 or 12
			setTooltipLineFont(left, size, isSemibold, authoredHeight)
			if right then
				-- The title's right side is a value (a cooldown's time left), so it reads as body text.
				if index == 1 and not tooltipLineSizes[index] then size, isSemibold = Style.size.body, false end
				setTooltipLineFont(right, size, isSemibold, authoredHeight)
			end
		end
	end
	GameTooltip:Show()
	if hasTooltipTables then layoutTooltipTables() end
end
-- The shared widgets' tooltips look like the planner's.
Fika.Style.ShowTooltip = Style.ShowTooltip

-- A chart under the lines: a gold caption, the chart over blank lines, then "12 min ago" and "now" at its ends.
-- draw(frame, width, height) fills it once the tooltip is shown, at the tooltip's inner width.
local chartLineHeight = 14
function Style.AddTooltipChart(caption, height, draw, startText, endText)
	GameTooltip:AddLine(" ")
	local gold, faint = color.gold, color.faint
	GameTooltip:AddLine(caption, gold[1], gold[2], gold[3])
	tooltipChart = { captionLine = GameTooltip:NumLines(), height = height, draw = draw }
	for _ = 1, math.ceil((height + 6) / chartLineHeight) do GameTooltip:AddLine(" ") end
	GameTooltip:AddDoubleLine(startText, endText, faint[1], faint[2], faint[3], faint[1], faint[2], faint[3])
	hasTooltipTables = true
end

-- A table under the lines: a gold caption with a dim head over each value column, a hairline, then one line per row,
-- its icon and name on the tooltip's own line and the values in columns at the tooltip's right edge, numbers
-- right-aligned. columns: { head } each. rows: { icon, name, cells } with a cell per column: a value, or
-- { value, note } for a dim note after the value ("10 (3 spare)"). Style.ShowTooltip places it.
function Style.AddTooltipTable(caption, columns, rows)
	GameTooltip:AddLine(" ")
	local gold, text = color.gold, color.text
	GameTooltip:AddLine(caption, gold[1], gold[2], gold[3])
	local entry = { headLine = GameTooltip:NumLines(), columns = columns, rows = rows, lines = {} }
	for _, row in ipairs(rows) do
		GameTooltip:AddLine("|T" .. row.icon .. ":16:16|t " .. row.name, text[1], text[2], text[3])
		entry.lines[#entry.lines + 1] = GameTooltip:NumLines()
	end
	tooltipTables[#tooltipTables + 1] = entry
	hasTooltipTables = true
end

local tableColumnGap, tableNoteGap, tooltipPadding = 16, 4, 10

-- Places the chart over its blank lines, at the tooltip's inner width.
local function layoutTooltipChart()
	if not tooltipChart then return end
	chartFrame = chartFrame or CreateFrame("Frame", nil, GameTooltip)
	local width = GameTooltip:GetWidth() - 2 * tooltipPadding
	chartFrame:ClearAllPoints()
	chartFrame:SetPoint("TOPLEFT", _G["GameTooltipTextLeft" .. tooltipChart.captionLine], "BOTTOMLEFT", 0, -6)
	chartFrame:SetSize(width, tooltipChart.height)
	chartFrame:Show()
	tooltipChart.draw(chartFrame, width, tooltipChart.height)
end

-- Places every table's cells once the tooltip is shown: the name column is as wide as its longest line, and the value
-- columns end at the tooltip's right edge, which grows when the table is wider than the rest.
layoutTooltipTables = function()
	local cellCount, hairlineCount = 0, 0
	local function cellText(fontLine, text, colorName)
		cellCount = cellCount + 1
		local cell = tableCells[cellCount] or GameTooltip:CreateFontString(nil, "ARTWORK")
		tableCells[cellCount] = cell
		cell:SetFont(fontLine:GetFont())
		cell:SetJustifyV("MIDDLE")
		cell:SetText(text)
		Style.SetTextColor(cell, colorName)
		cell:ClearAllPoints()
		cell:Show()
		return cell
	end
	-- Measure every table first: the value columns share their widths counted from the right edge (Per craft over Per
	-- craft), and the tooltip grows once to the widest table, so all of them end at the same edge.
	local shownWidths, measured, widest = {}, {}, 0
	for tableIndex, entry in ipairs(tooltipTables) do
		local head = _G["GameTooltipTextLeft" .. entry.headLine]
		local firstLine = _G["GameTooltipTextLeft" .. (entry.lines[1] or entry.headLine)]
		local nameWidth = head:GetStringWidth()
		for _, lineIndex in ipairs(entry.lines) do nameWidth = math.max(nameWidth, _G["GameTooltipTextLeft" .. lineIndex]:GetStringWidth()) end
		local placed, columnCount = {}, #entry.columns
		for columnIndex, column in ipairs(entry.columns) do
			local shown = { head = cellText(head, column.head, "textDim"), cells = {}, valueWidth = 0, noteWidth = 0 }
			for rowIndex, row in ipairs(entry.rows) do
				local cell = row.cells[columnIndex]
				local value = cellText(firstLine, tostring(type(cell) == "table" and cell[1] or cell), "text")
				local note = type(cell) == "table" and cell[2] and cellText(firstLine, cell[2], "textDim") or nil
				shown.valueWidth = math.max(shown.valueWidth, value:GetStringWidth())
				if note then shown.noteWidth = math.max(shown.noteWidth, note:GetStringWidth()) end
				shown.cells[rowIndex] = { value = value, note = note }
			end
			local width = math.max(shown.head:GetStringWidth(), shown.valueWidth + (shown.noteWidth > 0 and tableNoteGap + shown.noteWidth or 0))
			local fromRight = columnCount - columnIndex + 1
			shownWidths[fromRight] = math.max(shownWidths[fromRight] or 0, width)
			placed[columnIndex] = shown
		end
		measured[tableIndex] = { head = head, nameWidth = nameWidth, placed = placed }
	end
	for _, sizes in ipairs(measured) do
		local tableWidth = sizes.nameWidth
		for fromRight = 1, #sizes.placed do tableWidth = tableWidth + tableColumnGap + shownWidths[fromRight] end
		widest = math.max(widest, tableWidth)
	end
	local innerWidth = GameTooltip:GetWidth() - 2 * tooltipPadding
	if widest > innerWidth then
		GameTooltip:SetMinimumWidth(widest + 2 * tooltipPadding)
		GameTooltip:Show()
		innerWidth = math.max(widest, GameTooltip:GetWidth() - 2 * tooltipPadding)
	end
	-- x from the left edge of each line's text, which starts at the tooltip's padding.
	local function place(cell, line, x, isLeftAligned)
		local side = isLeftAligned and "LEFT" or "RIGHT"
		cell:SetPoint("TOP" .. side, line, "TOPLEFT", x, 0)
		cell:SetPoint("BOTTOM" .. side, line, "BOTTOMLEFT", x, 0)
	end
	for tableIndex, entry in ipairs(tooltipTables) do
		local head, placed = measured[tableIndex].head, measured[tableIndex].placed
		local right = innerWidth
		for columnIndex = #placed, 1, -1 do
			local shown = placed[columnIndex]
			local left = right - shownWidths[#placed - columnIndex + 1]
			local hasNotes = shown.noteWidth > 0
			-- With notes the numbers line up at the left of the column and their notes follow.
			place(shown.head, head, hasNotes and left or right, hasNotes)
			for rowIndex, cells in ipairs(shown.cells) do
				local line = _G["GameTooltipTextLeft" .. entry.lines[rowIndex]]
				place(cells.value, line, hasNotes and (left + shown.valueWidth) or right)
				if cells.note then place(cells.note, line, left + shown.valueWidth + tableNoteGap, true) end
			end
			right = left - tableColumnGap
		end
		hairlineCount = hairlineCount + 1
		local hairline = tableHairlines[hairlineCount] or Style.Fill(GameTooltip, "ARTWORK", "white", 0.15)
		tableHairlines[hairlineCount] = hairline
		hairline:ClearAllPoints()
		hairline:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -1)
		hairline:SetSize(innerWidth, 1)
		hairline:Show()
	end
	layoutTooltipChart()
end

function Style.SetTooltip(frame, getLines)
	frame:HookScript("OnEnter", function(self)
		local title, body = getLines(self)
		if not title then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title, 1, 1, 1)
		if body then GameTooltip:AddLine(body, color.textDim[1], color.textDim[2], color.textDim[3], true) end
		Style.ShowTooltip()
	end)
	frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end


-- The quiet button's look for a hand-made button with its own content (an icon, a command, a chevron): flat steel, a
-- light top edge, a dark outline, lighter on hover.
function Style.ButtonFace(button)
	Style.RoundedFill(button, Style.radius.control):SetColor("buttonSteelBottom", 1)
	Style.RoundedBorder(button, Style.radius.control, "ink", 0.5)
	local edge = button:CreateTexture(nil, "BORDER", nil, 1)
	edge:SetColorTexture(1, 1, 1, 0.12)
	edge:SetHeight(1)
	edge:SetPoint("TOPLEFT", Style.radius.control, 0)
	edge:SetPoint("TOPRIGHT", -Style.radius.control, 0)
	Style.AddHighlight(button, 0.10)
end

-- A button's label with its detail: "Buy 8 30s", for its tooltip title.
function Style.ButtonText(button)
	local detailText = button.detail:GetText()
	return button.label:GetText() .. (detailText ~= "" and ("  " .. detailText) or "")
end

-- A faint pill with a chat command.
function Style.CommandChip(parent, command)
	local chip = CreateFrame("Frame", nil, parent)
	chip:SetHeight(22)
	Style.Pill(chip, 22, "white", 0.04)
	local label = pillLabel(chip, Style.size.caption, "textDim")
	label:SetPoint("CENTER")
	chip:SetWidth(fitLabel(label, command) + 20)
	return chip
end

-- An item or recipe icon with a 1 px edge: the quality color for uncommon and up, else a faint line.
function Style.Icon(parent, size)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetSize(size, size)
	Style.Fill(frame, "BACKGROUND", "ink"):SetAllPoints(frame)
	frame.texture = frame:CreateTexture(nil, "ARTWORK")
	frame.texture:SetAllPoints(frame)
	frame.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	frame.border = Style.Border(frame, "white", 0.12)
	function frame:SetIcon(texture, quality)
		self.texture:SetTexture(texture or 134400) -- question mark until the item loads
		local qualityColor = quality and quality >= 2 and ITEM_QUALITY_COLORS[quality]
		for _, side in ipairs(self.border) do
			if qualityColor then side:SetColorTexture(qualityColor.r, qualityColor.g, qualityColor.b, 1)
			else side:SetColorTexture(1, 1, 1, 0.12) end
		end
	end
	function frame:SetDone(isDone)
		self.texture:SetDesaturated(isDone)
		self.texture:SetAlpha(isDone and 0.5 or 1)
	end
	return frame
end


-- A flat popup menu: Blizzard's menu shows as a bare radio list on this client, under the window's own controls.
-- generator(menu) adds the entries (AddRadio, AddButton, AddCheckbox, AddChoice, AddInfo, ...) each time it opens.
local menuRowHeight, menuCaptionHeight, menuPadding, menuChoiceHeight, menuSeparatorHeight = 34, 28, 6, 60, 11
local function menuEntryHeight(entry)
	return entry.kind == "caption" and menuCaptionHeight or entry.kind == "choice" and menuChoiceHeight
		or entry.kind == "separator" and menuSeparatorHeight or menuRowHeight
end
local function attachMenu(owner, generator, point, relativePoint, offsetY)
	local menu = CreateFrame("Frame", nil, UIParent)
	menu:SetFrameStrata("FULLSCREEN_DIALOG")
	menu:SetClampedToScreen(true)
	menu:EnableMouse(true)
	menu:Hide()
	Style.Popover(menu)
	menu.rows = {}
	owner.menu = menu

	local open
	local function createRow()
		local row = CreateFrame("Button", nil, menu)
		row.selection = Style.Selection(row)
		Style.AddHighlight(row, 0.06)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(18, 18)
		row.icon:SetPoint("LEFT", 10, 0)
		-- The row takes the click; the box only shows the state.
		row.checkbox = Style.Checkbox(row, function() end)
		row.checkbox:EnableMouse(false)
		row.label = Style.Text(row, Style.size.body)
		row.bigIcon = Style.Icon(row, 32)
		row.bigIcon:SetPoint("LEFT", 10, 0)
		row.subIcon = row:CreateTexture(nil, "ARTWORK")
		row.subIcon:SetSize(16, 16)
		row.subIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.subIcon:SetPoint("TOPLEFT", 52, -29)
		row.sub = Style.Text(row, Style.size.caption, "textDim")
		row.right = Style.Text(row, Style.size.body, "green", true)
		row.right:SetPoint("TOPRIGHT", -12, -9)
		row.rightSub = Style.Text(row, Style.size.caption, "textDim")
		row.rightSub:SetPoint("TOPRIGHT", -12, -29)
		row.separator = Style.Hairline(row, 0.08)
		row.separator:SetPoint("LEFT", 10, 0)
		row.separator:SetPoint("RIGHT", -10, 0)
		row:HookScript("OnEnter", function(self) if self.entry.onEnter then self.entry.onEnter(self) end end)
		row:SetScript("OnLeave", function(self)
			if self.entry.onEnter then GameTooltip:Hide() end
			if self.entry.onLeave then self.entry.onLeave(self) end
		end)
		-- A choice with an item: right-click searches it at the open AH, as every item in the planner does.
		row:SetScript("OnMouseUp", function(self, button)
			if button == "RightButton" and self.entry.itemID then Planner.SearchItemAtAuction(self.entry.itemID, self.entry.itemName) end
		end)
		row:SetScript("OnClick", function(self)
			-- An info row takes the mouse only for its tooltip.
			if not self.entry.onSelect then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			if self.entry.kind == "checkbox" or self.entry.keepsOpen then
				self.entry.onSelect()
				-- The pick may have taken the owner away (the last Undo).
				if owner:IsVisible() then open() else menu:Hide() end
				return
			end
			menu:Hide()
			self.entry.onSelect()
		end)
		return row
	end

	local function fillRow(row, entry)
		local isPickable = entry.onSelect ~= nil
		local isChoice = entry.kind == "choice"
		row.entry = entry
		row:EnableMouse(isPickable or entry.onEnter ~= nil)
		row.highlight:SetColor("white", isPickable and 0.06 or 0)
		row:SetHeight(menuEntryHeight(entry))
		row.bigIcon:SetShown(isChoice)
		row.subIcon:SetShown(isChoice and entry.subIcon ~= nil)
		row.sub:SetShown(isChoice)
		row.right:SetShown(isChoice or entry.kind == "info")
		row.right:ClearAllPoints()
		if isChoice then row.right:SetPoint("TOPRIGHT", -12, -9) else row.right:SetPoint("RIGHT", -12, 0) end
		row.rightSub:SetShown(isChoice)
		row.separator:SetShown(entry.kind == "separator")
		if entry.kind == "separator" then
			row.selection:SetShown(false)
			row.checkbox:Hide()
			row.icon:Hide()
			row.label:SetText("")
			return 0
		end
		if isChoice then
			row.selection:SetShown(entry.isSelected or false)
			row.checkbox:Hide()
			row.icon:Hide()
			row.bigIcon:SetIcon(entry.icon)
			row.label:SetFontObject(Style.FontObject(Style.size.body))
			-- A choice without onSelect is locked: its name dim.
			Style.SetTextColor(row.label, isPickable and "text" or "textDim")
			row.label:SetText(entry.text)
			row.label:ClearAllPoints()
			row.label:SetPoint("TOPLEFT", 52, -9)
			if entry.subIcon then row.subIcon:SetTexture(entry.subIcon) end
			row.sub:SetText(entry.sub or "")
			row.sub:ClearAllPoints()
			row.sub:SetPoint("TOPLEFT", entry.subIcon and 72 or 52, -30)
			row.right:SetText(entry.right or "")
			row.rightSub:SetText(entry.rightSub or "")
			local leftWidth = math.max(row.label:GetStringWidth(), (entry.subIcon and 20 or 0) + row.sub:GetStringWidth())
			return 52 + leftWidth + 24 + math.max(row.right:GetStringWidth(), row.rightSub:GetStringWidth()) + 12
		end
		row.selection:SetShown(entry.isSelected or false)
		local isCheckbox = entry.kind == "checkbox"
		local indent = entry.isIndented and 24 or 0
		row.checkbox:SetShown(isCheckbox)
		row.checkbox:SetPoint("LEFT", 10 + indent, 0)
		if isCheckbox then row.checkbox:SetChecked(entry.isChecked) end
		local hasIcon = entry.icon ~= nil or entry.atlas ~= nil or isCheckbox
		row.icon:SetShown(hasIcon and not isCheckbox)
		if entry.atlas then row.icon:SetAtlas(entry.atlas) elseif entry.icon then row.icon:SetTexture(entry.icon) end
		local isCaption = entry.kind == "caption"
		row.label:SetFontObject(Style.FontObject(isCaption and Style.size.caption or Style.size.body))
		Style.SetTextColor(row.label, isCaption and "gold" or (entry.kind == "text" or entry.kind == "info") and "textDim" or "text")
		row.label:SetText(isCaption and entry.text:upper() or entry.text)
		if entry.detail then row.label:SetText(entry.text .. Style.Colorize("textDim", " · " .. entry.detail)) end
		row.label:ClearAllPoints()
		row.label:SetPoint("LEFT", indent + (hasIcon and 36 or 12), isCaption and -3 or 0)
		if entry.kind == "info" then
			row.right:SetText(entry.right or "")
			return 36 + row.label:GetStringWidth() + 24 + row.right:GetStringWidth() + 12
		end
		return indent + (hasIcon and 36 or 12) + row.label:GetStringWidth() + 12
	end

	function open()
		local entries = {}
		local builder = {}
		function builder:AddRadio(text, isSelected, onSelect, look)
			look = look or {}
			entries[#entries + 1] = { kind = "radio", text = text, isSelected = isSelected, onSelect = onSelect,
				detail = look.detail, icon = look.icon, atlas = look.atlas, keepsOpen = look.keepsOpen }
		end
		function builder:AddButton(text, onSelect) entries[#entries + 1] = { kind = "button", text = text, onSelect = onSelect } end
		function builder:AddCaption(text) entries[#entries + 1] = { kind = "caption", text = text } end
		function builder:AddText(text) entries[#entries + 1] = { kind = "text", text = text } end
		function builder:AddCheckbox(text, isChecked, onToggle, look)
			entries[#entries + 1] = { kind = "checkbox", text = text, isChecked = isChecked or false, onSelect = onToggle,
				detail = look and look.detail, isIndented = look and look.isIndented }
		end
		function builder:AddChoice(text, onSelect, look)
			entries[#entries + 1] = { kind = "choice", text = text, onSelect = onSelect, icon = look.icon, sub = look.sub, subIcon = look.subIcon,
				right = look.right, rightSub = look.rightSub, onEnter = look.onEnter, onLeave = look.onLeave, isSelected = look.isSelected,
				keepsOpen = look.keepsOpen, itemID = look.itemID, itemName = look.itemName }
		end
		function builder:AddInfo(text, look)
			entries[#entries + 1] = { kind = "info", text = text, icon = look.icon, detail = look.detail, right = look.right, onEnter = look.onEnter }
		end
		function builder:AddSeparator() entries[#entries + 1] = { kind = "separator", text = "" } end
		generator(builder)
		menu.entries = entries
		-- The owner may sit in a scaled window; the menu matches its size on screen. Set before the rows measure: text
		-- measured at another scale is a few pixels off, so the first open cut the longest label.
		menu:SetScale(owner:GetEffectiveScale() / UIParent:GetEffectiveScale())
		-- Open already (after a checkbox): it keeps its width, so rows that hide do not move the box from under the mouse.
		local width, y = menu:IsShown() and menu:GetWidth() or owner:GetWidth(), menuPadding
		for index, entry in ipairs(entries) do
			local row = menu.rows[index] or createRow()
			menu.rows[index] = row
			width = math.max(width, fillRow(row, entry))
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 1, -y)
			row:SetPoint("TOPRIGHT", -1, -y)
			row:Show()
			y = y + menuEntryHeight(entry)
		end
		for index = #entries + 1, #menu.rows do menu.rows[index]:Hide() end
		menu:SetSize(width, y + menuPadding)
		menu:ClearAllPoints()
		menu:SetPoint(point, owner, relativePoint, 0, offsetY)
		menu:Show()
	end

	menu:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
	menu:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
	Style.MakeMovable(menu)
	-- A click on the owner is left to its OnClick, which closes the menu.
	menu:SetScript("OnEvent", function(self)
		if not self:IsMouseOver() and not owner:IsMouseOver() then self:Hide() end
	end)
	owner:HookScript("OnHide", function() menu:Hide() end)
	-- The hover tooltip would stay on top of the opened menu (tooltips draw above menus).
	owner:HookScript("OnMouseDown", function() GameTooltip:Hide() end)
	owner:SetScript("OnClick", function()
		if menu:IsShown() then menu:Hide() else open() end
	end)
end

-- Any button that opens a flat menu: point of the menu on relativePoint of the button (Fishing's bonus rows).
Style.AttachMenu = attachMenu

-- A flat dropdown: dim prefix, the value, a chevron. It opens a flat menu below it, right edges lined up.
-- generator(menu) fills the menu (see attachMenu); SetValue sets the shown text.
function Style.Dropdown(parent, prefix, generator)
	local dropdown = CreateFrame("Button", nil, parent)
	dropdown:SetHeight(32)
	Style.RoundedFill(dropdown, Style.radius.control):SetColor("panel3", 1)
	Style.RoundedBorder(dropdown, Style.radius.control, "white", 0.12)
	dropdown.prefix = Style.Text(dropdown, Style.size.body, "textDim")
	dropdown.prefix:SetPoint("LEFT", 10, 0)
	dropdown.prefix:SetText(prefix)
	dropdown.value = Style.Text(dropdown, Style.size.body, "text")
	dropdown.value:SetPoint("LEFT", dropdown.prefix, "RIGHT", 8, 0)
	dropdown.value:SetPoint("RIGHT", -28, 0)
	local chevron = Style.Glyph(dropdown, "chevron", 12, "textDim")
	chevron:SetPoint("RIGHT", -10, 0)
	Style.AddHighlight(dropdown, 0.04)
	attachMenu(dropdown, generator, "TOPRIGHT", "BOTTOMRIGHT", -4)
	function dropdown:SetValue(text) self.value:SetText(text) end
	return dropdown
end

-- A quiet button that opens a flat menu above it (for "Plan another profession").
function Style.MenuButton(parent, text, glyphName, generator)
	local menuButton = CreateFrame("Button", nil, parent)
	menuButton:SetHeight(32)
	menuButton.pill = Style.RoundedFill(menuButton, Style.radius.control)
	menuButton.pill:SetColor("white", 0.04)
	Style.RoundedBorder(menuButton, Style.radius.control, "white", 0.12)
	menuButton.label = Style.Text(menuButton, Style.size.body, "text")
	menuButton.label:SetPoint("CENTER", 10, 0)
	menuButton.label:SetText(text)
	local glyph = Style.Glyph(menuButton, glyphName, 14, "textDim")
	glyph:SetPoint("RIGHT", menuButton.label, "LEFT", -8, 0)
	Style.AddHighlight(menuButton, 0.04)
	attachMenu(menuButton, generator, "BOTTOMLEFT", "TOPLEFT", 4)
	return menuButton
end

-- A Style.Link that opens a flat menu above it, left edges lined up (the route's Blacklist, at the card's foot), or below
-- it, right edges lined up (a card header's link).
function Style.LinkMenu(parent, text, glyphName, generator, opensBelow)
	local link = Style.Link(parent, text, glyphName)
	if opensBelow then attachMenu(link, generator, "TOPRIGHT", "BOTTOMRIGHT", -4)
	else attachMenu(link, generator, "BOTTOMLEFT", "TOPLEFT", 4) end
	return link
end

-- A glyph button that opens a flat menu below it, right edges lined up (the title bar's gear menu).
function Style.GlyphMenuButton(parent, glyphName, generator)
	local button = Style.GlyphButton(parent, glyphName)
	attachMenu(button, generator, "TOPRIGHT", "BOTTOMRIGHT", -4)
	return button
end

-- A small quiet button with an optional glyph in front: a card's foot or corner action (Undo, Reset, Blacklist).
function Style.Link(parent, text, glyphName, onClick)
	return Style.Button(parent, text, "quiet", onClick, glyphName, 24)
end

-- A place you can pin on the map: a faint gold pill with a pin glyph and the name, brighter on hover. Every NPC name the
-- addon shows is one. SetLabel(text) sizes it.
function Style.PinButton(parent, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:SetHeight(28)
	button.fill = Style.Pill(button, 28, "gold", 0.14)
	Style.Glyph(button, "pin", 14, "goldHover"):SetPoint("LEFT", 10, 0)
	button.label = Style.Text(button, Style.size.caption + 1, "title")
	button.label:SetPoint("LEFT", 30, 0)
	button:SetScript("OnEnter", function(self) self.fill:SetColor("gold", 0.24) end)
	button:SetScript("OnLeave", function(self)
		self.fill:SetColor("gold", 0.14)
		GameTooltip:Hide()
	end)
	button:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick(self)
	end)
	function button:SetLabel(text)
		self.label:SetText(text)
		self:SetWidth(30 + math.ceil(self.label:GetStringWidth()) + 12)
	end
	return button
end


-- A warning: the game's alert icon, the item's icon, what is wrong in amber semibold and a short value right, on a
-- strong amber fill with an amber border. Fill(itemID, text, value, width) returns its height.
function Style.Warning(parent)
	local warning = CreateFrame("Frame", nil, parent)
	Style.RoundedFill(warning, Style.radius.control):SetColor("amber", 0.22)
	Style.RoundedBorder(warning, Style.radius.control, "amber", 1)
	warning.alert = warning:CreateTexture(nil, "ARTWORK")
	warning.alert:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
	warning.alert:SetSize(24, 24)
	warning.alert:SetPoint("LEFT", 10, 0)
	warning.icon = Style.Icon(warning, 28)
	warning.icon:SetPoint("LEFT", 42, 0)
	warning.icon:EnableMouse(true)
	warning.icon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.itemID)
		GameTooltip:Show()
	end)
	warning.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(warning.icon)
	warning.text = Style.Wrap(Style.Text(warning, Style.size.body, "amber", true))
	warning.text:SetPoint("LEFT", 80, 0)
	warning.value = Style.Text(warning, Style.size.body, "amber", true)
	warning.value:SetPoint("RIGHT", -12, 0)
	warning.value:SetJustifyH("RIGHT")
	local measure = Style.Text(warning, Style.size.body, "text", true)
	measure:Hide()
	function warning.Fill(itemID, text, value, width)
		warning:SetWidth(width)
		warning.icon.itemID = itemID
		warning.icon:SetIcon(C_Item.GetItemIconByID(itemID))
		warning.value:SetText(value)
		measure:SetText(value)
		local textWidth = width - 80 - math.max(60, measure:GetStringWidth() + 24)
		warning.text:SetWidth(textWidth)
		warning.text:SetText(text)
		local height = math.max(52, Style.LineCount(measure, text, textWidth) * 22 + 20)
		warning:SetHeight(height)
		warning:Show()
		return height
	end
	return warning
end

-- A glyph and a line of text: the info line under a list, or a reason line next to a disabled button.
-- Set(text, colorName, glyphName) shows it; Set(nil) hides it.
function Style.StatusLine(parent, size)
	local line = CreateFrame("Frame", nil, parent)
	line:SetHeight(22)
	line.glyph = line:CreateTexture(nil, "ARTWORK")
	line.glyph:SetSize(14, 14)
	line.glyph:SetPoint("LEFT")
	line.label = Style.Text(line, size or Style.size.body)
	line.label:SetPoint("LEFT", 22, 0)
	line.label:SetPoint("RIGHT")
	function line:Set(text, colorName, glyphName)
		self:SetShown(text ~= nil)
		if not text then return end
		self.label:SetText(text)
		Style.SetTextColor(self.label, colorName)
		Style.SetGlyph(self.glyph, glyphName, colorName)
	end
	return line
end

function Style.InfoLine(parent, text)
	local line = Style.StatusLine(parent, Style.size.caption)
	line:Set(text, "faint", "info")
	return line
end

-- A flat text field with hint text while it is empty.
function Style.EditBox(parent, hint)
	local editBox = CreateFrame("EditBox", nil, parent)
	editBox:SetHeight(32)
	editBox:SetAutoFocus(false)
	editBox:SetFontObject(fontObject(Style.size.body))
	editBox:SetTextColor(color.text[1], color.text[2], color.text[3])
	editBox:SetTextInsets(10, 10, 0, 0)
	Style.RoundedFill(editBox, Style.radius.control):SetColor("panel3", 1)
	local border = Style.RoundedBorder(editBox, Style.radius.control, "white", 0.12)
	local hintText = Style.Text(editBox, Style.size.body, "faint")
	hintText:SetPoint("LEFT", 10, 0)
	hintText:SetText(hint)
	editBox.hint = hintText
	editBox:SetScript("OnEscapePressed", editBox.ClearFocus)
	editBox:SetScript("OnEnterPressed", editBox.ClearFocus)
	editBox:SetScript("OnEditFocusGained", function() border:SetColor("gold", 0.8) end)
	editBox:SetScript("OnEditFocusLost", function() border:SetColor("white", 0.12) end)
	editBox:HookScript("OnTextChanged", function(self) hintText:SetShown(self:GetText() == "") end)
	return editBox
end

-- "– 300 +" on one faint gold pill: every count the addon steps. height 28 in a card, 22 inside a line of text.
-- onStep(delta) on a click of a button that is on; onType(value) when a typed number is set, nil keeps the number plain
-- text. stepper:Set(text, isLessOn, isMoreOn, colorName) shows it. A button's tooltip is the caller's (HookScript).
function Style.Stepper(parent, height, valueWidth, onStep, onType)
	local stepper = CreateFrame("Frame", nil, parent)
	stepper:SetHeight(height)
	stepper.fill = Style.Pill(stepper, height, "gold", 0.14)
	local fontSize = height >= 28 and Style.size.body or Style.size.caption
	local function stepButton(point, delta)
		local button = CreateFrame("Button", nil, stepper)
		button:SetSize(height, height)
		button:SetPoint(point)
		-- The hover is a round spot inside the pill, so nothing shows outside it.
		button.spot = CreateFrame("Frame", nil, button)
		button.spot:SetPoint("TOPLEFT", 2, -2)
		button.spot:SetPoint("BOTTOMRIGHT", -2, 2)
		Style.Pill(button.spot, height - 4, "gold", 0.18)
		button.spot:Hide()
		-- Drawn bars, not "–" and "+" text: the font puts the two signs at different heights.
		local barLength = height >= 28 and 10 or 8
		local across = Style.Fill(button, "ARTWORK", "goldHover")
		across:SetSize(barLength, 2)
		across:SetPoint("CENTER")
		if delta > 0 then
			local down = Style.Fill(button, "ARTWORK", "goldHover")
			down:SetSize(2, barLength)
			down:SetPoint("CENTER")
		end
		button.isOn = true
		button:Show()
		button:SetScript("OnClick", function(self)
			if self.isOn then onStep(delta) end
		end)
		button:SetScript("OnEnter", function(self) self.spot:SetShown(self.isOn) end)
		button:SetScript("OnLeave", function(self)
			self.spot:Hide()
			GameTooltip:Hide()
		end)
		return button
	end
	stepper.less = stepButton("LEFT", -1)
	stepper.more = stepButton("RIGHT", 1)
	if onType then
		local box = CreateFrame("EditBox", nil, stepper)
		box:SetAutoFocus(false)
		box:SetNumeric(true)
		box:SetMaxLetters(4)
		box:SetJustifyH("CENTER")
		box:SetTextInsets(0, 0, 0, 0)
		box:SetFontObject(fontObject(fontSize, true))
		local function apply(self)
			local typed = tonumber(self:GetText())
			-- Reset the text first: ClearFocus fires OnEditFocusLost at once, which would apply the typed count a second time.
			self:SetText(stepper.text or "")
			self:ClearFocus()
			if typed then onType(typed) end
		end
		box:SetScript("OnEnterPressed", apply)
		-- A click marks the whole number, so typing replaces it.
		box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
		box:SetScript("OnEditFocusLost", function(self)
			self:HighlightText(0, 0)
			if self:GetText() ~= stepper.text then apply(self) end
		end)
		box:SetScript("OnEscapePressed", function(self)
			self:SetText(stepper.text or "")
			self:ClearFocus()
		end)
		stepper.value, stepper.valueText = box, box
	else
		stepper.value = CreateFrame("Frame", nil, stepper)
		stepper.valueText = Style.Text(stepper.value, fontSize, "text", true)
		stepper.valueText:SetPoint("CENTER")
	end
	stepper.value:SetPoint("TOPLEFT", stepper.less, "TOPRIGHT")
	stepper.value:SetPoint("BOTTOMRIGHT", stepper.more, "BOTTOMLEFT")
	function stepper:SetValueWidth(width)
		self:SetWidth(2 * height + width)
	end
	stepper:SetValueWidth(valueWidth)
	function stepper:Set(text, isLessOn, isMoreOn, colorName)
		self.text = tostring(text)
		local shown = self.valueText
		if not (onType and self.value:HasFocus()) then shown:SetText(self.text) end
		local rgb = color[colorName or "text"]
		shown:SetTextColor(rgb[1], rgb[2], rgb[3])
		for _, button in ipairs({ { self.less, isLessOn }, { self.more, isMoreOn } }) do
			-- A step that cannot go is hidden; its room stays, so the number never moves.
			button[1].isOn = button[2]
			button[1]:SetShown(button[2])
			if not button[2] then button[1].spot:Hide() end
		end
	end
	return stepper
end

-- A Stepper for a count: typed (Enter or leaving the field sets it) or stepped by one. SetValue(value, minValue,
-- maxValue) shows it; onChange(value) gets a new value, kept in the range.
function Style.NumberStepper(parent, onChange)
	local stepper
	local function set(value)
		value = math.max(stepper.minValue, math.min(stepper.maxValue, math.floor(value)))
		if value ~= stepper.count then onChange(value) end
	end
	stepper = Style.Stepper(parent, 28, 48, function(delta) set(stepper.count + delta) end, function(value) set(value) end)
	stepper.count, stepper.minValue, stepper.maxValue = 0, 0, math.huge
	function stepper:SetValue(value, minValue, maxValue)
		self.count, self.minValue, self.maxValue = value, minValue or 0, maxValue or math.huge
		self:Set(value, value > self.minValue, value < self.maxValue)
	end
	return stepper
end

-- MinimalScrollBar draws gold arrows and a gold thumb on this client. This keeps its behavior and draws it
-- flat: no arrows, a faint 2 px track and a 4 px thumb that brightens on hover.
local function flattenScrollBar(scrollBar)
	local track, thumb = scrollBar:GetTrack(), scrollBar:GetThumb()
	scrollBar:GetBackStepper():Hide()
	scrollBar:GetForwardStepper():Hide()
	track:ClearAllPoints()
	track:SetPoint("TOP")
	track:SetPoint("BOTTOM")
	-- Blizzard swaps the thumb atlases on hover; hidden by alpha, they stay hidden.
	for _, region in ipairs({ track:GetRegions() }) do region:SetAlpha(0) end
	for _, region in ipairs({ thumb:GetRegions() }) do region:SetAlpha(0) end
	local trackLine = Style.Fill(track, "BACKGROUND", "white", 0.05)
	trackLine:SetPoint("TOP")
	trackLine:SetPoint("BOTTOM")
	trackLine:SetWidth(2)
	local thumbFill = thumb:CreateTexture(nil, "OVERLAY")
	thumbFill:SetColorTexture(1, 1, 1, 0.22)
	thumbFill:SetPoint("TOP")
	thumbFill:SetPoint("BOTTOM")
	thumbFill:SetWidth(4)
	thumb:HookScript("OnEnter", function() thumbFill:SetColorTexture(1, 1, 1, 0.38) end)
	thumb:HookScript("OnLeave", function() thumbFill:SetColorTexture(1, 1, 1, 0.22) end)
end

-- A virtualized list (WowScrollBoxList) with a thin flat scroll bar that shows only when the list overflows.
-- isBarRoomKept: the rows keep the bar's room while it hides, so a list that grows past its height moves nothing sideways.
function Style.ScrollList(parent, view, isBarRoomKept)
	local scrollBox = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
	local scrollBar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
	scrollBar:SetPoint("TOPRIGHT", 0, 0)
	scrollBar:SetPoint("BOTTOMRIGHT", 0, 0)
	flattenScrollBar(scrollBar)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
	local anchorsWithBar = { CreateAnchor("TOPLEFT", parent, "TOPLEFT"), CreateAnchor("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -14, 0) }
	local anchorsWithoutBar = isBarRoomKept and anchorsWithBar or { CreateAnchor("TOPLEFT", parent, "TOPLEFT"), CreateAnchor("BOTTOMRIGHT", parent, "BOTTOMRIGHT") }
	ScrollUtil.AddManagedScrollBarVisibilityBehavior(scrollBox, scrollBar, anchorsWithBar, anchorsWithoutBar)
	return scrollBox
end

-- SetDataProvider releases every row frame, and a frame hidden between mouse down and mouse up loses that click.
-- So when signature (row keys and heights) is unchanged, the shown rows take the new data and refill redraws them.
function Style.ShowListData(scrollBox, signature, dataTables, createProvider, refill)
	local shownTables = scrollBox.shownDataTables
	if shownTables and scrollBox.shownSignature == signature then
		for index, data in ipairs(dataTables) do
			local shownData = shownTables[index]
			for key in pairs(shownData) do shownData[key] = nil end
			for key, value in pairs(data) do shownData[key] = value end
		end
		scrollBox:ForEachFrame(function(frame, elementData) refill(frame, elementData) end)
		return false
	end
	scrollBox.shownSignature, scrollBox.shownDataTables = signature, dataTables
	scrollBox:SetDataProvider(createProvider(), ScrollBoxConstants.RetainScrollPosition)
	return true
end


-- A reagent row, shared by the Professions and Gear tabs. When the buy line and its price do not fit side by side,
-- the price takes a third line, so a price is never cut.
function Style.ReagentRow(parent, width, onClick, onEnter)
	local row = CreateFrame("Button", nil, parent)
	Style.AddHighlight(row, 0.06)
	local line = Style.Hairline(row)
	line:SetPoint("TOPLEFT")
	line:SetPoint("TOPRIGHT")
	row.icon = Style.Icon(row, 28)
	row.haveNeed = Style.Text(row, Style.size.body)
	row.haveNeed:SetJustifyH("RIGHT")
	row.name = Style.Text(row, Style.size.body)
	row.enoughGlyph = Style.Glyph(row, "check", 14, "green")
	row.buyText = Style.Text(row, Style.size.caption, "textDim")
	row.totalText = Style.Text(row, Style.size.caption, "textDim")
	row.totalText:SetJustifyH("RIGHT")
	row.buyButton = Style.Button(row, "Buy", "buy", function(self) Planner.StartPurchase(self.request) end, nil, 24)
	Style.SetTooltip(row.buyButton, function(self) return self.tooltip end)
	row:RegisterForClicks("LeftButtonUp")
	row:SetScript("OnClick", onClick)
	row:HookScript("OnEnter", onEnter)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)

	-- Fills the row for a reagent row ({ itemID, name, need, buy, bags, bank, inMail, vendor }) and returns its height.
	function row:Fill(reagent)
		self.reagent = reagent
		local itemName, _, quality = C_Item.GetItemInfo(reagent.itemID)
		if not itemName then Planner.RequestItemData(reagent.itemID) end
		self.name:SetText(itemName or reagent.name)
		local qualityColor = quality and ITEM_QUALITY_COLORS[quality]
		if qualityColor then self.name:SetTextColor(qualityColor.r, qualityColor.g, qualityColor.b)
		else Style.SetTextColor(self.name, "text") end
		local have = reagent.bags + reagent.bank + reagent.inMail
		self.haveNeed:SetText(Style.Colorize(reagent.buy > 0 and "redHi" or "text", have) .. " / " .. reagent.need)
		self.enoughGlyph:SetShown(reagent.buy == 0)
		local buyText, total, isAtAuction = Planner.ReagentBuyText(reagent)
		local iconSize = buyText and 28 or 24
		self.icon:SetSize(iconSize, iconSize)
		self.icon:SetIcon(C_Item.GetItemIconByID(reagent.itemID), quality)
		self.icon:ClearAllPoints()
		self.name:ClearAllPoints()
		self.haveNeed:ClearAllPoints()
		self.enoughGlyph:ClearAllPoints()
		self.buyText:SetShown(buyText ~= nil)
		local isBuyShown = buyText ~= nil and Planner.isAuctionHouseOpen and reagent.buy > 0 and isAtAuction
		self.buyButton:SetShown(isBuyShown)
		self.totalText:SetShown(buyText ~= nil and not isBuyShown and total ~= nil)
		if not buyText then
			self.icon:SetPoint("LEFT")
			self.name:SetPoint("LEFT", iconSize + 12, 0)
			self.haveNeed:SetPoint("RIGHT", -22, 0)
			self.enoughGlyph:SetPoint("RIGHT")
			self.name:SetPoint("RIGHT", self.haveNeed, "LEFT", -12, 0)
			self:SetHeight(Style.rowHeight.ownedReagent)
			return Style.rowHeight.ownedReagent
		end
		self.icon:SetPoint("TOPLEFT", 0, -10)
		self.name:SetPoint("TOPLEFT", 40, -8)
		self.haveNeed:SetPoint("TOPRIGHT", -22, -8)
		self.enoughGlyph:SetPoint("TOPRIGHT", 0, -11)
		self.name:SetPoint("RIGHT", self.haveNeed, "LEFT", -12, 0)
		self.buyText:SetText(buyText)
		Style.SetTextColor(self.buyText, reagent.buy > 0 and "textDim" or "green")
		self.buyText:ClearAllPoints()
		self.buyText:SetPoint("TOPLEFT", 40, -30)
		local rightWidth = 0
		if isBuyShown then
			local button = self.buyButton
			button:SetLabel("Buy", total and Style.GoldText(total, "plain"))
			button.request = { itemID = reagent.itemID, name = itemName or reagent.name, count = reagent.buy, shownTotal = total,
				bagsVersion = Planner.bagsVersion }
			local blocker = Planner.BuyBlocker()
			button:SetEnabled(blocker == nil)
			button.tooltip = blocker
			rightWidth = button:GetWidth()
		elseif total then
			self.totalText:SetText(Style.GoldText(total))
			rightWidth = self.totalText:GetStringWidth()
		end
		local isSideBySide = self.buyText:GetStringWidth() + 12 + rightWidth <= width - 40
		local rightY = isSideBySide and 30 or 52
		self.buyButton:ClearAllPoints()
		self.buyButton:SetPoint("TOPRIGHT", 0, -(rightY - 4))
		self.totalText:ClearAllPoints()
		self.totalText:SetPoint("TOPRIGHT", 0, -rightY)
		local height = Style.rowHeight.reagent + (isSideBySide and 0 or 28)
		self:SetHeight(height)
		return height
	end
	return row
end

-- The planner's lines under a game tooltip, after a blank line. rows: { left, right, colorName } each.
function Style.AddTooltipBlock(rows, hints)
	if #rows > 0 then GameTooltip:AddLine(" ") end
	for _, row in ipairs(rows) do
		local rgb = color[row[3] or "text"]
		if row[2] then
			GameTooltip:AddDoubleLine(row[1], row[2], rgb[1], rgb[2], rgb[3], rgb[1], rgb[2], rgb[3])
		else
			GameTooltip:AddLine(row[1], rgb[1], rgb[2], rgb[3], true)
		end
	end
	if hints and #hints > 0 then
		GameTooltip:AddLine(" ")
		for _, hint in ipairs(hints) do GameTooltip:AddLine(hint, color.green[1], color.green[2], color.green[3]) end
	end
	Style.ShowTooltip()
end

-- A plus to pick a row's thing, a gold check once it is picked: a Frame, or a Button when the mark itself is the click.
function Style.PickMark(parent, size, isButton)
	local mark = CreateFrame(isButton and "Button" or "Frame", nil, parent)
	mark:SetSize(size, size)
	mark.fill = Style.RoundedFill(mark, Style.radius.control)
	mark.plus = Style.Glyph(mark, "plus", 14, "text")
	mark.plus:SetPoint("CENTER")
	mark.check = Style.Glyph(mark, "check", 16, "gold")
	mark.check:SetPoint("CENTER")
	function mark:SetPicked(isPicked)
		self.fill:SetColor(isPicked and "gold" or "white", isPicked and 0.16 or 0.07)
		self.plus:SetShown(not isPicked)
		self.check:SetShown(isPicked)
	end
	return mark
end

-- An item name in its quality color, the text color without one.
function Style.SetQualityColor(fontString, quality)
	local qualityColor = quality and ITEM_QUALITY_COLORS[quality]
	if quality == 3 then Style.SetTextColor(fontString, "rareName")
	elseif qualityColor then fontString:SetTextColor(qualityColor.r, qualityColor.g, qualityColor.b)
	else Style.SetTextColor(fontString, "text") end
end

-- What a thing costs: a bar as long as its share of your gold (a square root, so small prices still differ), then the
-- price. Red over your gold. Without a price only priceText shows. Set(copper, money, priceText).
function Style.CostBar(parent, barWidth, priceWidth)
	local cost = CreateFrame("Frame", nil, parent)
	cost:SetSize(barWidth + 8 + priceWidth, 20)
	cost.bar = Style.Bar(cost, 8, "textDim")
	cost.bar:SetPoint("LEFT")
	cost.bar:SetWidth(barWidth)
	cost.price = Style.Text(cost, Style.size.body)
	cost.price:SetPoint("RIGHT")
	cost.price:SetJustifyH("RIGHT")
	function cost:Set(copper, money, priceText)
		local isOverMoney = copper ~= nil and copper > money
		self.bar:SetShown(copper ~= nil)
		if copper then
			self.bar:SetFillColor(isOverMoney and "worse" or "textDim")
			self.bar:SetProgress(isOverMoney and 1 or math.max(0.05, math.sqrt(copper / math.max(1, money))))
		end
		self.price:SetText(priceText)
		Style.SetTextColor(self.price, isOverMoney and "redHi" or "text")
	end
	return cost
end

-- "Max per item" with its slider: maxPerItem.maxCopper is nil at Any, where it starts at every visit (Reset), so it never
-- hides something the player does not expect. onChange() runs on the player's own drags.
local maxPerItemSteps = { 500, 1000, 2500, 5000, 10000, 20000, 50000, 100000, 250000, 500000, 1000000 }
function Style.MaxPerItem(parent, onChange)
	local maxPerItem = CreateFrame("Frame", nil, parent)
	local label = Style.Text(maxPerItem, Style.size.body, "textDim")
	label:SetPoint("LEFT")
	label:SetText("Max per item")
	local value = Style.Text(maxPerItem, Style.size.body)
	local labelWidth = math.ceil(label:GetStringWidth())
	local slider = Style.Slider(maxPerItem)
	slider:SetPoint("LEFT", labelWidth + 12, 0)
	slider:SetWidth(100)
	value:SetPoint("LEFT", labelWidth + 12 + 100 + 12, 0)
	value:SetText(Style.GoldText(maxPerItemSteps[#maxPerItemSteps]))
	maxPerItem:SetSize(labelWidth + 124 + math.ceil(value:GetStringWidth()), 32)
	maxPerItem.slider, maxPerItem.value = slider, value
	local anyStep = #maxPerItemSteps + 1
	slider:SetMinMaxValues(1, anyStep)
	slider:SetValueStep(1)
	slider:EnableMouseWheel(false)
	local function show(step)
		maxPerItem.maxCopper = maxPerItemSteps[step]
		value:SetText(maxPerItem.maxCopper and Style.GoldText(maxPerItem.maxCopper) or "Any")
		slider.track:SetProgress((step - 1) / (anyStep - 1))
	end
	slider:SetScript("OnValueChanged", function(_, step, isUserInput)
		step = math.floor(step + 0.5)
		if maxPerItemSteps[step] == maxPerItem.maxCopper then return end
		show(step)
		if isUserInput then onChange() end
	end)
	function maxPerItem:Reset()
		slider:SetValue(anyStep)
		show(anyStep)
	end
	maxPerItem:Reset()
	return maxPerItem
end
