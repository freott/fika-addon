-- The addon's pages: Buff reminder (with Combat reminders), Combat texts (Pet status, Aspect missing) and Consumable bar. They are
-- pages in the Fika window, built at their first show.
local _, hud = ...
local Style = Fika.Style

local reminderWhereKeys = { "everywhere", "notInCities", "dungeonsOnly" }

-- The class icons at the right of a row: the classes a row is for.
local function addClassIcons(row, classFiles)
    local x = 0
    for _, classFile in ipairs(classFiles) do
        local atlas = GetClassAtlas(classFile:lower())
        if atlas and C_Texture.GetAtlasInfo(atlas) then
            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(20, 20)
            icon:SetAtlas(atlas)
            icon:SetPoint("TOPRIGHT", -x, -14)
            x = x + 24
        end
    end
    row.rightWidth = x
end

-- A Position row (Move, Reset) and, with a sizeRange, a Size slider for something the player places: Reset is off at the default spot.
local function addPlaceRows(section, content, move, reset, sizeRange, readSize, saveSize)
    local position = section:Add(Style.ButtonRow(content, "Position", "Reset", function()
        reset()
        section.page:Render()
    end), true)
    position:AddButton("Move", function()
        -- In combat move only prints why: the window stays.
        if not InCombatLockdown() then Fika.CloseWindow() end
        move()
    end)
    -- The buff reminder has no size.
    local size = sizeRange and section:Add(Style.SliderRow(content, "Size", sizeRange[1], sizeRange[2], 1,
        function(value) return math.floor(value + 0.5) .. " px" end, function(value) saveSize(math.floor(value + 0.5)) end), true)
    return function(isOn, isAtDefault)
        position:SetEnabled(isOn)
        position.button:SetEnabled(isOn and not isAtDefault)
        if not size then return end
        size:SetValue(readSize())
        size:SetEnabled(isOn)
    end
end

-- Buff reminder: Show with where, the 30 seconds rule and the place; what to remind about; the class reminders.
local function ShowSlotTooltip(chip)
    GameTooltip:SetOwner(chip, "ANCHOR_RIGHT")
    GameTooltip:AddLine(chip.slot.label, 1, 1, 1)
    GameTooltip:AddLine(hud.ReminderRuleText(chip.slot.key), 0.65, 0.65, 0.65)
    local slotItems = {}
    for _, item in pairs(hud.reminderData.items) do
        if item.slot == chip.slot.key then slotItems[#slotItems + 1] = item end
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

-- A label with "This character only" at its right, for a row of chips under it.
local function perCharacterRow(parent, label)
    local row = CreateFrame("Frame", nil, parent)
    row.label = Style.Text(row, Style.size.body, "text")
    row.label:SetPoint("TOPLEFT", 0, -13)
    row.label:SetText(label)
    local perCharacter = Style.Text(row, Style.size.caption, "faint")
    perCharacter:SetPoint("TOPRIGHT", 0, -16)
    perCharacter:SetText("This character only")
    function row:Measure() return 44 end
    function row:SetEnabled(isEnabled) Style.SetTextColor(self.label, isEnabled and "text" or "faint") end
    return row
end

local function ShowCombatReminderTooltip(chip)
    GameTooltip:SetOwner(chip, "ANCHOR_RIGHT")
    GameTooltip:AddLine(chip.buff.label, 1, 1, 1)
    GameTooltip:AddLine(hud.CombatReminderRuleText(chip.buff), 0.65, 0.65, 0.65, true)
    if chip.buff.excludes then GameTooltip:AddLine("Cannot be up together with " .. chip.buff.excludes .. ".", 0.65, 0.65, 0.65, true) end
    GameTooltip:Show()
end

local reminderPage = Style.SettingsPage("Buff reminder", function(page)
    local content = page.content
    local checkRows, enabledBy = {}, {}
    local function save(key, value)
        FikaHUDDB[key] = value
        hud.RequestReminderRefresh()
        page:Render()
    end
    local function checkRow(section, key, label, tooltip, isChild, icon)
        local row = section:Add(Style.CheckRow(content, label, function(isChecked) save(key, isChecked) end, tooltip, icon), isChild)
        checkRows[key] = row
        return row
    end

    local reminder = Style.SettingsSection(content, "Reminder", "wide", true)
    reminder.page = page
    checkRow(reminder, "isReminderShown", "Show", "Out of combat, icons above your action bars for missing buffs you can put on. It hides in combat and catches up after.")
    local where = reminder:Add(Style.SegmentRow(content, "Where", { "Everywhere", "Not in cities", "Dungeons only" }, function(index)
        save("reminderWhere", reminderWhereKeys[index])
    end), true)
    -- Hooked: the Segment's own hover colors its label.
    local notInCities = where.segment.buttons[2]
    notInCities:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Inns count as cities.", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    notInCities:HookScript("OnLeave", function() GameTooltip:Hide() end)
    checkRow(reminder, "isReminderExpiringOn", "Buffs with less than 30 seconds left", "Shows the icon again with the time or charges left. In a raid: 6 minutes.", true)
    local renderPlace = addPlaceRows(reminder, content, hud.MoveReminderBar, hud.ResetReminderPosition)

    local remindAbout = Style.SettingsSection(content, "Remind me about", "wide", true)
    checkRow(remindAbout, "isReminderFoodOn", "Food", "Well Fed food.")
    local buffs = checkRow(remindAbout, "isReminderBuffsOn", "Scrolls, elixirs and flasks", "One per stat: a scroll and an elixir of one stat do not stack.")
    local perCharacter = Style.Text(buffs, Style.size.caption, "faint")
    perCharacter:SetPoint("TOPRIGHT", 0, -16)
    perCharacter:SetText("This character only")
    buffs.rightWidth = perCharacter:GetStringWidth() + 12
    local slotChips, groups = {}, {}
    for _, group in ipairs(hud.reminderData.slotGroups) do
        local chips = {}
        for _, slot in ipairs(hud.reminderData.slots) do
            if slot.group == group.key then
                local chip = Style.ToggleChip(content, function(self)
                    hud.SetReminderSlotChosen(self.slot, not hud.IsReminderSlotChosen(FikaHUDDB, self.slot))
                    page:Render()
                end)
                chip.slot = slot
                chip:SetLabel(slot.label)
                chip:SetScript("OnEnter", ShowSlotTooltip)
                chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
                chips[#chips + 1] = chip
                slotChips[#slotChips + 1] = chip
            end
        end
        groups[#groups + 1] = { label = group.label, chips = chips }
    end
    local chipRow = remindAbout:Add(Style.ChipRow(content), true)
    chipRow:SetGroups(groups)
    enabledBy[chipRow] = "isReminderBuffsOn"
    checkRow(remindAbout, "isReminderStonesOn", "Weapon stones, oils and poisons", "A stone or oil on each weapon. For a rogue also a poison on each hand.")
    checkRow(remindAbout, "isReminderClassBuffsOn", "Your own class buffs", "Buffs you cast on yourself, like Fortitude, Inner Fire, a mage armor or a hunter aspect.")

    local combat = Style.SettingsSection(content, "Combat reminders", "wide", true)
    combat.page = page
    local combatShow = combat:Add(Style.CheckRow(content, "Show", function(isChecked)
        FikaHUDDB.isCombatReminderShown = isChecked
        hud.ApplyCombatReminders()
        page:Render()
    end, "In a raid fight, an icon for each buff you picked that is missing. Nothing shows while they are all up, and nothing in the first 10 seconds of a fight."))
    local combatParty = combat:Add(Style.CheckRow(content, "Also in a party", function(isChecked)
        FikaHUDDB.isCombatReminderInParty = isChecked
        hud.ApplyCombatReminders()
        page:Render()
    end, "Without it, only in a raid."), true)
    local combatAbout = combat:Add(perCharacterRow(content, "Remind me about"), true)
    local combatChips, combatGroups = {}, {}
    for _, group in ipairs(hud.combatReminderGroups) do
        local chips = {}
        for _, buff in ipairs(hud.combatReminderBuffs) do
            if group.groups[buff.group] then
                local chip = Style.ToggleChip(content, function(self)
                    hud.SetCombatReminderChosen(self.buff, not hud.IsCombatReminderChosen(FikaHUDDB, self.buff))
                    page:Render()
                end)
                chip.buff = buff
                chip:SetLabel(buff.label)
                chip:SetScript("OnEnter", ShowCombatReminderTooltip)
                chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
                chips[#chips + 1] = chip
                combatChips[#combatChips + 1] = chip
            end
        end
        combatGroups[#combatGroups + 1] = { label = group.label, chips = chips }
    end
    local combatChipRow = combat:Add(Style.ChipRow(content), true)
    combatChipRow:SetGroups(combatGroups)
    local renderCombatPlace = addPlaceRows(combat, content, hud.MoveCombatReminders, hud.ResetCombatReminderPosition,
        { hud.combatReminderMinSize, hud.combatReminderMaxSize }, function() return FikaHUDDB.combatReminderSize or hud.combatReminderDefaultSize end,
        hud.SetCombatReminderSize)

    local classLeft = Style.SettingsSection(content, "Class", 1, true)
    local classRight = Style.SettingsSection(content, nil, 2, true)
    classRight.isBesideCaption = true
    checkRow(classLeft, "isReminderPetOn", "Summon your pet", "Warlock: your demon when none is out. The one you had last, else the Imp.",
        false, "Interface\\Icons\\Spell_Shadow_SummonImp")
    checkRow(classLeft, "isReminderHealthstoneOn", "Healthstone", "Warlock: your highest rank, when your bags have none of it. Greyed without a Soul Shard.",
        false, "Interface\\Icons\\INV_Stone_04")
    checkRow(classLeft, "isReminderFirestoneOn", "Firestone", "Warlock: on your main hand, beside an oil. Creates your highest rank first when your bags have none.",
        false, "Interface\\Icons\\INV_Ammo_FireTar")
    checkRow(classRight, "isReminderManaGemsOn", "Mana gems", "Mage: one of each rank you know. They share a 2 min cooldown, so a long fight uses them all.",
        false, "Interface\\Icons\\INV_Misc_Gem_Emerald_01")
    checkRow(classRight, "isReminderAmmoOn", "Ammo", "Hunter: under 200 left, and in a city until your quiver is full. Click it at a vendor to buy.",
        false, "Interface\\Icons\\INV_Ammo_Arrow_02")
    checkRow(classRight, "isReminderImbuesOn", "Shaman weapon imbues", "Your build's imbue on the main hand.",
        false, "Interface\\Icons\\Spell_Nature_RockBiter")

    local sections = { reminder, remindAbout, combat, classLeft, classRight }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        local isShown = FikaHUDDB.isReminderShown
        for key, row in pairs(checkRows) do
            row:SetChecked(FikaHUDDB[key])
            if key ~= "isReminderShown" then row:SetEnabled(isShown) end
        end
        for index, key in ipairs(reminderWhereKeys) do
            if FikaHUDDB.reminderWhere == key then where.segment:Select(index) end
        end
        where:SetEnabled(isShown)
        for _, chip in ipairs(slotChips) do chip:SetOn(hud.IsReminderSlotChosen(FikaHUDDB, chip.slot)) end
        chipRow:SetEnabled(isShown and FikaHUDDB.isReminderBuffsOn)
        renderPlace(isShown, FikaHUDDB.reminderPosition == nil)
        local isCombatOn = FikaHUDDB.isCombatReminderShown
        combatShow:SetChecked(isCombatOn)
        combatParty:SetChecked(FikaHUDDB.isCombatReminderInParty)
        combatParty:SetEnabled(isCombatOn)
        combatAbout:SetEnabled(isCombatOn)
        for _, chip in ipairs(combatChips) do chip:SetOn(hud.IsCombatReminderChosen(FikaHUDDB, chip.buff)) end
        combatChipRow:SetEnabled(isCombatOn)
        renderCombatPlace(isCombatOn, FikaHUDDB.combatReminderPosition == nil)
        Style.LayoutSettings(self, sections)
    end
end)

-- Combat texts: Pet status (on or off; it sits under the pet frame) and Aspect missing with its place and size.
local combatPage = Style.SettingsPage("Combat texts", function(page)
    local content = page.content
    local petStatus = Style.SettingsSection(content, "Pet status", 1, true)
    petStatus.page = page
    local petStatusShow = petStatus:Add(Style.CheckRow(content, "Show", function(isChecked)
        FikaHUDDB.isPetStatusOn = isChecked
        hud.ApplyPetStatus()
        page:Render()
    end, "Warlock and hunter: a bar under your pet frame. What your pet does, the mob it attacks and its health. Amber when it stands idle on Passive in a fight."))
    addClassIcons(petStatusShow, { "WARLOCK", "HUNTER" })

    local aspect = Style.SettingsSection(content, "Aspect missing", 2, true)
    aspect.page = page
    local aspectShow = aspect:Add(Style.CheckRow(content, "Show", function(isChecked)
        hud.SetAspectMissingOn(isChecked)
        page:Render()
    end, "Hunter, in combat: a text when no aspect is on. Cheetah and Pack count."))
    addClassIcons(aspectShow, { "HUNTER" })
    local renderAspect = addPlaceRows(aspect, content, hud.MoveAspectMissingText, hud.ResetAspectMissingPosition,
        { hud.combatTextMinSize, hud.combatTextMaxSize }, function() return FikaHUDDB.aspectMissingSize or hud.combatTextDefaultSize end,
        hud.SetAspectMissingSize)

    local sections = { petStatus, aspect }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        petStatusShow:SetChecked(FikaHUDDB.isPetStatusOn ~= false)
        local isAspectOn = FikaHUDDB.isAspectMissingOn ~= false
        aspectShow:SetChecked(isAspectOn)
        renderAspect(isAspectOn, FikaHUDDB.aspectMissingPosition == nil)
        Style.LayoutSettings(self, sections)
    end
end)

-- Consumable bar: on or off, its place and icon size, the same for every character.
local barPage = Style.SettingsPage("Consumable bar", function(page)
    local content = page.content
    local bar = Style.SettingsSection(content, "Bar", "wide", true)
    bar.page = page
    local show = bar:Add(Style.CheckRow(content, "Show", function(isChecked)
        hud.SetConsumableBarShown(isChecked)
        page:Render()
    end, "Your best drink, food, potions, bandage and Healthstone. Also in combat."))
    local renderPlace = addPlaceRows(bar, content, hud.MoveConsumableBar, hud.ResetConsumableBarPosition,
        { hud.consumableBarMinSize, hud.consumableBarMaxSize }, function() return FikaHUDDB.consumableBarSize or hud.consumableBarDefaultSize end,
        hud.SetConsumableBarSize)
    local sections = { bar }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        show:SetChecked(FikaHUDDB.isConsumableBarShown)
        renderPlace(FikaHUDDB.isConsumableBarShown, FikaHUDDB.consumableBarPosition == nil)
        Style.LayoutSettings(self, sections)
    end
end)

for _, page in ipairs({ reminderPage, combatPage, barPage }) do Fika.RegisterPage("FikaHUD", page.name, page) end
