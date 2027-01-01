-- The arrow to the current step's place, with its name and the yards left. It shows only on the way: at the place, in a fight
-- and on another continent it hides, and nothing of it runs.
local _, grinder = ...
local Style = Fika.Style
local ARROW_SIZE, WIDTH, HEIGHT = 56, 240, 104
-- Seconds between two looks at where the player stands. Under this the turn of the arrow looks smooth.
local LOOK_INTERVAL = 0.04
-- An arrow hidden at a camp comes back only this much further out, so it does not blink at the edge.
local RETURN_FACTOR = 1.5

local arrow = CreateFrame("Frame", "FikaGrinderArrow", UIParent)
grinder.arrow = arrow
arrow:SetSize(WIDTH, HEIGHT)
arrow:SetFrameStrata("MEDIUM")
arrow:SetClampedToScreen(true)
arrow:EnableMouse(false)
arrow:Hide()
-- The glyph points up.
arrow.glyph = Style.Glyph(arrow, "navigate", ARROW_SIZE, "gold")
arrow.glyph:SetPoint("TOP")
arrow.name = Style.Text(arrow, Style.size.body, "text", true)
arrow.name:SetPoint("TOP", arrow.glyph, "BOTTOM", 0, -4)
arrow.distance = Style.Text(arrow, Style.size.caption, "textDim")
arrow.distance:SetPoint("TOP", arrow.name, "BOTTOM", 0, -2)

-- north and west in yards, and the continent, of a place on a map.
local function worldPlace(place)
    local continentID, position = C_Map.GetWorldPosFromMapPos(place.mapID, CreateVector2D(place.x / 100, place.y / 100))
    if not position then return nil end
    return { north = position.x, west = position.y, continentID = continentID }
end

local target, targetPlace
local isArrived = false

-- Yards to the target and the turn of the arrow (counterclockwise, 0 is up), nil when the game does not say where the
-- player is (in a dungeon) or the target is on another continent.
function grinder.WayToTarget()
    local north, west, _, continentID = UnitPosition("player")
    local facing = GetPlayerFacing()
    if not target or Fika.IsSecret(north, west, facing) or not (north and facing) or continentID ~= target.continentID then return nil end
    local northLeft, westLeft = target.north - north, target.west - west
    return math.sqrt(northLeft * northLeft + westLeft * westLeft), math.atan2(westLeft, northLeft) - facing
end

local shownYards, shownTurn
local function look()
    local yards, turn = grinder.WayToTarget()
    isArrived = yards ~= nil and yards <= targetPlace.radius * (isArrived and RETURN_FACTOR or 1)
    local isOnTheWay = yards ~= nil and not isArrived
    if not isOnTheWay then return false end
    yards = math.floor(yards + 0.5)
    if yards ~= shownYards then
        shownYards = yards
        arrow.distance:SetText(yards .. " yd")
    end
    if turn ~= shownTurn then
        shownTurn = turn
        arrow.glyph:SetRotation(turn)
    end
    return true
end

local setShown
local sinceLook = 0
local function onUpdate(_, elapsed)
    sinceLook = sinceLook + elapsed
    if sinceLook < LOOK_INTERVAL then return end
    sinceLook = 0
    if not look() then setShown(false) end
end
-- The OnUpdate is there only while the arrow shows.
function setShown(isShown)
    arrow:SetShown(isShown)
    arrow:SetScript("OnUpdate", isShown and onUpdate or nil)
end

function grinder.HideArrow() setShown(false) end

-- Points at a place, nil for none. Called on every refresh: a player who left the camp gets the arrow back then.
function grinder.PointArrowAt(place)
    if arrow.isEditing then return end
    if place ~= targetPlace then
        targetPlace, target, isArrived = place, place and worldPlace(place), false
        shownYards, shownTurn = nil, nil
        arrow.name:SetText(place and place.name or "")
    end
    setShown(target ~= nil and grinder.settings.isArrowOn and not InCombatLockdown() and look())
end

-- At its saved place, else at the top middle of the screen.
function arrow.PutInPlace()
    local place = grinder.settings.arrowPlace
    arrow:SetScale(Style.NoticeScale())
    arrow:ClearAllPoints()
    if place then
        arrow:SetPoint(place.side or "CENTER", UIParent, "BOTTOMLEFT", place.x / arrow:GetScale(), place.y / arrow:GetScale())
    else
        arrow:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
end

Fika.RegisterMovable({
    name = "Grinder arrow", folder = "FikaGrinder", pageName = "Route",
    isOn = function() return grinder.IsOn() and grinder.settings.isArrowOn end,
    readPlace = function() return grinder.settings.arrowPlace end,
    writePlace = function(place)
        grinder.settings.arrowPlace = place
        arrow.PutInPlace()
    end,
    -- An example that stands still.
    startEditing = function()
        arrow.isEditing = true
        setShown(false)
        arrow.PutInPlace()
        arrow.glyph:SetRotation(0)
        arrow.name:SetText(grinder.route.camps[1].name)
        arrow.distance:SetText("120 yd")
        arrow:Show()
        return arrow
    end,
    stopEditing = function()
        arrow.isEditing = false
        -- The example's name and distance go.
        targetPlace, target = nil, nil
        setShown(false)
        grinder.Refresh()
    end,
})
