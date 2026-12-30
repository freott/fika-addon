-- LayerSwap: Host stays off. LayerSwap turns it on at every login and for 4 minutes after every swap; this clicks its own
-- Host check box off again. Host turned on by hand stays on until the next login, reload or group you leave.
if not LayerSwap_SwapKey then return end

-- LayerSwap can notice a swap up to 30 s after you leave the host's group, and invites nobody in the 20 s after it.
-- So each check comes less than 20 s after the one before it.
local CHECKS_AFTER_GROUP = { 1, 16, 31 }

local eventFrame = CreateFrame("Frame")
local isStopped = false

local function TurnHostOff()
    if isStopped then return end
    if InCombatLockdown() then
        eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    local hostCheckBox = LayerSwapOptionHost
    if not (hostCheckBox and hostCheckBox.get) then
        print(Fika.Style.Colorize("gold", "Fika Addon Tweaks:") .. " LayerSwap changed. Host is not turned off.")
        isStopped = true
        eventFrame:UnregisterAllEvents()
        return
    end
    if not hostCheckBox.get() then return end
    -- The click flips the box, and the box can still show the state from before the login or the swap.
    hostCheckBox:SetChecked(true)
    hostCheckBox:Click()
end

eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("GROUP_LEFT")
eventFrame:SetScript("OnEvent", function(self, event, isLogin, isReload)
    if event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent(event)
        TurnHostOff()
    elseif event == "GROUP_LEFT" then
        if InCombatLockdown() then
            self:RegisterEvent("PLAYER_REGEN_ENABLED")
            return
        end
        for _, seconds in ipairs(CHECKS_AFTER_GROUP) do C_Timer.After(seconds, TurnHostOff) end
    elseif isLogin or isReload then
        -- LayerSwap turns Host on in its own handler of this event, which can run after this one.
        C_Timer.After(1, TurnHostOff)
    end
end)
