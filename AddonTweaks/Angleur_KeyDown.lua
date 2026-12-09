-- Angleur: the One Key cast starts on key down. Angleur binds its key to the Fishing spell, and a spell binding fires
-- on key release. A click binding on Angleur's own secure toy button fires on key down, like its bait and raft steps.
-- Angleur rebinds the key on every action check (about 3 times a second), so the hook swaps the cast bind each time.
local addonName, tweaks = ...

local function CastOnKeyDown()
    if AddonTweaksDB.isAngleurKeyDownOn == false or InCombatLockdown() then return end
    local config = AngleurConfig
    -- Double-click stays as it is: on key down it would cast on the second mouse press.
    if not config or config.chosenMethod ~= "oneKey" or not config.angleurKey then return end
    -- Angleur never changes the bind while the key is held (its "Raft Jump Bug").
    if IsKeyDown(config.angleurKey_Base or config.angleurKey) then return end
    if GetBindingAction(config.angleurKey, true) ~= "SPELL " .. PROFESSIONS_FISHING then return end
    -- Angleur as the owner, so its own ClearOverrideBindings(Angleur) clears this too.
    SetOverrideBindingClick(Angleur, true, config.angleurKey, "Angleur_ToyButton")
    Angleur.toyButton:SetAttribute("macrotext", "/cast " .. PROFESSIONS_FISHING)
end

-- Angleur rebinds the key only when its own check runs, so the switch runs that check at once.
function tweaks.SetAngleurKeyDown(isOn)
    AddonTweaksDB.isAngleurKeyDownOn = isOn
    if Angleur and Angleur_ActionHandler and not InCombatLockdown() then Angleur_ActionHandler(Angleur) end
end

-- OptionalDeps: Angleur loads first, so it is ready when this addon's saved data is.
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, loadedName)
    if loadedName ~= addonName then return end
    self:UnregisterEvent("ADDON_LOADED")
    AddonTweaksDB = AddonTweaksDB or {}
    if not (Angleur and Angleur.toyButton and Angleur_ActionHandler) then return end
    hooksecurefunc("Angleur_ActionHandler", CastOnKeyDown)
end)
