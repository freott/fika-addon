-- The Gear tab: the timeline of every slot over the levels on top; below it the shopping list of the range from your level
-- to the picked one (ShoppingList.lua) and the enchants. A click on a piece opens its slot's popover: every piece to tick.
-- It stands alone: nothing here reads or opens the Professions tab.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
-- The enchants card on the right of the shopping list, the shopping list's button column, an enchant row and its pieces.
local enchantWidth, shoppingFooterWidth, enchantRowHeight, enchantPieceSize, enchantCostWidth = 560, 340, 54, 30, 110
-- The picked level and the timeline's first level are in Planner.WindowState().
local lastOpenCount = 0

local slotNames = { MainHand = "Main Hand", OffHand = "Off Hand", Ranged = "Wand" }
-- Planning for another character: their name, and plannedGUID keeps their choices, or a class plan's (Planner.GearPlanKey;
-- nil: this character).
local ownerName, plannedGUID
-- Where a piece you have is: the option row's chip, in green.
local placeTexts = { equipped = "Equipped", bags = "In bags", bank = "In bank", bought = "Bought", mail = "In the mail" }
local function placeText(place)
	if place == "carried" then return "On " .. UnitName("player") end
	return placeTexts[place]
end
-- Item stats as an option row shows them, in the order of the game's tooltips: "+2 spell damage · +3 Spirit".
local statLabels = {
	{ "ITEM_MOD_STRENGTH_SHORT", "Strength" }, { "ITEM_MOD_AGILITY_SHORT", "Agility" }, { "ITEM_MOD_STAMINA_SHORT", "Stamina" },
	{ "ITEM_MOD_INTELLECT_SHORT", "Intellect" }, { "ITEM_MOD_SPIRIT_SHORT", "Spirit" },
	{ "ITEM_MOD_SPELL_POWER_SHORT", "spell power" }, { "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", "spell damage" },
	{ "ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT", "Shadow damage" }, { "ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT", "Arcane damage" },
	{ "ITEM_MOD_FIRE_DAMAGE_DONE_SHORT", "Fire damage" }, { "ITEM_MOD_ATTACK_POWER_SHORT", "attack power" },
	{ "ITEM_MOD_CRIT_RATING_SHORT", "crit" }, { "ITEM_MOD_HIT_RATING_SHORT", "hit" }, { "ITEM_MOD_POWER_REGEN0_SHORT", "mana per 5 sec" },
	{ "ITEM_MOD_HOLY_DAMAGE_DONE_SHORT", "Holy damage" }, { "ITEM_MOD_NATURE_DAMAGE_DONE_SHORT", "Nature damage" },
	{ "ITEM_MOD_FROST_DAMAGE_DONE_SHORT", "Frost damage" }, { "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "healing" },
	{ "ITEM_MOD_HEALTH_REGEN_SHORT", "health per 5 sec" }, { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "Defense" },
	{ "ITEM_MOD_FIRE_RESISTANCE_SHORT", "Fire resistance" }, { "ITEM_MOD_FROST_RESISTANCE_SHORT", "Frost resistance" },
	{ "ITEM_MOD_SHADOW_RESISTANCE_SHORT", "Shadow resistance" }, { "ITEM_MOD_NATURE_RESISTANCE_SHORT", "Nature resistance" },
	{ "ITEM_MOD_ARCANE_RESISTANCE_SHORT", "Arcane resistance" },
}
local function statsText(stats)
	if not stats then return nil end
	local parts = {}
	if stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT then parts[1] = string.format("%.1f DPS", stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) end
	for _, stat in ipairs(statLabels) do
		local amount = stats[stat[1]]
		if amount then parts[#parts + 1] = "+" .. amount .. " " .. stat[2] end
	end
	return #parts > 0 and table.concat(parts, " · ") or "No stats"
end
-- The empty state's ghost tiles: a ring, its padding and the space to the text.
local tileRingSize, tilePadding, tileTextGap = 44, 6, 8
-- A weapon slot says what the piece is: "Two-Hand" when the chosen piece (itemID) is a two-handed weapon.
local function slotName(item, itemID)
	if item.slot == "MainHand" and select(4, C_Item.GetItemInfoInstant(itemID)) == "INVTYPE_2HWEAPON" then return "Two-Hand" end
	return slotNames[item.slot] or item.slot
end

local function itemLink(itemID)
	return select(2, C_Item.GetItemInfo(itemID))
end

-- Lines a text takes at this width, without its color codes. measure is a hidden font string in the body font.
local function lineCount(measure, text, width)
	return Style.LineCount(measure, (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")), width)
end

-- The height of wrapped body text over this many lines.
local function textHeight(lines)
	return lines * 20 - Style.lineSpacing
end

----------------------------------------------------------------------------------------------------
-- An option as the tile and the panel show it
----------------------------------------------------------------------------------------------------
-- "Any pants of Shadow Wrath": what a random-suffix pick asks for, any base item. The noun is the plan's own word.
local function anyName(item)
	local noun = item.source.text:match("^any green (.-) of ") or slotName(item, item.itemID):lower()
	return "Any " .. noun .. " " .. item.suffix.phrase
end

-- The option's name, its quality and the item to show: an owned piece by its link (with its suffix), a listing as
-- "Disciple's Pants of Shadow Wrath".
local function optionName(option)
	if option.kind == "any" then return anyName(option.entry), 2 end
	local name, _, quality = C_Item.GetItemInfo(option.link or option.itemID)
	if not name then Planner.RequestItemData(option.itemID) end
	if option.kind == "own" then return (option.link and option.link:match("%[(.-)%]")) or name or ("item " .. option.itemID), quality end
	if option.kind == "listing" then return (name or ("item " .. option.itemID)) .. " " .. option.suffix.phrase, quality or 2 end
	return name or option.entry.name, quality
end

-- "+3 or +4", "+5 to +7" or "+3": the amounts a suffix pick can have.
local function amountRangeText(amounts)
	return #amounts == 0 and "" or #amounts == 1 and ("+" .. amounts[1])
		or #amounts == 2 and ("+" .. amounts[1] .. " or +" .. amounts[2]) or ("+" .. amounts[1] .. " to +" .. amounts[#amounts])
end

-- "Level 9 · +2 spell damage · +3 Spirit", "Level 6 to 9 · +3 or +4 Shadow damage",
-- "Level 35 to 39 · +12 or +13 Intellect, +7 Spirit, +6 or +7 spell power", or "No stats".
local function optionDetail(option, band)
	local stats, requiredLevel
	if option.kind == "any" then
		local suffix = option.suffix
		local levelText = suffix.minLevel == band.maxLevel and ("Level " .. suffix.minLevel) or ("Level " .. suffix.minLevel .. " to " .. band.maxLevel)
		local names = {}
		for _, stat in ipairs(statLabels) do
			if suffix.stats[stat[1]] then names[#names + 1] = stat end
		end
		-- A suffix with stats of different sizes ("of the Elder") shows each stat with its own amounts.
		if ((Planner.suffixAmounts or {})[suffix.name] or {}).stats then
			local parts = {}
			for _, stat in ipairs(names) do
				local amountText = amountRangeText(Planner.SuffixAmountRange(suffix, option.entry.slot, suffix.minLevel, band.maxLevel, stat[1]))
				if amountText ~= "" then parts[#parts + 1] = amountText .. " " .. stat[2] end
			end
			return levelText .. (#parts > 0 and (" · " .. table.concat(parts, ", ")) or "")
		end
		local amountText = amountRangeText(Planner.SuffixAmountRange(suffix, option.entry.slot, suffix.minLevel, band.maxLevel))
		local labels = {}
		for _, stat in ipairs(names) do labels[#labels + 1] = stat[2] end
		return levelText .. (amountText ~= "" and (" · " .. amountText .. " " .. table.concat(labels, " and ")) or "")
	elseif option.kind == "listing" then
		stats, requiredLevel = option.stats, option.requiredLevel
	else
		local _, link, _, _, level = C_Item.GetItemInfo(option.link or option.itemID)
		requiredLevel = level
		stats = option.stats or (link and C_Item.GetItemStats(link))
	end
	local parts = {}
	if requiredLevel and requiredLevel > 1 then parts[1] = "Level " .. requiredLevel end
	parts[#parts + 1] = statsText(stats)
	return table.concat(parts, " · ")
end

-- The game's tooltip of an option, and for a random-suffix one what counts. slotItem: the plan's piece of the slot.
local function showOptionTooltip(owner, option, slotItem, anchor)
	GameTooltip:SetOwner(owner, anchor or "ANCHOR_LEFT")
	if option.link then
		GameTooltip:SetHyperlink(option.link)
	elseif option.itemKey and GameTooltip.SetItemKey then
		GameTooltip:SetItemKey(option.itemKey.itemID, option.itemKey.itemLevel, option.itemKey.itemSuffix)
	else
		GameTooltip:SetItemByID(option.itemID)
	end
	if option.kind == "any" or option.kind == "listing" then
		-- The game's tooltip of an AH group has no suffix stats; the planner's amounts stand in.
		local rows = option.kind == "listing" and { { statsText(option.stats), nil, "green" } } or {}
		Style.AddTooltipBlock(rows)
		local anyText = Planner.IsSuffixPick(slotItem) and slotItem.suffix.name == option.suffix.name and anyName(slotItem) or ("Any piece " .. option.suffix.phrase)
		-- A weapon's own type and damage matter, so a weapon listing has no such line.
		if not (option.kind == "listing" and slotItem.slot == "MainHand") then
			Style.AddTooltipBlock({ { anyText .. " fits this slot. The name before \"of\" does not matter.", nil, "textDim" } })
		else
			GameTooltip:Show()
		end
	else
		GameTooltip:Show()
	end
end

-- Right-click on an option at the open AH: its name, not exact. An "any" option: its suffix in the piece's AH category
-- and the band's levels, like "of Arcane Wrath" in Cloth wrist.
local function searchOptionAtAuction(option, band)
	if not Planner.isAuctionHouseOpen then return end
	if option.kind == "any" then
		Planner.SearchAuctionHouseAdvanced({ { label = option.suffix.phrase, term = { searchString = option.suffix.phrase, isExact = false,
			categoryKey = Planner.AuctionCategoryKey(option.itemID) or "", minLevel = option.suffix.minLevel, maxLevel = band.maxLevel } } })
	else
		Planner.SearchAuctionHouse({ { name = optionName(option) } }, false)
	end
end


-- The empty state: faint ghost tiles in two columns behind one centered card with one next action.
local function createEmptyState(parent, onShowClass)
	local empty = CreateFrame("Frame", nil, parent)
	empty:SetAllPoints(parent)
	for index = 1, 12 do
		local isRightSide, rowIndex = index > 6, (index - 1) % 6
		local ghost = CreateFrame("Frame", nil, empty)
		ghost:SetPoint(isRightSide and "TOPRIGHT" or "TOPLEFT", isRightSide and -16 or 16, -132 - rowIndex * 72)
		ghost:SetSize(220, 72)
		ghost:SetAlpha(0.22)
		local side = isRightSide and "RIGHT" or "LEFT"
		local iconBlock = Style.Fill(ghost, "ARTWORK", "white", 0.12)
		iconBlock:SetSize(tileRingSize, tileRingSize)
		iconBlock:SetPoint(side, isRightSide and -tilePadding or tilePadding, 0)
		local textX = tilePadding + tileRingSize + tileTextGap
		local nameBlock = Style.Fill(ghost, "ARTWORK", "white", 0.3)
		nameBlock:SetSize(70 + (index * 37) % 60, 10)
		nameBlock:SetPoint(side, isRightSide and -textX or textX, 8)
		local detailBlock = Style.Fill(ghost, "ARTWORK", "white", 0.15)
		detailBlock:SetSize(80, 8)
		detailBlock:SetPoint(side, isRightSide and -textX or textX, -10)
	end
	local card = CreateFrame("Frame", nil, empty)
	card:SetSize(420, 252)
	card:SetPoint("CENTER", 0, -16)
	Style.RoundedFill(card, Style.radius.card):SetColor("panel", 1)
	local icon = Style.Icon(card, 48)
	icon:SetIcon("Interface\\Icons\\INV_Chest_Leather_07")
	icon:SetPoint("TOP", 0, -28)
	empty.title = Style.Text(card, Style.size.title, "text", true)
	empty.title:SetPoint("TOP", icon, "BOTTOM", 0, -16)
	empty.body = Style.Wrap(Style.Text(card, Style.size.body, "textDim"))
	empty.body:SetPoint("TOP", empty.title, "BOTTOM", 0, -10)
	empty.body:SetWidth(356)
	empty.body:SetJustifyH("CENTER")
	empty.classChips = CreateFrame("Frame", nil, card)
	empty.classChips:SetHeight(24)
	empty.classChips:SetPoint("TOP", empty.body, "BOTTOM", 0, -12)
	empty.classChips.label = Style.Text(empty.classChips, Style.size.caption, "textDim")
	empty.classChips.label:SetPoint("LEFT")
	empty.classChips.buttons = {}
	function empty.Set(name, otherClasses)
		empty.title:SetText("No gear plan for " .. name .. " yet")
		local chips = empty.classChips
		chips:SetShown(#otherClasses > 0)
		local x = chips.label:GetStringWidth() + 8
		for index, classFile in ipairs(otherClasses) do
			local chip = chips.buttons[index] or Style.Button(chips, "", "quiet", function(self) onShowClass(self.classFile) end)
			chips.buttons[index] = chip
			chip.classFile = classFile
			chip:SetLabel(Planner.ClassName(classFile))
			chip:SetPoint("LEFT", x, 0)
			x = x + chip:GetWidth() + 6
		end
		chips:SetWidth(x)
	end
	return empty
end

----------------------------------------------------------------------------------------------------
-- The enchant popover beside an entry's badge, and the helpers of the slot popover's rows
----------------------------------------------------------------------------------------------------
local function textWidthOf(measure, text)
	return math.ceil(Style.StringWidth(measure, (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))))
end

-- The tooltip lines of a craft's parts.
local function craftLines(craft)
	local lines = {
		{ "Reagents", craft.cost.unpriced and "No price yet" or Style.GoldText(craft.cost.craft), craft.cost.unpriced and "amber" or "text" },
		{ "Pattern", craft.isKnown and "Known" or craft.favorCost and (craft.favorCost .. " Favor")
			or craft.patternPrice and (craft.patternPrice > 0 and Style.GoldText(craft.patternPrice) or "Have it") or "No price yet",
			craft.isKnown and "green" or (not craft.patternPrice) and "amber" or "text" },
	}
	if craft.cratePlan then
		local plan, crate = craft.cratePlan, craft.crateChoice.crate
		lines[#lines + 1] = { string.format("%d %s + %d %s", plan.crateCount, plan.crateCount == 1 and "crate" or "crates", plan.fillCount,
			C_Item.GetItemInfo(crate.fillItemID) or crate.fillName), Style.GoldText(plan.cost) }
		lines[#lines + 1] = { "Turn-in silver", "-" .. Style.GoldText(plan.cost - plan.netCost), "textDim" }
	end
	if craft.total then lines[#lines + 1] = { "Craft", Style.GoldText(craft.total) } end
	local ageText = not craft.cost.unpriced and Planner.PriceAgeText(craft.cost.maxAge)
	if ageText then lines[#lines + 1] = { ageText, nil, "amber" } end
	return lines
end

-- Where a quest, drop or vendor piece is had, for its row's tooltip.
local function sourceLines(option, level)
	local source, lines = option.source, {}
	if source.kind == "quest" then
		if source.questLevel then
			local canTake = level >= source.minLevel
			lines[#lines + 1] = { string.format("Quest level %d · take it from level %d", source.questLevel, source.minLevel)
				.. (canTake and "" or (", you are " .. level)), nil, canTake and "textDim" or "amber" }
		end
		if source.npc then lines[#lines + 1] = { "Starts at " .. source.npc .. ", " .. source.where, nil, "textDim" } end
		if source.dungeon then lines[#lines + 1] = { "Dungeon: " .. source.dungeon, nil, "textDim" } end
	elseif source.kind == "drop" or source.kind == "rare" then
		local where = source.kind == "drop" and source.dungeon or source.where
		if where then lines[#lines + 1] = { where, nil, "textDim" } end
		if source.chance then lines[#lines + 1] = { "Drop chance " .. source.chance, nil, "textDim" } end
	elseif source.text then
		lines[#lines + 1] = { source.text, nil, "textDim" }
	end
	return lines
end

local popoverWidth, popoverPadding, popoverIconSize, segmentHeight = 440, 10, 36, 26
local popoverTextX = popoverPadding + popoverIconSize + 12

local function buildPopover(parent, actions)
	local popover = CreateFrame("Frame", nil, parent)
	popover:SetFrameLevel(parent:GetFrameLevel() + 60)
	popover:SetWidth(popoverWidth)
	popover:EnableMouse(true)
	popover:SetClampedToScreen(true)
	Style.Popover(popover)
	Style.Border(popover, "white", 0.09)
	popover:Hide()
	Style.MakeMovable(popover)
	-- A click anywhere else closes it.
	local catcher = CreateFrame("Button", nil, parent)
	catcher:SetAllPoints(parent)
	catcher:SetFrameLevel(parent:GetFrameLevel() + 55)
	catcher:SetScript("OnClick", function() actions.ClosePopover() end)
	catcher:Hide()
	popover.catcher = catcher
	popover.title = Style.Text(popover, Style.size.body, "title", true)
	popover.title:SetPoint("TOPLEFT", 16, -12)
	local titleLine = Style.Hairline(popover)
	titleLine:SetPoint("TOPLEFT", 0, -40)
	titleLine:SetPoint("TOPRIGHT", 0, -40)
	popover.list = Style.ScrollArea(popover)
	popover.list:SetPoint("TOPLEFT", 6, -44)
	popover.list:SetPoint("BOTTOMRIGHT", -14, 6)
	local content = popover.list.content
	popover.measure = Style.Text(popover, Style.size.body)
	popover.measure:Hide()
	popover.semiboldMeasure = Style.Text(popover, Style.size.body, "text", true)
	popover.semiboldMeasure:Hide()
	popover.rows = {}

	-- The AH or Craft choice of a piece you can buy or make.
	local function createSegment(row)
		local button = CreateFrame("Button", nil, row)
		button:SetHeight(segmentHeight)
		button.pill = Style.Pill(button, segmentHeight, "white", 0.05)
		button.label = Style.Text(button, Style.size.body, "textDim")
		button.label:SetPoint("CENTER")
		button:SetScript("OnClick", function(self) actions.Choose(self.option) end)
		button:SetScript("OnEnter", function(self)
			if not self.extraLines then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.title)
			Style.AddTooltipBlock(self.extraLines)
			Style.ShowTooltip()
		end)
		button:SetScript("OnLeave", function() GameTooltip:Hide() end)
		return button
	end

	local function rowAt(index)
		if popover.rows[index] then return popover.rows[index] end
		local row = CreateFrame("Button", nil, content)
		row.isPopoverRow = true
		row.wash = Style.Selection(row, "gold", 0.14)
		Style.AddHighlight(row, 0.04)
		row.icon = Style.Icon(row, popoverIconSize)
		row.icon:SetPoint("TOPLEFT", popoverPadding, -popoverPadding)
		row.emptyIconFrame = CreateFrame("Frame", nil, row)
		Style.Border(row.emptyIconFrame, "faint", 1)
		row.emptyIconFrame:SetSize(popoverIconSize, popoverIconSize)
		row.emptyIconFrame:SetPoint("TOPLEFT", popoverPadding, -popoverPadding)
		row.name = Style.Wrap(Style.Text(row, Style.size.body, "text", true))
		row.bopChip = Style.Chip(row, "red")
		row.bopChip:Set("red", "BoP")
		Style.SetTooltip(row.bopChip, function() return "BoP", "Binds on pickup, never at AH" end)
		row.cost = Style.Text(row, Style.size.body, "textDim", true)
		row.cost:SetJustifyH("RIGHT")
		row.detail = Style.Wrap(Style.Text(row, Style.size.body, "textDim"))
		row.sourceButton = CreateFrame("Button", nil, row)
		row.sourceGlyph = Style.Glyph(row.sourceButton, "check", 14, "textDim")
		row.sourceGlyph:SetPoint("TOPLEFT", 0, -3)
		row.sourceText = Style.Wrap(Style.Text(row.sourceButton, Style.size.body, "textDim"))
		row.sourceText:SetPoint("TOPLEFT", 20, 0)
		row.sourceButton:SetScript("OnClick", function(self)
			if self.place then Planner.PinPlace(self.place) else actions.Choose(row.option) end
		end)
		Style.SetTooltip(row.sourceButton, function(self)
			if self.place then return self.place.name .. ", " .. self.place.zone, "Click: map pin" end
		end)
		row.segments = { createSegment(row), createSegment(row) }
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if self.enchantChoice then
				if button == "LeftButton" then actions.ChooseEnchant(self.enchantChoice)
				elseif self.enchant and self.enchant.isKit then Planner.SearchItemAtAuction(self.enchant.itemID) end
			elseif button == "RightButton" then
				searchOptionAtAuction(self.option, self.band)
			elseif IsModifiedClick() then
				HandleModifiedItemClick(self.option.link or itemLink(self.option.itemID))
			else
				actions.Choose(self.option)
			end
		end)
		row:HookScript("OnEnter", function(self)
			if self.enchant then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if self.enchant.isKit then GameTooltip:SetItemByID(self.enchant.itemID) else GameTooltip:SetSpellByID(self.enchant.spellID) end
				Style.AddTooltipBlock(self.extraLines)
				GameTooltip:Show()
			elseif self.option then
				showOptionTooltip(self, self.option, self.slotItem, "ANCHOR_RIGHT")
				if self.extraLines and #self.extraLines > 0 then Style.AddTooltipBlock(self.extraLines) end
			end
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		popover.rows[index] = row
		return row
	end

	-- Lays out one row: the name (with the BoP chip) and the cost on line 1, the stats or effect, then the source line or
	-- the AH or Craft choice. Returns its height.
	local function layoutRow(row, look, width)
		local textRoom = width - popoverTextX - popoverPadding
		local costWidth = look.costText and textWidthOf(popover.semiboldMeasure, look.costText) or 0
		local nameRoom = textRoom - (costWidth > 0 and costWidth + 12 or 0)
		row.icon:SetShown(look.icon ~= nil)
		row.emptyIconFrame:SetShown(look.icon == nil)
		if look.icon then row.icon:SetIcon(look.icon, look.quality) end
		row.name:SetText(look.name)
		local qualityColor = look.quality and ITEM_QUALITY_COLORS[look.quality]
		if qualityColor then row.name:SetTextColor(qualityColor.r, qualityColor.g, qualityColor.b)
		else Style.SetTextColor(row.name, look.nameColor or "text") end
		row.name:SetWidth(nameRoom)
		row.name:ClearAllPoints()
		row.name:SetPoint("TOPLEFT", popoverTextX, -(popoverPadding + 2))
		local nameLines = lineCount(popover.measure, look.name, nameRoom)
		local y = popoverPadding + 2 + textHeight(nameLines)
		row.bopChip:SetShown(look.isBop)
		if look.isBop then
			local nameWidth = math.min(nameRoom, textWidthOf(popover.semiboldMeasure, look.name))
			row.bopChip:ClearAllPoints()
			if nameLines == 1 and nameWidth + 8 + row.bopChip:GetWidth() <= nameRoom then
				row.bopChip:SetPoint("LEFT", row, "TOPLEFT", popoverTextX + nameWidth + 8, -(popoverPadding + 2 + textHeight(1) / 2))
			else
				row.bopChip:SetPoint("TOPLEFT", popoverTextX, -(y + 4))
				y = y + 4 + 24
			end
		end
		row.cost:SetShown(look.costText ~= nil)
		if look.costText then
			row.cost:SetText(look.costText)
			row.cost:ClearAllPoints()
			row.cost:SetPoint("TOPRIGHT", row, "TOPRIGHT", -popoverPadding, -(popoverPadding + 2))
			row.cost:SetWidth(costWidth)
			Style.SetTextColor(row.cost, look.isChosen and "text" or "textDim")
		end
		row.detail:SetShown(look.detail ~= nil)
		if look.detail then
			row.detail:SetText(look.detail)
			row.detail:SetWidth(textRoom)
			row.detail:ClearAllPoints()
			row.detail:SetPoint("TOPLEFT", popoverTextX, -(y + 2))
			y = y + 2 + textHeight(lineCount(popover.measure, look.detail, textRoom))
		end
		row.sourceButton:SetShown(look.sourceText ~= nil)
		if look.sourceText then
			row.sourceText:SetText(look.sourceText)
			row.sourceText:SetWidth(textRoom - 20)
			Style.SetTextColor(row.sourceText, look.sourceColor)
			Style.SetGlyph(row.sourceGlyph, look.sourceGlyph, look.sourceColor)
			local sourceHeight = textHeight(lineCount(popover.measure, look.sourceText, textRoom - 20))
			row.sourceButton.place = look.place
			row.sourceButton:ClearAllPoints()
			row.sourceButton:SetPoint("TOPLEFT", popoverTextX, -(y + 2))
			row.sourceButton:SetWidth(textRoom)
			row.sourceButton:SetHeight(sourceHeight)
			y = y + 2 + sourceHeight
		end
		local x = popoverTextX
		for index, segment in ipairs(row.segments) do
			local choice = look.segments and look.segments[index]
			segment:SetShown(choice ~= nil)
			if choice then
				segment.option, segment.title, segment.extraLines = choice.option, choice.label, choice.extraLines
				segment.label:SetText(choice.label .. "  " .. choice.costText)
				Style.SetTextColor(segment.label, choice.isChosen and "goldHover" or "textDim")
				segment.pill:SetColor(choice.isChosen and "gold" or "white", choice.isChosen and 0.22 or 0.05)
				local segmentWidth = textWidthOf(popover.measure, choice.label .. "  " .. choice.costText) + 24
				segment:SetWidth(segmentWidth)
				segment:ClearAllPoints()
				segment:SetPoint("TOPLEFT", x, -(y + 6))
				x = x + segmentWidth + 4
			end
		end
		if look.segments then y = y + 6 + segmentHeight end
		row.wash:SetShown(look.isChosen)
		local height = math.max(popoverPadding + popoverIconSize, y) + popoverPadding
		row:SetHeight(height)
		return height
	end

	-- The looks of an enchant popover's rows: each enchant and armor kit, then No enchant.
	local function enchantLooks(context)
		local looks = {}
		local enchanters = Planner.Enchanters()
		for _, candidate in ipairs(context.options) do
			local enchantCost = Planner.GearEnchantCost(candidate, context.ownership)
			local lines = Planner.EnchantTooltipLines(candidate, enchantCost, enchanters)
			looks[#looks + 1] = { enchant = candidate, enchantChoice = candidate.key, name = candidate.name, detail = candidate.effect,
				icon = candidate.isKit and C_Item.GetItemIconByID(candidate.itemID) or C_Spell.GetSpellTexture(candidate.spellID),
				isChosen = candidate.key == context.chosenKey, extraLines = lines,
				costText = Planner.GearEnchantCostText(enchantCost, 1) }
		end
		if not context.hideNone then
			looks[#looks + 1] = { enchantChoice = "none", name = "No enchant", nameColor = "textDim", isChosen = context.chosenKey == nil }
		end
		return looks
	end

	-- Fills the enchant popover of a slot and places it beside its anchor. context: title, options, chosenKey, ownership.
	function popover.Open(context, kind, anchor, isRightSide)
		popover.title:SetText(context.title)
		local looks = enchantLooks(context)
		local width = popoverWidth - 20
		local y = 0
		for index, look in ipairs(looks) do
			local row = rowAt(index)
			row.option, row.enchant, row.enchantChoice = look.option, look.enchant, look.enchantChoice
			row.slotItem, row.band, row.extraLines = context.item, context.band, look.extraLines
			local height = layoutRow(row, look, width)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
			row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y)
			row:Show()
			y = y + height + 2
		end
		for index = #looks + 1, #popover.rows do popover.rows[index]:Hide() end
		popover.list:SetContentHeight(y)
		popover:SetHeight(math.min(44 + y + 6, math.max(200, parent:GetHeight() - 24)))
		popover:ClearAllPoints()
		if isRightSide then popover:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -12, 8)
		else popover:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 12, 8) end
		popover:Show()
		catcher:Show()
	end
	function popover.Close()
		popover:Hide()
		catcher:Hide()
	end
	return popover
end
----------------------------------------------------------------------------------------------------
-- Top: the timeline, a row per slot over 12 levels from a level before yours
----------------------------------------------------------------------------------------------------
local timelineLevels, timelineRowHeight, timelineAxisHeight, timelineLabelWidth, arrowSize = 12, 30, 28, 104, 28
local rowLabels = { Finger = "Ring", Finger2 = "Ring", Trinket2 = "Trinket", MainHand = "Main Hand", OffHand = "Off Hand", Ranged = "Wand" }
local function rowLabel(rowKey)
	return rowLabels[rowKey] or rowKey
end
-- The rows in timeline order, also the ones the plan has no piece for.
local allRowKeys = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet", "Finger", "Finger2",
	"Trinket", "Trinket2", "MainHand", "OffHand", "Ranged" }

-- A timeline piece's name and quality: "Any robe of Arcane Wrath" for a random-suffix pick, a worn piece by its link.
local function entryName(entry)
	local item = entry.item
	if Planner.IsSuffixPick(item) then return anyName(item), 2 end
	local name, _, quality = C_Item.GetItemInfo(entry.link or item.itemID)
	if not name then Planner.RequestItemData(item.itemID) end
	if item.itemKey then return (name or ("item " .. item.itemID)) .. " " .. item.listingSuffix.phrase, quality or 2 end
	return (entry.link and entry.link:match("%[(.-)%]")) or name or item.name, quality or entry.quality
end

-- A control on a row, tile or entry: the row stays lit while the mouse is on it.
local function keepRowLit(part, row)
	part:HookScript("OnEnter", function()
		row.highlight:SetShown(true)
		row:LockHighlight()
	end)
	part:HookScript("OnLeave", function() row:UnlockHighlight() end)
end

local setQualityColor = Style.SetQualityColor

-- A level's pill: gold when picked; the hover lights the pill, not the whole column.
local function paintLevelButton(button)
	button.pill.fill:SetColor("gold", button.isPicked and 1 or 0)
end
local function paintLevelHover(button)
	if button.isPicked then button.pill.fill:SetColor("goldHover", 1) else button.pill.fill:SetColor("white", 0.08) end
end

-- handlers: PickLevel(level), OpenPiece(rowKey, entryKey), Scroll(levels).
local function buildTimeline(parent, handlers)
	local timeline = CreateFrame("Frame", nil, parent)
	local levelButtons, rowButtons, blocks = {}, {}, {}
	local measure = Style.Text(timeline, Style.size.body)
	measure:Hide()
	local back = Style.GlyphButton(timeline, "arrow", function() handlers.Scroll(-5) end)
	Style.SetTooltip(back, function() return "Earlier levels" end)
	back:SetSize(arrowSize, arrowSize)
	back.glyph:SetRotation(math.pi)
	back:SetPoint("TOPLEFT", timelineLabelWidth, 0)
	local forward = Style.GlyphButton(timeline, "arrow", function() handlers.Scroll(5) end)
	Style.SetTooltip(forward, function() return "Later levels" end)
	forward:SetSize(arrowSize, arrowSize)
	forward:SetPoint("TOPRIGHT", 0, 0)
	-- Your level's line runs over the blocks: on a frame above them.
	local lineLayer = CreateFrame("Frame", nil, timeline)
	lineLayer:SetAllPoints(timeline)
	lineLayer:SetFrameLevel(timeline:GetFrameLevel() + 6)
	local nowLine = Style.Fill(lineLayer, "OVERLAY", "gold", 0.8)
	nowLine:SetWidth(2)
	-- The shopping range on the level numbers: a faint gold pill from your level to the picked one.
	local rangePill = CreateFrame("Frame", nil, timeline)
	rangePill:SetHeight(26)
	rangePill.fill = Style.Pill(rangePill, 26, "gold", 0.16)
	-- The range's end handle: dragged, the range follows the level under the mouse. The OnUpdate runs only while dragged.
	local grip = CreateFrame("Button", nil, timeline)
	grip:SetSize(12, 20)
	grip:SetFrameLevel(timeline:GetFrameLevel() + 5)
	Style.RoundedFill(grip, 4):SetColor("gold", 1)
	for _, offset in ipairs({ -2, 2 }) do
		local notch = Style.Fill(grip, "OVERLAY", "ink", 0.7)
		notch:SetSize(1.5, 9)
		notch:SetPoint("CENTER", offset, 0)
	end
	Style.SetTooltip(grip, function()
		return "Shop levels " .. timeline.rangeFrom .. " to " .. timeline.rangeTo, "Drag to change. Click a level to shop up to it."
	end)
	local function cursorX()
		return GetCursorPosition() / timeline:GetEffectiveScale() - (timeline:GetLeft() or 0)
	end
	-- dragShift: how far the press was from the middle of the range's last level, so the press itself moves nothing.
	local dragShift = 0
	local function followCursor(self)
		-- A fight ends the drag where it is.
		if InCombatLockdown() then
			self:SetScript("OnUpdate", nil)
			return
		end
		local geometry = timeline.geometry
		local level = geometry.from + math.floor((cursorX() - dragShift - geometry.plotLeft) / geometry.levelWidth)
		level = math.max(geometry.nowLevel, math.min(geometry.lastLevel, geometry.from + timelineLevels - 1, level))
		if level ~= timeline.rangeTo then handlers.PickLevel(level) end
	end
	grip:SetScript("OnMouseDown", function(self)
		if InCombatLockdown() then return end
		GameTooltip:Hide()
		local geometry = timeline.geometry
		dragShift = cursorX() - (geometry.plotLeft + (timeline.rangeTo - geometry.from + 0.5) * geometry.levelWidth)
		self:SetScript("OnUpdate", followCursor)
	end)
	grip:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
	grip:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
	local gridLines = {}
	for index = 1, timelineLevels do
		local button = CreateFrame("Button", nil, timeline)
		button:SetHeight(timelineAxisHeight - 4)
		-- The number sits on the pill's frame, so the pill (a child frame) never covers it; the pill shows by its color.
		button.pill = CreateFrame("Frame", nil, button)
		button.pill:SetSize(34, 22)
		button.pill:SetPoint("CENTER")
		button.pill.fill = Style.Pill(button.pill, 22, "gold", 0)
		button:SetScript("OnEnter", paintLevelHover)
		button:SetScript("OnLeave", paintLevelButton)
		button.label = Style.Text(button.pill, Style.size.body, "faint", true)
		button.label:SetPoint("CENTER")
		button:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			handlers.PickLevel(self.level)
		end)
		levelButtons[index] = button
		gridLines[index] = Style.Fill(timeline, "BACKGROUND", "white", 0.03)
		gridLines[index]:SetWidth(1)
	end
	local function rowButtonAt(index)
		local button = rowButtons[index]
		if button then return button end
		button = CreateFrame("Button", nil, timeline)
		button:SetHeight(timelineRowHeight)
		button.selection = Style.Selection(button, "gold", 0.14)
		Style.AddHighlight(button, 0.04)
		button.label = Style.Text(button, Style.size.body, "textDim")
		button.label:SetPoint("LEFT", 8, 0)
		button:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			handlers.OpenPiece(self.rowKey, nil)
		end)
		rowButtons[index] = button
		return button
	end
	-- A block: a flat dark fill; the picked level's block is raised (lighter, a thin gold light on its top edge and a
	-- soft shadow under it).
	local function blockAt(index)
		local block = blocks[index]
		if block then return block end
		block = CreateFrame("Button", nil, timeline)
		block:SetHeight(timelineRowHeight - 2)
		block:SetFrameLevel(timeline:GetFrameLevel() + 3)
		block.fill = Style.RoundedFill(block, Style.radius.control)
		block.edge = Style.Fill(block, "BORDER", "gold", 0.6)
		block.edge:SetHeight(1)
		block.edge:SetPoint("TOPLEFT", 4, 0)
		block.edge:SetPoint("TOPRIGHT", -4, 0)
		block.shadow = Style.Fill(block, "BACKGROUND", "ink", 0.5)
		block.shadow:SetHeight(2)
		block.shadow:SetPoint("TOPLEFT", block, "BOTTOMLEFT", 3, 0)
		block.shadow:SetPoint("TOPRIGHT", block, "BOTTOMRIGHT", -3, 0)
		Style.AddHighlight(block, 0.06)
		block.icon = Style.Icon(block, 22)
		block.icon:SetPoint("LEFT", 5, 0)
		-- A piece you have: a small green check on its icon's corner.
		block.owned = CreateFrame("Frame", nil, block)
		block.owned:SetSize(12, 12)
		block.owned:SetPoint("CENTER", block.icon, "BOTTOMRIGHT", -1, 1)
		block.owned:SetFrameLevel(block:GetFrameLevel() + 2)
		Style.Pill(block.owned, 12, "green", 1)
		Style.Glyph(block.owned, "check", 9, "ink"):SetPoint("CENTER")
		block.name = Style.Text(block, Style.size.body)
		block.name:SetPoint("LEFT", block.icon, "RIGHT", 6, 0)
		block:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			if IsModifiedClick() then HandleModifiedItemClick(self.link or itemLink(self.itemID)) return end
			handlers.OpenPiece(self.rowKey, self.entryKey)
		end)
		block:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if self.link then
				GameTooltip:SetHyperlink(self.link)
			elseif self.itemKey and GameTooltip.SetItemKey then
				-- A listing: the game's tooltip of an AH group has no suffix stats; the planner's amounts stand in.
				GameTooltip:SetItemKey(self.itemKey.itemID, self.itemKey.itemLevel, self.itemKey.itemSuffix)
				Style.AddTooltipBlock({ { statsText(self.stats), nil, "green" } })
			else
				GameTooltip:SetItemByID(self.itemID)
			end
			Style.AddTooltipBlock({ { self.finish > self.start and ("Level " .. self.start .. " to " .. self.finish) or ("Level " .. self.start), nil, "textDim" } })
		end)
		block:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(block)
		blocks[index] = block
		return block
	end
	-- info: rows ({ key, blocks }), from (the first level shown), firstLevel, lastLevel, nowLevel, pickedLevel, openRowKey
	-- and blocksVersion. Returns the height it takes.
	local drawnKey
	function timeline.Draw(info, width)
		-- A redraw with the same blocks and levels (most redraws at the AH) changes nothing.
		local key = info.from .. ":" .. info.pickedLevel .. ":" .. info.rangeFrom .. ":" .. info.nowLevel .. ":" .. tostring(info.openRowKey) .. ":" .. width
			.. ":" .. tostring(info.blocksVersion)
		if key == drawnKey then return timeline:GetHeight() end
		drawnKey = key
		local plotLeft, plotRight = timelineLabelWidth + arrowSize, width - arrowSize
		local levelWidth = (plotRight - plotLeft) / timelineLevels
		local to = info.from + timelineLevels - 1
		local function levelX(level) return plotLeft + (level - info.from) * levelWidth end
		back:SetEnabled(info.from > info.firstLevel)
		back:SetAlpha(info.from > info.firstLevel and 1 or 0.3)
		forward:SetEnabled(to < info.lastLevel)
		forward:SetAlpha(to < info.lastLevel and 1 or 0.3)
		local height = timelineAxisHeight + #info.rows * timelineRowHeight
		for index, button in ipairs(levelButtons) do
			local level = info.from + index - 1
			button.level = level
			button:SetShown(level <= info.lastLevel)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", levelX(level) + 1, -2)
			button:SetWidth(levelWidth - 2)
			button.label:SetText(tostring(level))
			button.isPicked = level == info.pickedLevel
			if button:IsMouseOver() then paintLevelHover(button) else paintLevelButton(button) end
			local isInRange = level >= info.rangeFrom and level <= info.rangeTo
			Style.SetTextColor(button.label, level == info.pickedLevel and "ink" or (level == info.nowLevel or isInRange) and "gold" or "faint")
			local gridLine = gridLines[index]
			gridLine:SetShown(index > 1 and level <= info.lastLevel)
			gridLine:ClearAllPoints()
			gridLine:SetPoint("TOPLEFT", levelX(level), -timelineAxisHeight)
			gridLine:SetHeight(math.max(1, height - timelineAxisHeight))
			gridLine:SetAlpha(level % 5 == 0 and 2 or 1)
		end
		local rangeFirst, rangeLast = math.max(info.rangeFrom, info.from), math.min(info.rangeTo, to)
		rangePill:SetShown(rangeFirst < rangeLast)
		rangePill:ClearAllPoints()
		rangePill:SetPoint("TOPLEFT", levelX(rangeFirst) + 2, -1)
		rangePill:SetWidth(math.max(1, (rangeLast - rangeFirst + 1) * levelWidth - 4))
		timeline.rangeFrom, timeline.rangeTo = info.rangeFrom, info.rangeTo
		timeline.geometry = { from = info.from, plotLeft = plotLeft, levelWidth = levelWidth, nowLevel = info.nowLevel, lastLevel = info.lastLevel }
		grip:SetShown(info.rangeTo >= info.nowLevel and info.rangeTo >= info.from and info.rangeTo <= to)
		grip:ClearAllPoints()
		grip:SetPoint("CENTER", timeline, "TOPLEFT", levelX(info.rangeTo + 1) - 2, -(timelineAxisHeight / 2) + 1)
		nowLine:SetShown(info.nowLevel >= info.from and info.nowLevel <= to)
		nowLine:ClearAllPoints()
		nowLine:SetPoint("TOPLEFT", levelX(info.nowLevel) + levelWidth / 2 - 1, -timelineAxisHeight + 2)
		nowLine:SetHeight(math.max(1, height - timelineAxisHeight))
		local blockCount = 0
		for rowIndex, row in ipairs(info.rows) do
			local y = timelineAxisHeight + (rowIndex - 1) * timelineRowHeight
			local button = rowButtonAt(rowIndex)
			button.rowKey = row.key
			button:Show()
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", 0, -y)
			-- The whole row opens its slot, so an empty one has a place to click; the blocks lie over it.
			button:SetWidth(plotRight)
			button.label:SetText(rowLabel(row.key))
			button.selection:SetShown(row.key == info.openRowKey)
			for _, piece in ipairs(row.blocks) do
				local first, last = math.max(piece.start, info.from), math.min(piece.finish, to)
				if first <= last then
					blockCount = blockCount + 1
					local block = blockAt(blockCount)
					block.rowKey, block.entryKey, block.itemID, block.link = row.key, piece.entry.key, piece.entry.item.itemID, piece.entry.link
					block.itemKey, block.stats = piece.entry.item.itemKey, piece.entry.item.stats
					block.start, block.finish = piece.start, piece.finish
					block:Show()
					block:ClearAllPoints()
					block:SetPoint("TOPLEFT", levelX(first) + 1, -y - 1)
					local blockWidth = (last - first + 1) * levelWidth - 2
					block:SetWidth(blockWidth)
					local nameText, quality = entryName(piece.entry)
					block.icon:SetIcon(C_Item.GetItemIconByID(piece.entry.item.itemID), quality)
					block.owned:SetShown(info.isOwned(piece.entry))
					-- The name only where it fits whole: a short block shows its icon, the tooltip names it.
					if block.measuredText ~= nameText then
						block.measuredText, block.nameWidth = nameText, nameText and Style.StringWidth(measure, nameText) or 0
					end
					local fits = nameText and block.nameWidth + 5 + 22 + 6 + 8 <= blockWidth
					block.name:SetText(fits and nameText or "")
					setQualityColor(block.name, quality)
					local isRaised = piece.start <= info.rangeTo and piece.finish >= info.rangeFrom
					block.isRaised = isRaised
					block.fill:SetColor(isRaised and "timelineRaised" or "timelineBlock", 1)
					block.edge:SetShown(isRaised)
					block.shadow:SetShown(isRaised)
				end
			end
		end
		for index = #info.rows + 1, #rowButtons do rowButtons[index]:Hide() end
		for index = blockCount + 1, #blocks do blocks[index]:Hide() end
		timeline:SetHeight(height)
		return height
	end
	return timeline
end

----------------------------------------------------------------------------------------------------
-- The slot popover: every piece of a row from level 1 to 60, to tick
----------------------------------------------------------------------------------------------------
local slotPopoverWidth, rowPadding, rowIconSize, levelColumn, upgradeBarWidth, upgradeTextWidth, costColumn = 720, 10, 36, 30, 150, 58, 84
-- The plus or check at a row's right end.
local markSize, markColumn = 26, 36
local foldHeight, segmentHeight = 40, 24
-- An unpicked row worse than the piece above it fades back, so the eye skips it; the mouse brings it back.
local dimmedRowAlpha, slideSeconds = 0.4, 0.16
-- The chip of how a piece is had, when nothing says you have it.
local sourceChipLabels = { ah = "AH", quest = "Quest", drop = "Dungeon drop", rare = "Rare elite", vendor = "Vendor" }

-- The dungeons the plan's drops come from, kept on the timeline: a quest there needs the dungeon run too.
local function dungeonNames(timeline)
	if timeline.dungeonNames then return timeline.dungeonNames end
	local names = {}
	for _, band in ipairs(timeline.bands) do
		for _, list in ipairs({ band.items, band.alternatives or {} }) do
			for _, item in ipairs(list) do
				if item.source and item.source.dungeon then names[item.source.dungeon] = true end
			end
		end
	end
	timeline.dungeonNames = names
	return names
end

-- How hard a piece you do not have is to get: nil when you can buy or craft it, "quest" for an open-world quest's
-- reward, "hard" for a drop or rare that binds on pickup and a dungeon quest's reward.
local function pieceTier(option, timeline)
	local source = option.source or {}
	if option.place or option.isSold or not Planner.IsHardToGet({ source = source }) then return nil end
	local dungeons = dungeonNames(timeline)
	local place = source.where or (source.text and source.text:match(", ([^,]+)$"))
	if source.kind == "quest" and not source.dungeon and not dungeons[place] then return "quest" end
	return "hard"
end

-- The color of an upgrade by its size; a worse piece is red.
local function upgradeColor(percent)
	if percent < 0 then return "worse" end
	if percent < 0.10 then return "upgradeSmall" end
	if percent < 0.25 then return "upgradeMedium" end
	if percent < 0.50 then return "upgradeLarge" end
	return "upgradeHuge"
end
local function percentText(percent, upgrade)
	if percent == math.huge then return string.format("+%.1f", upgrade) end
	local rounded = math.floor(math.abs(percent) * 100 + 0.5)
	if rounded == 0 then return "0%" end
	-- Against a starter piece: the size says enough, and the number must fit its column.
	if rounded > 999 then return percent > 0 and ">999%" or "<-999%" end
	return (percent > 0 and "+" or "-") .. rounded .. "%"
end

-- What the plan's score counts in: the stat its weights count as 1 ("spell power"), else "score".
local function scoreUnit(weights)
	for _, stat in ipairs(statLabels) do
		if weights and weights[stat[1]] == 1 then return stat[2] end
	end
	return "score"
end

-- Two gold chevrons: apart (unfold) or toward each other with a gap between them (fold again).
local function createFoldIcon(parent, isInward)
	local icon = CreateFrame("Frame", nil, parent)
	icon:SetSize(14, 18)
	local top = Style.Glyph(icon, "chevron", 14, "gold")
	top:SetPoint("CENTER", 0, isInward and 6 or 4)
	top:SetRotation(isInward and 0 or math.pi)
	local bottom = Style.Glyph(icon, "chevron", 14, "gold")
	bottom:SetPoint("CENTER", 0, isInward and -6 or -4)
	bottom:SetRotation(isInward and math.pi or 0)
	return icon
end

-- A fold button raised like a timeline block: a lighter fill, a thin gold line on its top edge and a soft shadow.
-- Its chevrons and what it holds.
local foldButtonHeight = 30
local function createFoldButton(parent, isInward)
	local button = CreateFrame("Button", nil, parent)
	button:SetHeight(foldButtonHeight)
	Style.RoundedFill(button, Style.radius.control):SetColor("timelineRaised", 1)
	local edge = Style.Fill(button, "BORDER", "gold", 0.6)
	edge:SetHeight(1)
	edge:SetPoint("TOPLEFT", 4, 0)
	edge:SetPoint("TOPRIGHT", -4, 0)
	local shadow = Style.Fill(button, "BACKGROUND", "ink", 0.5)
	shadow:SetHeight(2)
	shadow:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 3, 0)
	shadow:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", -3, 0)
	Style.AddHighlight(button, 0.08)
	button.icon = createFoldIcon(button, isInward)
	button.icon:SetPoint("LEFT", 10, 0)
	button.label = Style.Text(button, Style.size.caption, "text")
	button.label:SetPoint("LEFT", 30, 0)
	return button
end

-- handlers: Close(), Toggle(choice), Choose(choice, optionKey), Unfold(groupKey), Fold(groupKey), Add(itemID).
local function buildSlotPopover(parent, card, handlers)
	local popover = CreateFrame("Frame", nil, parent)
	popover:SetFrameLevel(parent:GetFrameLevel() + 60)
	-- Over the upgrades and the last levels, so the levels you shop for and the shopping list stay in view.
	popover:SetWidth(slotPopoverWidth)
	popover:SetPoint("TOPRIGHT", card)
	popover:SetPoint("BOTTOMRIGHT", card)
	popover:EnableMouse(true)
	Style.Popover(popover)
	Style.Border(popover, "white", 0.09)
	popover:Hide()
	local catcher = CreateFrame("Button", nil, parent)
	catcher:SetAllPoints(parent)
	catcher:SetFrameLevel(parent:GetFrameLevel() + 55)
	catcher:SetScript("OnClick", function() handlers.Close() end)
	catcher:Hide()
	popover.catcher = catcher
	popover.icon = Style.Icon(popover, 32)
	popover.icon:SetPoint("TOPLEFT", 16, -14)
	popover.title = Style.Text(popover, Style.size.body, "gold", true)
	popover.title:SetPoint("LEFT", popover.icon, "RIGHT", 12, 0)
	local close = Style.GlyphButton(popover, "close", function() handlers.Close() end)
	close:SetPoint("TOPRIGHT", -10, -16)
	-- Add an item: a typed name lists the matching pieces, a Shift-clicked or dropped one goes in at once.
	popover.addField = Style.EditBox(popover, "Add an item: type a name or Shift-click one")
	popover.addField:SetPoint("TOPLEFT", 16, -58)
	popover.addField:SetPoint("TOPRIGHT", -16, -58)
	local captions = {}
	for index, text in ipairs({ "Level", "Item", "Upgrade", "Cost" }) do
		captions[index] = Style.Text(popover, Style.size.caption, "faint")
		captions[index]:SetText(text)
	end
	captions[1]:SetPoint("TOPLEFT", 16, -104)
	captions[2]:SetPoint("TOPLEFT", 16 + levelColumn + 12, -104)
	captions[4]:SetPoint("TOPRIGHT", -26 - markColumn, -104)
	local captionLine = Style.Hairline(popover)
	captionLine:SetPoint("TOPLEFT", 0, -126)
	captionLine:SetPoint("TOPRIGHT", 0, -126)
	local area = Style.ScrollArea(popover)
	area:SetPoint("TOPLEFT", 6, -128)
	area:SetPoint("BOTTOMRIGHT", -14, 8)
	local list = area.content
	local measure = Style.Text(popover, Style.size.body)
	measure:Hide()
	local rows, folds, groups, suggestions = {}, {}, {}, {}

	local function segmentAt(row, index)
		local segment = row.segments[index]
		if segment then return segment end
		segment = CreateFrame("Button", nil, row)
		segment:SetHeight(segmentHeight)
		segment.pill = Style.Pill(segment, segmentHeight, "white", 0.05)
		segment.label = Style.Text(segment, Style.size.caption, "textDim")
		segment.label:SetPoint("CENTER")
		function segment.Paint(isHovered)
			segment.pill:SetColor(segment.isChosen and "gold" or "white", (segment.isChosen and 0.22 or 0.05) + (isHovered and 0.08 or 0))
		end
		segment:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			handlers.Choose(row.choice, self.optionKey)
		end)
		segment:SetScript("OnEnter", function(self)
			self.Paint(true)
			if not self.extraLines then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.title)
			Style.AddTooltipBlock(self.extraLines)
			Style.ShowTooltip()
		end)
		segment:SetScript("OnLeave", function(self)
			self.Paint(false)
			GameTooltip:Hide()
		end)
		keepRowLit(segment, row)
		row.segments[index] = segment
		return segment
	end
	local function chipAt(row, index)
		local chip = row.chips[index] or Style.Chip(row, "neutral")
		row.chips[index] = chip
		return chip
	end
	local function rowAt(index)
		local row = rows[index]
		if row then return row end
		row = CreateFrame("Button", nil, list)
		row.isSlotPopoverRow = true
		Style.AddHighlight(row, 0.04)
		row.level = Style.Text(row, Style.size.body, "textDim")
		row.level:SetJustifyH("RIGHT")
		row.level:SetWidth(levelColumn)
		row.icon = Style.Icon(row, rowIconSize)
		row.name = Style.Wrap(Style.Text(row, Style.size.body))
		row.sub = Style.Wrap(Style.Text(row, Style.size.body, "textDim"))
		row.chips, row.segments = {}, {}
		row.track = Style.RoundedFill(CreateFrame("Frame", nil, row), 6)
		row.trackFrame = row.track.frame
		row.trackFrame:SetSize(upgradeBarWidth, 12)
		row.track:SetColor("white", 0.05)
		row.centerMark = Style.Fill(row.trackFrame, "ARTWORK", "white", 0.18)
		row.centerMark:SetSize(2, 18)
		row.centerMark:SetPoint("CENTER")
		row.bar = Style.Fill(row.trackFrame, "BORDER", "upgradeSmall", 1)
		row.bar:SetHeight(12)
		row.upgrade = Style.Text(row, Style.size.body, "upgradeSmall", true)
		row.cost = Style.Wrap(Style.Text(row, Style.size.body, "text", true))
		row.cost:SetJustifyH("RIGHT")
		-- A plus to pick the piece, a gold check on a picked one; the click is the whole row's.
		row.mark = Style.PickMark(row, markSize)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if button == "RightButton" then searchOptionAtAuction(self.option, self.band) return end
			if IsModifiedClick() then HandleModifiedItemClick(self.choice.entry.link or self.option.link or itemLink(self.option.itemID)) return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			handlers.Toggle(self.choice)
		end)
		row:HookScript("OnEnter", function(self)
			self:SetAlpha(1)
			local option = self.choice.entry.link and { link = self.choice.entry.link, itemID = self.option.itemID } or self.option
			showOptionTooltip(self, option, self.choice.entry.item, "ANCHOR_LEFT")
			if self.extraLines and #self.extraLines > 0 then Style.AddTooltipBlock(self.extraLines) end
		end)
		row:SetScript("OnLeave", function(self)
			self:SetAlpha(self.isDimmed and dimmedRowAlpha or 1)
			GameTooltip:Hide()
		end)
		rows[index] = row
		return row
	end
	-- A fold: a thin line with a centered pill that says what it holds.
	local function foldAt(index)
		local fold = folds[index]
		if fold then return fold end
		fold = CreateFrame("Frame", nil, list)
		fold:SetHeight(foldHeight)
		fold.button = createFoldButton(fold, false)
		fold.button:SetPoint("CENTER")
		-- The thin line on both sides of the pill.
		local leftLine = Style.Fill(fold, "BACKGROUND", "white", 0.08)
		leftLine:SetHeight(1)
		leftLine:SetPoint("LEFT", 0, 0)
		leftLine:SetPoint("RIGHT", fold.button, "LEFT", -6, 0)
		local rightLine = Style.Fill(fold, "BACKGROUND", "white", 0.08)
		rightLine:SetHeight(1)
		rightLine:SetPoint("LEFT", fold.button, "RIGHT", 6, 0)
		rightLine:SetPoint("RIGHT", 0, 0)
		fold.button:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			popover.openingGroupKey = self.groupKey
			handlers.Unfold(self.groupKey)
		end)
		fold.button:Show()
		folds[index] = fold
		return fold
	end
	-- An open gap: its rows on a slightly darker ground, a small pill on its top edge folds it again.
	local function groupAt(index)
		local group = groups[index]
		if group then return group end
		group = CreateFrame("Frame", nil, list)
		group.fill = Style.RoundedFill(group, Style.radius.card)
		group.fill:SetColor("ink", 0.22)
		-- The rows of an open gap are its children, so its height can slide them in and out.
		group:SetClipsChildren(true)
		group.isSlotGap = true
		group.button = createFoldButton(list, true)
		group.button:SetPoint("CENTER", group, "TOP", 0, 0)
		group.button:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
			popover.Slide(self.group, false, function() handlers.Fold(self.groupKey) end)
		end)
		group.button.group = group
		groups[index] = group
		return group
	end

	-- Lays out one piece row at y; returns its height.
	local function layoutRow(row, look, width, y, parentFrame)
		local textLeft = levelColumn + 12 + rowIconSize + 12
		local upgradeLeft = width - markColumn - costColumn - 16 - upgradeBarWidth - 8 - upgradeTextWidth
		local textWidth = upgradeLeft - 16 - textLeft
		row.choice, row.option, row.band, row.extraLines = look.choice, look.option, look.band, look.extraLines
		if row:GetParent() ~= parentFrame then row:SetParent(parentFrame) end
		row:Show()
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", 0, -y)
		row:SetWidth(width)
		row.level:SetText(tostring(look.choice.start))
		local percent = look.choice.percent
		row.isDimmed = not look.choice.isTicked and (look.isOutOfReach or (percent ~= nil and percent < -0.005))
		row:SetAlpha(row.isDimmed and not row:IsMouseOver() and dimmedRowAlpha or 1)
		-- A drop or dungeon quest piece is grayed: icon, name and upgrade.
		local isHard = look.tier == "hard"
		row.icon:SetIcon(C_Item.GetItemIconByID(look.choice.entry.item.itemID), not isHard and look.quality or nil)
		row.icon.texture:SetDesaturated(isHard)
		row.name:SetWidth(textWidth)
		row.name:SetText(look.nameText)
		if isHard then Style.SetTextColor(row.name, "faint") else setQualityColor(row.name, look.quality) end
		local top = rowPadding
		local nameHeight = textHeight(lineCount(measure, look.nameText, textWidth))
		row.name:ClearAllPoints()
		row.name:SetPoint("TOPLEFT", textLeft, -top)
		-- The chips, then the AH or Craft choice, then the source text, a new line when the next one does not fit.
		local x, chipY = 0, top + nameHeight + 4
		local function place(frame, frameWidth)
			if x > 0 and x + frameWidth > textWidth then x, chipY = 0, chipY + 28 end
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", textLeft + x, -chipY)
			x = x + frameWidth + 6
		end
		for index, chipLook in ipairs(look.chips) do
			local chip = chipAt(row, index)
			chip:Set(chipLook[1], chipLook[2])
			chip:Show()
			place(chip, chip:GetWidth())
		end
		for index = #look.chips + 1, #row.chips do row.chips[index]:Hide() end
		for index, segmentLook in ipairs(look.segments or {}) do
			local segment = segmentAt(row, index)
			segment.optionKey, segment.title, segment.extraLines = segmentLook.optionKey, segmentLook.label, segmentLook.extraLines
			segment.label:SetText(segmentLook.label .. "  " .. segmentLook.costText)
			Style.SetTextColor(segment.label, segmentLook.isChosen and "goldHover" or "textDim")
			segment.isChosen = segmentLook.isChosen
			segment.Paint(segment:IsMouseOver())
			local segmentWidth = textWidthOf(measure, segmentLook.label .. "  " .. segmentLook.costText) + 20
			segment:SetWidth(segmentWidth)
			segment:Show()
			place(segment, segmentWidth)
		end
		for index = #(look.segments or {}) + 1, #row.segments do row.segments[index]:Hide() end
		local hasLine = #look.chips > 0 or (look.segments and #look.segments > 0)
		local bottom = hasLine and chipY + 24 or top + nameHeight
		row.sub:SetShown(look.subText ~= nil)
		if look.subText then
			local subWidth = textWidthOf(measure, look.subText)
			row.sub:ClearAllPoints()
			if hasLine and x + subWidth <= textWidth then
				row.sub:SetWidth(textWidth - x)
				row.sub:SetPoint("TOPLEFT", textLeft + x + 2, -(chipY + 2))
			else
				row.sub:SetWidth(textWidth)
				row.sub:SetPoint("TOPLEFT", textLeft, -(bottom + 4))
				bottom = bottom + 4 + textHeight(lineCount(measure, look.subText, textWidth))
			end
			row.sub:SetText(look.subText)
		end
		local height = math.max(bottom + rowPadding, rowIconSize + 2 * rowPadding)
		row:SetHeight(height)
		local middle = math.floor(height / 2)
		row.level:ClearAllPoints()
		row.level:SetPoint("LEFT", row, "TOPLEFT", 0, -middle)
		row.icon:ClearAllPoints()
		row.icon:SetPoint("LEFT", row, "TOPLEFT", levelColumn + 12, -middle)
		-- The upgrade on a two-way bar: right of the centre mark for better, left in red for worse, up to 100%.
		row.trackFrame:SetShown(percent ~= nil)
		row.upgrade:SetShown(percent ~= nil)
		if percent then
			local colorName = isHard and "faint" or upgradeColor(percent)
			local half = upgradeBarWidth / 2
			local length = math.floor(half * math.min(1, math.abs(percent)) + 0.5)
			row.bar:SetShown(length > 0)
			row.bar:SetWidth(math.max(1, length))
			local rgb = Style.color[colorName]
			row.bar:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
			row.bar:ClearAllPoints()
			if percent >= 0 then row.bar:SetPoint("LEFT", row.trackFrame, "LEFT", half, 0)
			else row.bar:SetPoint("RIGHT", row.trackFrame, "LEFT", half, 0) end
			row.trackFrame:ClearAllPoints()
			row.trackFrame:SetPoint("LEFT", row, "TOPLEFT", upgradeLeft, -middle)
			row.upgrade:SetText(percentText(percent, look.choice.upgrade))
			Style.SetTextColor(row.upgrade, math.abs(percent) < 0.005 and "faint" or colorName)
			row.upgrade:ClearAllPoints()
			row.upgrade:SetPoint("LEFT", row, "TOPLEFT", upgradeLeft + upgradeBarWidth + 8, -middle)
		end
		row.cost:SetText(look.cost)
		row.cost:SetWidth(costColumn)
		row.cost:ClearAllPoints()
		row.cost:SetPoint("RIGHT", row, "TOPRIGHT", -8 - markColumn, -middle)
		row.mark:ClearAllPoints()
		row.mark:SetPoint("RIGHT", row, "TOPRIGHT", -6, -middle)
		row.mark:SetShown(not (look.choice.isTicked and look.choice.entry.isWorn))
		row.mark:SetPicked(look.choice.isTicked)
		return height
	end

	-- The suggestions under the add field: the matching pieces of the slot, a click adds one.
	local suggestionBox = CreateFrame("Frame", nil, popover)
	suggestionBox:SetFrameLevel(popover:GetFrameLevel() + 20)
	suggestionBox:SetPoint("TOPLEFT", popover.addField, "BOTTOMLEFT", 0, -4)
	suggestionBox:SetPoint("TOPRIGHT", popover.addField, "BOTTOMRIGHT", 0, -4)
	Style.RoundedFill(suggestionBox, Style.radius.control):SetColor("panel3", 1)
	Style.RoundedBorder(suggestionBox, Style.radius.control, "white", 0.12)
	suggestionBox:Hide()
	local function suggestionAt(index)
		local button = suggestions[index]
		if button then return button end
		button = CreateFrame("Button", nil, suggestionBox)
		button:SetHeight(36)
		button:SetPoint("TOPLEFT", 4, -4 - (index - 1) * 36)
		button:SetPoint("TOPRIGHT", -4, -4 - (index - 1) * 36)
		Style.AddHighlight(button, 0.08)
		button.icon = Style.Icon(button, 24)
		button.icon:SetPoint("LEFT", 6, 0)
		button.name = Style.Text(button, Style.size.body)
		button.name:SetPoint("LEFT", button.icon, "RIGHT", 10, 0)
		button.level = Style.Text(button, Style.size.body, "textDim")
		button.level:SetPoint("RIGHT", -10, 0)
		button:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			handlers.Add(self.itemID)
		end)
		suggestions[index] = button
		return button
	end
	-- matches: { itemID, name, quality, level }; nil or empty hides the box.
	function popover.ShowSuggestions(matches)
		suggestionBox:SetShown(matches ~= nil and #matches > 0)
		for index, match in ipairs(matches or {}) do
			local button = suggestionAt(index)
			button.itemID = match.itemID
			button.icon:SetIcon(C_Item.GetItemIconByID(match.itemID), match.quality)
			button.name:SetText(match.name)
			setQualityColor(button.name, match.quality)
			button.level:SetText(match.level and match.level > 1 and ("Level " .. match.level) or "")
			button:Show()
		end
		for index = #(matches or {}) + 1, #suggestions do suggestions[index]:Hide() end
		suggestionBox:SetHeight(8 + 36 * #(matches or {}))
	end

	-- info: rowKey, title, icon, quality, items ({ kind = "row", look } or { kind = "fold", groupKey, label } or
	-- { kind = "group", groupKey, label, looks }), scrollToKey.
	local drawnRowKey
	function popover.Open(info)
		popover.title:SetText(info.title:upper())
		-- An empty slot has no icon to show.
		popover.icon:SetShown(info.icon ~= nil)
		if info.icon then popover.icon:SetIcon(info.icon, info.quality) end
		popover.title:ClearAllPoints()
		if info.icon then popover.title:SetPoint("LEFT", popover.icon, "RIGHT", 12, 0) else popover.title:SetPoint("TOPLEFT", 16, -22) end
		local width = slotPopoverWidth - 20
		local upgradeLeft = width - markColumn - costColumn - 16 - upgradeBarWidth - 8 - upgradeTextWidth
		captions[3]:ClearAllPoints()
		captions[3]:SetPoint("TOPLEFT", 6 + upgradeLeft + upgradeBarWidth / 2 - 26, -104)
		local y, rowCount, foldCount, groupCount, scrollY = 0, 0, 0, 0, nil
		-- Every frame placed on the list with its y, so a sliding gap can move the ones under it.
		local placed = {}
		local openingGroup
		for _, item in ipairs(info.items) do
			if item.kind == "row" then
				rowCount = rowCount + 1
				if item.look.choice.entry.key == info.scrollToKey then scrollY = y end
				local row = rowAt(rowCount)
				placed[#placed + 1] = { frame = row, y = y }
				y = y + layoutRow(row, item.look, width, y, list)
			elseif item.kind == "fold" then
				foldCount = foldCount + 1
				local fold = foldAt(foldCount)
				placed[#placed + 1] = { frame = fold, y = y }
				fold:Show()
				fold:ClearAllPoints()
				fold:SetPoint("TOPLEFT", 0, -y)
				fold:SetWidth(width)
				local button = fold.button
				button.groupKey = item.groupKey
				button.label:SetText(item.label)
				button:SetWidth(30 + textWidthOf(measure, item.label) + 14)
				y = y + foldHeight
			else
				groupCount = groupCount + 1
				local group = groupAt(groupCount)
				local groupTop = y + 18
				y = groupTop + foldButtonHeight / 2 + 4
				group:SetFrameLevel(list:GetFrameLevel())
				for _, look in ipairs(item.looks) do
					rowCount = rowCount + 1
					if look.choice.entry.key == info.scrollToKey then scrollY = y end
					y = y + layoutRow(rowAt(rowCount), look, width, y - groupTop, group)
				end
				y = y + 6
				group:Show()
				group:ClearAllPoints()
				group:SetPoint("TOPLEFT", 0, -groupTop)
				group:SetWidth(width)
				group.fullHeight = y - groupTop
				group:SetHeight(group.fullHeight)
				placed[#placed + 1] = { frame = group, y = groupTop, isGroup = true }
				local button = group.button
				button.groupKey = item.groupKey
				button.label:SetText(item.label)
				button:SetWidth(30 + textWidthOf(measure, button.label:GetText()) + 14)
				button:Show()
				button:SetFrameLevel(list:GetFrameLevel() + 10)
				if item.groupKey == popover.openingGroupKey then openingGroup = group end
				y = y + 4
			end
		end
		for index = rowCount + 1, #rows do rows[index]:Hide() end
		for index = foldCount + 1, #folds do folds[index]:Hide() end
		for index = groupCount + 1, #groups do
			groups[index]:Hide()
			groups[index].button:Hide()
		end
		popover.placed, popover.contentHeight = placed, y
		area:SetContentHeight(y)
		-- A new row opens scrolled to the clicked piece; a redraw keeps the scroll.
		if drawnRowKey ~= info.rowKey or info.scrollToKey then
			area:SetVerticalScroll(math.max(0, math.min((scrollY or 0) - 48, y - area:GetHeight())))
			area:SetContentHeight(y)
		end
		drawnRowKey = info.rowKey
		popover:Show()
		catcher:Show()
		popover.openingGroupKey = nil
		if openingGroup then
			popover.Slide(openingGroup, true)
		elseif popover.slideStep then
			-- A redraw while a gap slides: the rows were placed in full, so the slide puts them back where it is.
			popover.slideStep(nil, nil, true)
		end
	end

	-- A gap slides open from nothing, or shut to nothing before it folds; what is under it follows. The OnUpdate runs
	-- only while it slides.
	local slider = CreateFrame("Frame", nil, popover)
	function popover.Slide(group, isOpening, onDone)
		-- Nothing animates in combat: a gap opens at once, a fold folds at once.
		if InCombatLockdown() then
			if onDone then onDone() end
			return
		end
		local startedAt, slideRowKey, slideGroupKey = GetTime(), drawnRowKey, group.button.groupKey
		local function place(shown)
			local delta = group.fullHeight - shown
			local isAfter = false
			for _, entry in ipairs(popover.placed or {}) do
				if isAfter then
					entry.frame:ClearAllPoints()
					entry.frame:SetPoint("TOPLEFT", 0, -(entry.y - delta))
				end
				if entry.frame == group then isAfter = true end
			end
			group:SetHeight(math.max(1, shown))
			group.button:SetShown(shown > foldButtonHeight / 2 or not isOpening)
			area:SetContentHeight(popover.contentHeight - delta)
		end
		place(isOpening and 0 or group.fullHeight)
		function popover.slideStep(_, _, isRedraw)
			-- A fight that starts while it slides ends the slide at once.
			local progress = InCombatLockdown() and 1 or math.min(1, (GetTime() - startedAt) / slideSeconds)
			local eased = 1 - (1 - progress) * (1 - progress)
			if isRedraw and (drawnRowKey ~= slideRowKey or group.button.groupKey ~= slideGroupKey or not group:IsShown()) then
				-- The redraw took the gap away or showed another slot: the slide ends without its fold.
				slider:SetScript("OnUpdate", nil)
				popover.slideStep = nil
				return
			end
			place(group.fullHeight * (isOpening and eased or 1 - eased))
			if progress >= 1 and not isRedraw then
				slider:SetScript("OnUpdate", nil)
				popover.slideStep = nil
				if onDone then onDone() end
			end
		end
		slider:SetScript("OnUpdate", popover.slideStep)
	end
	function popover.Close()
		drawnRowKey = nil
		slider:SetScript("OnUpdate", nil)
		popover.slideStep = nil
		popover.addField:SetText("")
		popover.addField:ClearFocus()
		popover.ShowSuggestions(nil)
		popover:Hide()
		catcher:Hide()
	end
	return popover
end

----------------------------------------------------------------------------------------------------
-- The tab
----------------------------------------------------------------------------------------------------
-- The pieces a typed name can find: the built plans' pieces and your own, per slot, made once per ownership (it follows
-- the bags, the plan and the planned character).
local nameIndex
local function searchablePieces(ownership)
	if nameIndex and nameIndex.ownership == ownership then return nameIndex.pieces end
	local pieces, seen = {}, {}
	local function add(itemID, name)
		if seen[itemID] or not itemID then return end
		local slot = Planner.GearSlotOf(itemID)
		if not slot then return end
		seen[itemID] = true
		pieces[#pieces + 1] = { itemID = itemID, name = name, slot = slot }
	end
	for _, classPlans in pairs(Planner.gearPlans) do
		for _, bands in pairs(classPlans) do
			for _, band in ipairs(bands) do
				for _, item in ipairs(band.items) do if not Planner.IsSuffixPick(item) then add(item.itemID, item.name) end end
				for _, alternative in ipairs(band.alternatives or {}) do add(alternative.itemID, alternative.name) end
			end
		end
	end
	for _, piece in ipairs(ownership.pieces or {}) do add(piece.itemID, C_Item.GetItemInfo(piece.itemID)) end
	nameIndex = { ownership = ownership, pieces = pieces }
	return pieces
end

-- How an upgrade at AH reads, here and in the mini planner: name, quality, slotLabel, gainText, gainColor and priceText.
-- "New": nothing on in that slot. A picked piece AH no longer has: "None".
function Planner.AuctionUpgradeLook(offer, classFile)
	local nameText, quality = entryName(offer.entry)
	return { name = nameText or "", quality = quality, slotLabel = offer.slot == "Ranged" and (Planner.bowClasses[classFile] and "Ranged" or "Wand") or rowLabel(offer.rowKey),
		gainText = offer.isNew and "New" or percentText(offer.percent, offer.upgrade), gainColor = upgradeColor(offer.percent),
		priceText = offer.price and Style.GoldText(offer.price) or Style.Colorize("amber", "None") }
end
-- The game's tooltip of a listing's suffix, and the search by its full name, for the mini planner too.
Planner.ShowGearOptionTooltip, Planner.SearchGearOption = showOptionTooltip, searchOptionAtAuction

-- The upgrades at AH beside the timeline, a row per slot on the timeline's lines (Planner.AuctionUpgrades): the piece, the
-- slot's other upgrades, how much better it is, its price, and a plus to pick it. handlers: Toggle(offer), OpenSlot(rowKey, entryKey).
local upgradesWidth, upgradePriceWidth, upgradeMarkSize = 604, 74, 26
local function buildAuctionUpgrades(parent, handlers)
	local column = CreateFrame("Frame", nil, parent)
	column:SetWidth(upgradesWidth)
	local divider = Style.Fill(column, "BACKGROUND", "white", 0.1)
	divider:SetWidth(1)
	divider:SetPoint("TOPLEFT", 0, 12)
	divider:SetPoint("BOTTOMLEFT", 0, -12)
	column.caption = Style.Caption(column, "Upgrades at AH")
	column.caption:SetPoint("LEFT", column, "TOPLEFT", 16, -timelineAxisHeight / 2)
	local captionArea = CreateFrame("Frame", nil, column)
	captionArea:SetAllPoints(column.caption)
	captionArea:EnableMouse(true)
	Style.SetTooltip(captionArea, function()
		return "Upgrades at AH", "The best buy per slot for the levels you shop for, against what you wear: the cheapest piece with at least two thirds of the best upgrade your gold can buy. Never a quest or a drop."
	end)
	column.empty = Style.Wrap(Style.Text(column, Style.size.body, "textDim"))
	column.empty:SetPoint("TOPLEFT", 16, -timelineAxisHeight - 16)
	column.empty:SetWidth(upgradesWidth - 32)
	local measure = Style.Text(column, Style.size.body)
	measure:Hide()
	local measureCaption = Style.Text(column, Style.size.caption)
	measureCaption:Hide()
	local longestNameRoom
	local rows = {}
	local function rowAt(index)
		local row = rows[index]
		if row then return row end
		row = CreateFrame("Button", nil, column)
		row.isAuctionUpgradeRow = true
		row:SetSize(upgradesWidth - 8, timelineRowHeight)
		Style.AddHighlight(row, 0.05)
		row.icon = Style.Icon(row, 22)
		row.icon:SetPoint("LEFT", 8, 0)
		row.level = Style.Text(row, Style.size.body, "textDim")
		row.level:SetPoint("LEFT", 38, 0)
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("LEFT", 64, 0)
		row.mark = Style.PickMark(row, upgradeMarkSize, true)
		row.mark:SetPoint("RIGHT", -2, 0)
		Style.AddHighlight(row.mark, 0.12)
		row.mark:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			handlers.Toggle(row.offer)
		end)
		keepRowLit(row.mark, row)
		row.price = Style.Text(row, Style.size.body, "text")
		row.price:SetJustifyH("RIGHT")
		row.price:SetWidth(upgradePriceWidth)
		row.price:SetPoint("RIGHT", -upgradeMarkSize - 12, 0)
		row.gain = Style.Text(row, Style.size.body, "upgradeSmall", true)
		row.gain:SetJustifyH("RIGHT")
		row.gain:SetWidth(upgradeTextWidth)
		row.gain:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
		row.trackFrame = CreateFrame("Frame", nil, row)
		row.trackFrame:SetHeight(8)
		row.trackFrame:SetPoint("RIGHT", row.gain, "LEFT", -6, 0)
		row.track = Style.RoundedFill(row.trackFrame, 4)
		row.track:SetColor("white", 0.07)
		row.bar = Style.Fill(row.trackFrame, "BORDER", "upgradeSmall", 1)
		row.bar:SetHeight(8)
		row.bar:SetPoint("LEFT")
		row.more = Style.Text(row, Style.size.caption, "textDim")
		row.more:SetPoint("RIGHT", row.trackFrame, "LEFT", -10, 0)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if button == "RightButton" then searchOptionAtAuction(self.offer.option) return end
			if IsModifiedClick() then HandleModifiedItemClick(itemLink(self.offer.entry.item.itemID)) return end
			handlers.OpenSlot(self.offer.rowKey, self.offer.entry.key)
		end)
		row:HookScript("OnEnter", function(self)
			showOptionTooltip(self, self.offer.option, self.offer.entry.item, "ANCHOR_LEFT")
			Style.AddTooltipBlock({ { string.format("%+.1f %s", self.offer.upgrade, self.offer.isByDps and "DPS" or self.unit), nil, upgradeColor(self.offer.percent) } })
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row.line = Style.Hairline(row)
		row.line:SetPoint("BOTTOMLEFT")
		row.line:SetPoint("BOTTOMRIGHT")
		rows[index] = row
		return row
	end
	-- The widest name and "+N more" seen: the bars only get narrower while prices come in, so nothing moves back and forth.
	local longestName, longestMore = 0, 0
	-- byRow: Planner.AuctionUpgrades; unit: what the score counts in; emptyText: shown when no slot has one.
	function column.Draw(byRow, unit, emptyText, money)
		local rowCount = 0
		for _, offer in pairs(byRow) do
			local nameText = entryName(offer.entry)
			longestName = math.max(longestName, nameText and textWidthOf(measure, nameText) or 0)
			if offer.moreCount > 0 then longestMore = math.max(longestMore, textWidthOf(measureCaption, "+" .. offer.moreCount .. " more") + 10) end
		end
		-- The bar takes what the longest name leaves.
		local barWidth = math.floor(upgradesWidth - 8 - 64 - longestName - longestMore - 16 - upgradeTextWidth - upgradePriceWidth - upgradeMarkSize - 24)
		barWidth = math.min(110, barWidth)
		function longestNameRoom(width)
			return upgradesWidth - 8 - 64 - longestMore - 16 - upgradeTextWidth - upgradePriceWidth - upgradeMarkSize - 24 - math.max(1, width)
		end
		for rowIndex, rowKey in ipairs(allRowKeys) do
			local offer = byRow[rowKey]
			if offer then
				rowCount = rowCount + 1
				local row = rowAt(rowCount)
				row.offer, row.unit = offer, unit
				row:Show()
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 8, -timelineAxisHeight - (rowIndex - 1) * timelineRowHeight)
				local look = Planner.AuctionUpgradeLook(offer)
				row.icon:SetIcon(C_Item.GetItemIconByID(offer.entry.item.itemID), look.quality)
				row.level:SetText(tostring(offer.start))
				row.name:SetText(look.name)
				setQualityColor(row.name, look.quality)
				-- Names are never cut: a very long one takes the place of its "+N more".
				local isMoreShown = offer.moreCount > 0 and longestNameRoom(barWidth) >= textWidthOf(measure, look.name)
				row.more:SetText(isMoreShown and ("+" .. offer.moreCount .. " more") or "")
				row.gain:SetText(look.gainText)
				Style.SetTextColor(row.gain, look.gainColor)
				-- No room for a bar beside a very long name: the number says it.
				row.trackFrame:SetWidth(math.max(1, barWidth))
				row.trackFrame:SetAlpha(barWidth >= 24 and 1 or 0)
				row.bar:SetWidth(math.max(2, barWidth * math.min(1, offer.percent)))
				local rgb = Style.color[look.gainColor]
				row.bar:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
				row.price:SetText(look.priceText)
				Style.SetTextColor(row.price, offer.price and money and offer.price > money and "redHi" or "text")
				row.mark:SetPicked(offer.isPicked)
			end
		end
		for index = rowCount + 1, #rows do rows[index]:Hide() end
		column.empty:SetShown(rowCount == 0)
		column.empty:SetText(emptyText)
	end
	return column
end

function Planner.BuildGearTab(panel)
	-- On top: the plan's gear, the BiS list of a build (BisView.lua), the upgrades from wowsims (UpgradesView.lua), or every
	-- enchant to pick and buy (EnchantShopView.lua). The pick is kept.
	local gearViews = { "gear", "bis", "upgrades", "shop" }
	local viewSwitch = Style.Segment(panel, { "Gear", "BiS", "Upgrades", "Enchant shop" }, function(index)
		Planner.WindowState().gearView = gearViews[index]
		Planner.RefreshWindow()
	end)
	viewSwitch:SetPoint("TOPLEFT")
	local viewTop = -(32 + gap)
	local timelineCard, shoppingCard, enchantCard = Style.Card(panel), Style.Card(panel), Style.Card(panel)
	timelineCard:SetPoint("TOPLEFT", 0, viewTop)
	timelineCard:SetPoint("TOPRIGHT", 0, viewTop)
	enchantCard:SetPoint("TOPRIGHT", timelineCard, "BOTTOMRIGHT", 0, -gap)
	enchantCard:SetPoint("BOTTOMRIGHT")
	enchantCard:SetWidth(enchantWidth)
	shoppingCard:SetPoint("TOPLEFT", timelineCard, "BOTTOMLEFT", 0, -gap)
	shoppingCard:SetPoint("BOTTOMRIGHT", enchantCard, "BOTTOMLEFT", -gap, 0)
	local emptyCard = Style.Card(panel)
	emptyCard:SetPoint("TOPLEFT", 0, viewTop)
	emptyCard:SetPoint("BOTTOMRIGHT")

	local actions = {}
	-- The open slot popover: { rowKey, focusKey, shownKeys, openGroups }; the open enchant popover: { slotName, anchor }.
	-- Neither is saved. shownKeys: the rows outside the folds, fixed while it is open, so a pick never moves a row.
	-- openGroups: the opened folds.
	local slotState, enchantState
	local slotPopover, enchantPopover
	local function closeAll()
		slotState, enchantState = nil, nil
	end
	local function openSlot(rowKey, focusKey)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		slotState = { rowKey = rowKey, focusKey = focusKey, openGroups = {}, isScrollPending = true }
		enchantState = nil
		Planner.RefreshWindow()
	end
	local function openEnchant(slotName, anchor)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		enchantState = { slotName = slotName, anchor = anchor }
		slotState = nil
		Planner.RefreshWindow()
	end
	enchantPopover = buildPopover(panel, actions)
	function actions.ClosePopover()
		closeAll()
		enchantPopover.Close()
		Planner.RefreshWindow()
	end

	-- The shopping list on the left, the same as in Professions, with its button on the right; Check AH on top.
	local measures = {}
	for name, spec in pairs({ body = { Style.size.body }, bodySemibold = { Style.size.body, true }, caption = { Style.size.caption },
		heading = { Style.size.heading, true } }) do
		measures[name] = Style.Text(panel, spec[1], "text", spec[2])
		measures[name]:Hide()
	end
	local shopping = Planner.BuildShoppingColumn(shoppingCard, actions, measures)
	shopping.SetFooterBeside(shoppingFooterWidth)
	local upgradeHandlers = { OpenSlot = openSlot }
	function upgradeHandlers.Toggle(offer)
		Planner.ToggleAuctionUpgrade(plannedGUID, offer)
		Planner.RefreshWindow()
	end
	local auctionUpgrades = buildAuctionUpgrades(timelineCard, upgradeHandlers)
	auctionUpgrades:SetPoint("TOPRIGHT", -12, -12)
	auctionUpgrades:SetPoint("BOTTOMRIGHT", -12, 12)
	-- One Check AH for both: it searches the upgrades and what you picked.
	local checkButton = Style.Button(auctionUpgrades, "Check AH", "secondary", function() shoppingCard.onCheck() end, "auction", 28)
	checkButton:SetPoint("TOPRIGHT")
	Style.SetTooltip(checkButton, function() return "Check AH", shoppingCard.checkTooltip end)
	local barState

	-- The enchants: one row per slot with a chosen enchant or armor kit, the pieces of the shopping range it goes on (a
	-- click skips a piece or takes it back) and the cost of the pieces it goes on. "Enchant" adds a slot.
	-- "Enchants | Alt kit": the card shows the range's enchants or the alt kit (Planner.AltKitRows); the pick is kept.
	local enchantViews = { "enchants", "kit" }
	local enchantSwitch = Style.Segment(enchantCard, { "Enchants", "Alt kit" }, function(index)
		Planner.WindowState().gearEnchantView = enchantViews[index]
		Planner.RefreshWindow()
	end)
	enchantSwitch:SetPoint("TOPLEFT", 12, -10)
	local kitCount = Style.Text(enchantCard, Style.size.body, "text")
	kitCount:SetPoint("TOPRIGHT", -16, -18)
	Style.SetTooltip(kitCount, function() return "Alt kit", "Pieces you wear with their enchant, of the kit's pieces." end)
	local enchantableSlots = {}
	local addEnchant = Style.LinkMenu(enchantCard, "Enchant", "plus", function(menu)
		for _, slotName in ipairs(enchantableSlots) do
			menu:AddButton(slotNames[slotName] or slotName, function() openEnchant(slotName, enchantCard) end)
		end
	end, true)
	addEnchant:SetPoint("TOPRIGHT", -16, -16)
	local enchantArea = Style.ScrollArea(enchantCard)
	enchantArea:SetPoint("TOPLEFT", 12, -50)
	enchantArea:SetPoint("BOTTOMRIGHT", -16, 12)
	local enchantRowFrames = {}
	local function toggleEnchantPiece(piece)
		if piece.state == "done" then return end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		local planSettings = Planner.PlanSettings(plannedGUID)
		planSettings.enchantSkips = planSettings.enchantSkips or {}
		planSettings.enchantSkips[piece.key] = piece.state == "on" or nil
		Planner.planVersion = Planner.planVersion + 1
		Planner.RefreshWindow()
	end
	local function enchantPieceAt(row, index)
		local button = row.pieces[index]
		if button then return button end
		button = CreateFrame("Button", nil, row)
		button:SetSize(enchantPieceSize, enchantPieceSize)
		button.icon = Style.Icon(button, enchantPieceSize)
		button.icon:SetPoint("CENTER")
		button.strike = Style.Fill(button, "OVERLAY", "textDim", 1)
		button.strike:SetSize(enchantPieceSize - 6, 2)
		button.strike:SetPoint("CENTER")
		button.strike:SetRotation(-0.6)
		button.check = CreateFrame("Frame", nil, button)
		button.check:SetSize(14, 14)
		button.check:SetPoint("CENTER", button, "BOTTOMRIGHT", -2, 2)
		Style.Pill(button.check, 14, "green", 1)
		Style.Glyph(button.check, "check", 10, "ink"):SetPoint("CENTER")
		button:SetScript("OnClick", function(self)
			if IsModifiedClick() then HandleModifiedItemClick(self.piece.link or itemLink(self.piece.itemID)) return end
			toggleEnchantPiece(self.piece)
		end)
		button:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if self.piece.link then GameTooltip:SetHyperlink(self.piece.link) else GameTooltip:SetItemByID(self.piece.itemID) end
			local stateText = self.piece.state == "done" and "Has it" or self.piece.state == "off" and "Skipped" or nil
			if stateText then Style.AddTooltipBlock({ { stateText, nil, self.piece.state == "done" and "green" or "textDim" } }) end
			GameTooltip:Show()
		end)
		button:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(button, function(self) return self.piece.itemID end)
		row.pieces[index] = button
		return button
	end
	local function enchantRowAt(index)
		local row = enchantRowFrames[index]
		if row then return row end
		row = CreateFrame("Button", nil, enchantArea.content)
		row:SetHeight(enchantRowHeight)
		Style.AddHighlight(row, 0.04)
		row.icon = Style.Icon(row, 34)
		row.icon:SetPoint("LEFT", 4, 0)
		row.name = Style.Text(row, Style.size.body)
		row.sub = Style.Text(row, Style.size.body, "textDim")
		row.cost = Style.Text(row, Style.size.body, "text")
		row.cost:SetJustifyH("RIGHT")
		row.cost:SetPoint("RIGHT", -6, 0)
		row.cost:SetWidth(enchantCostWidth)
		row.line = Style.Hairline(row)
		row.line:SetPoint("BOTTOMLEFT")
		row.line:SetPoint("BOTTOMRIGHT")
		row.pieces = {}
		row:SetScript("OnClick", function(self) openEnchant(self.slotName, self) end)
		row:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			if self.option.isKit then GameTooltip:SetItemByID(self.option.itemID) else GameTooltip:SetSpellByID(self.option.spellID) end
			if #self.boundLines > 0 then Style.AddTooltipBlock(self.boundLines) end
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		-- A spell enchant has no item to search.
		Planner.SearchItemOnRightClick(row, function(self) return self.option.isKit and self.option.itemID end)
		enchantRowFrames[index] = row
		return row
	end
	local function showEnchantRows(rows)
		local width = enchantArea:GetWidth()
		for index, enchantRow in ipairs(rows) do
			local row = enchantRowAt(index)
			local option = enchantRow.option
			row.slotName, row.option = enchantRow.slotName, option
			row:Show()
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -(index - 1) * enchantRowHeight)
			row:SetWidth(width)
			row.icon:SetIcon(option.isKit and C_Item.GetItemIconByID(option.itemID) or C_Spell.GetSpellTexture(option.spellID))
			local cost = Planner.GearEnchantCost(option, enchantRow.ownership)
			row.boundLines = enchantRow.count > 0 and Planner.BoundReagentLines(cost) or {}
			row.cost:SetText(enchantRow.count == 0 and Style.Colorize("faint", "–") or Planner.GearEnchantCostText(cost, enchantRow.count))
			-- The pieces right to left before the cost; the name and its line fill what is left.
			local x = width - 6 - enchantCostWidth - 12
			for pieceIndex = #enchantRow.pieces, 1, -1 do
				local piece = enchantRow.pieces[pieceIndex]
				local button = enchantPieceAt(row, pieceIndex)
				button.piece = piece
				x = x - enchantPieceSize
				button:ClearAllPoints()
				button:SetPoint("LEFT", x, 0)
				x = x - 6
				button.icon:SetIcon(C_Item.GetItemIconByID(piece.itemID))
				button.icon.texture:SetAlpha(piece.state == "off" and 0.3 or 1)
				button.icon.texture:SetDesaturated(piece.state == "off")
				-- The edge: gold for a piece it goes on, green when it has it, faint when skipped.
				local edgeColor = Style.color[piece.state == "done" and "green" or piece.state == "off" and "faint" or "gold"]
				for _, side in ipairs(button.icon.border) do side:SetColorTexture(edgeColor[1], edgeColor[2], edgeColor[3], 1) end
				button.strike:SetShown(piece.state == "off")
				button.check:SetShown(piece.state == "done")
				button:Show()
			end
			for pieceIndex = #enchantRow.pieces + 1, #row.pieces do row.pieces[pieceIndex]:Hide() end
			local textWidth = math.max(40, x - 4 - 50)
			row.name:ClearAllPoints()
			row.name:SetPoint("TOPLEFT", 50, -7)
			row.name:SetWidth(textWidth)
			row.name:SetText(option.name)
			row.sub:ClearAllPoints()
			row.sub:SetPoint("TOPLEFT", 50, -28)
			row.sub:SetWidth(textWidth)
			row.sub:SetText((slotNames[enchantRow.slotName] or enchantRow.slotName) .. " · " .. option.effect)
			row.line:SetShown(index < #rows)
		end
		for index = #rows + 1, #enchantRowFrames do enchantRowFrames[index]:Hide() end
		enchantArea:SetContentHeight(#rows * enchantRowHeight)
	end
	-- The alt kit: a row per piece, its enchant and what it costs, where the piece is. A click picks the enchant.
	local kitArea = Style.ScrollArea(enchantCard)
	kitArea:SetPoint("TOPLEFT", 12, -50)
	kitArea:SetPoint("BOTTOMRIGHT", -16, 12)
	local kitRowFrames = {}
	local kitStates = {
		done = { "green", "Worn, enchanted" }, worn = { "amber", "Worn, no enchant" }, bagsEnchanted = { "amber", "In bags" },
		bags = { "amber", "In bags, no enchant" }, bankEnchanted = { "amber", "In bank" }, bank = { "amber", "In bank, no enchant" },
		mail = { "amber", "In mail" }, other = { "neutral" }, missing = { "neutral", "Missing" },
	}
	local function kitStateText(kitRow)
		if kitRow.state == "other" then return "On " .. kitRow.holder.name end
		return kitStates[kitRow.state][2]
	end
	local holderPlaces = { worn = "worn", bags = "bags", bank = "bank", mail = "mail" }
	local function kitTooltipRows(kitRow, boundLines)
		local rows = {}
		if kitRow.option then rows[#rows + 1] = { kitRow.option.name, nil, "gold" } end
		for _, line in ipairs(boundLines) do rows[#rows + 1] = line end
		local state = kitRow.state
		if state == "other" then
			rows[#rows + 1] = { kitRow.holder.name .. " has it (" .. holderPlaces[kitRow.holder.place] .. "). Mail it over.", nil, "textDim" }
		elseif state == "bagsEnchanted" or state == "bankEnchanted" or state == "mail" then
			rows[#rows + 1] = { "Put it on.", nil, "textDim" }
		elseif state == "worn" or state == "bags" or state == "bank" then
			rows[#rows + 1] = { "Needs its enchant: an enchanter applies it in the trade window.", nil, "textDim" }
		elseif state == "missing" then
			rows[#rows + 1] = { "None of your saved characters has it.", nil, "textDim" }
		end
		if kitRow.weaponSkill and state ~= "done" then
			rows[#rows + 1] = { "Train " .. kitRow.weaponSkill .. " at a Weapon Master first, at any level.", nil, "textDim" }
		end
		rows[#rows + 1] = { "Click: pick the enchant, also a cheaper one.", nil, "textDim" }
		return rows
	end
	local function kitRowAt(index)
		local row = kitRowFrames[index]
		if row then return row end
		row = CreateFrame("Button", nil, kitArea.content)
		row:SetHeight(enchantRowHeight)
		Style.AddHighlight(row, 0.04)
		row.icon = Style.Icon(row, 34)
		row.icon:SetPoint("LEFT", 4, 0)
		row.name = Style.Text(row, Style.size.body)
		row.sub = Style.Text(row, Style.size.body, "textDim")
		row.cost = Style.Text(row, Style.size.body, "text")
		row.cost:SetJustifyH("RIGHT")
		row.cost:SetPoint("RIGHT", -6, 0)
		row.cost:SetWidth(enchantCostWidth)
		row.chip = Style.Chip(row, "neutral")
		row.chip:SetPoint("RIGHT", row.cost, "LEFT", -12, 0)
		row.line = Style.Hairline(row)
		row.line:SetPoint("BOTTOMLEFT")
		row.line:SetPoint("BOTTOMRIGHT")
		row:SetScript("OnClick", function(self)
			if IsModifiedClick() then HandleModifiedItemClick(itemLink(self.kitRow.piece.itemID)) return end
			if #self.kitRow.options == 0 then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			enchantState = { kitKey = self.kitRow.key, anchor = self }
			slotState = nil
			Planner.RefreshWindow()
		end)
		row:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:SetItemByID(self.kitRow.piece.itemID)
			Style.AddTooltipBlock(kitTooltipRows(self.kitRow, self.boundLines))
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(row, function(self) return self.kitRow.piece.itemID end)
		kitRowFrames[index] = row
		return row
	end
	local function showKitRows(kitRows, ownership)
		local width = kitArea:GetWidth()
		for index, kitRow in ipairs(kitRows) do
			local row = kitRowAt(index)
			row.kitRow = kitRow
			row:Show()
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -(index - 1) * enchantRowHeight)
			row:SetWidth(width)
			row.icon:SetIcon(C_Item.GetItemIconByID(kitRow.piece.itemID))
			local option = kitRow.option
			local cost = option and kitRow.state ~= "done" and Planner.GearEnchantCost(option, ownership)
			row.boundLines = cost and Planner.BoundReagentLines(cost) or {}
			row.cost:SetText(cost and Planner.GearEnchantCostText(cost, 1) or Style.Colorize("faint", "–"))
			row.chip:Set(kitStates[kitRow.state][1], kitStateText(kitRow))
			local textWidth = math.max(40, width - 6 - enchantCostWidth - 12 - row.chip:GetWidth() - 12 - 50)
			row.name:ClearAllPoints()
			row.name:SetPoint("TOPLEFT", 50, -7)
			row.name:SetWidth(textWidth)
			row.name:SetText(C_Item.GetItemInfo(kitRow.piece.itemID) or ("item " .. kitRow.piece.itemID))
			row.sub:ClearAllPoints()
			row.sub:SetPoint("TOPLEFT", 50, -28)
			row.sub:SetWidth(textWidth)
			row.sub:SetText(option and (option.name .. " · " .. option.effect) or "No enchant in the plan")
			row.line:SetShown(index < #kitRows)
		end
		for index = #kitRows + 1, #kitRowFrames do kitRowFrames[index]:Hide() end
		kitArea:SetContentHeight(#kitRows * enchantRowHeight)
	end

	-- The chosen enchant of a slot, for the planned character: a spell id or "kit:<item id>"; "none" removes the row.
	-- For an alt kit piece: its enchant, kept per piece.
	function actions.ChooseEnchant(choice)
		if not enchantState then return end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		if enchantState.kitKey then
			local planSettings = Planner.PlanSettings(plannedGUID)
			planSettings.kitEnchants = planSettings.kitEnchants or {}
			planSettings.kitEnchants[enchantState.kitKey] = choice ~= "none" and choice or nil
			Planner.planVersion = Planner.planVersion + 1
			enchantState = nil
			Planner.RefreshWindow()
			return
		end
		Planner.GearEnchantChoices(Planner.PlanSettings(plannedGUID))[enchantState.slotName] = choice ~= "none" and choice or nil
		Planner.planVersion = Planner.planVersion + 1
		enchantState = nil
		Planner.RefreshWindow()
	end
	function actions.ActionClick(state)
		state = state or barState
		if not state or not state.isEnabled then return end
		if state.mode == "ah" then Planner.StartPurchase(state.purchase)
		elseif state.mode == "vendor" then Planner.BuyFromMerchant(state.offers) end
		Planner.RequestRefresh()
	end
	function actions.SecondClick()
		if barState and barState.second then actions.ActionClick(barState.second) end
	end

	local empty = createEmptyState(emptyCard, function(classFile) Planner.SelectPlan(nil, classFile) end)
	-- The Enchant shop is built at its first show: most visits never open it.
	local shopView, drawShop, upgradesView, drawUpgrades, bisView, drawBis

	local timelineHandlers = {}
	function timelineHandlers.PickLevel(level)
		closeAll()
		Planner.WindowState().gearLevel = level
		Planner.RefreshWindow()
	end
	timelineHandlers.OpenPiece = openSlot
	function timelineHandlers.Scroll(levels)
		local windowState = Planner.WindowState()
		windowState.gearTimelineFrom = (windowState.gearTimelineFrom or 1) + levels
		Planner.RefreshWindow()
	end
	local timelineView = buildTimeline(timelineCard, timelineHandlers)
	timelineView:SetPoint("TOPLEFT", 12, -12)

	local popoverHandlers = {}
	function popoverHandlers.Close()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		slotState = nil
		Planner.RefreshWindow()
	end
	function popoverHandlers.Toggle(choice)
		if not slotState then return end
		Planner.ToggleGearTick(plannedGUID, slotState.rowKey, choice.entry, not choice.isTicked)
		Planner.RefreshWindow()
	end
	-- The AH or Craft choice of a piece, saved per planned character and the piece's first level (Planner.GearPickKey).
	function popoverHandlers.Choose(choice, optionKey)
		local planSettings = Planner.PlanSettings(plannedGUID)
		planSettings.keptGear = planSettings.keptGear or {}
		planSettings.keptGear[Planner.GearPickKey(choice.start, choice.entry.item)] = optionKey
		Planner.planVersion = Planner.planVersion + 1
		-- How to get it is a pick of the piece too.
		if not choice.isTicked then Planner.ToggleGearTick(plannedGUID, slotState.rowKey, choice.entry, true) end
		Planner.RefreshWindow()
	end
	local function setGroupOpen(groupKey, isOpen)
		if not slotState then return end
		slotState.openGroups[groupKey] = isOpen or nil
		Planner.RefreshWindow()
	end
	function popoverHandlers.Unfold(groupKey) setGroupOpen(groupKey, true) end
	function popoverHandlers.Fold(groupKey) setGroupOpen(groupKey, false) end
	-- An added piece is ticked and stays on the list; only a piece for this slot goes in.
	function popoverHandlers.Add(itemID)
		if not slotState then return end
		local rowKey = slotState.rowKey
		local slot = rowKey:gsub("%d$", "")
		if Planner.GearSlotOf(itemID) ~= slot then return false end
		local planSettings = Planner.PlanSettings(plannedGUID)
		planSettings.gearAdded = planSettings.gearAdded or {}
		planSettings.gearAdded[rowKey] = planSettings.gearAdded[rowKey] or {}
		planSettings.gearAdded[rowKey][itemID] = true
		local key = "item:" .. itemID
		if slotState.shownKeys then slotState.shownKeys[key] = true end
		slotState.focusKey, slotState.isScrollPending = key, true
		Planner.planVersion = Planner.planVersion + 1
		slotPopover.addField:SetText("")
		slotPopover.addField:ClearFocus()
		slotPopover.ShowSuggestions(nil)
		Planner.RefreshWindow()
		return true
	end
	slotPopover = buildSlotPopover(panel, timelineCard, popoverHandlers)
	local addField = slotPopover.addField
	local addOwnership
	-- A link or "item:123" in the field adds that piece; a typed name lists the matching pieces of the slot.
	local function onAddText(text)
		local itemID = tonumber(text:match("item[:=](%d+)"))
		if itemID then
			popoverHandlers.Add(itemID)
			return
		end
		local needle = text:lower()
		if not slotState or #needle < 2 or not addOwnership then slotPopover.ShowSuggestions(nil) return end
		local slot = slotState.rowKey:gsub("%d$", "")
		local matches = {}
		for _, piece in ipairs(searchablePieces(addOwnership)) do
			local name, _, quality, _, requiredLevel = C_Item.GetItemInfo(piece.itemID)
			name = name or piece.name
			if piece.slot == slot and name and name:lower():find(needle, 1, true) then
				matches[#matches + 1] = { itemID = piece.itemID, name = name, quality = quality, level = requiredLevel or 0 }
			end
		end
		table.sort(matches, function(left, right)
			if left.level ~= right.level then return left.level < right.level end
			return left.name < right.name
		end)
		for index = #matches, 7, -1 do matches[index] = nil end
		slotPopover.ShowSuggestions(matches)
	end
	addField:HookScript("OnTextChanged", function(self, isUserInput)
		if isUserInput or self:GetText():find("item[:=]%d") then onAddText(self:GetText()) end
	end)
	addField:HookScript("OnEscapePressed", function() slotPopover.ShowSuggestions(nil) end)
	local function takeCursorItem()
		local cursorType, itemID = GetCursorInfo()
		if cursorType ~= "item" then return end
		ClearCursor()
		addField:SetText("item:" .. itemID)
	end
	addField:SetScript("OnReceiveDrag", takeCursorItem)
	addField:HookScript("OnMouseDown", takeCursorItem)
	-- Shift-click on an item while the field has focus puts its link there, like in chat.
	local takeLink = Planner.Measured("hook:gear add link", function(link)
		if addField:HasFocus() and type(link) == "string" and link:find("item:%d") then addField:SetText(link) end
	end)
	if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", takeLink) end
	if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", takeLink) end

	local function showEmptyState(plan)
		for _, card in ipairs({ timelineCard, shoppingCard, enchantCard }) do card:Hide() end
		emptyCard:Show()
		local otherClasses = {}
		if not Planner.gearPlans[plan.classFile] then
			for classFile in pairs(Planner.gearPlanBuilders) do otherClasses[#otherClasses + 1] = classFile end
			table.sort(otherClasses)
		end
		empty.Set(Planner.gearPlans[plan.classFile] and plan.specName or Planner.ClassName(plan.classFile), otherClasses)
		empty:Show()
	end

	-- A vendor piece costs Auctionator's saved vendor price, or the AH price when lower or no vendor price is saved yet.
	local function vendorPiecePrice(option)
		return not option.isSold and option.source and option.source.kind == "vendor" and Planner.BuyPrice(option.itemID, true) or nil
	end
	-- A row's cost: the AH price without its age (the tooltip has it), a craft's whole cost, a vendor piece's price, or a
	-- faint dash.
	local function rowCost(option, craft)
		if option.place then return Style.Colorize("faint", "–") end
		if craft then return craft.total and Style.GoldText(craft.total) or Style.Colorize("amber", "No price yet") end
		if option.source and option.source.kind == "vendor" and not option.isSold then
			local price = vendorPiecePrice(option)
			return price and Style.GoldText(price) or Style.Colorize("textDim", "No price yet")
		end
		if not option.isSold then return Style.Colorize("faint", "–") end
		if option.isNoneListed then return Style.Colorize("amber", "None on AH") end
		return option.price and Style.GoldText(option.price) or Style.Colorize("textDim", "No price yet")
	end
	-- The look of one popover row: its chips (where you have it, how it is had), the AH or Craft choice, the cost and the
	-- tooltip lines (the score gain over the ticked piece above, a craft's parts, where a quest or drop starts).
	local function rowLook(choice, context)
		local ownership = context.ownership
		local option = Planner.GearEntryOption(choice.entry, ownership)
		if choice.entry.isWorn and not option.place then option.place = "equipped" end
		local source = option.source or {}
		local skill = source.kind == "crafted" and ownership.professionRanks[source.profession] or nil
		local craft = skill and not option.place and Planner.GearCraft(choice.entry.item, ownership, context.favor) or nil
		local nameText, quality = entryName(choice.entry)
		local tier = pieceTier(option, context.timeline)
		local chips, segments = {}, nil
		if option.place then chips[#chips + 1] = { "green", placeText(option.place) } end
		local cost
		if craft and option.isSold then
			local stored = ownership.choices[Planner.GearPickKey(choice.start, choice.entry.item)]
			local isCraftChosen = stored == "craft:" .. option.itemID
			segments = {
				{ optionKey = option.key, label = "AH", costText = rowCost(option), isChosen = not isCraftChosen },
				{ optionKey = "craft:" .. option.itemID, label = "Craft", costText = rowCost(option, craft), isChosen = isCraftChosen,
					extraLines = craftLines(craft) },
			}
			cost = isCraftChosen and rowCost(option, craft) or rowCost(option)
		else
			if source.kind == "crafted" then
				-- A saved or planned profession is assumed to reach the skill by then; amber only without it.
				chips[#chips + 1] = { skill and "neutral" or "amber", source.profession .. " " .. source.skill }
			elseif option.isSold then
				chips[#chips + 1] = { "neutral", "AH" }
			elseif sourceChipLabels[source.kind] then
				chips[#chips + 1] = { "neutral", sourceChipLabels[source.kind] .. (tier and " · BoP" or "") }
			end
			cost = rowCost(option, not option.isSold and craft or nil)
		end
		local extraLines = {}
		if choice.upgrade and choice.above then
			local weights = context.timeline.bands[choice.bandIndex].weights or ownership.weights
			extraLines[1] = { string.format("%+.1f %s", choice.upgrade, choice.isByDps and "DPS" or scoreUnit(weights)) .. " than " .. (entryName(choice.above.entry) or ""),
				nil, choice.percent and upgradeColor(choice.percent) or "textDim" }
		end
		if craft then
			for _, line in ipairs(craftLines(craft)) do extraLines[#extraLines + 1] = line end
		elseif not option.isSold and source.kind and source.kind ~= "crafted" and source.kind ~= "ah" and source.text then
			for _, line in ipairs(sourceLines(option, context.plan.level)) do extraLines[#extraLines + 1] = line end
		end
		local isOtherSource = not option.isSold and source.kind ~= "crafted" and source.kind ~= "ah" and source.text ~= nil
		local price = not option.place and ((craft and not option.isSold and craft.total) or (option.isSold and option.price)
			or vendorPiecePrice(option)) or nil
		-- A craft that binds on pickup without its profession: you can neither make nor buy it.
		local isOutOfReach = source.kind == "crafted" and not skill and not option.isSold and not option.place
		return { choice = choice, option = option, band = context.band, isOutOfReach = isOutOfReach, nameText = nameText, quality = quality, chips = chips, tier = tier,
			segments = segments, subText = isOtherSource and source.text or nil, cost = cost, extraLines = extraLines, price = price }
	end
	-- A piece of the shopping range to show without a pick: one to buy, or to craft with the profession, that a band of the
	-- range lists and that beats what you wear (with nothing on: any that scores).
	local function isRangeUpgrade(look, context)
		local choice, option = look.choice, look.option
		if option.place or look.tier or choice.start > context.rangeTo then return false end
		if not option.isSold and (option.source or {}).kind == "crafted" and not context.ownership.professionRanks[option.source.profession] then return false end
		local isListed = Planner.IsGearListedInRange(choice.entry, context.timeline.bands, context.rangeFrom, context.rangeTo)
		if choice.percent then return isListed and choice.percent >= 0.005 end
		return isListed and (choice.score > 0 or choice.entry.item.dps ~= nil)
	end
	-- The popover's items: the shown rows, then the folds, each behind its pill or open in its group.
	local function slotPopoverInfo(context)
		local timeline = context.timeline
		local row = timeline.byKey[slotState.rowKey]
		local choices = row and Planner.GearRowChoices(timeline, row, context.ticks[slotState.rowKey], context.plan.level) or {}
		local looks = {}
		for index, choice in ipairs(choices) do looks[index] = rowLook(choice, context) end
		if not slotState.shownKeys then
			-- What you wear, what you picked, and the upgrades of the shopping range you can buy or craft. The rest folds.
			slotState.shownKeys = {}
			for _, look in ipairs(looks) do
				if look.choice.isTicked or isRangeUpgrade(look, context) then slotState.shownKeys[look.choice.entry.key] = true end
			end
			if not slotState.focusKey then
				local block = Planner.GearBlockAt(context.blocksByRow[slotState.rowKey] or {}, context.level)
				slotState.focusKey = block and block.entry.key
			end
		end
		-- Best value: the most upgrade per gold of the pieces to get.
		local best, bestValue
		for _, look in ipairs(looks) do
			local upgrade = look.choice.upgrade
			if look.choice.start <= context.rangeTo and look.price and look.price > 0 and upgrade and upgrade > 0.05 and (not bestValue or upgrade / look.price > bestValue) then
				best, bestValue = look, upgrade / look.price
			end
		end
		if best then table.insert(best.chips, 1, { "gold", "Best value" }) end
		-- The shown rows by level, then the folds: the other pieces of these levels, quests and drops, later levels, and
		-- the crafts you cannot make.
		local items = {}
		local folds = { others = {}, hard = {}, later = {}, outOfReach = {} }
		local isAllWeaker = true
		for _, look in ipairs(looks) do
			if slotState.shownKeys[look.choice.entry.key] then
				items[#items + 1] = { kind = "row", look = look }
			else
				local fold = look.isOutOfReach and folds.outOfReach or look.choice.start > context.rangeTo and folds.later or look.tier and folds.hard or folds.others
				table.insert(fold, look)
				if fold == folds.others and not (look.choice.percent and look.choice.percent < 0.005) then isAllWeaker = false end
			end
		end
		local function addFold(groupKey, label)
			if #folds[groupKey] == 0 then return end
			items[#items + 1] = { kind = slotState.openGroups[groupKey] and "group" or "fold", groupKey = groupKey, looks = folds[groupKey],
				label = #folds[groupKey] .. " " .. label }
		end
		-- "Weaker" only against a piece you have on or picked.
		addFold("others", isAllWeaker and "weaker" or "more")
		addFold("hard", #folds.hard == 1 and "quest or drop" or "quests and drops")
		addFold("later", "from level " .. context.rangeTo + 1)
		addFold("outOfReach", #folds.outOfReach == 1 and "craft you can't make" or "crafts you can't make")
		local block = Planner.GearBlockAt(context.blocksByRow[slotState.rowKey] or {}, context.level)
		local iconItemID = block and block.entry.item.itemID
		local scrollToKey = slotState.isScrollPending and slotState.focusKey or nil
		slotState.isScrollPending = nil
		return { rowKey = slotState.rowKey, title = rowLabel(slotState.rowKey), icon = iconItemID and C_Item.GetItemIconByID(iconItemID),
			quality = block and select(2, entryName(block.entry)), items = items, scrollToKey = scrollToKey }
	end

	-- The popovers live for one visit of the tab.
	panel:HookScript("OnHide", function()
		closeAll()
		enchantPopover.Close()
		slotPopover.Close()
	end)

	return function(plan)
		local isOpening = lastOpenCount ~= Planner.windowOpenCount
		lastOpenCount = Planner.windowOpenCount
		local windowState = Planner.WindowState()
		-- The picked level stays, unless you outleveled it since the window was open last.
		-- The timeline opens a level before yours, also for another planned character.
		local planKey = plan.characterGUID or plan.classFile
		if isOpening or planKey ~= windowState.gearPlanKey then
			closeAll()
			windowState.gearTimelineFrom = nil
			if isOpening and windowState.gearLevel and windowState.gearLevel < plan.level then windowState.gearLevel = nil end
			windowState.gearPlanKey = planKey
		end
		local isShop, isUpgrades, isBis = windowState.gearView == "shop", windowState.gearView == "upgrades", windowState.gearView == "bis"
		viewSwitch:Select(isShop and 4 or isUpgrades and 3 or isBis and 2 or 1)
		if isShop and not shopView then
			shopView, drawShop = Planner.BuildEnchantShop(panel)
			shopView:SetPoint("TOPLEFT", 0, viewTop)
			shopView:SetPoint("BOTTOMRIGHT")
		end
		if shopView then shopView:SetShown(isShop) end
		if isUpgrades and not upgradesView then
			upgradesView, drawUpgrades = Planner.BuildUpgradesView(panel, viewSwitch)
			upgradesView:SetPoint("TOPLEFT", 0, viewTop)
			upgradesView:SetPoint("BOTTOMRIGHT")
		end
		if upgradesView then upgradesView:SetShown(isUpgrades) end
		if isBis and not bisView then
			bisView, drawBis = Planner.BuildBisView(panel, viewSwitch)
			bisView:SetPoint("TOPLEFT", 0, viewTop)
			bisView:SetPoint("BOTTOMRIGHT")
		end
		if bisView then bisView:SetShown(isBis) end
		if isShop or isUpgrades or isBis then
			closeAll()
			enchantPopover.Close()
			slotPopover.Close()
			for _, card in ipairs({ timelineCard, shoppingCard, enchantCard, emptyCard }) do card:Hide() end
			if isShop then drawShop(plan, plan.characterGUID) elseif isBis then drawBis(plan) else drawUpgrades(plan) end
			return
		end
		local bands = Planner.GearBands(plan.classFile, plan.specName)
		-- A hunter's and a rogue's Ranged slot holds a bow, gun or crossbow; every other class's a wand.
		slotNames.Ranged = Planner.bowClasses[plan.classFile] and "Ranged" or "Wand"
		rowLabels.Ranged = slotNames.Ranged
		if not bands then
			closeAll()
			enchantPopover.Close()
			slotPopover.Close()
			showEmptyState(plan)
			return
		end
		emptyCard:Hide()
		empty:Hide()
		for _, card in ipairs({ timelineCard, shoppingCard, enchantCard }) do card:Show() end
		local ownership = Planner.CollectOwnership(plan)
		addOwnership = ownership
		ownerName = plan.character and Planner.CharacterName(plan.character)
		plannedGUID = Planner.GearPlanKey(plan)
		local shop = Planner.GearShopping(plan)
		local firstLevel, lastLevel, nowLevel, level = shop.firstLevel, shop.lastLevel, shop.level, shop.pickedLevel
		local planSettings, ticks, extras = Planner.PlanSettings(plannedGUID), shop.ticks, shop.extras
		local band = Planner.LevelBand(bands, level, ticks, extras)
		local shopFrom, shopTo, range, enchantRows = shop.from, shop.to, shop.range, shop.enchantRows
		local enchantChoices, favor = Planner.GearEnchantChoices(planSettings), Planner.PlanFavor(plan)
		local timeline, blocksByRow = shop.timeline, shop.blocksByRow

		-- Check AH: every piece, reagent and kit of the range and its upgrades, with the planner's own searches; the progress
		-- on the button.
		local check = Planner.GearCheckState(shop)
		checkButton:SetLabel(check.label)
		checkButton:SetEnabled(check.isEnabled)
		shoppingCard.checkTooltip, shoppingCard.onCheck = check.tooltip, check.Start

		-- The enchants: a row per slot with a choice; "Enchant" offers the range's other slots that take one.
		showEnchantRows(enchantRows)
		local addableSlots, enchantEntryBySlot = Planner.GearEnchantSlots(range, enchantRows)
		for index = #enchantableSlots, 1, -1 do enchantableSlots[index] = nil end
		for index, slotName in ipairs(addableSlots) do enchantableSlots[index] = slotName end
		addEnchant:SetShown(#enchantableSlots > 0)
		-- The card's view: the enchants, or the alt kit when the class has one.
		local hasKit = Planner.HasAltKit(plan.classFile, plan.specName)
		local enchantView = hasKit and windowState.gearEnchantView == "kit" and "kit" or "enchants"
		planSettings.kitEnchants = planSettings.kitEnchants or {}
		local kitRows = enchantView == "kit" and Planner.AltKitRows(plan, ownership, bands, planSettings.kitEnchants) or nil
		enchantSwitch:SetShown(hasKit)
		enchantSwitch:Select(enchantView == "kit" and 2 or 1)
		enchantArea:SetShown(enchantView == "enchants")
		kitArea:SetShown(enchantView == "kit")
		kitCount:SetShown(enchantView == "kit")
		if enchantView == "kit" then
			showKitRows(kitRows, ownership)
			local doneCount = 0
			for _, kitRow in ipairs(kitRows) do if kitRow.state == "done" then doneCount = doneCount + 1 end end
			kitCount:SetText(doneCount .. " / " .. #kitRows)
			addEnchant:Hide()
		end
		local kitEntry
		if enchantState and enchantState.kitKey and kitRows then
			for _, kitRow in ipairs(kitRows) do if kitRow.key == enchantState.kitKey then kitEntry = kitRow end end
		end
		local enchantEntry = enchantState and enchantState.slotName and enchantEntryBySlot[enchantState.slotName]
		if kitEntry then
			enchantPopover.Open({ title = (C_Item.GetItemInfo(kitEntry.piece.itemID) or slotNames[kitEntry.piece.slot] or kitEntry.piece.slot) .. " enchant",
				ownership = ownership, options = kitEntry.options, chosenKey = kitEntry.option and kitEntry.option.key, hideNone = true },
				"enchant", enchantState.anchor, true)
		elseif enchantEntry then
			local piece = enchantEntry.slot.isDone and enchantEntry.slot.shown or enchantEntry.slot.chosen
			enchantPopover.Open({ title = (slotNames[enchantState.slotName] or enchantState.slotName) .. " enchant", ownership = ownership,
				options = Planner.GearEnchantOptions(enchantEntry.band, enchantState.slotName, piece.itemID),
				chosenKey = enchantChoices[enchantState.slotName] }, "enchant", enchantState.anchor, true)
		else
			enchantState = nil
			enchantPopover.Close()
		end
		local openRowKey = slotState and slotState.rowKey

		-- The timeline: every slot over 12 levels from a level before yours.
		local from = math.max(firstLevel, math.min(lastLevel - timelineLevels + 1, windowState.gearTimelineFrom or (nowLevel - 1)))
		windowState.gearTimelineFrom = from
		local timelineRows = {}
		for _, rowKey in ipairs(allRowKeys) do timelineRows[#timelineRows + 1] = { key = rowKey, blocks = blocksByRow[rowKey] or {} } end
		local timelineWidth = panel:GetWidth() - 24 - upgradesWidth - 8
		local timelineHeight = timelineView.Draw({ rows = timelineRows, from = from, firstLevel = firstLevel, lastLevel = lastLevel, nowLevel = nowLevel,
			pickedLevel = level, rangeFrom = shopFrom, rangeTo = shopTo, openRowKey = openRowKey, blocksVersion = tostring(blocksByRow) .. tostring(ownership),
			isOwned = function(entry) return entry.link ~= nil or Planner.IsGearOwned(entry.item, ownership) end }, timelineWidth)
		timelineView:SetSize(timelineWidth, timelineHeight)
		timelineCard:SetHeight(timelineHeight + 24)
		auctionUpgrades.Draw((Planner.AuctionUpgrades(shop)), scoreUnit(band.weights or ownership.weights),
			Planner.isAuctionHouseOpen and "Nothing better at AH for these levels, or no prices yet." or "Nothing better in the last AH prices for these levels.", shop.money)

		-- The open slot popover.
		if slotState then
			local context = { timeline = timeline, ticks = ticks, blocksByRow = blocksByRow, level = level, ownership = ownership, favor = favor,
				plan = plan, band = band, rangeFrom = shopFrom, rangeTo = shopTo }
			slotPopover.Open(slotPopoverInfo(context))
		else
			slotPopover.Close()
		end

		-- The range's shopping list: what the chosen pieces not done and the enchants need.
		local rows = Planner.GearShoppingRows(range, ownership, favor, enchantRows)
		barState = Planner.BuyActionBarState(rows)
		local bankNote = not ownership.bankSavedAt and (ownerName and (ownerName .. "'s bank is not saved yet.") or "Bank not seen yet: open your bank once.")
		shopping.ShowRows(rows, barState, { stock = ownership, cardWidth = shoppingCard:GetWidth(), isOwnPlan = plan.character == nil,
			titleTooltipTitle = shopFrom == shopTo and ("Your picks of level " .. shopTo) or ("Your picks of levels " .. shopFrom .. " to " .. shopTo),
			titleTooltip = "Less what your bags, bank and mail hold." .. (bankNote and ("\n" .. bankNote) or "") })
	end
end
