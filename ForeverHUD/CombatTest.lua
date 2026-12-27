-- /fhud test: a one-off test for combat reminders, run by the player in a raid or dungeon. Not a feature.
-- It shows Windfury Totem, Grace of Air, Strength of Earth and Sunder Armor (on your target) with the game's own aura
-- container: the client shows an icon while the aura is on, also in combat when addons cannot read auras. Under each
-- icon sits our gray "missing" copy, so a missing aura shows gray. Out of combat the command also prints the totem
-- buffs on you with their spell ids. Nothing is built or listened to until the command runs.

local _, hud = ...

local CELL = 40
-- Aura spell ids on the player, every rank, from the game files (build 70959, the totem spell's linked aura).
local tests = {
    { label = "Windfury", unit = "player", filter = "HELPFUL", iconSpellID = 10614, spellIDs = { 8515, 10609, 10612 } },
    { label = "Grace of Air", unit = "player", filter = "HELPFUL", iconSpellID = 25359, spellIDs = { 8836, 10626, 25360 } },
    { label = "Strength of Earth", unit = "player", filter = "HELPFUL", iconSpellID = 25361,
        spellIDs = { 8076, 8162, 8163, 10441, 25362 } },
    { label = "Sunder x5", unit = "target", filter = "HARMFUL", iconSpellID = 11597,
        spellIDs = { 7386, 7405, 8380, 11596, 11597 }, isStacks = true },
}
local totemNames = { "Windfury", "Grace of Air", "Strength of Earth", "Stoneskin", "Mana Spring", "Healing Stream",
    "Resistance", "Windwall", "Flametongue", "Totem" }

local row, targetContainers

local function say(text)
    print(hud.Style.Colorize("gold", "Fika HUD test:") .. " " .. text)
end

-- Out of combat: every buff on you whose name looks like a totem buff, with its spell id and secrecy level.
local function printTotemBuffs()
    if InCombatLockdown() then return end
    local found = 0
    for index = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", index, "HELPFUL")
        if not aura then break end
        local name, spellID = aura.name, aura.spellId
        if issecretvalue and (issecretvalue(name) or issecretvalue(spellID)) then
            say("buff " .. index .. " is secret")
        else
            for _, part in ipairs(totemNames) do
                if name and name:find(part, 1, true) then
                    local secrecy = C_Secrets and C_Secrets.GetSpellAuraSecrecy and C_Secrets.GetSpellAuraSecrecy(spellID)
                    say(name .. " = " .. tostring(spellID) .. ", secrecy " .. tostring(secrecy))
                    found = found + 1
                    break
                end
            end
        end
    end
    if found == 0 then say("no totem buff on you right now.") end
    if C_Secrets and C_Secrets.GetSpellAuraSecrecy then
        local parts = {}
        for _, spellID in ipairs({ 10612, 25360, 25362, 11597 }) do
            parts[#parts + 1] = spellID .. "=" .. tostring(C_Secrets.GetSpellAuraSecrecy(spellID))
        end
        say("secrecy " .. table.concat(parts, ", "))
    end
end

local function iconOf(spellID)
    return C_Spell.GetSpellTexture(spellID) or 134400
end

local function build()
    if not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then C_AddOns.LoadAddOn("Blizzard_AuraContainer") end
    row = CreateFrame("Frame", "ForeverHUDCombatTest", UIParent)
    row:SetSize(#tests * (CELL + 12), CELL + 22)
    row:SetPoint("TOP", UIParent, "TOP", 0, -160)
    targetContainers = {}
    for index, test in ipairs(tests) do
        local cell = CreateFrame("Frame", nil, row)
        cell:SetSize(CELL, CELL)
        cell:SetPoint("TOPLEFT", (index - 1) * (CELL + 12) + 6, 0)
        -- Ours, under the client's icon: gray icon with an amber edge, seen only while the aura is missing.
        local missing = cell:CreateTexture(nil, "ARTWORK")
        missing:SetPoint("TOPLEFT", 2, -2)
        missing:SetPoint("BOTTOMRIGHT", -2, 2)
        missing:SetTexture(iconOf(test.iconSpellID))
        missing:SetDesaturated(true)
        local edge = cell:CreateTexture(nil, "BORDER")
        edge:SetAllPoints()
        edge:SetColorTexture(0.95, 0.76, 0.31, 1)
        local label = cell:CreateFontString(nil, "OVERLAY")
        label:SetFont(hud.fontFile, 12, "OUTLINE")
        label:SetPoint("TOP", cell, "BOTTOM", 0, -3)
        label:SetText(test.label)

        local container = CreateFrame("AuraContainer", nil, cell, "CustomAuraContainerTemplate")
        container:SetPoint("CENTER")
        container:SetSize(1, 1)
        container:SetFrameLevel(cell:GetFrameLevel() + 5)
        local include = {}
        for _, spellID in ipairs(test.spellIDs) do include[spellID] = true end
        local ok, err = pcall(container.AddAuraSlot, container, "aura", test.filter, {
            candidateFilters = { includeSpellIDs = include },
            initializeFrame = function(button)
                button:SetAllPoints(cell)
                if button.SetMouseClickEnabled then button:SetMouseClickEnabled(false) end
                if button.SetMouseMotionEnabled then button:SetMouseMotionEnabled(false) end
                local icon = button:CreateTexture(nil, "ARTWORK")
                icon:SetAllPoints(button)
                button:SetIcon(icon)
                if test.isStacks then
                    -- The count the client writes, and a green bar along the foot only at 5 stacks.
                    local count = button:CreateFontString(nil, "OVERLAY")
                    count:SetFont(hud.fontFile, 18, "OUTLINE")
                    count:SetPoint("BOTTOMRIGHT", -2, 2)
                    button:SetApplicationCount(count)
                    local bar = CreateFrame("StatusBar", nil, button)
                    bar:SetPoint("BOTTOMLEFT", 0, -6)
                    bar:SetPoint("BOTTOMRIGHT", 0, -6)
                    bar:SetHeight(4)
                    -- A plain texture, not the fill: the client shows the bar only at 5 or more, and a 5 to 5 range may draw no fill.
                    local green = bar:CreateTexture(nil, "BACKGROUND")
                    green:SetAllPoints()
                    green:SetColorTexture(0.3, 0.85, 0.4, 1)
                    button:SetApplicationBar(bar, { minApplications = 5, maxApplications = 5 })
                end
            end,
        })
        if not ok then say(test.label .. " failed: " .. tostring(err)) end
        local isSet, setError = pcall(function()
            container:SetUnit(test.unit)
            container:UpdateAllAuras()
        end)
        if not isSet then say(test.label .. " failed: " .. tostring(setError)) end
        if test.unit == "target" then targetContainers[#targetContainers + 1] = container end
    end
    -- The container does not follow a new target by itself.
    row:SetScript("OnEvent", function()
        for _, container in ipairs(targetContainers) do pcall(container.UpdateAllAuras, container) end
    end)
end

local function toggle()
    if not row then
        if InCombatLockdown() then say("start it out of combat.") return end
        build()
    elseif row:IsShown() then
        row:Hide()
        row:UnregisterEvent("PLAYER_TARGET_CHANGED")
        say("off.")
        return
    end
    row:Show()
    row:RegisterEvent("PLAYER_TARGET_CHANGED")
    say("on. Gray with an amber edge = missing. Type /fhud test again to hide it.")
    printTotemBuffs()
end

if SlashCmdList then
    SLASH_FOREVERHUDTEST1 = "/fhud"
    SlashCmdList.FOREVERHUDTEST = function(message)
        if (message or ""):lower():match("^%s*test") then toggle() else say("type /fhud test") end
    end
end
