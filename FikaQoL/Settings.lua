-- The Game UI page in the Fika window: a check box per change, saved for every character.
local _, qol = ...
local Style = Fika.Style

Fika.RegisterPage("FikaQoL", "Game UI", Style.SettingsPage("Game UI", function(page)
    local content = page.content
    local card = Style.SettingsSection(content, nil, "wide", true)
    local raidManager = card:Add(Style.CheckRow(content, "Hide the Raid Manager", function(isChecked)
        FikaQoLDB.isRaidManagerHidden = isChecked
        qol.UpdateRaidManager()
    end, "The panel at the left screen edge in a group, with ready check and markers. Your raid frames stay. In combat it changes when the fight ends."))
    local talentBubble = card:Add(Style.CheckRow(content, "Hide the unspent talent points bubble", function(isChecked)
        FikaQoLDB.isTalentBubbleHidden = isChecked
        qol.UpdateTalentBubble()
    end, "The talent button still glows."))
    local sections = { card }
    page.area:HookScript("OnSizeChanged", function() Style.LayoutSettings(page, sections) end)
    function page:Render()
        raidManager:SetChecked(FikaQoLDB.isRaidManagerHidden)
        talentBubble:SetChecked(FikaQoLDB.isTalentBubbleHidden)
        Style.LayoutSettings(self, sections)
    end
end))
