-- The Gear tab: a switch with five views. Upgrades: what to buy for the level now (UpgradesView.lua). Leveling: the plan for the
-- levels to come (LevelingView.lua). Best in Slot: the best set of a build (BisView.lua). Sims: the upgrades from wowsims
-- (SimsView.lua). Enchants: every enchant to pick and buy (EnchantsView.lua). It stands alone: nothing here reads or
-- opens the Professions tab.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
-- The empty state's ghost tiles: a ring, its padding and the space to the text.
local tileRingSize, tilePadding, tileTextGap = 44, 6, 8

-- The empty state: faint ghost tiles in two columns behind one centered card with one next action.
local function createEmptyState(parent, onShowClass)
	local empty = CreateFrame("Frame", nil, parent)
	empty:SetAllPoints(parent)
	for index = 1, 12 do
		local isRightSide, rowIndex = index > 6, (index - 1) % 6
		local ghost = CreateFrame("Frame", nil, empty)
		ghost:SetPoint(isRightSide and "TOPRIGHT" or "TOPLEFT", isRightSide and -16 or 16, -132 - rowIndex * 72)
		ghost:SetSize(220, 72)
		ghost:SetAlpha(0.22)
		local side = isRightSide and "RIGHT" or "LEFT"
		local iconBlock = Style.Fill(ghost, "ARTWORK", "white", 0.12)
		iconBlock:SetSize(tileRingSize, tileRingSize)
		iconBlock:SetPoint(side, isRightSide and -tilePadding or tilePadding, 0)
		local textX = tilePadding + tileRingSize + tileTextGap
		local nameBlock = Style.Fill(ghost, "ARTWORK", "white", 0.3)
		nameBlock:SetSize(70 + (index * 37) % 60, 10)
		nameBlock:SetPoint(side, isRightSide and -textX or textX, 8)
		local detailBlock = Style.Fill(ghost, "ARTWORK", "white", 0.15)
		detailBlock:SetSize(80, 8)
		detailBlock:SetPoint(side, isRightSide and -textX or textX, -10)
	end
	local card = CreateFrame("Frame", nil, empty)
	card:SetSize(420, 252)
	card:SetPoint("CENTER", 0, -16)
	Style.RoundedFill(card, Style.radius.card):SetColor("panel", 1)
	local icon = Style.Icon(card, 48)
	icon:SetIcon("Interface\\Icons\\INV_Chest_Leather_07")
	icon:SetPoint("TOP", 0, -28)
	empty.title = Style.Text(card, Style.size.title, "text", true)
	empty.title:SetPoint("TOP", icon, "BOTTOM", 0, -16)
	empty.body = Style.Wrap(Style.Text(card, Style.size.body, "textDim"))
	empty.body:SetPoint("TOP", empty.title, "BOTTOM", 0, -10)
	empty.body:SetWidth(356)
	empty.body:SetJustifyH("CENTER")
	empty.classChips = CreateFrame("Frame", nil, card)
	empty.classChips:SetHeight(24)
	empty.classChips:SetPoint("TOP", empty.body, "BOTTOM", 0, -12)
	empty.classChips.label = Style.Text(empty.classChips, Style.size.caption, "textDim")
	empty.classChips.label:SetPoint("LEFT")
	empty.classChips.buttons = {}
	function empty.Set(name, otherClasses)
		empty.title:SetText("No gear plan for " .. name .. " yet")
		local chips = empty.classChips
		chips:SetShown(#otherClasses > 0)
		local x = chips.label:GetStringWidth() + 8
		for index, classFile in ipairs(otherClasses) do
			local chip = chips.buttons[index] or Style.Button(chips, "", "quiet", function(self) onShowClass(self.classFile) end)
			chips.buttons[index] = chip
			chip.classFile = classFile
			chip:SetLabel(Planner.ClassName(classFile))
			chip:SetPoint("LEFT", x, 0)
			x = x + chip:GetWidth() + 6
		end
		chips:SetWidth(x)
	end
	return empty
end

local gearViews = { "upgrades", "leveling", "bis", "sims", "enchants" }
-- Upgrades and Leveling show the empty state for a class or spec without a gear plan.
local needsGearPlan = { upgrades = true, leveling = true }

local isLevelingView, isSimView = { upgrades = true, leveling = true }, { bis = true, sims = true }
local function isViewShown(gearView, plan)
	return plan.isClassPlan or not (plan.level < 60 and isSimView or isLevelingView)[gearView]
end

function Planner.BuildGearTab(panel)
	local builders = { upgrades = Planner.BuildUpgradesView, leveling = Planner.BuildLevelingView, bis = Planner.BuildBisView, sims = Planner.BuildSimsView,
		enchants = Planner.BuildEnchantsView }
	local viewSwitch = Style.Segment(panel, { "Upgrades", "Leveling", "Best in Slot", "Sims", "Enchants" }, function(index)
		Planner.WindowState().gearView = gearViews[index]
		Planner.RefreshWindow()
	end)
	viewSwitch:SetPoint("TOPLEFT")
	local viewTop = -(32 + gap)
	local emptyCard = Style.Card(panel)
	emptyCard:SetPoint("TOPLEFT", 0, viewTop)
	emptyCard:SetPoint("BOTTOMRIGHT")
	local empty = createEmptyState(emptyCard, function(classFile) Planner.SelectPlan(nil, classFile) end)
	local function showEmptyState(plan)
		local otherClasses = {}
		if not Planner.gearPlans[plan.classFile] then
			for classFile in pairs(Planner.gearPlanBuilders) do otherClasses[#otherClasses + 1] = classFile end
			table.sort(otherClasses)
		end
		empty.Set(Planner.gearPlans[plan.classFile] and plan.specName or Planner.ClassName(plan.classFile), otherClasses)
	end

	-- Each view is built at its first show: most visits open one.
	local views, drawByView = {}, {}
	local lastOpenCount = 0
	return function(plan)
		local isOpening = lastOpenCount ~= Planner.windowOpenCount
		lastOpenCount = Planner.windowOpenCount
		local windowState = Planner.WindowState()
		-- The level to shop up to stays, unless you outleveled it since the window was open last.
		if isOpening and windowState.gearLevel and windowState.gearLevel < plan.level then windowState.gearLevel = nil end
		-- Below 60 what to buy for the levels, at 60 the sims. A class plan is no character: it has them all.
		local shownView = windowState.gearView or gearViews[1]
		if not isViewShown(shownView, plan) then shownView = plan.level < 60 and "upgrades" or "bis" end
		for index, gearView in ipairs(gearViews) do viewSwitch:SetOptionShown(index, isViewShown(gearView, plan)) end
		for index, gearView in ipairs(gearViews) do if gearView == shownView then viewSwitch:Select(index) end end
		local isEmpty = needsGearPlan[shownView] and not Planner.GearBands(plan.classFile, plan.specName)
		if not isEmpty and not views[shownView] then
			local view, draw = builders[shownView](panel, viewSwitch)
			view:SetPoint("TOPLEFT", 0, viewTop)
			view:SetPoint("BOTTOMRIGHT")
			views[shownView], drawByView[shownView] = view, draw
		end
		for gearView, view in pairs(views) do view:SetShown(gearView == shownView and not isEmpty) end
		emptyCard:SetShown(isEmpty == true)
		if isEmpty then showEmptyState(plan) else drawByView[shownView](plan, Planner.GearPlanKey(plan)) end
	end
end
