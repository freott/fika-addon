-- Edit mode: every part on screen the player can place, each in a box to drag, with Save and Exit in a small panel. The
-- other addons hand their parts over with Fika.RegisterMovable. A drag is written to the saved data at once, so the part's
-- own code places it; leaving without Save (or a logout) writes the old place back. Out of combat only: most parts hold
-- secure buttons. A fight hides the boxes, and they come back after it.
local _, fika = ...
local Style = fika.Style
-- The padding is half the gap: the boxes of two parts snapped side by side touch.
local PADDING, LABEL_HEIGHT, LABEL_GAP, PREVIEW_GAP = 4, 32, 4, 8
-- A dragged part snaps within SNAP_DISTANCE: side by side with SNAP_GAP between, like the icons of a bar, to the edges and the
-- middle of another part, and to the middle of the screen.
-- Over and under, there is room for the time left over a bar's icons.
local SNAP_DISTANCE, SNAP_GAP, SNAP_GAP_ABOVE = 10, 8, 24

local movables = {}
local panel, prompt, escapeCatcher
local isEditing, isWindowOpenedAfter, isSyncing, draggedMovable = false, false, false, nil
-- Movable to its place when edit mode started, false for the default one.
local savedPlaces = {}
local events = CreateFrame("Frame")

-- name: on its label. folder, pageName: its page in the Fika window. isOn(): it can show at all. readPlace(): the saved
-- place, nil for the default one. writePlace(place): saves it and puts the part there, in a fight after it.
-- A place is { x, y, side } in UIParent units: x is the part's middle, or its left or right edge with side "LEFT" or "RIGHT".
-- That edge stands still when the part gets wider, so it never grows over the neighbor it was snapped to. startEditing(): shows and places the part, returns its
-- frame. stopEditing(), optional. previewIcons(): examples and their size while the part itself is empty, else nil.
function fika.RegisterMovable(movable)
    movables[#movables + 1] = movable
end

function fika.HasMovables() return movables[1] ~= nil end

local function isChanged(movable)
    local before, now = savedPlaces[movable], movable.readPlace()
    if before == nil then return false end
    if not (before and now) then return (before and true or false) ~= (now and true or false) end
    return before.x ~= now.x or before.y ~= now.y or before.side ~= now.side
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

-- The box around its part, which it follows.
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
        -- Examples can be wider than the empty part: they stand on its fixed edge too.
        local side = (movable.readPlace() or {}).side
        box:ClearAllPoints()
        box:SetPoint(side or "CENTER", frame, side or "CENTER", side == "LEFT" and -PADDING or side == "RIGHT" and PADDING or 0, 0)
    end
    box.label:SetScale(windowScale())
    box.resetButton:SetShown(movable.readPlace() and true or false)
    box.label:SetWidth(12 + box.name:GetStringWidth() + 8 + (box.resetButton:IsShown() and 32 or 0) + box.settingsButton:GetWidth() + 4)
end

-- Each label over its box, never off the screen; at the box's other end or under it where it would cover another label or
-- box: the names of two parts side by side can both be read and clicked.
local function placeLabels()
    local screenWidth, screenHeight = UIParent:GetWidth(), UIParent:GetHeight()
    local scale = windowScale()
    local boxes, labels = {}, {}
    for _, movable in ipairs(movables) do
        if movable.frame then
            local left, bottom, width, height = movable.box:GetRect()
            boxes[#boxes + 1] = { box = movable.box, left = left, right = left + width, bottom = bottom, top = bottom + height }
        end
    end
    local function overlaps(a, b) return a.left < b.right and b.left < a.right and a.bottom < b.top and b.bottom < a.top end
    for _, box in ipairs(boxes) do
        local label = box.box.label
        local width, height, gap = label:GetWidth() * scale, LABEL_HEIGHT * scale, LABEL_GAP * scale
        local best, bestProblems
        for _, bottom in ipairs({ box.top + gap, box.bottom - gap - height }) do
            for _, left in ipairs({ box.left, box.right - width }) do
                left = math.max(0, math.min(screenWidth - width, left))
                local rect = { left = left, right = left + width, bottom = bottom, top = bottom + height }
                local problems = (rect.bottom < 0 or rect.top > screenHeight) and 100 or 0
                for _, other in ipairs(labels) do if overlaps(rect, other) then problems = problems + 1 end end
                for _, other in ipairs(boxes) do if other ~= box and overlaps(rect, other) then problems = problems + 1 end end
                if not best or problems < bestProblems then best, bestProblems = rect, problems end
            end
        end
        labels[#labels + 1] = best
        label:ClearAllPoints()
        label:SetPoint("BOTTOMLEFT", box.box, "BOTTOMLEFT", (best.left - box.left) / scale, (best.bottom - box.bottom) / scale)
    end
end

local function hidePart(movable)
    movable.frame = nil
    movable.box:Hide()
    if movable.stopEditing then movable.stopEditing() end
end

local createBox, layerBoxes

-- The parts call it after they laid themselves out: the Fika window can change them, or switch one on or off, while edit
-- mode is on.
function fika.RefreshEditMode()
    if not isEditing or isSyncing or not panel:IsShown() then return end
    isSyncing = true
    for _, movable in ipairs(movables) do
        if movable.isOn() and not movable.frame then
            movable.box = movable.box or createBox(movable)
            movable.frame = movable.startEditing()
            movable.box:Show()
        elseif movable.frame and not movable.isOn() then
            hidePart(movable)
        end
    end
    isSyncing = false
    for _, movable in ipairs(movables) do
        if movable.frame then fitBox(movable) end
    end
    placeLabels()
    layerBoxes()
    panel.saveButton:SetEnabled(hasChanges())
end

-- The dragged box: where it was grabbed, and the places of the others it can snap to.
local dragDriver, grabX, grabY, others = CreateFrame("Frame"), 0, 0, {}
-- What the box is snapped to now: { side: its edge that stands still, neighbor, neighborSide }.
local snap = {}
local guides = {}

local function showGuide(axis, position)
    local guide = guides[axis]
    if not guide then
        guide = CreateFrame("Frame", nil, UIParent)
        guide:SetFrameStrata("FULLSCREEN")
        guide:SetSize(1, 1)
        Style.Fill(guide, "ARTWORK", "gold", 0.8):SetAllPoints()
        guides[axis] = guide
    end
    guide:SetShown(position ~= nil)
    if not position then return end
    guide:ClearAllPoints()
    if axis == "x" then
        guide:SetPoint("TOP", UIParent, "TOPLEFT", position, 0)
        guide:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", position, 0)
    else
        guide:SetPoint("LEFT", UIParent, "BOTTOMLEFT", 0, position)
        guide:SetPoint("RIGHT", UIParent, "BOTTOMRIGHT", 0, position)
    end
end

-- One axis of the drag. center and half: the dragged part; screenMiddle; gap between neighbors; ranges: { low, high,
-- isBeside } per other part, isBeside when it stands at the same height (or in the same column), so the two can be
-- neighbors. Returns the snapped center, where the guide line goes (nil for neighbors: they show it themselves), the
-- snapped edge "low" or "high" (nil: the middle), and the neighbor's range.
function fika.SnapCenter(center, half, screenMiddle, gap, ranges)
    local best, bestLine, bestEdge, bestNeighbor, bestDistance = center, nil, nil, nil, SNAP_DISTANCE
    local function try(candidate, line, edge, neighbor)
        local distance = math.abs(candidate - center)
        if distance < bestDistance then best, bestLine, bestEdge, bestNeighbor, bestDistance = candidate, line, edge, neighbor, distance end
    end
    for _, range in ipairs(ranges) do
        if range.isBeside then
            try(range.high + gap + half, nil, "low", range)
            try(range.low - gap - half, nil, "high", range)
        end
        local middle = (range.low + range.high) / 2
        try(middle, middle)
        try(range.low + half, range.low, "low")
        try(range.high - half, range.high, "high")
    end
    try(screenMiddle, screenMiddle)
    return best, bestLine, bestEdge, bestNeighbor
end

local function cursorPosition()
    local scale = UIParent:GetEffectiveScale()
    local x, y = GetCursorPosition()
    return x / scale, y / scale
end

local function followCursor()
    local box = draggedMovable.box
    local cursorX, cursorY = cursorPosition()
    local x, y = cursorX + grabX, cursorY + grabY
    local halfWidth, halfHeight = box:GetWidth() / 2 - PADDING, box:GetHeight() / 2 - PADDING
    local columns, lines = {}, {}
    for index, other in ipairs(others) do
        columns[index] = { other = other, low = other.left, high = other.right, isBeside = y + halfHeight > other.bottom and y - halfHeight < other.top }
        lines[index] = { low = other.bottom, high = other.top, isBeside = x + halfWidth > other.left and x - halfWidth < other.right }
    end
    local screenWidth, screenHeight = UIParent:GetWidth(), UIParent:GetHeight()
    local guideX, guideY, edge, neighbor
    x, guideX, edge, neighbor = fika.SnapCenter(x, halfWidth, screenWidth / 2, SNAP_GAP, columns)
    y, guideY = fika.SnapCenter(y, halfHeight, screenHeight / 2, SNAP_GAP_ABOVE, lines)
    -- A place off the screen is no snap: the part stands at the screen's edge.
    local screenX = math.max(halfWidth, math.min(screenWidth - halfWidth, x))
    local screenY = math.max(halfHeight, math.min(screenHeight - halfHeight, y))
    if screenX ~= x then guideX, edge, neighbor = nil, nil, nil end
    if screenY ~= y then guideY = nil end
    x, y = screenX, screenY
    snap = { side = edge == "low" and "LEFT" or edge == "high" and "RIGHT" or nil, neighbor = neighbor and neighbor.other,
        neighborSide = edge == "low" and "RIGHT" or "LEFT" }
    box:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
    showGuide("x", guideX)
    showGuide("y", guideY)
end

-- Where a part stands, without the padding of its box.
local function contentOf(movable)
    local left, bottom, width, height = movable.box:GetRect()
    return { movable = movable, left = left + PADDING, right = left + width - PADDING, bottom = bottom + PADDING, top = bottom + height - PADDING }
end

-- Halves too: rounded to whole units, a part snapped to its neighbor would stand half a unit off.
local function round(value) return math.floor(value * 2 + 0.5) / 2 end
local function placeFrom(content, side)
    local x = side == "LEFT" and content.left or side == "RIGHT" and content.right or (content.left + content.right) / 2
    return { x = round(x), y = round((content.bottom + content.top) / 2), side = side }
end

local function startDrag(movable)
    local box = movable.box
    local x, y = box:GetCenter()
    local cursorX, cursorY = cursorPosition()
    grabX, grabY = x - cursorX, y - cursorY
    -- The part hangs on the box now, so the box must no longer hang on the part.
    box:ClearAllPoints()
    box:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
    draggedMovable = movable
    hangOnBox(movable)
    others, snap = {}, {}
    for _, other in ipairs(movables) do
        if other.frame and other ~= movable then others[#others + 1] = contentOf(other) end
    end
    dragDriver:SetScript("OnUpdate", followCursor)
end

local function stopDrag(movable)
    if draggedMovable ~= movable then return end
    dragDriver:SetScript("OnUpdate", nil)
    showGuide("x")
    showGuide("y")
    draggedMovable = nil
    local place = placeFrom(contentOf(movable), snap.side)
    -- The neighbor's edge at the gap stands still too: the two grow away from each other.
    if snap.neighbor then snap.neighbor.movable.writePlace(placeFrom(snap.neighbor, snap.neighborSide)) end
    movable.writePlace(place)
    fika.RefreshEditMode()
end

local askToLeave

function createBox(movable)
    local box = CreateFrame("Frame", nil, UIParent)
    box.border = Style.RoundedBorder(box, Style.radius.control, "gold", 1)
    box.previews = {}
    -- Behind the part, which stays bright.
    local back = CreateFrame("Frame", nil, box)
    back:SetAllPoints(box)
    box.back = back
    Style.RoundedFill(back, Style.radius.control):SetColor("window", 0.5)

    local label = CreateFrame("Frame", nil, box)
    label:SetHeight(LABEL_HEIGHT)
    -- Before its texts: they are measured at the scale they show at.
    label:SetScale(windowScale())
    Style.RoundedFill(label, Style.radius.control):SetColor("window", 1)
    label.border = Style.RoundedBorder(label, Style.radius.control, "gold", 1)
    box.label = label
    box.name = Style.Text(label, Style.size.body, "text", true)
    box.name:SetPoint("LEFT", 12, 0)
    box.name:SetText(movable.name)
    box.settingsButton = Style.Button(label, "Settings", "quiet", function()
        fika.OpenWindow(movable.folder, movable.pageName)
    end, nil, 24)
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
    popup:SetScale(windowScale())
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

-- While the Fika window is open over edit mode, Escape is the window's: it closes that first.
local function updateEscape()
    local isCatching = panel:IsShown() and not fika.IsWindowShown()
    -- Off before the hide, which would read as an Escape.
    escapeCatcher.isCatching = false
    escapeCatcher:SetShown(isCatching)
    escapeCatcher.isCatching = isCatching
end

-- The boxes stand over everything. While the Fika window is open they go under it, but stay over the parts themselves: the
-- window keeps its own layer, which its menus and popups are set for.
function layerBoxes()
    local isUnderWindow = fika.IsWindowShown()
    for _, movable in ipairs(movables) do
        if movable.frame then
            movable.box:SetFrameStrata(isUnderWindow and "MEDIUM" or "FULLSCREEN")
            movable.box:SetFrameLevel(isUnderWindow and movable.frame:GetFrameLevel() + 20 or 10)
            -- Behind the part. After its box: a frame's layer goes to its children.
            movable.box.back:SetFrameStrata("LOW")
        end
    end
    if isUnderWindow then fika.RaiseWindow() end
end

-- The Fika window opened or closed.
function fika.NoteWindowShown()
    if not (isEditing and panel:IsShown()) then return end
    if prompt and fika.IsWindowShown() then prompt:Hide() end
    layerBoxes()
    -- A moment later: the Escape that closed the window must not leave edit mode too.
    C_Timer.After(0, function() if isEditing then updateEscape() end end)
end

local function hideBoxes()
    if draggedMovable then stopDrag(draggedMovable) end
    -- First: a part that lays itself out again would bring its box back.
    panel:Hide()
    for _, movable in ipairs(movables) do
        if movable.frame then hidePart(movable) end
    end
    if prompt then prompt:Hide() end
    updateEscape()
end

local function leave(isSaved)
    hideBoxes()
    events:UnregisterEvent("PLAYER_REGEN_ENABLED")
    isEditing = false
    if not isSaved then fika.RestorePlaces() end
    savedPlaces = {}
    if isWindowOpenedAfter then fika.OpenWindow() end
end

-- Every unsaved change back to the place it had. Also at logout, when the game saves what the addons hold.
function fika.RestorePlaces()
    for _, movable in ipairs(movables) do
        if isChanged(movable) then movable.writePlace(savedPlaces[movable] or nil) end
    end
end

local function createPrompt()
    prompt = createPopup(420, 114)
    prompt:SetToplevel(true)
    prompt.title = Style.Text(prompt, Style.size.title, "title", true)
    prompt.title:SetPoint("TOPLEFT", 20, -20)
    prompt.title:SetText("Save changes?")
    prompt.cancelButton = Style.Button(prompt, "Cancel", "quiet", function() prompt:Hide() end)
    prompt.cancelButton:SetPoint("BOTTOMLEFT", 20, 20)
    prompt.saveButton = Style.Button(prompt, "Save", "primary", function() leave(true) end)
    prompt.saveButton:SetPoint("BOTTOMRIGHT", -20, 20)
    prompt.discardButton = Style.Button(prompt, "Don't save", "secondary", function() leave(false) end)
    prompt.discardButton:SetPoint("RIGHT", prompt.saveButton, "LEFT", -8, 0)
end

-- Leaves at once, or asks first with unsaved changes.
function askToLeave()
    -- A key press in the middle of a drag: that move counts as a change too.
    if draggedMovable then stopDrag(draggedMovable) end
    if not hasChanges() then return leave(true) end
    -- The question takes the window's place, so Escape cancels the question. The window is back when edit mode ends.
    isWindowOpenedAfter = fika.CloseWindow() or isWindowOpenedAfter
    if not prompt then createPrompt() end
    prompt:SetScale(windowScale())
    prompt:ClearAllPoints()
    prompt:SetPoint("CENTER")
    prompt:Show()
    prompt:Raise()
    Style.SnapWindow(prompt, true)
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
            if isEditing and panel:IsShown() then askToLeave() end
        end)
    end)
end

local function showBoxes()
    if not panel then createPanel() end
    panel:SetScale(windowScale())
    panel:ClearAllPoints()
    panel:SetPoint("TOP", 0, -16)
    panel:Show()
    Style.SnapWindow(panel, true)
    fika.RefreshEditMode()
    updateEscape()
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

-- The Edit mode button in the Fika window.
function fika.StartEditMode()
    if InCombatLockdown() then
        print(Style.Colorize("gold", "Fika:") .. " Edit mode opens after combat.")
        return
    end
    -- The window is open over edit mode: back to the boxes.
    if isEditing then return fika.CloseWindow() end
    -- It would cover the parts.
    isWindowOpenedAfter = fika.CloseWindow()
    isEditing = true
    savedPlaces = {}
    for _, movable in ipairs(movables) do
        savedPlaces[movable] = movable.readPlace() or false
    end
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    showBoxes()
end
