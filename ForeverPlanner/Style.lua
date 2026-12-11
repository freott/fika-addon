-- Design tokens (colors, fonts, text sizes, 8 px spacing) and the flat widgets every view is built from.
-- Modeled on the Pacekeeper addon. The design is in addon/design/design.md.

local addonName, Planner = ...
local Style = {}
Planner.Style = Style

local media = "Interface\\AddOns\\" .. addonName .. "\\media\\"
Style.media = media
local white8 = "Interface\\Buttons\\WHITE8X8"

Style.color = {
	ink = { 0.067, 0.071, 0.078 }, -- #111214 dark text on gold, badges
	window = { 0.137, 0.141, 0.157 }, -- #232428 window
	panel = { 0.235, 0.239, 0.259 }, -- #3C3D42 popup card
	panel2 = { 0.204, 0.208, 0.227 }, -- #34353A card, 1.27:1 on the window
	panel3 = { 0.102, 0.106, 0.118 }, -- #1A1B1E inputs and dropdowns
	text = { 0.949, 0.949, 0.949 }, -- #F2F2F2
	textDim = { 0.706, 0.718, 0.745 }, -- #B4B7BE 5.4:1 on a popover
	faint = { 0.647, 0.663, 0.698 }, -- #A5A9B2 5.2:1 on a card, 4.6:1 on a popover
	title = { 0.949, 0.918, 0.847 }, -- #F2EAD8
	gold = { 0.831, 0.690, 0.420 }, -- #D4B06B
	goldHover = { 0.890, 0.769, 0.529 }, -- #E3C487
	amber = { 0.949, 0.757, 0.306 }, -- #F2C14E
	green = { 0.290, 0.871, 0.502 }, -- #4ADE80 profit, ready and done, 7:1 on a card
	-- The "Switch to cheaper path" button: a light-to-deep green gradient, top to bottom.
	greenLight = { 0.361, 0.922, 0.627 }, -- #5CEBA0
	greenDeep = { 0.200, 0.788, 0.467 }, -- #33C977
	-- The "Update path" button: the same, light-to-deep gold.
	goldLight = { 0.949, 0.831, 0.533 }, -- #F2D488
	goldDeep = { 0.831, 0.651, 0.290 }, -- #D4A64A
	-- Raised buttons (Style.Button): the primary in gold, the others in steel, the warning in amber; top to bottom.
	buttonGoldTop = { 0.886, 0.753, 0.490 }, -- #E2C07D
	buttonGoldBottom = { 0.769, 0.604, 0.322 }, -- #C49A52
	buttonSteelTop = { 0.290, 0.310, 0.345 }, -- #4A4F58
	buttonSteelBottom = { 0.227, 0.243, 0.275 }, -- #3A3E46
	buttonAmberBottom = { 0.878, 0.663, 0.227 }, -- #E0A93A
	redHi = { 1.000, 0.549, 0.451 }, -- #FF8C73
	-- Sell marks: EllesmereUI's accent for the AH, a muted warm tone for a vendor.
	sellAuction = { 0.047, 0.824, 0.624 }, -- #0CD29F
	sellVendor = { 0.788, 0.635, 0.494 }, -- #C9A27E
	-- The V mark in the bags and on V items: bright, so it stands out on any item icon.
	sellVendorMark = { 1.000, 0.651, 0.251 }, -- #FFA640
	sellDisenchant = { 0.718, 0.608, 0.878 }, -- #B79BE0
	white = { 1, 1, 1 },
	-- The game's recipe skill-up colors.
	orange = { 1.000, 0.502, 0.251 }, -- #FF8040
	yellow = { 1.000, 1.000, 0.000 },
	skillGreen = { 0.251, 0.753, 0.251 }, -- #40C040
	gray = { 0.502, 0.502, 0.502 },
	-- The XP bar: XP and the rested part after it.
	xp = { 0.608, 0.349, 0.816 }, -- #9B59D0
	rested = { 0.231, 0.471, 0.847 }, -- #3B78D8
	-- The Gear timeline: a piece's block, and the raised block of the picked level.
	timelineBlock = { 0.165, 0.169, 0.184 }, -- #2A2B2F
	timelineRaised = { 0.306, 0.314, 0.337 }, -- #4E5056
	-- A gear upgrade by size, like item qualities: under 10%, 10 to 25%, 25 to 50%, over 50%; and a worse piece.
	upgradeSmall = { 0.118, 1.000, 0.000 }, -- #1EFF00
	upgradeMedium = { 0.169, 0.557, 1.000 }, -- #2B8EFF
	upgradeLarge = { 0.714, 0.357, 1.000 }, -- #B65BFF
	upgradeHuge = { 1.000, 0.502, 0.000 }, -- #FF8000
	worse = { 0.898, 0.282, 0.302 }, -- #E5484D
	-- The Trends chart lines: apart for color-blind eyes too, on the dark card.
	trendSell = { 0.118, 0.620, 0.553 }, -- #1E9E8D
	trendReagents = { 0.839, 0.467, 0.247 }, -- #D6773F
	-- The essence transmute lines on Profit per day, apart from the other cooldowns' lines.
	transmuteSky = { 0.431, 0.776, 0.941 }, -- #6EC6F0
	transmutePink = { 0.910, 0.435, 0.659 }, -- #E86FA8
	transmuteLime = { 0.608, 0.796, 0.235 }, -- #9BCB3C
	transmuteRed = { 0.898, 0.282, 0.302 }, -- #E5484D
	transmuteYellow = { 0.910, 0.878, 0.353 }, -- #E8E05A
	transmuteMagenta = { 0.831, 0.361, 0.851 }, -- #D45CD9
	transmuteMint = { 0.498, 0.878, 0.710 }, -- #7FE0B5
	transmuteGray = { 0.784, 0.796, 0.824 }, -- #C8CBD2
}
local color = Style.color

-- Sizes are units: Style.PixelScale makes 1 unit 1.1 screen pixels at Scale 100%.
Style.size = { caption = 14, body = 16, title = 18, heading = 20 }
-- Spacing is on a 4 px grid: 16 between cards and from a card edge to its content.
Style.gap = 16
-- Extra space between the lines of a wrapping text: without it two lines touch.
Style.lineSpacing = 4
Style.rowHeight = { step = 36, current = 52, patternStep = 60, currentPatternStep = 72, header = 48, reagent = 52, ownedReagent = 36, band = 44 }
-- Corners: window 10, cards and popovers 8, buttons, inputs and rows 6, check boxes 4.
Style.radius = { window = 10, card = 8, control = 6, box = 4 }
-- Table lines: under every row, and a brighter one under the column heads.
Style.tableLine = { row = 0.14, head = 0.22 }

-- Noto Sans for Latin locales; other locales get the game's own font so text never shows as boxes.
local latinLocales = { enUS = true, enGB = true, deDE = true, frFR = true, esES = true, esMX = true, ptBR = true, itIT = true }
if latinLocales[GetLocale()] then
	Style.fontFiles = { regular = media .. "notosans.ttf", semibold = media .. "notosanssb.ttf" }
else
	Style.fontFiles = { regular = STANDARD_TEXT_FONT, semibold = STANDARD_TEXT_FONT }
end

-- No drop shadow: at 12 to 14 px a 1 px shadow doubles every edge and the text looks jagged.
local fontObjects = {}
local function fontObject(size, isSemibold)
	size = math.floor(size + 0.5)
	local key = (isSemibold and "Semibold" or "Regular") .. size
	if not fontObjects[key] then
		local font = CreateFont("ForeverPlannerFont" .. key)
		font:SetFont(isSemibold and Style.fontFiles.semibold or Style.fontFiles.regular, size, "")
		font:SetShadowColor(0, 0, 0, 0)
		font:SetShadowOffset(0, 0)
		fontObjects[key] = font
	end
	return fontObjects[key]
end
Style.FontObject = fontObject

-- A whole, even width: a centered label then starts on a whole unit, not half a pixel off.
local function evenWidth(width)
	return 2 * math.ceil(width / 2)
end

-- The label of a button, chip or tab: flat, and as wide as its text in whole units.
local function pillLabel(parent, size, colorName, isSemibold)
	local label = Style.Text(parent, size, colorName, isSemibold)
	label:SetFontObject(fontObject(size, isSemibold))
	return label
end

local function fitLabel(label, text)
	-- The game measures a text no wider than the width set before: a longer new text would be cut.
	label:SetWidth(0)
	label:SetText(text)
	label:SetWidth(evenWidth(label:GetStringWidth()))
	return label:GetWidth()
end

function Style.SetTextColor(fontString, colorName)
	local rgb = color[colorName]
	fontString:SetTextColor(rgb[1], rgb[2], rgb[3])
end

-- A left-aligned single-line text. Style.Wrap makes it a wrapping one.
function Style.Text(parent, size, colorName, isSemibold)
	local fontString = parent:CreateFontString(nil, "OVERLAY")
	fontString:SetFontObject(fontObject(size or Style.size.body, isSemibold))
	fontString:SetJustifyH("LEFT")
	fontString:SetWordWrap(false)
	Style.SetTextColor(fontString, colorName or "text")
	return fontString
end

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

-- A text that wraps, top-aligned, with the line spacing token. It needs a width: two side anchors or SetWidth.
function Style.Wrap(fontString, maxLines)
	fontString:SetWordWrap(true)
	fontString:SetSpacing(Style.lineSpacing)
	fontString:SetJustifyV("TOP")
	if maxLines then fontString:SetMaxLines(maxLines) end
	return fontString
end

-- A notice shows only with its text: a font string with nothing but color codes or spaces counts as empty.
function Style.HasText(fontString)
	local text = fontString:GetText()
	return text ~= nil and text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find("%S") ~= nil
end

function Style.Hex(colorName)
	local rgb = color[colorName]
	return string.format("ff%02x%02x%02x", rgb[1] * 255 + 0.5, rgb[2] * 255 + 0.5, rgb[3] * 255 + 0.5)
end

function Style.Colorize(colorName, text)
	return "|c" .. Style.Hex(colorName) .. text .. "|r"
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

function Style.Fill(parent, layer, colorName, alpha)
	local texture = parent:CreateTexture(nil, layer or "BACKGROUND")
	local rgb = color[colorName]
	texture:SetColorTexture(rgb[1], rgb[2], rgb[3], alpha or 1)
	return texture
end

-- 1 unit is 1.1 screen pixels at Scale 100%, whatever the game's UI scale: Noto Sans at 1 px per unit read too small.
Style.baseScale = 1.1
function Style.PixelScale()
	local _, screenHeight = GetPhysicalScreenSize()
	return Style.baseScale * 768 / (screenHeight > 0 and screenHeight or 1080) / UIParent:GetEffectiveScale()
end

-- A length in a window on UIParent, rounded to whole screen pixels. Text on a half pixel draws blurred.
function Style.SnapToPixel(window, length)
	local _, screenHeight = GetPhysicalScreenSize()
	local pixelsPerUnit = window:GetScale() * UIParent:GetEffectiveScale() * (screenHeight > 0 and screenHeight or 1080) / 768
	return math.floor(length * pixelsPerUnit + 0.5) / pixelsPerUnit
end

-- Puts a window on UIParent on whole screen pixels: its size, and its top left corner, anchored to UIParent's bottom
-- left. StopMovingOrSizing, a CENTER point and the window scale leave it on a fraction of a pixel.
function Style.SnapWindow(window)
	window:SetSize(Style.SnapToPixel(window, window:GetWidth()), Style.SnapToPixel(window, window:GetHeight()))
	local left, top = window:GetLeft(), window:GetTop()
	if not (left and top) then return end
	window:ClearAllPoints()
	window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", Style.SnapToPixel(window, left), Style.SnapToPixel(window, top))
end

-- One screen pixel inside a planner window (its scale is Style.PixelScale times the window scale).
function Style.PixelSize()
	return 1 / (Style.baseScale * ForeverPlannerDB.settings.windowScale)
end

function Style.Hairline(parent, alpha)
	local line = Style.Fill(parent, "BORDER", "white", alpha or 0.07)
	line:SetHeight(Style.PixelSize())
	return line
end

-- 1 px border from four thin textures: crisper than an edge file.
function Style.Border(frame, colorName, alpha)
	local pixel = Style.PixelSize()
	local sides = {}
	for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local texture = Style.Fill(frame, "BORDER", colorName or "white", alpha or 0.07)
		if side == "TOP" or side == "BOTTOM" then
			texture:SetPoint(side .. "LEFT")
			texture:SetPoint(side .. "RIGHT")
			texture:SetHeight(pixel)
		else
			texture:SetPoint("TOP" .. side)
			texture:SetPoint("BOTTOM" .. side)
			texture:SetWidth(pixel)
		end
		sides[#sides + 1] = texture
	end
	return sides
end

function Style.SetBorderColor(sides, colorName, alpha)
	local rgb = color[colorName]
	for _, texture in ipairs(sides) do texture:SetColorTexture(rgb[1], rgb[2], rgb[3], alpha) end
end

-- A rounded-end fill from Pacekeeper's cap textures. Returns an object with SetColor(colorName, alpha).
function Style.Pill(frame, height, colorName, alpha, layer)
	local capWidth = height / 2
	local left = frame:CreateTexture(nil, layer or "BACKGROUND")
	left:SetTexture(media .. "capL")
	left:SetPoint("TOPLEFT")
	left:SetPoint("BOTTOMLEFT")
	left:SetWidth(capWidth)
	local right = frame:CreateTexture(nil, layer or "BACKGROUND")
	right:SetTexture(media .. "capR")
	right:SetPoint("TOPRIGHT")
	right:SetPoint("BOTTOMRIGHT")
	right:SetWidth(capWidth)
	local middle = frame:CreateTexture(nil, layer or "BACKGROUND")
	middle:SetTexture(white8)
	middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
	middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
	local pill = { parts = { left, right, middle } }
	function pill:SetColor(newColorName, newAlpha)
		local rgb = color[newColorName]
		for _, texture in ipairs(self.parts) do texture:SetVertexColor(rgb[1], rgb[2], rgb[3], newAlpha) end
	end
	pill:SetColor(colorName, alpha)
	return pill
end

-- A white glyph from media/glyphs, tinted.
function Style.Glyph(parent, glyphName, size, colorName, layer)
	local texture = parent:CreateTexture(nil, layer or "ARTWORK")
	texture:SetSize(size, size)
	Style.SetGlyph(texture, glyphName, colorName)
	return texture
end

function Style.SetGlyph(texture, glyphName, colorName)
	texture:SetTexture(media .. "glyphs\\" .. glyphName)
	local rgb = color[colorName]
	texture:SetVertexColor(rgb[1], rgb[2], rgb[3])
end

-- A glyph inside a text, tinted, as tall as the text: "|T...wand:0:0:...|t".
function Style.GlyphText(glyphName, colorName)
	local rgb = color[colorName]
	return string.format("|T%sglyphs\\%s:0:0:0:0:32:32:0:32:0:32:%d:%d:%d|t", media, glyphName, math.floor(rgb[1] * 255 + 0.5),
		math.floor(rgb[2] * 255 + 0.5), math.floor(rgb[3] * 255 + 0.5))
end

-- A faint rounded fill on hover: the shared "you can click this" sign. The highlight layer shows only under the mouse;
-- its textures are made on the first hover. A later OnEnter must be hooked, as SetScript drops this hook.
function Style.AddHighlight(button, alpha, isSquareLeft)
	button.highlight = Style.RoundedFill(button, Style.radius.control, "HIGHLIGHT", isSquareLeft)
	button.highlight:SetShown(false)
	button.highlight:SetColor("white", alpha or 0.06)
	button:HookScript("OnEnter", function(self) self.highlight:SetShown(true) end)
end

-- A fill with round corners: the corners are quarters of the pill caps, three plain strips fill the rest. The frame
-- must be at least two radii high. Returns an object with SetColor(colorName, alpha) and SetShown. Its textures are made
-- the first time it shows, and a call that changes nothing does no work: most rows are never selected.
local capFiles = { media .. "capL", media .. "capR" }
local corners = { { "TOPLEFT", 1, 0, 0.5 }, { "BOTTOMLEFT", 1, 0.5, 1 }, { "TOPRIGHT", 2, 0, 0.5 }, { "BOTTOMRIGHT", 2, 0.5, 1 } }
local roundedFill = {}
roundedFill.__index = roundedFill

local function createRoundedParts(fill)
	local frame, radius, layer, parts = fill.frame, fill.radius, fill.layer, {}
	for _, corner in ipairs(corners) do
		local texture = frame:CreateTexture(nil, layer)
		if fill.isSquareLeft and corner[2] == 1 then texture:SetTexture(white8)
		else
			texture:SetTexture(capFiles[corner[2]])
			texture:SetTexCoord(0, 1, corner[3], corner[4])
		end
		texture:SetSize(radius, radius)
		texture:SetPoint(corner[1])
		parts[#parts + 1] = texture
	end
	for _, band in ipairs({ { "TOPLEFT", radius, 0, "BOTTOMRIGHT", "TOPRIGHT", -radius, -radius }, { "TOPLEFT", 0, -radius, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, radius },
		{ "BOTTOMLEFT", radius, 0, "TOPRIGHT", "BOTTOMRIGHT", -radius, radius } }) do
		local texture = frame:CreateTexture(nil, layer)
		texture:SetTexture(white8)
		texture:SetPoint(band[1], band[2], band[3])
		texture:SetPoint(band[4], frame, band[5], band[6], band[7])
		parts[#parts + 1] = texture
	end
	fill.parts = parts
end

local function paintRoundedFill(fill)
	if not fill.isShown then
		if fill.parts then for _, texture in ipairs(fill.parts) do texture:Hide() end end
		return
	end
	if not fill.parts then createRoundedParts(fill) end
	local rgb = color[fill.colorName]
	for _, texture in ipairs(fill.parts) do
		texture:SetVertexColor(rgb[1], rgb[2], rgb[3], fill.alpha)
		texture:Show()
	end
end

function roundedFill:SetColor(colorName, alpha)
	if colorName == self.colorName and alpha == self.alpha and not self.gradient then return end
	self.colorName, self.alpha, self.gradient = colorName, alpha, nil
	paintRoundedFill(self)
end

-- A vertical gradient from topColorName to bottomColorName over the frame's height, set once: each part gets the
-- colors at its own top and bottom edge.
function roundedFill:SetGradient(topColorName, bottomColorName)
	local height = self.frame:GetHeight()
	if self.gradient and self.top == topColorName and self.bottom == bottomColorName and self.height == height and self.isShown then return end
	self.gradient, self.top, self.bottom, self.height, self.colorName, self.isShown = true, topColorName, bottomColorName, height, nil, true
	if not self.parts then createRoundedParts(self) end
	local top, bottom = color[topColorName], color[bottomColorName]
	local height, radius = self.frame:GetHeight(), self.radius
	local function at(y)
		local share = y / height
		return CreateColor(top[1] + (bottom[1] - top[1]) * share, top[2] + (bottom[2] - top[2]) * share, top[3] + (bottom[3] - top[3]) * share, 1)
	end
	-- Parts in createRoundedParts order: the corners TOPLEFT, BOTTOMLEFT, TOPRIGHT, BOTTOMRIGHT, then the top, middle and bottom strip.
	local spans = { { 0, radius }, { height - radius, height }, { 0, radius }, { height - radius, height }, { 0, radius }, { radius, height - radius }, { height - radius, height } }
	for index, texture in ipairs(self.parts) do
		texture:SetVertexColor(1, 1, 1, 1)
		texture:SetGradient("VERTICAL", at(spans[index][2]), at(spans[index][1]))
		texture:Show()
	end
end

function roundedFill:SetShown(isShown)
	isShown = isShown and true or false
	if isShown == self.isShown then return end
	self.isShown = isShown
	-- A gradient fill keeps its gradient: it is painted again from its colors.
	if isShown and self.gradient then
		self.gradient = nil
		self.isShown = false
		self:SetGradient(self.top, self.bottom)
		return
	end
	paintRoundedFill(self)
end

-- isSquareLeft: square left corners, for the right part of a split button.
function Style.RoundedFill(frame, radius, layer, isSquareLeft)
	return setmetatable({ frame = frame, radius = radius, layer = layer or "BACKGROUND", isShown = true, colorName = "white", alpha = 0,
		isSquareLeft = isSquareLeft }, roundedFill)
end

-- A 1 px outline with round corners (media/corner<radius>, made by tools/theme-textures.py) around a Style.RoundedFill
-- of the same radius. Returns an object with SetColor(colorName, alpha); its textures are made at the first visible color.
local cornerCoords = { TOPLEFT = { 0, 1, 0, 1 }, TOPRIGHT = { 1, 0, 0, 1 }, BOTTOMLEFT = { 0, 1, 1, 0 }, BOTTOMRIGHT = { 1, 0, 1, 0 } }
local roundedBorder = {}
roundedBorder.__index = roundedBorder

local function createBorderParts(border)
	local frame, radius, parts = border.frame, border.radius, {}
	for corner, coords in pairs(cornerCoords) do
		local texture = frame:CreateTexture(nil, "BORDER")
		texture:SetTexture(media .. "corner" .. radius)
		texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
		texture:SetSize(radius, radius)
		texture:SetPoint(corner)
		parts[#parts + 1] = texture
	end
	for _, edge in ipairs({ { "TOPLEFT", radius, 0, "TOPRIGHT", -radius, 0, true }, { "BOTTOMLEFT", radius, 0, "BOTTOMRIGHT", -radius, 0, true },
		{ "TOPLEFT", 0, -radius, "BOTTOMLEFT", 0, radius }, { "TOPRIGHT", 0, -radius, "BOTTOMRIGHT", 0, radius } }) do
		local texture = frame:CreateTexture(nil, "BORDER")
		texture:SetTexture(white8)
		texture:SetPoint(edge[1], edge[2], edge[3])
		texture:SetPoint(edge[4], edge[5], edge[6])
		if edge[7] then texture:SetHeight(1) else texture:SetWidth(1) end
		parts[#parts + 1] = texture
	end
	border.parts = parts
end

function roundedBorder:SetColor(colorName, alpha)
	if colorName == self.colorName and alpha == self.alpha then return end
	self.colorName, self.alpha = colorName, alpha
	if not self.parts then
		if alpha == 0 then return end
		createBorderParts(self)
	end
	local rgb = color[colorName]
	for _, texture in ipairs(self.parts) do texture:SetVertexColor(rgb[1], rgb[2], rgb[3], alpha) end
end

function Style.RoundedBorder(frame, radius, colorName, alpha)
	local border = setmetatable({ frame = frame, radius = radius }, roundedBorder)
	border:SetColor(colorName or "white", alpha or 0.08)
	return border
end

-- A soft shadow outside a window or popover: the corners and edges of media/shadow, spread px wide. radius is the
-- frame's corner radius: the round fill leaves its square corners open, so they get the shadow's tone at the edge.
function Style.Shadow(frame, spread, radius)
	spread, radius = spread or 24, radius or Style.radius.card
	local file = media .. "shadow"
	local parts = {}
	local function part(point, x, y, width, height, left, right, top, bottom)
		local texture = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
		parts[#parts + 1] = texture
		texture:SetTexture(file)
		texture:SetTexCoord(left, right, top, bottom)
		texture:SetVertexColor(0, 0, 0, 0.5)
		texture:SetPoint(point, x, y)
		if width then texture:SetWidth(width) end
		if height then texture:SetHeight(height) end
		return texture
	end
	part("TOPLEFT", -spread, spread, spread, spread, 0, 1, 0, 1)
	part("TOPRIGHT", spread, spread, spread, spread, 1, 0, 0, 1)
	part("BOTTOMLEFT", -spread, -spread, spread, spread, 0, 1, 1, 0)
	part("BOTTOMRIGHT", spread, -spread, spread, spread, 1, 0, 1, 0)
	-- The edges stretch the shadow's last row or column.
	local top = part("TOPLEFT", 0, spread, nil, spread, 1, 1, 0, 1)
	top:SetPoint("TOPRIGHT", 0, spread)
	local bottom = part("BOTTOMLEFT", 0, -spread, nil, spread, 1, 1, 1, 0)
	bottom:SetPoint("BOTTOMRIGHT", 0, -spread)
	local left = part("TOPLEFT", -spread, 0, spread, nil, 0, 1, 1, 1)
	left:SetPoint("BOTTOMLEFT", -spread, 0)
	local right = part("TOPRIGHT", spread, 0, spread, nil, 1, 0, 1, 1)
	right:SetPoint("BOTTOMRIGHT", spread, 0)
	-- Inside the frame's corners: the shadow's innermost texel, under the round fill.
	for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
		part(corner, 0, 0, radius, radius, 1, 1, 1, 1)
	end
	return parts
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

-- A panel: a panel2 fill with round corners and a faint 1 px border.
function Style.Card(parent)
	local card = CreateFrame("Frame", nil, parent)
	Style.RoundedFill(card, Style.radius.card):SetColor("panel2", 1)
	Style.RoundedBorder(card, Style.radius.card, "white", 0.10)
	return card
end

-- A movable top-level window: rounded ink fill with a border and a shadow, a 40 px title bar with a close glyph and a
-- hairline under it. Escape closes it. The caller sets the point and the strata.
function Style.Window(frameName, titleText, width, height)
	local window = CreateFrame("Frame", frameName, UIParent)
	window:SetScale(Style.PixelScale())
	window:SetSize(width, height)
	window:SetToplevel(true)
	window:SetClampedToScreen(true)
	window:SetMovable(true)
	window:EnableMouse(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", function()
		window:StopMovingOrSizing()
		Style.SnapWindow(window)
	end)
	tinsert(UISpecialFrames, frameName)
	window.background = Style.RoundedFill(window, Style.radius.window)
	window.background:SetColor("window", 1)
	window.border = Style.RoundedBorder(window, Style.radius.window, "white", 0.09)
	Style.Shadow(window, 32, Style.radius.window)
	window.title = Style.Text(window, Style.size.body, "title", true)
	window.title:SetPoint("TOPLEFT", 16, -12)
	window.title:SetText(titleText)
	window.closeButton = Style.GlyphButton(window, "close", function() window:Hide() end)
	window.closeButton:SetPoint("TOPRIGHT", -6, -6)
	local titleLine = Style.Hairline(window)
	titleLine:SetPoint("TOPLEFT", 0, -40)
	titleLine:SetPoint("TOPRIGHT", 0, -40)
	return window
end

-- The small gold uppercase caption above a group.
function Style.Caption(parent, text)
	local caption = Style.Text(parent, Style.size.caption, "gold")
	caption:SetText(text:upper())
	return caption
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

-- Every button is raised like the "Switch to cheaper path" button, so it reads as a button and never as a status pill:
-- a fill (a top-to-bottom gradient or flat), a light top edge, a dark outline and, for the raised ones, a soft shadow.
-- Under 32 px no shadow: squeezed into 4 px it draws a hard dark frame with square corners.
local buttonColors = {
	primary = { top = "buttonGoldTop", bottom = "buttonGoldBottom", text = "ink", edge = 0.45, isRaised = true, isSemibold = true },
	secondary = { top = "buttonSteelTop", bottom = "buttonSteelBottom", text = "text", edge = 0.18, outline = 0.6, isRaised = true },
	quiet = { fill = "buttonSteelBottom", text = "text", edge = 0.12, outline = 0.5 },
	-- The Buy on a row: the primary's gold, small, with the price after the label.
	buy = { top = "buttonGoldTop", bottom = "buttonGoldBottom", text = "ink", edge = 0.45, isRaised = true, isSemibold = true },
	-- The primary while it buys an item far above AH usual.
	warning = { top = "amber", bottom = "buttonAmberBottom", text = "ink", edge = 0.45, isRaised = true, isSemibold = true },
}

-- kind: "primary" (gold, one per view), "secondary" (raised steel), "quiet" (flat steel: row and card-foot buttons),
-- "buy" or "warning" (amber). height 24 makes the small one for a list row.
-- SetLabel(text, detail): detail is lighter text after the label. A disabled button stays visible, flat, with faint text.
function Style.Button(parent, text, kind, onClick, glyphName, height)
	local look = buttonColors[kind or "secondary"]
	local button = CreateFrame("Button", nil, parent)
	height = height or 32
	local labelSize = height < 32 and Style.size.caption + 1 or Style.size.body
	button:SetHeight(height)
	button.pill = Style.RoundedFill(button, Style.radius.control)
	-- Hover lightens and a press darkens the fill, whatever its color. Its textures are made at the first hover.
	button.wash = Style.RoundedFill(button, Style.radius.control, "BORDER")
	button.wash:SetShown(false)
	button.border = Style.RoundedBorder(button, Style.radius.control)
	button.edge = button:CreateTexture(nil, "BORDER", nil, 1)
	button.edge:SetHeight(1)
	button.edge:SetPoint("TOPLEFT", Style.radius.control, 0)
	button.edge:SetPoint("TOPRIGHT", -Style.radius.control, 0)
	button.label = pillLabel(button, labelSize, look.text, look.isSemibold)
	button.label:SetPoint("CENTER", glyphName and 10 or 0, 0)
	button.detail = pillLabel(button, labelSize, look.text)
	button.detail:SetPoint("LEFT", button.label, "RIGHT", 6, 0)
	if glyphName then
		button.glyph = Style.Glyph(button, glyphName, 14, look.text)
		button.glyph:SetPoint("RIGHT", button.label, "LEFT", -8, 0)
	end
	local isHovered, isPressed, isActive, isShadowShown, hasShadow = false, false, false, false, false
	-- The shadow is made the first time a raised button shows: many buttons are made and never shown.
	local function showShadow()
		if hasShadow and not button.shadow and button:IsVisible() then button.shadow = Style.Shadow(button, 4, Style.radius.control) isShadowShown = true end
		if button.shadow and hasShadow ~= isShadowShown then
			for _, texture in ipairs(button.shadow) do texture:SetShown(hasShadow) end
			isShadowShown = hasShadow
		end
	end
	button:HookScript("OnShow", showShadow)
	-- Paints only when what it reads changed: SetEnabled fires OnEnable on every redraw.
	local paintedLook, paintedState
	local function paint()
		local isEnabled = button:IsEnabled() and true or false
		local state = (isEnabled and 1 or 0) + (isActive and 2 or 0) + (isHovered and 4 or 0) + (isPressed and 8 or 0)
		if paintedLook == look and paintedState == state then return end
		paintedLook, paintedState = look, state
		local isFlat = not isEnabled or isActive
		hasShadow = not isFlat and look.isRaised and height >= 32 or false
		showShadow()
		button.edge:SetColorTexture(1, 1, 1, isFlat and 0 or look.edge)
		button.border:SetColor("ink", not isFlat and look.outline or 0)
		local labelColor = look.text
		if not isEnabled then
			button.pill:SetColor("white", 0.04)
			labelColor = "faint"
		elseif isActive then
			button.pill:SetColor("gold", isHovered and 0.32 or 0.24)
			labelColor = "goldHover"
		elseif look.top then
			button.pill:SetGradient(look.top, look.bottom)
		else
			button.pill:SetColor(look.fill, 1)
		end
		if not isFlat and isPressed then button.wash:SetColor("ink", 0.18)
		elseif not isFlat and isHovered then button.wash:SetColor("white", 0.10) end
		button.wash:SetShown(not isFlat and (isPressed or isHovered))
		Style.SetTextColor(button.label, labelColor)
		Style.SetTextColor(button.detail, labelColor)
		if button.glyph and not button.isGlyphTinted then Style.SetGlyph(button.glyph, glyphName, labelColor) end
		button.detail:SetAlpha(isEnabled and 0.8 or 1)
	end
	button:SetScript("OnEnter", function() isHovered = true paint() end)
	button:SetScript("OnLeave", function() isHovered, isPressed = false, false paint() end)
	button:SetScript("OnMouseDown", function() isPressed = true paint() end)
	button:SetScript("OnMouseUp", function() isPressed = false paint() end)
	button:SetScript("OnEnable", paint)
	button:SetScript("OnDisable", paint)
	button:SetScript("OnClick", function(...)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		if onClick then onClick(...) end
	end)
	function button:SetLabel(newText, detailText)
		local detailWidth = detailText and (6 + fitLabel(self.detail, detailText)) or 0
		if not detailText then self.detail:SetText("") end
		self.label:SetPoint("CENTER", (glyphName and 10 or 0) - detailWidth / 2, 0)
		self:SetWidth(fitLabel(self.label, newText) + detailWidth + (glyphName and 52 or height < 32 and 24 or 32))
	end
	function button:SetActive(newIsActive)
		isActive = newIsActive
		paint()
	end
	-- One primary per view: a view with two actions makes the one to do first the primary.
	function button:SetKind(newKind)
		look = buttonColors[newKind]
		self.kind = newKind
		self.label:SetFontObject(fontObject(labelSize, look.isSemibold))
		fitLabel(self.label, self.label:GetText() or "")
		paint()
	end
	-- The glyph in its own color, whatever the label's: the Selling row's gold Post and red Cancel.
	function button:SetGlyph(newGlyphName, colorName)
		glyphName = newGlyphName
		self.isGlyphTinted = true
		Style.SetGlyph(self.glyph, newGlyphName, colorName)
	end
	button.kind = kind or "secondary"
	button:SetLabel(text)
	paint()
	return button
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

-- A 24 px chip. kind: "neutral", "green", "amber", "red", "gold" or "locked".
local chipColors = {
	neutral = { "white", 0.05, "textDim" }, green = { "green", 0.12, "green" }, amber = { "amber", 0.12, "amber" },
	red = { "redHi", 0.16, "redHi" }, gold = { "gold", 0.14, "gold" },
	locked = { "white", 0.03, "faint" }, vendor = { "sellVendor", 0.14, "sellVendor" }, disenchant = { "sellDisenchant", 0.14, "sellDisenchant" },
}
function Style.Chip(parent, kind)
	local chip = CreateFrame("Frame", nil, parent)
	chip:SetHeight(24)
	chip.pill = Style.Pill(chip, 24, "white", 0.05)
	chip.label = pillLabel(chip, Style.size.caption)
	chip.label:SetPoint("CENTER")
	function chip:Set(newKind, text)
		local chipColor = chipColors[newKind]
		self.pill:SetColor(chipColor[1], chipColor[2])
		Style.SetTextColor(self.label, chipColor[3])
		self:SetWidth(fitLabel(self.label, text) + 16)
	end
	if kind then chip:Set(kind, "") end
	return chip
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

-- A 6 px rounded track with a rounded fill in one palette color, gold by default. SetProgress(0..1);
-- SetFillColor(colorName) changes the color.
function Style.Bar(parent, height, fillColorName)
	height = height or 6
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetHeight(height)
	Style.Pill(bar, height, "white", 0.08)
	bar.fill = CreateFrame("Frame", nil, bar)
	bar.fill:SetPoint("TOPLEFT")
	bar.fill:SetPoint("BOTTOMLEFT")
	local fillPill = Style.Pill(bar.fill, height, fillColorName or "gold", 1, "ARTWORK")
	function bar:SetFillColor(colorName)
		self.fillColorName = colorName
		fillPill:SetColor(colorName, 1)
	end
	bar.progress = 0
	local function layout()
		-- Never narrower than its two round caps.
		bar.fill:SetWidth(math.max(height, bar:GetWidth() * bar.progress))
		bar.fill:SetShown(bar.progress > 0)
	end
	bar:SetScript("OnSizeChanged", layout)
	function bar:SetProgress(progress)
		self.progress = math.max(0, math.min(1, progress))
		layout()
	end
	return bar
end

-- A horizontal slider: a 4 px gold track and a 16 px cream knob. The caller sets the range, the step and
-- OnValueChanged, and calls slider.track:SetProgress there.
function Style.Slider(parent)
	local slider = CreateFrame("Slider", nil, parent)
	slider:SetHeight(16)
	slider:SetOrientation("HORIZONTAL")
	slider:SetObeyStepOnDrag(true)
	slider:EnableMouseWheel(true)
	slider.track = Style.Bar(slider, 4, "gold")
	slider.track:SetPoint("LEFT")
	slider.track:SetPoint("RIGHT")
	-- The thumb texture only gives the knob its place.
	slider:SetThumbTexture(white8)
	local thumb = slider:GetThumbTexture()
	thumb:SetSize(16, 16)
	thumb:SetVertexColor(1, 1, 1, 0)
	-- The knob sits over the track's fill, so the fill never runs across it.
	local knob = CreateFrame("Frame", nil, slider)
	knob:SetAllPoints(thumb)
	knob:SetFrameLevel(slider.track.fill:GetFrameLevel() + 1)
	Style.Pill(knob, 16, "title", 1, "OVERLAY")
	return slider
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

-- A 28 px square glyph button (title bar settings and close).
function Style.GlyphButton(parent, glyphName, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(28, 28)
	button.glyph = Style.Glyph(button, glyphName, 16, "textDim")
	button.glyph:SetPoint("CENTER")
	Style.AddHighlight(button, 0.06)
	-- isSelected: the glyph stays gold, also on hover (the title bar's Tools while it shows).
	button:HookScript("OnEnter", function() Style.SetGlyph(button.glyph, glyphName, button.isSelected and "gold" or "text") end)
	button:SetScript("OnLeave", function() Style.SetGlyph(button.glyph, glyphName, button.isSelected and "gold" or "textDim") end)
	button:SetScript("OnClick", onClick)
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

-- A scroll area for a panel that can be taller than its card, with a thin thumb shown only when it overflows.
-- Lay out into area.content, then call SetContentHeight. trackTopInset keeps the thumb clear of a close button.
function Style.ScrollArea(parent, trackTopInset)
	local area = CreateFrame("ScrollFrame", nil, parent)
	local content = CreateFrame("Frame", nil, area)
	content:SetSize(1, 1)
	area:SetScrollChild(content)
	area.content = content
	area:EnableMouseWheel(true)
	local track = Style.Fill(parent, "ARTWORK", "white", 0.05)
	track:SetWidth(2)
	track:SetPoint("TOPLEFT", area, "TOPRIGHT", 7, -(trackTopInset or 0))
	track:SetPoint("BOTTOMLEFT", area, "BOTTOMRIGHT", 7, 0)
	local thumb = Style.Fill(parent, "OVERLAY", "white", 0.22)
	thumb:SetWidth(4)
	local contentHeight = 0
	local function scrollRange() return math.max(0, contentHeight - area:GetHeight()) end
	local function layout()
		local range, viewHeight = scrollRange(), area:GetHeight()
		if area:GetVerticalScroll() > range then area:SetVerticalScroll(range) end
		track:SetShown(range > 0)
		thumb:SetShown(range > 0)
		if range <= 0 then return end
		local trackHeight = viewHeight - (trackTopInset or 0)
		local thumbHeight = math.max(24, trackHeight * viewHeight / contentHeight)
		thumb:SetHeight(thumbHeight)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOP", track, "TOP", 0, -area:GetVerticalScroll() / range * (trackHeight - thumbHeight))
	end
	-- Returns whether the content moved (not at its end); onScrolled, when set, hears each move.
	function area:ScrollBy(delta)
		local before = self:GetVerticalScroll()
		self:SetVerticalScroll(math.max(0, math.min(scrollRange(), before - delta * 48)))
		layout()
		local isMoved = self:GetVerticalScroll() ~= before
		if isMoved and self.onScrolled then self.onScrolled() end
		return isMoved
	end
	area:SetScript("OnMouseWheel", function(self, delta) self:ScrollBy(delta) end)
	area:SetScript("OnSizeChanged", function(_, width)
		content:SetWidth(width)
		layout()
	end)
	function area:SetContentHeight(height)
		contentHeight = height
		content:SetHeight(math.max(1, height))
		layout()
	end
	function area:ScrollToTop()
		self:SetVerticalScroll(0)
		layout()
	end
	return area
end

-- An 18 px check box with round corners: dark with a border, gold with a dark check when on. onToggle(isChecked)
-- runs after a click. SetChecked sets it without the callback.
function Style.Checkbox(parent, onToggle)
	local box = CreateFrame("Button", nil, parent)
	box:SetSize(18, 18)
	local fill = Style.RoundedFill(box, Style.radius.box)
	local border = Style.RoundedBorder(box, Style.radius.box)
	local check = Style.Glyph(box, "check", 14, "ink")
	check:SetPoint("CENTER")
	-- Some of a group on: a dash instead of the check.
	local dash = Style.Fill(box, "ARTWORK", "ink")
	dash:SetSize(8, 2)
	dash:SetPoint("CENTER")
	box:SetScript("OnEnter", function(self) if not self.isOn then border:SetColor("white", 0.45) end end)
	box:SetScript("OnLeave", function(self) if not self.isOn then border:SetColor("white", 0.28) end end)
	function box:SetChecked(isChecked, isPartial)
		self.isChecked = isChecked and true or false
		self.isOn = self.isChecked or isPartial or false
		fill:SetColor(self.isOn and "gold" or "panel3", 1)
		border:SetColor(self.isOn and "gold" or "white", self.isOn and 1 or 0.28)
		check:SetShown(self.isChecked)
		dash:SetShown(not self.isChecked and isPartial or false)
	end
	function box:GetChecked() return self.isChecked end
	box:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
	box:SetScript("OnDisable", function(self) self:SetAlpha(0.35) end)
	box:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		self:SetChecked(not self.isChecked)
		onToggle(self.isChecked)
	end)
	box:SetChecked(false)
	return box
end

-- An on and off switch: a 36 x 20 track with a round knob, gold while on. onToggle(isOn) gets the new state.
function Style.Switch(parent, onToggle)
	local switch = CreateFrame("Button", nil, parent)
	switch:SetSize(36, 20)
	local track = Style.Pill(switch, 20, "white", 0.16)
	local knob = switch:CreateTexture(nil, "ARTWORK")
	knob:SetTexture(media .. "circle")
	knob:SetSize(14, 14)
	function switch:SetOn(isOn)
		self.isOn = isOn and true or false
		track:SetColor(self.isOn and "gold" or "white", self.isOn and 1 or 0.16)
		-- A light knob in both states: the track's color says on or off.
		local rgb = color.title
		knob:SetVertexColor(rgb[1], rgb[2], rgb[3])
		knob:ClearAllPoints()
		knob:SetPoint("LEFT", self.isOn and 19 or 3, 0)
	end
	switch:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		self:SetOn(not self.isOn)
		onToggle(self.isOn)
	end)
	switch:SetOn(false)
	return switch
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
