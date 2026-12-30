-- The planner's General page: the minimap button, the tooltip text size and lines, the ready notice and when the planner
-- opens by itself. A page in the Fika window. Bound to
-- FikaPlannerDB.settings.

local _, Planner = ...
local Style = Planner.Style

local openWithKeys = {
	{ "openWithProfessionWindow", "With the profession window", "On that profession." },
	{ "openWithAuctionHouse", "With AH", "The mini planner, or the full window on your last tab once you expand it there." },
	{ "openWithVendor", "With a vendor", "The mini planner on its Vendor view." },
	{ "openWithTrainer", "With a trainer", "A trainer of one of your professions, on that profession." },
	{ "openWhileFishing", "While fishing", "The mini planner at your first cast." },
}

-- Zone ids of forever.warcraftlogs.com, in its own order.
local warcraftLogsZones = { 0, 3003, 3002, 3001 }
local warcraftLogsZoneNames = { "Site default", "Barrow Deeps", "Hyjal Summit", "Onyxia" }

local rollMinPrices = { 1000, 2500, 5000, 10000, 20000, 30000, 50000, 100000, 200000, 500000, 1000000 }

local function buildGeneralPage(page)
	local settings = FikaPlannerDB.settings
	local content = page.content
	local checkRows = {}
	local function save(key, value, onChange)
		settings[key] = value
		if onChange then onChange(value) end
		page:Render()
	end
	local function checkRow(section, key, label, tooltip, onChange, isChild)
		local row = section:Add(Style.CheckRow(content, label, function(isChecked) save(key, isChecked, onChange) end, tooltip), isChild)
		checkRows[key] = row
		return row
	end

	local window = Style.SettingsSection(content, "Minimap")
	checkRow(window, "isMinimapButtonHidden", "Hide the minimap button", "/fp still opens the planner.", Planner.SetMinimapButtonHidden)

	local opens = Style.SettingsSection(content, nil, 2)
	opens.isBesideCaption = true
	checkRow(opens, "opensByItself", "Open by itself", "Off: only /fp, the minimap button and the book button on a window open it.")
	for _, openWith in ipairs(openWithKeys) do checkRow(opens, openWith[1], openWith[2], openWith[3], nil, true) end

	local tooltips = Style.SettingsSection(content, "Tooltips")
	local textSize
	textSize = tooltips:Add(Style.SliderRow(content, "Text size", 12, 18, 1, function(value) return tostring(math.floor(value + 0.5)) end,
		function(value)
			save("tooltipTextSize", math.floor(value + 0.5), Style.SetGameTooltipTextSize)
			-- A Hearthstone as the example: every character has it, so it shows at once at the new size.
			GameTooltip:SetOwner(textSize.slider, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(6948)
			GameTooltip:Show()
		end))
	-- A drag can leave the thin slider and end outside it, or the page can close, while the example shows.
	local function hideExample(slider) if GameTooltip:IsOwned(slider) and not slider:IsMouseOver() then GameTooltip:Hide() end end
	textSize.slider:HookScript("OnLeave", hideExample)
	textSize.slider:HookScript("OnMouseUp", hideExample)
	textSize.slider:HookScript("OnHide", function(slider) if GameTooltip:IsOwned(slider) then GameTooltip:Hide() end end)
	checkRow(tooltips, "showPeopleInTooltips", "Your People tags and notes on players",
		"Hover a player you saved on the People tab: their tooltip shows the tags and note you gave them.", Planner.HookPeopleTooltip)
	checkRow(tooltips, "showDisenchantInTooltips", "AH price, craft cost and disenchant value",
		"Item tooltips compare today's AH price with the usual price and show craft cost. Craft saving compares with buying at AH. Craft profit and disenchant value account for the 5% cut. Press Shift for each material.",
		Planner.HookDisenchantTooltip)

	local rolls = Style.SettingsSection(content, "Loot rolls", 2)
	checkRow(rolls, "showRollPrices", "AH price on valuable rolls",
		"A gold tag beside the roll and one sound, also in combat. Not on items that bind on pickup. Gear with a random suffix needs a full AH scan of the last 3 days.")
	local rollMinPrice = rolls:Add(Style.SliderRow(content, "Worth at least", 1, #rollMinPrices, 1,
		function(step) return Style.GoldText(rollMinPrices[math.floor(step + 0.5)]) end,
		function(step) save("rollMinPrice", rollMinPrices[math.floor(step + 0.5)]) end), true)
	local rollVendorRatio = rolls:Add(Style.SliderRow(content, "Compared with a vendor", 1, 10, 1,
		function(ratio) return "at least " .. math.floor(ratio + 0.5) .. "x" end,
		function(ratio) save("rollVendorRatio", math.floor(ratio + 0.5)) end), true)

	local warcraftLogs = Style.SettingsSection(content, "Warcraft Logs link", "wide")
	local zone = warcraftLogs:Add(Style.SegmentRow(content, "Opens on", warcraftLogsZoneNames,
		function(index) save("warcraftLogsZone", warcraftLogsZones[index]) end))

	local sections = { window, opens, tooltips, rolls, warcraftLogs }
	page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
	function page:Render()
		textSize:SetValue(settings.tooltipTextSize)
		for step, price in ipairs(rollMinPrices) do if price == settings.rollMinPrice then rollMinPrice:SetValue(step) end end
		rollVendorRatio:SetValue(settings.rollVendorRatio)
		rollMinPrice:SetEnabled(settings.showRollPrices)
		rollVendorRatio:SetEnabled(settings.showRollPrices)
		for index, zoneID in ipairs(warcraftLogsZones) do
			if zoneID == settings.warcraftLogsZone then zone.segment:Select(index) end
		end
		for key, row in pairs(checkRows) do row:SetChecked(settings[key]) end
		for _, openWith in ipairs(openWithKeys) do checkRows[openWith[1]]:SetEnabled(settings.opensByItself) end
		Style.LayoutSettings(self, sections)
	end
end

function Planner.RegisterSettings()
	local general = Style.SettingsPage("General", buildGeneralPage)
	local fishKey = Planner.FishingKeyPage()
	Fika.RegisterPage("FikaPlanner", "General", general)
	Fika.RegisterPage("FikaPlanner", "Fish key", fishKey)
	Fika.RegisterPlanner({ Build = Planner.BuildWindowHidden, Open = Planner.OpenByPlayer })
end

-- The gear menu's All settings, and the fishing bar's Key settings (pageName "Fish key").
function Planner.OpenSettings(pageName)
	Fika.OpenWindow("FikaPlanner", pageName or "General")
end
