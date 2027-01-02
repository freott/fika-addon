-- The player's votes on camps, from -5 to 5 for each, the same for every character. They sort the list of other camps, and a
-- camp voted down is never picked by itself (Options.lua).
local _, grinder = ...
local Style = Fika.Style
local MOST_VOTES, BUTTON_SIZE, COUNT_WIDTH = 5, 22, 24

function grinder.VotesOf(camp) return grinder.settings.votes[camp.name] or 0 end

-- direction: 1 or -1. A vote the other way takes one back.
function grinder.Vote(camp, direction)
    local votes = math.max(-MOST_VOTES, math.min(MOST_VOTES, grinder.VotesOf(camp) + direction))
    grinder.settings.votes[camp.name] = votes ~= 0 and votes or nil
end

function grinder.VotesText(votes) return votes > 0 and "+" .. votes or tostring(votes) end

-- Thumb up, the votes, thumb down. onVote runs after a click. Fill(camp) shows the votes of a camp.
function grinder.CreateVoteButtons(parent, onVote)
    local votes = CreateFrame("Frame", nil, parent)
    votes:SetSize(2 * BUTTON_SIZE + COUNT_WIDTH, BUTTON_SIZE)
    votes.count = Style.Text(votes, Style.size.caption, "textDim", true)
    votes.count:SetPoint("CENTER")
    local function createButton(direction, litColor, tooltip)
        local button
        button = Style.GlyphButton(votes, "thumb", function()
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            grinder.Vote(votes.camp, direction)
            votes:Fill(votes.camp)
            onVote()
        end)
        button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
        -- Off at 5 votes, it still tells when the mouse leaves.
        button:SetMotionScriptsWhileDisabled(true)
        button.glyph:SetRotation(direction == 1 and 0 or math.pi)
        function button:Paint()
            local count = grinder.VotesOf(votes.camp) * direction
            self:SetEnabled(count < MOST_VOTES)
            Style.SetGlyph(self.glyph, "thumb", count > 0 and litColor or "textDim")
        end
        button:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tooltip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        button:HookScript("OnLeave", function(self)
            self:Paint()
            GameTooltip:Hide()
        end)
        return button
    end
    votes.upButton = createButton(1, "green", "Good camp: one vote up, 5 at most. The best ones are first in the list.")
    votes.upButton:SetPoint("LEFT")
    votes.downButton = createButton(-1, "redHi", "Bad camp: one vote down, 5 at most. Below 0 the guide does not send you here by itself.")
    votes.downButton:SetPoint("RIGHT")
    function votes:Fill(camp)
        self.camp = camp
        local count = grinder.VotesOf(camp)
        self.count:SetText(grinder.VotesText(count))
        Style.SetTextColor(self.count, count > 0 and "green" or count < 0 and "redHi" or "textDim")
        self.upButton:Paint()
        self.downButton:Paint()
    end
    return votes
end
