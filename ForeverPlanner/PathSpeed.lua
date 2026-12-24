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

-- What a better path saves: craft time from a minute on, else gold; nil when it saves neither.
function Planner.PathGainText(seconds, cost)
	if seconds >= 60 then return Planner.CraftTimeText(seconds) .. " faster" end
	return cost >= 100 and Style.GoldText(cost, "plain") .. " cheaper" or nil
end

-- Skill up's three paths: Cheapest, Balanced, Fastest, each with its craft time and what it costs; a click takes that path.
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
			return speed.label, "Time: all the crafting, with the materials you make yourself.\nGold: materials and recipes, less what a vendor or "
				.. "disenchanting pays back.\n\nAH sales are not counted, they may never come."
		end)
		row.buttons[index] = button
	end
	-- speeds: { seconds, cost, isPicked } per button. The gold goes under the time where one line is too narrow. Returns the height.
	function row:Fill(speeds, width, measures)
		local gap, padding = 8, 12
		local buttonWidth = math.floor((width - 2 * gap) / 3)
		local isStacked = false
		for index, data in ipairs(speeds) do
			local button = self.buttons[index]
			-- Not planned yet: empty for a frame, the buttons keep their place.
			-- Measure the texts set here: the client reads an empty font string back as nil.
			local timeText = data.seconds and Planner.CraftTimeText(data.seconds) or ""
			local costText = data.cost and Style.GlyphText("coin", "textDim") .. " " .. Style.GoldText(data.cost, "plain") or ""
			button.time:SetText(timeText)
			button.cost:SetText(costText)
			if 2 * padding + Style.StringWidth(measures.bodySemibold, timeText) + 12 + Style.StringWidth(measures.body, costText) > buttonWidth then
				isStacked = true
			end
		end
		local height = isStacked and 76 or 56
		for index, data in ipairs(speeds) do
			local button = self.buttons[index]
			button.isPicked = data.isPicked
			button:SetSize(buttonWidth, height)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", (index - 1) * (buttonWidth + gap), 0)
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
