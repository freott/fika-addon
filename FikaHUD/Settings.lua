-- The addon's pages: Buff reminder, Combat reminders, Combat texts (Pet status, Aspect missing) and Consumable bar. They are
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
        -- In combat move only prints why: the window stays. Done opens this page again.
        if not InCombatLockdown() then Fika.CloseWindow() end
        move(function() Fika.OpenWindow("FikaHUD", section.page.name) end)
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

-- Buff reminder: Show with where, in combat, the 30 seconds rule and the place; the picks in one card, a chip per slot.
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
local function slotIcon(slot)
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

local reminderPage = Style.SettingsPage("Buff reminder", function(page)
    local content = page.content
    local checkRows = {}
    local function save(key, value)
        hud.SetReminderSetting(key, value)
        page:Render()
    end

    local main = Style.SettingsSection(content, nil, "wide", true)
    main.page = page
    -- The whole page is per character, so it stands once, beside the title.
    local perCharacter = Style.Text(page, Style.size.caption, "faint")
    -- Clear of the Fika window's close button, which covers the last 46.
    perCharacter:SetPoint("TOPRIGHT", -58, -28)
    perCharacter:SetText("This character only")
    local function checkRow(key, label, tooltip, isChild)
        checkRows[key] = main:Add(Style.CheckRow(content, label, function(isChecked) save(key, isChecked) end, tooltip), isChild)
    end
    checkRow("isReminderShown", "Show", "Icons above your action bars for missing buffs you can put on. Click one to put it on.")
    local where = main:Add(Style.SegmentRow(content, "Where", { "Everywhere", "Not in cities", "Dungeons only" }, function(index)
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
    checkRow("isReminderInCombat", "Show in combat",
        "The icons stay when a fight starts. One goes when its buff is on, and comes when a buff is lost. No food, pet or ammo in a fight.", true)
    checkRow("isReminderExpiringOn", "Buffs with less than 30 seconds left",
        "Out of combat, shows the icon again with the time or charges left. In a raid: 6 minutes.", true)
    local snooze = main:Add(Style.SliderRow(content, "Right-click hides an icon for", hud.reminderMinSnoozeMinutes, hud.reminderMaxSnoozeMinutes,
        hud.reminderSnoozeStepMinutes, function(value) return hud.SnoozeTimeText(math.floor(value + 0.5)) end,
        function(value) hud.SetReminderSetting("reminderSnoozeMinutes", math.floor(value + 0.5)) end), true)
    local renderPlace = addPlaceRows(main, content, hud.MoveReminderBar, hud.ResetReminderPosition)

    -- Rows: your class's own reminders, the basics, then each slot group of Data/Reminder.lua.
    local slotChips, groups = {}, {}
    local className, classFile = UnitClass("player")
    -- slots: what one chip turns on and off together (a stone on each hand).
    local function addChip(group, key, label, slots)
        local chip = Style.ToggleChip(content, function(self)
            for _, slot in ipairs(self.slots) do hud.SetReminderSlotChosen(slot, not self.isOn) end
            page:Render()
        end, slotIcon(slots[1]) or 134400)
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
        for index, key in ipairs(reminderWhereKeys) do
            if settings.reminderWhere == key then where.segment:Select(index) end
        end
        where:SetEnabled(isShown)
        snooze:SetValue(settings.reminderSnoozeMinutes)
        snooze:SetEnabled(isShown)
        for _, chip in ipairs(slotChips) do chip:SetOn(hud.IsReminderSlotChosen(FikaHUDDB, chip.slots[1])) end
        chipRow:SetEnabled(isShown)
        renderPlace(isShown, not settings.reminderPosition)
        Style.LayoutSettings(self, sections)
    end
end)

-- Combat reminders: Show, the delay, where, the place; the picks in two cards, buffs on you and debuffs on the boss.
local function ShowCombatReminderTooltip(chip)
    GameTooltip:SetOwner(chip, "ANCHOR_RIGHT")
    GameTooltip:AddLine(chip.buff.label, 1, 1, 1)
    GameTooltip:AddLine(hud.CombatReminderRuleText(chip.buff), 0.65, 0.65, 0.65, true)
    if chip.buff.excludes then GameTooltip:AddLine("Cannot be up together with " .. chip.buff.excludes .. ".", 0.65, 0.65, 0.65, true) end
    if chip.buff.note then GameTooltip:AddLine(chip.buff.note, 0.65, 0.65, 0.65, true) end
    GameTooltip:Show()
end

-- A label left and toggle chips right, one per place.
local function placeChipsRow(parent, onToggle)
    local row = CreateFrame("Frame", nil, parent)
    row.label = Style.Text(row, Style.size.body, "text")
    row.label:SetPoint("LEFT")
    row.label:SetText("Show in")
    row.chips = {}
    for index = #hud.combatReminderPlaces, 1, -1 do
        local place = hud.combatReminderPlaces[index]
        local chip = Style.ToggleChip(row, function(self) onToggle(self.placeKey, not self.isOn) end)
        chip.placeKey = place.key
        chip:SetLabel(place.label)
        local last = row.chips[#row.chips]
        if last then chip:SetPoint("RIGHT", last, "LEFT", -6, 0) else chip:SetPoint("RIGHT") end
        row.chips[#row.chips + 1] = chip
    end
    function row:Measure() return 52 end
    function row:SetEnabled(isEnabled)
        Style.SetTextColor(self.label, isEnabled and "text" or "faint")
        for _, chip in ipairs(self.chips) do
            chip:SetAlpha(isEnabled and 1 or 0.4)
            chip:EnableMouse(isEnabled)
        end
    end
    return row
end

local combatReminderPage = Style.SettingsPage("Combat reminders", function(page)
    local content = page.content
    local main = Style.SettingsSection(content, nil, "wide", true)
    main.page = page
    local show = main:Add(Style.CheckRow(content, "Show", function(isChecked)
        FikaHUDDB.isCombatReminderShown = isChecked
        hud.ApplyCombatReminders()
        page:Render()
    end, "In a fight, an icon for each buff you picked that is missing. Nothing shows while they are all up."))
    local delay = main:Add(Style.SliderRow(content, "Show after combat starts", 0, hud.combatReminderMaxDelaySeconds, 1, function(value)
        local seconds = math.floor(value + 0.5)
        return seconds == 0 and "At once" or seconds .. " s"
    end, function(value) hud.SetCombatReminderDelay(value) end), true)
    local places = main:Add(placeChipsRow(content, function(placeKey, isOn)
        hud.SetCombatReminderPlace(placeKey, isOn)
        page:Render()
    end), true)
    local renderPlace = addPlaceRows(main, content, hud.MoveCombatReminders, hud.ResetCombatReminderPosition,
        { hud.combatReminderMinSize, hud.combatReminderMaxSize }, function() return FikaHUDDB.combatReminderSize or hud.combatReminderDefaultSize end,
        hud.SetCombatReminderSize)

    -- A row per class that gives the buff, in the order of the list. Your own totems only on a shaman.
    local chips = {}
    local function chipRowFor(unit)
        local groups, groupByClass = {}, {}
        local playerClass = select(2, UnitClass("player"))
        for _, buff in ipairs(hud.combatReminderBuffs) do
            if buff.unit == unit and hud.IsCombatReminderForPlayer(buff, playerClass) then
                local groupKey = buff.totemSlot and "own" or buff.class
                local group = groupByClass[groupKey]
                if not group then
                    local atlas = not buff.totemSlot and GetClassAtlas(buff.class:lower())
                    group = { label = buff.totemSlot and "Your totems" or hud.combatReminderClassNames[buff.class],
                        iconAtlas = atlas and C_Texture.GetAtlasInfo(atlas) and atlas or nil, chips = {} }
                    groupByClass[groupKey] = group
                    groups[#groups + 1] = group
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
        local row = Style.ChipRow(content, 150)
        row:SetGroups(groups)
        return row
    end
    local onYou = Style.SettingsSection(content, "On you", "wide")
    local onYouChips = onYou:Add(chipRowFor("player"))
    local perCharacter = Style.Text(content, Style.size.caption, "faint")
    perCharacter:SetPoint("BOTTOMRIGHT", onYou.card, "TOPRIGHT", 0, 8)
    perCharacter:SetText("This character only")
    local onBoss = Style.SettingsSection(content, "On the boss", "wide")
    local onBossChips = onBoss:Add(chipRowFor("boss"))

    local sections = { main, onYou, onBoss }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        local isOn = FikaHUDDB.isCombatReminderShown
        show:SetChecked(isOn)
        delay:SetValue(hud.CombatReminderDelaySeconds(FikaHUDDB))
        delay:SetEnabled(isOn)
        for _, chip in ipairs(places.chips) do chip:SetOn(FikaHUDDB.combatReminderPlaces[chip.placeKey]) end
        places:SetEnabled(isOn)
        renderPlace(isOn, FikaHUDDB.combatReminderPosition == nil)
        for _, chip in ipairs(chips) do chip:SetOn(hud.IsCombatReminderChosen(FikaHUDDB, chip.buff)) end
        onYouChips:SetEnabled(isOn)
        onBossChips:SetEnabled(isOn)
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

for _, page in ipairs({ reminderPage, combatReminderPage, combatPage, barPage }) do Fika.RegisterPage("FikaHUD", page.name, page) end
