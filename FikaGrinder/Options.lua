-- The camps to choose from at a step: the recommended one and its options, the player's pick, and the row that shows one.
local _, grinder = ...
local Style = Fika.Style
-- A measured rate from less time says little.
local MIN_SECONDS = 600

-- The camps of a step, the recommended one first.
function grinder.CampsAt(campIndex)
    local recommended = grinder.route.camps[campIndex]
    local camps = { recommended }
    for _, option in ipairs(recommended.options or {}) do camps[#camps + 1] = option end
    return camps
end

local function pickAt(campIndex)
    local pick = grinder.character.picks[grinder.route.camps[campIndex].name]
    if not pick then return nil end
    for _, camp in ipairs(grinder.CampsAt(campIndex)) do
        if camp.name == pick then return camp end
    end
end

-- The camps of a step with the most votes first, else in their own order.
local function sortedCamps(campIndex)
    local camps, places = grinder.CampsAt(campIndex), {}
    for index, camp in ipairs(camps) do places[camp] = index end
    table.sort(camps, function(a, b)
        local votesA, votesB = grinder.VotesOf(a), grinder.VotesOf(b)
        if votesA ~= votesB then return votesA > votesB end
        return places[a] < places[b]
    end)
    return camps
end

-- The first camp of a step on a continent. One voted down gives way to the camp there with the most votes.
local function defaultAt(campIndex, isInKalimdor)
    local recommended = grinder.route.camps[campIndex]
    if (recommended.isInKalimdor == true) == isInKalimdor and grinder.VotesOf(recommended) >= 0 then return recommended end
    local first, best
    for _, camp in ipairs(grinder.CampsAt(campIndex)) do
        if (camp.isInKalimdor == true) == isInKalimdor then
            first, best = first or camp, best or camp
            if grinder.VotesOf(camp) > grinder.VotesOf(best) then best = camp end
        end
    end
    return first and grinder.VotesOf(first) < 0 and best or first
end

-- The camp of a step, and whether the player picked it. Without a pick it is the recommended one, or, after a pick in Kalimdor,
-- the first option there: no trip over the sea between two camps. Votes down can change both.
function grinder.CampAt(campIndex)
    local pick = pickAt(campIndex)
    if pick then return pick, true end
    for index = campIndex - 1, 1, -1 do
        local earlier = pickAt(index)
        if earlier then
            if not earlier.isInKalimdor then break end
            local camp = defaultAt(campIndex, true)
            if camp then return camp, false end
            break
        end
    end
    -- Asked many times in a redraw: the usual answer without more calls.
    local recommended = grinder.route.camps[campIndex]
    if (grinder.settings.votes[recommended.name] or 0) >= 0 then return recommended, false end
    return defaultAt(campIndex, recommended.isInKalimdor == true), false
end

function grinder.PickCamp(campIndex, camp) grinder.character.picks[grinder.route.camps[campIndex].name] = camp.name end

-- The camps the player called full. Not saved: a full camp is empty again at the next login.
local fullCamps = {}

-- Calls the step's camp full and picks the best one that is not and is not voted down, on the same continent when there is one.
function grinder.LeaveFullCamp(campIndex)
    local full = grinder.CampAt(campIndex)
    fullCamps[full.name] = true
    grinder.MarkCampFull(full)
    local elsewhere
    local camps = sortedCamps(campIndex)
    for _, camp in ipairs(camps) do
        if not fullCamps[camp.name] and grinder.VotesOf(camp) >= 0 then
            if camp.isInKalimdor == full.isInKalimdor then return grinder.PickCamp(campIndex, camp) end
            elsewhere = elsewhere or camp
        end
    end
    if elsewhere then return grinder.PickCamp(campIndex, elsewhere) end
    -- All are full: the first one again.
    for _, camp in ipairs(camps) do fullCamps[camp.name] = nil end
    grinder.PickCamp(campIndex, camps[1])
end

-- What the player measured at each camp, by its name, from 10 minutes on.
function grinder.MeasuredByName()
    local byName = {}
    for _, total in ipairs(grinder.MeasuredCamps()) do
        if total.seconds >= MIN_SECONDS then byName[total.camp] = total end
    end
    return byName
end

-- A camp's tooltip: its warning, its spawn points, the player's votes and what they measured there.
function grinder.AddCampLines(camp)
    local votes = grinder.VotesOf(camp)
    if votes ~= 0 then GameTooltip:AddLine("Your votes: " .. grinder.VotesText(votes), 1, 1, 1) end
    if camp.warning then GameTooltip:AddLine(camp.warning, 0.95, 0.76, 0.31, true) end
    GameTooltip:AddLine(camp.spawns .. " spawn points: more means less waiting", 1, 1, 1, true)
    for _, total in ipairs(grinder.MeasuredCamps()) do
        if total.camp == camp.name then
            GameTooltip:AddLine("You measured " .. grinder.Grouped(grinder.PerHour(total.xp, total.seconds)) .. " XP/h in " .. grinder.TimeText(total.seconds), 1, 1, 1, true)
        end
    end
end

-- A camp to click: its name, zone and mob levels, the player's own XP per hour or the number of spawns, and the votes.
function grinder.CreateOptionRow(parent, onPick)
    local row = CreateFrame("Button", nil, parent)
    row.currentFill = Style.Fill(row, "BACKGROUND", "gold", 0.12)
    row.currentFill:SetAllPoints()
    row.title = Style.Wrap(Style.Text(row, Style.size.caption, "text", true))
    row.title:SetPoint("TOPLEFT", 8, -6)
    row.detail = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
    row.detail:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
    row.value = Style.Text(row, Style.size.caption, "textDim")
    row.value:SetPoint("TOPRIGHT", -8, -6)
    row.votes = grinder.CreateVoteButtons(row, grinder.Refresh)
    row.votes:SetPoint("BOTTOMRIGHT", -4, 4)
    Style.AddHighlight(row, 0.05)
    row:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        onPick(self.camp)
    end)
    row:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.camp.name, 1, 1, 1)
        GameTooltip:AddLine(grinder.MobsText(self.camp), 0.71, 0.72, 0.75, true)
        GameTooltip:AddLine(self.camp.spawns .. " spawn points: more means less waiting", 0.71, 0.72, 0.75, true)
        if self.camp.warning then GameTooltip:AddLine(self.camp.warning, 0.95, 0.76, 0.31, true) end
        if self.measured then grinder.AddRateLines(self.measured) end
        GameTooltip:Show()
    end)
    row:HookScript("OnLeave", function() GameTooltip:Hide() end)
    -- Returns the height.
    function row:Fill(campIndex, camp, measured, width)
        self.camp, self.measured = camp, measured
        self:SetWidth(width)
        self.value:SetText(measured and "You: " .. grinder.Grouped(grinder.PerHour(measured.xp, measured.seconds)) .. " XP/h" or camp.spawns .. " spawns")
        Style.SetTextColor(self.value, measured and "gold" or "textDim")
        self.title:SetWidth(width - 24 - math.ceil(self.value:GetStringWidth()))
        self.title:SetText(camp.name)
        self.votes:Fill(camp)
        Style.SetTextColor(self.title, grinder.VotesOf(camp) < 0 and "textDim" or "text")
        self.detail:SetWidth(width - 24 - self.votes:GetWidth())
        self.detail:SetText((camp == grinder.route.camps[campIndex] and "Recommended · " or "") .. camp.zone .. " · mobs " .. camp.mobMin .. "-" .. camp.mobMax
            .. (fullCamps[camp.name] and " · called full" or ""))
        self.currentFill:SetShown(camp == grinder.CampAt(campIndex))
        local height = math.max(48, math.ceil(self.title:GetStringHeight() + self.detail:GetStringHeight()) + 14)
        self:SetHeight(height)
        return height
    end
    return row
end

-- Fills rows (made when needed) with the camps of a step, one under the other. Returns the height of all. Their order stays
-- until rows.camps is emptied when the list closes: a row must not move away between two votes.
function grinder.FillOptionRows(rows, parent, campIndex, width, onPick, place)
    if not rows.camps or rows.campIndex ~= campIndex then rows.camps, rows.campIndex = sortedCamps(campIndex), campIndex end
    local camps, measured, height = rows.camps, grinder.MeasuredByName(), 0
    for index = 1, math.max(#rows, #camps) do
        local camp = camps[index]
        if camp and not rows[index] then rows[index] = grinder.CreateOptionRow(parent, onPick) end
        rows[index]:SetShown(camp ~= nil)
        if camp then
            rows[index]:ClearAllPoints()
            place(rows[index], height)
            height = height + rows[index]:Fill(campIndex, camp, measured[camp.name], width) + 2
        end
    end
    return height
end
