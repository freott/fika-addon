-- Hides the game's "You have unspent Talent points." bubble at the talent button. The button keeps its glow.
-- It turns see-through and lets clicks pass: closing it from an addon would taint the game's micro buttons.
local _, qol = ...

-- The game reuses one frame for many help bubbles, so every shown bubble gets its state again.
function qol.UpdateTalentBubble()
    for bubble in HelpTip.framePool:EnumerateActive() do
        local isHidden = FikaQoLDB.isTalentBubbleHidden and bubble.info ~= nil and bubble.info.text == TALENT_MICRO_BUTTON_UNSPENT_TALENTS
        bubble:SetAlpha(isHidden and 0 or 1)
        bubble:EnableMouse(not isHidden)
        bubble.CloseButton:EnableMouse(not isHidden)
    end
end
