-- The addon's page in the game settings (Options > AddOns > Fika HUD): the buff reminder, Pet is idle, Aspect missing and the
-- consumable bar.
local _, hud = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = { 0.831, 0.690, 0.420 }
local PAD = 16
local ROW_GAP = 8

local titleFont = CreateFont("ForeverHUDTitleFont")
titleFont:SetFont(hud.fontFile, 20, "")
titleFont:SetTextColor(1, 1, 1)
local bodyFont = CreateFont("ForeverHUDBodyFont")
bodyFont:SetFont(hud.fontFile, 16, "")
bodyFont:SetTextColor(1, 1, 1)
local secondaryFont = CreateFont("ForeverHUDSecondaryFont")
secondaryFont:SetFont(hud.fontFile, 14, "")
secondaryFont:SetTextColor(0.65, 0.65, 0.65)
local chipFont = CreateFont("ForeverHUDChipFont")
chipFont:SetFont(hud.fontFile, 14, "")

-- A rounded bar: two half-circle caps and a flat middle, the same textures as Fika Planner's pills.
local MEDIA = "Interface\\AddOns\\ForeverHUD\\media\\"
local function CreatePill(frame, height, r, g, b, a)
    local left = frame:CreateTexture(nil, "ARTWORK")
    left:SetTexture(MEDIA .. "capL")
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(height / 2)
    local right = frame:CreateTexture(nil, "ARTWORK")
    right:SetTexture(MEDIA .. "capR")
    right:SetPoint("TOPRIGHT")
    right:SetPoint("BOTTOMRIGHT")
    right:SetWidth(height / 2)
    local middle = frame:CreateTexture(nil, "ARTWORK")
    middle:SetTexture(WHITE)
    middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
    middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    for _, texture in ipairs({ left, right, middle }) do texture:SetVertexColor(r, g, b, a) end
end

local function SetCardBackdrop(frame)
    frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    frame:SetBackdropColor(1, 1, 1, 0.04)
    frame:SetBackdropBorderColor(1, 1, 1, 0.1)
end

local function CreateChip(parent, label)
    local chip = CreateFrame("Button", nil, parent, "BackdropTemplate")
    chip:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    chip.text = chip:CreateFontString(nil, "OVERLAY")
    chip.text:SetFontObject(chipFont)
    chip.text:SetPoint("CENTER")
    chip.text:SetText(label)
    chip:SetSize(chip.text:GetStringWidth() + 24, 28)
    chip:SetHighlightTexture(WHITE)
    chip:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
    return chip
end

local function PaintChip(chip, isOn)
    if isOn then
        chip:SetBackdropColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        chip:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        chip.text:SetTextColor(0.05, 0.05, 0.05)
    else
        chip:SetBackdropColor(1, 1, 1, 0.06)
        chip:SetBackdropBorderColor(1, 1, 1, 0.2)
        chip.text:SetTextColor(0.85, 0.85, 0.85)
    end
end

-- Buff reminder page.
local reminderPanel = CreateFrame("Frame")
reminderPanel:Hide()

local reminderTitle = reminderPanel:CreateFontString(nil, "OVERLAY")
reminderTitle:SetFontObject(titleFont)
reminderTitle:SetPoint("TOPLEFT", PAD, -PAD)
reminderTitle:SetText("Buff reminder")

local reminderSubtitle = reminderPanel:CreateFontString(nil, "OVERLAY")
reminderSubtitle:SetFontObject(secondaryFont)
reminderSubtitle:SetPoint("TOPLEFT", reminderTitle, "BOTTOMLEFT", 0, -6)
reminderSubtitle:SetPoint("RIGHT", reminderPanel, "RIGHT", -PAD, 0)
reminderSubtitle:SetJustifyH("LEFT")
reminderSubtitle:SetText("Out of combat, icons above your action bars for missing buffs you can put on.")

local reminderScroll = CreateFrame("ScrollFrame", nil, reminderPanel, "ScrollFrameTemplate")
reminderScroll:SetPoint("TOPLEFT", reminderSubtitle, "BOTTOMLEFT", 0, -PAD)
reminderScroll:SetPoint("BOTTOMRIGHT", reminderPanel, "BOTTOMRIGHT", -32, PAD)
local reminderContent = CreateFrame("Frame", nil, reminderScroll)
reminderContent:SetSize(1, 1)
reminderScroll:SetScrollChild(reminderContent)
local LayoutPage
reminderScroll:SetScript("OnSizeChanged", function(_, width)
    reminderContent:SetWidth(width)
    LayoutPage()
end)

local toggleRows, placeChips, slotChips = {}, {}, {}
-- Each part: { region, gapAbove, height, measure }. measure(width) gives the height of a part that wraps.
local parts = {}

local function AddPart(part, height, gapAbove, measure)
    part:SetHeight(height)
    parts[#parts + 1] = { region = part, gapAbove = #parts > 0 and gapAbove or 0, height = height, measure = measure }
end

-- Stacks the parts from the top of the content, each at its own offset, like Fika Tweaks' page. No part sizes itself
-- in OnSizeChanged: that left every card under the first one undrawn.
function LayoutPage()
    local width = reminderContent:GetWidth()
    if width < 200 then return end
    local y = 0
    for _, entry in ipairs(parts) do
        local height = entry.measure and entry.measure(width) or entry.height
        y = y + entry.gapAbove
        entry.region:ClearAllPoints()
        entry.region:SetPoint("TOPLEFT", reminderContent, "TOPLEFT", 0, -y)
        entry.region:SetPoint("TOPRIGHT", reminderContent, "TOPRIGHT", 0, -y)
        entry.region:SetHeight(height)
        y = y + height
    end
    reminderContent:SetHeight(y)
end

local function CreateCard(height, label, detail, measure)
    local card = CreateFrame("Frame", nil, reminderContent, "BackdropTemplate")
    SetCardBackdrop(card)
    card.name = card:CreateFontString(nil, "OVERLAY")
    card.name:SetFontObject(bodyFont)
    card.name:SetPoint("TOPLEFT", 12, -8)
    card.name:SetText(label)
    card.detail = card:CreateFontString(nil, "OVERLAY")
    card.detail:SetFontObject(secondaryFont)
    card.detail:SetPoint("TOPLEFT", 12, -30)
    card.detail:SetText(detail)
    AddPart(card, height, ROW_GAP, measure)
    return card
end

local function RenderReminder()
    for _, row in ipairs(toggleRows) do row.check:SetChecked(ForeverHUDDB[row.settingKey]) end
    for _, chip in ipairs(placeChips) do PaintChip(chip, ForeverHUDDB.reminderWhere == chip.placeKey) end
    for _, chip in ipairs(slotChips) do
        PaintChip(chip, hud.IsReminderSlotChosen(ForeverHUDDB, chip.slot))
        chip:SetAlpha(ForeverHUDDB.isReminderBuffsOn and 1 or 0.5)
    end
end

local function SetReminderSetting(settingKey, value)
    ForeverHUDDB[settingKey] = value
    hud.RequestReminderRefresh()
    RenderReminder()
end

-- onChange: for a setting that is not the reminder's (the consumable bar). height: for a card with more below.
local function CreateToggleRow(label, detail, settingKey, onChange, height)
    -- Without a fixed height the detail wraps left of the check box and the row grows with it.
    local row
    local measure = not height and function(width)
        row.detail:SetWidth(width - 12 - 52)
        return math.max(52, math.ceil(30 + row.detail:GetStringHeight() + 8))
    end or nil
    row = CreateCard(height or 52, label, detail, measure)
    row:EnableMouse(true)
    row.settingKey = settingKey
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(32, 32)
    row.check:SetPoint("TOPRIGHT", -10, -10)
    row.check:SetScript("OnClick", function(check)
        if onChange then
            onChange(check:GetChecked())
            RenderReminder()
        else
            SetReminderSetting(settingKey, check:GetChecked())
        end
    end)
    row:SetScript("OnMouseUp", function() row.check:Click() end)
    if measure then
        row.detail:SetJustifyH("LEFT")
        row.detail:SetWordWrap(true)
    end
    toggleRows[#toggleRows + 1] = row
    return row
end

-- The slot chips under "Scrolls, elixirs and flasks": a row per group, wrapped to the card's width. The hover lists
-- the items of the slot, so the player sees what one chip covers.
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

local GROUP_LABEL_WIDTH = 84
local function CreateSlotChips(card, top)
    local rows = {}
    for _, group in ipairs(hud.reminderData.slotGroups) do
        local row = { chips = {} }
        row.label = card:CreateFontString(nil, "OVERLAY")
        row.label:SetFontObject(secondaryFont)
        row.label:SetText(group.label)
        for _, slot in ipairs(hud.reminderData.slots) do
            if slot.group == group.key then
                local chip = CreateChip(card, slot.label)
                chip.slot = slot
                chip:SetScript("OnClick", function()
                    hud.SetReminderSlotChosen(slot, not hud.IsReminderSlotChosen(ForeverHUDDB, slot))
                    RenderReminder()
                end)
                chip:SetScript("OnEnter", ShowSlotTooltip)
                chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
                row.chips[#row.chips + 1] = chip
                slotChips[#slotChips + 1] = chip
            end
        end
        rows[#rows + 1] = row
    end
    local function Layout(width)
        local y = top
        local chipsLeft, chipsRight = 12 + GROUP_LABEL_WIDTH, width - 12
        for _, row in ipairs(rows) do
            row.label:ClearAllPoints()
            row.label:SetPoint("TOPLEFT", 12, -y - 7)
            local x = chipsLeft
            for _, chip in ipairs(row.chips) do
                if x > chipsLeft and x + chip:GetWidth() > chipsRight then
                    x, y = chipsLeft, y + 28 + ROW_GAP
                end
                chip:ClearAllPoints()
                chip:SetPoint("TOPLEFT", x, -y)
                x = x + chip:GetWidth() + ROW_GAP
            end
            y = y + 28 + ROW_GAP + 2
        end
        return y + 4
    end
    -- The card is the last part so far: the page asks Layout for its height.
    parts[#parts].measure = Layout
end

CreateToggleRow("Show the buff reminder", "It hides in combat and catches up after.", "isReminderShown")

local whereCard = CreateCard(96, "Where", "Inns count as cities.")
local chipX = 12
for _, place in ipairs({
    { key = "everywhere",   label = "Everywhere" },
    { key = "notInCities",  label = "Not in cities" },
    { key = "dungeonsOnly", label = "Dungeons only" },
}) do
    local chip = CreateChip(whereCard, place.label)
    chip.placeKey = place.key
    chip:SetPoint("TOPLEFT", chipX, -56)
    chip:SetScript("OnClick", function() SetReminderSetting("reminderWhere", place.key) end)
    chipX = chipX + chip:GetWidth() + ROW_GAP
    placeChips[#placeChips + 1] = chip
end

local kindsHeading = reminderContent:CreateFontString(nil, "OVERLAY")
kindsHeading:SetFontObject(secondaryFont)
kindsHeading:SetJustifyH("LEFT")
kindsHeading:SetText("Remind me about")
AddPart(kindsHeading, 16, PAD)
CreateToggleRow("Food", "Well Fed food.", "isReminderFoodOn")
local buffsCard = CreateToggleRow("Scrolls, elixirs and flasks", "One per stat: a scroll and an elixir of one stat do not stack.",
    "isReminderBuffsOn", nil, 60)
CreateSlotChips(buffsCard, 60)
CreateToggleRow("Weapon stones, oils and poisons", "A stone or oil on each weapon. For a rogue also a poison on each hand.", "isReminderStonesOn")
CreateToggleRow("Shaman weapon imbues", "Your build's imbue on the main hand.", "isReminderImbuesOn")
CreateToggleRow("Your own class buffs", "Buffs you cast on yourself, like Fortitude, Inner Fire, a mage armor or a hunter aspect.", "isReminderClassBuffsOn")
CreateToggleRow("Summon your pet", "Warlock: your demon when none is out. The one you had last, else the Imp.", "isReminderPetOn")
CreateToggleRow("Healthstone", "Warlock: your highest rank, when your bags have none of it. Greyed without a Soul Shard.", "isReminderHealthstoneOn")
CreateToggleRow("Firestone", "Warlock: on your main hand, beside an oil. Creates your highest rank first when your bags have none.",
    "isReminderFirestoneOn")
CreateToggleRow("Mana gems", "Mage: one of each rank you know. They share a 2 min cooldown, so a long fight uses them all.",
    "isReminderManaGemsOn")
CreateToggleRow("Ammo", "Hunter: under 200 left, and in a city until your quiver is full. Click it at a vendor to buy.",
    "isReminderAmmoOn")
CreateToggleRow("Pet is idle", "Warlock and hunter, in combat: a text when your pet is on Passive and has no target.", "isPetIdleOn")
CreateToggleRow("Aspect missing", "Hunter, in combat: a text when no aspect is on. Cheetah and Pack count.", "isAspectMissingOn",
    hud.SetAspectMissingOn)
CreateToggleRow("Buffs with less than 30 seconds left", "Shows the icon again with the time or charges left.", "isReminderExpiringOn")

local barCard = CreateCard(52, "Bar position", "Drag the outline, then click Done.")
local resetChip = CreateChip(barCard, "Reset position")
PaintChip(resetChip, false)
resetChip:SetPoint("TOPRIGHT", -12, -12)
resetChip:SetScript("OnClick", function() hud.ResetReminderPosition() end)
local moveChip = CreateChip(barCard, "Move the bar")
PaintChip(moveChip, false)
moveChip:SetPoint("TOPRIGHT", resetChip, "TOPLEFT", -ROW_GAP, 0)
moveChip:SetScript("OnClick", function() hud.MoveReminderBar() end)

-- The Pet is idle text: where it shows and its size, the same for every character.
local petIdleCard = CreateCard(96, "Pet is idle text", "Drag the text, then click Done.")
local petIdleResetChip = CreateChip(petIdleCard, "Reset position")
PaintChip(petIdleResetChip, false)
petIdleResetChip:SetPoint("TOPRIGHT", -12, -12)
petIdleResetChip:SetScript("OnClick", function() hud.ResetPetIdlePosition() end)
local petIdleMoveChip = CreateChip(petIdleCard, "Move the text")
PaintChip(petIdleMoveChip, false)
petIdleMoveChip:SetPoint("TOPRIGHT", petIdleResetChip, "TOPLEFT", -ROW_GAP, 0)
petIdleMoveChip:SetScript("OnClick", function() hud.MovePetIdleText() end)
-- A "Size" row on a card, in whole pixels. Returns the function that shows the saved size.
local function CreateSizeSlider(card, minSize, maxSize, readSize, saveSize)
    local sizeLabel = card:CreateFontString(nil, "OVERLAY")
    sizeLabel:SetFontObject(bodyFont)
    sizeLabel:SetPoint("TOPLEFT", 12, -64)
    sizeLabel:SetText("Size")
    local sizeSlider = CreateFrame("Slider", nil, card)
    sizeSlider:SetOrientation("HORIZONTAL")
    sizeSlider:SetSize(240, 16)
    sizeSlider:SetPoint("LEFT", sizeLabel, "RIGHT", 16, 0)
    -- Fika Planner's slider look: a 4 px track with a gold fill up to the knob and a 16 px cream knob above the fill.
    local sizeTrack = CreateFrame("Frame", nil, sizeSlider)
    sizeTrack:SetHeight(4)
    sizeTrack:SetPoint("LEFT")
    sizeTrack:SetPoint("RIGHT")
    CreatePill(sizeTrack, 4, 1, 1, 1, 0.08)
    local sizeFill = CreateFrame("Frame", nil, sizeTrack)
    sizeFill:SetHeight(4)
    sizeFill:SetPoint("LEFT")
    CreatePill(sizeFill, 4, ACCENT[1], ACCENT[2], ACCENT[3], 1)
    sizeSlider:SetThumbTexture(WHITE)
    local sizeThumb = sizeSlider:GetThumbTexture()
    sizeThumb:SetSize(16, 16)
    sizeThumb:SetVertexColor(1, 1, 1, 0)
    local sizeKnob = CreateFrame("Frame", nil, sizeSlider)
    sizeKnob:SetAllPoints(sizeThumb)
    sizeKnob:SetFrameLevel(sizeFill:GetFrameLevel() + 1)
    CreatePill(sizeKnob, 16, 0.949, 0.918, 0.847, 1)
    local function LayoutSizeFill()
        local low, high = sizeSlider:GetMinMaxValues()
        sizeFill:SetWidth(math.max(4, sizeTrack:GetWidth() * (sizeSlider:GetValue() - low) / (high - low)))
    end
    sizeTrack:SetScript("OnSizeChanged", LayoutSizeFill)
    sizeSlider:SetMinMaxValues(minSize, maxSize)
    -- No SetObeyStepDrag: this client has none. The value is rounded to whole pixels instead.
    sizeSlider:SetValueStep(1)
    local sizeValue = card:CreateFontString(nil, "OVERLAY")
    sizeValue:SetFontObject(bodyFont)
    sizeValue:SetPoint("LEFT", sizeSlider, "RIGHT", 16, 0)
    sizeSlider:SetScript("OnValueChanged", function(_, value, isUserInput)
        sizeValue:SetText(math.floor(value + 0.5) .. " px")
        LayoutSizeFill()
        if isUserInput then saveSize(value) end
    end)
    return function()
        sizeSlider:SetValue(readSize())
        sizeValue:SetText(readSize() .. " px")
        LayoutSizeFill()
    end
end

local RenderPetIdleSize = CreateSizeSlider(petIdleCard, hud.petIdleMinSize, hud.petIdleMaxSize,
    function() return ForeverHUDDB.petIdleSize or hud.petIdleDefaultSize end, hud.SetPetIdleSize)

-- The Aspect missing text: the same card as Pet is idle.
local aspectCard = CreateCard(96, "Aspect missing text", "Drag the text, then click Done.")
local aspectResetChip = CreateChip(aspectCard, "Reset position")
PaintChip(aspectResetChip, false)
aspectResetChip:SetPoint("TOPRIGHT", -12, -12)
aspectResetChip:SetScript("OnClick", function() hud.ResetAspectMissingPosition() end)
local aspectMoveChip = CreateChip(aspectCard, "Move the text")
PaintChip(aspectMoveChip, false)
aspectMoveChip:SetPoint("TOPRIGHT", aspectResetChip, "TOPLEFT", -ROW_GAP, 0)
aspectMoveChip:SetScript("OnClick", function() hud.MoveAspectMissingText() end)
local RenderAspectMissingSize = CreateSizeSlider(aspectCard, hud.combatTextMinSize, hud.combatTextMaxSize,
    function() return ForeverHUDDB.aspectMissingSize or hud.combatTextDefaultSize end, hud.SetAspectMissingSize)

-- The consumable bar: on or off, where it shows and its icon size, the same for every character.
local consumableHeading = reminderContent:CreateFontString(nil, "OVERLAY")
consumableHeading:SetFontObject(secondaryFont)
consumableHeading:SetJustifyH("LEFT")
consumableHeading:SetText("Consumable bar")
AddPart(consumableHeading, 16, PAD)
CreateToggleRow("Show the consumable bar", "Your best drink, food, potions, bandage and Healthstone. Also in combat.",
    "isConsumableBarShown", hud.SetConsumableBarShown)
local consumableCard = CreateCard(96, "Position and size", "Drag the outline, then click Done.")
local consumableResetChip = CreateChip(consumableCard, "Reset position")
PaintChip(consumableResetChip, false)
consumableResetChip:SetPoint("TOPRIGHT", -12, -12)
consumableResetChip:SetScript("OnClick", function() hud.ResetConsumableBarPosition() end)
local consumableMoveChip = CreateChip(consumableCard, "Move the bar")
PaintChip(consumableMoveChip, false)
consumableMoveChip:SetPoint("TOPRIGHT", consumableResetChip, "TOPLEFT", -ROW_GAP, 0)
consumableMoveChip:SetScript("OnClick", function() hud.MoveConsumableBar() end)
local RenderConsumableBarSize = CreateSizeSlider(consumableCard, hud.consumableBarMinSize, hud.consumableBarMaxSize,
    function() return ForeverHUDDB.consumableBarSize or hud.consumableBarDefaultSize end, hud.SetConsumableBarSize)

reminderPanel:SetScript("OnShow", function()
    LayoutPage()
    RenderReminder()
    RenderPetIdleSize()
    RenderAspectMissingSize()
    RenderConsumableBarSize()
end)

-- Under Fika's page when Fika is on, else a page of its own.
local category
if Fika and Fika.settingsCategory then
    category = Settings.RegisterCanvasLayoutSubcategory(Fika.settingsCategory, reminderPanel, "Fika HUD")
else
    category = Settings.RegisterCanvasLayoutCategory(reminderPanel, "Fika HUD")
    Settings.RegisterAddOnCategory(category)
end
