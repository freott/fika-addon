-- The settings page (Options > AddOns > Fika): a row per addon of ours with its switch, and a Reload button while a
-- switch differs from what is loaded. Fika HUD and Fika Tweaks put their own pages under it.
local _, fika = ...
local Style = fika.Style
local PAD = 16

local panel = CreateFrame("Frame")
panel:Hide()

local title = Style.Text(panel, 20, "title")
title:SetPoint("TOPLEFT", PAD, -PAD)
title:SetText("Fika")
local whatsNewButton = Style.Button(panel, "What's new", "outline", function() fika.ToggleWhatsNew() end)
whatsNewButton:SetPoint("TOPRIGHT", -PAD, -PAD + 4)

local function characterName() return UnitName("player") end

-- Installed, on for this character, loaded now.
local function stateOf(folder)
    local name, _, _, _, reason = C_AddOns.GetAddOnInfo(folder)
    if not name or reason == "MISSING" then return nil end
    return C_AddOns.GetAddOnEnableState(folder, characterName()) > 0, C_AddOns.IsAddOnLoaded(folder)
end

local rows = {}
local footer, changeCount, reloadButton, showAtLogin

local function render()
    local changes, y = 0, -PAD - 40 - 8
    for _, row in ipairs(rows) do
        local isOn, isLoaded = stateOf(row.addon.folder)
        row:SetShown(isOn ~= nil)
        if isOn ~= nil then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", PAD, y)
            row:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
            row.switch:SetOn(isOn)
            local isChanged = isOn ~= (isLoaded and true or false)
            row.pending:SetShown(isChanged)
            if isChanged then
                row.pending:Set("amber", isOn and "On after reload" or "Off after reload")
                changes = changes + 1
            end
            -- The about text ends at the chip only while it shows, and wraps on a narrow panel; the row grows with it.
            row.notes:SetPoint("RIGHT", isChanged and row.pending or row.switch, "LEFT", -12, 0)
            row:SetHeight(math.max(60, 12 + 20 + 4 + row.notes:GetStringHeight() + 12))
            y = y - row:GetHeight() - 8
        end
    end
    footer:ClearAllPoints()
    footer:SetPoint("TOPLEFT", PAD, y - 4)
    footer:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
    changeCount:SetText(changes == 1 and "1 change" or changes .. " changes")
    changeCount:SetShown(changes > 0)
    reloadButton:SetShown(changes > 0)
    showAtLogin:SetChecked(FikaDB and FikaDB.showWhatsNewOnUpdate)
    -- The labels were measured at load, before the saved font was set.
    whatsNewButton:SetLabel("What's new")
    reloadButton:SetLabel("Reload")
end
fika.RefreshSettingsPage = function() if panel:IsShown() then render() end end

-- Turns an addon on or off for every character. It loads or unloads at the next /reload.
local function setAddonOn(folder, isOn)
    if isOn then C_AddOns.EnableAddOn(folder) else C_AddOns.DisableAddOn(folder) end
    render()
end

for _, addon in ipairs(fika.addons) do
    local row = Style.Card(panel)
    row:SetHeight(60)
    row.addon = addon
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(36, 36)
    icon:SetPoint("LEFT", 12, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetTexture(C_AddOns.GetAddOnMetadata(addon.folder, "IconTexture") or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.switch = Style.Switch(row, function(isOn) setAddonOn(addon.folder, isOn) end, "large")
    row.switch:SetPoint("RIGHT", -12, 0)
    row.pending = Style.Chip(row, nil, 20)
    row.pending:SetPoint("RIGHT", row.switch, "LEFT", -12, 0)
    local name = Style.Text(row, 16, "text")
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, 2)
    name:SetText(addon.name)
    local version = Style.Text(row, 14, "faint")
    version:SetPoint("LEFT", name, "RIGHT", 8, 0)
    version:SetText(C_AddOns.GetAddOnMetadata(addon.folder, "Version") or "")
    local notes = Style.Text(row, 16, "textDim")
    notes:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
    notes:SetPoint("RIGHT", row.pending, "LEFT", -12, 0)
    Style.Wrap(notes, nil, 0):SetNonSpaceWrap(true)
    notes:SetText(addon.about)
    row.notes = notes
    rows[#rows + 1] = row
end

footer = CreateFrame("Frame", nil, panel)
footer:SetHeight(40)
showAtLogin = Style.Checkbox(footer, function(isChecked) fika.SetShowWhatsNewOnUpdate(isChecked) end)
showAtLogin:SetPoint("LEFT", 0, 0)
local showAtLoginLabel = Style.Text(footer, 16, "text")
showAtLoginLabel:SetPoint("LEFT", showAtLogin, "RIGHT", 10, 0)
showAtLoginLabel:SetText("Show what's new after an update")
reloadButton = Style.Button(footer, "Reload", "flat", function() ReloadUI() end, nil, 40)
reloadButton:SetPoint("RIGHT")
changeCount = Style.Text(footer, 14, "textDim")
changeCount:SetPoint("RIGHT", reloadButton, "LEFT", -12, 0)

panel:SetScript("OnShow", render)

fika.settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, "Fika")
Settings.RegisterAddOnCategory(fika.settingsCategory)

function fika.OpenSettings()
    Settings.OpenToCategory(fika.settingsCategory:GetID())
end
