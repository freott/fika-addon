-- The bar: one row on screen with what waits for the player, the front of the stack of notices (NoticeStack.lua). Fika HUD
-- puts the next boss of a raid in it, with the items to use there (BiomeReminder.lua).
local _, fika = ...
local Style = fika.Style

-- PAD counts the 1 px border.
local PAD, GAP, BUTTON, PICTURE = 6, 6, 40, 36
-- How much bigger the bar stands while it asks for something right now.
local GROWTH = 1.3
local GOLD = Style.color.gold
local bar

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

-- The bar, made at the first call. SetButtons(buttons): what stands in it, from the left, each as wide as it is; the caller
-- hides what it takes out. SetCalling(isGold, isBig): gold while something waits to be used, bigger right before a pull.
function fika.Bar()
    if bar then return bar end
    bar = CreateFrame("Frame", "FikaBar", UIParent)
    bar:Hide()
    bar:SetFrameStrata("MEDIUM")
    bar:SetHeight(BUTTON + 2 * PAD)
    fika.AddNotice(bar, true)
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

    function bar:SetButtons(buttons)
        local x = PAD
        for _, button in ipairs(buttons) do
            button:ClearAllPoints()
            button:SetPoint("LEFT", bar, "LEFT", x, 0)
            button:Show()
            x = x + button:GetWidth() + GAP
        end
        bar:SetWidth(x - GAP + PAD)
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
-- SetName(text): nil for none. A drag on it moves the bar.
function fika.CreateBarButton(onClick)
    local button = CreateFrame("Button", nil, fika.Bar())
    button:SetHeight(BUTTON)
    Style.RoundedFill(button, Style.radius.control):SetColor("white", 0.08)
    Style.AddHighlight(button, 0.10)
    button.picture = button:CreateTexture(nil, "ARTWORK")
    button.picture:SetSize(PICTURE, PICTURE)
    button.picture:SetPoint("LEFT", 2, 0)
    button.label = Style.PillLabel(button, Style.size.body, "title", true)
    button.label:SetPoint("LEFT", 2 + PICTURE + 8, 0)
    function button:SetName(text)
        local labelWidth = Style.FitLabel(self.label, text or "")
        self:SetWidth(2 + PICTURE + (text and 8 + labelWidth + 12 or 2))
    end
    button:SetScript("OnClick", onClick)
    fika.DragNoticeBy(button, bar)
    return button
end
