-- The bar: one row on screen with what waits for the player, the front of the stack of notices (NoticeStack.lua). Fika HUD
-- puts the next boss of a raid in it, with the items to use there (BiomeReminder.lua). After those stands a button for every
-- pop-up that was made small.
local _, fika = ...
local Style = fika.Style

-- PAD counts the 1 px border.
local PAD, GAP, BUTTON, FACE, ICON = 6, 6, 40, 36, 28
local HIDE_BUTTON = 22
-- How much bigger the bar stands while it asks for something right now.
local GROWTH = 1.3
local GOLD = Style.color.gold
local bar
local raidButtons = {}
-- Every pop-up that can be small, in the order they were made: its button keeps its place in the bar.
local barNotices = {}

-- Shows or hides a frame with item buttons, which the game lets no addon do in a fight: a state driver hides it there.
-- Out of combat only.
function fika.SetShownOutOfCombat(frame, isShown)
    if isShown == (frame.hasVisibilityDriver or false) then return end
    frame.hasVisibilityDriver = isShown
    if isShown then
        RegisterStateDriver(frame, "visibility", "[combat] hide; show")
        frame:Show()
    else
        UnregisterStateDriver(frame, "visibility")
        frame:Hide()
    end
end

-- Heard only while a pop-up that was made small or went in a fight waits for its end.
local events = CreateFrame("Frame")

local function placeButtons()
    if InCombatLockdown() then
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    events:UnregisterEvent("PLAYER_REGEN_ENABLED")
    local x = PAD
    local function place(button)
        button:ClearAllPoints()
        button:SetPoint("LEFT", bar, "LEFT", x, 0)
        button:Show()
        x = x + button:GetWidth() + GAP
    end
    for _, button in ipairs(raidButtons) do place(button) end
    for _, notice in ipairs(barNotices) do
        if notice.isSmall then
            fika.Bar()
            place(notice:BarButton())
        elseif notice.barButton then
            notice.barButton:Hide()
        end
    end
    if not bar then return end
    if x > PAD then bar:SetWidth(x - GAP + PAD) end
    fika.SetShownOutOfCombat(bar, x > PAD)
end

events:SetScript("OnEvent", placeButtons)

-- One that goes by itself waits for the mouse to leave the bar, so a click never lands on the button after it.
local isPlaceWaiting = false
local function placeButtonsWhenMouseLeft()
    if isPlaceWaiting then return end
    if not (bar and bar:IsVisible() and bar:IsMouseOver()) then return placeButtons() end
    isPlaceWaiting = true
    C_Timer.After(0.5, function()
        isPlaceWaiting = false
        placeButtonsWhenMouseLeft()
    end)
end

-- The bar, made at the first call. It shows while something stands in it. SetRaidButtons(buttons): what the raid has in it,
-- from the left, each as wide as it is; {} for nothing. SetCalling(isGold, isBig): gold while something waits to be used,
-- bigger right before a pull. Out of combat only.
function fika.Bar()
    if bar then return bar end
    bar = CreateFrame("Frame", "FikaBar", UIParent)
    bar:Hide()
    bar:SetFrameStrata("MEDIUM")
    bar:SetHeight(BUTTON + 2 * PAD)
    fika.AddNotice(bar, 1)
    Style.RoundedFill(bar, Style.radius.window):SetColor("window", 1)
    local border = Style.RoundedBorder(bar, Style.radius.window, "white", 0.14)
    local shadow = Style.Shadow(bar, 24, Style.radius.window)
    -- The second pixel of the gold border: a gold fill behind the bar.
    local ring = CreateFrame("Frame", nil, bar)
    ring:SetFrameLevel(math.max(0, bar:GetFrameLevel() - 1))
    ring:SetPoint("TOPLEFT", -1, 1)
    ring:SetPoint("BOTTOMRIGHT", 1, -1)
    Style.RoundedFill(ring, Style.radius.window):SetColor("gold", 1)
    ring:Hide()

    function bar:SetRaidButtons(buttons)
        for _, button in ipairs(raidButtons) do
            if not tContains(buttons, button) then button:Hide() end
        end
        raidButtons = buttons
        placeButtons()
    end

    function bar:SetCalling(isGold, isBig)
        bar.isGold = isGold
        border:SetColor(isGold and "gold" or "white", isGold and 1 or 0.14)
        ring:SetShown(isGold)
        for _, texture in ipairs(shadow) do
            if isGold then texture:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.45) else texture:SetVertexColor(0, 0, 0, 0.5) end
        end
        local growth = isBig and GROWTH or nil
        if bar.growth == growth then return end
        bar.growth = growth
        fika.RestackNotices()
    end
    return bar
end

-- A button of the bar: a picture (button.picture, the caller sets its texture) and a name, or the picture alone.
-- SetName(text): nil for none. A drag on it moves the bar. isIcon: the picture is an icon, smaller than a face.
function fika.CreateBarButton(onClick, isIcon)
    local pictureSize = isIcon and ICON or FACE
    local inset = (BUTTON - pictureSize) / 2
    local button = CreateFrame("Button", nil, fika.Bar())
    button:SetHeight(BUTTON)
    Style.RoundedFill(button, Style.radius.control):SetColor("white", 0.08)
    Style.AddHighlight(button, 0.10)
    button.picture = button:CreateTexture(nil, "ARTWORK")
    button.picture:SetSize(pictureSize, pictureSize)
    button.picture:SetPoint("LEFT", inset, 0)
    button.label = Style.PillLabel(button, Style.size.body, "title", true)
    button.label:SetPoint("LEFT", inset + pictureSize + 8, 0)
    function button:SetName(text)
        local labelWidth = Style.FitLabel(self.label, text or "")
        self:SetWidth(inset + pictureSize + (text and 8 + labelWidth + 12 or inset))
    end
    button:SetScript("OnClick", onClick)
    fika.DragNoticeBy(button, bar)
    return button
end

local HIDE_TEXT = "Hide until there is something new"

local function addTooltip(button, text)
    button:HookScript("OnEnter", function()
        GameTooltip:SetOwner(button, "ANCHOR_TOP")
        GameTooltip:SetText(text, 1, 1, 1)
        Style.ShowTooltip()
    end)
    local function hideTooltip() if GameTooltip:GetOwner() == button then GameTooltip:Hide() end end
    button:HookScript("OnLeave", hideTooltip)
    button:HookScript("OnHide", hideTooltip)
end

-- The X on the corner of a pop-up's button, only while the mouse is on them.
local function createHideButton(button, onClick)
    local hideButton = CreateFrame("Button", nil, button)
    hideButton:SetSize(HIDE_BUTTON, HIDE_BUTTON)
    hideButton:SetPoint("TOPRIGHT", 7, 9)
    hideButton:SetFrameLevel(button:GetFrameLevel() + 5)
    hideButton:Hide()
    -- A light edge around the fill.
    Style.Pill(hideButton, HIDE_BUTTON, "faint", 1)
    local fill = CreateFrame("Frame", nil, hideButton)
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    Style.Pill(fill, HIDE_BUTTON - 2, "timelineRaised", 1)
    Style.Glyph(fill, "close", 12, "text"):SetPoint("CENTER")
    local function hideWhenLeft()
        if not button:IsMouseOver() and not hideButton:IsMouseOver() then hideButton:Hide() end
    end
    addTooltip(hideButton, HIDE_TEXT)
    hideButton:HookScript("OnLeave", hideWhenLeft)
    hideButton:SetScript("OnClick", onClick)
    button:HookScript("OnEnter", function() hideButton:Show() end)
    button:HookScript("OnLeave", hideWhenLeft)
    button:HookScript("OnHide", function() hideButton:Hide() end)
    return hideButton
end

-- Gives a notice a minus and an X at its top right. The minus makes it small: a button with this name in the bar, and a click
-- on that opens it. The X, there and on that button, hides it until there is something new.
-- Called after fika.AddNotice. onOpen(): fills and shows it; when it does not show, there is nothing left and the button goes.
-- onHide(): an X was clicked, called before the notice goes. The notice gets:
-- MakeSmall(), Dismiss() (it is no longer true: closed and out of the bar), SetBarPicture(texture) for its button, and
-- SetCloseOnly(isCloseOnly): no minus, with nothing left to come back to.
function fika.AddToBar(notice, name, onOpen, onHide)
    barNotices[#barNotices + 1] = notice
    notice.isSmall = false
    local function hideUntilNew()
        if onHide then onHide() end
        notice:Dismiss()
    end
    function notice:MakeSmall()
        if self.isCloseOnly then return self:Dismiss() end
        self:Hide()
        self.isSmall = true
        placeButtons()
    end
    function notice:Dismiss()
        self:Hide()
        if not self.isSmall then return end
        self.isSmall = false
        placeButtonsWhenMouseLeft()
    end
    function notice:SetBarPicture(texture)
        self.barPicture = texture
        if self.barButton then self.barButton.picture:SetTexture(texture) end
    end
    function notice:BarButton()
        if not self.barButton then
            self.barButton = fika.CreateBarButton(function()
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                onOpen()
                if notice:IsShown() then return end
                notice:Dismiss()
                placeButtons()
            end, true)
            self.barButton.hideButton = createHideButton(self.barButton, function()
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                hideUntilNew()
                placeButtons()
            end)
            self.barButton.picture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            self.barButton.picture:SetTexture(self.barPicture)
        end
        self.barButton:SetName(name)
        return self.barButton
    end
    notice:HookScript("OnShow", function(self)
        if not self.isSmall then return end
        self.isSmall = false
        placeButtons()
    end)
    notice.close = Style.GlyphButton(notice, "close", hideUntilNew)
    notice.close:SetPoint("TOPRIGHT", -10, -10)
    addTooltip(notice.close, HIDE_TEXT)
    notice.minus = Style.GlyphButton(notice, "minus", function() notice:MakeSmall() end)
    addTooltip(notice.minus, "Make small")
    notice.minus:SetPoint("RIGHT", notice.close, "LEFT", -4, 0)
    function notice:SetCloseOnly(isCloseOnly)
        self.isCloseOnly = isCloseOnly
        self.minus:SetShown(not isCloseOnly)
    end
end
