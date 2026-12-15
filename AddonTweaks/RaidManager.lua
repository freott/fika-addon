-- Hide the game's Raid Manager, the panel at the left screen edge in a group.
-- Under a hidden parent it stays out of sight when the game shows it again on a roster change.
-- The panel has no secure buttons in the Forever UI source, so this is safe in combat too.
local _, tweaks = ...

if not CompactRaidFrameManager then return end

tweaks.raidManagerParent = CreateFrame("Frame")
tweaks.raidManagerParent:Hide()
CompactRaidFrameManager:SetParent(tweaks.raidManagerParent)
