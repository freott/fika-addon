-- The Fika design system: the tokens (colors, sizes, corners, fonts) and the widgets every Fika addon is built from.
-- The other addons read it as Fika.Style. The design is in addon/spec/design-system.md.

local _, fika = ...
local Style = {}
fika.Style = Style

local media = "Interface\\AddOns\\Fika\\media\\"
Style.media = media
-- The icon of every Fika addon (a semla), also in each .toc.
Style.appIcon = media .. "icon"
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
	redHi = { 1.000, 0.549, 0.451 }, -- #FF8C73
	-- Raised buttons (Style.Button): the primary in gold, the others in steel, the warning in amber; top to bottom.
	buttonGoldTop = { 0.886, 0.753, 0.490 }, -- #E2C07D
	buttonGoldBottom = { 0.769, 0.604, 0.322 }, -- #C49A52
	buttonSteelTop = { 0.290, 0.310, 0.345 }, -- #4A4F58
	buttonSteelBottom = { 0.227, 0.243, 0.275 }, -- #3A3E46
	buttonAmberBottom = { 0.878, 0.663, 0.227 }, -- #E0A93A
	-- Sell marks and their chips: a muted warm tone for a vendor, lilac for disenchant.
	sellVendor = { 0.788, 0.635, 0.494 }, -- #C9A27E
	sellDisenchant = { 0.718, 0.608, 0.878 }, -- #B79BE0
	white = { 1, 1, 1 },
	-- Fika Planner's own: the widgets here take a color by its name, so every name is in this table.
	-- The "Switch to better path" button: a light-to-deep green gradient, top to bottom.
	greenLight = { 0.361, 0.922, 0.627 }, -- #5CEBA0
	greenDeep = { 0.200, 0.788, 0.467 }, -- #33C977
	-- The "Update path" button: the same, light-to-deep gold.
	goldLight = { 0.949, 0.831, 0.533 }, -- #F2D488
	goldDeep = { 0.831, 0.651, 0.290 }, -- #D4A64A
	-- Sell marks: EllesmereUI's accent for the AH.
	sellAuction = { 0.047, 0.824, 0.624 }, -- #0CD29F
	-- The V mark in the bags and on V items: bright, so it stands out on any item icon.
	sellVendorMark = { 1.000, 0.651, 0.251 }, -- #FFA640
	-- The tags of what stays in the bags: a consumable you use, what a profession needs, and Keep.
	tagConsumable = { 0.424, 0.722, 1.000 }, -- #6CB8FF
	tagProfession = { 0.941, 0.839, 0.361 }, -- #F0D65C
	tagKeep = { 0.835, 0.847, 0.871 }, -- #D5D8DE
	whisper = { 1.000, 0.502, 1.000 }, -- #FF80FF the game's color of a whisper in chat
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
	rareName = { 0.439, 0.706, 1.000 }, -- #70B4FF, the game's blue is too dark on gold and gray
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

-- Corners: window 10, cards and popovers 8, buttons, inputs and rows 6, check boxes 4.
Style.radius = { window = 10, card = 8, control = 6, box = 4 }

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
		local font = CreateFont("FikaFont" .. key)
		font:SetFont(isSemibold and Style.fontFiles.semibold or Style.fontFiles.regular, size, "")
		font:SetShadowColor(0, 0, 0, 0)
		font:SetShadowOffset(0, 0)
		fontObjects[key] = font
	end
	return fontObjects[key]
end
Style.FontObject = fontObject

-- A whole, even width for a button, chip or tab.
local function evenWidth(width)
	return 2 * math.ceil(width / 2)
end
Style.EvenWidth = evenWidth

-- The label of a button, chip or tab: flat.
local function pillLabel(parent, size, colorName, isSemibold)
	local label = Style.Text(parent, size, colorName, isSemibold)
	label:SetFontObject(fontObject(size, isSemibold))
	return label
end
Style.PillLabel = pillLabel

-- Returns the room a label needs. The label itself never gets a width: a text draws a little wider at another window
-- scale than it measured, and the game cuts one wider than its width with "...".
local function fitLabel(label, text)
	label:SetText(text)
	return evenWidth(label:GetStringWidth())
end
Style.FitLabel = fitLabel

-- Fika Planner puts its own here, which sets the text sizes too.
function Style.ShowTooltip() GameTooltip:Show() end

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

-- A text that wraps, top-aligned, with the line spacing token (or lineSpacing). It needs a width: two side anchors or
-- SetWidth.
function Style.Wrap(fontString, maxLines, lineSpacing)
	fontString:SetWordWrap(true)
	fontString:SetSpacing(lineSpacing or Style.lineSpacing)
	fontString:SetJustifyV("TOP")
	if maxLines then fontString:SetMaxLines(maxLines) end
	return fontString
end

function Style.Hex(colorName)
	local rgb = color[colorName]
	return string.format("ff%02x%02x%02x", rgb[1] * 255 + 0.5, rgb[2] * 255 + 0.5, rgb[3] * 255 + 0.5)
end

function Style.Colorize(colorName, text)
	return "|c" .. Style.Hex(colorName) .. text .. "|r"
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
-- left. StopMovingOrSizing, a CENTER point and the window scale leave it on a fraction of a pixel. isSizeKept: only the
-- corner moves; Fika's popup lays its cards out from its fixed size.
function Style.SnapWindow(window, isSizeKept)
	if not isSizeKept then window:SetSize(Style.SnapToPixel(window, window:GetWidth()), Style.SnapToPixel(window, window:GetHeight())) end
	local left, top = window:GetLeft(), window:GetTop()
	if not (left and top) then return end
	window:ClearAllPoints()
	window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", Style.SnapToPixel(window, left), Style.SnapToPixel(window, top))
end

-- Fika Planner's Scale setting: its windows, notices and Fika's popups grow with it. 1 while the planner is off.
function Style.WindowScale()
	local settings = FikaPlannerDB and FikaPlannerDB.settings
	return settings and settings.windowScale or 1
end

-- The scale of a notice: like the windows, so the Scale slider makes notices bigger too.
function Style.NoticeScale()
	return Style.WindowScale() * Style.PixelScale()
end

-- One screen pixel inside a window whose scale is Style.PixelScale times the window scale.
function Style.PixelSize()
	return 1 / (Style.baseScale * Style.WindowScale())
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
		if (fill.isSquareLeft and corner[2] == 1) or (fill.isSquareRight and corner[2] == 2) then texture:SetTexture(white8)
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

-- isSquareLeft: square left corners, for the right part of a split button. isSquareRight: for the menu left of a page.
function Style.RoundedFill(frame, radius, layer, isSquareLeft, isSquareRight)
	return setmetatable({ frame = frame, radius = radius, layer = layer or "BACKGROUND", isShown = true, colorName = "white", alpha = 0,
		isSquareLeft = isSquareLeft, isSquareRight = isSquareRight }, roundedFill)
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

-- A notice is a small planner window: the window fill, its border and shadow, its content in cards.
Style.noticeWidth = 420
function Style.Notice(frame)
	Style.RoundedFill(frame, Style.radius.window):SetColor("window", 1)
	Style.RoundedBorder(frame, Style.radius.window, "white", 0.09)
	Style.Shadow(frame, nil, Style.radius.window)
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
	window.titleLine = Style.Hairline(window)
	window.titleLine:SetPoint("TOPLEFT", 0, -40)
	window.titleLine:SetPoint("TOPRIGHT", 0, -40)
	return window
end

-- The small uppercase caption above a group: gold in Fika Planner's tabs, colorName "faint" and semibold on the
-- settings pages.
function Style.Caption(parent, text, colorName)
	local caption = Style.Text(parent, Style.size.caption, colorName or "gold", colorName ~= nil)
	caption:SetText(text:upper())
	return caption
end

-- Every button is raised like the "Switch to better path" button, so it reads as a button and never as a status pill:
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
	-- Fika's popups and pages: a flat gold one, and a gold outline on a faint gold fill. Hover sets their fill.
	flat = { fill = "gold", hoverFill = "goldHover", text = "ink", isSemibold = true },
	outline = { fill = "gold", fillAlpha = 0.10, hoverAlpha = 0.18, text = "title", border = "gold", outline = 0.5 },
}

-- kind: "primary" (gold, one per view), "secondary" (raised steel), "quiet" (flat steel: row and card-foot buttons),
-- "buy", "warning" (amber), "flat" or "outline". height 24 makes the small one for a list row.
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
	-- An off button still shows its tooltip: it often says why it is off.
	if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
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
		button.edge:SetColorTexture(1, 1, 1, isFlat and 0 or look.edge or 0)
		button.border:SetColor(look.border or "ink", not isFlat and look.outline or 0)
		local labelColor = look.text
		if not isEnabled then
			button.pill:SetColor("white", 0.04)
			labelColor = "faint"
		elseif isActive then
			button.pill:SetColor("gold", isHovered and 0.32 or 0.24)
			labelColor = "goldHover"
		elseif look.top then
			button.pill:SetGradient(look.top, look.bottom)
		elseif isHovered and (look.hoverFill or look.hoverAlpha) then
			button.pill:SetColor(look.hoverFill or look.fill, look.hoverAlpha or 1)
		else
			button.pill:SetColor(look.fill, look.fillAlpha or 1)
		end
		-- Fika's flat and outline kinds show hover in their fill and have no wash.
		local hasWash = not isFlat and not (look.hoverFill or look.hoverAlpha) and (isPressed or isHovered)
		if hasWash then button.wash:SetColor(isPressed and "ink" or "white", isPressed and 0.18 or 0.10) end
		button.wash:SetShown(hasWash)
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

-- A 24 px chip. kind: "neutral", "green", "amber", "red", "gold", "locked", "vendor" or "disenchant". padding: the
-- room around the label, 16 by default.
local chipColors = {
	neutral = { "white", 0.05, "textDim" }, green = { "green", 0.12, "green" }, amber = { "amber", 0.12, "amber" },
	red = { "redHi", 0.16, "redHi" }, gold = { "gold", 0.14, "gold" },
	locked = { "white", 0.03, "faint" }, vendor = { "sellVendor", 0.14, "sellVendor" }, disenchant = { "sellDisenchant", 0.14, "sellDisenchant" },
}
function Style.Chip(parent, kind, padding)
	local chip = CreateFrame("Frame", nil, parent)
	chip:SetHeight(24)
	chip.pill = Style.Pill(chip, 24, "white", 0.05)
	chip.label = pillLabel(chip, Style.size.caption)
	chip.label:SetPoint("CENTER")
	function chip:Set(newKind, text)
		local chipColor = chipColors[newKind] or chipColors.neutral
		self.pill:SetColor(chipColor[1], chipColor[2])
		Style.SetTextColor(self.label, chipColor[3])
		self:SetWidth(fitLabel(self.label, text) + (padding or 16))
	end
	if kind then chip:Set(kind, "") end
	return chip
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

-- The Fika icon at the top left of a popup, iconSize wide in a 28 px button: a click opens Fika Planner, or the Fika
-- window while the planner is off, and closes the popup or makes it small: it would cover the window. A drag on it moves the
-- popup.
function Style.AppIconButton(popup, iconSize)
	local button = CreateFrame("Button", nil, popup)
	button:SetSize(28, 28)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetTexture(Style.appIcon)
	button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.icon:SetSize(iconSize, iconSize)
	button.icon:SetPoint("CENTER")
	Style.AddHighlight(button, 0.12)
	button:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(fika.OpenPlanner and "Fika Planner" or "Fika", 1, 1, 1)
		Style.ShowTooltip()
	end)
	button:HookScript("OnLeave", function() GameTooltip:Hide() end)
	button:SetScript("OnClick", function()
		if InCombatLockdown() then return end
		if popup.isSmall ~= nil then popup:MakeSmall() else popup:Hide() end
		if fika.OpenPlanner then fika.OpenPlanner() else fika.OpenWindow() end
	end)
	button:RegisterForDrag("LeftButton")
	button:SetScript("OnDragStart", function() popup:GetScript("OnDragStart")(popup) end)
	button:SetScript("OnDragStop", function() popup:GetScript("OnDragStop")(popup) end)
	return button
end

-- The top of a notice, 48 high: the Fika icon and its title. Returns the title.
function Style.NoticeHeader(notice, text)
	notice.appIcon = Style.AppIconButton(notice, 28)
	notice.appIcon:SetPoint("TOPLEFT", 16, -10)
	local title = Style.Text(notice, Style.size.body, "title", true)
	title:SetPoint("LEFT", notice.appIcon, "RIGHT", 8, 0)
	title:SetText(text or "")
	return title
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
		-- The offset of an earlier session, once: before the first height there is nothing to scroll.
		if self.savedScroll and height > 0 then
			self:SetVerticalScroll(self.savedScroll)
			self.savedScroll = nil
		end
		layout()
	end
	function area:ScrollTo(offset)
		self:SetVerticalScroll(math.max(0, math.min(scrollRange(), offset)))
		layout()
	end
	function area:ScrollToTop() self:ScrollTo(0) end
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

-- An on and off switch, gold while on. onToggle(isOn) gets the new state. size "small" (36 x 20, a light knob in both
-- states: the track says on or off) or "large" (Fika's page: 40 x 22, a dark knob on, a faint one off).
local switchLooks = {
	small = { width = 36, height = 20, knob = 14, offAlpha = 0.16, knobOn = "title", knobOff = "title" },
	large = { width = 40, height = 22, knob = 16, offAlpha = 0.12, knobOn = "ink", knobOff = "faint" },
}
function Style.Switch(parent, onToggle, size)
	local look = switchLooks[size or "small"]
	local switch = CreateFrame("Button", nil, parent)
	switch:SetSize(look.width, look.height)
	local track = Style.Pill(switch, look.height, "white", look.offAlpha)
	local knob = switch:CreateTexture(nil, "ARTWORK")
	knob:SetTexture(media .. "circle")
	knob:SetSize(look.knob, look.knob)
	function switch:SetOn(isOn)
		self.isOn = isOn and true or false
		track:SetColor(self.isOn and "gold" or "white", self.isOn and 1 or look.offAlpha)
		local rgb = color[self.isOn and look.knobOn or look.knobOff]
		knob:SetVertexColor(rgb[1], rgb[2], rgb[3])
		knob:ClearAllPoints()
		knob:SetPoint("LEFT", self.isOn and (look.width - look.knob - 3) or 3, 0)
	end
	switch:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		self:SetOn(not self.isOn)
		onToggle(self.isOn)
	end)
	switch:SetOn(false)
	return switch
end

-- Radio buttons for a saved value (a Segment switches views): a 16 px ring and its label per option, in columns
-- of equal width, 32 high per line. The whole cell is the click. The pick: a gold ring with a gold dot, its label
-- semibold. SetWidth lays it out; minWidth is the narrowest that cuts no label. Select and SetOff as on a Segment.
function Style.Radios(parent, labels, onSelect, columns)
	local group = CreateFrame("Frame", nil, parent)
	group.buttons, group.columns = {}, columns or 1
	local lineHeight, cellWidest = 32, 0
	local function paint(button, isHover)
		local isSelected = group.selected == button.index
		Style.SetGlyph(button.ring, "ring", isSelected and "gold" or isHover and "goldHover" or "faint")
		button.dot:SetShown(isSelected)
		button.label:SetFontObject(fontObject(Style.size.body, isSelected))
		Style.SetTextColor(button.label, isSelected and "title" or isHover and "text" or "textDim")
		-- Off: ring and label faint, no hover change.
		button:SetAlpha(button.offReason and not isSelected and 0.4 or 1)
	end
	for index, label in ipairs(labels) do
		local button = CreateFrame("Button", nil, group)
		button.index = index
		button.ring = Style.Glyph(button, "ring", 16, "faint")
		button.ring:SetPoint("LEFT")
		button.dot = button:CreateTexture(nil, "OVERLAY")
		button.dot:SetTexture(media .. "circle")
		button.dot:SetSize(8, 8)
		button.dot:SetPoint("CENTER", button.ring)
		local rgb = color.gold
		button.dot:SetVertexColor(rgb[1], rgb[2], rgb[3])
		button.label = Style.Text(button, Style.size.body, "textDim")
		button.label:SetPoint("LEFT", button.ring, "RIGHT", 8, 0)
		-- Measured semibold, so the pick keeps its width.
		button.label:SetFontObject(fontObject(Style.size.body, true))
		button.label:SetText(label)
		cellWidest = math.max(cellWidest, 16 + 8 + evenWidth(button.label:GetStringWidth()) + 12)
		button:SetScript("OnEnter", function()
			if button.offReason then
				GameTooltip:SetOwner(button, "ANCHOR_TOP")
				GameTooltip:SetText(button.offReason, 1, 1, 1, 1, true)
				Style.ShowTooltip()
			elseif group.selected ~= index then
				paint(button, true)
			end
		end)
		button:SetScript("OnLeave", function()
			if button.offReason then GameTooltip:Hide() else paint(button, false) end
		end)
		button:SetScript("OnClick", function()
			if group.selected == index or button.offReason then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			onSelect(index)
		end)
		group.buttons[index] = button
		paint(button, false)
	end
	group.minWidth = cellWidest * group.columns
	group:SetHeight(math.ceil(#labels / group.columns) * lineHeight)
	local setWidth = group.SetWidth
	function group:SetWidth(width)
		width = math.max(width, self.minWidth)
		setWidth(self, width)
		local cellWidth = math.floor(width / self.columns)
		for index, button in ipairs(self.buttons) do
			local column, line = (index - 1) % self.columns, math.floor((index - 1) / self.columns)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", column * cellWidth, -line * lineHeight)
			button:SetSize(cellWidth, lineHeight)
		end
	end
	group:SetWidth(group.minWidth)
	function group:Select(selectedIndex)
		self.selected = selectedIndex
		for _, button in ipairs(self.buttons) do paint(button, false) end
	end
	-- An option that cannot be picked now: faint, a click does nothing, its hover says why (nil: on again).
	function group:SetOff(index, reason)
		local button = self.buttons[index]
		if button.offReason == reason then return end
		button.offReason = reason
		-- Turned on or off under the mouse: its reason must not stay up.
		if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
		paint(button, false)
	end
	return group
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
			if not button.isLeftOut then
				local badgeWidth = button.badge and button.badge:IsShown() and (button.badge:GetWidth() + 6) or 0
				local width = button.labelWidth + 2 * padding + badgeWidth
				button.label:SetPoint("CENTER", -badgeWidth / 2, 0)
				button:SetSize(width, height - 2 * inset)
				button:SetPoint("LEFT", x, 0)
				x = x + width + (isTabBar and 0 or 2)
			end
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
		-- Measured bold, so the button keeps its width when it becomes the picked one.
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
			-- Measured bold again: at login the font file may not be loaded yet, which makes the button too narrow.
			button.label:SetFontObject(fontObject(labelSize, true))
			button.labelWidth = math.max(button.labelWidth, evenWidth(button.label:GetStringWidth()))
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
	-- An option that says nothing now goes, and the others close up.
	function segment:SetOptionShown(index, isShown)
		local button = self.buttons[index]
		if button.isLeftOut == not isShown then return end
		button.isLeftOut = not isShown
		button:SetShown(isShown)
		layout()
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

-- Settings pages: Fika's window shows them in its page area. A page
-- is a frame with its title, a hairline and a scroll area, built at its first show by build(page). The page lays out its
-- sections with Style.LayoutSettings, in two columns where they fit.
function Style.SettingsPage(titleText, build)
	local page = CreateFrame("Frame")
	page:Hide()
	page.name = titleText
	-- Where the title starts; the Fika window moves it clear of its menu button before the first show.
	page.titleX = 24
	page:SetScript("OnShow", function(self)
		if not self.area then
			self.title = Style.Text(self, Style.size.body, "title", true)
			self.title:SetPoint("TOPLEFT", self.titleX, -12)
			self.title:SetText(titleText)
			local line = Style.Hairline(self)
			line:SetPoint("TOPLEFT", 0, -40)
			line:SetPoint("TOPRIGHT", 0, -40)
			self.area = Style.ScrollArea(self)
			self.area:SetPoint("TOPLEFT", 24, -58)
			self.area:SetPoint("BOTTOMRIGHT", -36, 16)
			self.content = self.area.content
			self.area.savedScroll = self.savedScroll
			build(self)
		end
		if self.Render then self:Render() end
	end)
	return page
end

-- A group on a settings page: a gray caption (or none) over a card of rows. column: 1 or 2, the left or right column
-- while the page is wide enough, or "wide" for the whole width. isLined: a hairline between rows. Add(row, isChild)
-- adds a row; a child sits indented under the row before it.
function Style.SettingsSection(content, captionText, column, isLined)
	local section = { rows = {}, column = column or 1, isLined = isLined, lines = {} }
	if captionText then section.caption = Style.Caption(content, captionText, "faint") end
	section.card = Style.Card(content)
	function section:Add(row, isChild)
		row:SetParent(self.card)
		row.indent = isChild and 28 or 0
		self.rows[#self.rows + 1] = row
		return row
	end
	function section:SetShown(isShown)
		self.isHidden = not isShown
		self.card:SetShown(isShown)
		if self.caption then self.caption:SetShown(isShown) end
	end
	return section
end

-- Places the sections in order: down the left column, the column 2 ones down the right when the page is 620 wide or
-- more (else in one column), "wide" ones across both under everything before them. Each row gives its own height for
-- a width (row:Measure). Hidden rows and sections take no room.
function Style.LayoutSettings(page, sections)
	local width = page.area:GetWidth()
	if width < 100 then return end
	local isTwoColumns = width >= 620
	local columnWidth = isTwoColumns and math.floor((width - 24) / 2) or width
	local columnY = { 0, 0 }
	for _, section in ipairs(sections) do
		if not section.isHidden then
			local column, x, cardWidth = 1, 0, columnWidth
			if section.column == "wide" then
				columnY[1] = math.max(columnY[1], columnY[2])
				cardWidth = width
			elseif isTwoColumns and section.column == 2 then
				column, x = 2, columnWidth + 24
			end
			local y = columnY[column]
			-- A right column card beside a captioned one lines up with that card.
			if section.isBesideCaption and column == 2 then y = y + 28 end
			if section.caption then
				section.caption:ClearAllPoints()
				section.caption:SetPoint("TOPLEFT", x, -y)
				y = y + 28
			end
			local rowY, lineCount = 8, 0
			for _, row in ipairs(section.rows) do
				if row:IsShown() then
					if section.isLined and rowY > 8 then
						lineCount = lineCount + 1
						local line = section.lines[lineCount] or Style.Hairline(section.card)
						section.lines[lineCount] = line
						line:ClearAllPoints()
						line:SetPoint("TOPLEFT", 16 + row.indent, -rowY)
						line:SetPoint("TOPRIGHT", -16, -rowY)
						line:Show()
					end
					local rowWidth = cardWidth - 32 - row.indent
					local height = row:Measure(rowWidth, section.isLined)
					row:ClearAllPoints()
					row:SetPoint("TOPLEFT", 16 + row.indent, -rowY)
					row:SetSize(rowWidth, height)
					rowY = rowY + height
				end
			end
			for index = lineCount + 1, #section.lines do section.lines[index]:Hide() end
			section.card:ClearAllPoints()
			section.card:SetPoint("TOPLEFT", x, -y)
			section.card:SetSize(cardWidth, rowY + 8)
			columnY[column] = y + rowY + 8 + 24
			if section.column == "wide" then columnY[2] = columnY[1] end
		end
	end
	page.area:SetContentHeight(math.max(columnY[1], columnY[2], 24) - 24)
end

-- Rows for a section. Each has Measure(width), the height it needs at that width, and SetEnabled: off grays it while
-- its parent is off.
local function rowTooltip(frame, tooltip)
	if not tooltip then return end
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(tooltip, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A check box and its label, which toggles it too and wraps. iconTexture: an icon between them. row.right: room at the
-- right for the caller's own parts, rightWidth wide.
function Style.CheckRow(parent, label, onToggle, tooltip, iconTexture)
	local row = CreateFrame("Button", nil, parent)
	row.box = Style.Checkbox(row, onToggle)
	local labelX = 30
	if iconTexture then
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(24, 24)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.icon:SetTexture(iconTexture)
		labelX = 64
	end
	row.label = Style.Wrap(Style.Text(row, Style.size.body, "text"))
	row.label:SetText(label)
	row.rightWidth = 0
	row:SetScript("OnClick", function() if row.box:IsEnabled() then row.box:Click() end end)
	rowTooltip(row, tooltip)
	-- isRoomy: the taller rows of a lined card.
	function row:Measure(width, isRoomy)
		local padding = isRoomy and 13 or 7
		self.label:SetWidth(width - labelX - self.rightWidth)
		self.label:SetPoint("TOPLEFT", labelX, -padding)
		self.box:SetPoint("TOPLEFT", 0, -padding - 2)
		if self.icon then self.icon:SetPoint("TOPLEFT", 30, -padding + 1) end
		return math.max(22, math.ceil(self.label:GetStringHeight())) + 2 * padding
	end
	function row:SetChecked(isChecked) self.box:SetChecked(isChecked) end
	function row:SetEnabled(isEnabled)
		self.box:SetEnabled(isEnabled)
		Style.SetTextColor(self.label, isEnabled and "text" or "faint")
		if self.icon then self.icon:SetAlpha(isEnabled and 1 or 0.4) end
	end
	return row
end

-- A label left, its value right and a full-width slider under them. format(value) gives the value text; onChange(value)
-- runs on the player's own drags.
function Style.SliderRow(parent, label, minValue, maxValue, step, format, onChange)
	local row = CreateFrame("Frame", nil, parent)
	row.label = Style.Text(row, Style.size.body, "text")
	row.label:SetPoint("TOPLEFT", 0, -12)
	row.label:SetText(label)
	row.value = Style.Text(row, Style.size.body, "textDim")
	row.value:SetPoint("TOPRIGHT", 0, -12)
	row.slider = Style.Slider(row)
	row.slider:SetPoint("TOPLEFT", 0, -44)
	row.slider:SetPoint("TOPRIGHT", 0, -44)
	row.slider:SetMinMaxValues(minValue, maxValue)
	row.slider:SetValueStep(step)
	row.slider:EnableMouseWheel(false)
	local function show(value)
		row.value:SetText(format(value))
		row.slider.track:SetProgress((value - minValue) / (maxValue - minValue))
	end
	row.slider:SetScript("OnValueChanged", function(_, value, isUserInput)
		show(value)
		if isUserInput then onChange(value) end
	end)
	function row:SetValue(value)
		self.slider:SetValue(value)
		show(value)
	end
	function row:Measure() return 72 end
	function row:SetEnabled(isEnabled)
		self.slider:EnableMouse(isEnabled)
		self.slider:SetAlpha(isEnabled and 1 or 0.4)
		Style.SetTextColor(self.label, isEnabled and "text" or "faint")
		Style.SetTextColor(self.value, isEnabled and "textDim" or "faint")
	end
	return row
end

-- A label left and quiet buttons right, the first at the right edge. AddButton adds one left of the others.
function Style.ButtonRow(parent, label, buttonText, onClick, tooltip)
	local row = CreateFrame("Frame", nil, parent)
	row:EnableMouse(true)
	row.label = Style.Text(row, Style.size.body, "text")
	row.label:SetPoint("LEFT")
	row.label:SetText(label)
	row.buttons = {}
	function row:AddButton(text, onButtonClick)
		local button = Style.Button(self, text, "quiet", onButtonClick)
		local last = self.buttons[#self.buttons]
		if last then button:SetPoint("RIGHT", last, "LEFT", -8, 0) else button:SetPoint("RIGHT") end
		self.buttons[#self.buttons + 1] = button
		return button
	end
	row.button = row:AddButton(buttonText, onClick)
	rowTooltip(row, tooltip)
	function row:Measure() return 48 end
	function row:SetEnabled(isEnabled)
		for _, button in ipairs(self.buttons) do button:SetEnabled(isEnabled) end
		Style.SetTextColor(self.label, isEnabled and "text" or "faint")
	end
	return row
end

-- A label left and a Segment right: one choice of a few.
function Style.SegmentRow(parent, label, choices, onSelect)
	local row = CreateFrame("Frame", nil, parent)
	row.label = Style.Text(row, Style.size.body, "text")
	row.label:SetPoint("LEFT")
	row.label:SetText(label)
	row.segment = Style.Segment(row, choices, onSelect)
	row.segment:SetPoint("RIGHT")
	function row:Measure() return 52 end
	function row:SetEnabled(isEnabled)
		self.segment:SetAlpha(isEnabled and 1 or 0.4)
		for _, button in ipairs(self.segment.buttons) do button:EnableMouse(isEnabled) end
		Style.SetTextColor(self.label, isEnabled and "text" or "faint")
	end
	return row
end

-- A chip that turns something on or off: solid gold with dark text while on, a faint outline while off. SetLabel(text,
-- count) puts a lighter count after the text. iconTexture: a 20 px icon before the text.
function Style.ToggleChip(parent, onClick, iconTexture)
	local chip = CreateFrame("Button", nil, parent)
	chip:SetHeight(28)
	chip.fill = Style.RoundedFill(chip, Style.radius.control)
	chip.border = Style.RoundedBorder(chip, Style.radius.control)
	chip.label = pillLabel(chip, Style.size.caption + 1, "text")
	chip.count = pillLabel(chip, Style.size.caption + 1, "faint")
	if iconTexture then
		chip.icon = chip:CreateTexture(nil, "ARTWORK")
		chip.icon:SetSize(20, 20)
		chip.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		chip.icon:SetTexture(iconTexture)
		chip.icon:SetPoint("LEFT", 6, 0)
	end
	chip:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick(self)
	end)
	function chip:SetLabel(text, count)
		local labelWidth = fitLabel(self.label, text)
		local countWidth = count and fitLabel(self.count, tostring(count)) + 7 or 0
		self.count:SetShown(count ~= nil)
		local labelX = self.icon and 33 or 12
		self.label:ClearAllPoints()
		self.label:SetPoint("LEFT", labelX, 0)
		self.count:ClearAllPoints()
		self.count:SetPoint("LEFT", self.label, "RIGHT", 7, 0)
		self:SetWidth(labelWidth + countWidth + labelX + 12)
	end
	function chip:SetOn(isOn)
		self.isOn = isOn and true or false
		self.fill:SetColor(self.isOn and "gold" or "white", self.isOn and 1 or 0.05)
		self.border:SetColor(self.isOn and "gold" or "white", self.isOn and 1 or 0.16)
		Style.SetTextColor(self.label, self.isOn and "ink" or "text")
		Style.SetTextColor(self.count, self.isOn and "ink" or "faint")
		self.count:SetAlpha(self.isOn and 0.62 or 1)
	end
	chip:SetOn(false)
	return chip
end

-- Toggle chips that wrap, in groups: each group a line (or more) with its label in a column at the left. SetGroups
-- takes { { label = text or nil, iconAtlas = atlas or nil, chips = { chip, ... } }, ... }. labelWidth: that column, 80 by default.
function Style.ChipRow(parent, labelWidth)
	local row = CreateFrame("Frame", nil, parent)
	row.groups = {}
	row.groupLabels = {}
	row.groupIcons = {}
	row.labelWidth = labelWidth or 80
	function row:SetGroups(groups)
		self.groups = groups
		for index, group in ipairs(groups) do
			if group.label then
				local label = self.groupLabels[index] or Style.Text(self, Style.size.caption, "faint")
				self.groupLabels[index] = label
				label:SetText(group.label)
			end
			if group.iconAtlas then
				local icon = self.groupIcons[index] or self:CreateTexture(nil, "ARTWORK")
				self.groupIcons[index] = icon
				icon:SetSize(20, 20)
				icon:SetAtlas(group.iconAtlas)
			end
			for _, chip in ipairs(group.chips) do chip:SetParent(self) end
		end
	end
	function row:Measure(width)
		local hasLabels = self.groupLabels[1] ~= nil
		local left = hasLabels and self.labelWidth or 0
		local y = 4
		for index, group in ipairs(self.groups) do
			local label, icon = self.groupLabels[index], self.groupIcons[index]
			if icon then
				icon:ClearAllPoints()
				icon:SetPoint("TOPLEFT", 0, -y - 4)
			end
			if label then
				label:ClearAllPoints()
				label:SetPoint("TOPLEFT", icon and 28 or 0, -y - 6)
			end
			local x = left
			for _, chip in ipairs(group.chips) do
				if x > left and x + chip:GetWidth() > width then x, y = left, y + 28 + 6 end
				chip:ClearAllPoints()
				chip:SetPoint("TOPLEFT", x, -y)
				x = x + chip:GetWidth() + 6
			end
			y = y + 28 + 6
		end
		return y + 6
	end
	function row:SetEnabled(isEnabled)
		self:SetAlpha(isEnabled and 1 or 0.4)
		for _, group in ipairs(self.groups) do
			for _, chip in ipairs(group.chips) do chip:EnableMouse(isEnabled) end
		end
	end
	return row
end
