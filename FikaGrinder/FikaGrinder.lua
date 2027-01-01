-- Fika Grinder: a grinding route in steps. Off until the player turns it on for a character; off it hears no event.
local _, grinder = ...

local events = CreateFrame("Frame")
grinder.events = events
-- Level, XP and quests change the step; the zones bring back an arrow that hid at a camp or in a dungeon.
local stepEvents = { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "ZONE_CHANGED",
    "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }
-- Only for the measure: they change nothing else on screen.
local measureEvents = { PLAYER_MONEY = true, PLAYER_DEAD = true, PLAYER_FLAGS_CHANGED = true, PLAYER_UPDATE_RESTING = true, PLAYER_LOGOUT = true }

function grinder.IsOn() return grinder.character ~= nil and grinder.character.isOn == true end

-- Draws the box, the arrow and the page again. In a fight it waits for the end.
function grinder.Refresh()
    if InCombatLockdown() then
        -- Also when it was just turned off and hears nothing else.
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if not grinder.IsOn() then events:UnregisterEvent("PLAYER_REGEN_ENABLED") end
    grinder.ReadBuffs()
    grinder.ListenForBuffs()
    local step = grinder.IsOn() and grinder.ShownStep() or nil
    local isShown = grinder.IsOn() and (step ~= nil or not grinder.settings.isHiddenAtEnd or grinder.stepBox.isEditing)
    if isShown then grinder.stepBox.Render(step) end
    grinder.stepBox:SetShown(isShown)
    if isShown and not grinder.arrow.isEditing then grinder.arrow.PutInPlace() end
    grinder.PointArrowAt(step and grinder.PlaceOf(step) or nil)
    for _, page in ipairs({ grinder.page, grinder.measuredPage }) do
        if page:IsShown() then page:Render() end
    end
    Fika.RefreshEditMode()
end

local isRefreshWaiting = false
local function refreshSoon()
    if isRefreshWaiting then return end
    isRefreshWaiting = true
    C_Timer.After(0.3, function()
        isRefreshWaiting = false
        grinder.Refresh()
    end)
end

function grinder.Listen()
    for _, event in ipairs(stepEvents) do
        if grinder.IsOn() then events:RegisterEvent(event) else events:UnregisterEvent(event) end
    end
    for event in pairs(measureEvents) do
        if not grinder.IsMeasuring() then
            events:UnregisterEvent(event)
        elseif event == "PLAYER_FLAGS_CHANGED" then
            events:RegisterUnitEvent(event, "player")
        else
            events:RegisterEvent(event)
        end
    end
    if grinder.IsOn() then
        events:RegisterUnitEvent("UNIT_QUEST_LOG_CHANGED", "player")
    else
        events:UnregisterEvent("UNIT_QUEST_LOG_CHANGED")
    end
end

function grinder.SetOn(isOn)
    if not isOn then
        grinder.TickLevel()
        grinder.CloseVisit()
    end
    grinder.character.isOn = isOn
    if isOn then grinder.Measure("PLAYER_ENTERING_WORLD") end
    grinder.TickLevel()
    grinder.Listen()
    grinder.Refresh()
end

events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, newLevel)
    if event == "PLAYER_LOGIN" then
        grinder.LoadSettings()
        grinder.BuildSteps()
        grinder.Listen()
        if grinder.IsOn() then
            grinder.Measure("PLAYER_ENTERING_WORLD")
            grinder.TickLevel()
            refreshSoon()
        end
        return
    end
    grinder.Measure(event)
    -- Not for XP, which comes with every kill.
    if event ~= "PLAYER_XP_UPDATE" and event ~= "UNIT_AURA" then grinder.TickLevel(event == "PLAYER_LEVEL_UP" and newLevel or nil) end
    if measureEvents[event] then return end
    if event == "PLAYER_REGEN_DISABLED" then
        grinder.HideArrow()
    elseif not InCombatLockdown() then
        refreshSoon()
    end
end)
