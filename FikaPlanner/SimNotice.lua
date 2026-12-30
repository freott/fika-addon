-- "Upgrade sims out of date": a notice when you equip gear the wowsims results (SimUpgrades.lua) did not have, once per
-- item, and the amber dot on the Gear tab until the next run. "Wear your set pieces now": once per group of pieces
-- (SimGroups.lua), when you have its last one. Small, it waits in Fika's bar until the sims ran or the pieces are worn.
-- Nothing shows in combat.

local _, Planner = ...
local Style = Planner.Style
local notice
-- The logged-in character, for Planner.SimChanges.
local ownPlan = {}

local function createNotice()
	notice = CreateFrame("Frame", "ForeverPlannerSimNotice", UIParent)
	notice:SetFrameStrata("DIALOG")
	notice:SetSize(Style.noticeWidth, 176)
	notice:Hide()
	Fika.AddNotice(notice)
	Fika.AddToBar(notice, "Sims", function() notice:Show() end, function()
		local record = Planner.CharacterRecord()
		if notice.groupKey then record.upgradeGroups.hiddenGroup = notice.groupKey else record.upgradeSims.isNoticeHidden = true end
	end)
	Style.Notice(notice)
	notice.title = Style.NoticeHeader(notice)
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
		notice:MakeSmall()
		notice.onClick()
	end)
	notice.button:SetPoint("TOPLEFT", 16, -128)
	notice.button:SetPoint("TOPRIGHT", -16, -128)
end

-- groupKey: the set pieces it is about, nil for the sims. isTold: it opened before, so it only waits in the bar (after a
-- login, or when it is true again), and not over the other kind.
local function showNotice(title, itemID, text, buttonLabel, onClick, groupKey, isTold)
	if isTold and notice and (notice:IsShown() or notice.isSmall) then return end
	if not notice then createNotice() end
	notice.title:SetText(title)
	notice.icon.itemID, notice.onClick, notice.groupKey = itemID, onClick, groupKey
	notice:SetBarPicture(C_Item.GetItemIconByID(itemID))
	notice.icon:SetIcon(C_Item.GetItemIconByID(itemID), (select(3, C_Item.GetItemInfo(itemID))))
	notice.name:SetText(text)
	notice.button:SetLabel(buttonLabel)
	if isTold then return notice:MakeSmall() end
	notice:Show()
	PlaySound(SOUNDKIT.MAP_PING or 3175)
end

-- What changed since this character's sims, and the Gear tab's dot for it.
function Planner.RefreshGearDot()
	local sims = Planner.CharacterRecord().upgradeSims
	local changes = sims and Planner.SimChanges(sims, ownPlan)
	Planner.SetGearDot(changes ~= nil)
	-- Set pieces wait for the sims that named them.
	local isTrue = changes
	if notice and notice.groupKey then isTrue = Planner.CharacterRecord().upgradeGroups end
	if notice and not isTrue then notice:Dismiss() end
	return sims, changes
end

-- After the worn gear was read (login, a gear change).
function Planner.CheckSimUpgrades()
	if InCombatLockdown() then return end
	local sims, changes = Planner.RefreshGearDot()
	if not changes then return end
	local newItemID
	sims.toldItems = sims.toldItems or {}
	for _, itemID in ipairs(changes.items) do
		if not sims.toldItems[itemID] then newItemID, sims.toldItems[itemID] = newItemID or itemID, true end
	end
	if newItemID then sims.isNoticeHidden = nil end
	local itemID = newItemID or changes.items[1]
	if not itemID or sims.isNoticeHidden then return end
	showNotice("Upgrade sims out of date", itemID, (C_Item.GetItemInfo(itemID) or "New gear") .. " equipped", "Run sims", Planner.ShowSimSteps, nil, not newItemID)
end

-- The pieces are worn, gone or beaten by others.
local function leaveOtherGroup(groupKey)
	if notice and notice.groupKey and notice.groupKey ~= groupKey then notice:Dismiss() end
end

-- After a bag change, for a character with simmed groups, and after the worn gear was read.
function Planner.CheckSimGroups()
	local found = Planner.CharacterRecord().upgradeGroups
	if InCombatLockdown() then return end
	if not found then return leaveOtherGroup() end
	local plan = Planner.ResolvePlan(true)
	local shown = Planner.SimGroups(plan, Planner.CollectOwnership(plan))
	local row = shown and not shown.isOtherSetup and shown.rows[1]
	if not row or row.missingCount > 0 then return leaveOtherGroup() end
	local group, itemIDs = row.groups[1], {}
	-- The slot to show lists the others under its piece, so not one that wins alone.
	local slotName
	local partners = Planner.SimPartners(plan)
	for index, piece in ipairs(group.pieces) do
		itemIDs[index] = piece.itemID
		local options = partners.byItem[piece.itemID]
		if options and #options[1].itemIDs > 0 then slotName = slotName or piece.slot end
	end
	local groupKey = table.concat(itemIDs, ",")
	leaveOtherGroup(groupKey)
	found.toldGroups = found.toldGroups or {}
	local isTold = found.toldGroups[groupKey]
	if found.hiddenGroup == groupKey then return end
	found.toldGroups[groupKey] = true
	showNotice("Wear your set pieces now", itemIDs[1], #itemIDs .. " pieces together: " .. Planner.GainText(group.gain) .. " " .. shown.metric:upper(), "Show them",
		function() Planner.ShowGroupToWear(slotName or group.pieces[1].slot) end, groupKey, isTold)
end
