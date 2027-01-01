-- The Route page in the Fika window: every camp with its levels and mobs, and the switches.
local _, grinder = ...
local Style = Fika.Style
-- BUTTONS_WIDTH: the arrow that opens the other camps, and the pin.
local LEVELS_X, NAME_X, MOBS_X, BUTTONS_WIDTH = 34, 92, 300, 68

local function createCampRow(parent, camp, campIndex)
    local row = CreateFrame("Button", nil, parent)
    row.currentFill = Style.Fill(row, "BACKGROUND", "gold", 0.12)
    row.currentFill:SetPoint("TOPLEFT", -16, 0)
    row.currentFill:SetPoint("BOTTOMRIGHT", 16, 0)
    row.done = grinder.CreateDoneBox(row)
    row.done:SetPoint("LEFT")
    local levels = Style.Text(row, Style.size.body, "gold", true)
    levels:SetPoint("LEFT", LEVELS_X, 0)
    levels:SetText(camp.minLevel .. "-" .. camp.maxLevel)
    row.name = Style.Text(row, Style.size.body, "text", true)
    row.name:SetPoint("BOTTOMLEFT", row, "LEFT", NAME_X, 1)
    row.zone = Style.Text(row, Style.size.caption, "textDim")
    row.zone:SetPoint("TOPLEFT", row, "LEFT", NAME_X, -1)
    row.mobs = Style.Wrap(Style.Text(row, Style.size.body, "textDim"))
    row.mobs:SetJustifyV("MIDDLE")
    row.mobs:SetPoint("LEFT", MOBS_X, 0)
    -- The camp of this step: the recommended one or the player's pick.
    function row:FillCamp()
        self.camp = grinder.CampAt(campIndex)
        self.name:SetText(self.camp.name)
        self.zone:SetText(self.camp.zone)
        self.mobs:SetText(grinder.MobsText(self.camp))
    end
    row:FillCamp()
    row.pinButton = Style.GlyphButton(row, "pin", function() Fika.ShowMapPin(row.camp.mapID, row.camp.x, row.camp.y) end)
    row.pinButton:SetPoint("RIGHT")
    row.pinButton:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Show on map", 1, 1, 1)
        GameTooltip:Show()
    end)
    row.pinButton:HookScript("OnLeave", function() GameTooltip:Hide() end)
    if camp.options then
        row.openButton = Style.GlyphButton(row, "chevron", function()
            row.isOpen = not row.isOpen
            row.openButton.glyph:SetRotation(row.isOpen and 0 or math.pi)
            grinder.page:Render()
        end)
        row.openButton.glyph:SetRotation(math.pi)
        row.openButton:SetPoint("RIGHT", row.pinButton, "LEFT", -2, 0)
        row.openButton:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Other camps for these levels (" .. #camp.options .. ")", 1, 1, 1)
            GameTooltip:Show()
        end)
        row.openButton:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    row:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        grinder.GoToCamp(campIndex)
        grinder.SetOn(true)
    end)
    Style.AddHighlight(row, 0.05)
    row:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.camp.name, 1, 1, 1)
        if self.camp.warning then GameTooltip:AddLine(self.camp.warning, 0.95, 0.76, 0.31, true) end
        GameTooltip:AddLine(self.camp.spawns .. " spawn points: more means less waiting", 1, 1, 1, true)
        for _, quest in ipairs(camp.quests or {}) do
            if quest.isAcceptedHere then GameTooltip:AddLine("Quest tip: " .. quest.name .. ", from " .. quest.giver.name, 0.29, 0.87, 0.5, true) end
        end
        for _, total in ipairs(grinder.MeasuredCamps()) do
            if total.camp == self.camp.name then
                GameTooltip:AddLine("You measured " .. grinder.Grouped(grinder.PerHour(total.xp, total.seconds)) .. " XP/h in " .. grinder.TimeText(total.seconds), 1, 1, 1, true)
            end
        end
        GameTooltip:AddLine("Click to go here now", 0.71, 0.72, 0.75)
        GameTooltip:Show()
    end)
    row:HookScript("OnLeave", function() GameTooltip:Hide() end)
    function row:Measure(width)
        self.mobs:SetWidth(width - MOBS_X - BUTTONS_WIDTH)
        return math.max(52, math.ceil(self.mobs:GetStringHeight()) + 16)
    end
    return row
end

-- The camps to choose from, under their step while it is open. The rows are made the first time.
local function createOptionBlock(parent, campIndex)
    local block = CreateFrame("Frame", nil, parent)
    block.rows = {}
    block:Hide()
    local function pick(camp)
        grinder.PickCamp(campIndex, camp)
        grinder.Refresh()
        -- Refresh waits for the end of a fight.
        grinder.page:Render()
    end
    function block:Measure(width)
        return grinder.FillOptionRows(self.rows, self, campIndex, width, pick, function(row, top) row:SetPoint("TOPLEFT", 0, -6 - top) end) + 12
    end
    return block
end

grinder.page = Style.SettingsPage("Route", function(page)
    local content = page.content
    local switches = Style.SettingsSection(content, nil, "wide", true)
    local isOn = switches:Add(Style.CheckRow(content, "Show the step box on this character", function(isChecked) grinder.SetOn(isChecked) end,
        "One step at a time: the camp for your level, and an arrow to it."))
    local function setting(key, label, tooltip)
        local row = switches:Add(Style.CheckRow(content, label, function(isChecked)
            grinder.settings[key] = isChecked
            grinder.BuildSteps()
            grinder.Listen()
            grinder.Refresh()
        end, tooltip), true)
        row.key = key
        return row
    end
    local children = {
        setting("isArrowOn", "Arrow", "Points to the camp or the quest giver. Hidden in a fight and when you are there."),
        setting("areTipsOn", "Quest tips", "Quests for the same mobs, close to the way, that need no other quest first."),
        setting("isBuffOn", "Onyxia buff", "Sends you to Undercity or Orgrimmar when Rallying Cry of the Dragonslayer is missing or has under 10 min left. You can get it in any capital city."),
        setting("isMeasuring", "Measure XP per hour", "Saves XP, kills, time, coins and deaths for each camp, and the time each level took, on this computer only. See Measured."),
        setting("isHiddenAtEnd", "Hide when the route is done"),
    }
    local route = Style.SettingsSection(content, grinder.route.title, "wide", true)
    page.campRows = {}
    page.optionBlocks = {}
    for campIndex, camp in ipairs(grinder.route.camps) do
        page.campRows[campIndex] = route:Add(createCampRow(content, camp, campIndex))
        if camp.options then page.optionBlocks[campIndex] = route:Add(createOptionBlock(content, campIndex), true) end
    end
    local sections = { switches, route }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        isOn:SetChecked(grinder.IsOn())
        for _, row in ipairs(children) do
            row:SetChecked(grinder.settings[row.key])
            row:SetEnabled(grinder.IsOn())
        end
        local step = grinder.IsOn() and grinder.CurrentStep()
        for campIndex, row in ipairs(self.campRows) do
            local isDone = UnitLevel("player") >= grinder.route.camps[campIndex].maxLevel
            row.currentFill:SetShown(step and step.campIndex == campIndex or false)
            row.done:SetDone(isDone)
            row:FillCamp()
            if self.optionBlocks[campIndex] then self.optionBlocks[campIndex]:SetShown(row.isOpen == true) end
            row:SetAlpha(isDone and 0.6 or 1)
        end
        Style.LayoutSettings(self, sections)
    end
end)
Fika.RegisterPage("FikaGrinder", "Route", grinder.page)
