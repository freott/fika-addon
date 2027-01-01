-- The Measured page in the Fika window: XP per hour of every camp, and each visit, which can be deleted.
local _, grinder = ...
local Style = Fika.Style
-- A rate from less time says little.
local MIN_SECONDS = 600
local SHOWN_VISITS = 40
local RATE_RIGHT, TIME_RIGHT, DELETE_WIDTH = 190, 44, 36

-- "24 min", "1 h 05 min".
function grinder.TimeText(seconds)
    local minutes = math.floor(seconds / 60)
    if minutes < 60 then return minutes .. " min" end
    return string.format("%d h %02d min", math.floor(minutes / 60), minutes % 60)
end

-- "12s 40c", "1g 05s".
local function coinText(copper)
    local gold, silver = math.floor(copper / 10000), math.floor(copper / 100) % 100
    if gold > 0 then return string.format("%dg %02ds", gold, silver) end
    return string.format("%ds %02dc", silver, copper % 100)
end

-- The rates of a visit or of a camp's visits, as tooltip lines.
function grinder.AddRateLines(record)
    local function line(label, value) GameTooltip:AddDoubleLine(label, value, 0.71, 0.72, 0.75, 1, 1, 1) end
    line("XP per hour", grinder.Grouped(grinder.PerHour(record.xp, record.seconds)))
    line("Kills per hour", tostring(grinder.PerHour(record.kills, record.seconds)))
    line("Coins per hour", coinText(grinder.PerHour(record.coins, record.seconds)))
    line("Kills", tostring(record.kills))
    line("Deaths", tostring(record.deaths))
    if not record.levels then return end
    line("In a fight", record.seconds > 0 and math.floor(record.fightSeconds * 100 / record.seconds + 0.5) .. "%" or "0%")
    line("Breaks, taken out", grinder.TimeText(record.breakSeconds))
    if record.restedXP > 0 then line("Rested bonus, taken out", grinder.Grouped(record.restedXP) .. " XP") end
    if record.otherXP > 0 then line("Quests, taken out", grinder.Grouped(record.otherXP) .. " XP") end
    if record.groupSize > 1 then line("Group of", tostring(record.groupSize)) end
end

local function createRow(content, hasDelete)
    local row = CreateFrame("Frame", nil, content)
    row:EnableMouse(true)
    row.title = Style.Wrap(Style.Text(row, Style.size.body, "text", true))
    row.title:SetPoint("TOPLEFT", 0, -7)
    row.detail = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
    row.detail:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
    row.time = Style.Text(row, Style.size.body, "textDim")
    row.time:SetPoint("RIGHT", -TIME_RIGHT, 0)
    row.rate = Style.Text(row, Style.size.body, "gold", true)
    row.rate:SetPoint("RIGHT", -RATE_RIGHT, 0)
    if hasDelete then
        row.deleteButton = Style.GlyphButton(row, "close", function() row.onDelete() end)
        row.deleteButton:SetPoint("RIGHT", DELETE_WIDTH - 28, 0)
        row.deleteButton:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Delete this visit", 1, 1, 1)
            GameTooltip:Show()
        end)
        row.deleteButton:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.record.camp, 1, 1, 1)
        grinder.AddRateLines(self.record)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function row:Fill(record, detail)
        self.record = record
        self.title:SetText(record.camp)
        self.detail:SetText(detail)
        self.time:SetText(grinder.TimeText(record.seconds))
        local hasRate = record.seconds >= MIN_SECONDS
        self.rate:SetText(hasRate and grinder.Grouped(grinder.PerHour(record.xp, record.seconds)) .. " XP/h" or "Under 10 min")
        Style.SetTextColor(self.rate, hasRate and "gold" or "faint")
    end
    function row:Measure(width)
        local textWidth = width - RATE_RIGHT - 120
        self.title:SetWidth(textWidth)
        self.detail:SetWidth(textWidth)
        return math.max(52, math.ceil(self.title:GetStringHeight() + self.detail:GetStringHeight()) + 18)
    end
    return row
end

local function visitDetail(visit)
    local levels = {}
    for level in pairs(visit.levels) do levels[#levels + 1] = tonumber(level) end
    table.sort(levels)
    local first, last = levels[1] or visit.startLevel, levels[#levels] or visit.startLevel
    return "Level " .. first .. (last > first and "-" .. last or "") .. " · " .. Fika.AgoText(math.max(0, time() - visit.lastAt))
        .. (visit.groupSize > 1 and " · in a group" or "") .. (visit.isCalledFull and " · camp was full" or "")
end

grinder.measuredPage = Style.SettingsPage("Measured", function(page)
    local content = page.content
    local top = Style.SettingsSection(content, nil, "wide")
    local copyRow = top:Add(Style.ButtonRow(content, "Help make the route better", "Copy the log", function() Fika.ShowExport("grind") end,
        "Copies every visit: XP, kills, time, coins, deaths and where the kills were. No character name."))
    local empty = top:Add(Style.ButtonRow(content, "Nothing measured yet. It starts at your first fight at a camp.", "", function() end))
    empty.button:Hide()
    local camps, visits = Style.SettingsSection(content, "By camp, alone", "wide", true), Style.SettingsSection(content, "Visits", "wide", true)
    page.campRows, page.visitRows = camps.rows, visits.rows
    local function fill(section, records, detailOf, hasDelete)
        for index = #section.rows + 1, #records do section:Add(createRow(content, hasDelete)) end
        for index, row in ipairs(section.rows) do
            row:SetShown(records[index] ~= nil)
            if records[index] then row:Fill(records[index], detailOf(records[index])) end
        end
        section:SetShown(records[1] ~= nil)
    end
    function page:Render()
        local saved, shown = grinder.settings.visits, {}
        if grinder.LiveVisit() then shown[1] = grinder.LiveVisit() end
        for index = #saved, math.max(1, #saved - SHOWN_VISITS + 1), -1 do shown[#shown + 1] = saved[index] end
        fill(camps, grinder.MeasuredCamps(), function(total)
            return total.visits .. (total.visits == 1 and " visit" or " visits") .. " · " .. grinder.PerHour(total.kills, total.seconds) .. " kills/h"
        end)
        fill(visits, shown, visitDetail, true)
        for _, row in ipairs(visits.rows) do
            row.onDelete = function()
                if row.record == grinder.LiveVisit() then grinder.ResetVisit() end
                for index, visit in ipairs(saved) do
                    if visit == row.record then table.remove(saved, index) break end
                end
                grinder.Refresh()
            end
        end
        -- Fika Planner has the window to copy from.
        copyRow:SetShown(Fika.ShowExport ~= nil and shown[1] ~= nil)
        empty:SetShown(shown[1] == nil)
        top:SetShown(copyRow:IsShown() or empty:IsShown())
        Style.LayoutSettings(self, { top, camps, visits })
    end
end)
Fika.RegisterPage("FikaGrinder", "Measured", grinder.measuredPage)
