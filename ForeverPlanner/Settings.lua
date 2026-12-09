-- The addon's page in the game settings (Options > AddOns > Fika Planner): window scale, the minimap
-- button and when the planner opens by itself. Native settings controls bound to ForeverPlannerDB.settings.

local _, Planner = ...
local settingsCategory

local function addSetting(key, label, onChange)
	local setting = Settings.RegisterAddOnSetting(settingsCategory, "ForeverPlanner_" .. key, key, ForeverPlannerDB.settings,
		type(Planner.settingDefaults[key]), label, Planner.settingDefaults[key])
	if onChange then setting:SetValueChangedCallback(function(_, value) onChange(value) end) end
	return setting
end

function Planner.RegisterSettings()
	settingsCategory = Settings.RegisterVerticalLayoutCategory("Fika Planner")
	local scaleOptions = Settings.CreateSliderOptions(0.6, 1.25, 0.05)
	scaleOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value) return math.floor(value * 100 + 0.5) .. "%" end)
	Settings.CreateSlider(settingsCategory, addSetting("windowScale", "Window scale", Planner.ApplyWindowScale), scaleOptions,
		"The size of the planner window, on top of the game's UI scale.")
	Settings.CreateCheckbox(settingsCategory, addSetting("isMinimapButtonHidden", "Hide the minimap button", Planner.SetMinimapButtonHidden),
		"/fp still opens the planner.")
	local opensByItself = addSetting("opensByItself", "Open by itself")
	local opensByItselfInitializer = Settings.CreateCheckbox(settingsCategory, opensByItself,
		"Off: only /fp, the minimap button and the book button on a window open it.")
	local function addOpensWith(key, label, tooltip)
		local initializer = Settings.CreateCheckbox(settingsCategory, addSetting(key, label), tooltip)
		-- Not proven in the Forever client, and a missing method here stops the file at load.
		if initializer and initializer.SetParentInitializer then
			initializer:SetParentInitializer(opensByItselfInitializer, function() return opensByItself:GetValue() end)
		end
	end
	addOpensWith("openWithProfessionWindow", "Open with the profession window", "On that profession.")
	addOpensWith("openWithAuctionHouse", "Open with AH", "The mini planner, or the full window on your last tab once you expand it there.")
	addOpensWith("openWithVendor", "Open with a vendor", "The mini planner on Selling.")
	addOpensWith("openWithTrainer", "Open with a trainer", "A trainer of one of your professions, on that profession.")
	addOpensWith("openWhileFishing", "Open while fishing", "The mini planner at your first cast.")
	Settings.CreateCheckbox(settingsCategory, addSetting("showPeopleInTooltips", "People line in player tooltips", Planner.HookPeopleTooltip),
		"A saved player's tags and note. Off: no planner code runs on unit tooltips after a /reload.")
	Settings.CreateCheckbox(settingsCategory, addSetting("showDisenchantInTooltips", "AH usual and Disenchant lines in item tooltips", Planner.HookDisenchantTooltip),
		"AH usual and the price now against it. What the materials of one disenchant sell for at AH, after the cut. Hold Shift for each material. Off: no planner code runs on item tooltips after a /reload.")
	Settings.CreateCheckbox(settingsCategory, addSetting("ignoreDisenchanting", "Ignore disenchanting", function()
		Planner.planVersion = Planner.planVersion + 1
		Planner.RequestRefresh("plan")
	end),
		"On: no disenchanting in bag marks, Selling or the Professions path. Off: gear that is not soulbound counts (an alt or a friend can disenchant it); soulbound gear only when this character has or plans Enchanting.")
	-- A button row: the ready notice to look at and move.
	if CreateSettingsButtonInitializer and SettingsPanel and SettingsPanel.GetLayout then
		local layout = SettingsPanel:GetLayout(settingsCategory)
		layout:AddInitializer(CreateSettingsButtonInitializer("Notices", "Test and move", function()
			HideUIPanel(SettingsPanel)
			Planner.TestNotices()
		end, "Shows the ready notice with your crafts as an example. Drag it where you want it, then click Done.", true))
	end
	Settings.RegisterAddOnCategory(settingsCategory)
	Planner.RegisterFishingKeyPage(settingsCategory)
end

function Planner.OpenSettings()
	Settings.OpenToCategory(settingsCategory:GetID())
end
