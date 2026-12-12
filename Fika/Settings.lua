-- Options > AddOns > Fika: only the Open Fika button. Every setting of the Fika addons lives in the Fika window.
local _, fika = ...
local Style = fika.Style

local panel = CreateFrame("Frame")
panel:Hide()
local title = Style.Text(panel, Style.size.heading, "title", true)
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("Fika")
local openButton = Style.Button(panel, "Open Fika", "flat", function()
    if SettingsPanel then HideUIPanel(SettingsPanel) end
    fika.OpenWindow()
end, nil, 40)
openButton:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -16)
-- The label was measured at load, before the saved font was set.
panel:SetScript("OnShow", function() openButton:SetLabel("Open Fika") end)

fika.settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, "Fika")
Settings.RegisterAddOnCategory(fika.settingsCategory)
