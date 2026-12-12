-- Fika Planner's own widgets and colors, on top of the Fika design system (FikaStyle.lua: tokens, text, fills, cards,
-- buttons, chips, check box, switch, slider, scroll area). The design is in addon/design/design.md.

local _, Planner = ...
local Style = Planner.Style
local media = Style.media
local white8 = "Interface\\Buttons\\WHITE8X8"
local color = Style.color
local fontObject, evenWidth, pillLabel, fitLabel = Style.FontObject, Style.EvenWidth, Style.PillLabel, Style.FitLabel

-- The "Switch to cheaper path" button: a light-to-deep green gradient, top to bottom.
color.greenLight = { 0.361, 0.922, 0.627 } -- #5CEBA0
color.greenDeep = { 0.200, 0.788, 0.467 } -- #33C977
-- The "Update path" button: the same, light-to-deep gold.
color.goldLight = { 0.949, 0.831, 0.533 } -- #F2D488
color.goldDeep = { 0.831, 0.651, 0.290 } -- #D4A64A
-- Sell marks: EllesmereUI's accent for the AH.
color.sellAuction = { 0.047, 0.824, 0.624 } -- #0CD29F
-- The V mark in the bags and on V items: bright, so it stands out on any item icon.
color.sellVendorMark = { 1.000, 0.651, 0.251 } -- #FFA640
-- The game's recipe skill-up colors.
color.orange = { 1.000, 0.502, 0.251 } -- #FF8040
color.yellow = { 1.000, 1.000, 0.000 }
color.skillGreen = { 0.251, 0.753, 0.251 } -- #40C040
color.gray = { 0.502, 0.502, 0.502 }
-- The XP bar: XP and the rested part after it.
color.xp = { 0.608, 0.349, 0.816 } -- #9B59D0
color.rested = { 0.231, 0.471, 0.847 } -- #3B78D8
-- The Gear timeline: a piece's block, and the raised block of the picked level.
color.timelineBlock = { 0.165, 0.169, 0.184 } -- #2A2B2F
color.timelineRaised = { 0.306, 0.314, 0.337 } -- #4E5056
-- A gear upgrade by size, like item qualities: under 10%, 10 to 25%, 25 to 50%, over 50%; and a worse piece.
color.upgradeSmall = { 0.118, 1.000, 0.000 } -- #1EFF00
color.upgradeMedium = { 0.169, 0.557, 1.000 } -- #2B8EFF
color.upgradeLarge = { 0.714, 0.357, 1.000 } -- #B65BFF
color.upgradeHuge = { 1.000, 0.502, 0.000 } -- #FF8000
color.worse = { 0.898, 0.282, 0.302 } -- #E5484D
-- The Trends chart lines: apart for color-blind eyes too, on the dark card.
color.trendSell = { 0.118, 0.620, 0.553 } -- #1E9E8D
color.trendReagents = { 0.839, 0.467, 0.247 } -- #D6773F
-- The essence transmute lines on Profit per day, apart from the other cooldowns' lines.
color.transmuteSky = { 0.431, 0.776, 0.941 } -- #6EC6F0
color.transmutePink = { 0.910, 0.435, 0.659 } -- #E86FA8
color.transmuteLime = { 0.608, 0.796, 0.235 } -- #9BCB3C
color.transmuteRed = { 0.898, 0.282, 0.302 } -- #E5484D
color.transmuteYellow = { 0.910, 0.878, 0.353 } -- #E8E05A
color.transmuteMagenta = { 0.831, 0.361, 0.851 } -- #D45CD9
color.transmuteMint = { 0.498, 0.878, 0.710 } -- #7FE0B5
color.transmuteGray = { 0.784, 0.796, 0.824 } -- #C8CBD2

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



-- Drag a popup or notice anywhere with the left mouse button. onMoved(frame) runs after the drop and saves the spot;
-- without it the frame goes back to its own spot when it hides, so it opens by its button again.
function Style.MakeMovable(frame, onMoved)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		if not (onMoved or self.homePoints) then
			self.homePoints = {}
			for index = 1, self:GetNumPoints() do self.homePoints[index] = { self:GetPoint(index) } end
		end
		self:StartMoving()
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if self:GetParent() == UIParent then Style.SnapWindow(self) end
		if onMoved then onMoved(self) end
	end)
	if onMoved then return end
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
	return ForeverPlannerDB.settings.windowScale * Style.PixelScale()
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
	-- The exact font too: a tooltip addon may have set it with SetFont, which the font object does not hold.
	for line, saved in pairs(fontsToRestore) do
		line:SetFontObject(saved.font)
		if saved.file and saved.height and saved.height > 0 then line:SetFont(saved.file, saved.height, saved.flags) end
	end
end
GameTooltip:HookScript("OnTooltipCleared", restoreTooltipFonts)
GameTooltip:HookScript("OnHide", restoreTooltipFonts)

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
	local file, height, flags = line:GetFont()
	tooltipFontsToRestore[line] = { font = line:GetFontObject(), file = file, height = height, flags = flags }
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


-- A switch between views or values: a bordered track with a raised pill on the picked one, like a radio group. isTabBar
-- makes the window's tab bar instead: underline tabs, the picked one over a 2 px gold line. SetBadge(index, count)
-- puts a gold count on a faint gold pill after a label. 0 removes it.
function Style.Segment(parent, labels, onSelect, isTabBar)
	local labelSize = isTabBar and Style.size.body or Style.size.caption + 1
	local height, padding, inset = isTabBar and 36 or 32, isTabBar and 14 or 12, isTabBar and 0 or 3
	local segment = CreateFrame("Frame", nil, parent)
	segment:SetHeight(height)
	if isTabBar then
		segment.baseLine = Style.Hairline(segment, 0.1)
		segment.baseLine:SetPoint("BOTTOMLEFT")
		segment.baseLine:SetPoint("BOTTOMRIGHT")
	else
		Style.RoundedFill(segment, Style.radius.control):SetColor("panel3", 1)
		Style.RoundedBorder(segment, Style.radius.control, "white", 0.08)
	end
	segment.buttons = {}
	local function layout()
		local x = inset
		for _, button in ipairs(segment.buttons) do
			local badgeWidth = button.badge and button.badge:IsShown() and (button.badge:GetWidth() + 6) or 0
			local width = button.labelWidth + 2 * padding + badgeWidth
			button.label:SetPoint("CENTER", -badgeWidth / 2, 0)
			button:SetSize(width, height - 2 * inset)
			button:SetPoint("LEFT", x, 0)
			x = x + width + (isTabBar and 0 or 2)
		end
		segment:SetWidth(x - (isTabBar and 0 or 2) + inset)
	end
	for index, label in ipairs(labels) do
		local button = CreateFrame("Button", nil, segment)
		if isTabBar then
			button.mark = Style.Fill(button, "ARTWORK", "gold")
			button.mark:SetHeight(2)
			button.mark:SetPoint("BOTTOMLEFT", padding, 0)
			button.mark:SetPoint("BOTTOMRIGHT", -padding, 0)
		else
			button.mark = Style.RoundedFill(button, Style.radius.box)
			button.mark:SetColor("white", 0.10)
			button.markBorder = Style.RoundedBorder(button, Style.radius.box, "white", 0)
		end
		-- Measured bold, so the label keeps its width when it becomes the picked one.
		button.label = pillLabel(button, labelSize, "textDim", true)
		button.labelWidth = fitLabel(button.label, label)
		button.label:SetFontObject(fontObject(labelSize, false))
		button:SetScript("OnEnter", function()
			if button.offReason then
				GameTooltip:SetOwner(button, "ANCHOR_TOP")
				GameTooltip:SetText(button.offReason, 1, 1, 1, 1, true)
				Style.ShowTooltip()
			elseif segment.selected ~= index then
				Style.SetTextColor(button.label, "text")
			end
		end)
		button:SetScript("OnLeave", function()
			if button.offReason then GameTooltip:Hide() elseif segment.selected ~= index then Style.SetTextColor(button.label, "textDim") end
		end)
		button:SetScript("OnClick", function()
			if segment.selected == index or button.offReason then return end
			PlaySound(isTabBar and SOUNDKIT.IG_CHARACTER_INFO_TAB or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			onSelect(index)
		end)
		segment.buttons[index] = button
	end
	layout()
	function segment:Select(selectedIndex)
		self.selected = selectedIndex
		for index, button in ipairs(self.buttons) do
			local isSelected = index == selectedIndex
			-- Measured bold again: at login the font file may not be loaded yet, which gives a width that cuts the label.
			button.label:SetWidth(0)
			button.label:SetFontObject(fontObject(labelSize, true))
			button.labelWidth = math.max(button.labelWidth, evenWidth(button.label:GetStringWidth()))
			button.label:SetWidth(button.labelWidth)
			button.mark:SetShown(isSelected)
			if button.markBorder then button.markBorder:SetColor("white", isSelected and 0.08 or 0) end
			-- The tab bar keeps one weight, so no label moves on a click; a switch's pick is semibold.
			button.label:SetFontObject(fontObject(labelSize, isSelected and not isTabBar))
			Style.SetTextColor(button.label, isSelected and "title" or button.offReason and "faint" or "textDim")
		end
		layout()
	end
	-- An option that cannot be picked now: its label faint, a click does nothing, its hover says why (nil: on again).
	function segment:SetOff(index, reason)
		local button = self.buttons[index]
		if button.offReason == reason then return end
		button.offReason = reason
		if self.selected ~= index then Style.SetTextColor(button.label, reason and "faint" or "textDim") end
	end
	function segment:SetBadge(index, count)
		local button = self.buttons[index]
		if not button.badge then
			button.badge = CreateFrame("Frame", nil, button)
			button.badge:SetHeight(20)
			button.badge.pill = Style.Pill(button.badge, 20, "gold", 0.18)
			button.badge.label = pillLabel(button.badge, Style.size.caption, "goldHover", true)
			button.badge.label:SetPoint("CENTER")
			button.badge:SetPoint("LEFT", button.label, "RIGHT", 6, 0)
		end
		button.badge.pill:SetColor("gold", 0.18)
		Style.SetTextColor(button.badge.label, "goldHover")
		button.badge:SetShown(count > 0)
		button.badge:SetWidth(math.max(20, fitLabel(button.badge.label, tostring(count)) + 12))
		layout()
	end
	segment:Select(nil)
	segment:SetScript("OnShow", function(self) self:Select(self.selected) end)
	return segment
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
			self:ClearFocus()
			self:SetText(stepper.text or "")
			if typed then onType(typed) end
		end
		box:SetScript("OnEnterPressed", apply)
		box:SetScript("OnEditFocusLost", function(self) if self:GetText() ~= stepper.text then apply(self) end end)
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
			button.request = { itemID = reagent.itemID, name = itemName or reagent.name, count = reagent.buy, shownTotal = total }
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
