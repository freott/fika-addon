-- The craft bar: while a Craft from the planner runs, the footer's gold button gives way to a bar that fills with
-- each craft's cast, "2 of 5". It reads UnitCastingInfo in an OnUpdate that runs only while the crafts run.
local _, Planner = ...
local Style = Planner.Style

-- The crafts in progress: { spellID, count, index, castID, progress, waitUntil }; nil when none run.
local crafting
-- Every craft bar, each over its footer's primary button.
local bars = {}
-- The first cast starts after a server round trip, the next one of the queue a moment after the last: this long
-- without a cast of the recipe, the crafts have stopped (moved, interrupted, out of reagents).
local castWait = 1
local driver = CreateFrame("Frame")

local function stop()
	crafting = nil
	driver:SetScript("OnUpdate", nil)
	for _, bar in ipairs(bars) do
		bar:Hide()
		bar.button:SetShown(bar.isButtonWanted)
	end
end

local function follow()
	local now = GetTime()
	local _, _, _, startMS, endMS, _, castID, _, spellID = UnitCastingInfo("player")
	if spellID == crafting.spellID then
		if castID ~= crafting.castID then crafting.castID, crafting.index = castID, crafting.index + 1 end
		crafting.progress = endMS > startMS and (now * 1000 - startMS) / (endMS - startMS) or 1
		crafting.waitUntil = now + castWait
	elseif crafting.index >= crafting.count or now > crafting.waitUntil then
		stop()
		return
	end
	for _, bar in ipairs(bars) do
		if bar:IsVisible() then bar:Draw() end
	end
end
follow = Planner.Measured("update:craft-bar", follow)

-- A Craft click queued count crafts of spellID (Planner.CraftStep).
function Planner.StartCraftBar(spellID, count)
	crafting = { spellID = spellID, count = count, index = 0, progress = 0, waitUntil = GetTime() + castWait }
	driver:SetScript("OnUpdate", follow)
	for _, bar in ipairs(bars) do
		if bar.isCraftWanted then
			bar.button:Hide()
			bar:Show()
			bar:Draw()
		end
	end
end

-- A cast bar that looks like the primary button it stands in for: a dim gold track, the button's gold fill growing over
-- it, the label centered (cream on the track, dark on the fill, so it reads at every width), an optional icon left of
-- it. SetProgress(0..1), SetLabel(text), SetIcon(texture or nil).
function Planner.CreateCastBarLook(parent, height)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetHeight(height)
	Style.RoundedFill(bar, Style.radius.control):SetColor("gold", 0.28)
	bar.fill = CreateFrame("Frame", nil, bar)
	bar.fill:SetPoint("TOPLEFT")
	bar.fill:SetPoint("BOTTOMLEFT")
	bar.fill:SetClipsChildren(true)
	Style.RoundedFill(bar.fill, Style.radius.control):SetColor("gold", 1)
	bar.icon = Style.Icon(bar, 28)
	bar.icon:SetFrameLevel(bar.fill:GetFrameLevel() + 2)
	bar.label = Style.Text(bar, Style.size.body, "title", true)
	bar.label:SetPoint("CENTER")
	bar.labelOnFill = Style.Text(bar.fill, Style.size.body, "ink", true)
	bar.labelOnFill:SetPoint("CENTER", bar, "CENTER")
	bar.progress = 0
	local function layout()
		bar.fill:SetWidth(math.max(1, bar:GetWidth() * bar.progress))
		bar.fill:SetShown(bar.progress > 0)
	end
	bar:SetScript("OnSizeChanged", layout)
	function bar:SetProgress(progress)
		progress = math.max(0, math.min(1, progress))
		if progress == self.progress then return end
		self.progress = progress
		layout()
	end
	-- Runs every frame while a cast moves: only a new text sets anything.
	function bar:SetLabel(text)
		if text == self.labelText then return end
		self.labelText = text
		self.label:SetText(text)
		self.labelOnFill:SetText(text)
		local offset = self.icon:IsShown() and 18 or 0
		self.label:SetPoint("CENTER", offset, 0)
		self.labelOnFill:SetPoint("CENTER", bar, "CENTER", offset, 0)
		self.icon:ClearAllPoints()
		self.icon:SetPoint("RIGHT", self.label, "LEFT", -10, 0)
	end
	function bar:SetIcon(texture)
		self.labelText = nil
		self.icon:SetShown(texture ~= nil)
		if texture then self.icon:SetIcon(texture) end
	end
	bar.icon:Hide()
	return bar
end

-- The bar over a footer's primary button: as big, in the button's look.
function Planner.CreateCraftBar(button)
	local bar = Planner.CreateCastBarLook(button:GetParent(), button:GetHeight())
	bar:SetAllPoints(button)
	bar.button = button
	bar:Hide()
	function bar:Draw()
		self:SetLabel(math.max(1, crafting.index) .. " of " .. crafting.count)
		self:SetProgress(crafting.progress)
	end
	-- The footer's fill: whether it wants its primary button; while crafting the bar stands in for it.
	-- isCraftWanted false: the button is not a craft (Selling's), so a craft never stands in for it.
	function bar:SetButtonWanted(isWanted, isCraftWanted)
		self.isButtonWanted = isWanted
		self.isCraftWanted = isWanted and isCraftWanted ~= false
		self.button:SetShown(isWanted and not (self.isCraftWanted and crafting ~= nil))
		self:SetShown(self.isCraftWanted and crafting ~= nil)
		if self:IsShown() then self:Draw() end
	end
	bars[#bars + 1] = bar
	return bar
end

-- The game refuses most crafts in a druid form, and only a secure button may leave one. So for a druid one lies over each
-- Craft button: the click runs /cancelform, then the button's own click crafts. Without a form /cancelform does nothing.
-- The footers and notices call it on every draw; isCraft: whether the button's click crafts now.
function Planner.SetLeaveForm(button, isCraft)
	if InCombatLockdown() then return end
	local leaveForm = button.leaveForm
	if not leaveForm then
		if not isCraft or select(2, UnitClass("player")) ~= "DRUID" then return end
		leaveForm = CreateFrame("Button", nil, button, "SecureActionButtonTemplate")
		button.leaveForm = leaveForm
		-- One action per click, on release, whatever the game's "cast on key down" setting: a second would craft twice.
		leaveForm:RegisterForClicks("LeftButtonUp")
		leaveForm:SetAttribute("useOnKeyDown", false)
		leaveForm:SetAttribute("type", "macro")
		Planner.secureButtons[leaveForm] = button
		for _, scriptName in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
			leaveForm:SetScript(scriptName, function() button:GetScript(scriptName)(button) end)
		end
		leaveForm:SetScript("PostClick", function() button:GetScript("OnClick")(button) end)
	end
	-- The text also tells the combat end handler to put the button back.
	leaveForm:SetAttribute("macrotext", isCraft and "/cancelform" or nil)
	leaveForm:SetParent(button)
	leaveForm:SetAllPoints()
	leaveForm:SetShown(isCraft)
end
