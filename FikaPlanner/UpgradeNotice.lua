-- "Upgrade sims out of date": a notice when you equip gear the wowsims results (UpgradeSims.lua) did not have, once per
-- item, and the amber dot on the Gear tab until the next run. Nothing shows in combat.

local _, Planner = ...
local Style = Planner.Style
local notice
-- The logged-in character, for Planner.SimChanges.
local ownPlan = {}

local function createNotice()
	notice = CreateFrame("Frame", "ForeverPlannerUpgradeNotice", UIParent)
	notice:SetFrameStrata("DIALOG")
	notice:SetSize(Style.noticeWidth, 176)
	Style.MakeMovable(notice, Planner.SaveNoticeSpot)
	notice:Hide()
	Style.Notice(notice)
	local title = Style.Text(notice, Style.size.body, "title", true)
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText("Upgrade sims out of date")
	Style.GlyphButton(notice, "close", function() notice:Hide() end):SetPoint("TOPRIGHT", -8, -8)
	local card = Style.Card(notice)
	card:SetPoint("TOPLEFT", 16, -48)
	card:SetPoint("TOPRIGHT", -16, -48)
	card:SetHeight(64)
	notice.icon = Style.Icon(card, 36)
	notice.icon:SetPoint("LEFT", 12, 0)
	notice.icon:EnableMouse(true)
	notice.icon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.itemID)
		GameTooltip:Show()
	end)
	notice.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(notice.icon)
	notice.name = Style.Wrap(Style.Text(card, Style.size.body), 2)
	notice.name:SetPoint("LEFT", 60, 0)
	notice.name:SetWidth(Style.noticeWidth - 32 - 60 - 12)
	local button = Style.Button(notice, "Run sims", "primary", function()
		notice:Hide()
		Planner.ShowUpgradeSteps()
	end)
	button:SetPoint("TOPLEFT", 16, -128)
	button:SetPoint("TOPRIGHT", -16, -128)
end

-- What changed since this character's sims, and the Gear tab's dot for it.
function Planner.RefreshGearDot()
	local sims = Planner.CharacterRecord().upgradeSims
	local changes = sims and Planner.SimChanges(sims, ownPlan)
	Planner.SetGearDot(changes ~= nil)
	if not changes and notice then notice:Hide() end
	return sims, changes
end

-- After the worn gear was read (login, a gear change).
function Planner.CheckUpgradeSims()
	if InCombatLockdown() then return end
	local sims, changes = Planner.RefreshGearDot()
	if not changes then return end
	local newItemID
	sims.toldItems = sims.toldItems or {}
	for _, itemID in ipairs(changes.items) do
		if not sims.toldItems[itemID] then newItemID, sims.toldItems[itemID] = newItemID or itemID, true end
	end
	if not newItemID then return end
	if not notice then createNotice() end
	notice.icon.itemID = newItemID
	notice.icon:SetIcon(C_Item.GetItemIconByID(newItemID), (select(3, C_Item.GetItemInfo(newItemID))))
	notice.name:SetText((C_Item.GetItemInfo(newItemID) or "New gear") .. " equipped")
	Planner.PlaceAtNoticeSpot(notice)
	notice:Show()
	PlaySound(SOUNDKIT.MAP_PING or 3175)
end
