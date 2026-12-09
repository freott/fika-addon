-- The look shared by the What's new popup and the settings page: Fika Planner's colors, rounded fills, cards, check box
-- and buttons. Font: Noto Sans.
local _, fika = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local MEDIA = "Interface\\AddOns\\Fika\\media\\"
local style = {}
fika.style = style

style.color = {
    window = { 0.137, 0.141, 0.157 },
    card = { 0.204, 0.208, 0.227 },
    input = { 0.102, 0.106, 0.118 },
    text = { 0.949, 0.949, 0.949 },
    textDim = { 0.706, 0.718, 0.745 },
    faint = { 0.647, 0.663, 0.698 },
    title = { 0.949, 0.918, 0.847 },
    gold = { 0.831, 0.690, 0.420 },
    goldHover = { 0.890, 0.769, 0.529 },
    amber = { 0.949, 0.757, 0.306 },
    green = { 0.290, 0.871, 0.502 },
    vendor = { 0.788, 0.635, 0.494 },
    ink = { 0.067, 0.071, 0.078 },
    white = { 1, 1, 1 },
}
local color = style.color

-- kind: the chip of an addon or state. Each is a text color and a faint fill of it.
local chipKinds = {
    neutral = { { 1, 1, 1 }, 0.05, "textDim" }, gold = { color.gold, 0.14, "gold" }, vendor = { color.vendor, 0.14, "vendor" },
    green = { color.green, 0.12, "green" }, amber = { color.amber, 0.12, "amber" },
}

-- Noto Sans, also for Fika HUD and Fika Tweaks. Other locales get the game's font so text never shows as boxes.
local latinLocales = { enUS = true, enGB = true, deDE = true, frFR = true, esES = true, esMX = true, ptBR = true, itIT = true }
if latinLocales[GetLocale()] then fika.fontFiles = { regular = MEDIA .. "notosans.ttf", semibold = MEDIA .. "notosanssb.ttf" } end

local fonts = {}
function style.Font(size, colorName, isSemibold)
    local key = size .. colorName .. (isSemibold and "Semibold" or "")
    if not fonts[key] then
        local font = CreateFont("FikaFont" .. key)
        local file = STANDARD_TEXT_FONT
        if fika.fontFiles then file = isSemibold and fika.fontFiles.semibold or fika.fontFiles.regular end
        font:SetFont(file, size, "")
        font:SetShadowOffset(0, 0)
        local textColor = color[colorName]
        font:SetTextColor(textColor[1], textColor[2], textColor[3])
        fonts[key] = font
    end
    return fonts[key]
end

function style.Text(parent, size, colorName, isSemibold)
    local text = parent:CreateFontString(nil, "OVERLAY")
    text:SetFontObject(style.Font(size, colorName, isSemibold))
    text:SetJustifyH("LEFT")
    return text
end

function style.Wrap(text)
    text:SetWordWrap(true)
    text:SetNonSpaceWrap(true)
    return text
end

-- Like Fika Planner's: 1 unit is 1.1 screen pixels, times its window scale when it has one.
function style.PixelScale()
    local _, screenHeight = GetPhysicalScreenSize()
    local windowScale = ForeverPlannerDB and ForeverPlannerDB.settings and ForeverPlannerDB.settings.windowScale or 1
    return 1.1 * 768 / (screenHeight > 0 and screenHeight or 1080) / UIParent:GetEffectiveScale() * windowScale
end

-- Puts a frame on UIParent on whole screen pixels: its top left corner, anchored to UIParent's bottom left.
function style.SnapToPixel(frame)
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then return end
    local _, screenHeight = GetPhysicalScreenSize()
    local pixelsPerUnit = frame:GetScale() * UIParent:GetEffectiveScale() * (screenHeight > 0 and screenHeight or 1080) / 768
    local function snap(length) return math.floor(length * pixelsPerUnit + 0.5) / pixelsPerUnit end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", snap(left), snap(top))
end

function style.Hairline(parent, alpha)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetTexture(WHITE)
    line:SetVertexColor(1, 1, 1, alpha or 0.07)
    line:SetHeight(1)
    return line
end

-- A fill with round corners: the corners are quarters of the pill caps, three strips fill the rest.
local corners = { { "TOPLEFT", "capL", 0, 0.5 }, { "BOTTOMLEFT", "capL", 0.5, 1 }, { "TOPRIGHT", "capR", 0, 0.5 }, { "BOTTOMRIGHT", "capR", 0.5, 1 } }
function style.RoundedFill(frame, radius, colorName, alpha, layer)
    local parts = {}
    for _, corner in ipairs(corners) do
        local texture = frame:CreateTexture(nil, layer or "BACKGROUND")
        texture:SetTexture(MEDIA .. corner[2])
        texture:SetTexCoord(0, 1, corner[3], corner[4])
        texture:SetSize(radius, radius)
        texture:SetPoint(corner[1])
        parts[#parts + 1] = texture
    end
    for _, band in ipairs({ { "TOPLEFT", radius, 0, "BOTTOMRIGHT", "TOPRIGHT", -radius, -radius }, { "TOPLEFT", 0, -radius, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, radius },
        { "BOTTOMLEFT", radius, 0, "TOPRIGHT", "BOTTOMRIGHT", -radius, radius } }) do
        local texture = frame:CreateTexture(nil, layer or "BACKGROUND")
        texture:SetTexture(WHITE)
        texture:SetPoint(band[1], band[2], band[3])
        texture:SetPoint(band[4], frame, band[5], band[6], band[7])
        parts[#parts + 1] = texture
    end
    local fill = { parts = parts }
    function fill:SetColor(newColorName, newAlpha)
        local rgb = color[newColorName]
        for _, texture in ipairs(self.parts) do texture:SetVertexColor(rgb[1], rgb[2], rgb[3], newAlpha) end
    end
    fill:SetColor(colorName, alpha)
    return fill
end

-- A 1 px outline with round corners (media/corner<radius>) around a RoundedFill of the same radius.
local cornerCoords = { TOPLEFT = { 0, 1, 0, 1 }, TOPRIGHT = { 1, 0, 0, 1 }, BOTTOMLEFT = { 0, 1, 1, 0 }, BOTTOMRIGHT = { 1, 0, 1, 0 } }
function style.RoundedBorder(frame, radius, colorName, alpha)
    local parts = {}
    for corner, coords in pairs(cornerCoords) do
        local texture = frame:CreateTexture(nil, "BORDER")
        texture:SetTexture(MEDIA .. "corner" .. radius)
        texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        texture:SetSize(radius, radius)
        texture:SetPoint(corner)
        parts[#parts + 1] = texture
    end
    for _, edge in ipairs({ { "TOPLEFT", radius, 0, "TOPRIGHT", -radius, 0, true }, { "BOTTOMLEFT", radius, 0, "BOTTOMRIGHT", -radius, 0, true },
        { "TOPLEFT", 0, -radius, "BOTTOMLEFT", 0, radius }, { "TOPRIGHT", 0, -radius, "BOTTOMRIGHT", 0, radius } }) do
        local texture = frame:CreateTexture(nil, "BORDER")
        texture:SetTexture(WHITE)
        texture:SetPoint(edge[1], edge[2], edge[3])
        texture:SetPoint(edge[4], edge[5], edge[6])
        if edge[7] then texture:SetHeight(1) else texture:SetWidth(1) end
        parts[#parts + 1] = texture
    end
    local border = { parts = parts }
    function border:SetColor(newColorName, newAlpha)
        local rgb = color[newColorName]
        for _, texture in ipairs(self.parts) do texture:SetVertexColor(rgb[1], rgb[2], rgb[3], newAlpha) end
    end
    border:SetColor(colorName or "white", alpha or 0.08)
    return border
end

-- A soft shadow outside a frame (media/shadow, spread px wide); radius fills the frame's square corners under its round fill.
function style.Shadow(frame, spread, radius)
    local function part(point, x, y, width, height, left, right, top, bottom)
        local texture = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        texture:SetTexture(MEDIA .. "shadow")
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
    part("TOPLEFT", 0, spread, nil, spread, 1, 1, 0, 1):SetPoint("TOPRIGHT", 0, spread)
    part("BOTTOMLEFT", 0, -spread, nil, spread, 1, 1, 1, 0):SetPoint("BOTTOMRIGHT", 0, -spread)
    part("TOPLEFT", -spread, 0, spread, nil, 0, 1, 1, 1):SetPoint("BOTTOMLEFT", -spread, 0)
    part("TOPRIGHT", spread, 0, spread, nil, 1, 0, 1, 1):SetPoint("BOTTOMRIGHT", spread, 0)
    for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do part(corner, 0, 0, radius, radius, 1, 1, 1, 1) end
end

-- A card: the card fill with round corners and a white 10% border.
function style.Card(parent)
    local card = CreateFrame("Frame", nil, parent)
    style.RoundedFill(card, 8, "card", 1)
    style.RoundedBorder(card, 8, "white", 0.10)
    return card
end

-- A rounded bar: two half-circle caps and a flat middle.
function style.Pill(frame, height, rgb, alpha)
    local parts = {}
    for index, name in ipairs({ "capL", "capR" }) do
        local cap = frame:CreateTexture(nil, "ARTWORK")
        cap:SetTexture(MEDIA .. name)
        cap:SetWidth(height / 2)
        cap:SetPoint(index == 1 and "TOPLEFT" or "TOPRIGHT")
        cap:SetPoint(index == 1 and "BOTTOMLEFT" or "BOTTOMRIGHT")
        parts[index] = cap
    end
    local middle = frame:CreateTexture(nil, "ARTWORK")
    middle:SetTexture(WHITE)
    middle:SetPoint("TOPLEFT", parts[1], "TOPRIGHT")
    middle:SetPoint("BOTTOMRIGHT", parts[2], "BOTTOMLEFT")
    parts[3] = middle
    local pill = { parts = parts }
    function pill:SetColor(r, g, b, a)
        for _, texture in ipairs(self.parts) do texture:SetVertexColor(r, g, b, a) end
    end
    pill:SetColor(rgb[1], rgb[2], rgb[3], alpha)
    return pill
end

-- A 24 px chip with a label.
function style.Chip(parent)
    local chip = CreateFrame("Frame", nil, parent)
    chip:SetHeight(24)
    chip.fill = style.Pill(chip, 24, { 1, 1, 1 }, 0.05)
    chip.label = chip:CreateFontString(nil, "OVERLAY")
    chip.label:SetPoint("CENTER")
    function chip:Set(kind, label)
        local chipKind = chipKinds[kind] or chipKinds.neutral
        self.fill:SetColor(chipKind[1][1], chipKind[1][2], chipKind[1][3], chipKind[2])
        self.label:SetFontObject(style.Font(14, chipKind[3]))
        self.label:SetText(label)
        self:SetWidth(2 * math.ceil(self.label:GetStringWidth() / 2) + 20)
    end
    return chip
end

-- kind: "primary" (gold fill, dark semibold label, 40 high) or "secondary" (gold outline on a faint gold fill, 32 high).
function style.Button(parent, label, kind, onClick)
    local button = CreateFrame("Button", nil, parent)
    local isPrimary = kind == "primary"
    local fill = style.RoundedFill(button, 6, "gold", isPrimary and 1 or 0.10)
    if not isPrimary then style.RoundedBorder(button, 6, "gold", 0.5) end
    button.label = button:CreateFontString(nil, "OVERLAY")
    button.label:SetFontObject(style.Font(16, isPrimary and "ink" or "title", isPrimary))
    button.label:SetPoint("CENTER")
    button:SetScript("OnEnter", function() fill:SetColor(isPrimary and "goldHover" or "gold", isPrimary and 1 or 0.18) end)
    button:SetScript("OnLeave", function() fill:SetColor("gold", isPrimary and 1 or 0.10) end)
    function button:SetLabel(text)
        self.label:SetText(text)
        self:SetSize(2 * math.ceil(self.label:GetStringWidth() / 2) + 32, isPrimary and 40 or 32)
    end
    button:SetLabel(label)
    button:SetScript("OnClick", onClick)
    return button
end

-- A 28 px button with a 16 px glyph (media/glyphs), dim until hovered.
function style.GlyphButton(parent, glyphName, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(28, 28)
    local hover = style.RoundedFill(button, 6, "white", 0, "HIGHLIGHT")
    hover:SetColor("white", 0.06)
    local glyph = button:CreateTexture(nil, "ARTWORK")
    glyph:SetTexture(MEDIA .. "glyphs\\" .. glyphName)
    glyph:SetSize(16, 16)
    glyph:SetPoint("CENTER")
    local function tint(colorName) glyph:SetVertexColor(color[colorName][1], color[colorName][2], color[colorName][3]) end
    tint("textDim")
    button:SetScript("OnEnter", function() tint("text") end)
    button:SetScript("OnLeave", function() tint("textDim") end)
    button:SetScript("OnClick", onClick)
    return button
end

-- An 18 px check box: dark with a gray border, gold with a dark check when on. onToggle(isChecked) runs after a click.
function style.Checkbox(parent, onToggle)
    local box = CreateFrame("Button", nil, parent)
    box:SetSize(18, 18)
    local fill = style.RoundedFill(box, 4, "input", 1)
    local border = style.RoundedBorder(box, 4, "white", 0.28)
    local check = box:CreateTexture(nil, "ARTWORK")
    check:SetTexture(MEDIA .. "glyphs\\check")
    check:SetSize(14, 14)
    check:SetPoint("CENTER")
    check:SetVertexColor(color.ink[1], color.ink[2], color.ink[3])
    function box:SetChecked(isChecked)
        self.isChecked = isChecked and true or false
        fill:SetColor(self.isChecked and "gold" or "input", 1)
        border:SetColor(self.isChecked and "gold" or "white", self.isChecked and 1 or 0.28)
        check:SetShown(self.isChecked)
    end
    function box:GetChecked() return self.isChecked end
    box:SetScript("OnEnter", function(self) if not self.isChecked then border:SetColor("white", 0.45) end end)
    box:SetScript("OnLeave", function(self) if not self.isChecked then border:SetColor("white", 0.28) end end)
    box:SetScript("OnClick", function(self)
        self:SetChecked(not self.isChecked)
        onToggle(self.isChecked)
    end)
    box:SetChecked(false)
    return box
end

-- A 40 x 22 switch: gold with a dark knob at the right when on, dark with a gray knob at the left when off.
function style.Switch(parent, onClick)
    local switch = CreateFrame("Button", nil, parent)
    switch:SetSize(40, 22)
    switch.track = style.Pill(switch, 22, color.gold, 1)
    switch.knob = CreateFrame("Frame", nil, switch)
    switch.knob:SetSize(16, 16)
    switch.knobFill = style.Pill(switch.knob, 16, color.ink, 1)
    function switch:SetOn(isOn)
        self.isOn = isOn
        if isOn then
            self.track:SetColor(color.gold[1], color.gold[2], color.gold[3], 1)
            self.knobFill:SetColor(color.ink[1], color.ink[2], color.ink[3], 1)
        else
            self.track:SetColor(1, 1, 1, 0.12)
            self.knobFill:SetColor(color.faint[1], color.faint[2], color.faint[3], 1)
        end
        self.knob:ClearAllPoints()
        self.knob:SetPoint(isOn and "RIGHT" or "LEFT", isOn and -3 or 3, 0)
    end
    switch:SetScript("OnClick", function(self) onClick(not self.isOn) end)
    return switch
end

-- A scroll area with a slim thumb, shown only when the content is taller. Lay out into area.content, then SetContentHeight.
function style.ScrollArea(parent)
    local area = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, area)
    content:SetSize(1, 1)
    area:SetScrollChild(content)
    area.content = content
    area:EnableMouseWheel(true)
    local track = parent:CreateTexture(nil, "ARTWORK")
    track:SetColorTexture(1, 1, 1, 0.05)
    track:SetWidth(2)
    track:SetPoint("TOPLEFT", area, "TOPRIGHT", 7, 0)
    track:SetPoint("BOTTOMLEFT", area, "BOTTOMRIGHT", 7, 0)
    local thumb = parent:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(1, 1, 1, 0.22)
    thumb:SetWidth(4)
    local contentHeight = 0
    local function scrollRange() return math.max(0, contentHeight - area:GetHeight()) end
    local function layout()
        local range, viewHeight = scrollRange(), area:GetHeight()
        if area:GetVerticalScroll() > range then area:SetVerticalScroll(range) end
        track:SetShown(range > 0)
        thumb:SetShown(range > 0)
        if range <= 0 then return end
        local thumbHeight = math.max(24, viewHeight * viewHeight / contentHeight)
        thumb:SetHeight(thumbHeight)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, -area:GetVerticalScroll() / range * (viewHeight - thumbHeight))
    end
    area:SetScript("OnMouseWheel", function(self, delta)
        self:SetVerticalScroll(math.max(0, math.min(scrollRange(), self:GetVerticalScroll() - delta * 48)))
        layout()
    end)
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
