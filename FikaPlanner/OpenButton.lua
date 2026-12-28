-- The planner's book icon in the title bar of the profession window, the AH, a vendor and a trainer, left of their
-- close button. It opens the planner like that window does by itself, or closes it when it shows. At the profession
-- window and a trainer it shows only for a profession with a route.

local _, Planner = ...
local Style = Planner.Style
-- Per source of Planner.OpenWith: the button.
local openButtons = {}

-- The window of source just opened. professionName: the profession it is on (a function), the button opens the
-- planner on it and shows only when there is one.
function Planner.ShowOpenButton(source, frame, professionName)
	if not frame then return end
	if not openButtons[source] then
		local button = CreateFrame("Button", nil, frame)
		button:SetSize(20, 20)
		local closeButton = frame.CloseButton or (frame:GetName() and _G[frame:GetName() .. "CloseButton"])
		-- The profession window has a maximize button left of its close button.
		local rightNeighbor = frame.MaximizeMinimize or closeButton
		if rightNeighbor then
			button:SetPoint("RIGHT", rightNeighbor, "LEFT", -4, 0)
		else
			button:SetPoint("TOPRIGHT", -32, -4)
		end
		-- Over the window's border frame, which covers the title bar.
		button:SetFrameLevel((rightNeighbor or frame):GetFrameLevel() + 1)
		local icon = button:CreateTexture(nil, "ARTWORK")
		icon:SetTexture(Style.appIcon)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icon:SetAllPoints()
		button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		button:SetScript("OnClick", function()
			if InCombatLockdown() then return end
			-- Open on another Fika page counts too.
			if (ForeverPlannerFrame and ForeverPlannerFrame:IsShown()) or Planner.IsMiniShown() then
				Planner.CloseWindow()
				Planner.HideMini()
			else
				Planner.OpenWith(source, frame, professionName and professionName())
			end
		end)
		Style.SetTooltip(button, function() return "Fika Planner" end)
		openButtons[source] = button
	end
	openButtons[source]:SetShown(professionName == nil or professionName() ~= nil)
end
