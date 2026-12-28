-- Every notice stands in one stack: the one shown first at the notice spot, the next ones under it (over it when the spot is
-- in the lower half of the screen), and the rest close up when one goes. A drag on any of them moves the whole stack.
-- The notices hold secure buttons, so the stack moves only out of combat; combat end puts it right.
local _, Planner = ...
local Style = Planner.Style
local GAP = 8
-- The notices on screen, the one shown first at the front.
local shownNotices = {}
local draggedNotice

-- One unit of a notice (Style.NoticeScale) is this many screen pixels.
local function pixelsPerUnit() return Style.baseScale * FikaPlannerDB.settings.windowScale end

local isRestackWaiting = false
-- The stack stands off its spot, to fit on the screen.
local isMovedIn = false
-- A notice came, went or grew in a fight: the stack is put right after it.
Planner.isRestackDue = false

local function restackSoon()
	if isRestackWaiting then return end
	isRestackWaiting = true
	C_Timer.After(0.5, function()
		isRestackWaiting = false
		Planner.RestackNotices()
	end)
end

-- From the saved spot (settings.noticePosition, the top left corner of the stack's first notice in screen pixels), else the top
-- middle of the screen; moved in as far as the stack needs to stand on the screen. Every corner lands on a whole pixel, so
-- the text stays sharp. A notice under the mouse does not close up to the others, so a click never lands on another button: the stack waits.
function Planner.RestackNotices()
	if not shownNotices[1] or draggedNotice then return end
	Planner.isRestackDue = InCombatLockdown()
	if Planner.isRestackDue then return end
	local perUnit, scale = pixelsPerUnit(), Style.NoticeScale()
	local screenWidth, screenHeight = GetPhysicalScreenSize()
	local spot = FikaPlannerDB.settings.noticePosition
	local heights, stackHeight = {}, -GAP
	for index, notice in ipairs(shownNotices) do
		notice:SetScale(scale)
		heights[index] = math.ceil(notice:GetHeight() * perUnit)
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
		if not isHeld or not notice.stackTop then
			local left = spot and spot.left or math.floor((screenWidth - notice:GetWidth() * perUnit) / 2)
			if notice.stackTop ~= notice.nextTop or notice.stackLeft ~= left or notice.stackScale ~= scale then
				notice.stackTop, notice.stackLeft, notice.stackScale = notice.nextTop, left, scale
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
	for _, shown in ipairs(shownNotices) do shown.stackTop = nil end
	-- The others hang on it while it moves.
	for _, other in ipairs(shownNotices) do
		if other ~= notice then
			local x, y = other:GetLeft() - notice:GetLeft(), other:GetTop() - notice:GetTop()
			other:ClearAllPoints()
			other:SetPoint("TOPLEFT", notice, "TOPLEFT", x, y)
		end
	end
	notice:StartMoving()
end

-- The drop, or a fight that starts or the notice that goes in the middle of a drag.
function Planner.StopNoticeDrag()
	if not draggedNotice then return end
	draggedNotice:StopMovingOrSizing()
	draggedNotice = nil
	local first, perUnit = shownNotices[1], pixelsPerUnit()
	FikaPlannerDB.settings.noticePosition = { left = math.floor(first:GetLeft() * perUnit + 0.5), top = math.floor(first:GetTop() * perUnit + 0.5) }
	Planner.RestackNotices()
end

-- Called once per notice, after its own OnShow and OnHide are set and before its texts and buttons: those are measured at
-- the scale they show at.
function Planner.AddNotice(notice)
	notice:SetScale(Style.NoticeScale())
	notice:SetMovable(true)
	notice:SetClampedToScreen(true)
	notice:EnableMouse(true)
	notice:RegisterForDrag("LeftButton")
	notice:SetScript("OnDragStart", startDrag)
	notice:SetScript("OnDragStop", Planner.StopNoticeDrag)
	notice:HookScript("OnShow", function(self)
		if not tContains(shownNotices, self) then shownNotices[#shownNotices + 1] = self end
		Planner.RestackNotices()
	end)
	notice:HookScript("OnHide", function(self)
		-- The whole interface was hidden (Alt+Z): it keeps its place.
		if self:IsShown() then return end
		if self == draggedNotice then Planner.StopNoticeDrag() end
		for index, shown in ipairs(shownNotices) do
			if shown == self then
				table.remove(shownNotices, index)
				self.stackTop = nil
				-- The last one went: the others stand right already, unless it pushed them off the spot.
				if not shownNotices[index] then return isMovedIn and restackSoon() end
				break
			end
		end
		Planner.RestackNotices()
	end)
	notice:HookScript("OnSizeChanged", function(self) if self:IsShown() then Planner.RestackNotices() end end)
end
