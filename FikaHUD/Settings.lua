-- The addon's pages: Your buffs (the buff reminder), Group buffs (combat reminders), Biome items (BiomeItemsPage.lua),
-- Consumable bar and Pet status. They are pages in the Fika window, built at their first show.
local _, hud = ...
local Style = Fika.Style

-- Show in: a check box per place (hud.places) and, while it is on, a slider for the time left at which a buff counts as missing.
-- An off place keeps its row, so nothing moves. placesKey and secondsKey: the settings of the page.
local function showInRows(page, parent, placesKey, secondsKey)
    local row = CreateFrame("Frame", nil, parent)
    local headHeight, lineHeight, sliderX, valueWidth = 38, 38, 180, 124
    row.label = Style.Text(row, Style.size.body, "text")
    row.label:SetPoint("TOPLEFT", 0, -12)
    row.label:SetText("Show in")
    local sliderHead = Style.Text(row, Style.size.caption, "faint")
    sliderHead:SetPoint("TOPLEFT", sliderX, -14)
    sliderHead:SetText("Remind when time left is")
    row.lines = {}
    for index, place in ipairs(hud.places) do
        -- The name toggles the box too.
        local line = CreateFrame("Button", nil, row)
        line.placeKey = place.key
        line:SetPoint("TOPLEFT", 0, -headHeight - (index - 1) * lineHeight)
        line:SetSize(sliderX - 12, lineHeight)
        line.box = Style.Checkbox(line, function(isChecked)
            hud.SetReminderPlaceSetting(placesKey, place.key, isChecked)
            page:Render()
        end)
        line.box:SetPoint("LEFT")
        line:SetScript("OnClick", function() if line.box:IsEnabled() then line.box:Click() end end)
        line.label = Style.Text(line, Style.size.body, "text")
        line.label:SetPoint("LEFT", 30, 0)
        line.label:SetText(place.label)
        line.value = Style.Text(row, Style.size.body, "textDim")
        line.value:SetPoint("RIGHT", row, "TOPRIGHT", 0, -headHeight - (index - 0.5) * lineHeight)
        line.slider = Style.Slider(row)
        line.slider:SetPoint("LEFT", row, "TOPLEFT", sliderX, -headHeight - (index - 0.5) * lineHeight)
        line.slider:SetPoint("RIGHT", row, "TOPRIGHT", -valueWidth, -headHeight - (index - 0.5) * lineHeight)
        line.slider:SetMinMaxValues(1, #hud.warningSecondsStops)
        line.slider:SetValueStep(1)
        line.slider:EnableMouseWheel(false)
        local function show(stop)
            line.value:SetText(hud.WarningSecondsText(hud.warningSecondsStops[stop]))
            line.slider.track:SetProgress((stop - 1) / (#hud.warningSecondsStops - 1))
        end
        line.slider:SetScript("OnValueChanged", function(_, value, isUserInput)
            local stop = math.floor(value + 0.5)
            show(stop)
            if isUserInput then hud.SetReminderPlaceSetting(secondsKey, place.key, hud.warningSecondsStops[stop]) end
        end)
        line.slider:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Out of combat. A short buff counts at half its time at most.", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        line.slider:SetScript("OnLeave", function() GameTooltip:Hide() end)
        function line:SetSeconds(seconds)
            for stop, stopSeconds in ipairs(hud.warningSecondsStops) do
                if stopSeconds == seconds then
                    self.slider:SetValue(stop)
                    show(stop)
                end
            end
        end
        row.lines[index] = line
    end
    function row:Measure() return headHeight + #hud.places * lineHeight + 8 end
    function row:Render(settings, isEnabled)
        Style.SetTextColor(self.label, isEnabled and "text" or "faint")
        for _, line in ipairs(self.lines) do
            local isOn = settings[placesKey][line.placeKey] == true
            line.box:SetChecked(isOn)
            line.box:SetEnabled(isEnabled)
            Style.SetTextColor(line.label, isEnabled and "text" or "faint")
            line:SetSeconds(settings[secondsKey][line.placeKey])
            line.slider:SetShown(isOn)
            line.value:SetShown(isOn)
            line.slider:EnableMouse(isEnabled)
            line.slider:SetAlpha(isEnabled and 1 or 0.4)
            Style.SetTextColor(line.value, isEnabled and "textDim" or "faint")
        end
    end
    return row
end

-- The whole page is per character, so it stands once, beside the title.
local function addPerCharacterText(page)
    local perCharacter = Style.Text(page, Style.size.caption, "faint")
    -- The right end of the title row has the window's Scale and close button.
    perCharacter:SetPoint("LEFT", page.title, "RIGHT", 12, 0)
    perCharacter:SetText("This character only")
end

-- A Size slider. Returns the function that draws it.
local function addSizeRow(section, content, minSize, maxSize, readSize, saveSize)
    local size = section:Add(Style.SliderRow(content, "Size", minSize, maxSize, 1,
        function(value) return math.floor(value + 0.5) .. " px" end, function(value) saveSize(math.floor(value + 0.5)) end), true)
    return function(isOn)
        size:SetValue(readSize())
        size:SetEnabled(isOn)
    end
end

-- Your buffs, the buff reminder: Show with the places and in combat; the picks in one card, a chip per slot.
-- What a slot's tooltip says when it has no items of its own to list.
local slotTooltips = {
    food = "Well Fed food.",
    stones = "A stone or oil on each weapon.",
    hunterPet = "Your pet when none is out: Call Pet, or Revive Pet when it is dead. Not with Lone Wolf.",
    warlockPet = "Your demon when none is out. The one you had last, else the Imp.",
    healthstone = "Your highest rank, when your bags have none of it. Greyed without a Soul Shard.",
    firestone = "On your main hand, beside an oil. Creates your highest rank first when your bags have none.",
    manaGems = "One of each rank you know. They share a 2 min cooldown, so a long fight uses them all.",
    ammo = "Under 200 left, and in a city until your quiver is full. Click it at a vendor to buy.",
}

local function ShowSlotTooltip(chip)
    GameTooltip:SetOwner(chip, "ANCHOR_RIGHT")
    GameTooltip:AddLine(chip.label:GetText(), 1, 1, 1)
    GameTooltip:AddLine(slotTooltips[chip.key] or hud.ReminderRuleText(chip.slots[1].key, nil, chip.slots[1].itemKind == "selfBuff"), 0.65, 0.65, 0.65, true)
    local slotItems = {}
    for _, item in pairs(chip.key ~= "food" and hud.reminderData.items or {}) do
        if item.slot == chip.key then slotItems[#slotItems + 1] = item end
    end
    table.sort(slotItems, function(a, b)
        if a.requiredLevel ~= b.requiredLevel then return a.requiredLevel < b.requiredLevel end
        return a.name < b.name
    end)
    for _, item in ipairs(slotItems) do
        GameTooltip:AddDoubleLine(item.name, item.effect:gsub(", [^,]+$", "") .. ", level " .. item.requiredLevel, 1, 1, 1, 0.65, 0.65, 0.65)
    end
    GameTooltip:Show()
end

-- A slot's picture: the spell it casts, else its best item.
function hud.ReminderSlotIcon(slot)
    local rank = slot.ranks and slot.ranks[#slot.ranks]
    if slot.emptyTexture then return slot.emptyTexture end
    if rank and rank.itemID then return C_Item.GetItemIconByID(rank.itemID) end
    local spellID = slot.castSpellIDs and slot.castSpellIDs[1] or rank and rank.spellID
        or slot.itemKind == "imbue" and 8017
    if spellID then return C_Spell.GetSpellTexture(spellID) end
    local family = slot.itemKind == "poison" and hud.reminderData.poisonPerHand[slot.hand].family
    local isOilFirst = hud.reminderData.oilFirstClasses[select(2, UnitClass("player"))] == true
    local bestID, best
    for itemID, item in pairs(hud.reminderData.items) do
        local isInSlot = item.slot == slot.key or slot.itemKind ~= nil and item.kind == slot.itemKind and (not family or item.family == family)
            and (slot.itemKind ~= "stone" or (item.isOil == true) == isOilFirst)
        if isInSlot and (not best or item.value > best.value or item.value == best.value and itemID < bestID) then bestID, best = itemID, item end
    end
    return bestID and C_Item.GetItemIconByID(bestID)
end

local reminderPage = Style.SettingsPage("Your buffs", function(page)
    local content = page.content
    local checkRows = {}
    local function save(key, value)
        hud.SetReminderSetting(key, value)
        page:Render()
    end

    local main = Style.SettingsSection(content, nil, "wide", true)
    addPerCharacterText(page)
    local function checkRow(key, label, tooltip, isChild)
        checkRows[key] = main:Add(Style.CheckRow(content, label, function(isChecked) save(key, isChecked) end, tooltip), isChild)
    end
    checkRow("isReminderShown", "Show", "Icons above your action bars for missing buffs you can put on. Click one to put it on.")
    local places = main:Add(showInRows(page, content, "reminderPlaces", "reminderWarningSeconds"), true)
    checkRow("isReminderInCombat", "Show in combat",
        "The icons stay when a fight starts. One goes when its buff is on, and comes when a buff is lost. No food, pet or ammo in a fight.", true)
    if hud.HasMemberBuff() then
        checkRow("isReminderForMembers", "Show for group members",
            "An icon with the name of a group member in range who misses a buff you can give. Click to cast it on them. Not in a fight.", true)
    end
    local snooze = main:Add(Style.SliderRow(content, "Right-click hides an icon for", hud.reminderMinSnoozeMinutes, hud.reminderMaxSnoozeMinutes,
        hud.reminderSnoozeStepMinutes, function(value) return hud.SnoozeTimeText(math.floor(value + 0.5)) end,
        function(value) hud.SetReminderSetting("reminderSnoozeMinutes", math.floor(value + 0.5)) end), true)

    -- Rows: your class's own reminders, the basics, then each slot group of Data/Reminder.lua.
    local slotChips, groups = {}, {}
    local className, classFile = UnitClass("player")
    -- slots: what one chip turns on and off together (a stone on each hand).
    local function addChip(group, key, label, slots)
        local chip = Style.ToggleChip(content, function(self)
            for _, slot in ipairs(self.slots) do hud.SetReminderSlotChosen(slot, not self.isOn) end
            page:Render()
        end, hud.ReminderSlotIcon(slots[1]) or 134400)
        chip.key, chip.slots = key, slots
        chip:SetLabel(label)
        chip:SetScript("OnEnter", ShowSlotTooltip)
        chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
        group.chips[#group.chips + 1] = chip
        slotChips[#slotChips + 1] = chip
    end
    local atlas = GetClassAtlas(classFile:lower())
    local class = { label = className, iconAtlas = atlas and C_Texture.GetAtlasInfo(atlas) and atlas or nil, chips = {} }
    local basics = { label = "Basics", chips = {} }
    local stoneSlots = {}
    for _, slot in ipairs(hud.reminderData.slots) do
        if slot.itemKind == "stone" then
            stoneSlots[#stoneSlots + 1] = slot
        elseif slot.key == "food" or slot.itemKind == "poison" and slot.classFile == classFile then
            addChip(basics, slot.key, slot.label, { slot })
        elseif slot.classFile == classFile then
            addChip(class, slot.key, slot.label, { slot })
        end
    end
    addChip(basics, "stones", "Stones and oils", stoneSlots)
    if class.chips[1] then groups[1] = class end
    groups[#groups + 1] = basics
    for _, slotGroup in ipairs(hud.reminderData.slotGroups) do
        local group = { label = slotGroup.label, chips = {} }
        for _, slot in ipairs(hud.reminderData.slots) do
            if slot.group == slotGroup.key then addChip(group, slot.key, slot.label, { slot }) end
        end
        groups[#groups + 1] = group
    end
    local remindAbout = Style.SettingsSection(content, "Remind me about", "wide")
    local chipRow = remindAbout:Add(Style.ChipRow(content, 150))
    chipRow:SetGroups(groups)

    local sections = { main, remindAbout }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        local settings = hud.ReminderSettings()
        local isShown = settings.isReminderShown
        for key, row in pairs(checkRows) do
            row:SetChecked(settings[key])
            if key ~= "isReminderShown" then row:SetEnabled(isShown) end
        end
        places:Render(settings, isShown)
        snooze:SetValue(settings.reminderSnoozeMinutes)
        snooze:SetEnabled(isShown)
        for _, chip in ipairs(slotChips) do chip:SetOn(hud.IsReminderSlotChosen(FikaHUDDB, chip.slots[1])) end
        chipRow:SetEnabled(isShown)
        Style.LayoutSettings(self, sections)
    end
end)

-- Group buffs, the combat reminders: Show, the places, the size; the picks in two cards, out of combat and in combat.
local function ShowCombatReminderTooltip(chip)
    GameTooltip:SetOwner(chip, "ANCHOR_RIGHT")
    GameTooltip:AddLine(chip.buff.label, 1, 1, 1)
    GameTooltip:AddLine(hud.CombatReminderRuleText(chip.buff), 0.65, 0.65, 0.65, true)
    if chip.buff.excludes then GameTooltip:AddLine("Cannot be up together with " .. chip.buff.excludes .. ".", 0.65, 0.65, 0.65, true) end
    if chip.buff.note then GameTooltip:AddLine(chip.buff.note, 0.65, 0.65, 0.65, true) end
    GameTooltip:Show()
end

-- The class rows of a card, the same order in each.
local classOrder = { "own", "PRIEST", "DRUID", "MAGE", "PALADIN", "SHAMAN", "WARRIOR", "HUNTER", "WARLOCK" }

local combatReminderPage = Style.SettingsPage("Group buffs", function(page)
    local content = page.content
    addPerCharacterText(page)
    local main = Style.SettingsSection(content, nil, "wide", true)
    local show = main:Add(Style.CheckRow(content, "Show", function(isChecked)
        hud.SetReminderSetting("isCombatReminderShown", isChecked)
        page:Render()
    end, "An icon for each buff and debuff you picked that your group should keep up and that is missing. Never in a city or inn."))
    local places = main:Add(showInRows(page, content, "combatReminderPlaces", "combatReminderWarningSeconds"), true)
    local renderSize = addSizeRow(main, content, hud.combatReminderMinSize, hud.combatReminderMaxSize,
        function() return hud.ReminderSettings().combatReminderSize or hud.combatReminderDefaultSize end,
        hud.SetCombatReminderSize)

    -- A row per class that gives the buff. Your own totems only on a shaman, and not what Your buffs casts.
    local chips = {}
    local function chipRowFor(unit, isOutOfCombat)
        local groupByClass, groups = {}, {}
        local playerClass = select(2, UnitClass("player"))
        for _, buff in ipairs(hud.groupBuffs) do
            if buff.unit == unit and (buff.isOutOfCombat or false) == isOutOfCombat and hud.IsCombatReminderForPlayer(buff, playerClass) then
                local groupKey = buff.totemSlot and "own" or buff.class
                local group = groupByClass[groupKey]
                if not group then
                    local atlas = not buff.totemSlot and GetClassAtlas(buff.class:lower())
                    group = { label = buff.totemSlot and "Your totems" or hud.combatReminderClassNames[buff.class],
                        iconAtlas = atlas and C_Texture.GetAtlasInfo(atlas) and atlas or nil, chips = {} }
                    groupByClass[groupKey] = group
                end
                local chip = Style.ToggleChip(content, function(self)
                    hud.SetCombatReminderChosen(self.buff, not hud.IsCombatReminderChosen(FikaHUDDB, self.buff))
                    page:Render()
                end, C_Spell.GetSpellTexture(buff.iconSpellID) or 134400)
                chip.buff = buff
                chip:SetLabel(buff.label)
                chip:SetScript("OnEnter", ShowCombatReminderTooltip)
                chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
                group.chips[#group.chips + 1] = chip
                chips[#chips + 1] = chip
            end
        end
        for _, groupKey in ipairs(classOrder) do groups[#groups + 1] = groupByClass[groupKey] end
        local row = Style.ChipRow(content, 150)
        row:SetGroups(groups)
        return row
    end
    -- A chip row under a small heading, for a card with more than one.
    local function headedRow(heading, chipRow)
        local row = CreateFrame("Frame", nil, content)
        row.label = Style.Text(row, Style.size.body, "text", true)
        row.label:SetPoint("TOPLEFT", 0, -12)
        row.label:SetText(heading)
        chipRow:SetParent(row)
        chipRow:SetPoint("TOPLEFT", 0, -38)
        function row:Measure(width)
            local height = chipRow:Measure(width)
            chipRow:SetSize(width, height)
            return 38 + height
        end
        function row:SetEnabled(isEnabled)
            Style.SetTextColor(self.label, isEnabled and "text" or "faint")
            chipRow:SetEnabled(isEnabled)
        end
        return row
    end
    local outOfCombat = Style.SettingsSection(content, "Out of combat", "wide")
    local outOfCombatChips = outOfCombat:Add(chipRowFor("player", true))
    local inCombat = Style.SettingsSection(content, "In combat", "wide", true)
    local delay = inCombat:Add(Style.SliderRow(content, "Show after combat starts", 0, hud.combatReminderMaxDelaySeconds, 1, function(value)
        local seconds = math.floor(value + 0.5)
        return seconds == 0 and "At once" or seconds .. " s"
    end, function(value) hud.SetCombatReminderDelay(value) end))
    local onYou = inCombat:Add(headedRow("On you", chipRowFor("player", false)))
    local onBoss = inCombat:Add(headedRow("On the boss", chipRowFor("boss", false)))

    local sections = { main, outOfCombat, inCombat }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        local settings = hud.ReminderSettings()
        local isOn = settings.isCombatReminderShown
        show:SetChecked(isOn)
        places:Render(settings, isOn)
        delay:SetValue(hud.CombatReminderDelaySeconds(settings))
        delay:SetEnabled(isOn)
        renderSize(isOn)
        for _, chip in ipairs(chips) do chip:SetOn(hud.IsCombatReminderChosen(FikaHUDDB, chip.buff)) end
        for _, row in ipairs({ outOfCombatChips, onYou, onBoss }) do row:SetEnabled(isOn) end
        Style.LayoutSettings(self, sections)
    end
end)

-- Pet status: on or off; it sits under the pet frame.
local petPage = Style.SettingsPage("Pet status", function(page)
    local content = page.content
    local petStatus = Style.SettingsSection(content, nil, "wide", true)
    local show = petStatus:Add(Style.CheckRow(content, "Show", function(isChecked)
        FikaHUDDB.isPetStatusOn = isChecked
        hud.ApplyPetStatus()
        page:Render()
    end, "A bar under your pet frame. What your pet does, the mob it attacks and its health. Amber when it stands idle on Passive in a fight."))
    local sections = { petStatus }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        show:SetChecked(FikaHUDDB.isPetStatusOn ~= false)
        Style.LayoutSettings(self, sections)
    end
end)

-- Consumable bar: on or off and its icon size, the same for every character.
local barPage = Style.SettingsPage("Consumable bar", function(page)
    local content = page.content
    local bar = Style.SettingsSection(content, "Bar", "wide", true)
    local show = bar:Add(Style.CheckRow(content, "Show", function(isChecked)
        hud.SetConsumableBarShown(isChecked)
        page:Render()
    end, "Your best drink, food, potions, bandage and Healthstone. Also in combat."))
    local renderSize = addSizeRow(bar, content, hud.consumableBarMinSize, hud.consumableBarMaxSize,
        function() return FikaHUDDB.consumableBarSize or hud.consumableBarDefaultSize end,
        hud.SetConsumableBarSize)
    local sections = { bar }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        show:SetChecked(FikaHUDDB.isConsumableBarShown)
        renderSize(FikaHUDDB.isConsumableBarShown)
        Style.LayoutSettings(self, sections)
    end
end)

local pages = { reminderPage, combatReminderPage, hud.biomeItemsPage, barPage }
-- Only for the classes with a pet that fights.
if hud.HasPetStatus() then pages[#pages + 1] = petPage end
for _, page in ipairs(pages) do Fika.RegisterPage("FikaHUD", page.name, page) end
