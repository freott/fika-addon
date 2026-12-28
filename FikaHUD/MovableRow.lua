-- A row the player can place and size (FikaHUDDB[positionKey], FikaHUDDB[sizeKey]), the same for every character. No secure
-- frame of its own, so it can show and hide in a fight, and clicks go through it. Its place is set in Fika's edit mode.

local _, hud = ...

-- The place of a part of the HUD: its center in UIParent units.
function hud.CenterOf(frame)
    local x, y = frame:GetCenter()
    return { x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
end

-- options: frameName, pageName (its page in the Fika window, also its name in edit mode), positionKey, sizeKey, minSize,
-- maxSize, defaultSize, layoutContent(size) lays the row out and returns its width and height, anchor(frame) gives the
-- place it has without a saved one, isOn(), isFighting(): the row may hang on the game's aura frames, which may refuse a
-- move in a fight, so a new place or size is then only saved and onFightChange() runs. previewIcons(size): see
-- Fika.RegisterMovable. Returns the frame with ApplyLook, StopEditing, SetRowSize and isEditing.
function hud.CreateMovableRow(options)
    local frame = CreateFrame("Frame", options.frameName, UIParent)
    frame:SetSize(1, 1)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)
    frame:Hide()
    frame.isEditing = false

    local function rowSize() return FikaHUDDB and FikaHUDDB[options.sizeKey] or options.defaultSize end

    -- Size and place, from the saved settings: centered where the player put it, else the default anchor.
    function frame.ApplyLook()
        frame:SetSize(options.layoutContent(rowSize()))
        local position = FikaHUDDB and FikaHUDDB[options.positionKey]
        frame:ClearAllPoints()
        if position then
            frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", position.x, position.y)
        else
            options.anchor(frame)
        end
        Fika.RefreshEditMode()
    end

    local function applyChange()
        if options.isFighting() then options.onFightChange() else frame.ApplyLook() end
    end

    function frame.StopEditing()
        if not frame.isEditing then return end
        frame.isEditing = false
        frame:Hide()
        frame.ApplyLook()
    end

    function frame.SetRowSize(size)
        FikaHUDDB[options.sizeKey] = math.max(options.minSize, math.min(options.maxSize, math.floor(size + 0.5)))
        applyChange()
    end

    Fika.RegisterMovable({
        name = options.pageName, folder = "FikaHUD", pageName = options.pageName, isOn = options.isOn,
        readPlace = function() return FikaHUDDB[options.positionKey] end,
        writePlace = function(place)
            FikaHUDDB[options.positionKey] = place
            applyChange()
        end,
        placeOf = hud.CenterOf,
        startEditing = function()
            frame.isEditing = true
            frame.ApplyLook()
            frame:Show()
            return frame
        end,
        stopEditing = frame.StopEditing,
        previewIcons = function() return options.previewIcons(rowSize()) end,
    })

    return frame
end
