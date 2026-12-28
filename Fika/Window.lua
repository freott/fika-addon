-- The Fika window (/fika, /fp): the menu, with What's new and a row per installed addon of ours (its name and switch,
-- its pages under it), and the chosen page right of it. Fika Planner's window is that window: the planner is one of the
-- pages, and the menu folds out left of it with the button in its title bar. With the planner off, Fika makes its own
-- window, where the menu always shows. The other addons hand their pages over with Fika.RegisterPage.
local _, fika = ...
local Style = fika.Style
local WIDTH, HEIGHT, MENU_WIDTH, PAD, PAGE_ROW, MENU_TOP = 1000, 740, 280, 16, 36, 8
-- Where the addon rows start: under What's new, Edit mode and a hairline.
local LIST_TOP = MENU_TOP + PAGE_ROW + 8 + PAGE_ROW + 22

fika.menuWidth = MENU_WIDTH
local window, menu, pageArea, closeButton, whatsNewRow, reloadButton, divider, showAtLogin
-- Set while Fika Planner is loaded: Build() and Open() of its window, and once it is built its parts
-- (fika.AttachPlannerWindow), its page and the menu button.
local planner, plannerParts, plannerPage, menuButton
local addonRows = {}
-- Folder to its pages, in the order they came: { name, frame }.
local pagesByFolder = {}
-- The page shown: the planner, What's new, or one of the registered ones.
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
    local frame = page.frame
    if page ~= plannerPage then
        -- The login popup would stand on top of the page; its notes are on What's new.
        if FikaWhatsNew then FikaWhatsNew:Hide() end
        frame.titleX = menuButton and 54 or 24
        frame:SetParent(pageArea)
        frame:ClearAllPoints()
        frame:SetAllPoints(pageArea)
        -- A page already shown draws again: OpenWindow asked for it while the window was open.
        if frame:IsShown() and frame.Render then frame:Render() end
    end
    frame:Show()
    closeButton:SetFrameLevel(frame:GetFrameLevel() + 20)
    if menuButton then menuButton:SetFrameLevel(frame:GetFrameLevel() + 20) end
    render()
end

-- A click on the row shows row.page; the row is lit while that page shows.
local function makePageButton(row)
    row.fill = Style.RoundedFill(row, Style.radius.control)
    function row:PaintFill() self.fill:SetColor("white", shownPage == self.page and 0.15 or self.isHovered and 0.03 or 0) end
    row:SetScript("OnEnter", function(self) self.isHovered = true self:Paint() end)
    row:SetScript("OnLeave", function(self) self.isHovered = false self:Paint() end)
    row:SetScript("OnClick", function(self)
        if shownPage == self.page then return end
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        showPage(self.page)
    end)
end

-- A row in the menu that opens a page: its name, lit while its page shows.
local function createPageRow(parent, text, page, labelX)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(PAGE_ROW)
    row.label = Style.Text(row, Style.size.body, "textDim")
    row.label:SetPoint("LEFT", labelX, 0)
    row.label:SetText(text)
    row.page = page
    makePageButton(row)
    function row:Paint()
        self:PaintFill()
        Style.SetTextColor(self.label, (shownPage == self.page or self.isHovered) and "text" or "textDim")
    end
    return row
end

local function setAddonOn(folder, isOn)
    if isOn then C_AddOns.EnableAddOn(folder) else C_AddOns.DisableAddOn(folder) end
    render()
end

local function createAddonRow(addon)
    local isPlannerRow = plannerPage ~= nil and addon.folder == plannerPage.folder
    local row = CreateFrame(isPlannerRow and "Button" or "Frame", nil, menu)
    row.addon = addon
    row.switch = Style.Switch(row, function(isOn) setAddonOn(addon.folder, isOn) end, "large")
    row.switch:SetPoint("RIGHT", -8, 0)
    row.name = Style.Text(row, Style.size.body, "text", true)
    row.name:SetPoint("LEFT", 8, 0)
    row.name:SetPoint("RIGHT", row.switch, "LEFT", -10, 0)
    row.name:SetText(addon.name)
    row.pending = Style.Text(menu, Style.size.body, "amber")
    row.pageRows = {}
    -- The planner's row goes to the planner.
    if isPlannerRow then
        row.page = plannerPage
        makePageButton(row)
        row.Paint = row.PaintFill
    end
    return row
end

-- The menu, on parent's right edge: the window fill under a dark wash, a line on its right.
local function createMenu(parent)
    menu = CreateFrame("Frame", nil, parent)
    menu:SetPoint("TOPRIGHT")
    menu:SetPoint("BOTTOMRIGHT")
    menu:SetWidth(MENU_WIDTH)
    Style.RoundedFill(menu, Style.radius.window, nil, nil, true):SetColor("ink", 0.35)
    local sideLine = Style.Fill(menu, "ARTWORK", "white", 0.07)
    sideLine:SetWidth(Style.PixelSize())
    sideLine:SetPoint("TOPRIGHT")
    sideLine:SetPoint("BOTTOMRIGHT")

    whatsNewRow = createPageRow(menu, "What's new", whatsNewPage, 40)
    whatsNewRow:SetPoint("TOPLEFT", PAD, -MENU_TOP)
    whatsNewRow:SetPoint("TOPRIGHT", -PAD, -MENU_TOP)
    local glyph = Style.Glyph(whatsNewRow, "info", 16, "textDim")
    glyph:SetPoint("LEFT", 8, 0)
    local editModeButton = Style.Button(menu, "Edit mode", "outline", function() fika.StartEditMode() end, nil, PAGE_ROW)
    -- Without Fika HUD there is nothing to place.
    editModeButton:SetEnabled(fika.HasMovables())
    editModeButton:SetPoint("TOPLEFT", PAD, -MENU_TOP - PAGE_ROW - 8)
    editModeButton:SetPoint("TOPRIGHT", -PAD, -MENU_TOP - PAGE_ROW - 8)
    divider = Style.Hairline(menu)
    divider:SetPoint("TOPLEFT", PAD + 8, 12 - LIST_TOP)
    divider:SetPoint("TOPRIGHT", -PAD - 8, 12 - LIST_TOP)

    for _, addon in ipairs(fika.addons) do addonRows[#addonRows + 1] = createAddonRow(addon) end

    reloadButton = Style.Button(menu, "Reload", "flat", function() ReloadUI() end, nil, 40)
    reloadButton:SetPoint("BOTTOMLEFT", PAD, PAD)
    reloadButton:SetPoint("BOTTOMRIGHT", -PAD, PAD)
end

-- Edit mode puts its boxes under the window while it is open.
local function tellEditMode()
    window:HookScript("OnShow", fika.NoteWindowShown)
    window:HookScript("OnHide", fika.NoteWindowShown)
end

-- Fika's own window, while the planner is off: the menu and the page beside it.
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
    -- Escape closes it.
    tinsert(UISpecialFrames, "FikaWindow")
    window:Hide()
    Style.RoundedFill(window, Style.radius.window):SetColor("window", 1)
    Style.RoundedBorder(window, Style.radius.window, "white", 0.09)
    Style.Shadow(window, 32, Style.radius.window)

    local menuArea = CreateFrame("Frame", nil, window)
    menuArea:SetPoint("TOPLEFT")
    menuArea:SetPoint("BOTTOMLEFT")
    menuArea:SetWidth(MENU_WIDTH)
    createMenu(menuArea)
    pageArea = CreateFrame("Frame", nil, window)
    pageArea:SetPoint("TOPLEFT", MENU_WIDTH, 0)
    pageArea:SetPoint("BOTTOMRIGHT")

    closeButton = Style.GlyphButton(window, "close", function() window:Hide() end)
    closeButton:SetPoint("TOPRIGHT", -6, -6)
    tellEditMode()
end

-- Folds the menu out left of the planner's window or in again. The choice stays, also after a reload.
local function setMenuOpen(isOpen, isAnimated)
    FikaDB.isMenuOpen = isOpen
    if isOpen and not menu then createMenu(plannerParts.menuArea) end
    menuButton.lit:SetColor("white", isOpen and 0.20 or 0)
    plannerParts.SetMenuShown(isOpen, isAnimated)
    render()
end

function fika.ToggleMenu()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    setMenuOpen(not FikaDB.isMenuOpen, true)
end

-- Fika Planner, at login: Build() makes its window (once), Open() shows it at its own place.
function fika.RegisterPlanner(plannerWindow)
    planner = plannerWindow
    fika.OpenPlanner = function() fika.OpenPage(plannerPage) end
end

-- The planner's window, just built. parts: frame (the window), content (the planner in it, hidden: showPage shows it),
-- menuArea (where the menu goes, left of content), menuButton and SetMenuShown(isShown, isAnimated).
function fika.AttachPlannerWindow(parts)
    plannerParts = parts
    window, closeButton = parts.frame, parts.frame.closeButton
    tellEditMode()
    plannerPage = { folder = "FikaPlanner", name = "Planner", frame = parts.content }
    pageArea = CreateFrame("Frame", nil, window)
    pageArea:SetAllPoints(parts.content)
    menuButton = parts.menuButton
    menuButton.lit = Style.RoundedFill(menuButton, Style.radius.control)
    if FikaDB.isMenuOpen then setMenuOpen(true) end
end

-- The menu from the addons' states: an addon that is off has a dim name, one whose switch differs from what is loaded shows
-- "Off after reload" (or On) instead of its pages, and Reload shows while any does.
render = function()
    if not menu then return end
    whatsNewRow:Paint()
    local y, changes = LIST_TOP, 0
    local isShownPageListed = shownPage == whatsNewPage or shownPage == plannerPage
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
            if row.Paint then row:Paint() end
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
                        pageRow = createPageRow(menu, page.name, page, 24)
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
-- The menu again, and What's new's check box: the popup changes it.
fika.RefreshWindow = function()
    if not (window and window:IsShown()) then return end
    render()
    if showAtLogin then showAtLogin:SetChecked(FikaDB.showWhatsNewOnUpdate) end
end

-- What's new as a page: the "Show what's new after an update" check box, then a card per release.
local whatsNewPools = {}
whatsNewPage = { folder = "Fika", name = "What's new", frame = Style.SettingsPage("What's new", function(page)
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
        self.cards:SetSize(width, 1)
        local height = fika.RenderReleaseCards(self.cards, whatsNewPools, notes, width)
        self.area:SetContentHeight(52 + height)
        -- Showing them marks them seen.
        if notes[1] then FikaDB.lastSeenVersion = notes[1].version end
    end
end) }
pagesByFolder.Fika = { whatsNewPage }

local function findPage(folder, pageName)
    if plannerPage and folder == plannerPage.folder and pageName == plannerPage.name then return plannerPage end
    local found
    for _, page in ipairs(pagesByFolder[folder] or {}) do
        if page.name == pageName then found = page end
    end
    return found
end

local function newestVersion() return fika.patchNotes and fika.patchNotes[1] and fika.patchNotes[1].version end

-- At logout and reload: the page shown last and how far it was scrolled. Within a session the frames keep both.
function fika.SaveWindowPlace()
    if not shownPage then return end
    local area = shownPage.frame.area
    FikaDB.lastPage = { folder = shownPage.folder, page = shownPage.name, scroll = area and area:GetVerticalScroll() or 0,
        newestVersion = newestVersion() }
end

-- The page of the session before, its scroll place set for its first draw. New release notes start at the top.
local function pageOfLastSession()
    local place = FikaDB.lastPage
    local page = place and findPage(place.folder, place.page)
    if page and not (page == whatsNewPage and place.newestVersion ~= newestVersion()) then
        page.frame.savedScroll = place.scroll
    end
    return page
end

-- Builds the window: the planner's, or Fika's own while the planner is off.
local function ensureWindow()
    if window then return end
    if planner then planner.Build() else createWindow() end
end

-- Opens the window on a page of findPage, or goes there. Without one (the planner before its window is built): the planner.
function fika.OpenPage(page)
    ensureWindow()
    page = page or plannerPage
    if not window:IsShown() then
        -- The page shown last draws once, in showPage, not also when the window shows.
        if shownPage then shownPage.frame:Hide() end
        if planner then
            planner.Open()
        else
            window:SetScale(Style.PixelScale() * Style.WindowScale())
            window:ClearAllPoints()
            window:SetPoint("CENTER")
            window:Show()
            Style.SnapWindow(window, true)
        end
    else
        window:Raise()
    end
    if page ~= plannerPage or shownPage ~= page or not page.frame:IsShown() then showPage(page) end
end

-- The planner is the page, also while the window is closed: it shows with the window.
function fika.ShowPlannerPage()
    ensureWindow()
    showPage(plannerPage)
end

-- /fika, /fp and the Open Fika button. folder and pageName open that page, with the menu beside it; without them the
-- page shown last, as it was left, else the planner, or What's new while the planner is off.
function fika.OpenWindow(folder, pageName)
    ensureWindow()
    local namedPage = folder and findPage(folder, pageName)
    if namedPage and menuButton and not FikaDB.isMenuOpen then setMenuOpen(true, window:IsShown()) end
    fika.OpenPage(namedPage or shownPage or pageOfLastSession() or plannerPage or whatsNewPage)
end

function fika.ToggleWindow()
    if window and window:IsShown() then window:Hide() else fika.OpenWindow() end
end

function fika.IsWindowShown() return window ~= nil and window:IsShown() end

function fika.RaiseWindow() window:Raise() end

-- Returns true when it was open.
function fika.CloseWindow()
    if not (window and window:IsShown()) then return false end
    window:Hide()
    return true
end
