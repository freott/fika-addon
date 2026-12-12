-- A plain text that shows in combat ("Pet is idle", "Aspect missing"): no secure frame, so it can show and hide in a
-- fight, and clicks go through it. Each can be moved and sized (ForeverHUDDB[positionKey], ForeverHUDDB[sizeKey]), the
-- same for every character. Move mode is out of combat only; combat start ends it.

local _, hud = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = hud.Style.color.gold
local AMBER = { 0.95, 0.76, 0.31 }
hud.combatTextMinSize, hud.combatTextMaxSize, hud.combatTextDefaultSize = 14, 64, 18

-- options: frameName, label (the text), positionKey, sizeKey, anchor (function(frame) for the place it has without
-- a saved one). Returns the frame with ApplyLook, Move, StopMoving, ResetPosition and SetTextSize.
function hud.CreateCombatText(options)
    local frame = CreateFrame("Frame", options.frameName, UIParent, "BackdropTemplate")
    frame:SetSize(1, 1)
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)
    frame:Hide()
    local text = frame:CreateFontString(nil, "OVERLAY")
    -- A font before any text: the game refuses text on a font string without one. The saved size comes at login.
    text:SetFont(hud.fontFile, hud.combatTextDefaultSize, "OUTLINE")
    text:SetTextColor(AMBER[1], AMBER[2], AMBER[3])
    text:SetPoint("CENTER")
    text:SetText(options.label)
    local isMoving, moveHint, doneButton = false, nil, nil

    -- Size and place, from the saved settings: centered where the player put it, else the default anchor.
    function frame.ApplyLook()
        local size = (ForeverHUDDB and ForeverHUDDB[options.sizeKey]) or hud.combatTextDefaultSize
        text:SetFont(hud.fontFile, size, "OUTLINE")
        frame:SetSize(text:GetStringWidth() + 24, size + 16)
        local position = ForeverHUDDB and ForeverHUDDB[options.positionKey]
        frame:ClearAllPoints()
        if position then
            frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", position.x, position.y)
        else
            options.anchor(frame)
        end
    end

    function frame.StopMoving()
        if not isMoving then return end
        isMoving = false
        frame:EnableMouse(false)
        frame:SetBackdrop(nil)
        moveHint:Hide()
        doneButton:Hide()
        frame:Hide()
    end

    local function createMoveParts()
        moveHint = frame:CreateFontString(nil, "OVERLAY")
        moveHint:SetFont(hud.fontFile, 14, "")
        moveHint:SetTextColor(1, 1, 1)
        moveHint:SetPoint("TOP", frame, "BOTTOM", 0, -6)
        moveHint:SetText("Drag to move")
        doneButton = CreateFrame("Button", nil, frame, "BackdropTemplate")
        doneButton:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        doneButton:SetBackdropColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        doneButton:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        doneButton:SetHighlightTexture(WHITE)
        doneButton:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
        doneButton.text = doneButton:CreateFontString(nil, "OVERLAY")
        doneButton.text:SetFont(hud.fontFile, 14, "")
        doneButton.text:SetTextColor(0.05, 0.05, 0.05)
        doneButton.text:SetPoint("CENTER")
        doneButton.text:SetText("Done")
        doneButton:SetSize(doneButton.text:GetStringWidth() + 24, 28)
        doneButton:SetPoint("TOP", moveHint, "BOTTOM", 0, -6)
        doneButton:SetScript("OnClick", frame.StopMoving)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", function()
            frame:StopMovingOrSizing()
            local x, y = frame:GetCenter()
            ForeverHUDDB[options.positionKey] = { x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
            frame.ApplyLook()
        end)
    end

    function frame.Move()
        if InCombatLockdown() then
            print(hud.Style.Colorize("gold", "Fika HUD:") .. " Move the " .. options.label .. " text after combat.")
            return
        end
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        if not moveHint then createMoveParts() end
        isMoving = true
        frame.ApplyLook()
        frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        frame:SetBackdropColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.10)
        frame:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        frame:EnableMouse(true)
        moveHint:Show()
        doneButton:Show()
        frame:Show()
    end

    function frame.ResetPosition()
        ForeverHUDDB[options.positionKey] = nil
        frame.ApplyLook()
    end

    function frame.SetTextSize(size)
        ForeverHUDDB[options.sizeKey] = math.max(hud.combatTextMinSize, math.min(hud.combatTextMaxSize, math.floor(size + 0.5)))
        frame.ApplyLook()
    end

    return frame
end
