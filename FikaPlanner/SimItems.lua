-- What the Best in Slot view, the Sims view and its groups show of an item: its icon, name, source and drop chance, and the column
-- heads over them.

local _, Planner = ...
local Style = Planner.Style

-- An item's icon with its quality. The quality comes with the item's data: asked for once, and the "items" redraw brings it.
function Planner.SetGearIcon(icon, itemID)
	local quality = select(3, C_Item.GetItemInfo(itemID))
	if not quality then Planner.RequestItemData(itemID) end
	icon:SetIcon(C_Item.GetItemIconByID(itemID), quality)
end

-- An item's name, kept from its last read: the game forgets item data. "..." until it was read once.
local nameByItem = {}
function Planner.GearItemName(itemID)
	nameByItem[itemID] = C_Item.GetItemInfo(itemID) or nameByItem[itemID]
	return nameByItem[itemID] or "..."
end

-- An item icon with its game tooltip; right-click searches it at AH, another click is the parent's.
function Planner.GearItemIcon(parent, size)
	local icon = Style.Icon(parent, size)
	icon:EnableMouse(true)
	icon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		-- The worn copy: its enchant and random suffix.
		if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetItemByID(self.itemID) end
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	icon:SetScript("OnMouseUp", function(self, button)
		if button == "RightButton" then Planner.SearchItemAtAuction(self.itemID) elseif parent.Click then parent:Click() end
	end)
	icon.check = Style.Glyph(icon, "check", math.floor(size * 0.6), "green", "OVERLAY")
	icon.check:SetPoint("CENTER", icon, "BOTTOMRIGHT", -4, 4)
	-- A piece you have.
	function icon:SetOwned(isOwned) self.check:SetShown(isOwned == true) end
	function icon:SetItem(itemID, link)
		self.itemID, self.link = itemID, link
		Planner.SetGearIcon(self, itemID)
		self:Show()
	end
	return icon
end

function Planner.GainText(gain) return string.format("%+.1f", gain) end

-- "Kathris · Hyjal Summit" for a source of Planner.simParts.bestSource.
function Planner.ItemSourceText(source)
	return source.who ~= "" and source.who .. " · " .. source.place or source.place
end

-- "56.2%", "?" for a drop with no known chance, "" for anything else.
function Planner.DropChanceText(source)
	local isDrop = source.kind == "raid" or source.kind == "dungeon" or source.kind == "world"
	return source.chance and string.format("%.1f%%", source.chance) or isDrop and "?" or ""
end

-- A column head at the right of a card, with what the number means on hover.
function Planner.SimColumnHead(parent, text, right, width, tooltip, isCentered)
	local head = CreateFrame("Frame", nil, parent)
	head:SetSize(width, 24)
	head:SetPoint("TOPRIGHT", -right, -15)
	head.label = Style.Text(head, Style.size.caption, "faint")
	head.label:SetPoint(isCentered and "CENTER" or "RIGHT")
	head.label:SetText(text)
	if tooltip then
		head:EnableMouse(true)
		Style.SetTooltip(head, function() return head.label:GetText(), tooltip end)
	end
	return head
end
