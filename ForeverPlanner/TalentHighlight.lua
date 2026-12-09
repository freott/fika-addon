-- Shows the plan in the game's talent window (PlayerSpellsFrame.TalentsFrame, loaded on demand): the next talent's
-- glow, badges with the point order, tooltips and the Path play. Untested in game.

local _, Planner = ...

local glow, label, planToggle, pathButton, shownHighlight
-- A pulse about once a second while a point is ready; steady and fainter while there is none, with no OnUpdate then.
local pulseGlow = Planner.Measured("onupdate:talent-glow", function(self)
	local wave = (math.sin(GetTime() * 6) + 1) / 2
	self.fill:SetAlpha(0.12 + 0.48 * wave)
	self.border:SetAlpha(0.45 + 0.55 * wave)
end)
local orderBadges, tooltipButtons = {}, {}
local planText = "|cffd4b06bFika Planner|r"
local gold, pathGold = { 1, 0.82, 0.2 }, Planner.Style.color.gold

local function talentsFrame()
	return PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
end

-- On unless switched off.
local function isPlanShown()
	return ForeverPlannerDB.settings.showTalentPlanInWindow ~= false
end

local function createParts(frame)
	glow = CreateFrame("Frame", nil, frame)
	glow:EnableMouse(false)
	-- A wash over the whole icon, inside the button's ring, and a soft border around it.
	glow.fill = glow:CreateTexture(nil, "OVERLAY")
	glow.fill:SetColorTexture(gold[1], gold[2], gold[3], 1)
	glow.fill:SetBlendMode("ADD")
	glow.fill:SetPoint("TOPLEFT", 3, -3)
	glow.fill:SetPoint("BOTTOMRIGHT", -3, 3)
	glow.border = glow:CreateTexture(nil, "OVERLAY")
	glow.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	glow.border:SetBlendMode("ADD")
	glow.border:SetVertexColor(gold[1], gold[2], gold[3])
	glow.border:SetPoint("CENTER")
	glow:Hide()
	label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	local anchor = frame.ClassCurrencyDisplay or frame
	label:SetPoint("RIGHT", anchor, anchor == frame and "TOPRIGHT" or "LEFT", -24, anchor == frame and -40 or 0)
	label:SetJustifyH("RIGHT")
	planToggle = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
	planToggle:SetSize(24, 24)
	planToggle:SetPoint("RIGHT", label, "LEFT", -64, 0)
	planToggle.label = planToggle:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	planToggle.label:SetPoint("LEFT", planToggle, "RIGHT", 2, 0)
	planToggle.label:SetText("Show plan")
	planToggle:SetScript("OnClick", function(self)
		ForeverPlannerDB.settings.showTalentPlanInWindow = self:GetChecked() and true or false
		Planner.UpdateTalentHighlight()
	end)
	planToggle:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Show plan", 1, 1, 1)
		GameTooltip:AddLine("24: point 24 · 28-29: two points · 15+: more later", nil, nil, nil, true)
		Planner.Style.ShowTooltip()
	end)
	planToggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- Header frames sit far above its level (HeroTalentsContainer 1010, ActivateButton 4001) and take the mouse, so
	-- both controls sit above them. UIPanelButtonTemplate draws only a plain box on this client, so Path has its own look.
	planToggle:SetFrameLevel(4100)
	local Style = Planner.Style
	pathButton = CreateFrame("Button", nil, frame)
	pathButton:SetFrameLevel(4100)
	pathButton:SetSize(84, 24)
	pathButton:SetPoint("RIGHT", planToggle, "LEFT", -12, 0)
	Style.Pill(pathButton, 24, "gold", 0.24)
	-- A pill-shaped hover: the shared rounded-rect one shows outside the pill's round ends.
	Style.Pill(pathButton, 24, "white", 0.12, "HIGHLIGHT")
	pathButton.label = pathButton:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	pathButton.label:SetPoint("CENTER")
	pathButton.label:SetText("Play order")
	pathButton:SetScript("OnMouseDown", function(self) self.label:SetPoint("CENTER", 1, -1) end)
	pathButton:SetScript("OnMouseUp", function(self) self.label:SetPoint("CENTER", 0, 0) end)
	pathButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Planner.PlayTalentPath()
	end)
end

-- "15, 20, 23-25": point numbers in order, runs joined. Also returns the first run alone and whether more follow.
function Planner.PointRunsText(points)
	local runs = {}
	for _, point in ipairs(points) do
		local run = runs[#runs]
		if run and point == run[2] + 1 then run[2] = point else runs[#runs + 1] = { point, point } end
	end
	local parts = {}
	for index, run in ipairs(runs) do parts[index] = run[1] == run[2] and tostring(run[1]) or (run[1] .. "-" .. run[2]) end
	return table.concat(parts, ", "), parts[1], #runs > 1
end

-- A talent button shows the plan in its tooltip: the button's OnEnter runs first, then this adds the line.
local function hookTooltip(button)
	if button.isPlannerTooltipHooked then return end
	button.isPlannerTooltipHooked = true
	button:HookScript("OnEnter", function(self)
		if not self.plannerTooltip or not GameTooltip:IsOwned(self) then return end
		GameTooltip:AddLine(self.plannerTooltip, pathGold[1], pathGold[2], pathGold[3], true)
		GameTooltip:Show()
	end)
end

-- A small badge in a talent button's top right corner: the order of its points still to take.
local function badgeAt(list, index, button, corner)
	local badge = list[index]
	if not badge then
		badge = CreateFrame("Frame", nil, button)
		badge:EnableMouse(false)
		badge:SetSize(18, 16)
		badge.background = badge:CreateTexture(nil, "BACKGROUND")
		badge.background:SetAllPoints(badge)
		badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		badge.text:SetPoint("CENTER", 0, 0)
		list[index] = badge
	end
	badge:SetParent(button)
	badge:ClearAllPoints()
	badge:SetPoint(corner, button, corner, corner == "TOPLEFT" and -3 or 3, 3)
	badge:SetFrameLevel((button:GetFrameLevel() or 0) + 12)
	badge.button = button
	return badge
end

-- For the logged-in character: { spellID and nodeID of the next talent, text, isPulsing, planned = { [nodeID] =
-- { rank, have, points, upcoming, name } } for the current build, pointCount }, or nil.
function Planner.TalentHighlight()
	local _, classFile = UnitClass("player")
	local plan = Planner.TalentPlan(classFile)
	local live = plan and Planner.ReadTalentState(classFile)
	if not live then return nil end
	local status = Planner.TalentStatus(classFile, plan, live)
	local planned = {}
	for _, row in ipairs(status.rows) do
		local nodeID = row.talent and live.nodeBySpell[row.spellID]
		if nodeID then
			planned[nodeID] = planned[nodeID] or { rank = 0, have = live.ranks[row.spellID] or 0, points = {}, upcoming = {}, name = row.talent.name, maxRank = row.talent.maxRank }
			local entry = planned[nodeID]
			entry.rank = math.max(entry.rank, row.rank)
			entry.points[#entry.points + 1] = row.index
			if not row.isDone then entry.upcoming[#entry.upcoming + 1] = row.index end
		end
	end
	-- The talents still to take in order, a talent once per run of points in a row.
	local path = {}
	for _, row in ipairs(status.rows) do
		local nodeID = row.talent and live.nodeBySpell[row.spellID]
		if nodeID and not row.isDone and path[#path] ~= nodeID then path[#path + 1] = nodeID end
	end
	local highlight = { configID = live.configID, planned = planned, pointCount = #status.rows, path = path }
	if status.needsRespec then
		highlight.text = string.format("%s: respec to %s", planText, status.build.name)
		return highlight
	end
	local nextRow = status.next
	if not nextRow or not nextRow.talent then return highlight end
	highlight.spellID, highlight.nodeID = nextRow.spellID, live.nodeBySpell[nextRow.spellID]
	highlight.text = string.format("%s · next talent: |cffffd100%s %d/%d|r", planText, nextRow.talent.name, nextRow.rank, nextRow.talent.maxRank)
	highlight.isPulsing = (live.unspent or 0) > 0 and nextRow.index <= live.available
	return highlight
end

function Planner.UpdateTalentHighlight()
	local frame = talentsFrame()
	if not frame or not frame:IsVisible() then return end
	if not glow then createParts(frame) end
	local isFine, highlight = pcall(Planner.TalentHighlight)
	if not isFine then highlight = nil end
	-- Only on the active spec group: the other tab shows another config.
	if highlight and frame.GetConfigID and frame:GetConfigID() ~= highlight.configID then highlight = nil end
	label:SetText(highlight and highlight.text or "")
	planToggle:SetShown(highlight ~= nil)
	planToggle:SetChecked(isPlanShown())
	pathButton:SetShown(highlight ~= nil and #highlight.path > 1)
	shownHighlight = highlight

	for _, button in ipairs(tooltipButtons) do button.plannerTooltip = nil end
	tooltipButtons = {}
	local shownOrders = 0
	if highlight and isPlanShown() and frame.GetTalentButtonByNodeID then
		for nodeID, planned in pairs(highlight.planned) do
			local button = frame:GetTalentButtonByNodeID(nodeID)
			if button then
				local allText = Planner.PointRunsText(planned.points)
				if #planned.upcoming > 0 then
					local _, firstRun, hasMore = Planner.PointRunsText(planned.upcoming)
					shownOrders = shownOrders + 1
					local order = badgeAt(orderBadges, shownOrders, button, "TOPRIGHT")
					order.text:SetText(firstRun .. (hasMore and "+" or ""))
					order.text:SetTextColor(1, 1, 1)
					order:SetWidth(math.max(18, order.text:GetStringWidth() + 8))
					order.background:SetColorTexture(0, 0, 0, 0.85)
					order.orderNodeID = nodeID
					order:Show()
				end
				hookTooltip(button)
				button.plannerTooltip = string.format("Fika Planner: %s to %d/%d, %s %s of %d", planned.name, planned.rank,
					planned.maxRank, #planned.points == 1 and "point" or "points", allText, highlight.pointCount)
				tooltipButtons[#tooltipButtons + 1] = button
			end
		end
	end
	for index = shownOrders + 1, #orderBadges do orderBadges[index]:Hide() end

	local button = highlight and highlight.nodeID and frame.GetTalentButtonByNodeID and frame:GetTalentButtonByNodeID(highlight.nodeID)
	glow.button = button
	if not button then
		glow:Hide()
		return
	end
	glow:SetParent(button)
	glow:ClearAllPoints()
	glow:SetAllPoints(button)
	glow:SetFrameLevel((button:GetFrameLevel() or 0) + 10)
	local size = math.max(button:GetWidth() or 0, button:GetHeight() or 0) * 1.9
	glow.border:SetSize(size, size)
	glow.isPulsing = highlight.isPulsing
	glow.fill:SetAlpha(highlight.isPulsing and 0.4 or 0.15)
	glow.border:SetAlpha(highlight.isPulsing and 1 or 0.6)
	glow:SetScript("OnUpdate", highlight.isPulsing and pulseGlow or nil)
	glow:Show()
end

----------------------------------------------------------------------------------------------------
-- Path: the order played out
----------------------------------------------------------------------------------------------------
local stepSeconds, flashSeconds, holdSeconds, fadeSeconds = 0.35, 0.6, 2, 0.5
local pathPlayer = CreateFrame("Frame")
Planner.talentPathPlayer = pathPlayer
local pathLines, pathFlashes = {}, {}

local function stopPath()
	pathPlayer:SetScript("OnUpdate", nil)
	for _, line in ipairs(pathLines) do line:Hide() end
	for _, flash in ipairs(pathFlashes) do flash:Hide() end
	pathPlayer.steps = nil
end
Planner.StopTalentPath = stopPath

local function lineAt(index, parent, fromButton, toButton)
	local line = pathLines[index]
	if not line then
		line = parent.CreateLine and parent:CreateLine(nil, "ARTWORK")
		if not line then return nil end
		line:SetThickness(4)
		line:SetColorTexture(pathGold[1], pathGold[2], pathGold[3], 1)
		pathLines[index] = line
	end
	line:SetStartPoint("CENTER", fromButton)
	line:SetEndPoint("CENTER", toButton)
	line:SetAlpha(0.9)
	line:Show()
	return line
end

local function flashAt(index, button)
	local flash = pathFlashes[index]
	if not flash then
		flash = CreateFrame("Frame", nil, button)
		flash:EnableMouse(false)
		flash.fill = flash:CreateTexture(nil, "OVERLAY")
		flash.fill:SetColorTexture(pathGold[1], pathGold[2], pathGold[3], 1)
		flash.fill:SetBlendMode("ADD")
		flash.fill:SetPoint("TOPLEFT", 3, -3)
		flash.fill:SetPoint("BOTTOMRIGHT", -3, 3)
		pathFlashes[index] = flash
	end
	flash:SetParent(button)
	flash:ClearAllPoints()
	flash:SetAllPoints(button)
	flash:SetFrameLevel((button:GetFrameLevel() or 0) + 11)
	flash:SetAlpha(0.9)
	flash:Show()
	return flash
end

-- Lights the talents still to take one by one, each with a line from the one before. Returns the steps played.
function Planner.PlayTalentPath()
	local frame = talentsFrame()
	if not frame or not shownHighlight or not frame.GetTalentButtonByNodeID then return 0 end
	stopPath()
	local steps = {}
	for _, nodeID in ipairs(shownHighlight.path) do
		local button = frame:GetTalentButtonByNodeID(nodeID)
		if button then steps[#steps + 1] = button end
	end
	if #steps == 0 then return 0 end
	local lineParent = type(frame.ButtonsParent) == "table" and frame.ButtonsParent or frame
	local elapsedTotal, shownSteps = 0, 0
	local flashStarts = {}
	pathPlayer.steps = steps
	pathPlayer:SetScript("OnUpdate", function(_, elapsed)
		elapsedTotal = elapsedTotal + elapsed
		while shownSteps < #steps and elapsedTotal >= shownSteps * stepSeconds do
			shownSteps = shownSteps + 1
			flashAt(shownSteps, steps[shownSteps])
			flashStarts[shownSteps] = elapsedTotal
			if shownSteps > 1 then lineAt(shownSteps - 1, lineParent, steps[shownSteps - 1], steps[shownSteps]) end
		end
		for index, startedAt in pairs(flashStarts) do
			pathFlashes[index]:SetAlpha(math.max(0, 0.9 * (1 - (elapsedTotal - startedAt) / flashSeconds)))
		end
		local fadeStart = #steps * stepSeconds + holdSeconds
		if elapsedTotal >= fadeStart then
			local alpha = math.max(0, 0.9 * (1 - (elapsedTotal - fadeStart) / fadeSeconds))
			for index = 1, shownSteps - 1 do if pathLines[index] then pathLines[index]:SetAlpha(alpha) end end
			if alpha <= 0 then stopPath() end
		end
	end)
	return #steps
end

-- After the window builds or updates its buttons, on the next frame: once for all the callbacks of a frame.
local isUpdatePending = false
local updateHighlight = Planner.Measured("timer:talent-highlight", function()
	isUpdatePending = false
	Planner.UpdateTalentHighlight()
end)
local requestUpdate = Planner.Measured("hook:talent-window", function()
	if isUpdatePending then return end
	isUpdatePending = true
	C_Timer.After(0, updateHighlight)
end)
Planner.RequestTalentHighlight = requestUpdate

local function hookTalentsFrame()
	local frame = talentsFrame()
	if not frame or frame.isPlannerHooked then return end
	frame.isPlannerHooked = true
	frame:HookScript("OnShow", requestUpdate)
	frame:HookScript("OnHide", stopPath)
	if EventRegistry then
		EventRegistry:RegisterCallback("TalentFrameBase.ButtonsUpdated", requestUpdate, Planner)
		EventRegistry:RegisterCallback("TalentFrameBase.ConfigUpdated", requestUpdate, Planner)
	end
end
Planner.HookTalentsFrame = hookTalentsFrame

if EventUtil and EventUtil.ContinueOnAddOnLoaded then
	EventUtil.ContinueOnAddOnLoaded("Blizzard_PlayerSpells", hookTalentsFrame)
end
