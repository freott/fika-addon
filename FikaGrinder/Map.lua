-- The route on the game's world map: every camp of the zone with its levels, and the quests to do now. Own frames on the map's
-- canvas, drawn when the map opens, changes or the route moves on; nothing runs while it is closed, and in a fight they hide.
local _, grinder = ...
local Style = Fika.Style
-- Quests closer than this, in percent of the map, share one pin: the givers of a keep stand together.
local SAME_PLACE = 1.5
local PIN_HEIGHT = 20
-- { fill, its alpha, text } of each state.
local fills = { current = { "gold", 1, "ink" }, done = { "window", 0.75, "textDim" }, later = { "window", 0.95, "text" },
    required = { "amber", 1, "ink" }, optional = { "green", 1, "ink" } }

local layer, toggle
local pins = {}
-- The thumbs beside the camp under the mouse. While they show no pin moves: a vote down can send the step to another camp.
local votes
local isDrawWaiting = false

-- The camps of a map, each once: { camp, campIndex, minLevel, maxLevel, state, isOther }. isOther: not the camp of its step, shown
-- because the player voted it up.
function grinder.MapCamps(mapID)
    local found, byName, level = {}, {}, UnitLevel("player")
    local step = grinder.CurrentStep()
    for campIndex, recommended in ipairs(grinder.route.camps) do
        local camp = grinder.CampAt(campIndex)
        if camp.mapID == mapID then
            local isCurrent, isDone = step ~= nil and step.campIndex == campIndex, level >= recommended.maxLevel
            local entry = byName[camp.name]
            if not entry then
                entry = { camp = camp, campIndex = campIndex, minLevel = recommended.minLevel, state = "done" }
                byName[camp.name], found[#found + 1] = entry, entry
            end
            entry.maxLevel = recommended.maxLevel
            -- A camp of two steps is the one still to do.
            if isCurrent or entry.state == "done" and not isDone then entry.campIndex, entry.state = campIndex, isCurrent and "current" or "later" end
        end
    end
    if not next(grinder.settings.votes) then return found end
    for campIndex, recommended in ipairs(grinder.route.camps) do
        for _, camp in ipairs(level < recommended.maxLevel and grinder.CampsAt(campIndex) or {}) do
            if camp.mapID == mapID and grinder.VotesOf(camp) > 0 then
                local entry = byName[camp.name]
                if not entry then
                    entry = { camp = camp, campIndex = campIndex, minLevel = recommended.minLevel, maxLevel = recommended.maxLevel, state = "later", isOther = true }
                    byName[camp.name], found[#found + 1] = entry, entry
                elseif entry.isOther then
                    entry.maxLevel = recommended.maxLevel
                end
            end
        end
    end
    return found
end

-- The quests to do now on a map, those at one place together: { x, y, mark, state, quests = { { name, place, gives, chain, step } } }.
function grinder.MapQuests(mapID)
    local found = {}
    local function add(place, mark, state, quest)
        if not place or place.mapID ~= mapID then return end
        quest.place = place
        for _, entry in ipairs(found) do
            if math.abs(entry.x - place.x) < SAME_PLACE and math.abs(entry.y - place.y) < SAME_PLACE then
                entry.quests[#entry.quests + 1] = quest
                if state == "required" then entry.state = state end
                return
            end
        end
        found[#found + 1] = { x = place.x, y = place.y, mark = mark, state = state, quests = { quest } }
    end
    for _, step in ipairs(grinder.OpenClassQuests()) do
        add(step.place, step.phase == "turnIn" and "?" or "!", step.chain.isRequired and "required" or "optional", { name = step.part.name, gives = step.chain.gives, chain = step.chain })
    end
    local level = UnitLevel("player")
    for _, step in ipairs(grinder.steps) do
        -- With mobs left to kill its place is a camp, which has its own pin.
        if (step.kind == "accept" or step.kind == "turnIn") and level >= step.camp.minLevel and not grinder.IsStepDone(step) and not grinder.IsUnfinished(step) then
            add(step.quest.giver, step.kind == "turnIn" and "?" or "!", "optional", { name = step.quest.name, gives = "Quest tip", step = step })
        end
    end
    return found
end

local function showTooltip(pin)
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    local entry = pin.entry
    if entry.camp then
        GameTooltip:SetText(entry.camp.name, 1, 1, 1)
        GameTooltip:AddLine("Level " .. entry.minLevel .. "-" .. entry.maxLevel .. (entry.state == "current" and ", your camp now" or entry.state == "done" and ", done" or ""), 0.95, 0.76, 0.31)
        GameTooltip:AddLine(grinder.MobsText(entry.camp), 0.71, 0.72, 0.75, true)
        grinder.AddCampLines(entry.camp)
        GameTooltip:AddLine("Click to go here now", 0.71, 0.72, 0.75)
    elseif entry.quests then
        for index, quest in ipairs(entry.quests) do
            if index == 1 then GameTooltip:SetText(quest.name, 1, 1, 1) else GameTooltip:AddLine(quest.name, 1, 1, 1) end
            GameTooltip:AddLine((quest.chain and not quest.chain.isRequired and "Optional · " or "") .. quest.gives, 0.71, 0.72, 0.75, true)
            GameTooltip:AddLine(quest.place.name .. ", " .. quest.place.where, 0.71, 0.72, 0.75, true)
        end
        GameTooltip:AddLine("Click to show it in the step box", 0.71, 0.72, 0.75)
    else
        GameTooltip:SetText(entry.place.name, 1, 1, 1)
        GameTooltip:AddLine("Your step now", 0.71, 0.72, 0.75)
    end
    GameTooltip:Show()
end

local function hideVotes()
    if votes then votes:Hide() end
    isDrawWaiting = false
end

local function onLeave()
    GameTooltip:Hide()
    if not votes or not votes:IsShown() or votes:IsMouseOver() or votes.pin:IsMouseOver() then return end
    local isWaiting = isDrawWaiting
    hideVotes()
    if isWaiting then grinder.RefreshMap() end
end

-- Touching the pin, so the mouse reaches them without leaving both; on its left near the right edge of the map.
local function showVotes(pin)
    if not votes then
        votes = grinder.CreateVoteButtons(layer, grinder.Refresh)
        votes.fill = Style.Pill(votes, votes:GetHeight(), "window", 0.95)
        votes:EnableMouse(true)
        votes:SetScript("OnLeave", onLeave)
        votes.upButton:HookScript("OnLeave", onLeave)
        votes.downButton:HookScript("OnLeave", onLeave)
        votes:SetFrameLevel(layer:GetFrameLevel() + 12)
        grinder.mapVotes = votes
    end
    votes.pin = pin
    votes:Fill(pin.entry.camp)
    votes:SetScale(pin:GetScale())
    votes:ClearAllPoints()
    if pin.x > 90 then votes:SetPoint("RIGHT", pin, "LEFT") else votes:SetPoint("LEFT", pin, "RIGHT") end
    votes:Show()
end

local function onEnter(pin)
    if pin.entry.camp then showVotes(pin) end
    showTooltip(pin)
end

local function onClick(pin)
    local entry = pin.entry
    if InCombatLockdown() or entry.place then return end
    hideVotes()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    if entry.camp then
        if entry.isOther then grinder.PickCamp(entry.campIndex, entry.camp) end
        grinder.GoToCamp(entry.campIndex)
    elseif entry.quests[1].chain then
        grinder.ChooseChain(entry.quests[1].chain)
    else
        grinder.GoToStep(entry.quests[1].step)
    end
    grinder.Refresh()
end

local function createPin()
    local pin = CreateFrame("Button", nil, layer)
    pin:SetHeight(PIN_HEIGHT)
    pin.edge = Style.Pill(pin, PIN_HEIGHT, "white", 0.35)
    pin.inner = CreateFrame("Frame", nil, pin)
    pin.inner:SetPoint("TOPLEFT", 1, -1)
    pin.inner:SetPoint("BOTTOMRIGHT", -1, 1)
    pin.fill = Style.Pill(pin.inner, PIN_HEIGHT - 2, "window", 1)
    pin.label = Style.Text(pin.inner, Style.size.caption, "text", true)
    pin.label:SetPoint("CENTER")
    pin:SetScript("OnEnter", onEnter)
    pin:SetScript("OnLeave", onLeave)
    pin:SetScript("OnClick", onClick)
    -- A right-click zooms the map out, also on a pin. Only allowed out of combat, where every pin is made.
    if pin.SetPassThroughButtons then pin:SetPassThroughButtons("RightButton") end
    return pin
end

-- Keeps the pins' size on the screen and their place on the map at every zoom.
local function scalePins()
    local canvas = layer:GetParent()
    local zoom = canvas:GetScale()
    if Fika.IsSecret(zoom) or zoom <= 0 then return end
    for _, pin in ipairs(pins) do
        if pin:IsShown() then
            local scale = (pin.entry.state == "current" and 1.25 or 1) / zoom
            pin:SetScale(scale)
            pin:ClearAllPoints()
            pin:SetPoint("CENTER", canvas, "TOPLEFT", pin.x / 100 * canvas:GetWidth() / scale, -pin.y / 100 * canvas:GetHeight() / scale)
        end
    end
end

local function placeOn(mapID, place)
    if place.mapID == mapID then return place.x, place.y end
    local world = grinder.WorldPlace(place)
    if not world then return nil end
    local _, point = C_Map.GetMapPosFromWorldPos(world.continentID, CreateVector2D(world.north, world.west), mapID)
    if point and point.x >= 0 and point.x <= 1 and point.y >= 0 and point.y <= 1 then return point.x * 100, point.y * 100 end
end

local function draw()
    local count, votesByName = 0, grinder.settings.votes
    local function put(entry, x, y, text)
        count = count + 1
        pins[count] = pins[count] or createPin()
        local pin, look = pins[count], fills[entry.state]
        pin.entry, pin.x, pin.y = entry, x, y
        pin.label:SetText(text)
        pin:SetWidth(math.max(PIN_HEIGHT, math.ceil(pin.label:GetStringWidth()) + 14))
        pin.fill:SetColor(look[1], look[2])
        local isLiked = entry.camp ~= nil and (votesByName[entry.camp.name] or 0) > 0
        if pin.isLiked ~= isLiked then
            pin.isLiked = isLiked
            pin.edge:SetColor(isLiked and "green" or "white", isLiked and 1 or 0.35)
        end
        Style.SetTextColor(pin.label, look[3])
        pin:SetFrameLevel(layer:GetFrameLevel() + (entry.state == "current" and 8 or entry.quests and 5 or 2))
        pin:Show()
    end
    local mapID = WorldMapFrame:GetMapID()
    if mapID and grinder.settings.areMapPinsOn then
        local info = C_Map.GetMapInfo(mapID)
        if info and info.mapType == Enum.UIMapType.Continent then
            -- All camps would lie on each other here: only the place to go to now.
            local step = grinder.ShownStep()
            local place = step and grinder.PlaceOf(step)
            local x, y
            if place then x, y = placeOn(mapID, place) end
            if x then put({ place = place, state = "current" }, x, y, step.kind == "grind" and step.camp.minLevel .. "-" .. step.camp.maxLevel or step.kind == "buff" and "Buff" or "!") end
        else
            for _, entry in ipairs(grinder.MapCamps(mapID)) do put(entry, entry.camp.x, entry.camp.y, entry.minLevel .. "-" .. entry.maxLevel) end
            for _, entry in ipairs(grinder.MapQuests(mapID)) do put(entry, entry.x, entry.y, entry.mark) end
        end
    end
    for index = count + 1, #pins do pins[index]:Hide() end
    scalePins()
end

local function createToggle()
    toggle = CreateFrame("Frame", nil, WorldMapFrame.ScrollContainer)
    toggle:SetPoint("BOTTOMLEFT", 8, 8)
    toggle:SetFrameLevel(layer:GetFrameLevel() + 20)
    toggle.fill = Style.RoundedFill(toggle, Style.radius.box)
    toggle.fill:SetColor("window", 0.9)
    toggle.box = Style.Checkbox(toggle, function(isChecked)
        grinder.settings.areMapPinsOn = isChecked
        grinder.Refresh()
    end)
    toggle.box:SetPoint("LEFT", 6, 0)
    toggle.label = Style.Text(toggle, Style.size.caption, "text")
    toggle.label:SetPoint("LEFT", 30, 0)
    toggle.label:SetText("Grinder camps")
    toggle:SetSize(math.ceil(toggle.label:GetStringWidth()) + 40, 28)
end

-- Draws the route on the open map. Called by every refresh and when the map opens or changes.
function grinder.RefreshMap()
    if not WorldMapFrame or not WorldMapFrame:IsShown() then return end
    local isShown = grinder.IsOn() and not InCombatLockdown()
    if not layer then
        if not isShown then return end
        layer = CreateFrame("Frame", nil, WorldMapFrame.ScrollContainer.Child)
        layer:SetAllPoints()
        layer:SetFrameLevel(WorldMapFrame:GetPinFrameLevelsManager():GetValidFrameLevel("PIN_FRAME_LEVEL_DUNGEON_ENTRANCE"))
        createToggle()
        grinder.mapLayer, grinder.mapToggle, grinder.mapPins = layer, toggle, pins
    end
    layer:SetShown(isShown)
    toggle:SetShown(isShown)
    if not isShown then return end
    if votes and votes:IsShown() then
        isDrawWaiting = true
        return
    end
    toggle.box:SetChecked(grinder.settings.areMapPinsOn)
    draw()
end

-- At the start of a fight.
function grinder.HideMapPins()
    if not layer then return end
    hideVotes()
    layer:Hide()
    toggle:Hide()
end

-- The map loads on demand: hooked once, when it is there and the guide is on.
local isHooked = false
local function drawNew()
    hideVotes()
    grinder.RefreshMap()
end
function grinder.HookMap()
    if isHooked or not (EventUtil and EventUtil.ContinueOnAddOnLoaded) then return end
    isHooked = true
    EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", function()
        WorldMapFrame:HookScript("OnShow", drawNew)
        hooksecurefunc(WorldMapFrame, "OnMapChanged", drawNew)
        hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function()
            if not layer or not layer:IsShown() or InCombatLockdown() then return end
            hideVotes()
            scalePins()
        end)
    end)
end
