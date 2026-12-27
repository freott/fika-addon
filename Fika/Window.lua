-- The Fika window (/fika): a sidebar with What's new and a row per installed addon of ours (its name and switch,
-- its pages under it) and the chosen page at the right. The other addons hand their pages over
-- with Fika.RegisterPage. Built at the first open.
local _, fika = ...
local Style = fika.Style
local WIDTH, HEIGHT, SIDEBAR, PAD, PAGE_ROW = 1000, 700, 280, 16, 36

local window, pageArea, closeButton, whatsNewRow, reloadButton, divider, showAtLogin
-- The last version seen before What's new showed in this opening of the window; nil until it shows. The versions after
-- it stay marked new until the window closes: drawing the page again changes nothing.
local seenBefore
local addonRows = {}
-- Folder to its pages, in the order they came: { name, frame }.
local pagesByFolder = {}
-- The page shown: What's new, or one of the registered ones.
local shownPage
local whatsNewPage

-- An addon's page in the window, under its row, in the order they come.
function fika.RegisterPage(folder, name, frame)
    local pages = pagesByFolder[folder] or {}
    pagesByFolder[folder] = pages
    pages[#pages + 1] = { folder = folder, name = name, frame = frame }
    frame:Hide()
    if fika.RefreshWindow then fika.RefreshWindow() end
end

-- Installed, on for this character, loaded now. nil when it is not installed.
local function stateOf(folder)
    local name, _, _, _, reason = C_AddOns.GetAddOnInfo(folder)
    if not name or reason == "MISSING" then return nil end
    return C_AddOns.GetAddOnEnableState(folder, UnitGUID("player")) > 0, C_AddOns.IsAddOnLoaded(folder) and true or false
end
fika.AddonState = stateOf

local render

local function showPage(page)
    if shownPage and shownPage ~= page then shownPage.frame:Hide() end
    shownPage = page
    page.frame:SetParent(pageArea)
    page.frame:ClearAllPoints()
    page.frame:SetAllPoints(pageArea)
    -- A page already shown draws again: OpenWindow asked for it while the window was open.
    if page.frame:IsShown() and page.frame.Render then page.frame:Render() end
    page.frame:Show()
    closeButton:SetFrameLevel(page.frame:GetFrameLevel() + 20)
    render()
end

-- A row in the sidebar that opens a page: its name, lit while its page shows.
local function createPageRow(parent, text, page, labelX)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(PAGE_ROW)
    row.fill = Style.RoundedFill(row, Style.radius.control)
    row.label = Style.Text(row, Style.size.body, "textDim")
    row.label:SetPoint("LEFT", labelX, 0)
    row.label:SetText(text)
    row.page = page
    function row:Paint()
        local isShown = shownPage == self.page
        self.fill:SetColor("white", isShown and 0.10 or self.isHovered and 0.03 or 0)
        Style.SetTextColor(self.label, (isShown or self.isHovered) and "text" or "textDim")
    end
    row:SetScript("OnEnter", function(self) self.isHovered = true self:Paint() end)
    row:SetScript("OnLeave", function(self) self.isHovered = false self:Paint() end)
    row:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        showPage(self.page)
    end)
    return row
end

local function setAddonOn(folder, isOn)
    if isOn then C_AddOns.EnableAddOn(folder) else C_AddOns.DisableAddOn(folder) end
    render()
end

local function createAddonRow(sidebar, addon)
    local row = CreateFrame("Frame", nil, sidebar)
    row.addon = addon
    row.switch = Style.Switch(row, function(isOn) setAddonOn(addon.folder, isOn) end, "large")
    row.switch:SetPoint("RIGHT", -8, 0)
    if addon.folder == "FikaPlanner" then
        -- The planner stands under the window: the window closes first.
        row.openButton = Style.Button(row, "Open", "outline", function()
            fika.CloseWindow()
            fika.OpenPlanner()
        end, nil, 28)
        row.openButton:SetPoint("RIGHT", row.switch, "LEFT", -10, 0)
    end
    row.name = Style.Text(row, Style.size.body, "text", true)
    row.name:SetPoint("LEFT", 8, 0)
    row.name:SetText(addon.name)
    row.pending = Style.Text(sidebar, Style.size.body, "amber")
    row.pageRows = {}
    return row
end

local function createWindow()
    window = CreateFrame("Frame", "FikaWindow", UIParent)
    window:SetSize(WIDTH, HEIGHT)
    window:SetFrameStrata("HIGH")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Style.SnapWindow(self, true)
    end)
    -- Alt-Z also fires OnHide, with the window still shown: only a close ends the opening.
    window:SetScript("OnHide", function(self) if not self:IsShown() then seenBefore = nil end end)
    -- Escape closes it.
    tinsert(UISpecialFrames, "FikaWindow")
    window:Hide()
    -- The sidebar is the window fill under a dark wash; the page area covers the rest in the window color.
    Style.RoundedFill(window, Style.radius.window):SetColor("window", 1)
    Style.RoundedFill(window, Style.radius.window, "BORDER"):SetColor("ink", 0.35)
    Style.RoundedBorder(window, Style.radius.window, "white", 0.09)
    Style.Shadow(window, 32, Style.radius.window)

    local sidebar = CreateFrame("Frame", nil, window)
    sidebar:SetPoint("TOPLEFT")
    sidebar:SetPoint("BOTTOMLEFT")
    sidebar:SetWidth(SIDEBAR)
    pageArea = CreateFrame("Frame", nil, window)
    pageArea:SetPoint("TOPLEFT", SIDEBAR, 0)
    pageArea:SetPoint("BOTTOMRIGHT")
    Style.RoundedFill(pageArea, Style.radius.window, nil, true):SetColor("window", 1)
    local sideLine = Style.Fill(window, "ARTWORK", "white", 0.07)
    sideLine:SetWidth(Style.PixelSize())
    sideLine:SetPoint("TOPLEFT", SIDEBAR, 0)
    sideLine:SetPoint("BOTTOMLEFT", SIDEBAR, 0)

    local appIcon = sidebar:CreateTexture(nil, "ARTWORK")
    appIcon:SetTexture(Style.appIcon)
    appIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    appIcon:SetSize(28, 28)
    appIcon:SetPoint("TOPLEFT", PAD + 8, -18)
    local appName = Style.Text(sidebar, Style.size.heading, "title", true)
    appName:SetPoint("LEFT", appIcon, "RIGHT", 16, 0)
    appName:SetText("Fika")

    whatsNewRow = createPageRow(sidebar, "What's new", whatsNewPage, 52)
    whatsNewRow:SetPoint("TOPLEFT", PAD, -64)
    whatsNewRow:SetPoint("TOPRIGHT", -PAD, -64)
    local glyph = Style.Glyph(whatsNewRow, "info", 16, "textDim")
    glyph:SetPoint("LEFT", 14, 0)
    whatsNewRow.dot = whatsNewRow:CreateTexture(nil, "ARTWORK")
    whatsNewRow.dot:SetTexture(Style.media .. "circle")
    whatsNewRow.dot:SetSize(8, 8)
    whatsNewRow.dot:SetVertexColor(unpack(Style.color.gold))
    whatsNewRow.dot:SetPoint("LEFT", whatsNewRow.label, "RIGHT", 10, 0)
    divider = Style.Hairline(sidebar)
    divider:SetPoint("TOPLEFT", PAD + 8, -64 - PAGE_ROW - 12)
    divider:SetPoint("TOPRIGHT", -PAD - 8, -64 - PAGE_ROW - 12)

    for _, addon in ipairs(fika.addons) do addonRows[#addonRows + 1] = createAddonRow(sidebar, addon) end

    reloadButton = Style.Button(sidebar, "Reload", "flat", function() ReloadUI() end, nil, 40)
    reloadButton:SetPoint("BOTTOMLEFT", PAD, PAD)
    reloadButton:SetPoint("BOTTOMRIGHT", -PAD, PAD)

    closeButton = Style.GlyphButton(window, "close", function() window:Hide() end)
    closeButton:SetPoint("TOPRIGHT", -18, -18)
end

-- The sidebar from the addons' states: an addon that is off has a dim name, one whose switch differs from what is loaded shows
-- "Off after reload" (or On) instead of its pages, and Reload shows while any does.
render = function()
    if not window then return end
    whatsNewRow:Paint()
    whatsNewRow.dot:SetShown(fika.HasUnreadPatchNotes())
    local y, changes = 64 + PAGE_ROW + 24, 0
    local isShownPageListed = shownPage == whatsNewPage
    for _, row in ipairs(addonRows) do
        local isOn, isLoaded = stateOf(row.addon.folder)
        row:SetShown(isOn ~= nil)
        row.pending:Hide()
        local pageRowCount = 0
        if isOn ~= nil then
            local isChanged = isOn ~= isLoaded
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", PAD, -y)
            row:SetPoint("TOPRIGHT", -PAD, -y)
            row:SetHeight(40)
            row.switch:SetOn(isOn)
            Style.SetTextColor(row.name, isOn and "text" or "faint")
            if row.openButton then
                row.openButton:SetShown(isLoaded and fika.OpenPlanner ~= nil)
                row.name:SetPoint("RIGHT", row.openButton:IsShown() and row.openButton or row.switch, "LEFT", -10, 0)
            else
                row.name:SetPoint("RIGHT", row.switch, "LEFT", -10, 0)
            end
            y = y + 40
            if isChanged then
                changes = changes + 1
                row.pending:SetText(isOn and "On after reload" or "Off after reload")
                row.pending:ClearAllPoints()
                row.pending:SetPoint("TOPLEFT", PAD + 24, -y - 4)
                row.pending:Show()
                y = y + 32
            elseif isLoaded then
                for index, page in ipairs(pagesByFolder[row.addon.folder] or {}) do
                    local pageRow = row.pageRows[index]
                    if not pageRow then
                        pageRow = createPageRow(row:GetParent(), page.name, page, 24)
                        row.pageRows[index] = pageRow
                    end
                    pageRow.page = page
                    pageRow:ClearAllPoints()
                    pageRow:SetPoint("TOPLEFT", PAD, -y)
                    pageRow:SetPoint("TOPRIGHT", -PAD, -y)
                    pageRow:Show()
                    pageRow:Paint()
                    isShownPageListed = isShownPageListed or shownPage == page
                    y = y + PAGE_ROW
                    pageRowCount = index
                end
            end
            y = y + 16
        end
        for index = pageRowCount + 1, #row.pageRows do row.pageRows[index]:Hide() end
    end
    reloadButton:SetShown(changes > 0)
    reloadButton:SetLabel("Reload")
    -- A page whose addon no longer lists it: What's new instead.
    if shownPage and not isShownPageListed then showPage(whatsNewPage) end
end
-- The sidebar again, and What's new's check box: the popup changes both.
fika.OnSeenChanged(function() if window and window:IsShown() then render() end end)
fika.RefreshWindow = function()
    if not (window and window:IsShown()) then return end
    render()
    if showAtLogin then showAtLogin:SetChecked(FikaDB.showWhatsNewOnUpdate) end
end

-- What's new as a page: the "Show what's new after an update" check box, then a card per release.
local whatsNewPools = {}
whatsNewPage = { name = "What's new", frame = Style.SettingsPage("What's new", function(page)
    showAtLogin = Style.CheckRow(page.content, "Show what's new after an update", function(isChecked) fika.SetShowWhatsNewOnUpdate(isChecked) end)
    showAtLogin:SetPoint("TOPLEFT")
    page.cards = CreateFrame("Frame", nil, page.content)
    page.cards:SetPoint("TOPLEFT", 0, -52)
    page.area:HookScript("OnSizeChanged", function() if page:IsVisible() then page:Render() end end)
    page.Render = function(self)
        local width = self.area:GetWidth()
        -- Not laid out yet: OnSizeChanged draws it.
        if width < 100 then return end
        showAtLogin:SetSize(width, showAtLogin:Measure(width))
        showAtLogin:SetChecked(FikaDB.showWhatsNewOnUpdate)
        local notes = fika.patchNotes or {}
        if not seenBefore then
            seenBefore = FikaDB.lastSeenVersion
            self.area:ScrollToTop()
        end
        self.cards:SetSize(width, 1)
        local height = fika.RenderReleaseCards(self.cards, whatsNewPools, notes, seenBefore, width)
        self.area:SetContentHeight(52 + height)
        -- Showing them marks them seen.
        if notes[1] then FikaDB.lastSeenVersion = notes[1].version end
        fika.NotifySeenChanged()
        render()
    end
end) }
pagesByFolder.Fika = { whatsNewPage }

-- /fika and the Open Fika button. folder and pageName open that page; without them What's new while it has
-- unread notes, else the page shown last, else the first page of the first addon.
function fika.OpenWindow(folder, pageName)
    if not window then createWindow() end
    local page = shownPage
    if folder then
        for _, candidate in ipairs(pagesByFolder[folder] or {}) do
            if candidate.name == pageName then page = candidate end
        end
    elseif fika.HasUnreadPatchNotes() then
        page = whatsNewPage
    end
    if not page then
        for _, addon in ipairs(fika.addons) do
            local isOn, isLoaded = stateOf(addon.folder)
            local pages = pagesByFolder[addon.folder]
            if not page and isOn and isLoaded and pages and pages[1] then page = pages[1] end
        end
    end
    window:SetScale(Style.PixelScale() * Style.WindowScale())
    if not window:IsShown() then
        -- The page shown last draws once, in showPage, not also when the window shows.
        if shownPage then shownPage.frame:Hide() end
        window:ClearAllPoints()
        window:SetPoint("CENTER")
    end
    -- The login popup stands on top of the window and shows the same notes.
    if FikaWhatsNew then FikaWhatsNew:Hide() end
    window:Show()
    Style.SnapWindow(window, true)
    showPage(page or whatsNewPage)
end

function fika.ToggleWindow()
    if window and window:IsShown() then window:Hide() else fika.OpenWindow() end
end

-- The mug in Fika Planner's title bar: closes the window only when What's new shows, else goes there.
function fika.ToggleWhatsNew()
    if window and window:IsShown() and shownPage == whatsNewPage then window:Hide() else fika.OpenWindow("Fika", whatsNewPage.name) end
end

function fika.CloseWindow()
    if window then window:Hide() end
end
