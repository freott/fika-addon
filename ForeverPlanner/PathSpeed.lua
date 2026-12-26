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
-- minute or 5% of the time, 0.20g). comparedCost: with what you bought for your path as paid. One that lacks a price never is as good as one that has them all.
local function isAsGood(path, other)
	return (other.isUnpriced or not path.isUnpriced) and path.seconds <= other.seconds + math.max(60, other.seconds * 0.05)
		and (path.comparedCost or path.cost) <= (other.comparedCost or other.cost) + Planner.smallGold
end
-- As good, and the other is not, or it is behind in one and ahead in none.
local function isBetter(path, other)
	if not isAsGood(path, other) then return false end
	local cost, otherCost = path.comparedCost or path.cost, other.comparedCost or other.cost
	return not isAsGood(other, path) or path.seconds <= other.seconds and cost <= otherCost and (path.seconds < other.seconds or cost < otherCost)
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

-- How another path differs from yours, one row per recipe: { rows, small, same, yours, other }.
-- A row: { step, yours, other }, in the order the paths reach it; a part: { crafts, seconds, profit, makes (what it makes for itself, as text) }, nil without the
-- recipe, profit nil without a price. same: { count, yours, other }, the recipes with the same crafts and profit in both; small:
-- those with the smallest differences past compareRowLimit, so the panel fits under the buttons on a 1080p screen.
-- yours and other: the whole paths, with the ranksCost no row has.
local compareRowLimit = 11
function Planner.CompareSpeeds(yourSteps, otherSteps, skill, ranksCost)
	local rows, rowByKey = {}, {}
	local function addTo(part, step)
		local cost = Planner.StepCost(step, skill)
		part.crafts, part.seconds = part.crafts + Planner.CraftsLeft(step, skill), part.seconds + Planner.StepSeconds(step, skill)
		part.profit = cost and part.profit and part.profit - cost or nil
	end
	local function newPart() return { crafts = 0, seconds = 0, profit = 0 } end
	local totals = { yours = newPart(), other = newPart() }
	for _, side in ipairs({ { "yours", yourSteps }, { "other", otherSteps } }) do
		for _, step in ipairs(side[2]) do
			local key = step.spellID
			local row = rowByKey[key]
			if not row then
				row = { step = step, from = step.from, index = #rows + 1 }
				rows[#rows + 1], rowByKey[key] = row, row
			end
			row.from, row[side[1]] = math.min(row.from, step.from), row[side[1]] or newPart()
			addTo(row[side[1]], step)
			row[side[1]].makes = step.makes and Planner.MakesText(step.makes) or row[side[1]].makes
			totals[side[1]].crafts = totals[side[1]].crafts + Planner.CraftsLeft(step, skill)
		end
		local numbers = Planner.SpeedNumbers(side[2], skill, ranksCost)
		totals[side[1]].seconds, totals[side[1]].profit = numbers.seconds, not numbers.isUnpriced and -numbers.cost or nil
	end
	local function newSum() return { count = 0, yours = newPart(), other = newPart() } end
	local function addToSum(sum, row)
		sum.count = sum.count + 1
		for _, name in ipairs({ "yours", "other" }) do
			local part = row[name]
			if part then
				sum[name].crafts, sum[name].seconds = sum[name].crafts + part.crafts, sum[name].seconds + part.seconds
				sum[name].profit = sum[name].profit and part.profit and sum[name].profit + part.profit or nil
			end
		end
	end
	local same, small, changed = newSum(), newSum(), {}
	for _, row in ipairs(rows) do
		local yours, other = row.yours, row.other
		local profitChange = (other and other.profit or 0) - (yours and yours.profit or 0)
		if yours and other and yours.crafts == other.crafts and (yours.profit ~= nil) == (other.profit ~= nil) and math.abs(profitChange) < 100
			and math.abs(yours.seconds - other.seconds) < 1 then
			addToSum(same, row)
		else
			-- A minute counts like 0.17g, as in Balanced.
			row.size = math.abs(profitChange) + 28 * math.abs((other and other.seconds or 0) - (yours and yours.seconds or 0))
			changed[#changed + 1] = row
		end
	end
	if #changed > compareRowLimit then
		table.sort(changed, function(left, right)
			if left.size ~= right.size then return left.size > right.size end
			return left.index < right.index
		end)
		for _ = compareRowLimit + 1, #changed do addToSum(small, table.remove(changed)) end
	end
	table.sort(changed, function(left, right)
		if left.from ~= right.from then return left.from < right.from end
		return left.index < right.index
	end)
	return { rows = changed, small = small, same = same, yours = totals.yours, other = totals.other, ranksCost = ranksCost }
end

-- "3 s", "1.5 s": one cast.
local function castText(seconds) return (string.format("%.1f", seconds):gsub("%.0$", "")) .. " s" end

-- A row's craft time: seconds under a minute, where "1 min" would hide the difference.
local function partTimeText(seconds)
	return seconds < 60 and math.floor(seconds + 0.5) .. " s" or Planner.CraftTimeText(seconds)
end

-- The panel under a speed button that is not yours: Planner.CompareSpeeds as a table, yours left, the button's path right.
local function createComparePanel(parent)
	local panel = CreateFrame("Frame", nil, parent)
	panel:SetFrameStrata("TOOLTIP")
	panel:SetClampedToScreen(true)
	panel:Hide()
	Style.Popover(panel)
	panel.rules, panel.texts, panel.icons = {}, {}, {}
	local padding, iconSize, columnGap, sideGap = 16, 20, 16, 28
	-- compare: Planner.CompareSpeeds; labels: the names of both speeds.
	function panel:Fill(compare, yourLabel, otherLabel, minWidth, measures)
		local textCount, iconCount, ruleCount = 0, 0, 0
		-- anchor: "TOPLEFT", "TOPRIGHT" or "TOP", the point of the text that sits at x.
		local function text(value, anchor, x, y, colorName, isSemibold, size)
			textCount = textCount + 1
			local fontString = self.texts[textCount] or Style.Text(self, Style.size.body)
			self.texts[textCount] = fontString
			fontString:SetFontObject(Style.FontObject(size or Style.size.body, isSemibold))
			Style.SetTextColor(fontString, colorName or "text")
			fontString:SetWidth(0)
			fontString:SetText(value)
			fontString:ClearAllPoints()
			fontString:SetPoint(anchor, self, "TOPLEFT", x, -y)
			fontString:Show()
			return fontString
		end
		local function rule(y)
			ruleCount = ruleCount + 1
			local line = self.rules[ruleCount] or Style.Hairline(self, 0.1)
			self.rules[ruleCount] = line
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", padding, -y)
			line:SetPoint("TOPRIGHT", -padding, -y)
			line:Show()
		end
		local function moneyText(profit) return profit and Style.GoldText(profit, "profit") or Style.Colorize("amber", "No price") end
		-- Each column as wide as its widest text, in both paths, so no number touches the next.
		local crafts, times, profits = 0, 0, 0
		local function measurePart(numbers)
			if not numbers then return end
			crafts = math.max(crafts, Style.StringWidth(measures.bodySemibold, "×" .. numbers.crafts))
			times = math.max(times, Style.StringWidth(measures.bodySemibold, partTimeText(numbers.seconds)))
			profits = math.max(profits, Style.StringWidth(measures.bodySemibold, moneyText(numbers.profit)))
		end
		for _, row in ipairs({ compare, compare.same, compare.small, unpack(compare.rows) }) do
			measurePart(row.yours)
			measurePart(row.other)
		end
		crafts, times, profits = math.ceil(math.max(crafts, 48)), math.ceil(math.max(times, 40)), math.ceil(math.max(profits, 48))
		local partWidth, castWidth = crafts + times + profits + 2 * columnGap, 48
		local width = math.max(minWidth, 2 * padding + iconSize + 8 + 190 + castWidth + 2 * partWidth + 2 * sideGap)
		local otherRight = width - padding
		local yourRight = otherRight - partWidth - sideGap
		local castRight = yourRight - partWidth - sideGap
		local nameLeft = padding + iconSize + 8
		local nameWidth = castRight - castWidth - 8 - nameLeft
		local function part(numbers, right, y, isTotal)
			local timeRight = right - profits - columnGap
			local craftsRight = timeRight - times - columnGap
			if not numbers or numbers.crafts == 0 and not isTotal then
				text("–", "TOPRIGHT", craftsRight, y, "faint")
				return
			end
			text("×" .. numbers.crafts, "TOPRIGHT", craftsRight, y, "text", isTotal)
			text(partTimeText(numbers.seconds), "TOPRIGHT", timeRight, y, isTotal and "text" or "textDim", isTotal)
			text(moneyText(numbers.profit), "TOPRIGHT", right, y, "text", isTotal)
		end
		-- The answer first: what the button's path gives against yours.
		local y = 14
		text(otherLabel .. " instead of " .. yourLabel, "TOPLEFT", padding, y, "title", true)
		local answer = { Planner.CraftTimeChangeText(compare.other.seconds - compare.yours.seconds) .. Style.Colorize("textDim", " time") }
		if compare.yours.profit and compare.other.profit then
			table.insert(answer, 1, Style.GoldText(compare.other.profit - compare.yours.profit, "profit") .. Style.Colorize("textDim", " profit"))
		end
		text(table.concat(answer, "    "), "TOPRIGHT", otherRight, y, "text", true)
		y = y + 34
		for _, side in ipairs({ { yourLabel .. " (yours)", yourRight }, { otherLabel, otherRight } }) do
			local right = side[2]
			text(side[1], "TOP", right - partWidth / 2, y, "gold", nil, Style.size.caption)
			text("Profit", "TOPRIGHT", right, y + 20, "textDim", nil, Style.size.caption)
			text("Time", "TOPRIGHT", right - profits - columnGap, y + 20, "textDim", nil, Style.size.caption)
			text("Crafts", "TOPRIGHT", right - profits - times - 2 * columnGap, y + 20, "textDim", nil, Style.size.caption)
		end
		text("Cast", "TOPRIGHT", castRight, y + 20, "textDim", nil, Style.size.caption)
		y = y + 42
		rule(y)
		y = y + 8
		for _, row in ipairs(compare.rows) do
			iconCount = iconCount + 1
			local icon = self.icons[iconCount] or Style.Icon(self, iconSize)
			self.icons[iconCount] = icon
			icon:SetIcon(Planner.StepIcon(row.step))
			icon:ClearAllPoints()
			icon:SetPoint("TOPLEFT", padding, -y)
			icon:Show()
			local lines = math.min(3, Style.LineCount(measures.body, row.step.recipe, nameWidth))
			Style.Wrap(text(row.step.recipe, "TOPLEFT", nameLeft, y), 3):SetWidth(nameWidth)
			text(castText(Planner.CraftSeconds(row.step.source)), "TOPRIGHT", castRight, y, "textDim")
			part(row.yours, yourRight, y)
			part(row.other, otherRight, y)
			y = y + math.max(26, lines * 20 + 6)
			-- What only one path makes itself, or both: its crafts are in that path's time.
			local yourMakes, otherMakes = row.yours and row.yours.makes, row.other and row.other.makes
			local notes = yourMakes == otherMakes and { yourMakes and "Also crafts " .. yourMakes } or {}
			if yourMakes ~= otherMakes then
				if yourMakes then notes[#notes + 1] = yourLabel .. " also crafts " .. yourMakes end
				if otherMakes then notes[#notes + 1] = otherLabel .. " also crafts " .. otherMakes end
			end
			for _, note in ipairs(notes) do
				text(note, "TOPLEFT", nameLeft, y - 5, "textDim", nil, Style.size.caption)
				y = y + 20
			end
		end
		local same, small = compare.same, compare.small
		for _, sum in ipairs({ { small, small.count == 1 and "1 other recipe" or small.count .. " other recipes" },
			{ same, same.count == 1 and "1 recipe is the same" or same.count .. " recipes are the same" } }) do
			if sum[1].count > 0 then
				text(sum[2], "TOPLEFT", padding, y, "textDim")
				part(sum[1].yours, yourRight, y)
				part(sum[1].other, otherRight, y)
				y = y + 26
			end
		end
		-- Books and quest items of the ranks have no recipe to stand with.
		if compare.ranksCost > 0 then
			text("Rank books", "TOPLEFT", padding, y, "textDim")
			for _, right in ipairs({ yourRight, otherRight }) do text(moneyText(-compare.ranksCost), "TOPRIGHT", right, y) end
			y = y + 26
		end
		rule(y + 2)
		y = y + 10
		text("All", "TOPLEFT", padding, y, "text", true)
		part(compare.yours, yourRight, y, true)
		part(compare.other, otherRight, y, true)
		for index = textCount + 1, #self.texts do self.texts[index]:Hide() end
		for index = iconCount + 1, #self.icons do self.icons[index]:Hide() end
		for index = ruleCount + 1, #self.rules do self.rules[index]:Hide() end
		self:SetSize(width, y + 34)
	end
	return panel
end

-- Skill up's paths: Cheapest, Balanced, Fastest, each with its craft time and profit; a click takes that path.
function Planner.CreateSpeedButtons(card, onPick)
	local row = CreateFrame("Frame", nil, card)
	row.buttons = {}
	-- Under the hovered button: how its path differs from yours. Made on the first hover, filled only while it shows.
	local function showCompare()
		local index = row.hovered
		local other, yours, yourIndex = index and row.speeds and row.speeds[index], nil, nil
		for speedIndex, speed in ipairs(row.speeds or {}) do
			if speed.isPicked then yours, yourIndex = speed, speedIndex end
		end
		if not (other and yours and other.steps and yours.steps) or other.isPicked or other.isHidden then
			if row.compare then row.compare:Hide() end
			return
		end
		row.compare = row.compare or createComparePanel(row)
		row.compare:Fill(Planner.CompareSpeeds(yours.steps, other.steps, row.speeds.skill, row.speeds.ranksCost), Planner.pathSpeeds[yourIndex].label,
			Planner.pathSpeeds[index].label, row.width, row.measures)
		row.compare:ClearAllPoints()
		row.compare:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, -8)
		row.compare:Show()
	end
	local function hideCompare()
		row.hovered = nil
		if row.compare then row.compare:Hide() end
	end
	row:SetScript("OnHide", hideCompare)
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
		button:HookScript("OnEnter", function()
			row.hovered = index
			showCompare()
		end)
		button:HookScript("OnLeave", hideCompare)
		-- Yours has no difference to show: what the numbers count.
		Style.SetTooltip(button, function()
			if not button.isPicked then return end
			return speed.label, "Time: all the crafting, with the materials you make yourself.\nProfit: what the crafts sell for, less materials, "
				.. "recipes and training.\n\nA path with no better time or profit is not shown."
		end)
		row.buttons[index] = button
	end
	-- speeds: { seconds, cost, isPicked, isHidden, steps } per button, and skill and ranksCost; the shown ones stand side by side from the left. The profit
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
		self.speeds, self.width, self.measures = speeds, width, measures
		if self.hovered then showCompare() end
		return height
	end
	return row
end
