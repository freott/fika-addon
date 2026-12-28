-- "Missing" without a read: auras are secret in a dungeon or raid fight, but the game's aura container still shows one by
-- spell id. A container with an aura group of at most one button that draws nothing is 1 px wide while the aura is absent
-- and as wide as its cell plus 1 px while it is up. A frame from the container's right edge to the cell's right edge is
-- then the whole cell while the aura is absent and zero wide while it is up. Used by the combat reminders and by the buff
-- reminder in a fight. Build and change these out of combat only.

local _, hud = ...

local function spellIDSet(spellIDs)
    local set = {}
    for _, spellID in ipairs(spellIDs) do set[spellID] = true end
    return set
end

-- What the game refuses goes to chat once, and the cell stays out of use.
local function try(cell, label, action, ...)
    local isDone, problem = pcall(action, ...)
    if isDone then return end
    cell.isBroken = true
    print(Fika.Style.Colorize("gold", "Fika HUD:") .. " reminder " .. label .. " failed: " .. tostring(problem))
end

-- Puts a container in the cell and hangs frame on it, so frame has a size only while the aura is absent. unit: "player" for
-- a buff on you, "boss1" for a debuff. isCastByYou: only a buff you cast counts. frame: made with
-- DisableUntrustedLayoutScriptsTemplate, which the game asks of every frame hung on such a container
-- (Blizzard_CustomAuraContainer.lua).
function hud.ShowWhileAuraMissing(frame, cell, key, label, unit, spellIDs, width, height, isCastByYou)
    if not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then C_AddOns.LoadAddOn("Blizzard_AuraContainer") end
    local container = CreateFrame("AuraContainer", nil, cell, "CustomAuraContainerTemplate")
    cell.container, cell.containerKey = container, key
    -- TOPLEFT only: the game sizes the container. Nothing of ours reads it.
    container:SetPoint("TOPLEFT", cell, "TOPLEFT")
    container:SetUnit(unit)
    local filter = unit ~= "player" and "HARMFUL" or isCastByYou and "HELPFUL|PLAYER" or "HELPFUL"
    try(cell, label, container.AddAuraGroup, container, key, filter, {
        candidateFilters = { includeSpellIDs = spellIDSet(spellIDs) },
        maxFrameCount = 1,
        layout = { elementWidth = width + 1, elementHeight = height },
        initializeFrame = function(button)
            pcall(button.SetMouseClickEnabled, button, false)
            pcall(button.SetMouseMotionEnabled, button, false)
        end,
    })
    if cell.isBroken then return end
    frame:SetClipsChildren(true)
    try(cell, label, function()
        frame:SetPoint("TOPLEFT", container, "TOPRIGHT", -1, 0)
        frame:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT")
    end)
end

-- These do nothing for a cell without a container or a broken one.
local function change(cell, methodName, value)
    if cell.container and not cell.isBroken then pcall(cell.container[methodName], cell.container, cell.containerKey, value) end
end

function hud.SetAuraContainerOn(cell, isOn) change(cell, "SetAuraGroupEnabled", isOn) end
function hud.SetAuraContainerSpells(cell, spellIDs) change(cell, "SetAuraGroupCandidateFilters", { includeSpellIDs = spellIDSet(spellIDs) }) end
function hud.SetAuraContainerSize(cell, width, height) change(cell, "SetAuraGroupLayout", { elementWidth = width + 1, elementHeight = height }) end
