-- A plain text that shows in combat ("Aspect missing"): no secure frame, so it can show and hide in a
-- fight, and clicks go through it. Each can be moved and sized (FikaHUDDB[positionKey], FikaHUDDB[sizeKey]), the
-- same for every character. Move mode is out of combat only; combat start ends it.

local _, hud = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = Fika.Style.color.gold
local AMBER = { 0.95, 0.76, 0.31 }
hud.combatTextMinSize, hud.combatTextMaxSize, hud.combatTextDefaultSize = 14, 64, 18

-- options: frameName, label (the text), positionKey, sizeKey, anchor (function(frame) for the place it has without
-- a saved one). For a frame with content of its own instead of the text: layoutContent(size) lays it out and returns its
-- width and height, onStopMoving() runs when Move ends, and minSize, maxSize and defaultSize. Returns the frame with
-- ApplyLook, Move, StopMoving, ResetPosition, SetTextSize and isMoving.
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
    text:SetShown(options.layoutContent == nil)
    local minSize, maxSize = options.minSize or hud.combatTextMinSize, options.maxSize or hud.combatTextMaxSize
    local defaultSize = options.defaultSize or hud.combatTextDefaultSize
    local moveHint, doneButton
    frame.isMoving = false

    -- Size and place, from the saved settings: centered where the player put it, else the default anchor.
    function frame.ApplyLook()
        local size = (FikaHUDDB and FikaHUDDB[options.sizeKey]) or defaultSize
        if options.layoutContent then
            frame:SetSize(options.layoutContent(size))
        else
            text:SetFont(hud.fontFile, size, "OUTLINE")
            frame:SetSize(text:GetStringWidth() + 24, size + 16)
        end
        local position = FikaHUDDB and FikaHUDDB[options.positionKey]
        frame:ClearAllPoints()
        if position then
            frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", position.x, position.y)
        else
            options.anchor(frame)
        end
    end

    function frame.StopMoving()
        if not frame.isMoving then return end
        frame.isMoving = false
        frame:EnableMouse(false)
        frame:SetBackdrop(nil)
        moveHint:Hide()
        doneButton:Hide()
        frame:Hide()
        if options.onStopMoving then options.onStopMoving() end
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
        doneButton:SetScript("OnClick", function()
            frame.StopMoving()
            if frame.onDone then frame.onDone() end
        end)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", function()
            frame:StopMovingOrSizing()
            local x, y = frame:GetCenter()
            FikaHUDDB[options.positionKey] = { x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
            frame.ApplyLook()
        end)
    end

    -- onDone: runs on Done, not when combat ends Move, the settings page opening again.
    function frame.Move(onDone)
        if InCombatLockdown() then
            print(Fika.Style.Colorize("gold", "Fika HUD:") .. " Move the " .. (options.layoutContent and options.label:lower() or options.label .. " text") .. " after combat.")
            return
        end
        if not moveHint then createMoveParts() end
        frame.onDone = onDone
        frame.isMoving = true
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
        FikaHUDDB[options.positionKey] = nil
        frame.ApplyLook()
    end

    function frame.SetTextSize(size)
        FikaHUDDB[options.sizeKey] = math.max(minSize, math.min(maxSize, math.floor(size + 0.5)))
        frame.ApplyLook()
    end

    return frame
end
