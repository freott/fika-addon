-- Hides the game's Raid Manager, the panel at the left screen edge in a group.
-- Under a hidden parent it stays out of sight when the game shows it again on a roster change.
local _, qol = ...
-- A child of UIParent, so it has its scale: the game's party and raid frames are anchored to the panel and stay in place.
local hiddenParent = CreateFrame("Frame", nil, UIParent)
hiddenParent:Hide()

-- Those secure frames protect the panel in combat, so a click in a fight waits for its end.
function qol.UpdateRaidManager()
    if InCombatLockdown() then
        hiddenParent:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    hiddenParent:UnregisterEvent("PLAYER_REGEN_ENABLED")
    CompactRaidFrameManager:SetParent(FikaQoLDB.isRaidManagerHidden and hiddenParent or UIParent)
end
hiddenParent:SetScript("OnEvent", qol.UpdateRaidManager)
qol.raidManagerParent = hiddenParent
