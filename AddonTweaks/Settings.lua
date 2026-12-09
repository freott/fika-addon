-- The addon's pages in the game settings (Options > AddOns > Fika Tweaks): a switch per tweak, and with Quickdraw
-- "Quickdraw bag menus": a row per menu with topic chips, and per menu an items view to switch bag items off.
local _, tweaks = ...
-- Fika's Noto Sans when Fika is on, else the game's font.
local fontFile = Fika and Fika.fontFiles and Fika.fontFiles.regular or STANDARD_TEXT_FONT

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = { 0.831, 0.690, 0.420 }
local PAD = 16
local ROW_GAP = 8

local titleFont = CreateFont("AddonTweaksTitleFont")
titleFont:SetFont(fontFile, 20, "")
titleFont:SetTextColor(1, 1, 1)
local bodyFont = CreateFont("AddonTweaksBodyFont")
bodyFont:SetFont(fontFile, 16, "")
bodyFont:SetTextColor(1, 1, 1)
local headingFont = CreateFont("AddonTweaksHeadingFont")
headingFont:SetFont(fontFile, 16, "")
headingFont:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
local secondaryFont = CreateFont("AddonTweaksSecondaryFont")
secondaryFont:SetFont(fontFile, 14, "")
secondaryFont:SetTextColor(0.65, 0.65, 0.65)
local chipFont = CreateFont("AddonTweaksChipFont")
chipFont:SetFont(fontFile, 14, "")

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

-- One page: a heading per changed addon with its parts below, in a scroll area. The items view of a bag menu takes
-- the whole page until Back.
local panel = CreateFrame("Frame")
panel:Hide()

local title = panel:CreateFontString(nil, "OVERLAY")
title:SetFontObject(titleFont)
title:SetPoint("TOPLEFT", PAD, -PAD)
title:SetText("Fika Tweaks")

local backButton = CreateChip(panel, "Back")
backButton:SetPoint("TOPRIGHT", -PAD, -PAD)
PaintChip(backButton, false)

local scroll = CreateFrame("ScrollFrame", nil, panel, "ScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -PAD)
scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -32, PAD)
local content = CreateFrame("Frame", nil, scroll)
content:SetSize(1, 1)
scroll:SetScrollChild(content)

local Render, ShowView

-- Chips wrap by width, so a resize lays the page out again.
scroll:SetScript("OnSizeChanged", function(_, width)
    content:SetWidth(width)
    if panel:IsShown() then Render() end
end)

local function CreateText(font)
    local text = content:CreateFontString(nil, "OVERLAY")
    text:SetFontObject(font)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(true)
    return text
end

-- The page stacks its parts from the top on each render: y is how far down the next one goes.
local y
local function Place(part, height, gapAbove)
    part:ClearAllPoints()
    part:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + gapAbove))
    -- TOPRIGHT, not RIGHT: a RIGHT anchor also pins the part's middle to the content's middle.
    part:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -(y + gapAbove))
    part:Show()
    y = y + gapAbove + height
end
local function PlaceText(text, gapAbove)
    text:SetWidth(content:GetWidth())
    Place(text, text:GetStringHeight(), gapAbove)
end

-- Angleur
local angleurHeading = CreateText(headingFont)
angleurHeading:SetText("Angleur")

local toggleRows = {}

local function CreateToggleRow(label, detail, settingKey, saveSetting)
    local row = CreateFrame("Frame", nil, content, "BackdropTemplate")
    SetCardBackdrop(row)
    row:SetHeight(52)
    row.name = row:CreateFontString(nil, "OVERLAY")
    row.name:SetFontObject(bodyFont)
    row.name:SetPoint("TOPLEFT", 12, -8)
    row.name:SetText(label)
    row.detail = row:CreateFontString(nil, "OVERLAY")
    row.detail:SetFontObject(secondaryFont)
    row.detail:SetPoint("TOPLEFT", 12, -30)
    row.detail:SetJustifyH("LEFT")
    row.detail:SetWordWrap(true)
    row.detail:SetText(detail)
    row:EnableMouse(true)
    row.settingKey = settingKey
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(32, 32)
    row.check:SetPoint("RIGHT", -10, 0)
    row.check:SetScript("OnClick", function(check)
        saveSetting(check:GetChecked() and true or false)
        row.check:SetChecked(AddonTweaksDB[settingKey] ~= false)
    end)
    row:SetScript("OnMouseUp", function() row.check:Click() end)
    toggleRows[#toggleRows + 1] = row
    return row
end

local angleurRow = CreateToggleRow("Cast on key down", "One Key method: the cast starts when you press the key, not when you let go.",
    "isAngleurKeyDownOn", tweaks.SetAngleurKeyDown)

-- EllesmereUI: Quickdraw bag menus. Only with Quickdraw.
local quickdraw = tweaks.quickdraw
local hasBagMenus = quickdraw ~= nil and tweaks.BAG_TOPICS ~= nil

local euiHeading = CreateText(headingFont)
euiHeading:SetText("EllesmereUI")
local bagMenusName = CreateText(bodyFont)
bagMenusName:SetText("Quickdraw bag menus")
local bagMenusText = CreateText(secondaryFont)
bagMenusText:SetText("Each Quickdraw menu can also show items from your bags. Pick topics, and every bag item of that topic shows at the end of the menu, after your own entries.")

-- The items view.
local itemsTitle = CreateText(bodyFont)
local itemsText = CreateText(secondaryFont)
itemsText:SetText("Items you switch off stay off, even after you run out and get more.")
local emptyText = CreateText(secondaryFont)
emptyText:SetText("No bag items match these topics")

-- nil shows the page, a palette index shows that menu's items.
local viewingPaletteIndex
local menuRows, itemRows = {}, {}

local CHIPS_TOP = 44
local CHIP_GAP = 8
local ICON_SIZE = 24
local MAX_ICONS = 12

-- Chips fill a line, then wrap, so all topics show at any panel width. Then the line of icons the menu adds.
local function FlowChips(row)
    local lineWidth = content:GetWidth() - 24
    local x, chipY = 0, 0
    for _, chip in ipairs(row.chips) do
        local chipWidth = chip:GetWidth()
        if x > 0 and x + chipWidth > lineWidth then
            x, chipY = 0, chipY + chip:GetHeight() + CHIP_GAP
        end
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", row, "TOPLEFT", 12 + x, -(CHIPS_TOP + chipY))
        x = x + chipWidth + CHIP_GAP
    end
    local addsTop = CHIPS_TOP + chipY + row.chips[1]:GetHeight() + 10
    row.adds:ClearAllPoints()
    row.adds:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -(addsTop + 4))
    row:SetHeight(addsTop + ICON_SIZE + 12)
end

local function CreateMenuRow()
    local row = CreateFrame("Frame", nil, content, "BackdropTemplate")
    SetCardBackdrop(row)
    row.name = row:CreateFontString(nil, "OVERLAY")
    row.name:SetFontObject(bodyFont)
    row.name:SetPoint("TOPLEFT", 12, -14)

    row.itemsButton = CreateChip(row, "Items")
    row.itemsButton:SetPoint("TOPRIGHT", -12, -8)
    PaintChip(row.itemsButton, false)

    row.chips = {}
    for i, topic in ipairs(tweaks.BAG_TOPICS) do
        local chip = CreateChip(row, topic.label)
        chip.topicKey = topic.key
        chip.label = topic.label
        row.chips[i] = chip
    end
    row.adds = row:CreateFontString(nil, "OVERLAY")
    row.adds:SetFontObject(secondaryFont)
    row.icons = {}
    for i = 1, MAX_ICONS do
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(ICON_SIZE, ICON_SIZE)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetPoint("LEFT", i == 1 and row.adds or row.icons[i - 1], "RIGHT", i == 1 and 8 or 4, 0)
        row.icons[i] = icon
    end
    return row
end

local function CreateItemRow()
    local row = CreateFrame("Button", nil, content, "BackdropTemplate")
    SetCardBackdrop(row)
    row:SetHeight(52)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(32, 32)
    row.icon:SetPoint("LEFT", 10, 0)
    row.name = row:CreateFontString(nil, "OVERLAY")
    row.name:SetFontObject(bodyFont)
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, 1)
    row.detail = row:CreateFontString(nil, "OVERLAY")
    row.detail:SetFontObject(secondaryFont)
    row.detail:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 10, -1)
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(32, 32)
    row.check:SetPoint("RIGHT", -10, 0)
    row:SetScript("OnClick", function() row.check:Click() end)
    return row
end

local function ToggleTopic(paletteIndex, topicKey)
    local palette = quickdraw.EnsurePalette(paletteIndex)
    if not palette then return end
    local topics = tweaks.TopicsOf(palette) or {}
    topics[topicKey] = not topics[topicKey] or nil
    palette.tweaksBagTopics = next(topics) and topics or nil
    tweaks.RefreshBagMenus()
    Render()
end

local function SetItemSwitchedOff(paletteIndex, itemID, isOff)
    local palette = quickdraw.EnsurePalette(paletteIndex)
    if not palette then return end
    local switchedOff = palette.tweaksSwitchedOffItems or {}
    switchedOff[itemID] = isOff or nil
    palette.tweaksSwitchedOffItems = next(switchedOff) and switchedOff or nil
    tweaks.RefreshBagMenus()
end

local function MenuName(palette, paletteIndex)
    return palette and palette.name or quickdraw.AutoPaletteName(paletteIndex)
end

local function HideAll()
    for _, part in ipairs({ angleurHeading, angleurRow, euiHeading, bagMenusName, bagMenusText, itemsTitle, itemsText, emptyText }) do
        part:Hide()
    end
    for _, row in ipairs(menuRows) do row:Hide() end
    for _, row in ipairs(itemRows) do row:Hide() end
end

local function RenderMenus()
    angleurRow.check:SetChecked(AddonTweaksDB.isAngleurKeyDownOn ~= false)
    PlaceText(angleurHeading, 0)
    -- The detail wraps left of the check box; the row grows with it.
    angleurRow.detail:SetWidth(content:GetWidth() - 12 - 52)
    angleurRow:SetHeight(math.max(52, math.ceil(30 + angleurRow.detail:GetStringHeight() + 8)))
    Place(angleurRow, angleurRow:GetHeight(), 8)
    if not hasBagMenus then return end
    PlaceText(euiHeading, 24)
    PlaceText(bagMenusName, 8)
    PlaceText(bagMenusText, 4)

    -- One bag scan per render: the chip counts and each menu's icons come from it.
    local byTopic = tweaks.ScanBagTopics()
    local profile = quickdraw.Profile()
    for paletteIndex = 1, quickdraw.PaletteCount() do
        local row = menuRows[paletteIndex] or CreateMenuRow()
        menuRows[paletteIndex] = row
        local palette = profile and profile.palettes and profile.palettes[paletteIndex]
        local topics = palette and tweaks.TopicsOf(palette)
        row.name:SetText(MenuName(palette, paletteIndex))
        for _, chip in ipairs(row.chips) do
            chip.text:SetText(chip.label .. "  " .. #byTopic[chip.topicKey])
            chip:SetWidth(chip.text:GetStringWidth() + 24)
            PaintChip(chip, topics and topics[chip.topicKey])
            chip:SetScript("OnClick", function() ToggleTopic(paletteIndex, chip.topicKey) end)
        end
        local switchedOff = palette and palette.tweaksSwitchedOffItems or {}
        local added = {}
        for _, itemID in ipairs(tweaks.MatchingBagItems(topics or {}, byTopic)) do
            if not switchedOff[itemID] then added[#added + 1] = itemID end
        end
        row.adds:SetText(#added == 0 and "Adds nothing" or ("Adds " .. #added .. ":"))
        for i, icon in ipairs(row.icons) do
            icon:SetShown(added[i] ~= nil)
            if added[i] then icon:SetTexture(C_Item.GetItemIconByID(added[i])) end
        end
        FlowChips(row)
        row.itemsButton:SetEnabled(topics ~= nil)
        row.itemsButton:SetAlpha(topics and 1 or 0.4)
        row.itemsButton:SetScript("OnClick", function() ShowView(paletteIndex) end)
        Place(row, row:GetHeight(), paletteIndex == 1 and 12 or ROW_GAP)
    end
end

local function RenderItems(paletteIndex)
    local palette = quickdraw.EnsurePalette(paletteIndex)
    itemsTitle:SetText("Quickdraw menu " .. MenuName(palette, paletteIndex) .. ": items")
    PlaceText(itemsTitle, 0)
    PlaceText(itemsText, 4)

    local itemIDs = tweaks.MatchingBagItems(palette and tweaks.TopicsOf(palette) or {})
    local switchedOff = palette and palette.tweaksSwitchedOffItems or {}
    for i, itemID in ipairs(itemIDs) do
        local row = itemRows[i] or CreateItemRow()
        itemRows[i] = row
        row.icon:SetTexture(C_Item.GetItemIconByID(itemID))
        row.name:SetText(C_Item.GetItemNameByID(itemID) or ("Item " .. itemID))
        row.detail:SetText(PlayerHasToy(itemID) and "Toy"
            or (C_Item.GetItemCount(itemID) .. " in your bags"))
        row.check:SetChecked(not switchedOff[itemID])
        row.check:SetScript("OnClick", function(check)
            SetItemSwitchedOff(paletteIndex, itemID, not check:GetChecked())
        end)
        Place(row, row:GetHeight(), i == 1 and 12 or ROW_GAP)
    end
    if #itemIDs == 0 then PlaceText(emptyText, 12) end
end

function Render()
    HideAll()
    y = 0
    backButton:SetShown(viewingPaletteIndex ~= nil)
    if viewingPaletteIndex then
        RenderItems(viewingPaletteIndex)
    else
        RenderMenus()
    end
    content:SetHeight(math.max(y, 1))
end

-- Only a change of view scrolls back to the top; a tapped chip keeps the place.
function ShowView(paletteIndex)
    viewingPaletteIndex = paletteIndex
    scroll:SetVerticalScroll(0)
    Render()
end

backButton:SetScript("OnClick", function() ShowView(nil) end)

panel:SetScript("OnShow", function(self)
    if hasBagMenus then self:RegisterEvent("BAG_UPDATE_DELAYED") end
    ShowView(nil)
end)
panel:SetScript("OnHide", function(self)
    self:UnregisterEvent("BAG_UPDATE_DELAYED")
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
end)
panel:SetScript("OnEvent", function(self, event)
    if InCombatLockdown() then
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then self:UnregisterEvent(event) end
    Render()
end)

-- Under Fika's page when Fika is on, else a page of its own.
if Fika and Fika.settingsCategory then
    Settings.RegisterCanvasLayoutSubcategory(Fika.settingsCategory, panel, "Fika Tweaks")
else
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, "Fika Tweaks"))
end
