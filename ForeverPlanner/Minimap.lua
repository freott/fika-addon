-- A small minimap button that opens the window. Drag it along the minimap edge. /fp minimap or the
-- addon settings hide or show it. Own code, no library. A green count on it says how many craft cooldowns are ready.

local _, Planner = ...
local Style = Planner.Style
local minimapButton
-- "Ready: Kara Dunn, Transmute" per ready cooldown, for the count and the tooltip.
local readyLines = {}

local function placeOnMinimapEdge()
	local angle = math.rad(ForeverPlannerDB.settings.minimapAngle or 225)
	local radius = Minimap:GetWidth() / 2 + 5
	minimapButton:ClearAllPoints()
	minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function followCursor()
	local minimapX, minimapY = Minimap:GetCenter()
	local cursorX, cursorY = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	ForeverPlannerDB.settings.minimapAngle = math.deg(math.atan2(cursorY / scale - minimapY, cursorX / scale - minimapX))
	placeOnMinimapEdge()
end

function Planner.CreateMinimapButton()
	minimapButton = CreateFrame("Button", "ForeverPlannerMinimapButton", Minimap)
	minimapButton:SetSize(31, 31)
	minimapButton:SetFrameStrata("MEDIUM")
	minimapButton:SetFrameLevel(8)
	minimapButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local background = minimapButton:CreateTexture(nil, "BACKGROUND")
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetSize(20, 20)
	background:SetPoint("TOPLEFT", 7, -5)
	local icon = minimapButton:CreateTexture(nil, "ARTWORK")
	icon:SetTexture("Interface\\Icons\\INV_Misc_Book_11")
	icon:SetSize(17, 17)
	icon:SetPoint("TOPLEFT", 7, -6)
	local border = minimapButton:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT")

	minimapButton:RegisterForClicks("LeftButtonUp")
	minimapButton:RegisterForDrag("LeftButton")
	minimapButton:SetScript("OnClick", function()
		if #readyLines > 0 then Planner.ToggleCharacters() else Planner.ToggleWindow() end
	end)
	minimapButton:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", followCursor) end)
	minimapButton:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	minimapButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("Fika Planner")
		for _, line in ipairs(readyLines) do GameTooltip:AddLine(line, Style.color.green[1], Style.color.green[2], Style.color.green[3]) end
		if #readyLines > 0 then GameTooltip:AddLine("Click: open Characters", 1, 1, 1) end
		Style.ShowTooltip()
	end)
	minimapButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
	minimapButton.badge = CreateFrame("Frame", nil, minimapButton)
	minimapButton.badge:SetHeight(20)
	minimapButton.badge:SetPoint("CENTER", minimapButton, "TOPRIGHT", -6, -6)
	Style.Pill(minimapButton.badge, 20, "green", 1, "OVERLAY")
	minimapButton.badge.label = Style.Text(minimapButton.badge, Style.size.caption, "ink", true)
	minimapButton.badge.label:SetFontObject(Style.FontObject(Style.size.caption, true))
	minimapButton.badge.label:SetPoint("CENTER")
	minimapButton.badge:Hide()
	placeOnMinimapEdge()
	minimapButton:SetShown(not ForeverPlannerDB.settings.isMinimapButtonHidden)
	Planner.ShowReadyOnMinimap(readyLines)
end

function Planner.ShowReadyOnMinimap(lines)
	readyLines = lines
	if not minimapButton then return end
	minimapButton.badge:SetShown(#lines > 0)
	minimapButton.badge.label:SetText(#lines)
	minimapButton.badge:SetWidth(math.max(20, minimapButton.badge.label:GetStringWidth() + 12))
end

function Planner.SetMinimapButtonHidden(isHidden)
	ForeverPlannerDB.settings.isMinimapButtonHidden = isHidden
	minimapButton:SetShown(not isHidden)
	Planner.Print(isHidden and "minimap button hidden. Type /fp minimap to show it again." or "minimap button shown.")
end
