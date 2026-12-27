-- Hide the game's "You have unspent Talent points." bubble at the talent button. The button keeps its glow.
-- It turns see-through and lets clicks pass: closing it from an addon would taint the game's micro buttons.
-- The game reuses one frame for many help bubbles, so every shown bubble gets its state again.
hooksecurefunc(HelpTip, "Show", function(helpTip)
    for bubble in helpTip.framePool:EnumerateActive() do
        local isTalentBubble = bubble.info ~= nil and bubble.info.text == TALENT_MICRO_BUTTON_UNSPENT_TALENTS
        bubble:SetAlpha(isTalentBubble and 0 or 1)
        bubble:EnableMouse(not isTalentBubble)
        bubble.CloseButton:EnableMouse(not isTalentBubble)
    end
end)
