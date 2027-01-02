-- The box with the current step: what to do and where, how far it is, and the next step. It stays in a fight, but is drawn
-- again only after it. Its place is set in Fika's edit mode.
local _, grinder = ...
local Style = Fika.Style
local WIDTH, HEAD_HEIGHT, GAP = 340, 40, 8
-- A row's text: 12 px of room in the row, after the 18 px check box and its gap.
local TEXT_X, ROW_WIDTH = 40, WIDTH - 2 * GAP
local TEXT_WIDTH = ROW_WIDTH - TEXT_X - 12

local box = CreateFrame("Frame", "FikaGrinderBox", UIParent)
grinder.stepBox = box
box:SetSize(WIDTH, 100)
box:SetFrameStrata("MEDIUM")
box:SetClampedToScreen(true)
box:Hide()

-- A check box that only shows: gold with a dark check when the step is done.
function grinder.CreateDoneBox(parent)
    local done = CreateFrame("Frame", nil, parent)
    done:SetSize(18, 18)
    done.fill = Style.RoundedFill(done, Style.radius.box)
    done.border = Style.RoundedBorder(done, Style.radius.box)
    done.check = Style.Glyph(done, "check", 14, "ink", "OVERLAY")
    done.check:SetPoint("CENTER")
    function done:SetDone(isDone)
        self.fill:SetColor(isDone and "gold" or "panel3", 1)
        self.border:SetColor(isDone and "gold" or "faint", isDone and 1 or 0.6)
        self.check:SetShown(isDone)
    end
    return done
end

-- A row is one step: the done one before it, the current one on a card, or the next.
local function createRow()
    local row = CreateFrame("Frame", nil, box)
    row:SetWidth(ROW_WIDTH)
    row.fill = Style.RoundedFill(row, Style.radius.card)
    row.done = grinder.CreateDoneBox(row)
    row.done:SetPoint("TOPLEFT", 12, -14)
    row.title = Style.Wrap(Style.Text(row, Style.size.body, "text", true))
    row.title:SetPoint("TOPLEFT", TEXT_X, -12)
    row.chip = Style.Chip(row, "green")
    row.lines = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
    row.lines:SetWidth(TEXT_WIDTH)
    row.warning = Style.Wrap(Style.Text(row, Style.size.caption, "amber"))
    row.warning:SetWidth(TEXT_WIDTH)
    return row
end

local before, current, after

local function glyphTooltip(button, textOf)
    button:HookScript("OnEnter", function(self)
        if not textOf() then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(textOf(), 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- XP per hour and the time measured at this camp, with Pause and Reset.
local function createMeasureLine(row)
    local line = CreateFrame("Frame", nil, row)
    row.measure = line
    line:SetSize(TEXT_WIDTH, 48)
    line:EnableMouse(true)
    line.text = Style.Text(line, Style.size.caption, "text")
    line.text:SetPoint("LEFT", line, "TOPLEFT", 0, -14)
    line.toLevel = Style.Text(line, Style.size.caption, "textDim")
    line.toLevel:SetPoint("LEFT", line, "TOPLEFT", 0, -38)
    line.resetButton = Style.GlyphButton(line, "reset", function()
        grinder.ResetVisit()
        box.RenderMeasure()
    end)
    line.resetButton:SetPoint("RIGHT", line, "TOPRIGHT", 0, -14)
    glyphTooltip(line.resetButton, function() return "Reset: throws this measure away and starts again at your next fight." end)
    line.pauseButton = Style.GlyphButton(line, "pause", function()
        grinder.SetPaused(not grinder.IsPaused())
        box.RenderMeasure()
    end)
    line.pauseButton:SetPoint("RIGHT", line.resetButton, "LEFT", -2, 0)
    glyphTooltip(line.pauseButton, function() return grinder.IsPaused() and "Measure again" or "Pause the measure" end)
    line:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Measured at this camp", 1, 1, 1)
        if self.visit then grinder.AddRateLines(self.visit) end
        GameTooltip:AddLine("More than 3 min without a fight is taken out.", 0.71, 0.72, 0.75, true)
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function createCurrentParts(row)
    row.bar = Style.Bar(row, 6)
    row.bar:SetWidth(TEXT_WIDTH)
    row.level = Style.Text(row, Style.size.caption, "textDim")
    row.xpLeft = Style.Text(row, Style.size.caption, "textDim")
    row.buffs = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
    row.buffs:SetWidth(TEXT_WIDTH)
    row.quests = Style.Wrap(Style.Text(row, Style.size.caption, "text"))
    row.quests:SetWidth(TEXT_WIDTH)
    row.button = Style.Button(row, "Skip tip", "quiet", function() row.onClick() end)
    glyphTooltip(row.button, function() return row.buttonTooltip end)
    row.skipButton = Style.Button(row, "Skip", "quiet", function()
        grinder.SkipChain(grinder.ShownStep().chain)
        grinder.Refresh()
    end)
    glyphTooltip(row.skipButton, function() return "Hides this quest for good. A click on it on the Route page brings it back." end)
    row.optionRows = {}
    row.fullButton = Style.Button(row, "This camp is full", "quiet", function()
        grinder.LeaveFullCamp(grinder.CurrentStep().campIndex)
        box.openStep = nil
        grinder.Refresh()
    end)
    createMeasureLine(row)
    row.parts = { row.bar, row.level, row.xpLeft, row.quests, row.measure, row.buffs, row.skipButton, row.fullButton }
end

local function build()
    box.fill = Style.RoundedFill(box, Style.radius.window)
    box.fill:SetColor("window", 1)
    Style.RoundedBorder(box, Style.radius.window, "white", 0.09)
    local title = Style.Text(box, Style.size.body, "title", true)
    title:SetPoint("TOPLEFT", 14, -10)
    title:SetText("Fika Grinder")
    local line = Style.Hairline(box)
    line:SetPoint("TOPLEFT", 0, -HEAD_HEIGHT)
    line:SetPoint("TOPRIGHT", 0, -HEAD_HEIGHT)
    local settingsButton = Style.GlyphButton(box, "settings", function() Fika.OpenWindow("FikaGrinder", "Route") end)
    settingsButton:SetPoint("TOPRIGHT", -6, -6)
    box.nextButton = Style.GlyphButton(box, "chevron", function()
        grinder.MoveStep(1)
        grinder.Refresh()
    end)
    box.nextButton.glyph:SetRotation(math.pi / 2)
    box.nextButton:SetPoint("RIGHT", settingsButton, "LEFT", -2, 0)
    box.count = Style.Text(box, Style.size.caption, "textDim")
    box.count:SetPoint("RIGHT", box.nextButton, "LEFT", -2, 0)
    box.backButton = Style.GlyphButton(box, "chevron", function()
        grinder.MoveStep(-1)
        grinder.Refresh()
    end)
    box.backButton.glyph:SetRotation(-math.pi / 2)
    box.backButton:SetPoint("RIGHT", box.count, "LEFT", -2, 0)
    before, current, after = createRow(), createRow(), createRow()
    box.before, box.current, box.after = before, current, after
    createCurrentParts(current)
    box.isBuilt = true
end

-- "Rot Hide Graverobber, Rot Hide Mongrel (6-8)".
function grinder.MobsText(camp)
    return table.concat(camp.mobs, ", ") .. " (" .. camp.mobMin .. "-" .. camp.mobMax .. ")"
end

local phaseTitles = { accept = "Accept ", finish = "Finish ", turnIn = "Turn in " }

local function titleOf(step)
    if step.kind == "buff" then return grinder.IsInCapital() and "Wait for the Onyxia buff" or "Get the Onyxia buff" end
    if step.kind == "grind" then return "Grind to level " .. step.camp.maxLevel end
    if step.kind == "classQuest" then return phaseTitles[step.phase] .. step.part.name end
    return phaseTitles[grinder.IsUnfinished(step) and "finish" or step.kind] .. step.quest.name
end

local function linesOf(step, isCurrent)
    if step.kind == "buff" then
        return grinder.IsInCapital() and "You get it when someone turns in Onyxia's head. Stay in the city. Warchief's Blessing is a bonus."
            or grinder.BuffCity().name .. ", or any other capital city. Use your hearthstone if it is set there."
    end
    local place = grinder.PlaceOf(step)
    if step.kind == "classQuest" then return grinder.ChainText(step) .. "\n" .. place.name .. ", " .. place.where end
    if step.kind ~= "grind" then return place.name .. ", " .. (place.where or place.zone) end
    local text = place.name .. ", " .. place.zone
    return isCurrent and text .. "\n" .. grinder.MobsText(place) or text
end

-- Puts a part under what the row holds so far and returns the row's new height.
local function stack(part, row, y, gap, height)
    part:ClearAllPoints()
    part:SetPoint("TOPLEFT", row, "TOPLEFT", TEXT_X, -(y + gap))
    part:Show()
    return y + gap + height
end

-- The title, its chip (beside it, or under it when the line is too short), the lines and the warning. Returns the height.
local function fillRow(row, step, isCurrent)
    local camp, isPick
    if step.kind == "grind" then camp, isPick = grinder.CampOf(step) end
    local chipKind = step.kind == "classQuest" and step.chain.isRequired and "amber" or "green"
    local chipText = step.kind == "buff" and "Buff" or step.kind == "classQuest" and (step.chain.isRequired and "Required" or "Optional") or step.kind ~= "grind" and "Quest tip" or isPick and "Your pick"
        or camp ~= step.camp and (camp.isInKalimdor ~= step.camp.isInKalimdor and "In Kalimdor" or "Your votes")
    row.title:SetWidth(0)
    row.title:SetText(titleOf(step))
    local titleWidth = math.ceil(row.title:GetStringWidth()) + 2
    row.title:SetWidth(math.min(TEXT_WIDTH, titleWidth))
    local y = 12 + row.title:GetStringHeight()
    row.chip:SetShown(chipText and true or false)
    if chipText then
        row.chip:Set(chipKind, chipText)
        if titleWidth + 8 + row.chip:GetWidth() <= TEXT_WIDTH then
            row.chip:ClearAllPoints()
            row.chip:SetPoint("LEFT", row.title, "RIGHT", 8, 0)
        else
            y = stack(row.chip, row, y, 4, 24)
        end
    end
    row.lines:SetText(linesOf(step, isCurrent))
    y = stack(row.lines, row, y, 4, row.lines:GetStringHeight())
    local warning = isCurrent and (step.kind == "classQuest" and step.part.note or step.kind == "grind" and grinder.CampOf(step).warning)
    row.warning:SetShown(warning and true or false)
    if warning then
        row.warning:SetText(warning)
        y = stack(row.warning, row, y, 4, row.warning:GetStringHeight())
    end
    return y
end

local function grouped(number)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(number) or tostring(number)
end
grinder.Grouped = grouped

-- "Level 14 in about 11 min" at the pace of this visit. Kills give double while rested XP is left [Classic, unverified].
local function toLevelText(visit)
    local nextLevel = UnitLevel("player") + 1
    if not visit or visit.seconds < 120 or visit.xp <= 0 then return "Time to level " .. nextLevel .. ": shows after 2 min" end
    local xpLeft = UnitXPMax("player") - UnitXP("player")
    local atDouble = math.min(xpLeft, GetXPExhaustion() or 0)
    return "Level " .. nextLevel .. " in about " .. grinder.TimeText(math.max(60, (xpLeft - atDouble / 2) * visit.seconds / visit.xp))
end

-- The measure lines alone, also after a click in a fight: its size never changes. Under 2 minutes a rate jumps too much to show.
function box.RenderMeasure()
    local line, visit, step = current.measure, grinder.LiveVisit(), grinder.CurrentStep()
    local camp = step and grinder.CampOf(step)
    if visit and (not camp or visit.camp ~= camp.name) then visit = nil end
    line.visit = visit
    local isPaused, text = grinder.IsPaused(), "XP/h: from your first fight"
    if visit then
        text = visit.seconds < 120 and "XP/h: measuring" or grouped(grinder.PerHour(visit.xp, visit.seconds)) .. " XP/h"
        text = text .. " · " .. grinder.TimeText(visit.seconds)
    end
    line.text:SetText(isPaused and "Paused" .. (visit and " · " .. grinder.TimeText(visit.seconds) or "") or text)
    Style.SetTextColor(line.text, isPaused and "amber" or visit and "text" or "textDim")
    line.toLevel:SetText(toLevelText(visit))
    line.pauseButton.isSelected = isPaused
    Style.SetGlyph(line.pauseButton.glyph, "pause", isPaused and "gold" or "textDim")
    line.resetButton:SetEnabled(visit ~= nil)
end

local function setButton(label, onClick, tooltip)
    current.buttonTooltip = tooltip
    current.button:SetShown(label ~= nil)
    if not label then return end
    current.button:SetLabel(label)
    current.onClick = function()
        onClick()
        grinder.Refresh()
    end
end

-- The camps to choose from, under the button while it is open.
local function fillOptions(step, y)
    local campIndex = step.campIndex
    y = y + 8 + grinder.FillOptionRows(current.optionRows, current, campIndex, TEXT_WIDTH, function(camp)
        grinder.PickCamp(grinder.CurrentStep().campIndex, camp)
        box.openStep = nil
        grinder.Refresh()
    end, function(row, top) row:SetPoint("TOPLEFT", TEXT_X, -(y + 8 + top)) end)
    return stack(current.fullButton, current, y, 6, 28)
end

-- Hides what only some steps show.
local function hideParts()
    for _, row in ipairs(current.optionRows) do row:Hide() end
    for index = 1, #current.parts do current.parts[index]:Hide() end
end

-- The level bar, the quests this camp gives progress in, and the one button.
local function fillCurrent(step, y)
    local row, isGrind = current, step.kind == "grind"
    hideParts()
    if box.openStep ~= step.key then row.optionRows.camps = nil end
    if step.kind == "buff" then
        row.buffs:SetText(grinder.BuffText())
        y = stack(row.buffs, row, y, 6, row.buffs:GetStringHeight())
        setButton("Skip for 2 hours", grinder.SkipBuff)
        return stack(row.button, row, y, 10, 28)
    end
    if step.kind == "classQuest" then
        local chain, counts = step.chain, step.phase == "finish" and grinder.QuestProgress(step.part.questID)
        if counts then
            row.quests:SetText(counts)
            y = stack(row.quests, row, y, 6, row.quests:GetStringHeight())
        end
        setButton("Later", function() grinder.PutChainOff(chain) end, "Hides this quest until your next level.")
        if not chain.isRequired then
            row.skipButton:ClearAllPoints()
            row.skipButton:SetPoint("LEFT", row.button, "RIGHT", 8, 0)
            row.skipButton:Show()
        end
        return stack(row.button, row, y, 10, 28)
    end
    local progress = {}
    if isGrind then
        local level, xp, xpMax = UnitLevel("player"), UnitXP("player"), UnitXPMax("player")
        row.bar:SetProgress(xpMax > 0 and xp / xpMax or 0)
        y = stack(row.bar, row, y, 10, 6)
        row.level:SetText("Level " .. level)
        y = stack(row.level, row, y, 4, row.level:GetStringHeight())
        row.xpLeft:SetText(grouped(xpMax - xp) .. " XP to level " .. level + 1)
        row.xpLeft:ClearAllPoints()
        row.xpLeft:SetPoint("TOPRIGHT", row.bar, "BOTTOMRIGHT", 0, -4)
        row.xpLeft:Show()
        if grinder.IsMeasuring() then
            box.RenderMeasure()
            y = stack(row.measure, row, y, 2, 48)
        end
        if grinder.settings.isBuffOn then
            row.buffs:SetText(grinder.BuffText())
            y = stack(row.buffs, row, y, 4, row.buffs:GetStringHeight())
        end
        for _, quest in ipairs(grinder.settings.areTipsOn and step.camp.quests or {}) do
            local counts = grinder.QuestProgress(quest.questID)
            if counts then progress[#progress + 1] = quest.name .. "  " .. counts end
        end
    else
        progress[1] = step.kind == "turnIn" and grinder.QuestProgress(step.quest.questID) or nil
    end
    if progress[1] then
        row.quests:SetText(table.concat(progress, "\n"))
        y = stack(row.quests, row, y, 6, row.quests:GetStringHeight())
    end
    local camp = step.camp
    if not isGrind then
        setButton("Skip tip", function()
            grinder.SkipQuest(step.quest.questID)
            -- A done step the player went back to gives way too.
            grinder.character.isChosenDone = false
        end)
    elseif camp.options then
        local isOpen = box.openStep == step.key
        setButton(isOpen and "Hide other camps" or "Other camps (" .. #camp.options .. ")", function() box.openStep = not isOpen and step.key or nil end)
    else
        setButton(nil)
    end
    if current.button:IsShown() then y = stack(current.button, row, y, 10, 28) end
    if isGrind and camp.options and box.openStep == step.key then y = fillOptions(step, y) end
    return y
end

local function fillEnd()
    local row = current
    hideParts()
    row.chip:Hide()
    row.warning:Hide()
    row.button:Hide()
    row.title:SetWidth(TEXT_WIDTH)
    row.title:SetText("Route done")
    row.lines:SetText("You are past level " .. grinder.route.lastLevel .. ", where this route ends.")
    return stack(row.lines, row, 12 + row.title:GetStringHeight(), 4, row.lines:GetStringHeight())
end

-- Places a filled row at y under the box's top and returns where the next one goes.
local function placeRow(row, y, height, isCurrent, isDone)
    row.fill:SetColor("panel2", isCurrent and 1 or 0)
    row.done:SetDone(isDone)
    row:SetAlpha(isCurrent and 1 or 0.62)
    row:SetHeight(height + 12)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", GAP, -y)
    row:Show()
    return y + height + 12
end

function box.Render(step)
    if not box.isBuilt then build() end
    box:SetScale(Style.NoticeScale())
    local steps = grinder.steps
    box.count:SetText((step and step.index or #steps) .. " of " .. #steps)
    -- The buff and a class quest have their own buttons; back and forward are for the route.
    local isBeforeRoute = step ~= nil and (step.kind == "buff" or step.kind == "classQuest")
    box.backButton:SetEnabled(not isBeforeRoute and (not step or step.index > 1))
    box.nextButton:SetEnabled(not isBeforeRoute and step ~= nil and step.index < #steps)
    local y = HEAD_HEIGHT + GAP
    local previous = step and step.kind == "turnIn" and steps[step.index - 1]
    before:SetShown(previous and true or false)
    if previous then y = placeRow(before, y, fillRow(before, previous, false), false, grinder.IsStepDone(previous)) end
    if step then
        y = placeRow(current, y, fillCurrent(step, fillRow(current, step, true)), true, grinder.IsStepDone(step))
    else
        y = placeRow(current, y, fillEnd(), true, true)
    end
    local following
    if isBeforeRoute then following = step.routeStep else following = step and steps[step.index + 1] end
    after:SetShown(following and true or false)
    if following then y = placeRow(after, y, fillRow(after, following, false), false, grinder.IsStepDone(following)) end
    box:SetHeight(y + GAP)
    box.PutInPlace()
end

-- The saved place holds the top edge too: a box that gets longer grows down.
function box.PutInPlace()
    local place, scale = grinder.settings.boxPlace, box:GetScale()
    box:ClearAllPoints()
    if place then
        local point = place.side == "LEFT" and "TOPLEFT" or place.side == "RIGHT" and "TOPRIGHT" or "TOP"
        box:SetPoint(point, UIParent, "BOTTOMLEFT", place.x / scale, place.top / scale)
    else
        box:SetPoint("LEFT", UIParent, "LEFT", 24, 80)
    end
end

Fika.RegisterMovable({
    name = "Grinder steps", folder = "FikaGrinder", pageName = "Route",
    isOn = function() return grinder.IsOn() end,
    readPlace = function() return grinder.settings.boxPlace end,
    writePlace = function(place)
        if place and not place.top then place.top = place.y + box:GetHeight() * box:GetScale() / 2 end
        grinder.settings.boxPlace = place
        box.PutInPlace()
    end,
    startEditing = function()
        box.isEditing = true
        grinder.Refresh()
        return box
    end,
    stopEditing = function()
        box.isEditing = false
        grinder.Refresh()
    end,
})
