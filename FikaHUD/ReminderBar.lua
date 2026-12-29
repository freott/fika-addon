-- The buff reminder bar: secure icon buttons above the action bars, so a click uses the item or casts the imbue.
-- They change only out of combat: a state driver hides the bar in combat (ReminderFightBar.lua shows there instead), and
-- the refresh after it catches up.

local _, hud = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = Fika.Style.color.gold
local AMBER = { 0.95, 0.76, 0.31 }
local DIM = { 0.65, 0.65, 0.65 }
hud.reminderIconSize, hud.reminderIconGap = 46, 8
local iconSize, iconGap, edgeSize = hud.reminderIconSize, hud.reminderIconGap, 2
-- A name of 12 letters, the longest the game allows, at 14 px.
local memberCellWidth = 116
local flyoutIconSize, flyoutGap = 36, 4
local buttons, flyoutButtons = {}, {}
local isDriverOn, isRefreshPending = false, false
local nextCheckTimer, countdownTicker, shownPlace, isShownInGroup

local bar = CreateFrame("Frame", "ForeverHUDReminderBar", UIParent)
bar:SetSize(iconSize, iconSize)
bar:SetFrameStrata("MEDIUM")
bar:Hide()

-- The spell a click casts: of a class buff the highest rank you know.
function hud.CastSpellID(icon)
    return icon.isClassBuff and hud.TopRankSpellID(icon.spellID) or icon.spellID
end

-- The game's own tooltip of the item the icon uses or the spell it casts; the reminder's lines go under it.
local function setGameTooltip(button, titleWithoutGameTooltip)
    local icon = button.icon
    -- With a hover list above the icon, the tooltip goes beside it, not over the list.
    GameTooltip:SetOwner(button, #(icon.alternativeIDs or {}) > 0 and "ANCHOR_RIGHT" or "ANCHOR_TOPRIGHT")
    if icon.itemID then
        GameTooltip:SetItemByID(icon.itemID)
    elseif icon.spellID then
        GameTooltip:SetSpellByID(hud.CastSpellID(icon))
    else
        GameTooltip:SetText(titleWithoutGameTooltip, 1, 1, 1)
        return
    end
    GameTooltip:AddLine(" ")
end

local function showImbueTooltip(button)
    local icon = button.icon
    setGameTooltip(button)
    GameTooltip:AddLine(icon.slot.label .. " · " .. hud.ReminderRuleText(icon.slot.key), DIM[1], DIM[2], DIM[3])
    local imbueNote = hud.ReminderImbueNote(icon)
    if imbueNote then GameTooltip:AddLine(imbueNote, DIM[1], DIM[2], DIM[3]) end
    if icon.expiresAt then
        GameTooltip:AddLine(hud.ReminderTimeText(icon.expiresAt - GetTime()) .. " left", AMBER[1], AMBER[2], AMBER[3])
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: hide " .. hud.SnoozeTimeText(), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:Show()
end

-- A class buff: cast on yourself, or on the group member the icon names.
local function showClassBuffTooltip(button)
    local icon = button.icon
    setGameTooltip(button)
    if icon.unit then
        GameTooltip:AddLine("Click: cast it on " .. icon.memberName, 1, 1, 1)
        for castID in pairs(icon.fromOthers) do
            GameTooltip:AddLine("Has " .. C_Spell.GetSpellName(castID) .. " from another paladin", DIM[1], DIM[2], DIM[3])
        end
        local shownCount, hiddenCount = math.min(#icon.otherNames, hud.memberTooltipNames), #icon.otherNames - hud.memberTooltipNames
        if shownCount > 0 then
            GameTooltip:AddLine("Then: " .. table.concat(icon.otherNames, ", ", 1, shownCount) .. (hiddenCount > 0 and " and " .. hiddenCount .. " more" or ""),
                DIM[1], DIM[2], DIM[3], true)
        end
    else
        GameTooltip:AddLine(icon.slot.label .. " · " .. hud.ReminderRuleText(icon.slot.key, nil, true), DIM[1], DIM[2], DIM[3])
        GameTooltip:AddLine("Click: cast it on yourself", 1, 1, 1)
    end
    if icon.expiresAt then
        GameTooltip:AddLine(hud.ReminderTimeText(icon.expiresAt - GetTime()) .. " left", AMBER[1], AMBER[2], AMBER[3])
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: hide " .. (icon.unit and icon.memberName .. " " or "") .. hud.SnoozeTimeText(), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:Show()
end

-- The warlock's demon: what it costs, or why the Imp comes instead.
local function showPetTooltip(button)
    local icon = button.icon
    setGameTooltip(button)
    GameTooltip:AddLine(icon.slot.label .. " · " .. hud.ReminderRuleText(icon.slot.key), DIM[1], DIM[2], DIM[3])
    GameTooltip:AddLine(icon.spellID == icon.slot.reviveSpellID and "Click: revive it" or "Click: summon it", 1, 1, 1)
    if icon.noShardFor then
        local wanted = (C_Spell.GetSpellName(icon.noShardFor) or ""):gsub("^Summon ", "")
        GameTooltip:AddLine("No Soul Shard: Imp instead of " .. wanted, AMBER[1], AMBER[2], AMBER[3])
    elseif icon.slot.shardItemID and icon.spellID ~= icon.slot.freeSpellID then
        GameTooltip:AddLine("Uses 1 Soul Shard (you have " .. icon.soulShards .. ")", DIM[1], DIM[2], DIM[3])
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: hide " .. hud.SnoozeTimeText(), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:Show()
end

-- The warlock's Healthstone: the rank it makes, and why it is greyed without a Soul Shard.
local function showHealthstoneTooltip(button)
    local icon = button.icon
    setGameTooltip(button)
    GameTooltip:AddLine(icon.slot.label .. " · " .. hud.ReminderRuleText(icon.slot.key), DIM[1], DIM[2], DIM[3])
    if icon.lowerStoneName then
        GameTooltip:AddLine("You have a " .. icon.lowerStoneName .. ", a lower rank", DIM[1], DIM[2], DIM[3])
    end
    if icon.hasNoShard then
        GameTooltip:AddLine("No Soul Shard", AMBER[1], AMBER[2], AMBER[3])
    else
        GameTooltip:AddLine("Click: create it", 1, 1, 1)
        GameTooltip:AddLine("Uses 1 Soul Shard (you have " .. icon.soulShards .. ")", DIM[1], DIM[2], DIM[3])
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: hide " .. hud.SnoozeTimeText(), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:Show()
end

-- The mage's mana gems: the one a click conjures, and every gem still missing.
local function showManaGemTooltip(button)
    local icon = button.icon
    setGameTooltip(button)
    GameTooltip:AddLine(icon.slot.label .. " · " .. hud.ReminderRuleText(icon.slot.key), DIM[1], DIM[2], DIM[3])
    GameTooltip:AddLine("Click: conjure it", 1, 1, 1)
    if #icon.missingNames > 1 then
        GameTooltip:AddLine("Then: " .. table.concat(icon.missingNames, ", ", 2), DIM[1], DIM[2], DIM[3], true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: hide " .. hud.SnoozeTimeText(), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:Show()
end

-- The warlock's Firestone: put it on the main hand, or create it first.
local function showFirestoneTooltip(button)
    local icon = button.icon
    setGameTooltip(button)
    GameTooltip:AddLine(icon.slot.label .. " · " .. hud.ReminderRuleText(icon.slot.key), DIM[1], DIM[2], DIM[3])
    if not icon.spellID then
        GameTooltip:AddLine("Click: put it on your main hand", 1, 1, 1)
    else
        GameTooltip:AddLine("None in your bags", DIM[1], DIM[2], DIM[3])
        if icon.lowerStoneName then
            GameTooltip:AddLine("You have a " .. icon.lowerStoneName .. ", a lower rank", DIM[1], DIM[2], DIM[3])
        end
        if icon.hasNoShard then
            GameTooltip:AddLine("No Soul Shard", AMBER[1], AMBER[2], AMBER[3])
        else
            GameTooltip:AddLine("Click: create it", 1, 1, 1)
            GameTooltip:AddLine("Uses 1 Soul Shard (you have " .. icon.soulShards .. ")", DIM[1], DIM[2], DIM[3])
        end
    end
    if icon.expiresAt then
        GameTooltip:AddLine(hud.ReminderTimeText(icon.expiresAt - GetTime()) .. " left", AMBER[1], AMBER[2], AMBER[3])
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: hide " .. hud.SnoozeTimeText(), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:Show()
end

-- Hunter ammo: how much is left, what the ammo bags hold, and what a click at a vendor buys.
local function showAmmoTooltip(button)
    local icon = button.icon
    setGameTooltip(button, "No ammo in your ammo slot")
    GameTooltip:AddLine(icon.slot.label .. " · " .. hud.ReminderRuleText(icon.slot.key), DIM[1], DIM[2], DIM[3])
    local leftText = hud.NumberText(icon.count) .. " left"
    if icon.capacity > 0 then leftText = leftText .. ", quiver holds " .. hud.NumberText(icon.capacity) end
    if icon.isLow then
        GameTooltip:AddLine(leftText, AMBER[1], AMBER[2], AMBER[3])
    else
        GameTooltip:AddLine(leftText, 1, 1, 1)
    end
    if icon.itemID then
        local buyCount = hud.AmmoToBuyCount(icon.slot, icon)
        GameTooltip:AddLine("Click at a vendor: buy " .. hud.NumberText(buyCount), 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: hide " .. hud.SnoozeTimeText(), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:Show()
end

local function showTooltip(button)
    local icon = button.icon
    if icon.isAmmo then return showAmmoTooltip(button) end
    if icon.isFirestone then return showFirestoneTooltip(button) end
    if icon.imbue then return showImbueTooltip(button) end
    if icon.isPet then return showPetTooltip(button) end
    if icon.isHealthstone then return showHealthstoneTooltip(button) end
    if icon.isManaGem then return showManaGemTooltip(button) end
    if icon.isClassBuff then return showClassBuffTooltip(button) end
    setGameTooltip(button)
    local ruleText = icon.isPicked and "your pick" or hud.ReminderRuleText(icon.slot.key)
    GameTooltip:AddLine(icon.slot.label .. " · " .. ruleText, DIM[1], DIM[2], DIM[3])
    GameTooltip:AddLine(icon.count .. " in bags", DIM[1], DIM[2], DIM[3])
    local poisonNote = hud.ReminderPoisonNote(icon)
    if poisonNote then GameTooltip:AddLine(poisonNote, DIM[1], DIM[2], DIM[3]) end
    if icon.expiresAt then
        GameTooltip:AddLine(hud.ReminderTimeText(icon.expiresAt - GetTime()) .. " left", AMBER[1], AMBER[2], AMBER[3])
    end
    if icon.chargesLeft then GameTooltip:AddLine(icon.chargesLeft .. " charges left", AMBER[1], AMBER[2], AMBER[3]) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: hide " .. hud.SnoozeTimeText(), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:Show()
end

-- The look of a bar icon and of an icon in the hover list: a quality edge, the icon, the count.
local function createIconButton(name, parent, size)
    local button = CreateFrame("Button", name, parent, "SecureActionButtonTemplate, BackdropTemplate")
    button:SetSize(size, size)
    -- The template acts on the key-down or key-up click, by the ActionButtonUseKeyDown setting.
    button:RegisterForClicks("AnyUp", "AnyDown")
    button:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = edgeSize })
    button:SetBackdropColor(0.05, 0.05, 0.05, 1)
    -- Inset by the edge: the icon is drawn above the backdrop and would hide it.
    button.texture = button:CreateTexture(nil, "ARTWORK")
    button.texture:SetPoint("TOPLEFT", edgeSize, -edgeSize)
    button.texture:SetPoint("BOTTOMRIGHT", -edgeSize, edgeSize)
    button.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button:SetHighlightTexture(WHITE)
    button:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.10)
    button.count = button:CreateFontString(nil, "OVERLAY")
    button.count:SetFont(hud.fontFile, 16, "OUTLINE")
    button.count:SetTextColor(1, 1, 1)
    button.count:SetJustifyH("RIGHT")
    button.count:SetPoint("BOTTOMRIGHT", -3, 3)
    return button
end

local flyout, openFlyout, closeFlyoutSoon

local function createButton(index)
    local button = createIconButton("ForeverHUDReminderButton" .. index, bar, iconSize)
    -- The gold arrow on top: the hover list has other items or spells for this slot.
    button.more = Fika.Style.Glyph(button, "chevron", 16, "gold", "OVERLAY")
    button.more:SetRotation(math.pi)
    -- Its drawn part sits on the icon's top edge, inside the button, so hovering the arrow opens the list.
    button.more:SetPoint("CENTER", button, "TOP", 0, -3)
    button.timeLeft = button:CreateFontString(nil, "OVERLAY")
    button.timeLeft:SetFont(hud.fontFile, 14, "OUTLINE")
    button.timeLeft:SetTextColor(AMBER[1], AMBER[2], AMBER[3])
    button.timeLeft:SetJustifyH("CENTER")
    button.timeLeft:SetPoint("BOTTOM", button, "TOP", 0, 4)
    button.memberName = button:CreateFontString(nil, "OVERLAY")
    button.memberName:SetFont(Fika.Style.fontFiles.semibold, 14, "OUTLINE")
    button.memberName:SetPoint("TOP", button, "BOTTOM", 0, -3)
    -- Beside the icon, not on it: a number on it is a count in the bags.
    button.othersCount = button:CreateFontString(nil, "OVERLAY")
    button.othersCount:SetFont(Fika.Style.fontFiles.semibold, 14, "OUTLINE")
    button.othersCount:SetTextColor(DIM[1], DIM[2], DIM[3])
    button.othersCount:SetPoint("LEFT", button, "RIGHT", 4, 0)
    button:SetScript("OnEnter", function(self)
        showTooltip(self)
        openFlyout(self)
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
        closeFlyoutSoon()
    end)
    -- Left click is the secure action; right click has no action type, so it only snoozes.
    button:HookScript("OnClick", function(self, mouseButton, isDown)
        if isDown then return end
        -- Ammo has no secure action: a left click buys at an open vendor.
        if mouseButton == "LeftButton" and self.icon.isAmmo then
            hud.BuyAmmo(self.icon.slot)
            return
        end
        if mouseButton == "LeftButton" and self.icon.unit then hud.NoteMemberClick(self.icon) end
        if mouseButton ~= "RightButton" then return end
        GameTooltip:Hide()
        hud.SnoozeReminderSlot(self.icon.unit and hud.MemberSnoozeKey(self.icon) or self.icon.slot.key, time())
        hud.RequestReminderRefresh()
    end)
    return button
end

local function paintEdge(button, icon)
    local quality = icon.itemID and C_Item.GetItemQualityByID(icon.itemID)
    local qualityColor = quality and quality >= 2 and ITEM_QUALITY_COLORS[quality]
    if icon.expiresAt or icon.chargesLeft or icon.isLow then
        button:SetBackdropBorderColor(AMBER[1], AMBER[2], AMBER[3], 1)
    elseif qualityColor then
        button:SetBackdropBorderColor(qualityColor.r, qualityColor.g, qualityColor.b, 1)
    else
        button:SetBackdropBorderColor(1, 1, 1, 0.2)
    end
end

local function updateCountdowns()
    local isAnyRunningOut = false
    for _, button in ipairs(buttons) do
        if button:IsShown() and button.icon.expiresAt then
            local secondsLeft = button.icon.expiresAt - GetTime()
            button.timeLeft:SetText(hud.ReminderTimeText(secondsLeft))
            isAnyRunningOut = true
        end
    end
    return isAnyRunningOut
end

-- Out of combat only: sets the secure buttons for these icons and hides the rest.
local handInventorySlots = { mainHand = INVSLOT_MAINHAND, offHand = INVSLOT_OFFHAND }

-- A stone or poison by the hand macro, any other item by the secure item action.
local function setItemAction(button, slot, itemID)
    button:SetAttribute("unit", nil)
    button:SetAttribute("spell", nil)
    if slot.hand then
        -- A secure "item" action takes no target slot, so a stone or poison uses a macro: the item, then its hand.
        -- On a weapon that has one already, the game asks to replace it.
        button:SetAttribute("type1", "macro")
        button:SetAttribute("macrotext", "/use item:" .. itemID .. "\n/use " .. handInventorySlots[slot.hand])
        button:SetAttribute("item", nil)
    else
        button:SetAttribute("type1", "item")
        button:SetAttribute("item", "item:" .. itemID)
        button:SetAttribute("macrotext", nil)
    end
end

-- The hover list: the slot's other items in the bags or other spells you know, above the icon, best first next to it.
-- A child of the bar, so the bar's state driver hides it in combat too.
flyout = CreateFrame("Frame", nil, bar)
flyout:SetFrameStrata("HIGH")
-- The padding between its buttons counts as the list: leaving it closes the list.
flyout:EnableMouse(true)
flyout:Hide()
local flyoutFill = Fika.Style.RoundedFill(flyout, Fika.Style.radius.control)
flyoutFill:SetColor("panel", 1)

local function showFlyoutTooltip(button)
    local icon = button.icon
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    if icon.isClassBuff then
        GameTooltip:SetSpellByID(hud.CastSpellID(icon))
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: cast it on " .. (icon.memberName or "yourself"), 1, 1, 1)
    else
        GameTooltip:SetItemByID(icon.itemID)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(icon.slot.label .. " · " .. hud.ReminderRuleText(icon.slot.key), DIM[1], DIM[2], DIM[3])
        GameTooltip:AddLine(icon.count .. " in bags", DIM[1], DIM[2], DIM[3])
    end
    GameTooltip:Show()
end

local function hideFlyout()
    if InCombatLockdown() then return end
    if GameTooltip:GetOwner() and GameTooltip:GetOwner():GetParent() == flyout then GameTooltip:Hide() end
    flyout:Hide()
    flyout.owner, flyout.iconKey = nil, nil
end

local function createFlyoutButton(index)
    local button = createIconButton("ForeverHUDReminderFlyoutButton" .. index, flyout, flyoutIconSize)
    button.count:SetFont(hud.fontFile, 14, "OUTLINE")
    button:SetScript("OnEnter", showFlyoutTooltip)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
        closeFlyoutSoon()
    end)
    -- The secure action uses the item on the down or the up half (ActionButtonUseKeyDown); the hook remembers the pick
    -- on both, then closes the list on the up half, so the list cannot use a second one. Right click does nothing here.
    button:HookScript("OnClick", function(self, mouseButton, isDown)
        if mouseButton ~= "LeftButton" then return end
        -- A spell needs no pick: the one on last is remembered (remembersLast).
        if self.icon.itemID then hud.SetReminderPick(self.icon.slot.key, self.icon.itemID) end
        if isDown then return end
        if self.icon.unit then hud.NoteMemberClick(self.icon) end
        GameTooltip:Hide()
        hideFlyout()
    end)
    return button
end

-- Your own Blessing and a member's share a slot.
local function iconKey(icon) return icon.slot.key .. (icon.guid or "") end

-- Out of combat only, like every change to the secure buttons. An icon without others closes the list.
function openFlyout(owner)
    if InCombatLockdown() then return end
    local alternativeIDs = owner.icon and owner.icon.alternativeIDs or {}
    if #alternativeIDs == 0 then return hideFlyout() end
    for index, alternativeID in ipairs(alternativeIDs) do
        local button = flyoutButtons[index] or createFlyoutButton(index)
        flyoutButtons[index] = button
        local slot = owner.icon.slot
        button.icon = owner.icon.isClassBuff and { slot = slot, spellID = alternativeID, isClassBuff = true, unit = owner.icon.unit, guid = owner.icon.guid,
                memberName = owner.icon.memberName }
            or { slot = slot, itemID = alternativeID, count = C_Item.GetItemCount(alternativeID) }
        hud.SetReminderAction(button, button.icon)
        button.texture:SetTexture(hud.ReminderIconTexture(button.icon))
        button.count:SetText(button.icon.count or "")
        paintEdge(button, button.icon)
        button:ClearAllPoints()
        button:SetPoint("BOTTOM", flyout, "BOTTOM", 0, flyoutGap + (index - 1) * (flyoutIconSize + flyoutGap))
        button:Show()
        if GameTooltip:GetOwner() == button then showFlyoutTooltip(button) end
    end
    for index = #alternativeIDs + 1, #flyoutButtons do flyoutButtons[index]:Hide() end
    flyout:SetSize(flyoutIconSize + 2 * flyoutGap, #alternativeIDs * (flyoutIconSize + flyoutGap) + flyoutGap)
    flyout:ClearAllPoints()
    -- Flush on the icon's top: no gap where the mouse would leave both on its way up.
    flyout:SetPoint("BOTTOM", owner, "TOP", 0, 0)
    flyout.owner, flyout.iconKey = owner, iconKey(owner.icon)
    flyout:Show()
end

-- The mouse left the icon or the list: close unless it is on one of them a moment later (on its way from one to the other).
function closeFlyoutSoon()
    if InCombatLockdown() then return end
    C_Timer.After(0.2, function()
        if InCombatLockdown() or not flyout:IsShown() or flyout:IsMouseOver() or (flyout.owner and flyout.owner:IsMouseOver()) then return end
        hideFlyout()
    end)
end

flyout:SetScript("OnLeave", closeFlyoutSoon)

-- The secure action of an icon's left click. Out of combat only.
function hud.SetReminderAction(button, icon)
    button:SetAttribute("unit", nil)
    if icon.isAmmo then
        -- No secure action: the click hook buys at a vendor.
        button:SetAttribute("type1", nil)
        button:SetAttribute("spell", nil)
        button:SetAttribute("item", nil)
        button:SetAttribute("macrotext", nil)
    elseif icon.isClassBuff then
        -- On you or the group member it names, whatever is targeted.
        button:SetAttribute("type1", "spell")
        button:SetAttribute("spell", hud.CastSpellID(icon))
        button:SetAttribute("unit", icon.unit or "player")
        button:SetAttribute("item", nil)
        button:SetAttribute("macrotext", nil)
    elseif icon.isPet then
        -- By name, so the game casts the summon the character knows.
        button:SetAttribute("type1", "spell")
        button:SetAttribute("spell", C_Spell.GetSpellName(icon.spellID))
        button:SetAttribute("item", nil)
        button:SetAttribute("macrotext", nil)
    elseif icon.isHealthstone or icon.isManaGem or (icon.isFirestone and icon.spellID) then
        -- By id, so the rank shown is the rank made. Without a Soul Shard the click does nothing. A Firestone in
        -- the bags goes on the main hand by the stone macro below.
        button:SetAttribute("type1", not icon.hasNoShard and "spell" or nil)
        button:SetAttribute("spell", not icon.hasNoShard and icon.spellID or nil)
        button:SetAttribute("item", nil)
        button:SetAttribute("macrotext", nil)
    elseif icon.imbue then
        -- An imbue is a spell; without dual wield it goes on the main hand.
        button:SetAttribute("type1", "spell")
        button:SetAttribute("spell", icon.spellID)
        button:SetAttribute("item", nil)
        button:SetAttribute("macrotext", nil)
    else
        setItemAction(button, icon.slot, icon.itemID)
    end
end

function hud.ReminderIconTexture(icon)
    return icon.texture or icon.spellID and C_Spell.GetSpellTexture(icon.spellID) or C_Item.GetItemIconByID(icon.itemID)
end

local function showMemberName(button, icon)
    button.memberName:SetText(icon.memberName or "")
    local classColor = RAID_CLASS_COLORS[icon.classFile]
    if classColor then button.memberName:SetTextColor(classColor.r, classColor.g, classColor.b) end
    button.othersCount:SetText(icon.unit and #icon.otherNames > 0 and "+" .. #icon.otherNames or "")
    -- The same room for every name, so the icon stays under the mouse when the next name comes.
    return icon.unit and memberCellWidth or iconSize
end

local function applyIcons(icons)
    local left = 0
    for index, icon in ipairs(icons) do
        local button = buttons[index] or createButton(index)
        buttons[index] = button
        button.icon = icon
        hud.SetReminderAction(button, icon)
        button.texture:SetTexture(hud.ReminderIconTexture(icon))
        button.texture:SetDesaturated(icon.hasNoShard == true)
        button.count:SetText(icon.count or "")
        paintEdge(button, icon)
        local hasAlternatives = #(icon.alternativeIDs or {}) > 0
        button.more:SetShown(hasAlternatives)
        button.timeLeft:SetPoint("BOTTOM", button, "TOP", 0, hasAlternatives and 10 or 4)
        button.timeLeft:SetShown(icon.expiresAt ~= nil or icon.chargesLeft ~= nil)
        if icon.chargesLeft and not icon.expiresAt then button.timeLeft:SetText(icon.chargesLeft .. " charges") end
        local width = showMemberName(button, icon)
        button:ClearAllPoints()
        button:SetPoint("LEFT", bar, "LEFT", left + (width - iconSize) / 2, 0)
        left = left + width + iconGap
        button:Show()
        -- Clicked again under the mouse (the next mana gem): the open tooltip follows the new icon.
        if GameTooltip:GetOwner() == button then showTooltip(button) end
    end
    for index = #icons + 1, #buttons do buttons[index]:Hide() end
    -- The list stays while the mouse is on its icon, or on the list and the icon still shows that slot.
    local owner = flyout.owner
    local isStillHovered = owner and owner:IsShown() and (owner:IsMouseOver()
        or flyout:IsMouseOver() and iconKey(owner.icon) == flyout.iconKey)
    if isStillHovered then openFlyout(owner) else hideFlyout() end
    bar:SetSize(math.max(iconSize, left - iconGap), iconSize)
    if countdownTicker then countdownTicker:Cancel() end
    countdownTicker = nil
    if updateCountdowns() then countdownTicker = C_Timer.NewTicker(1, updateCountdowns) end
end

-- The top of the highest shown bottom action bar, in UIParent units. The consumable bar uses it too.
function hud.ActionBarsTop()
    local top
    for _, actionBar in ipairs({ MainActionBar, MultiBarBottomLeft, MultiBarBottomRight }) do
        local actionBarTop = actionBar and actionBar:IsShown() and actionBar:GetTop()
        if actionBarTop then
            actionBarTop = actionBarTop * actionBar:GetEffectiveScale() / UIParent:GetEffectiveScale()
            top = math.max(top or 0, actionBarTop)
        end
    end
    return top or 120
end

-- Where the player put it, or centered above the highest shown bottom action bar.
local function placeBar()
    local position = hud.ReminderSettings().reminderPosition
    bar:ClearAllPoints()
    if position then
        hud.PutAt(bar, position)
        return
    end
    bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, hud.ActionBarsTop() + 24)
end

-- Your own icons, then the group members'. Only the members' part is read again when a member's buffs or range change.
local ownIcons, shownMembers = {}, nil

local function memberIconsText(icons)
    local parts = {}
    for _, icon in ipairs(icons) do
        for castID in pairs(icon.fromOthers) do parts[#parts + 1] = castID end
        parts[#parts + 1] = table.concat({ icon.slot.key, icon.unit, icon.guid, icon.memberName, hud.CastSpellID(icon), icon.expiresAt or "",
            table.concat(icon.alternativeIDs, ","), table.concat(icon.otherNames, ",") }, ":")
    end
    return table.concat(parts, ";")
end

local function applyAllIcons()
    local memberIcons, nextCheck = hud.MemberIcons(hud.ReminderSettings(), time())
    hud.ScheduleMemberCheck(nextCheck)
    local text = memberIconsText(memberIcons)
    if text == shownMembers then return end
    shownMembers = text
    local icons = {}
    for _, icon in ipairs(ownIcons) do icons[#icons + 1] = icon end
    for _, icon in ipairs(memberIcons) do icons[#icons + 1] = icon end
    applyIcons(icons)
end

function hud.RefreshMemberIcons()
    if InCombatLockdown() then return end
    applyAllIcons()
end

-- Returns true once the bar is up to date.
local function refreshNow()
    -- Combat lockdown: no Show, Hide or SetAttribute on the bar or its buttons. PLAYER_REGEN_ENABLED refreshes.
    if InCombatLockdown() then return end
    local settings = hud.ReminderSettings()
    shownPlace, isShownInGroup = hud.CurrentPlace(), IsInGroup()
    if nextCheckTimer then nextCheckTimer:Cancel() end
    nextCheckTimer = nil
    -- Placed also when off: the row of a fight hangs on the bar.
    placeBar()
    if not settings.isReminderShown then
        if isDriverOn then UnregisterStateDriver(bar, "visibility") end
        isDriverOn = false
        bar:Hide()
        hud.WatchMembers(false)
        ownIcons, shownMembers = {}, nil
        applyIcons({})
        hud.PrepareFightBar({})
        Fika.RefreshEditMode()
        return true
    end
    if not isDriverOn then RegisterStateDriver(bar, "visibility", "[combat] hide; show") end
    isDriverOn = true
    local icons, fightIcons = {}, {}
    -- Not a place for the reminder: only the slots that show anywhere (ammo), for a class that has one.
    local isPlace = shownPlace ~= nil and settings.reminderPlaces[shownPlace] == true
    if isPlace or hud.HasAnyPlaceSlot() then
        local bagCounts = hud.ReminderBagCounts()
        local state = hud.ReadReminderState(bagCounts)
        -- A secret value (auras restricted here): keep the bar as it is.
        if not state then
            Fika.RefreshEditMode()
            return
        end
        local clockTime = time()
        local iconsForFight, otherIcons = {}, {}
        for _, icon in ipairs(hud.ReminderIcons(state, bagCounts, settings, clockTime, nil, not isPlace)) do
            local list = hud.IsFightSlot(icon.slot) and iconsForFight or otherIcons
            list[#list + 1] = icon
        end
        -- What leaves in a fight (food) sits last, so the others keep their place at the pull.
        icons = iconsForFight
        for _, icon in ipairs(otherIcons) do icons[#icons + 1] = icon end
        if isPlace and settings.isReminderInCombat then fightIcons = hud.FightIcons(state, bagCounts, settings, clockTime, nil, icons) end
        for _, icon in ipairs(icons) do
            if icon.secondsLeft then icon.expiresAt = GetTime() + icon.secondsLeft end
        end
        local nextCheck = hud.ReminderNextCheck(state, settings, clockTime)
        if nextCheck then nextCheckTimer = C_Timer.NewTimer(nextCheck + 0.5, hud.RequestReminderRefresh) end
    end
    hud.WatchMembers(isPlace and settings.isReminderForMembers)
    ownIcons, shownMembers = icons, nil
    applyAllIcons()
    hud.PrepareFightBar(fightIcons)
    Fika.RefreshEditMode()
    return true
end

-- Events come in bursts (a bag sort, an aura change per buff); one refresh half a second later covers them.
-- In combat nothing at all: PLAYER_REGEN_ENABLED refreshes.
function hud.RequestReminderRefresh()
    if isRefreshPending or InCombatLockdown() then return end
    isRefreshPending = true
    C_Timer.After(0.5, function()
        -- A fight that started in between did it already.
        if not isRefreshPending then return end
        isRefreshPending = false
        refreshNow()
    end)
end

-- The icons of the first slots picked, for edit mode while no buff is missing.
local function previewIcons()
    if buttons[1] and buttons[1]:IsShown() then return nil end
    local icons, isAdded = {}, {}
    local classFile = select(2, UnitClass("player"))
    for _, slot in ipairs(hud.reminderData.slots) do
        if #icons < 4 and (not slot.classFile or slot.classFile == classFile) and hud.IsReminderSlotChosen(FikaHUDDB, slot) then
            local icon = hud.ReminderSlotIcon(slot)
            if icon and not isAdded[icon] then
                icons[#icons + 1] = icon
                isAdded[icon] = true
            end
        end
    end
    return icons, iconSize
end

Fika.RegisterMovable({
    name = "Your buffs", folder = "FikaHUD", pageName = "Your buffs",
    isOn = function() return hud.ReminderSettings().isReminderShown end,
    readPlace = function() return hud.ReminderSettings().reminderPosition or nil end,
    writePlace = function(place)
        -- false, not nil: nil is the place every character shared before.
        hud.SetReminderSetting("reminderPosition", place or false)
        refreshNow()
    end,
    startEditing = function()
        refreshNow()
        return bar
    end,
    previewIcons = previewIcons,
})

-- In combat the bar listens only for combat to end: it is hidden then, and UNIT_AURA alone fires many times a
-- second in a fight. PLAYER_REGEN_DISABLED comes before the lockdown, so the events can change there.
local function listenOutOfCombat()
    bar:RegisterUnitEvent("UNIT_AURA", "player")
    bar:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
    -- A pet out, dismissed or dead; landing from a flight.
    bar:RegisterUnitEvent("UNIT_PET", "player")
    -- A hunter's pet that dies or is revived stays the same pet: no other event says so.
    if select(2, UnitClass("player")) == "HUNTER" then bar:RegisterUnitEvent("UNIT_FLAGS", "pet") end
    for _, eventName in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "ZONE_CHANGED_NEW_AREA", "PLAYER_CONTROL_GAINED",
        "PLAYER_ENTERING_WORLD", "PLAYER_UPDATE_RESTING", "GROUP_ROSTER_UPDATE", "GET_ITEM_INFO_RECEIVED", "LEARNED_SPELL_IN_SKILL_LINE" }) do
        bar:RegisterEvent(eventName)
    end
end

bar:RegisterEvent("PLAYER_LOGIN")
bar:SetScript("OnEvent", function(_, event, ...)
    if event == "GET_ITEM_INFO_RECEIVED" then
        -- Only the reminder's own items: other addons load thousands of items, at the AH for one.
        local itemID, isLoaded = ...
        if not isLoaded or not hud.reminderData.items[itemID] then return end
    elseif event == "GROUP_ROSTER_UPDATE" then
        -- Only solo, party or raid counts, not who is in it. A battleground is one place before and after its raid forms.
        if hud.CurrentPlace() == shownPlace and IsInGroup() == isShownInGroup then return end
    elseif event == "PLAYER_LOGIN" then
        hud.LoadReminderSettings()
        if InCombatLockdown() then bar:RegisterEvent("PLAYER_REGEN_ENABLED") else listenOutOfCombat() end
    elseif event == "PLAYER_REGEN_DISABLED" then
        bar:UnregisterAllEvents()
        bar:RegisterEvent("PLAYER_REGEN_ENABLED")
        -- A change in the last half second: the fight's row is built from it now, before the lockdown.
        if isRefreshPending then refreshNow() end
        isRefreshPending = false
        hud.WatchMembers(false)
        hud.NotePetAtPull()
        if countdownTicker then countdownTicker:Cancel() end
        if nextCheckTimer then nextCheckTimer:Cancel() end
        countdownTicker, nextCheckTimer = nil, nil
        -- Before the lockdown: a list left open would show again, stale, when combat ends.
        hideFlyout()
        -- The state driver hides the bar too, a moment later: hidden here, the two are never on screen together.
        if hud.ShowFightBar() then bar:Hide() end
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        hud.HideFightBar()
        listenOutOfCombat()
        -- At once, not half a second later: a buff clicked in the fight must not stand there to be clicked again.
        if refreshNow() then return end
    end
    hud.RequestReminderRefresh()
end)
