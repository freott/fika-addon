-- The bottom bar of a Gear view that picks things to buy: what is picked, your gold, what is left to buy and what stays
-- after it, and the button that buys one item after another at AH (Planner.BuyActionBarState).

local _, Planner = ...
local Style = Planner.Style
local barHeight, buttonWidth, amountGap = 53, 340, 26

-- bar.Refresh(pickedText, rows): rows from Planner.PriceShoppingRows, nil without picks.
function Planner.CreateBuyBar(parent)
	local bar = CreateFrame("Frame", nil, parent)
	bar:SetHeight(barHeight)
	bar:SetPoint("BOTTOMLEFT")
	bar:SetPoint("BOTTOMRIGHT")
	bar.isBuyBar = true
	local line = Style.Hairline(bar)
	line:SetPoint("TOPLEFT")
	line:SetPoint("TOPRIGHT")
	bar.picked = Style.Text(bar, Style.size.body, "text", true)
	bar.picked:SetPoint("LEFT", bar, "BOTTOMLEFT", 0, 20)
	bar.button = Style.Button(bar, "", "primary", function()
		local state = bar.state
		if not state or not state.isEnabled then return end
		if state.mode == "vendor" then Planner.BuyFromMerchant(state.offers) else Planner.StartPurchase(state.purchase) end
		Planner.RefreshWindow()
	end, nil, 40)
	bar.button:SetPoint("BOTTOMRIGHT")
	Style.SetTooltip(bar.button, function() return bar.tooltipTitle, bar.tooltip end)
	Planner.HoldWhileHovered(bar.button)
	local measure = Style.Text(bar, Style.size.body, "text", true)
	measure:Hide()
	-- Right to left before the button.
	bar.amounts = {}
	for index, label in ipairs({ "Left after", "To buy", "Your gold" }) do
		local amount = { label = Style.Text(bar, Style.size.body, "textDim"), value = Style.Text(bar, Style.size.body, "text", true) }
		amount.label:SetText(label)
		amount.label:SetPoint("RIGHT", amount.value, "LEFT", -8, 0)
		bar.amounts[index] = amount
	end

	function bar.Refresh(pickedText, rows)
		bar.picked:SetText(pickedText)
		local toBuy, unpriced = 0, 0
		for _, row in ipairs(rows or {}) do
			if row.buy > 0 then
				if row.total then toBuy = toBuy + row.total else unpriced = unpriced + 1 end
			end
		end
		local left = GetMoney() - toBuy
		local texts = { left < 0 and Style.Colorize("redHi", "-" .. Style.GoldText(-left, "plain")) or Style.GoldText(left),
			Style.GoldText(toBuy) .. (unpriced > 0 and Style.Colorize("amber", " + " .. unpriced .. " no price") or ""), Style.GoldText(GetMoney()) }
		local newState = rows and Planner.BuyActionBarState(rows)
		-- A vendor pattern goes first in Professions; here it does not hold up what AH sells.
		if newState and newState.mode == "away" and newState.second and newState.second.mode == "ah" then newState = newState.second end
		local state = Planner.HoldBuyTarget(bar, newState)
		local right = state and buttonWidth + amountGap or 0
		for index, amount in ipairs(bar.amounts) do
			amount.value:SetText(texts[index])
			-- Your gold also shows without picks: the cost bars are read against it.
			local isShown = rows ~= nil or index == #bar.amounts
			amount.value:SetShown(isShown)
			amount.label:SetShown(isShown)
			if isShown then
				amount.value:SetPoint("RIGHT", bar, "BOTTOMRIGHT", -right, 20)
				right = right + math.ceil(amount.value:GetStringWidth()) + 8 + math.ceil(amount.label:GetStringWidth()) + amountGap
			end
		end
		bar.state = state
		bar.button:SetShown(state ~= nil)
		if not state then return end
		-- Too long for the button: the price goes first (the row shows it), then the label takes its short form.
		local label, priceText = state.label, state.price and Style.GoldText(state.price, "plain") or nil
		local function fits(text) return Style.StringWidth(measure, text) + 36 <= buttonWidth end
		if priceText and not fits(label .. "  " .. priceText) then priceText = nil end
		if not fits(label) then label = state.shortLabel end
		bar.button:SetLabel(label, priceText)
		bar.button:SetWidth(buttonWidth)
		bar.button:SetEnabled(state.isEnabled)
		bar.tooltip = state.blocker or not state.isEnabled and state.title or nil
		bar.tooltipTitle = (label ~= state.label or bar.tooltip) and state.label or nil
	end
	return bar
end
