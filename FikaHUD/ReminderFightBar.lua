-- The buff reminder in a fight ("Show in combat"). ReminderBar.lua's own bar hides in combat; this row takes its place
-- with the same spots, so nothing moves under the mouse at the pull. A secure button cannot be shown, hidden or changed
-- in a fight, so the whole row is built out of combat at every refresh, and the start of a fight only shows it.
-- A buff on you: the button's size follows the game's aura container (MissingAura.lua), so its icon and its click are
-- gone while the buff is up, and back when it falls off.
-- A stone, poison or imbue: the container cannot tell two of them on one weapon apart. Our code reads the weapon when
-- the game says its enchants changed, and hides the icon; the spot itself still takes a click until the fight ends.
-- A right click: only the game's secure code may hide a button in a fight. It cannot touch the button itself (what hangs on
-- the container is off limits to it: SecureHandlers.lua, CheckForbidden), so the button's right click sets an attribute on
-- its spot, and the spot hides itself for the rest of the fight.

local _, hud = ...

local iconSize, iconGap, edgeSize = hud.reminderIconSize, hud.reminderIconGap, 2
hud.reminderFightWeaponSeconds = 0.2
local AMBER, GOLD = Fika.Style.color.amber, Fika.Style.color.gold
local cells, shownCells, buttonCount, weaponTimer = {}, {}, 0, nil

local row = CreateFrame("Frame", "ForeverHUDReminderFightBar", UIParent)
row:SetSize(iconSize, iconSize)
row:SetFrameStrata("MEDIUM")
row:SetPoint("LEFT", ForeverHUDReminderBar, "LEFT")
row:Hide()

-- On the cell, not the button: the button hangs on the container, where the tooltip may not anchor.
local function showTooltip(button)
    -- An empty weapon spot.
    if button.cell.isUp then return end
    GameTooltip:SetOwner(button.cell, "ANCHOR_TOPRIGHT")
    if button.cell.icon.itemID then GameTooltip:SetItemByID(button.cell.icon.itemID) else GameTooltip:SetSpellByID(hud.CastSpellID(button.cell.icon)) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Right-click: hide " .. hud.SnoozeTimeText(), GOLD[1], GOLD[2], GOLD[3])
    GameTooltip:Show()
end

local function hideTooltip() GameTooltip:Hide() end

local function buildCell(icon)
    local cell = CreateFrame("Frame", nil, row, "SecureHandlerAttributeTemplate")
    cell:SetAttribute("_onattributechanged", [[ if name == "is-put-away" and value then self:Hide() end ]])
    cell:SetSize(iconSize, iconSize)
    buttonCount = buttonCount + 1
    local button = CreateFrame("Button", "ForeverHUDReminderFightButton" .. buttonCount, cell,
        "SecureActionButtonTemplate, DisableUntrustedLayoutScriptsTemplate")
    button.cell, cell.button = cell, button
    -- The template acts on the key-down or key-up click, by the ActionButtonUseKeyDown setting.
    button:RegisterForClicks("AnyUp", "AnyDown")
    if icon.spellIDs then
        hud.ShowWhileAuraMissing(button, cell, hud.FightKey(icon), icon.slot.label, "player", icon.spellIDs, iconSize, iconSize,
            icon.slot.isCastByYou)
    else
        button:SetAllPoints(cell)
    end
    -- The look sits on the cell's place, so the button's edge uncovers it instead of squeezing it.
    local look = CreateFrame("Frame", nil, button, "DisableUntrustedLayoutScriptsTemplate")
    look:SetAllPoints(cell)
    cell.look = look
    local edge = look:CreateTexture(nil, "BORDER")
    edge:SetAllPoints(look)
    edge:SetColorTexture(AMBER[1], AMBER[2], AMBER[3], 1)
    cell.texture = look:CreateTexture(nil, "ARTWORK")
    cell.texture:SetPoint("TOPLEFT", look, "TOPLEFT", edgeSize, -edgeSize)
    cell.texture:SetPoint("BOTTOMRIGHT", look, "BOTTOMRIGHT", -edgeSize, edgeSize)
    cell.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    cell.count = look:CreateFontString(nil, "OVERLAY")
    cell.count:SetFont(hud.fontFile, 16, "OUTLINE")
    cell.count:SetTextColor(1, 1, 1)
    cell.count:SetPoint("BOTTOMRIGHT", look, "BOTTOMRIGHT", -3, 3)
    button:SetScript("OnEnter", showTooltip)
    button:SetScript("OnLeave", hideTooltip)
    button:SetAttribute("*type2", "attribute")
    button:SetAttribute("attribute-frame", cell)
    button:SetAttribute("attribute-name", "is-put-away")
    button:SetAttribute("attribute-value", true)
    -- The game acts on the down or the up half; the spot is gone after the one that counts.
    button:HookScript("OnClick", function(_, mouseButton)
        GameTooltip:Hide()
        -- An empty weapon spot goes, but nothing is snoozed: there was no icon to hide.
        if mouseButton == "RightButton" and not cell:IsShown() and not cell.isUp then hud.SnoozeReminderSlot(cell.icon.slot.key, time()) end
    end)
    return cell
end

local function updateCount(cell)
    if not cell.icon.itemID then return end
    local count = C_Item.GetItemCount(cell.icon.itemID)
    cell.count:SetText(count)
    -- The last one is used: nothing left to click.
    cell.texture:SetDesaturated(count == 0)
end

-- Only a weapon spot hides its look by hand; a buff's follows the game's container.
local function setWeaponUp(cell, isUp)
    cell.isUp = isUp
    cell.look:SetAlpha(isUp and 0 or 1)
end

-- icons: hud.FightIcons, each with its place in the row. Out of combat only.
function hud.PrepareFightBar(icons)
    local isUsed, besideCount = {}, 0
    -- What the bar does not show now comes at its right, or at its left when its right edge is the fixed one (a neighbor
    -- stands there) or there is little room to the right edge of the screen.
    local barCenter = ForeverHUDReminderBar:GetCenter()
    local fixedSide = (hud.ReminderSettings().reminderPosition or {}).side
    local screenWidth = UIParent:GetWidth()
    local isGrowingLeft = fixedSide == "RIGHT" or not fixedSide and barCenter ~= nil and barCenter > screenWidth * 0.6
        or fixedSide == "LEFT" and hud.ReminderSettings().reminderPosition.x + #icons * (iconSize + iconGap) > screenWidth
    shownCells = {}
    for _, icon in ipairs(icons) do
        local key = hud.FightKey(icon)
        local cell = cells[key] or buildCell(icon)
        cells[key], cell.icon = cell, icon
        if not cell.isBroken then
            isUsed[key] = true
            shownCells[#shownCells + 1] = cell
            local spells = icon.spellIDs and table.concat(icon.spellIDs, ",")
            if cell.spells and cell.spells ~= spells then hud.SetAuraContainerSpells(cell, icon.spellIDs) end
            cell.spells = spells
            hud.SetReminderAction(cell.button, icon)
            cell:SetAttribute("is-put-away", nil)
            cell.texture:SetTexture(hud.ReminderIconTexture(icon))
            cell.texture:SetDesaturated(false)
            cell.count:SetText(icon.count or "")
            setWeaponUp(cell, icon.slot.hand ~= nil and icon.isUp == true)
            cell:ClearAllPoints()
            local place = icon.place - 1
            if icon.isBesideBar and isGrowingLeft then
                besideCount = besideCount + 1
                place = -besideCount
            end
            cell:SetPoint("LEFT", row, "LEFT", place * (iconSize + iconGap), 0)
            hud.SetAuraContainerOn(cell, true)
            cell:Show()
        end
    end
    for key, cell in pairs(cells) do
        if not isUsed[key] then
            hud.SetAuraContainerOn(cell, false)
            cell:Hide()
        end
    end
end

-- A secret answer leaves the icons as they are.
local function updateWeaponCells()
    local weapons = hud.ReadWeaponBuffs()
    if not weapons then return end
    for _, cell in ipairs(shownCells) do
        if cell.icon.slot.hand then setWeaponUp(cell, weapons.secondsLeft[cell.icon.slot.key] ~= nil) end
    end
end

-- At the start of a fight, before the lockdown. Returns whether the row shows.
function hud.ShowFightBar()
    if #shownCells == 0 then return false end
    local hasWeapon, hasItem = false, false
    for _, cell in ipairs(shownCells) do
        hasWeapon = hasWeapon or cell.icon.slot.hand ~= nil
        hasItem = hasItem or cell.icon.itemID ~= nil
    end
    if hasWeapon then
        row:RegisterEvent("WEAPON_ENCHANT_CHANGED")
        row:RegisterEvent("WEAPON_SLOT_CHANGED")
        updateWeaponCells()
    end
    if hasItem then row:RegisterEvent("BAG_UPDATE_DELAYED") end
    row:Show()
    return true
end

function hud.HideFightBar()
    row:UnregisterAllEvents()
    if weaponTimer then weaponTimer:Cancel() end
    weaponTimer = nil
    row:Hide()
end

row:SetScript("OnEvent", function(_, event)
    if event == "BAG_UPDATE_DELAYED" then
        for _, cell in ipairs(shownCells) do updateCount(cell) end
    elseif not weaponTimer then
        -- A poison loses a charge at every proc: one read for a burst.
        weaponTimer = C_Timer.NewTimer(hud.reminderFightWeaponSeconds, function()
            weaponTimer = nil
            updateWeaponCells()
        end)
    end
end)
