-- What's new: the release notes of the last versions (Data/PatchNotes.lua). The Fika window's page (Window.lua) shows
-- them all; after an update the popup here shows the new ones at login, unless the player turned it off
-- (FikaDB.showWhatsNewOnUpdate). What was seen is account-wide (FikaDB.lastSeenVersion).
local _, fika = ...
local Style = fika.Style
local popup
local width, maxHeight, titleHeight, footerHeight, gap = 520, 680, 40, 64, 16
-- Long words break too. Lines are 1 unit: the popup's scale changes with the planner's Scale between shows.
local function wrap(text, lineSpacing)
    Style.Wrap(text, nil, lineSpacing):SetNonSpaceWrap(true)
    return text
end
local function hairline(parent, alpha)
    local line = Style.Hairline(parent, alpha)
    line:SetHeight(1)
    return line
end
local monthNames = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

-- "27 Nov" from a "YYYY-MM-DD" date.
local function dayText(isoDate)
    local month, day = isoDate:match("^%d+-(%d+)-(%d+)")
    if not month then return isoDate end
    return tonumber(day) .. " " .. monthNames[tonumber(month)]
end

-- Frames for the rows, made once per host (the popup, the window's page) and filled again on each show: one list per
-- kind, hidden when not used.
local function take(pools, kind, create)
    local pool = pools[kind] or { used = 0 }
    pools[kind] = pool
    pool.used = pool.used + 1
    local item = pool[pool.used]
    if not item then
        item = create()
        pool[pool.used] = item
    end
    item:ClearAllPoints()
    item:Show()
    return item
end

-- Each release as a card in content, cardWidth wide. newSince: the last version seen before this show. The releases
-- after it have a gold frame under "2 NEW", the others follow under "EARLIER"; false marks none. Returns the height.
function fika.RenderReleaseCards(content, pools, releases, newSince, cardWidth)
    for _, pool in pairs(pools) do
        for index = 1, pool.used do pool[index]:Hide() end
        pool.used = 0
    end
    local textWidth = cardWidth - 2 * gap
    local newCount = 0
    for _, release in ipairs(releases) do
        if newSince ~= false and fika.IsNewerVersion(release.version, newSince) then newCount = newCount + 1 end
    end
    local y = 0
    local function placeCaption(kind, text, colorName)
        local caption = take(pools, kind, function() return Style.Caption(content, text, colorName) end)
        caption:SetText(text)
        caption:SetPoint("TOPLEFT", 0, y)
        y = y - 18 - 8
    end
    if newCount > 0 then placeCaption("newCaption", newCount .. " NEW", "gold") end
    for releaseIndex, release in ipairs(releases) do
        if newCount > 0 and releaseIndex == newCount + 1 then
            y = y - 24
            placeCaption("earlierCaption", "EARLIER", "faint")
        elseif releaseIndex > 1 then
            y = y - gap
        end
        local isNew = releaseIndex <= newCount
        local card = take(pools, "card", function() return Style.Card(content) end)
        card.border:SetColor(isNew and "gold" or "white", isNew and 0.55 or 0.10)
        card:SetPoint("TOPLEFT", 0, y)
        card:SetWidth(cardWidth)
        local function place(kind, create, point, x, cardY)
            local item = take(pools, kind, create)
            item:SetParent(card)
            item:SetPoint(point, x, cardY)
            return item
        end
        local version = place("version", function() return Style.Text(content, 18, "title", true) end, "TOPLEFT", gap, -gap)
        version:SetText(release.version)
        local date = place("date", function() return Style.Text(content, 14, "textDim") end, "TOPRIGHT", -gap, -gap - 2)
        date:SetText(dayText(release.date))
        local cardY = -gap - 24 - 12
        for entryIndex, entry in ipairs(release.entries) do
            if entryIndex > 1 then
                local line = place("line", function() return hairline(content, 0.14) end, "TOPLEFT", gap, cardY - 16)
                line:SetPoint("TOPRIGHT", card, "TOPRIGHT", -gap, cardY - 16)
                cardY = cardY - 33
            end
            local author = place("author", function() return Style.Text(content, 14, "textDim") end, "TOPRIGHT", -gap, cardY - 1)
            author:SetText(entry.author)
            local title = place("title", function() return wrap(Style.Text(content, 16, "text"), 0) end, "TOPLEFT", gap, cardY)
            title:SetWidth(textWidth - 100)
            title:SetText(entry.title)
            cardY = cardY - math.max(20, title:GetStringHeight()) - 6
            -- The chips wrap to a new line when the next one does not fit.
            local x = 0
            for _, addonName in ipairs(entry.addons) do
                local chip = take(pools, "addonChip", function() return Style.Chip(content, nil, 20) end)
                chip:SetParent(card)
                chip:Set(fika.chipKinds[addonName] or "neutral", addonName)
                if x > 0 and x + chip:GetWidth() > textWidth then
                    x = 0
                    cardY = cardY - 24 - 6
                end
                chip:SetPoint("TOPLEFT", gap + x, cardY)
                x = x + chip:GetWidth() + 6
            end
            cardY = cardY - 24 - 8
            if entry.text ~= "" then
                local text = place("text", function() return wrap(Style.Text(content, 16, "textDim")) end, "TOPLEFT", gap, cardY)
                text:SetWidth(textWidth)
                text:SetText(entry.text)
                -- Before its font has loaded a text measures 0 high; one line keeps the card from closing over it.
                cardY = cardY - math.max(20, text:GetStringHeight())
            end
        end
        local cardHeight = -cardY + gap
        card:SetHeight(cardHeight)
        y = y - cardHeight
    end
    return -y
end

local popupPools = {}
local function render(releases)
    -- Every version in the popup is new, so none is marked.
    local contentHeight = fika.RenderReleaseCards(popup.scroll.content, popupPools, releases, false, width - 2 * gap - 14)
    popup:SetHeight(math.min(maxHeight, titleHeight + gap + contentHeight + gap + footerHeight))
    popup.scroll:SetContentHeight(contentHeight)
    popup.scroll:ScrollToTop()
end

local function createPopup()
    popup = CreateFrame("Frame", "FikaWhatsNew", UIParent)
    popup:SetSize(width, maxHeight)
    popup:SetFrameStrata("DIALOG")
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    popup:SetMovable(true)
    popup:RegisterForDrag("LeftButton")
    popup:SetScript("OnDragStart", popup.StartMoving)
    popup:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Style.SnapWindow(self, true)
    end)
    Style.RoundedFill(popup, 10):SetColor("window", 1)
    Style.RoundedBorder(popup, 10, "white", 0.09)
    Style.Shadow(popup, 24, 10)
    -- Escape closes it.
    tinsert(UISpecialFrames, "FikaWhatsNew")
    popup:Hide()

    local appIcon = popup:CreateTexture(nil, "ARTWORK")
    appIcon:SetTexture(Style.appIcon)
    appIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    appIcon:SetSize(20, 20)
    appIcon:SetPoint("TOPLEFT", gap, -10)
    local title = Style.Text(popup, 16, "title", true)
    title:SetPoint("LEFT", appIcon, "RIGHT", 8, 0)
    title:SetText("Fika")
    local viewName = Style.Text(popup, 16, "textDim")
    viewName:SetPoint("LEFT", title, "RIGHT", 8, 0)
    viewName:SetText("What's new")
    local closeButton = Style.GlyphButton(popup, "close", function() popup:Hide() end)
    closeButton:SetPoint("TOPRIGHT", -6, -6)
    local titleLine = hairline(popup)
    titleLine:SetPoint("TOPLEFT", 0, -titleHeight)
    titleLine:SetPoint("TOPRIGHT", 0, -titleHeight)

    popup.scroll = Style.ScrollArea(popup)
    popup.scroll:SetPoint("TOPLEFT", gap, -titleHeight - gap)
    popup.scroll:SetPoint("BOTTOMRIGHT", -gap - 14, footerHeight + gap)

    local footerLine = hairline(popup)
    footerLine:SetPoint("BOTTOMLEFT", 0, footerHeight)
    footerLine:SetPoint("BOTTOMRIGHT", 0, footerHeight)
    popup.showAtLogin = Style.Checkbox(popup, function(isChecked) fika.SetShowWhatsNewOnUpdate(isChecked) end)
    popup.showAtLogin:SetPoint("BOTTOMLEFT", gap, 23)
    local label = Style.Text(popup, 16, "text")
    label:SetPoint("LEFT", popup.showAtLogin, "RIGHT", 10, 0)
    label:SetText("Show at login after an update")
    Style.Button(popup, "Got it", "flat", function() popup:Hide() end, nil, 40):SetPoint("BOTTOMRIGHT", -gap, 12)
end

function fika.SetShowWhatsNewOnUpdate(isOn)
    FikaDB.showWhatsNewOnUpdate = isOn
    if popup then popup.showAtLogin:SetChecked(isOn) end
    if fika.RefreshWindow then fika.RefreshWindow() end
end

-- The popup at login, with only the versions the player has not seen. It marks them all as seen.
function fika.ShowWhatsNew()
    local notes = fika.patchNotes or {}
    local releases = {}
    for _, release in ipairs(notes) do
        if fika.IsNewerVersion(release.version, FikaDB.lastSeenVersion) then releases[#releases + 1] = release end
    end
    -- No notes to show: no popup, and nothing is marked seen.
    if #releases == 0 then return end
    if not popup then createPopup() end
    FikaDB.lastSeenVersion = notes[1].version
    popup.showAtLogin:SetChecked(FikaDB.showWhatsNewOnUpdate)
    -- The planner's scale, so the popup matches its window; the corner sits on a whole pixel.
    popup:SetScale(Style.PixelScale() * Style.WindowScale())
    popup:ClearAllPoints()
    popup:SetPoint("TOP", UIParent, "TOP", 0, -120 / popup:GetScale())
    render(releases)
    popup:Show()
    Style.SnapWindow(popup, true)
    fika.NotifySeenChanged()
end

function fika.IsWhatsNewShown() return popup ~= nil and popup:IsShown() end
