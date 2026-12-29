-- The steps of the Combinations run, which finds the pieces that are an upgrade only together (SimGroups.lua).

local _, Planner = ...
local Style = Planner.Style

-- The steps to find the groups. onResults(text) takes the paste: it returns what is wrong, or nil. steps.Open(plan, ownership)
-- shows them; steps.Update(plan, ownership) brings the pieces up to date while they are open.
function Planner.BuildSimGroupSteps(parent, onResults)
	local steps = Planner.CreateSimSteps(parent, "Sim combinations")
	-- The pieces it tries, by slot; a green check on the ones you have.
	local pieces = CreateFrame("Frame", nil, steps)
	pieces:SetHeight(54)
	local labels, icons = {}, {}
	local textBox = steps.CopyBox()
	local results = steps.PasteBox(function(text)
		local problem = onResults(text)
		steps.SetMessage(problem or "")
		if not problem then steps.Close() end
	end, function()
		-- A Drops result, megabytes of it, is the wrong file: enough read to say so.
		return function(text) return Planner.HasAllSimGroups(text) or Planner.HasAllSimUpgrades(text) end
	end)
	steps.AddStep("Copy the pieces to try", { pieces, textBox })
	-- The site keeps the pieces of the last run, so they are cleared first.
	steps.AddStep("Add them on wowsims", { steps.Path({ "Upgrades", "Combinations", "Clear Items", "Import From Bags", "Paste" }) })
	local once = Style.Text(steps, Style.size.body, "textDim")
	once:SetHeight(20)
	once:SetText("No Top results there? Turn on " .. Style.Colorize("amber", "Show power tools") .. " in the site's options.")
	steps.AddStep("Sim every full set", { steps.Path({ "Top results", "All", "Find best combination" }), once })
	steps.AddStep("Paste the result here", { steps.Path({ "Results", "Export CSV", "Open in Notepad", "Copy all" }), results })
	steps.Finish()

	function steps.Update(plan, ownership)
		local found = Planner.SimGroupPieces(plan, ownership)
		if not found then
			steps.Close(true)
			return
		end
		local left, iconCount = 0, 0
		for index, slot in ipairs(found.slots) do
			labels[index] = labels[index] or Style.Text(pieces, Style.size.caption, "faint")
			labels[index]:SetText(slot.name)
			labels[index]:ClearAllPoints()
			labels[index]:SetPoint("TOPLEFT", left, 0)
			labels[index]:Show()
			for itemIndex, item in ipairs(slot.items) do
				iconCount = iconCount + 1
				icons[iconCount] = icons[iconCount] or Planner.GearItemIcon(pieces, 30)
				icons[iconCount]:ClearAllPoints()
				icons[iconCount]:SetPoint("TOPLEFT", left + (itemIndex - 1) * 34, -22)
				icons[iconCount]:SetItem(item.itemID)
				icons[iconCount]:SetOwned(item.isOwned)
			end
			left = left + math.max(#slot.items * 34, math.ceil(labels[index]:GetStringWidth()) + 4) + 10
		end
		for index = #found.slots + 1, #labels do labels[index]:Hide() end
		for index = iconCount + 1, #icons do icons[index]:Hide() end
		textBox:UpdateCopyText(found.text)
	end
	function steps.Open(plan, ownership)
		steps.SetMessage("")
		steps.Update(plan, ownership)
		steps.ShowCard(true)
		textBox:SetFocus()
	end
	return steps
end
