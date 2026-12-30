-- Every notice stands in one stack: the bar (Bar.lua) or else the one shown first at the notice spot, the next ones under it
-- (over it when the spot is in the lower half of the screen), and the rest close up when one goes. A drag on any of them moves
-- the whole stack. The notices hold secure buttons, so the stack moves only out of combat; combat end puts it right.
local _, fika = ...
local Style = fika.Style
local GAP = 8
-- The notices on screen, the one shown first at the front.
local shownNotices = {}
local draggedNotice

local isRestackWaiting = false
-- The stack stands off its spot, to fit on the screen.
local isMovedIn = false
-- Heard only while a notice is dragged (a fight ends the drag) or the stack waits for the end of a fight.
local events = CreateFrame("Frame")

-- One unit of a notice is this many screen pixels. notice.growth: how much bigger than the others it stands, nil for not.
local function pixelsPerUnit(notice) return Style.baseScale * Style.WindowScale() * (notice.growth or 1) end

local function restackSoon()
    if isRestackWaiting then return end
    isRestackWaiting = true
    C_Timer.After(0.5, function()
        isRestackWaiting = false
        fika.RestackNotices()
    end)
end

-- The spot is the top left corner of the stack's first notice in screen pixels: the first notice's own (notice.ownSpot, with
-- Read and Write) when the player gave it one, else FikaDB.noticePosition, else nil for the top middle of the screen.
local function ownSpot() return shownNotices[1].ownSpot and shownNotices[1].ownSpot.Read() end

-- Moved in as far as the stack needs to stand on the screen. Every corner lands on a whole pixel, so the text stays sharp.
-- A notice under the mouse does not close up to the others, so a click never lands on another button: the stack waits.
function fika.RestackNotices()
    if draggedNotice then return end
    if InCombatLockdown() then
        -- A notice came, went or grew in a fight: the stack is put right after it.
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    events:UnregisterEvent("PLAYER_REGEN_ENABLED")
    if not shownNotices[1] then return end
    local screenWidth, screenHeight = GetPhysicalScreenSize()
    local spot = ownSpot() or FikaDB.noticePosition
    local heights, stackHeight = {}, -GAP
    for index, notice in ipairs(shownNotices) do
        heights[index] = math.ceil(notice:GetHeight() * pixelsPerUnit(notice))
        stackHeight = stackHeight + heights[index] + GAP
    end
    local top = spot and spot.top or screenHeight - 140
    local isGrowingUp = top < screenHeight / 2
    if isGrowingUp then
        -- Growing up: the first at the bottom.
        local bottom = math.max(0, math.min(top - heights[1], screenHeight - stackHeight))
        isMovedIn = bottom ~= top - heights[1]
        top = bottom + heights[1]
        for index, notice in ipairs(shownNotices) do
            if index > 1 then top = top + GAP + heights[index] end
            notice.nextTop = top
        end
    else
        local spotTop = top
        top = math.min(screenHeight, math.max(top, stackHeight))
        isMovedIn = top ~= spotTop
        for index, notice in ipairs(shownNotices) do
            notice.nextTop = top
            top = top - heights[index] - GAP
        end
    end
    -- Only closing up can wait: a notice that has to make room moves at once.
    local isHeld = false
    for _, notice in ipairs(shownNotices) do
        local move = notice.stackTop and notice.nextTop - notice.stackTop or 0
        if (isGrowingUp and move < 0 or not isGrowingUp and move > 0) and notice:IsMouseOver() then isHeld = true end
    end
    local previous
    for index, notice in ipairs(shownNotices) do
        if isHeld and not notice.stackTop and previous then
            -- A new one, after the last where that stands now.
            notice.nextTop = isGrowingUp and previous.stackTop + GAP + heights[index] or previous.stackTop - heights[index - 1] - GAP
        end
        previous = notice
        local perUnit = pixelsPerUnit(notice)
        -- A held stack still draws a new scale at once, at the height each notice has: the anchor counts in its units.
        if isHeld and notice.stackTop then notice.nextTop = notice.stackTop end
        if not isHeld or not notice.stackTop or notice.stackPerUnit ~= perUnit then
            local left = spot and spot.left or math.floor((screenWidth - notice:GetWidth() * perUnit) / 2)
            if notice.stackTop ~= notice.nextTop or notice.stackLeft ~= left or notice.stackPerUnit ~= perUnit then
                notice.stackTop, notice.stackLeft, notice.stackPerUnit = notice.nextTop, left, perUnit
                notice:SetScale(Style.NoticeScale() * (notice.growth or 1))
                notice:ClearAllPoints()
                notice:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / perUnit, notice.nextTop / perUnit)
            end
        end
    end
    if isHeld then restackSoon() end
end

local function startDrag(notice)
    if InCombatLockdown() then return end
    draggedNotice = notice
    events:RegisterEvent("PLAYER_REGEN_DISABLED")
    for _, shown in ipairs(shownNotices) do shown.stackTop = nil end
    -- The others hang on it while it moves. An offset is in the other's own units.
    for _, other in ipairs(shownNotices) do
        if other ~= notice then
            local ratio = notice.stackPerUnit / other.stackPerUnit
            local x, y = notice:GetLeft() * ratio, notice:GetTop() * ratio
            x, y = other:GetLeft() - x, other:GetTop() - y
            other:ClearAllPoints()
            other:SetPoint("TOPLEFT", notice, "TOPLEFT", x, y)
        end
    end
    notice:StartMoving()
end

-- The drop, or a fight that starts or the notice that goes in the middle of a drag.
local function stopDrag()
    if not draggedNotice then return end
    draggedNotice:StopMovingOrSizing()
    draggedNotice = nil
    events:UnregisterEvent("PLAYER_REGEN_DISABLED")
    local first = shownNotices[1]
    -- The scale it stands at: notice.growth can have changed during the drag.
    local perUnit = first.stackPerUnit
    local spot = { left = math.floor(first:GetLeft() * perUnit + 0.5), top = math.floor(first:GetTop() * perUnit + 0.5) }
    if ownSpot() then first.ownSpot.Write(spot) else FikaDB.noticePosition = spot end
    fika.RestackNotices()
end

events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then stopDrag() else fika.RestackNotices() end
end)

-- A drag on a button of a notice moves the stack. The game tells a button that hides no end of its drag.
function fika.DragNoticeBy(button, notice)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", function() startDrag(notice) end)
    button:SetScript("OnDragStop", stopDrag)
    button:HookScript("OnHide", function() if draggedNotice == notice then stopDrag() end end)
end

-- Called once per notice, after its own OnShow and OnHide are set and before its texts and buttons: those are measured at
-- the scale they show at. stackOrder: 1 for the bar and 2 for the raid's list, which stand before the others (3, in the order they
-- showed).
function fika.AddNotice(notice, stackOrder)
    notice.stackOrder = stackOrder or 3
    notice:SetScale(Style.NoticeScale())
    notice:SetMovable(true)
    notice:SetClampedToScreen(true)
    notice:EnableMouse(true)
    notice:RegisterForDrag("LeftButton")
    notice:SetScript("OnDragStart", startDrag)
    notice:SetScript("OnDragStop", stopDrag)
    notice:HookScript("OnShow", function(self)
        -- A new first notice has the spot: not in the middle of a drag.
        stopDrag()
        if not tContains(shownNotices, self) then
            local index = 1
            while shownNotices[index] and shownNotices[index].stackOrder <= self.stackOrder do index = index + 1 end
            table.insert(shownNotices, index, self)
        end
        fika.RestackNotices()
    end)
    notice:HookScript("OnHide", function(self)
        -- The whole interface was hidden (Alt+Z): it keeps its place.
        if self:IsShown() then return end
        if self == draggedNotice then stopDrag() end
        for index, shown in ipairs(shownNotices) do
            if shown == self then
                table.remove(shownNotices, index)
                self.stackTop = nil
                -- The last one went: the others stand right already, unless it pushed them off the spot.
                if not shownNotices[index] then return isMovedIn and restackSoon() end
                break
            end
        end
        fika.RestackNotices()
    end)
    notice:HookScript("OnSizeChanged", function(self) if self:IsShown() then fika.RestackNotices() end end)
end
