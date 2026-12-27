-- "Upgrade sims out of date": a notice when you equip gear the wowsims results (UpgradeSims.lua) did not have, once per
-- item, and the amber dot on the Gear tab until the next run. "Wear your set pieces now": once per group of pieces
-- (UpgradeGroups.lua), when you have its last one. Nothing shows in combat.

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
	notice.title = Style.Text(notice, Style.size.body, "title", true)
	notice.title:SetPoint("TOPLEFT", 16, -16)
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
	notice.button = Style.Button(notice, "Run sims", "primary", function()
		notice:Hide()
		notice.onClick()
	end)
	notice.button:SetPoint("TOPLEFT", 16, -128)
	notice.button:SetPoint("TOPRIGHT", -16, -128)
end

local function showNotice(title, itemID, text, buttonLabel, onClick)
	if not notice then createNotice() end
	notice.title:SetText(title)
	notice.icon.itemID, notice.onClick = itemID, onClick
	notice.icon:SetIcon(C_Item.GetItemIconByID(itemID), (select(3, C_Item.GetItemInfo(itemID))))
	notice.name:SetText(text)
	notice.button:SetLabel(buttonLabel)
	Planner.PlaceAtNoticeSpot(notice)
	notice:Show()
	PlaySound(SOUNDKIT.MAP_PING or 3175)
end

-- What changed since this character's sims, and the Gear tab's dot for it.
function Planner.RefreshGearDot()
	local sims = Planner.CharacterRecord().upgradeSims
	local changes = sims and Planner.SimChanges(sims, ownPlan)
	Planner.SetGearDot(changes ~= nil)
	if not changes and notice and notice.onClick == Planner.ShowUpgradeSteps then notice:Hide() end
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
	showNotice("Upgrade sims out of date", newItemID, (C_Item.GetItemInfo(newItemID) or "New gear") .. " equipped", "Run sims", Planner.ShowUpgradeSteps)
end

-- After a bag change, for a character with simmed groups.
function Planner.CheckUpgradeGroups()
	local found = Planner.CharacterRecord().upgradeGroups
	if not found or InCombatLockdown() then return end
	local plan = Planner.ResolvePlan(true)
	local shown = Planner.UpgradeGroups(plan, Planner.CollectOwnership(plan))
	local row = shown and not shown.isOtherSetup and shown.rows[1]
	if not row or row.missingCount > 0 then return end
	local group, itemIDs = row.groups[1], {}
	for index, piece in ipairs(group.pieces) do itemIDs[index] = piece.itemID end
	local groupKey = table.concat(itemIDs, ",")
	found.toldGroups = found.toldGroups or {}
	if found.toldGroups[groupKey] then return end
	found.toldGroups[groupKey] = true
	showNotice("Wear your set pieces now", itemIDs[1], #itemIDs .. " pieces together: " .. Planner.GainText(group.gain) .. " " .. shown.metric:upper(), "Show them",
		Planner.ShowGroupToWear)
end
