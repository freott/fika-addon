-- RestedXP: a label on each quest row of the current guide steps that leads to no other quest, "Side quest" or
-- "Chain end", and a tooltip on the label with the quest's XP and items and a button to abandon it.
-- RestedXP does not know the chains; they come from the Storylines addon. Without both addons this file does nothing.
local _, tweaks = ...
local Style = tweaks.Style

local guideFrame = RXPFrame and RXPFrame.CurrentStepFrame
local stories = Storylines
if not (guideFrame and guideFrame.UpdateText and guideFrame.framePool and stories and stories.Quests and stories.QuestDetails
    and stories.Zones and stories.IsQuestForPlayer) then return end

-- Positions in a Storylines.QuestDetails row.
local XP, ITEMS, NEEDS_ALL, NEEDS_ONE = 8, 10, 11, 12
-- The guide's own right margin of a row's text, and the room between the text and its label.
local ROW_MARGIN, LABEL_GAP = 5, 6
local LABEL_TEXT = { side = "Side quest", chainEnd = "Chain end" }
local LABEL_COLOR = { side = "text", chainEnd = "gold" }
local ROW_TAGS = { accept = true, turnin = true, complete = true }

----------------------------------------------------------------------------------------------------
-- Which quests lead to another one
----------------------------------------------------------------------------------------------------

-- [questID] = the quests it leads to, and the quests before it. Built once, at the first labels.
local questsAfter, questsBefore

local function Link(earlierID, laterID)
    questsAfter[earlierID] = questsAfter[earlierID] or {}
    table.insert(questsAfter[earlierID], laterID)
    questsBefore[laterID] = questsBefore[laterID] or {}
    table.insert(questsBefore[laterID], earlierID)
end

-- A storyline step is a quest id, or a table of quests of which one counts.
local function LinkSteps(earlier, later)
    for _, earlierID in ipairs(type(earlier) == "table" and earlier or { earlier }) do
        for _, laterID in ipairs(type(later) == "table" and later or { later }) do Link(earlierID, laterID) end
    end
end

-- Storylines turns its story rows into tables with steps and links at load. Two sources: what a quest requires, and the order in the storylines, which holds some links the first one misses.
local function BuildLinks()
    questsAfter, questsBefore = {}, {}
    for questID, details in pairs(stories.QuestDetails) do
        for _, earlierID in ipairs(details[NEEDS_ALL] or {}) do Link(earlierID, questID) end
        for _, earlierID in ipairs(details[NEEDS_ONE] or {}) do Link(earlierID, questID) end
    end
    for _, zone in pairs(stories.Zones) do
        for _, story in ipairs(zone.stories or {}) do
            local steps, links = story.steps, story.links
            for index, step in ipairs(steps or {}) do
                -- links: the positions of the steps before this one, 0 for none. No links: one step after the other.
                local before = links and links[index] or index - 1
                for _, position in ipairs(type(before) == "table" and before or { before }) do
                    if steps[position] then LinkSteps(steps[position], step) end
                end
            end
        end
    end
end

-- The first of these quests the character can take, nil for none.
local function FirstForPlayer(questIDs)
    for _, questID in ipairs(questIDs or {}) do
        if stories:IsQuestForPlayer(questID) then return questID end
    end
end

-- "side", "chainEnd", or nil: it leads to a quest, or Storylines does not know it.
local function LabelKind(questID)
    if not stories.Quests[questID] or FirstForPlayer(questsAfter[questID]) then return nil end
    return FirstForPlayer(questsBefore[questID]) and "chainEnd" or "side"
end

local function ChainLength(questID)
    local length, seen = 0, {}
    while questID and not seen[questID] do
        seen[questID] = true
        length = length + 1
        questID = FirstForPlayer(questsBefore[questID])
    end
    return length
end

local function QuestName(questID)
    return C_QuestLog.GetTitleForQuestID(questID) or stories.Quests[questID] and stories.Quests[questID][1] or "Quest " .. questID
end

----------------------------------------------------------------------------------------------------
-- Abandon, after a question
----------------------------------------------------------------------------------------------------

local function CanAbandon(questID)
    return C_QuestLog.IsOnQuest(questID) and C_QuestLog.CanAbandonQuest(questID)
end

StaticPopupDialogs.FIKA_ABANDON_GUIDE_QUEST = {
    text = "Abandon %s?\n\nYour progress on this quest is lost.",
    button1 = "Abandon",
    button2 = "Keep quest",
    OnAccept = function(_, questID)
        if InCombatLockdown() or not CanAbandon(questID) then return end
        -- The game abandons the selected quest, so the quest log's own selection comes back after it.
        local selectedID = C_QuestLog.GetSelectedQuest()
        C_QuestLog.SetSelectedQuest(questID)
        C_QuestLog.SetAbandonQuest()
        C_QuestLog.AbandonQuest()
        if selectedID and selectedID ~= questID then C_QuestLog.SetSelectedQuest(selectedID) end
        PlaySound(SOUNDKIT.IG_QUEST_LOG_ABANDON_QUEST)
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

----------------------------------------------------------------------------------------------------
-- The tooltip on a label: it touches the label, so the mouse can move into it and click
----------------------------------------------------------------------------------------------------

local TIP_WIDTH, TIP_PADDING, TIP_VALUE_LEFT = 380, 16, 112
local tip

local function HideTipUnlessHovered()
    if tip:IsShown() and not tip:IsMouseOver() and not (tip.label:IsShown() and tip.label:IsMouseOver()) then tip:Hide() end
end

local function TipRow(index)
    local row = tip.rows[index]
    if row then return row end
    row = { name = Style.Text(tip, Style.size.caption, "textDim"), value = Style.Wrap(Style.Text(tip, Style.size.caption, "text")) }
    row.value:SetWidth(TIP_WIDTH - TIP_VALUE_LEFT - TIP_PADDING)
    tip.rows[index] = row
    return row
end

local function CreateTip()
    tip = CreateFrame("Frame", nil, UIParent)
    tip:Hide()
    tip:SetScale(Style.PixelScale())
    tip:SetFrameStrata("TOOLTIP")
    tip:SetClampedToScreen(true)
    tip:EnableMouse(true)
    Style.RoundedFill(tip, Style.radius.card):SetColor("window", 1)
    Style.RoundedBorder(tip, Style.radius.card, "white", 0.2)
    tip.rows = {}
    tip.title = Style.Wrap(Style.Text(tip, Style.size.body, "title", true))
    tip.title:SetPoint("TOPLEFT", TIP_PADDING, -TIP_PADDING)
    tip.title:SetWidth(TIP_WIDTH - 2 * TIP_PADDING)
    tip.abandon = Style.Button(tip, "Abandon quest", "secondary", function()
        local questID = tip.questID
        tip:Hide()
        StaticPopup_Show("FIKA_ABANDON_GUIDE_QUEST", QuestName(questID), nil, questID)
    end)
    tip.abandon:SetPoint("BOTTOMRIGHT", -TIP_PADDING, TIP_PADDING)
    tip.abandon:HookScript("OnLeave", HideTipUnlessHovered)
    tip:SetScript("OnLeave", HideTipUnlessHovered)
end

local function ItemNames(itemIDs)
    local names = {}
    for _, itemID in ipairs(itemIDs or {}) do
        names[#names + 1] = C_Item.GetItemNameByID(itemID) or stories.ItemNames and stories.ItemNames[itemID] or "Item " .. itemID
    end
    return table.concat(names, ", ")
end

local function ShowTip(label)
    if not tip then CreateTip() end
    local questID, details = label.questID, stories.QuestDetails[label.questID] or {}
    tip.label, tip.questID = label, questID
    tip.title:SetText(QuestName(questID))
    local top, rowCount = TIP_PADDING + tip.title:GetStringHeight() + 8, 0
    local function add(name, value, colorName)
        rowCount = rowCount + 1
        local row = TipRow(rowCount)
        row.name:SetPoint("TOPLEFT", TIP_PADDING, -top)
        row.value:SetPoint("TOPLEFT", TIP_VALUE_LEFT, -top)
        row.name:SetText(name)
        row.value:SetText(value)
        Style.SetTextColor(row.value, colorName or "text")
        row.name:Show()
        row.value:Show()
        top = top + row.value:GetStringHeight() + 6
    end
    if label.labelKind == "chainEnd" then
        local length = ChainLength(questID)
        add("Chain", "Quest " .. length .. " of " .. length)
        add("Before this", QuestName(FirstForPlayer(questsBefore[questID])))
    end
    add("Follow-up", "No known follow-up")
    -- New Forever quests have 0 in the data: not known.
    local xp = details[XP] or 0
    add("XP", xp > 0 and BreakUpLargeNumbers(xp) or "Unknown")
    local items = ItemNames(details[ITEMS])
    add("Items", items ~= "" and items or "None known", items ~= "" and "green" or nil)
    for index = rowCount + 1, #tip.rows do
        tip.rows[index].name:Hide()
        tip.rows[index].value:Hide()
    end
    local canAbandon = CanAbandon(questID)
    tip.abandon:SetShown(canAbandon)
    tip.abandon:SetEnabled(not InCombatLockdown())
    tip:SetSize(TIP_WIDTH, top - 6 + TIP_PADDING + (canAbandon and 44 or 0))
    -- Beside the guide window, over the label's edge by 2 so there is no gap to cross.
    local isRoomRight = (label:GetRight() or 0) * label:GetEffectiveScale() + TIP_WIDTH * tip:GetEffectiveScale()
        < UIParent:GetWidth() * UIParent:GetEffectiveScale()
    tip:ClearAllPoints()
    if isRoomRight then tip:SetPoint("TOPLEFT", label, "TOPRIGHT", -2, 0) else tip:SetPoint("TOPRIGHT", label, "TOPLEFT", 2, 0) end
    tip:Show()
end

----------------------------------------------------------------------------------------------------
-- The labels on the guide's rows
----------------------------------------------------------------------------------------------------

-- [row frame] = its label. The guide keeps and reuses its rows.
local labels = {}
local drawCount = 0

local function CreateLabel(row)
    local label = CreateFrame("Button", nil, row)
    label.fill = Style.RoundedFill(label, Style.radius.box)
    label.text = Style.Text(label, Style.size.caption)
    label.text:SetPoint("CENTER")
    label:SetPoint("TOPRIGHT", row, "TOPRIGHT", -ROW_MARGIN, 0)
    label:SetScript("OnEnter", ShowTip)
    label:SetScript("OnLeave", HideTipUnlessHovered)
    labels[row] = label
    return label
end

-- Hides every label the last draw did not use. The guide draws again every 30 s, so a tooltip under the mouse stays
-- while its label still stands for the same quest.
local function HideOldLabels()
    for _, label in pairs(labels) do
        if label.drawn ~= drawCount then label:Hide() end
    end
    if tip and tip:IsShown() and (tip.label.drawn ~= drawCount or tip.label.questID ~= tip.questID) then tip:Hide() end
end

-- Makes room for the label at the right of the row's text. Returns how much higher the row got: the text may wrap more.
local function LabelRow(row, stepFrame, kind)
    local label = labels[row] or CreateLabel(row)
    label.questID, label.drawn = row.element.questId, drawCount
    -- The label is part of the guide window, so it follows the text size picked in RestedXP.
    local fontFile, fontSize, fontFlags = row.text:GetFont()
    if fontFile and fontSize ~= label.fontSize then
        label.fontSize = fontSize
        label.text:SetFont(fontFile, fontSize, fontFlags)
        label.labelKind = nil
    end
    if label.labelKind ~= kind then
        label.labelKind = kind
        label.text:SetText(LABEL_TEXT[kind])
        Style.SetTextColor(label.text, LABEL_COLOR[kind])
        label.fill:SetColor(LABEL_COLOR[kind], 0.16)
        label:SetSize(math.ceil(label.text:GetStringWidth()) + 8, math.ceil(label.text:GetStringHeight()) + 1)
    end
    label:Show()
    row.text:SetPoint("RIGHT", stepFrame, -(ROW_MARGIN + label:GetWidth() + LABEL_GAP), 0)
    -- The guide's own formula for a row's height.
    local height = math.max(math.ceil(row.text:GetStringHeight() * 1.1) + 1, label:GetHeight() + 1)
    local grown = height - row:GetHeight()
    if grown <= 0 then return 0 end
    row:SetHeight(height)
    return grown
end

local isWaitingForCombatEnd = false
local combatFrame = CreateFrame("Frame")

-- Runs after the guide has drawn its rows, which sets every text and height anew.
local function LabelGuide()
    drawCount = drawCount + 1
    if InCombatLockdown() then
        -- The rows may show other quests now: no labels until the fight ends.
        if not isWaitingForCombatEnd then
            isWaitingForCombatEnd = true
            combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
            HideOldLabels()
        end
        return
    end
    if not guideFrame:IsShown() then return HideOldLabels() end
    if not questsAfter then BuildLinks() end
    local grownTotal = 0
    for _, stepFrame in ipairs(guideFrame.framePool) do
        local step = stepFrame.step
        if step and stepFrame:IsShown() and stepFrame:GetAlpha() > 0 then
            local grownStep = 0
            for _, row in ipairs(stepFrame.elements) do
                local element = row.element
                if element and element.questId and ROW_TAGS[element.tag] and element.text and row:IsShown() and row:GetAlpha() > 0 then
                    local kind = LabelKind(element.questId)
                    if kind then grownStep = grownStep + LabelRow(row, stepFrame, kind) end
                end
            end
            if grownStep > 0 then
                stepFrame:SetHeight(stepFrame:GetHeight() + grownStep)
                -- A tip step floats on its own, outside the guide's height.
                if not step.tip then grownTotal = grownTotal + grownStep end
            end
        end
    end
    if grownTotal > 0 then guideFrame:SetHeight(guideFrame:GetHeight() + grownTotal) end
    HideOldLabels()
end

combatFrame:SetScript("OnEvent", function(self, event)
    self:UnregisterEvent(event)
    isWaitingForCombatEnd = false
    -- The guide draws its rows, then the hook below labels them.
    guideFrame.UpdateText()
end)

hooksecurefunc(guideFrame, "UpdateText", LabelGuide)
