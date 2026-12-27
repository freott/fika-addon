-- Fika QoL: small changes to the game's own UI, each with a check box on the Game UI page (Settings.lua). At login the
-- saved choices are read and applied.
local _, qol = ...

qol.loginFrame = CreateFrame("Frame")
qol.loginFrame:RegisterEvent("PLAYER_LOGIN")
qol.loginFrame:SetScript("OnEvent", function()
    FikaQoLDB = FikaQoLDB or {}
    -- Every change is on by default, also one that is new to an old save.
    for _, key in ipairs({ "isRaidManagerHidden", "isTalentBubbleHidden" }) do
        if FikaQoLDB[key] == nil then FikaQoLDB[key] = true end
    end
    hooksecurefunc(HelpTip, "Show", qol.UpdateTalentBubble)
    qol.UpdateRaidManager()
end)
