-- Consumable bar: secure buttons for the best food and drink, drink, food, healing potion, mana potion, bandage and Healthstone in the
-- bags, shown in and out of combat. The picks change only out of combat: a secure button cannot change its item in a
-- fight. In combat only the counts and cooldowns update (the player's exception, like the pet status): two bag events,
-- one 0.2 s timer per burst, a count and a cooldown read per button. Position and size: FikaHUDDB.consumableBar*.

local _, hud = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = Fika.Style.color.gold
local DIM = { 0.65, 0.65, 0.65 }
local edgeSize, iconGap = 2, 6
hud.consumableBarMinSize, hud.consumableBarMaxSize, hud.consumableBarDefaultSize = 24, 64, 40

-- Bar order; a slot shows only when the bags hold one. needsMana: not for classes without mana.
-- unit: bandages always go on yourself, whatever is targeted. Food that gives both health and mana has its own slot,
-- so it does not fill Drink and Food too.
hud.consumableSlots = {
    { key = "foodAndDrink", label = "Food and drink", needsMana = true },
    { key = "drink", label = "Drink", needsMana = true },
    { key = "food", label = "Food" },
    { key = "healingPotion", label = "Healing potion" },
    { key = "manaPotion", label = "Mana potion", needsMana = true },
    { key = "bandage", label = "Bandage", unit = "player" },
    { key = "healthstone", label = "Healthstone" },
}
local noManaClasses = { WARRIOR = true, ROGUE = true }

-- Every Healthstone the buff reminder knows, with its rank.
local healthstoneRanks = {}
for _, slot in ipairs(hud.reminderData.slots) do
    if slot.itemKind == "healthstone" then
        for rank, entry in ipairs(slot.ranks) do
            for _, itemID in ipairs(entry.itemIDs) do healthstoneRanks[itemID] = rank end
        end
    end
end

-- Mana gems by rank, from the buff reminder. Their cooldown is shared between the gems, but not with potions.
local manaGemRanks = {}
for _, slot in ipairs(hud.reminderData.slots) do
    if slot.itemKind == "manaGem" then
        for rank, entry in ipairs(slot.ranks) do manaGemRanks[entry.itemID] = rank end
    end
end

local function isRed(color)
    return color ~= nil and (color.r or 0) > 0.9 and (color.g or 1) < 0.2 and (color.b or 1) < 0.2
end

-- What a consumable gives, from its tooltip (English client): values per slot key. nil when it fits no slot.
-- Potions say "Restores 455 to 585 health", food "Restores 874 health over 24 sec", drinks "Restores 1344 mana over
-- 30 sec", bandages "Heals 1104 damage over 8 sec", Healthstones "Instantly restores 1200 life". A red "Requires"
-- line (level or First Aid too low) blocks the item.
function hud.ReadConsumableTooltip(lines, itemID)
    local parts, info = {}, { values = {} }
    for _, line in ipairs(lines or {}) do
        local text = line.leftText
        if type(text) == "string" then
            parts[#parts + 1] = text
            if text:find("^Requires") then
                info.hasRequirement = true
                if isRed(line.leftColor) then info.isBlocked = true end
            end
        end
    end
    local text = table.concat(parts, "\n"):lower():gsub("(%d),(%d%d%d)", "%1%2")
    info.isWellFed = text:find("well fed", 1, true) ~= nil
    info.isConjured = text:find("conjured", 1, true) ~= nil
    local values = info.values
    if healthstoneRanks[itemID] then
        values.healthstone = tonumber(text:match("(%d+) life") or text:match("(%d+) health")) or healthstoneRanks[itemID]
        return info
    end
    if manaGemRanks[itemID] then
        values.manaGem = manaGemRanks[itemID]
        return info
    end
    local low, high = text:match("restores (%d+) to (%d+) health")
    if low then values.healingPotion = (tonumber(low) + tonumber(high)) / 2 end
    low, high = text:match("restores (%d+) to (%d+) mana")
    if low then values.manaPotion = (tonumber(low) + tonumber(high)) / 2 end
    local health, mana = text:match("restores (%d+) health and (%d+) mana")
    health = health or text:match("restores (%d+) health")
    mana = mana or text:match("restores (%d+) mana")
    if health and mana then
        -- foodAndDrinkHealth: a class without mana eats it as food.
        values.foodAndDrink = tonumber(health) + tonumber(mana)
        info.foodAndDrinkHealth = tonumber(health)
    elseif health then
        values.food = tonumber(health)
    elseif mana then
        values.drink = tonumber(mana)
    end
    local heal = text:match("heals (%d+) damage")
    if heal then values.bandage = tonumber(heal) end
    if next(values) == nil then return nil end
    return info
end

local isFoodSlot = { food = true, drink = true, foodAndDrink = true }

-- What an item gives for a slot. A class without mana has no Food and drink slot: such food counts as food.
local function slotValue(slotKey, info, hasNoMana)
    if slotKey == "food" and hasNoMana then return info.values.food or info.foodAndDrinkHealth end
    return info.values[slotKey]
end

-- Food and drink without Well Fed first (the buff food is saved for when it counts), then the most health or mana
-- (both added up for food and drink), then conjured (free), then the smallest stack (frees a bag slot first).
local function isBetter(slotKey, candidate, best, hasNoMana)
    if isFoodSlot[slotKey] and candidate.info.isWellFed ~= best.info.isWellFed then
        return not candidate.info.isWellFed
    end
    local value, bestValue = slotValue(slotKey, candidate.info, hasNoMana), slotValue(slotKey, best.info, hasNoMana)
    if value ~= bestValue then return value > bestValue end
    if candidate.info.isConjured ~= best.info.isConjured then return candidate.info.isConjured end
    if candidate.count ~= best.count then return candidate.count < best.count end
    return candidate.itemID < best.itemID
end

-- The mana gems in the bags, highest rank first.
local function manaGemsIn(candidates)
    local gems = {}
    for _, candidate in ipairs(candidates) do
        if candidate.info.values.manaGem then gems[#gems + 1] = candidate.itemID end
    end
    table.sort(gems, function(a, b) return manaGemRanks[a] > manaGemRanks[b] end)
    return gems
end

local macroMaxLength = 255
-- Below this many seconds left on the gem cooldown, the macro waits for the gem instead of starting with the potion.
hud.manaGemWaitSeconds = 30

-- The macro for "gem when ready, else potion". A macro cannot read a cooldown, so each gem has its own sequence "gem,
-- potion": only a gem that was really used moves its sequence on to the potion. The gems share a cooldown, so one press
-- never uses two. reset=118: when the gem cooldown ends unused, the sequence goes back and the next gem is first.
-- The last gem's sequence stays on the potion. serial makes its text new, because the game keeps a sequence's place.
-- isGemOnCooldown: potion first, then gem and potion in turns.
function hud.ManaMacro(gems, potionID, isGemOnCooldown, serial)
    local lines = {}
    if not potionID then
        for _, gemID in ipairs(gems) do lines[#lines + 1] = "/use item:" .. gemID end
        return table.concat(lines, "\n")
    end
    local potion = "item:" .. potionID
    local freshSequence = "/castsequence reset=" .. (100000 + serial) .. " "
    if isGemOnCooldown then
        local order = { potion }
        for _, gemID in ipairs(gems) do
            order[#order + 1] = "item:" .. gemID
            order[#order + 1] = potion
        end
        return freshSequence .. table.concat(order, ",")
    end
    for index = 1, #gems - 1 do
        lines[index] = "/castsequence reset=118 item:" .. gems[index] .. "," .. potion
    end
    lines[#gems] = freshSequence .. "item:" .. gems[#gems] .. "," .. potion
    local text = table.concat(lines, "\n")
    for _ = 1, 7 do
        if #text + 1 + #potion <= macroMaxLength then text = text .. "," .. potion end
    end
    return text
end

-- One pick per slot the bags can fill, in bar order: { slot, itemID, count, info }. With mana gems in the bags the mana
-- potion's pick is { slot, itemID, gems, potionID }.
function hud.PickConsumables(candidates, classFile)
    local picks, hasNoMana = {}, noManaClasses[classFile]
    for _, slot in ipairs(hud.consumableSlots) do
        if not (slot.needsMana and hasNoMana) then
            local best
            for _, candidate in ipairs(candidates) do
                if slotValue(slot.key, candidate.info, hasNoMana) and (not best or isBetter(slot.key, candidate, best, hasNoMana)) then
                    best = candidate
                end
            end
            local gems = slot.key == "manaPotion" and manaGemsIn(candidates) or nil
            if gems and #gems > 0 then
                picks[#picks + 1] = { slot = slot, itemID = gems[1], gems = gems, potionID = best and best.itemID }
            elseif best then
                picks[#picks + 1] = { slot = slot, itemID = best.itemID, count = best.count, info = best.info }
            end
        end
    end
    return picks
end

-- Whether the game has loaded the text of an item's use spell. Until then its tooltip has no "Use:" line, so a freshly
-- looted bread reads as no consumable at all. Each item and spell is asked for once.
local requestedItemIDs, requestedSpellIDs = {}, {}
local function isUseTextLoaded(itemID)
    local _, spellID = C_Item.GetItemSpell(itemID)
    if not spellID then
        if not requestedItemIDs[itemID] then
            requestedItemIDs[itemID] = true
            C_Item.RequestLoadItemDataByID(itemID)
        end
        return false
    end
    local description = C_Spell.GetSpellDescription(spellID)
    if description and description ~= "" then return true end
    if not requestedSpellIDs[spellID] then
        requestedSpellIDs[spellID] = true
        C_Spell.RequestLoadSpellData(spellID)
    end
    return false
end

-- The usable consumables in the backpack, equipped bags and reagent bag (not the bank). Out of combat only. An item's
-- tooltip is read once per session, except one with a "Requires" line: a level up or First Aid rank can unblock it.
-- An item whose use text has not loaded is skipped and not kept: hud.isConsumableScanIncomplete asks for a new scan.
local consumableInfo = {}
function hud.ScanConsumables()
    local candidates, seen = {}, {}
    hud.isConsumableScanIncomplete = false
    for bag = 0, NUM_BAG_SLOTS + 1 do
        for slotIndex = 1, C_Container.GetContainerNumSlots(bag) do
            local item = C_Container.GetContainerItemInfo(bag, slotIndex)
            local itemID = item and item.itemID
            if itemID and not seen[itemID] then
                seen[itemID] = true
                local info = consumableInfo[itemID]
                if info == nil then
                    local classID = select(6, C_Item.GetItemInfoInstant(itemID))
                    if classID ~= Enum.ItemClass.Consumable and not healthstoneRanks[itemID] and not manaGemRanks[itemID] then
                        info = false
                    elseif not isUseTextLoaded(itemID) then
                        hud.isConsumableScanIncomplete = true
                    else
                        -- A tooltip with only the name line has not loaded yet: asked again on the next scan.
                        local tooltip = C_TooltipInfo.GetBagItem(bag, slotIndex)
                        if tooltip and tooltip.lines and #tooltip.lines > 1 then
                            info = hud.ReadConsumableTooltip(tooltip.lines, itemID) or false
                        else
                            hud.isConsumableScanIncomplete = true
                        end
                    end
                    if info == false or (info and not info.hasRequirement) then consumableInfo[itemID] = info end
                end
                if info and not info.isBlocked then
                    candidates[#candidates + 1] = { itemID = itemID, count = C_Item.GetItemCount(itemID), info = info }
                end
            end
        end
    end
    return candidates
end

function hud.ConsumablePickText(pick)
    local slot = pick.slot
    if pick.gems then return pick.potionID and "Mana gem first, potion while the gem is on cooldown" or "Best mana gem in your bags" end
    if isFoodSlot[slot.key] then
        if pick.info.isWellFed then return "Only Well Fed " .. slot.label:lower() .. " left" end
        return "Best " .. slot.label:lower() .. " without Well Fed"
    end
    if slot.unit then return "Best " .. slot.label:lower() .. ", used on yourself" end
    return "Best " .. slot.label:lower() .. " in your bags"
end

----------------------------------------------------------------------------------------------------
-- Frames
----------------------------------------------------------------------------------------------------
local bar = CreateFrame("Frame", "ForeverHUDConsumableBar", UIParent)
bar:SetSize(1, 1)
bar:SetFrameStrata("MEDIUM")
bar:Hide()

local buttons = {}
local isRefreshPending, isCountsPending, isListening = false, false, false
local mover

-- The key binding uses this button. It does the same as the bar's mana button. It is shown but invisible and off
-- screen: the key did nothing while it was hidden.
local manaButton = CreateFrame("Button", "ForeverHUDManaButton", UIParent, "SecureActionButtonTemplate")
manaButton:RegisterForClicks("AnyUp", "AnyDown")
manaButton:SetAttribute("useOnKeyDown", true)
manaButton:SetSize(1, 1)
manaButton:SetAlpha(0)
manaButton:SetPoint("TOPRIGHT", UIParent, "TOPLEFT", -10, 0)

-- After a press the key waits about 1 s, so a double tap does not use the gem and the potion at once. Secure code has
-- no clock, so the wait counts the state driver's 0.2 s ticks: each tick sets "state-wait" back to 0, and while ticks
-- are left the gate sets it to 1 again. The driver writes the number 0 (tonumber), never the text "0".
local manaKeyWaitTicks = 5
local manaKeyGate = CreateFrame("Frame", nil, UIParent, "SecureHandlerAttributeTemplate")
manaKeyGate:SetAttribute("ticks", 0)
manaKeyGate:SetAttribute("_onattributechanged", [[
    if name == "state-wait" and value == 0 then
        local ticks = self:GetAttribute("ticks")
        if ticks > 0 then
            self:SetAttribute("ticks", ticks - 1)
            self:SetAttribute("state-wait", 1)
        end
    end
]])
RegisterStateDriver(manaKeyGate, "wait", "0")
SecureHandlerWrapScript(manaButton, "OnClick", manaKeyGate, ([[
    if not down then return end
    if owner:GetAttribute("ticks") > 0 then return false end
    owner:SetAttribute("ticks", %d)
    owner:SetAttribute("state-wait", 1)
]]):format(manaKeyWaitTicks))
BINDING_HEADER_FOREVERHUD = "Fika HUD"
_G["BINDING_NAME_CLICK ForeverHUDManaButton:LeftButton"] = "Mana gem or mana potion"

local function cooldownLeft(itemID)
    local start, duration, isEnabled = C_Container.GetItemCooldown(itemID)
    -- Up to 1.5 s is the global cooldown.
    if isEnabled and duration and duration > 1.5 then return math.max(0, start + duration - GetTime()) end
    return 0
end

local function iconSize()
    return (FikaHUDDB and FikaHUDDB.consumableBarSize) or hud.consumableBarDefaultSize
end

local function showTooltip(button)
    local pick = button.pick
    GameTooltip:SetOwner(button, "ANCHOR_TOPRIGHT")
    GameTooltip:SetItemByID(button.shownItemID)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(hud.ConsumablePickText(pick), ACCENT[1], ACCENT[2], ACCENT[3])
    if InCombatLockdown() then
        GameTooltip:AddLine("A better one shows after combat", DIM[1], DIM[2], DIM[3])
    end
    GameTooltip:Show()
end

local function createButton(index)
    local button = CreateFrame("Button", "ForeverHUDConsumableButton" .. index, bar, "SecureActionButtonTemplate, BackdropTemplate")
    -- The template acts on the key-down or key-up click, by the ActionButtonUseKeyDown setting.
    button:RegisterForClicks("AnyUp", "AnyDown")
    button:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = edgeSize })
    button:SetBackdropColor(0.05, 0.05, 0.05, 1)
    button.texture = button:CreateTexture(nil, "ARTWORK")
    button.texture:SetPoint("TOPLEFT", edgeSize, -edgeSize)
    button.texture:SetPoint("BOTTOMRIGHT", -edgeSize, edgeSize)
    button.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    button.cooldown:SetAllPoints(button.texture)
    button:SetHighlightTexture(WHITE)
    button:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.10)
    -- Above the cooldown swipe, so the count stays readable.
    local countLayer = CreateFrame("Frame", nil, button)
    countLayer:SetAllPoints()
    countLayer:SetFrameLevel(button.cooldown:GetFrameLevel() + 1)
    button.count = countLayer:CreateFontString(nil, "OVERLAY")
    button.count:SetFont(hud.fontFile, 14, "OUTLINE")
    button.count:SetTextColor(1, 1, 1)
    button.count:SetJustifyH("RIGHT")
    button.count:SetPoint("BOTTOMRIGHT", -3, 3)
    button:SetScript("OnEnter", showTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

-- What the mana button shows: the best gem left when it is ready, else the potion. The count of gems is all ranks.
local isGemReadyPending = false
local requestCounts
local function shownManaItem(pick)
    local gemID, gemCount = nil, 0
    for _, itemID in ipairs(pick.gems) do
        local count = C_Item.GetItemCount(itemID)
        if count > 0 then gemID = gemID or itemID end
        gemCount = gemCount + count
    end
    local secondsLeft = gemID and cooldownLeft(gemID) or 0
    if secondsLeft > 0 and not isGemReadyPending then
        -- No event says that an item cooldown ended.
        isGemReadyPending = true
        C_Timer.After(secondsLeft + 0.1, function()
            isGemReadyPending = false
            requestCounts()
        end)
    end
    local potionCount = pick.potionID and C_Item.GetItemCount(pick.potionID) or 0
    if pick.potionID and (not gemID or (secondsLeft > 0 and potionCount > 0)) then return pick.potionID, potionCount end
    return gemID or pick.itemID, gemCount
end

-- Counts and cooldowns: plain text and a swipe, allowed in combat. No secure change.
local function updateCounts()
    for _, button in ipairs(buttons) do
        local itemID = button:IsShown() and button.pick and button.pick.itemID
        if itemID then
            local count
            if button.pick.gems then
                itemID, count = shownManaItem(button.pick)
                button.texture:SetTexture(C_Item.GetItemIconByID(itemID))
            else
                count = C_Item.GetItemCount(itemID)
            end
            button.shownItemID = itemID
            button.count:SetText(count)
            button.texture:SetDesaturated(count == 0)
            local start, duration, isEnabled = C_Container.GetItemCooldown(itemID)
            if isEnabled and duration and duration > 0 then
                button.cooldown:SetCooldown(start, duration)
            else
                button.cooldown:Clear()
            end
        end
    end
end

-- Where the player put it, else centered above the buff reminder's place over the action bars.
local function placeBar(width, height)
    local position = FikaHUDDB.consumableBarPosition
    bar:ClearAllPoints()
    bar:SetSize(width, height)
    if position then
        bar:SetPoint("CENTER", UIParent, "BOTTOMLEFT", position.x, position.y)
    else
        bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, hud.ActionBarsTop() + 140)
    end
end

-- The macro text stays the same until the gems, the potion or the gem cooldown change: new text starts over.
local manaMacroKey, manaMacroText
local manaMacroSerial = 0
local isManaMacroPending = false
local function manaMacroFor(pick)
    local secondsLeft = cooldownLeft(pick.gems[1])
    local isGemOnCooldown = secondsLeft > hud.manaGemWaitSeconds
    if isGemOnCooldown and not isManaMacroPending then
        isManaMacroPending = true
        C_Timer.After(secondsLeft - hud.manaGemWaitSeconds + 0.1, function()
            isManaMacroPending = false
            hud.RequestConsumableBarRefresh()
        end)
    end
    local key = table.concat(pick.gems, ",") .. ":" .. (pick.potionID or "") .. ":" .. tostring(isGemOnCooldown)
    if key ~= manaMacroKey then
        manaMacroKey, manaMacroSerial = key, manaMacroSerial + 1
        manaMacroText = hud.ManaMacro(pick.gems, pick.potionID, isGemOnCooldown, manaMacroSerial)
    end
    return manaMacroText
end

local function setAction(button, pick)
    local macroText = pick and pick.gems and manaMacroFor(pick) or nil
    button:SetAttribute("type1", pick and (macroText and "macro" or "item") or nil)
    button:SetAttribute("macrotext", macroText)
    button:SetAttribute("item", pick and not macroText and "item:" .. pick.itemID or nil)
    button:SetAttribute("unit", pick and pick.slot.unit)
end

-- Out of combat only: sets the secure buttons for these picks and hides the rest.
local function applyPicks(picks)
    local size = iconSize()
    local manaPick
    for index, pick in ipairs(picks) do
        local button = buttons[index] or createButton(index)
        buttons[index] = button
        button.pick = pick
        button:SetSize(size, size)
        button.count:SetFont(hud.fontFile, math.max(14, math.floor(size * 0.35 + 0.5)), "OUTLINE")
        setAction(button, pick)
        if pick.slot.key == "manaPotion" then manaPick = pick end
        button.texture:SetTexture(C_Item.GetItemIconByID(pick.itemID))
        local quality = C_Item.GetItemQualityByID(pick.itemID)
        local qualityColor = quality and quality >= 2 and ITEM_QUALITY_COLORS[quality]
        if qualityColor then
            button:SetBackdropBorderColor(qualityColor.r, qualityColor.g, qualityColor.b, 1)
        else
            button:SetBackdropBorderColor(1, 1, 1, 0.2)
        end
        button:ClearAllPoints()
        button:SetPoint("LEFT", bar, "LEFT", (index - 1) * (size + iconGap), 0)
        button:Show()
    end
    setAction(manaButton, manaPick)
    for index = #picks + 1, #buttons do buttons[index]:Hide() end
    placeBar(math.max(1, #picks) * (size + iconGap) - iconGap, size)
    updateCounts()
end

-- An item whose data is still loading gets a new scan every second, at most loadRetryLimit times after a bag change.
local loadRetrySeconds, loadRetryLimit = 1, 10
local loadRetries, isLoadRetryPending = 0, false

local function refreshNow()
    -- Combat lockdown: no Show, Hide, SetPoint or SetAttribute. PLAYER_REGEN_ENABLED refreshes.
    if InCombatLockdown() then return end
    if not FikaHUDDB.isConsumableBarShown then
        applyPicks({})
        bar:Hide()
        return
    end
    applyPicks(hud.PickConsumables(hud.ScanConsumables(), select(2, UnitClass("player"))))
    bar:Show()
    if hud.isConsumableScanIncomplete and loadRetries < loadRetryLimit and not isLoadRetryPending then
        loadRetries, isLoadRetryPending = loadRetries + 1, true
        C_Timer.After(loadRetrySeconds, function()
            isLoadRetryPending = false
            refreshNow()
        end)
    end
end

-- A bag sort is a burst of events: one refresh half a second later covers it. In combat it waits for the end.
function hud.RequestConsumableBarRefresh()
    if isRefreshPending or InCombatLockdown() then return end
    isRefreshPending, loadRetries = true, 0
    C_Timer.After(0.5, function()
        isRefreshPending = false
        refreshNow()
    end)
end

function requestCounts()
    if isCountsPending then return end
    isCountsPending = true
    C_Timer.After(0.2, function()
        isCountsPending = false
        updateCounts()
    end)
end

local listenedEvents = { "BAG_UPDATE_DELAYED", "BAG_UPDATE_COOLDOWN", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "PLAYER_LEVEL_UP", "LEARNED_SPELL_IN_SKILL_LINE", "PLAYER_ENTERING_WORLD" }

-- Switched off, the bar listens to nothing.
local function updateListening()
    local isOn = FikaHUDDB.isConsumableBarShown == true
    -- Switched off in combat: PLAYER_REGEN_ENABLED still has to hide the bar.
    if isOn == isListening or (not isOn and InCombatLockdown()) then return end
    isListening = isOn
    for _, eventName in ipairs(listenedEvents) do
        if isOn then bar:RegisterEvent(eventName) else bar:UnregisterEvent(eventName) end
    end
end

function hud.SetConsumableBarShown(isShown)
    FikaHUDDB.isConsumableBarShown = isShown
    -- A click shows or hides at once; in combat the bar listens until PLAYER_REGEN_ENABLED.
    if not InCombatLockdown() then refreshNow() end
    updateListening()
end

function hud.SetConsumableBarSize(size)
    FikaHUDDB.consumableBarSize = math.max(hud.consumableBarMinSize, math.min(hud.consumableBarMaxSize, math.floor(size + 0.5)))
    hud.RequestConsumableBarRefresh()
end

-- Move the bar: an outline to drag, and Done. Out of combat only, because the bar is a secure frame.
local function placeMover()
    mover:ClearAllPoints()
    mover:SetPoint("CENTER", bar, "CENTER")
    mover:SetSize(math.max(bar:GetWidth(), 5 * (iconSize() + iconGap) - iconGap) + 16, iconSize() + 16)
end

local function createMover()
    mover = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    mover:SetFrameStrata("DIALOG")
    mover:SetMovable(true)
    mover:EnableMouse(true)
    mover:RegisterForDrag("LeftButton")
    mover:SetClampedToScreen(true)
    mover:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    mover:SetBackdropColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.10)
    mover:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    local label = mover:CreateFontString(nil, "OVERLAY")
    label:SetFont(hud.fontFile, 16, "")
    label:SetPoint("CENTER")
    label:SetText("Consumable bar: drag to move")
    local doneButton = CreateFrame("Button", nil, mover, "BackdropTemplate")
    doneButton:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    doneButton:SetBackdropColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    doneButton:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    doneButton:SetHighlightTexture(WHITE)
    doneButton:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
    doneButton.text = doneButton:CreateFontString(nil, "OVERLAY")
    doneButton.text:SetFont(hud.fontFile, 14, "")
    doneButton.text:SetTextColor(0.05, 0.05, 0.05)
    doneButton.text:SetPoint("CENTER")
    doneButton.text:SetText("Done")
    doneButton:SetSize(doneButton.text:GetStringWidth() + 24, 28)
    doneButton:SetScript("OnClick", function()
        mover:Hide()
        if mover.onDone then mover.onDone() end
    end)
    doneButton:SetPoint("TOP", mover, "BOTTOM", 0, -8)
    mover:SetScript("OnDragStart", mover.StartMoving)
    mover:SetScript("OnDragStop", function()
        mover:StopMovingOrSizing()
        local x, y = mover:GetCenter()
        FikaHUDDB.consumableBarPosition = { x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
        refreshNow()
    end)
end

-- onDone: runs on Done, the settings page opening again.
function hud.MoveConsumableBar(onDone)
    if InCombatLockdown() then
        print(Fika.Style.Colorize("gold", "Fika HUD:") .. " Move the consumable bar after combat.")
        return
    end
    if not mover then createMover() end
    refreshNow()
    placeMover()
    mover.onDone = onDone
    mover:Show()
end

function hud.ResetConsumableBarPosition()
    FikaHUDDB.consumableBarPosition = nil
    if InCombatLockdown() then return end
    refreshNow()
    if mover and mover:IsShown() then placeMover() end
end

bar:RegisterEvent("PLAYER_LOGIN")
bar:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        hud.LoadReminderSettings()
        updateListening()
    elseif event == "PLAYER_REGEN_DISABLED" then
        if mover then mover:Hide() end
        return
    elseif event == "PLAYER_REGEN_ENABLED" and not FikaHUDDB.isConsumableBarShown then
        -- Switched off in combat: hide now, a timer could land in the next fight.
        refreshNow()
        updateListening()
        return
    elseif event == "BAG_UPDATE_COOLDOWN" or (event == "BAG_UPDATE_DELAYED" and InCombatLockdown()) then
        requestCounts()
        return
    end
    hud.RequestConsumableBarRefresh()
end)
