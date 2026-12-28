-- Edit mode: every part on screen the player can place, each in a box to drag, with Save and Exit in a small panel. The
-- other addons hand their parts over with Fika.RegisterMovable. A drag is written to the saved data at once, so the part's
-- own code places it; leaving without Save (or a logout) writes the old place back. Out of combat only: most parts hold
-- secure buttons. A fight hides the boxes, and they come back after it.
local _, fika = ...
local Style = fika.Style
local PADDING, LABEL_HEIGHT, LABEL_GAP, PREVIEW_GAP = 8, 32, 4, 8

local movables = {}
local panel, prompt, escapeCatcher
local isEditing, isWindowOpenedAfter, draggedMovable = false, false, nil
-- Movable to its place when edit mode started, false for the default one.
local savedPlaces = {}
local events = CreateFrame("Frame")

-- name: on its label. folder, pageName: its page in the Fika window. isOn(): it can show at all. readPlace(): the saved
-- place, nil for the default one. writePlace(place): saves it and puts the part there, in a fight after it.
-- placeOf(frame): a new place table from where the frame is. startEditing(): shows and places the part, returns its
-- frame. stopEditing(), optional. previewIcons(): examples and their size while the part itself is empty, else nil.
function fika.RegisterMovable(movable)
    movables[#movables + 1] = movable
end

local function isChanged(movable)
    local before, now = savedPlaces[movable], movable.readPlace()
    if before == nil then return false end
    if not (before and now) then return (before and true or false) ~= (now and true or false) end
    for key, value in pairs(before) do
        if now[key] ~= value then return true end
    end
    return false
end

local function hasChanges()
    for _, movable in ipairs(movables) do
        if isChanged(movable) then return true end
    end
    return false
end

local function windowScale() return Style.PixelScale() * Style.WindowScale() end

local function isHungOnBox(movable)
    local _, relativeTo = movable.frame:GetPoint(1)
    return relativeTo == movable.box
end

local function hangOnBox(movable)
    movable.frame:ClearAllPoints()
    movable.frame:SetPoint("CENTER", movable.box, "CENTER")
end

-- The examples of an empty part, centered in its box. Returns their width and height.
local function layoutPreview(box, icons, size)
    local width = #icons * size + math.max(0, #icons - 1) * PREVIEW_GAP
    for index, icon in ipairs(icons) do
        local texture = box.previews[index] or box:CreateTexture(nil, "ARTWORK")
        box.previews[index] = texture
        texture:SetTexture(icon)
        texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        texture:SetSize(size, size)
        texture:ClearAllPoints()
        texture:SetPoint("LEFT", box, "CENTER", (index - 1) * (size + PREVIEW_GAP) - width / 2, 0)
        texture:Show()
    end
    for index = #icons + 1, #box.previews do box.previews[index]:Hide() end
    return width, #icons > 0 and size or 0
end

-- The box around its part, which it follows (Group buffs hang on Your buffs until they are moved). The label is over the
-- box, under it at the top of the screen, and ends at its right edge at the right of the screen.
local function fitBox(movable)
    local box, frame = movable.box, movable.frame
    local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local icons, iconSize
    if movable.previewIcons then icons, iconSize = movable.previewIcons() end
    local previewWidth, previewHeight = layoutPreview(box, icons or {}, iconSize or 0)
    box:SetSize(math.max(frame:GetWidth() * scale, previewWidth) + 2 * PADDING, math.max(frame:GetHeight() * scale, previewHeight) + 2 * PADDING)
    if movable == draggedMovable then
        -- The part's own refresh put it back at its saved place in the middle of a drag.
        hangOnBox(movable)
        return
    end
    if not isHungOnBox(movable) then
        box:ClearAllPoints()
        box:SetPoint("CENTER", frame, "CENTER")
    end
    box.label:SetScale(windowScale())
    box.resetButton:SetShown(movable.readPlace() and true or false)
    box.label:SetWidth(12 + box.name:GetStringWidth() + 8 + (box.resetButton:IsShown() and 32 or 0) + box.settingsButton:GetWidth() + 4)
    local top, left = box:GetTop(), box:GetLeft()
    local isUnder = top and top + (LABEL_HEIGHT + LABEL_GAP) * windowScale() > UIParent:GetHeight()
    local side = left and left + box.label:GetWidth() * windowScale() > UIParent:GetWidth() and "RIGHT" or "LEFT"
    box.label:ClearAllPoints()
    if isUnder then box.label:SetPoint("TOP" .. side, box, "BOTTOM" .. side, 0, -LABEL_GAP)
    else box.label:SetPoint("BOTTOM" .. side, box, "TOP" .. side, 0, LABEL_GAP) end
end

-- The parts call it after they laid themselves out: their content changes while edit mode is on.
function fika.RefreshEditMode()
    if not isEditing then return end
    for _, movable in ipairs(movables) do
        if movable.frame then fitBox(movable) end
    end
    if panel then panel.saveButton:SetEnabled(hasChanges()) end
end

local function startDrag(movable)
    local box = movable.box
    local x, y = box:GetCenter()
    -- The part hangs on the box now, so the box must no longer hang on the part.
    box:ClearAllPoints()
    box:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
    draggedMovable = movable
    hangOnBox(movable)
    box:StartMoving()
end

local function stopDrag(movable)
    if draggedMovable ~= movable then return end
    movable.box:StopMovingOrSizing()
    draggedMovable = nil
    movable.writePlace(movable.placeOf(movable.frame))
    fika.RefreshEditMode()
end

local askToLeave

local function createBox(movable)
    local box = CreateFrame("Frame", nil, UIParent)
    box:SetFrameStrata("FULLSCREEN")
    box:SetMovable(true)
    box:SetClampedToScreen(true)
    box.border = Style.RoundedBorder(box, Style.radius.control, "gold", 1)
    box.previews = {}
    -- Behind the part, which stays bright.
    local back = CreateFrame("Frame", nil, box)
    back:SetFrameStrata("LOW")
    back:SetAllPoints(box)
    Style.RoundedFill(back, Style.radius.control):SetColor("window", 0.5)

    local label = CreateFrame("Frame", nil, box)
    label:SetHeight(LABEL_HEIGHT)
    Style.RoundedFill(label, Style.radius.control):SetColor("window", 1)
    label.border = Style.RoundedBorder(label, Style.radius.control, "gold", 1)
    box.label = label
    box.name = Style.Text(label, Style.size.body, "text", true)
    box.name:SetPoint("LEFT", 12, 0)
    box.name:SetText(movable.name)
    box.settingsButton = Style.Button(label, "Settings", "quiet", function() askToLeave(movable.folder, movable.pageName, true) end, nil, 24)
    box.settingsButton:SetPoint("RIGHT", -4, 0)
    box.resetButton = Style.GlyphButton(label, "reset", function()
        movable.writePlace(nil)
        fika.RefreshEditMode()
    end)
    box.resetButton:SetPoint("RIGHT", box.settingsButton, "LEFT", -4, 0)
    box.resetButton:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Back to the default place", 1, 1, 1)
        Style.ShowTooltip()
    end)
    box.resetButton:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- The label drags too, and both light up together.
    for _, part in ipairs({ box, label }) do
        part:EnableMouse(true)
        part:RegisterForDrag("LeftButton")
        part:SetScript("OnDragStart", function() startDrag(movable) end)
        part:SetScript("OnDragStop", function() stopDrag(movable) end)
        part:SetScript("OnEnter", function()
            box.border:SetColor("text", 1)
            label.border:SetColor("text", 1)
        end)
        part:SetScript("OnLeave", function()
            box.border:SetColor("gold", 1)
            label.border:SetColor("gold", 1)
        end)
    end
    return box
end

local function createPopup(width, height)
    local popup = CreateFrame("Frame", nil, UIParent)
    popup:SetSize(width, height)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:EnableMouse(true)
    popup:SetMovable(true)
    popup:SetClampedToScreen(true)
    popup:RegisterForDrag("LeftButton")
    popup:SetScript("OnDragStart", popup.StartMoving)
    popup:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Style.SnapWindow(self, true)
    end)
    Style.RoundedFill(popup, Style.radius.window):SetColor("window", 1)
    Style.RoundedBorder(popup, Style.radius.window, "white", 0.09)
    Style.Shadow(popup, 32, Style.radius.window)
    popup:Hide()
    return popup
end

local function hideBoxes()
    if draggedMovable then stopDrag(draggedMovable) end
    for _, movable in ipairs(movables) do
        if movable.frame then
            if movable.stopEditing then movable.stopEditing() end
            movable.box:Hide()
            movable.frame = nil
        end
    end
    if escapeCatcher then
        escapeCatcher.isCatching = false
        escapeCatcher:Hide()
    end
    if panel then panel:Hide() end
    if prompt then prompt:Hide() end
end

local function leave(isSaved, folder, pageName, isWindowWanted)
    hideBoxes()
    events:UnregisterEvent("PLAYER_REGEN_ENABLED")
    isEditing = false
    if not isSaved then fika.RestorePlaces() end
    savedPlaces = {}
    if isWindowWanted or isWindowOpenedAfter then fika.OpenWindow(folder, pageName) end
end

-- Every unsaved change back to the place it had. Also at logout, when the game saves what the addons hold.
function fika.RestorePlaces()
    for _, movable in ipairs(movables) do
        if isChanged(movable) then movable.writePlace(savedPlaces[movable] or nil) end
    end
end

local function createPrompt()
    prompt = createPopup(420, 120)
    prompt.title = Style.Text(prompt, Style.size.title, "title", true)
    prompt.title:SetPoint("TOPLEFT", 20, -20)
    prompt.title:SetText("Save changes?")
    prompt.reason = Style.Text(prompt, Style.size.body, "textDim")
    prompt.reason:SetPoint("TOPLEFT", prompt.title, "BOTTOMLEFT", 0, -8)
    prompt.cancelButton = Style.Button(prompt, "Cancel", "quiet", function() prompt:Hide() end)
    prompt.cancelButton:SetPoint("BOTTOMLEFT", 20, 20)
    prompt.saveButton = Style.Button(prompt, "Save", "primary", function() leave(true, prompt.folder, prompt.pageName, prompt.isWindowWanted) end)
    prompt.saveButton:SetPoint("BOTTOMRIGHT", -20, 20)
    prompt.discardButton = Style.Button(prompt, "Don't save", "secondary", function() leave(false, prompt.folder, prompt.pageName, prompt.isWindowWanted) end)
    prompt.discardButton:SetPoint("RIGHT", prompt.saveButton, "LEFT", -8, 0)
end

-- Leaves at once, or asks first with unsaved changes. pageName: the page that opens instead of edit mode.
function askToLeave(folder, pageName, isWindowWanted)
    -- A key press in the middle of a drag: that move counts as a change too.
    if draggedMovable then stopDrag(draggedMovable) end
    if not hasChanges() then return leave(true, folder, pageName, isWindowWanted) end
    if not prompt then createPrompt() end
    prompt.folder, prompt.pageName, prompt.isWindowWanted = folder, pageName, isWindowWanted
    prompt.reason:SetText(pageName and "Opening " .. pageName .. " closes edit mode." or "")
    prompt:SetHeight(pageName and 142 or 114)
    prompt:SetScale(windowScale())
    prompt:ClearAllPoints()
    prompt:SetPoint("CENTER")
    prompt:Show()
    Style.SnapWindow(prompt, true)
end

-- The Fika window was asked for: true while edit mode takes the question.
function fika.LeaveEditModeForWindow(folder, pageName)
    if not isEditing then return false end
    if InCombatLockdown() then
        print(Style.Colorize("gold", "Fika:") .. " You are in edit mode. It comes back after combat.")
        return true
    end
    askToLeave(folder, pageName, true)
    return true
end

local function createPanel()
    panel = createPopup(332, 56)
    local icon = panel:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(Style.appIcon)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", 14, 0)
    local title = Style.Text(panel, Style.size.title, "title", true)
    title:SetPoint("LEFT", icon, "RIGHT", 12, 0)
    title:SetText("Edit mode")
    panel.saveButton = Style.Button(panel, "Save", "primary", function() leave(true) end)
    panel.saveButton:SetPoint("RIGHT", -12, 0)
    panel.exitButton = Style.Button(panel, "Exit", "secondary", function() askToLeave() end)
    panel.exitButton:SetPoint("RIGHT", panel.saveButton, "LEFT", -8, 0)
    -- Escape hides the shown frames of UISpecialFrames. This empty one turns that into Exit, or Cancel in the question.
    escapeCatcher = CreateFrame("Frame", "FikaEditModeEscape", UIParent)
    escapeCatcher:SetSize(1, 1)
    escapeCatcher:SetPoint("TOPLEFT")
    tinsert(UISpecialFrames, "FikaEditModeEscape")
    escapeCatcher:Hide()
    escapeCatcher:SetScript("OnHide", function(self)
        -- Still shown: the whole interface was hidden (Alt+Z).
        if not self.isCatching or self:IsShown() then return end
        self:Show()
        if prompt and prompt:IsShown() then prompt:Hide() return end
        -- After the game's loop over UISpecialFrames, which would close the Fika window it opens.
        C_Timer.After(0, function()
            if isEditing and not InCombatLockdown() then askToLeave() end
        end)
    end)
end

local function showBoxes()
    if not panel then createPanel() end
    for _, movable in ipairs(movables) do
        if movable.isOn() then
            movable.box = movable.box or createBox(movable)
            movable.frame = movable.startEditing()
            movable.box:Show()
        end
    end
    panel:SetScale(windowScale())
    panel:ClearAllPoints()
    panel:SetPoint("TOP", 0, -16)
    panel:Show()
    Style.SnapWindow(panel, true)
    escapeCatcher:Show()
    escapeCatcher.isCatching = true
    fika.RefreshEditMode()
end

-- Registered at load, so it runs before the parts' own handlers: a part is back at its place when they set up the fight.
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent", function(_, event)
    if not isEditing then return end
    if event == "PLAYER_REGEN_DISABLED" then
        hideBoxes()
    else
        -- After the parts' own handlers of this event, which lay them out for the time out of combat.
        C_Timer.After(0, function()
            if isEditing and not panel:IsShown() and not InCombatLockdown() then showBoxes() end
        end)
    end
end)

-- The Edit mode button in the Fika window, /fp notices and the planner's settings menu.
function fika.StartEditMode()
    if isEditing then return end
    if InCombatLockdown() then
        print(Style.Colorize("gold", "Fika:") .. " Edit mode opens after combat.")
        return
    end
    isWindowOpenedAfter = fika.CloseWindow()
    -- The planner's window would cover the parts.
    if fika.ClosePlanner then fika.ClosePlanner() end
    isEditing = true
    savedPlaces = {}
    for _, movable in ipairs(movables) do
        if movable.isOn() then savedPlaces[movable] = movable.readPlace() or false end
    end
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    showBoxes()
end
