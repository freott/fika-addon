-- Skill up's craft time: its texts and the three buttons that weigh it against gold (Planner.pathSpeeds in Path.lua).

local _, Planner = ...
local Style = Planner.Style

-- "1 h 27 min", "4 min": craft time, at least 1 min.
function Planner.CraftTimeText(seconds)
	local minutes = math.max(1, math.floor(seconds / 60 + 0.5))
	if minutes < 60 then return minutes .. " min" end
	return math.floor(minutes / 60) .. " h" .. (minutes % 60 > 0 and " " .. minutes % 60 .. " min" or "")
end

-- A change of craft time in another plan: less is green, more amber.
function Planner.CraftTimeChangeText(seconds)
	if math.abs(seconds) < 30 then return Style.Colorize("textDim", "Same") end
	return seconds < 0 and Style.Colorize("green", "-" .. Planner.CraftTimeText(-seconds)) or Style.Colorize("amber", "+" .. Planner.CraftTimeText(seconds))
end

-- What a better path gives: gold from 0.20g on, else craft time from a minute on; nil for less, too little to choose by.
Planner.smallGold = 2000
function Planner.PathGainText(seconds, cost)
	if cost >= Planner.smallGold then return Style.GoldText(cost, "plain") .. " more profit" end
	return seconds >= 60 and Planner.CraftTimeText(seconds) .. " faster" or nil
end

-- A path's numbers for its button: { seconds, cost, isUnpriced }. ranksCost: what the ranks cost, the same for every path.
function Planner.SpeedNumbers(steps, skill, ranksCost)
	return { seconds = steps.leftSeconds or steps.seconds, cost = Planner.PathCost(steps, skill) + ranksCost, isUnpriced = Planner.HasUnpricedStep(steps, skill) }
end

-- Whether a path is as good as another: not slower and not less profit, but for a difference too small to choose by (a
-- minute or 5% of the time, 0.20g). One that lacks a price never is as good as one that has them all.
local function isAsGood(path, other)
	return (other.isUnpriced or not path.isUnpriced) and path.seconds <= other.seconds + math.max(60, other.seconds * 0.05) and path.cost <= other.cost + Planner.smallGold
end
-- As good, and the other is not, or it is behind in one and ahead in none.
local function isBetter(path, other)
	if not isAsGood(path, other) then return false end
	return not isAsGood(other, path) or path.seconds <= other.seconds and path.cost <= other.cost and (path.seconds < other.seconds or path.cost < other.cost)
end

-- Marks each speed (isHidden) that a shown one beats or equals. Yours always shows and hides those about the same; of two
-- others about the same Balanced shows, else the first. None while a path is not planned yet.
function Planner.HideWorseSpeeds(speeds)
	local picked, others = nil, {}
	for _, speed in ipairs(speeds) do
		if not speed.seconds then return end
		if speed.isPicked then picked = speed end
	end
	for _, speed in ipairs(speeds) do
		if not speed.isPicked then
			if isAsGood(picked, speed) then speed.isHidden = true else others[#others + 1] = speed end
		end
	end
	local first, second = others[1], others[2]
	if not second then return end
	if isBetter(first, second) then second.isHidden = true
	elseif isBetter(second, first) then first.isHidden = true
	elseif isAsGood(first, second) and isAsGood(second, first) then (second.key == "balanced" and first or second).isHidden = true end
end

-- The speed that beats Balanced, the most profit first, then the fastest; nil for none. speedSteps: the path of each speed.
function Planner.BetterSpeed(speedSteps, skill)
	local balanced, best = Planner.SpeedNumbers(speedSteps.balanced, skill, 0), nil
	for _, speed in ipairs(Planner.pathSpeeds) do
		local other = Planner.SpeedNumbers(speedSteps[speed.key], skill, 0)
		if isBetter(other, balanced) and (not best or other.cost < best.cost or other.cost == best.cost and other.seconds < best.seconds) then
			best = other
			best.key = speed.key
		end
	end
	return best and best.key
end

-- Skill up's paths: Cheapest, Balanced, Fastest, each with its craft time and profit; a click takes that path.
function Planner.CreateSpeedButtons(card, onPick)
	local row = CreateFrame("Frame", nil, card)
	row.buttons = {}
	for index, speed in ipairs(Planner.pathSpeeds) do
		local button = CreateFrame("Button", nil, row)
		Style.RoundedFill(button, Style.radius.control):SetColor("panel3", 1)
		button.lift = Style.RoundedFill(button, Style.radius.control, "BORDER")
		button.border = Style.RoundedBorder(button, Style.radius.control, "white", 0.08)
		Style.AddHighlight(button)
		button.name = Style.Text(button, Style.size.body)
		button.name:SetText(speed.label)
		button.time = Style.Text(button, Style.size.body, "text", true)
		button.cost = Style.Text(button, Style.size.body)
		button:SetScript("OnClick", function()
			if button.isPicked then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			onPick(speed.key)
		end)
		Style.SetTooltip(button, function()
			return speed.label, "Time: all the crafting, with the materials you make yourself.\nProfit: what the crafts sell for, less materials, "
				.. "recipes and training.\n\nA path with no better time or profit is not shown."
		end)
		row.buttons[index] = button
	end
	-- speeds: { seconds, cost, isPicked, isHidden } per button; the shown ones stand side by side from the left. The profit
	-- goes under the time where one line is too narrow. Returns the height.
	function row:Fill(speeds, width, measures)
		local gap, padding = 8, 12
		local buttonWidth = math.floor((width - 2 * gap) / 3)
		local isStacked = false
		for index, data in ipairs(speeds) do
			local button = self.buttons[index]
			-- Not planned yet: empty for a frame, the buttons keep their place.
			-- Measure the texts set here: the client reads an empty font string back as nil.
			local timeText = data.seconds and Planner.CraftTimeText(data.seconds) or ""
			local costText = data.cost and "Profit " .. Style.GoldText(-data.cost, "profit") or ""
			button.time:SetText(timeText)
			button.cost:SetText(costText)
			if not data.isHidden and 2 * padding + Style.StringWidth(measures.bodySemibold, timeText) + 12 + Style.StringWidth(measures.body, costText) > buttonWidth then
				isStacked = true
			end
		end
		local height, x = isStacked and 76 or 56, 0
		for index, data in ipairs(speeds) do
			local button = self.buttons[index]
			button.isPicked = data.isPicked
			button:SetSize(buttonWidth, height)
			button:ClearAllPoints()
			button:SetShown(not data.isHidden)
			button:SetPoint("TOPLEFT", x, 0)
			if not data.isHidden then x = x + buttonWidth + gap end
			button.lift:SetColor("white", data.isPicked and 0.06 or 0)
			button.border:SetColor(data.isPicked and "gold" or "white", data.isPicked and 0.8 or 0.08)
			Style.SetTextColor(button.name, data.isPicked and "title" or "textDim")
			Style.SetTextColor(button.cost, "textDim")
			button.name:SetPoint("TOPLEFT", padding, -8)
			button.time:SetPoint("TOPLEFT", padding, -28)
			button.cost:ClearAllPoints()
			if isStacked then button.cost:SetPoint("TOPLEFT", padding, -48) else button.cost:SetPoint("TOPRIGHT", -padding, -28) end
		end
		self:SetSize(width, height)
		return height
	end
	return row
end
