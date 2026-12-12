-- The planner's General page: window scale, the minimap button, the tooltip lines, the ready notice and when the planner
-- opens by itself. With Fika it is a page in the Fika window, else Options > AddOns > Fika Planner. Bound to
-- ForeverPlannerDB.settings.

local _, Planner = ...
local Style = Planner.Style
local settingsCategory, fishKeyCategory

local openWithKeys = {
	{ "openWithProfessionWindow", "With the profession window", "On that profession." },
	{ "openWithAuctionHouse", "With AH", "The mini planner, or the full window on your last tab once you expand it there." },
	{ "openWithVendor", "With a vendor", "The mini planner on Selling." },
	{ "openWithTrainer", "With a trainer", "A trainer of one of your professions, on that profession." },
	{ "openWhileFishing", "While fishing", "The mini planner at your first cast." },
}

local function buildGeneralPage(page)
	local settings = ForeverPlannerDB.settings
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

	local window = Style.SettingsSection(content, "Window")
	local scale = window:Add(Style.SliderRow(content, "Window scale", 0.6, 1.25, 0.05, function(value) return math.floor(value * 100 + 0.5) .. "%" end,
		function(value) save("windowScale", math.floor(value * 20 + 0.5) / 20, Planner.ApplyWindowScale) end))
	checkRow(window, "isMinimapButtonHidden", "Hide the minimap button", "/fp still opens the planner.", Planner.SetMinimapButtonHidden)

	local opens = Style.SettingsSection(content, nil, 2)
	opens.isBesideCaption = true
	checkRow(opens, "opensByItself", "Open by itself", "Off: only /fp, the minimap button and the book button on a window open it.")
	for _, openWith in ipairs(openWithKeys) do checkRow(opens, openWith[1], openWith[2], openWith[3], nil, true) end

	local tooltips = Style.SettingsSection(content, "Tooltips")
	checkRow(tooltips, "showPeopleInTooltips", "People line on players",
		"A saved player's tags and note. Off: no planner code runs on unit tooltips after a /reload.", Planner.HookPeopleTooltip)
	checkRow(tooltips, "showDisenchantInTooltips", "AH usual and Disenchant lines on items",
		"AH usual and the price now against it. What the materials of one disenchant sell for at AH, after the cut. Hold Shift for each material. Off: no planner code runs on item tooltips after a /reload.",
		Planner.HookDisenchantTooltip)

	local notices = Style.SettingsSection(content, "Notices")
	notices:Add(Style.ButtonRow(content, "Ready notice", "Test and move", function()
		-- In combat the test only prints why: the window stays.
		if InCombatLockdown() then
			Planner.TestNotices()
			return
		end
		if Fika and Fika.CloseWindow then Fika.CloseWindow() end
		if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
		Planner.TestNotices()
	end, "Shows the ready notice with your crafts as an example. Drag it where you want it."))

	local sections = { window, opens, tooltips, notices }
	page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
	function page:Render()
		scale:SetValue(settings.windowScale)
		for key, row in pairs(checkRows) do row:SetChecked(settings[key]) end
		for _, openWith in ipairs(openWithKeys) do checkRows[openWith[1]]:SetEnabled(settings.opensByItself) end
		Style.LayoutSettings(self, sections)
	end
end

function Planner.RegisterSettings()
	local general = Style.SettingsPage("General", buildGeneralPage)
	local fishKey = Planner.FishingKeyPage()
	if Fika and Fika.RegisterPage then
		Fika.RegisterPage("ForeverPlanner", "General", general)
		Fika.RegisterPage("ForeverPlanner", "Fish key", fishKey)
		Fika.OpenPlanner = function()
			if not Planner.IsWindowShown() then Planner.ToggleWindow() end
		end
		return
	end
	settingsCategory = Settings.RegisterCanvasLayoutCategory(general, "Fika Planner")
	Settings.RegisterAddOnCategory(settingsCategory)
	fishKeyCategory = Settings.RegisterCanvasLayoutSubcategory(settingsCategory, fishKey, "Fish key")
end

-- The gear menu's All settings, and the fishing bar's Key settings (pageName "Fish key").
function Planner.OpenSettings(pageName)
	if Fika and Fika.OpenWindow then
		Fika.OpenWindow("ForeverPlanner", pageName or "General")
	else
		Settings.OpenToCategory((pageName and fishKeyCategory or settingsCategory):GetID())
	end
end
