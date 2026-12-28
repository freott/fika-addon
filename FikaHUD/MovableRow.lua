-- A row the player can move and size (FikaHUDDB[positionKey], FikaHUDDB[sizeKey]), the same for every character. No secure
-- frame of its own, so it can show and hide in a fight, and clicks go through it. Move mode is out of combat only;
-- combat start ends it.

local _, hud = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ACCENT = Fika.Style.color.gold

-- options: frameName, label, positionKey, sizeKey, minSize, maxSize, defaultSize, layoutContent(size) lays the row out and
-- returns its width and height, anchor(frame) gives the place it has without a saved one, onStopMoving() runs when Move
-- ends. Returns the frame with ApplyLook, Move, StopMoving, ResetPosition, SetRowSize and isMoving.
function hud.CreateMovableRow(options)
    local frame = CreateFrame("Frame", options.frameName, UIParent, "BackdropTemplate")
    frame:SetSize(1, 1)
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)
    frame:Hide()
    local moveHint, doneButton
    frame.isMoving = false

    -- Size and place, from the saved settings: centered where the player put it, else the default anchor.
    function frame.ApplyLook()
        frame:SetSize(options.layoutContent(FikaHUDDB and FikaHUDDB[options.sizeKey] or options.defaultSize))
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
        options.onStopMoving()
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
            print(Fika.Style.Colorize("gold", "Fika HUD:") .. " Move the " .. options.label:lower() .. " after combat.")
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

    function frame.SetRowSize(size)
        FikaHUDDB[options.sizeKey] = math.max(options.minSize, math.min(options.maxSize, math.floor(size + 0.5)))
        frame.ApplyLook()
    end

    return frame
end
