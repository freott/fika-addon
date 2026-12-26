-- The Selling tab (Selling.lua): the table of your items with the bag tray under it (left); the picked item's way and
-- post count, its line at AH and its sales, or at an open vendor the counts to sell (right); the footer posts at AH or sells to a
-- vendor. Rules: spec/selling.md.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
local lineCount = Style.LineCount

local rowEdge, scrollSpace, iconSize = 12, 14, 26
local rowHeight, headerHeight, lineHeight = 42, 30, 32
-- The table's head and an item's row: one line, the same height for every item, whatever it shows.
local tableHeadHeight, itemRowHeight, groupHeight = 30, 38, 34
-- NOT AT AH shows its first items' icons in its head while it is closed.
local groupIconSize, maxGroupIcons = 20, 3
-- Table names are a size smaller and end in "..." when long: the row's hover has the whole name.
local tableNameSize = 15
-- The bag tray under the table: its head, icons and a group's caption.
local bagTopSpace, bagHeadHeight, bagIconSize, bagIconGap, bagCaptionHeight, bagGroupGap = 6, 32, 40, 6, 40, 10
local footerHeight, footerButtonHeight = 64, 40
-- With Override post count on, the footer takes a second line for its counts.
local overrideFooterHeight = 104
-- The "To sell | Stats" switch at the top of the list.
local switchHeight = 32
-- The share bar: listed, to post, to vendor, to disenchant, and what stays in the bags.
local shareColors = { listed = "gold", toPost = "text", toVendor = "sellVendor", toDisenchant = "sellDisenchant", keptCarry = "faint", keptProfession = "faint", kept = "faint" }
local vendorRowHeight = 72
-- The right card's RESULTS tiles and auction blocks, and its PRICE chart.
local resultTileHeight, maxStripBlocks = 58, 30
local chartDays, chartHeight, chartLabelWidth = 15, 80, 60

local function textWidth(measure, text)
	return math.ceil(Style.StringWidth(measure, text))
end

-- The item's name in its quality color.
local function setQualityName(fontString, row)
	fontString:SetText(row.name)
	local qualityColor = row.quality and ITEM_QUALITY_COLORS[row.quality]
	if qualityColor then fontString:SetTextColor(qualityColor.r, qualityColor.g, qualityColor.b) else Style.SetTextColor(fontString, "text") end
end

-- "just now", "8 s ago", "3 min ago".
local function checkedAgoText(at)
	local seconds = math.max(0, time() - at)
	if seconds < 5 then return "just now" end
	if seconds < 60 then return seconds .. " s ago" end
	if seconds < 3600 then return math.floor(seconds / 60) .. " min ago" end
	return math.floor(seconds / 3600) .. " h ago"
end

-- A count in the table: a faint dash for 0.
local function countText(value, colorName)
	if value == 0 then return Style.Colorize("faint", "–") end
	return colorName and Style.Colorize(colorName, tostring(value)) or tostring(value)
end

-- The status pill of a row and the line under it: kind, text, glyph, sub; nil for a row not checked yet (a faint
-- dash). A post that waits shows on its button, never here.
local function statusOf(row)
	if row.isFailed then return "red", "NOT POSTED", "close" end
	if row.kind == "disenchant" or row.nextKind == "disenchant" then return "disenchant", "TO DISENCHANT", "wand" end
	if row.kind == "first" then return "green", "1ST", "check" end
	if row.kind == "ahead" then
		local place, lastTwo, last = row.ahead + 1, (row.ahead + 1) % 100, (row.ahead + 1) % 10
		local suffix = (lastTwo >= 11 and lastTwo <= 13) and "TH" or last == 1 and "ST" or last == 2 and "ND" or last == 3 and "RD" or "TH"
		-- With only a cancel to do it needs nothing: no amber.
		return row.isAheadCancel and "neutral" or "amber", place .. suffix, "ring", row.ahead .. " newer ahead"
	end
	if row.kind == "undercut" then return "amber", "UNDERCUT", "arrow", "by " .. Style.GoldText(row.undercutBy) end
	if row.kind == "vendor" then return "vendor", "TO VENDOR", "vendor" end
	if row.kind == "kept" then return "neutral", "KEPT" end
	if row.kind == "notListed" or (row.kind == nil and row.ahCount == 0) then return "neutral", "NOT LISTED" end
end

-- Fills a status pill (a Style.Chip with a glyph in it) for the row, the undercut amount inside it. Returns its kind,
-- nil for a row not checked yet. The table and the right card show the same pill.
local function setStatusPill(chip, glyph, row)
	local kind, text, glyphName = statusOf(row)
	if not kind then return nil end
	if text == "UNDERCUT" then text = text .. " " .. Style.GoldText(row.undercutBy, "plain") end
	chip:Set(kind, text)
	glyph:SetShown(glyphName ~= nil)
	if glyphName then
		Style.SetGlyph(glyph, glyphName, kind == "vendor" and "sellVendor" or kind == "disenchant" and "sellDisenchant" or kind == "red" and "redHi" or kind == "neutral" and "textDim" or kind)
		glyph:SetRotation(glyphName == "arrow" and -math.pi / 2 or 0)
		chip:SetWidth(chip:GetWidth() + 16)
		chip.label:SetPoint("CENTER", 8, 0)
	else
		chip.label:SetPoint("CENTER", 0, 0)
	end
	return kind
end

-- The row's state in place of its button: "Posting 8", "Cancelling", "Posted 8"; nil when the button shows.
local postedSeconds = 3
local function buttonStateOf(row)
	if row.pending then
		return row.pending.kind == "post" and ("Posting " .. row.pending.count) or "Cancelling", "spinner", "textDim"
	end
	if row.isChecking and row.rowAction ~= "post" then return "Checking", "spinner", "textDim" end
	if row.posted and (row.rowAction == nil or row.rowAction == "cancel" or GetTime() - row.posted.at < postedSeconds) then
		return "Posted " .. row.posted.count, "check", "green"
	end
end

-- Override post count in a row's Next chip: "Post 1 -> 2", the item's own count faint (a dash when it posted none).
local function overrideNextText(row)
	local own = row.ownPostCount > 0 and tostring(row.ownPostCount) or "–"
	return "Post " .. Style.Colorize("faint", own) .. " " .. Style.GlyphText("arrow", "gold") .. " " .. row.postCount
end

-- The game's own names of the three post durations ("2 Hours"), short: "2 h".
local function durationLabels()
	local labels = {}
	for index, text in ipairs({ AUCTION_DURATION_ONE, AUCTION_DURATION_TWO, AUCTION_DURATION_THREE }) do
		labels[index] = (text:match("%d+") or text) .. " h"
	end
	return labels
end

local function showItemTooltip(frame, itemID)
	GameTooltip_SetDefaultAnchor(GameTooltip, frame)
	Planner.SetItemTooltip(itemID)
	GameTooltip:Show()
end

-- A price as you type it, exact to the copper: "1.46", "0.0067".
local function goldEntryText(copper)
	local text = string.format("%.4f", copper / 10000):gsub("0+$", "")
	local decimals = #text:match("%.(%d*)$")
	return text .. string.rep("0", 2 - decimals)
end

-- "12 h", "45 min": the time left of an auction from its end time.
local function timeLeftText(endsAt)
	local seconds = endsAt - time()
	if seconds <= 0 then return "Ending" end
	if seconds < 3600 then return math.max(1, math.floor(seconds / 60)) .. " min" end
	return math.floor(seconds / 3600 + 0.5) .. " h"
end

-- "+14%" or "-8%": how much the price now is above or below the item's first price.
local function changeText(row)
	if not (row.firstValue and row.valueNow) then return nil end
	local percent = math.floor((row.valueNow - row.firstValue.copper) * 100 / row.firstValue.copper + 0.5)
	if percent == 0 then return Style.Colorize("textDim", "0%") end
	return Style.Colorize(percent > 0 and "green" or "redHi", (percent > 0 and "+" or "") .. percent .. "%")
end

local sourceWords = { craft = "Crafted", catch = "Caught", post = "First post" }

-- BEST DAY in the right card (Planner.ItemBestDay): a bar per weekday, Monday first, as high as its change against AH
-- usual; a span under 5% stays low, so noise looks flat.
local weekdayNames = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" }
local weekdayLetters = { "M", "T", "W", "T", "F", "S", "S" }
local bestDayBarHeight, bestDayLetterHeight, minBestDaySpan = 32, 20, 0.05

-- "+6%", "+1.2k%" from 1000%.
local function percentText(change)
	local percent = math.floor(change * 100 + 0.5)
	if percent >= 1000 then return string.format("+%.1fk%%", percent / 1000) end
	return (percent > 0 and "+" or "") .. percent .. "%"
end

-- "Today +9%" green, "Sun +6%", or "No clear day".
local function bestDayText(bestDay)
	if not bestDay.best then return Style.Colorize("faint", "No clear day") end
	local change = percentText(bestDay.weekdays[bestDay.best].change)
	if bestDay.best == bestDay.today then return Style.Colorize("green", "Today " .. change) end
	return Style.Colorize("text", weekdayNames[bestDay.best]:sub(1, 3) .. " " .. change)
end

-- The hover: each of the weekday's days with its lowest price, AH usual and the change, then how AH usual is worked out.
local function showBestDayTooltip(frame, name, bestDay)
	local weekday, dayName = bestDay.weekdays[bestDay.shown], weekdayNames[bestDay.shown]
	-- The card is at the window's right edge.
	GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
	if bestDay.best then
		GameTooltip:SetText(name .. " on " .. dayName .. "s: " .. percentText(weekday.change) .. " over AH usual", 1, 1, 1, 1, true)
	else
		GameTooltip:SetText(name .. ": no clear day. " .. dayName .. "s come closest", 1, 1, 1, 1, true)
	end
	local dim, text = Style.color.textDim, Style.color.text
	GameTooltip:AddDoubleLine("Day, lowest", "AH usual, change", dim[1], dim[2], dim[3], dim[1], dim[2], dim[3])
	local higherCount = 0
	for _, day in ipairs(weekday.days) do
		local isHigher = day.change >= 0.005
		if isHigher then higherCount = higherCount + 1 end
		GameTooltip:AddDoubleLine(date("%a %d %b", day.at) .. "   " .. Style.GoldText(day.low),
			Style.GoldText(day.usual) .. "   " .. Style.Colorize(isHigher and "green" or "textDim", percentText(day.change)),
			text[1], text[2], text[3], text[1], text[2], text[3])
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(higherCount .. " of " .. #weekday.days .. " " .. dayName .. "s higher. AH usual is the middle lowest price of the day and the "
		.. "3 days before and after it, so a rising or falling market favors no day. The last 3 days wait until they have 3 days after them.",
		dim[1], dim[2], dim[3], true)
	Style.ShowTooltip()
end

-- The row's action button: what a click on it does, its glyph in the action's color (kind, label, glyph, glyph color).
-- Nothing for None, a hidden row or no action. A disenchant is no button: casting needs the footer's secure button.
local actionButtonPadding = 36
local function actionChipOf(row)
	if not row then return nil end
	if not row.isHidden and row.rowAction == "post" and row.postCount > 0 then
		-- Override post count: the item's own count, an arrow and the new count.
		if row.ownPostCount and row.ownPostCount ~= row.postCount then return "gold", overrideNextText(row), "auction", "gold" end
		return "gold", "Post " .. row.postCount, "auction", "gold"
	end
	if not row.isHidden and row.rowAction == "check" then return "neutral", "Check", "search", "textDim" end
	if not row.isHidden and row.rowAction == "price" then return "neutral", "Set price", "coin", "gold" end
	if not row.isHidden and row.rowAction == "cancel" then return row.isAheadCancel and "neutral" or "amber", "Cancel " .. row.cancelAuction.count, "close", row.isAheadCancel and "textDim" or "redHi" end
end

-- AH loses money on a row that goes to AH: its rest way pays more than AH less the deposits lost per sale.
local lossGlyphRoom = 6 + 16
local function isLossAtAuction(row)
	return row.way == "ah" and row.isSearched and row.worth ~= nil and row.worth.isLoss
end

-- The row's hover: the game's item tooltip, then why it sells where it does, its first price and its price now.
local function showRowTooltip(frame, row)
	showItemTooltip(frame, row.itemID)
	local function add(text, colorName)
		local rgb = Style.color[colorName or "textDim"]
		GameTooltip:AddLine(text, rgb[1], rgb[2], rgb[3], true)
	end
	GameTooltip:AddLine(" ")
	local blocker = (row.rowAction and not row.isHidden and not row.isPending) and (InCombatLockdown() and "Not in combat" or Planner.SellingBlocker()) or nil
	if blocker then
		add(blocker, "amber")
	elseif not row.isHidden and not row.isPending and row.rowAction == "post" and row.postCount > 0 then
		add("Post " .. row.postCount .. " at " .. Style.GoldText(row.postPrice, "plain"), "text")
		add(Planner.SellingPostReceipt(row))
	elseif not row.isHidden and not row.isPending and row.rowAction == "cancel" then
		local lost = Planner.CancelDepositLost(row.itemID, row.cancelAuction.count)
		add("Cancel " .. row.cancelAuction.count .. ". Its deposit" .. (lost and (", " .. Style.GoldText(lost, "plain") .. ",") or "") .. " is lost.", "text")
	end
	if not row.isHidden and not blocker and row.rowAction == "check" then add("Not checked this visit: a click gets its price now", "text") end
	if not row.isHidden and not blocker and row.rowAction == "price" then add("None listed and no known price: set your own", "text") end
	if row.consumable then add(Planner.SellWhyText(row.consumable)) end
	if row.planReason then add("Keep: " .. row.planReason) end
	if row.carryKeep > 0 then add(row.carryKeep .. " stay in your bags: in your consumables") end
	if row.professionKeep > 0 then add(row.professionKeep .. " stay in your bags for your Professions plan") end
	if isLossAtAuction(row) then
		for _, line in ipairs(Planner.SellingWorthLines(row.worth)) do add(line) end
	elseif row.isUnderVendor and row.way == "ah" then
		add("A vendor pays more than AH after its 5% cut", "redHi")
	end
	if row.disenchantCount > 0 and not row.canCastDisenchant then add("Disenchant on a character with Enchanting") end
	if row.firstValue then
		add((sourceWords[row.firstValue.source] or "First") .. " " .. date("%b %d", row.firstValue.at) .. ": " .. Style.GoldText(row.firstValue.copper, "plain") .. " each")
	end
	if row.valueNow then
		local change = changeText(row)
		add("AH now: " .. Style.GoldText(row.valueNow, "plain") .. " each" .. (change and ("  " .. change) or ""))
	end
	GameTooltip:Show()
end

-- Deposits lost: red, with no sign like every spent amount; a faint dash without one.
local function depositsText(copper)
	if copper <= 0 then return Style.Colorize("faint", "–") end
	return Style.Colorize("redHi", Style.GoldText(copper, "plain"))
end

-- The sell rate: sold of the auctions that ended, "70%".
local function sellRate(stats)
	local ended = stats.sold + stats.expired + stats.cancelled
	if ended == 0 then return nil end
	return math.floor(stats.sold * 100 / ended + 0.5)
end

-- The average gold of one item sold, after the AH cut; nil without any.
local function averagePrice(stats)
	if stats.items <= 0 or stats.earned <= 0 then return nil end
	return math.floor(stats.earned / stats.items + 0.5)
end

-- How many days the tooltip lists before "N earlier days".
local maxTooltipDays = 14

-- Under the tooltip's title: each auction result by day, newest first (sold with its gold, expired and cancelled with
-- the deposits lost that day), then what you earned and what friends saw (Planner.AuctionStats, Planner.AuctionResults).
local function addResultLines(itemID)
	local stats = Planner.AuctionStats(itemID)
	if not stats then return end
	local function rgb(colorName) return Style.color[colorName][1], Style.color[colorName][2], Style.color[colorName][3] end
	local function add(day, kind, count, kindColor, right)
		local dayText = day.day == 0 and "Earlier" or date("%b %d", day.day * 86400 + 43200)
		GameTooltip:AddDoubleLine(Style.Colorize("textDim", dayText) .. "   " .. Style.Colorize(kindColor, kind) .. (count > 1 and Style.Colorize("textDim", "  ×" .. count) or ""),
			right or "", 1, 1, 1, 1, 1, 1)
	end
	GameTooltip:AddLine(" ")
	for index, day in ipairs(stats.days) do
		if index > maxTooltipDays then
			GameTooltip:AddLine((#stats.days - maxTooltipDays) .. " earlier days", rgb("faint"))
			break
		end
		local deposit = day.deposits > 0 and Style.Colorize("redHi", "-" .. Style.GoldText(day.deposits, "plain")) or nil
		if day.sold > 0 then add(day, "Sold", day.sold, "green", day.earned > 0 and Style.GoldText(day.earned) or nil) end
		if day.day == 0 and day.earned > 0 then add(day, "Earned", 1, "green", Style.GoldText(day.earned)) end
		if day.expired > 0 then
			add(day, "Expired", day.expired, "amber", deposit)
			deposit = nil
		end
		if day.cancelled > 0 then
			add(day, "Cancelled", day.cancelled, "amber", deposit)
			deposit = nil
		end
		if deposit then add(day, "Deposits lost", 1, "redHi", deposit) end
	end
	if stats.earned > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Earned " .. Style.GoldText(stats.earned, "plain") .. " after the 5% cut", rgb("textDim"))
	end
	local all, own = Planner.AuctionResults(itemID), Planner.OwnAuctionResults(itemID) or { sold = 0, expired = 0, cancelled = 0 }
	if all and all.players > (all.hasOwn and 1 or 0) then
		GameTooltip:AddLine("Friends, last 60 days: " .. (all.sold - own.sold) .. " sold, " .. (all.expired + all.cancelled - own.expired - own.cancelled) .. " unsold",
			rgb("textDim"))
	end
end

----------------------------------------------------------------------------------------------------
-- The list: the switch, the AH watch, the column heads, the rows and the bag tray
----------------------------------------------------------------------------------------------------

-- A row whose price or status a check changed glows this long, once per change (itemID to the change it showed).
local rowGlowSeconds, glowShown = 2, {}
-- A change not drawn this soon (the tab was hidden) does not glow later.
local glowWindowSeconds = 10

-- The bag tray under the table (To sell only): closed, the bag items AH pays most for that have no row (Sell at AH, like the
-- group in Auctionator's bag list); open, every bag item by kind. Left-click adds the item and picks it; right-click hides
-- it or shows it again.
local function buildBagTray(list, actions, measures)
	local tray = CreateFrame("Frame", nil, list)
	tray:SetPoint("BOTTOMLEFT")
	tray:SetPoint("BOTTOMRIGHT")
	tray.line = Style.Hairline(tray, Style.tableLine.head)
	tray.line:SetPoint("TOPLEFT")
	tray.line:SetPoint("TOPRIGHT")
	tray.head = CreateFrame("Button", nil, tray)
	tray.head:SetHeight(bagHeadHeight)
	tray.head:SetPoint("TOPLEFT", 0, -bagTopSpace)
	tray.head:SetPoint("TOPRIGHT", 0, -bagTopSpace)
	Style.AddHighlight(tray.head, 0.04)
	tray.head:SetScript("OnClick", function()
		ForeverPlannerDB.settings.isSellingBagsOpen = not ForeverPlannerDB.settings.isSellingBagsOpen or nil
		actions.Refresh()
	end)
	-- Bag items that are not in Selling: a click on one adds it. Dim, so the table's TO POST stays the gold one.
	tray.title = Style.Text(tray.head, Style.size.caption, "textDim", true)
	tray.title:SetPoint("LEFT", 8, 0)
	tray.title:SetText("ADD FROM BAGS")
	tray.count = Style.Text(tray.head, Style.size.caption, "textDim")
	tray.count:SetPoint("LEFT", tray.title, "RIGHT", 8, 0)
	tray.chevron = Style.Glyph(tray.head, "chevron", 12, "textDim")
	tray.chevron:SetPoint("RIGHT", -8, 0)
	tray.area = Style.ScrollArea(tray)
	tray.area:SetPoint("TOPLEFT", 0, -(bagTopSpace + bagHeadHeight + 4))
	tray.area:SetPoint("BOTTOMRIGHT", -scrollSpace, 0)
	local content = tray.area.content
	local groupNames = { sellAtAuction = "SELL AT AH", armor = "ARMOR", weapon = "WEAPONS", consumable = "CONSUMABLES", tradeGoods = "TRADE GOODS",
		recipe = "RECIPES", other = "OTHER" }
	local captionWidth = 0
	for _, name in pairs(groupNames) do captionWidth = math.max(captionWidth, textWidth(measures.captionSemibold, name)) end
	captionWidth = captionWidth + 8 + 16
	tray.captions, tray.cells = {}, {}

	local function captionAt(index)
		local caption = tray.captions[index]
		if caption then return caption end
		caption = { name = Style.Text(content, Style.size.caption, "gold", true), sub = Style.Text(content, Style.size.caption, "textDim") }
		tray.captions[index] = caption
		return caption
	end
	local function showTooltip(cell)
		local item = cell.item
		GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
		Planner.SetItemTooltip(item.itemID)
		GameTooltip:AddLine(" ")
		local dim = Style.color.textDim
		GameTooltip:AddLine((item.isRow and not item.isHidden) and "Left-click: pick it" or "Left-click: add to Selling", dim[1], dim[2], dim[3])
		if item.keptText then
			GameTooltip:AddLine("Not selling: " .. item.keptText, dim[1], dim[2], dim[3])
		else
			GameTooltip:AddLine(item.isHidden and "Right-click: show again" or "Right-click: hide", dim[1], dim[2], dim[3])
		end
		GameTooltip:Show()
	end
	local function cellAt(index)
		local cell = tray.cells[index]
		if cell then return cell end
		cell = CreateFrame("Button", nil, content)
		cell:SetSize(bagIconSize, bagIconSize)
		cell.icon = Style.Icon(cell, bagIconSize)
		cell.icon:SetPoint("CENTER")
		-- In Selling: a gold frame and a check on the bottom left corner.
		cell.ring = CreateFrame("Frame", nil, cell)
		cell.ring:SetPoint("TOPLEFT", -2, 2)
		cell.ring:SetPoint("BOTTOMRIGHT", 2, -2)
		Style.Border(cell.ring, "gold", 1)
		cell.check = CreateFrame("Frame", nil, cell)
		cell.check:SetSize(16, 16)
		cell.check:SetPoint("CENTER", cell, "BOTTOMLEFT", 6, 6)
		cell.check:SetFrameLevel(cell:GetFrameLevel() + 3)
		Style.Pill(cell.check, 16, "gold", 1)
		Style.Glyph(cell.check, "check", 12, "ink"):SetPoint("CENTER")
		-- Over the icon: the ban glyph of a hidden item (its icon gray), the mark and the bag's own stack count font,
		-- outlined like a bag slot's.
		cell.overlay = CreateFrame("Frame", nil, cell)
		cell.overlay:SetAllPoints()
		cell.overlay:SetFrameLevel(cell:GetFrameLevel() + 2)
		cell.ban = Style.Glyph(cell.overlay, "ban", 22, "text", "OVERLAY")
		cell.ban:SetPoint("CENTER")
		cell.count = cell.overlay:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
		-- Over the V mark's frame (sublevel 4).
		cell.count:SetDrawLayer("OVERLAY", 7)
		cell.count:SetPoint("BOTTOMRIGHT", -2, 2)
		cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		cell:SetScript("OnClick", function(self, button)
			local item = self.item
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			if button == "RightButton" then
				if not item.keptText then Planner.SetSellingHidden(item.itemID, not item.isHidden) end
				return
			end
			if item.isHidden then Planner.SetSellingHidden(item.itemID, false) end
			if not item.isRow then Planner.SellingTrack(item.itemID, true) end
			-- With its row, so a pick can search it.
			Planner.SellingPick(item.itemID)
			actions.Refresh()
		end)
		cell:SetScript("OnEnter", showTooltip)
		cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
		tray.cells[index] = cell
		return cell
	end
	local function fillCell(cell, item)
		cell.item = item
		cell.icon:SetIcon(C_Item.GetItemIconByID(item.itemID), item.quality)
		cell.icon:SetDone(item.isHidden)
		local isIn = item.isRow and not item.isHidden
		cell.ring:SetShown(isIn)
		cell.check:SetShown(isIn)
		cell.ban:SetShown(item.isHidden)
		cell.count:SetText(item.count > 1 and tostring(item.count) or "")
		Planner.DrawSellMark(cell, cell.overlay, item.mark, false, true)
	end

	-- Returns the tray's height. width: the list's; cardHeight: the list's height, the open tray takes at most 45% of it.
	function tray.Fill(bags, width, cardHeight)
		local isOpen = ForeverPlannerDB.settings.isSellingBagsOpen == true
		local last = tray.last
		if last and last.bags == bags and last.width == width and last.cardHeight == cardHeight and last.isOpen == isOpen then return last.height end
		local itemCount = 0
		for _, group in ipairs(bags.all) do itemCount = itemCount + #group.items end
		tray.count:SetText(itemCount)
		tray.chevron:SetRotation(isOpen and 0 or math.pi)
		local groups = isOpen and bags.all or (#bags.sellAtAuction > 0 and { { group = "sellAtAuction", items = bags.sellAtAuction } } or {})
		local perLine = math.max(1, math.floor((width - scrollSpace - 8 - captionWidth + bagIconGap) / (bagIconSize + bagIconGap)))
		local y, cellIndex = 0, 0
		for index, group in ipairs(groups) do
			local caption = captionAt(index)
			caption.name:SetText(groupNames[group.group])
			caption.name:ClearAllPoints()
			caption.name:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -(y + 4))
			caption.sub:SetText(group.group == "sellAtAuction" and ("+" .. Style.GoldText(bags.sellAtAuctionGain)) or #group.items)
			caption.sub:ClearAllPoints()
			caption.sub:SetPoint("TOPLEFT", caption.name, "BOTTOMLEFT", 0, -2)
			caption.name:Show()
			caption.sub:Show()
			for itemIndex, item in ipairs(group.items) do
				cellIndex = cellIndex + 1
				local cell = cellAt(cellIndex)
				local column, line = (itemIndex - 1) % perLine, math.floor((itemIndex - 1) / perLine)
				cell:ClearAllPoints()
				cell:SetPoint("TOPLEFT", content, "TOPLEFT", 8 + captionWidth + column * (bagIconSize + bagIconGap), -(y + 2 + line * (bagIconSize + bagIconGap)))
				fillCell(cell, item)
				cell:Show()
			end
			local lines = math.ceil(#group.items / perLine)
			y = y + math.max(bagCaptionHeight, 2 + lines * (bagIconSize + bagIconGap) - bagIconGap + 2) + bagGroupGap
		end
		for index = #groups + 1, #tray.captions do
			tray.captions[index].name:Hide()
			tray.captions[index].sub:Hide()
		end
		for index = cellIndex + 1, #tray.cells do tray.cells[index]:Hide() end
		-- Room under the last line for the check that sits over an icon's corner.
		local contentHeight = #groups > 0 and (y - bagGroupGap + 2) or 0
		tray.area:SetShown(contentHeight > 0)
		tray.area:SetContentHeight(contentHeight)
		-- Closed: at most two lines of icons, the rest scrolls.
		local maxContent = isOpen and math.max(2 * (bagIconSize + bagIconGap), math.floor(cardHeight * 0.45) - bagTopSpace - bagHeadHeight - 4)
			or (4 + 2 * (bagIconSize + bagIconGap) - bagIconGap)
		local height = bagTopSpace + bagHeadHeight + (contentHeight > 0 and (4 + math.min(contentHeight, maxContent)) or 0)
		tray:SetHeight(height)
		tray.last = { bags = bags, width = width, cardHeight = cardHeight, isOpen = isOpen, height = height }
		return height
	end
	return tray
end

-- A row's Post or Cancel button: a left-click does the row's Next, a right-click searches AH like the row; its hover
-- is the row's.
local function createActionButton(row)
	local button = Style.Button(row, "", "quiet", function() row.doNext(row) end, "close", 26)
	-- Mouse 4 posts too. The game gives a mouse button pressed over a frame to that frame, not to its key binding, so
	-- a spell on mouse 4 is not cast over the window; the press is the hardware event a post needs.
	button:HookScript("OnMouseUp", function(_, mouseButton) if mouseButton == "Button4" then row.doNext(row) end end)
	Planner.SearchItemOnRightClick(button, function() return row.data.row and row.data.row.itemID end)
	button:HookScript("OnEnter", function()
		row:LockHighlight()
		row.onEnter(row)
	end)
	button:HookScript("OnLeave", function()
		row:UnlockHighlight()
		row.onLeave(row)
	end)
	return button
end

-- While the mouse is over the table no row moves; it lets go this long after the mouse leaves.
local holdSeconds, holdGeneration = 1, 0

local function buildList(card, actions, measures)
	local list = CreateFrame("Frame", nil, card)
	list:SetPoint("TOPLEFT", 8, -8)
	list:SetPoint("BOTTOMRIGHT", -8, 8)
	-- A table that hides under the mouse gets no OnLeave from its rows.
	-- Its columns start again from their usual widths at the next show.
	local layout = {}
	list:SetScript("OnHide", function()
		Planner.SetSellingListHeld(false)
		layout.widest = nil
	end)
	list.switch = Style.Segment(list, { "To sell", "Stats" }, function(index) actions.ShowSold(index == 2) end)
	list.switch:SetPoint("TOPLEFT")
	local topY = switchHeight + 8

	-- The AH watch at AH, right of the switch: its status, then the switch and "AH watch" (AuctionWatch.lua).
	list.watch = Planner.CreateAuctionWatch(list)
	list.watch:SetPoint("RIGHT", list, "TOPRIGHT", 0, -switchHeight / 2)

	list.scrollArea = CreateFrame("Frame", nil, list)
	-- The column heads sit over the list, outside its scroll, so they stay while the rows scroll.
	list.scrollArea:SetPoint("TOPLEFT", 0, -(topY + tableHeadHeight))
	list.bags = buildBagTray(list, actions, measures)
	list.scrollArea:SetPoint("BOTTOMRIGHT", list.bags, "TOPRIGHT")

	local cellNames = { "bags", "listed", "next", "price" }
	local cellHeads = { bags = "Bags", listed = "Listed", next = "Action", price = "Price" }
	local groupNames = { post = "TO POST", cancel = "TO CANCEL", disenchant = "TO DISENCHANT", listed = "LISTED", offAuction = "NOT AT AH", hidden = "HIDDEN" }
	-- Folded groups (closed at first): a click on the head opens them; NOT AT AH shows its first icons while closed.
	local foldable = { offAuction = true, hidden = true }
	-- A second after the mouse leaves the table (its heads, rows, gaps and scroll bar), the rows take their new order.
	-- The scroll bar and the gaps have no OnLeave of ours, so the check looks again while the mouse is still there.
	local function releaseHold()
		holdGeneration = holdGeneration + 1
		local generation = holdGeneration
		local function check()
			if generation ~= holdGeneration then return end
			if not InCombatLockdown() and list:IsVisible() and (list.scrollArea:IsMouseOver() or list.tableHead:IsMouseOver()) then
				C_Timer.After(holdSeconds, check)
			else
				Planner.SetSellingListHeld(false)
			end
		end
		C_Timer.After(holdSeconds, check)
	end
	local function createRowParts(row)
		row.wash = Style.Selection(row)
		-- A row first in line at AH: a green tint over the whole row.
		row.tint = Style.Fill(row, "BACKGROUND", "green", 0.075)
		row.tint:SetAllPoints()
		-- A check changed its price or status: a gold glow that fades in 2 s, an animation, no OnUpdate.
		row.glow = Style.Fill(row, "BACKGROUND", "gold", 0.22)
		row.glow:SetAllPoints()
		row.glow:Hide()
		row.glowFade = row.glow:CreateAnimationGroup()
		local fade = row.glowFade:CreateAnimation("Alpha")
		fade:SetFromAlpha(1)
		fade:SetToAlpha(0)
		fade:SetDuration(rowGlowSeconds)
		row.glowFade:SetScript("OnFinished", function() row.glow:Hide() end)
		row.glowFade:SetScript("OnStop", function() row.glow:Hide() end)
		row.icon = Style.Icon(row, iconSize)
		row.name = Style.Text(row, tableNameSize)
		row.name.mayShorten = true
		-- After the name: AH loses money on it (its hover is the row's).
		row.lossGlyph = Style.Glyph(row, "warning", 16, "redHi")
		row.cells = {}
		for _, name in ipairs(cellNames) do
			row.cells[name] = Style.Text(row, Style.size.body)
			row.cells[name]:SetJustifyH("RIGHT")
		end
		row.statusHead = Style.Text(row, Style.size.caption, "textDim")
		row.status = Style.Chip(row)
		row.statusGlyph = Style.Glyph(row.status, "check", 12, "green")
		row.statusGlyph:SetPoint("LEFT", 9, 0)
		row.dash = Style.Text(row, Style.size.body, "faint")
		row.dash:SetText("–")
		-- A group's head: its name, the count, the note on the right, and the Hidden group's chevron.
		row.groupName = Style.Text(row, Style.size.caption, "gold", true)
		row.groupCount = Style.Text(row, Style.size.caption, "textDim")
		row.groupNote = Style.Text(row, Style.size.caption, "textDim")
		row.groupGlyph = Style.Glyph(row, "chevron", 12, "textDim")
		row.groupIcons = {}
		row.line = Style.Hairline(row, Style.tableLine.row)
		row.line:SetPoint("BOTTOMLEFT")
		row.line:SetPoint("BOTTOMRIGHT")
		-- A hidden row's way back.
		row.showAgain = Style.Button(row, "Show again", "quiet", function(self) Planner.SetSellingHidden(self:GetParent().data.row.itemID, false) end, nil, 28)
		row.stateGlyph = Style.Glyph(row, "check", 14, "green")
		-- The spinner turns while a post or cancel waits; an animation, no OnUpdate.
		row.spin = row.stateGlyph:CreateAnimationGroup()
		row.spin:SetLooping("REPEAT")
		local turn = row.spin:CreateAnimation("Rotation")
		turn:SetDegrees(-360)
		turn:SetDuration(0.9)
		row.state = Style.Text(row, Style.size.body)
		Style.AddHighlight(row, 0.04)
		-- Left-click picks the row; right-click searches AH for its item, as every item in the planner does.
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		function row.onClick(self, button)
			local data = self.data
			if data.kind == "group" then
				if foldable[data.group] and button == "LeftButton" then actions.ToggleGroup(data.group) end
				return
			end
			local item = data.row
			if not item then return end
			if button == "RightButton" then
				Planner.SearchItemAtAuction(item.itemID)
			else
				actions.PickRow(item)
			end
		end
		-- The Action button: the row's Next (post with its count, or cancel) at once. Only what the row shows: not
		-- while its Next says Posting or Posted.
		function row.doNext(self)
			local item = self.data.row
			if item and item.rowAction == "price" then
				actions.SetPrice(item)
			elseif item and item.rowAction and not item.isPending and not buttonStateOf(item) then
				Planner.DoSellingNext(item.itemID, { item.rowAction, item.postPrice, item.postCount, item.cancelAuction and item.cancelAuction.auctionID })
			end
		end
		row:SetScript("OnClick", row.onClick)
		-- Mouse 4 on a row: its own Next, like its Action button; a row with none does nothing.
		row:HookScript("OnMouseUp", function(self, mouseButton) if mouseButton == "Button4" then self.doNext(self) end end)
		function row.onEnter(self)
			self.highlight:SetShown(true)
			holdGeneration = holdGeneration + 1
			Planner.SetSellingListHeld(true)
			if self.data.row then showRowTooltip(self, self.data.row) end
		end
		row:HookScript("OnEnter", row.onEnter)
		function row.onLeave()
			GameTooltip:Hide()
			releaseHold()
		end
		row:SetScript("OnLeave", row.onLeave)
	end
	-- layout.columns: each column's right edge (from the row's right, negative) and width, set by list.Fill.
	local function fillRow(row, data)
		row.data = data
		row:SetHeight(data.height)
		local isHeader, isGroup, item = data.kind == "header", data.kind == "group", data.row
		local columns = layout.columns
		local centerY = -data.height / 2
		local isCalm = item ~= nil and item.nextKind == nil
		row.wash:SetShown(item ~= nil and item.isPicked)
		row.wash:SetColor("gold", 0.12)
		row.tint:SetShown(item ~= nil and not item.isHidden and not item.isPicked and statusOf(item) == "green")
		row:EnableMouse(not isHeader)
		row.icon:SetShown(item ~= nil)
		Planner.DrawSellMark(row, row.icon, item and not item.isHidden and item.mark or nil, false, true)
		row.line:SetShown(not isGroup)
		row.line:SetColorTexture(1, 1, 1, isHeader and Style.tableLine.head or Style.tableLine.row)
		for _, region in ipairs({ row.groupName, row.groupCount, row.groupNote, row.groupGlyph }) do region:SetShown(isGroup) end
		for _, groupIcon in ipairs(row.groupIcons) do groupIcon:Hide() end
		row.showAgain:SetShown(item ~= nil and item.isHidden)
		-- The glow belongs to its item: a frame that shows another one, or a head, drops it.
		local itemID = item and item.itemID
		-- A hidden frame stops its animation without OnFinished: a glow that does not play is hidden.
		if row.glowItemID ~= itemID or not row.glowFade:IsPlaying() then
			row.glowFade:Stop()
			row.glow:Hide()
			row.glowItemID = itemID
		end
		if isGroup then
			for _, cell in pairs(row.cells) do cell:Hide() end
			for _, region in ipairs({ row.statusHead, row.status, row.dash, row.state, row.stateGlyph, row.name, row.lossGlyph }) do region:Hide() end
			if row.actionButton then row.actionButton:Hide() end
			if row.headGlyph then row.headGlyph:Hide() end
			row.spin:Stop()
			local x = 8
			row.groupGlyph:SetShown(foldable[data.group] == true)
			if foldable[data.group] then
				row.groupGlyph:ClearAllPoints()
				row.groupGlyph:SetPoint("LEFT", row, "BOTTOMLEFT", 8, 13)
				row.groupGlyph:SetRotation(data.isOpen and 0 or math.pi / 2)
				x = 26
			end
			-- Only TO POST is gold: the rows to act on. The rest wait for you or need nothing.
			Style.SetTextColor(row.groupName, data.group == "post" and "gold" or "textDim")
			local iconRight = -rowEdge
			for index, iconItem in ipairs(data.icons or {}) do
				local groupIcon = row.groupIcons[index]
				if not groupIcon then
					groupIcon = Style.Icon(row, groupIconSize)
					groupIcon:EnableMouse(true)
					groupIcon:SetScript("OnEnter", function(self) showItemTooltip(self, self.itemID) end)
					groupIcon:SetScript("OnLeave", function() GameTooltip:Hide() end)
					-- Right-click searches AH, a left-click opens the group like its head.
					Planner.SearchItemOnRightClick(groupIcon)
					groupIcon:HookScript("OnMouseUp", function(_, button) if button == "LeftButton" then actions.ToggleGroup("offAuction") end end)
					row.groupIcons[index] = groupIcon
				end
				groupIcon.itemID = iconItem.itemID
				groupIcon:SetIcon(C_Item.GetItemIconByID(iconItem.itemID), iconItem.quality)
				groupIcon:ClearAllPoints()
				groupIcon:SetPoint("RIGHT", row, "BOTTOMRIGHT", iconRight, 13)
				groupIcon:Show()
				iconRight = iconRight - groupIconSize - 4
			end
			row.groupName:SetText(groupNames[data.group])
			row.groupName:ClearAllPoints()
			row.groupName:SetPoint("LEFT", row, "BOTTOMLEFT", x, 13)
			row.groupCount:SetText(data.countText)
			row.groupCount:ClearAllPoints()
			row.groupCount:SetPoint("LEFT", row.groupName, "RIGHT", 8, 0)
			row.groupNote:SetText(data.note or "")
			row.groupNote:ClearAllPoints()
			row.groupNote:SetPoint("RIGHT", row, "BOTTOMRIGHT", -rowEdge, 13)
			return
		end
		local function place(cell, text, column)
			cell:SetShown(column ~= nil)
			if not column then return end
			cell:SetFontObject(Style.FontObject(isHeader and Style.size.caption or Style.size.body))
			Style.SetTextColor(cell, (isHeader or isCalm) and "textDim" or "text")
			cell:SetWidth(column.width + 40)
			cell:ClearAllPoints()
			cell:SetPoint("RIGHT", row, "TOPRIGHT", column.right, centerY)
			cell:SetText(text)
		end
		local cells, faintDash = row.cells, Style.Colorize("faint", "–")
		local listedText = item and countText(item.ahCount)
		if item and item.ahCount > 0 and item.endsAt and not layout.isListedShort then listedText = listedText .. Style.Colorize("faint", " · " .. timeLeftText(item.endsAt)) end
		local nextText = faintDash
		local actionKind, actionText, actionGlyph, actionColor = actionChipOf(item)
		if item and not item.isHidden and item.rowAction == "post" and item.postCount == 0 then
			nextText = Style.Colorize("faint", "None")
		elseif item and not actionKind and item.nextKind == "disenchant" then
			nextText = Style.Colorize("sellDisenchant", "Disenchant")
		end
		local priceCopper = item and (item.postPrice or item.ownLowest)
		place(cells.bags, isHeader and cellHeads.bags or countText(item.bags), columns.bags)
		place(cells.listed, isHeader and cellHeads.listed or listedText, columns.listed)
		place(cells.price, isHeader and cellHeads.price or (priceCopper and Style.GoldText(priceCopper) or faintDash), columns.price)
		-- Next: what its Action button or the key does, or what the last click is doing.
		local stateText, stateGlyph, stateColor
		if item then stateText, stateGlyph, stateColor = buttonStateOf(item) end
		place(cells.next, isHeader and cellHeads.next or nextText, columns.next)
		-- The action button is made on first use: most rows never need it. All are as wide as the column, so they line up.
		local isChip = actionKind ~= nil and not stateText
		if isChip and not row.actionButton then row.actionButton = createActionButton(row) end
		if row.actionButton then row.actionButton:SetShown(isChip) end
		if isChip then
			row.actionButton:SetLabel(actionText)
			row.actionButton:SetGlyph(actionGlyph, actionColor)
			row.actionButton:SetWidth(columns.next.width)
			-- Set price only opens the price field.
			row.actionButton:SetEnabled(item.rowAction == "price" or not Planner.IsSellSending())
			row.actionButton:ClearAllPoints()
			row.actionButton:SetPoint("RIGHT", row, "TOPRIGHT", columns.next.right, centerY)
		end
		if stateText or isChip or (item and item.isHidden) then cells.next:Hide() end
		if item and item.isHidden then stateText = nil end
		row.state:SetShown(stateText ~= nil)
		row.stateGlyph:SetShown(stateText ~= nil)
		if stateText then
			row.state:SetText(stateText)
			Style.SetTextColor(row.state, stateColor)
			Style.SetGlyph(row.stateGlyph, stateGlyph, stateColor)
			if stateGlyph == "spinner" then
				if not row.spin:IsPlaying() then row.spin:Play() end
			else
				row.spin:Stop()
			end
			row.state:ClearAllPoints()
			row.state:SetPoint("RIGHT", row, "TOPRIGHT", columns.next.right, centerY)
			row.stateGlyph:ClearAllPoints()
			row.stateGlyph:SetPoint("RIGHT", row.state, "LEFT", -6, 0)
		else
			row.spin:Stop()
		end
		if item and item.isHidden then
			row.showAgain:SetWidth(textWidth(measures.body, "Show again") + 28)
			row.showAgain:ClearAllPoints()
			row.showAgain:SetPoint("RIGHT", row, "TOPRIGHT", -rowEdge, centerY)
			for _, name in ipairs({ "next", "price" }) do cells[name]:Hide() end
		end
		-- Status: a pill with its glyph, the undercut amount inside it, always in its own column.
		local statusLeft = columns.status.right - columns.status.width
		local textX = 8 + iconSize + 10
		row.statusHead:SetShown(isHeader)
		if isHeader then
			row.statusHead:SetText("Status")
			row.statusHead:ClearAllPoints()
			row.statusHead:SetPoint("LEFT", row, "TOPRIGHT", statusLeft, centerY)
		end
		local statusKind = item and not item.isHidden and setStatusPill(row.status, row.statusGlyph, item) or nil
		row.status:SetShown(statusKind ~= nil)
		row.dash:SetShown(item ~= nil and not item.isHidden and statusKind == nil)
		local function placeStatus(region, x)
			region:ClearAllPoints()
			region:SetPoint("LEFT", row, "TOPRIGHT", statusLeft + x, centerY)
		end
		if statusKind then
			placeStatus(row.status, 0)
		elseif item and not item.isHidden then
			placeStatus(row.dash, 2)
		end
		row.name:ClearAllPoints()
		row.lossGlyph:Hide()
		if isHeader then
			row.name:SetFontObject(Style.FontObject(Style.size.caption))
			row.name:SetText("Item")
			Style.SetTextColor(row.name, "textDim")
			row.name:SetWidth(0)
			row.name:SetPoint("LEFT", row, "TOPLEFT", 8, centerY)
			row.name:Show()
			return
		end
		row.name:Show()
		local changedAt = Planner.sellingChangedAt[item.itemID]
		if changedAt and not item.isHidden and glowShown[item.itemID] ~= changedAt and GetTime() - changedAt < glowWindowSeconds then
			glowShown[item.itemID] = changedAt
			row.glowFade:Stop()
			row.glow:Show()
			row.glowFade:Play()
		end
		row.icon:SetIcon(C_Item.GetItemIconByID(item.itemID), item.quality)
		row.icon:ClearAllPoints()
		row.icon:SetPoint("LEFT", row, "TOPLEFT", 8, centerY)
		row.name:SetFontObject(Style.FontObject(tableNameSize))
		setQualityName(row.name, item)
		if item.isHidden then Style.SetTextColor(row.name, "textDim") end
		local isLoss = isLossAtAuction(item)
		row.name:SetWidth(math.min(data.nameWidth, layout.nameRight - textX - (isLoss and lossGlyphRoom or 0)))
		row.name:SetPoint("LEFT", row, "TOPLEFT", textX, centerY)
		row.lossGlyph:SetShown(isLoss)
		if isLoss then
			row.lossGlyph:ClearAllPoints()
			row.lossGlyph:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
		end
	end
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtentCalculator(function(_, data) return data.height end)
	view:SetElementInitializer("Button", function(row, data)
		if not row.cells then createRowParts(row) end
		fillRow(row, data)
	end)
	-- The scroll bar's room is kept, so no column slides when the bar comes or goes.
	list.scrollBox = Style.ScrollList(list.scrollArea, view, true)
	-- The heads: a row of their own, as wide as the list's rows (the scroll bar's room comes and goes with them).
	list.tableHead = CreateFrame("Button", nil, list)
	createRowParts(list.tableHead)
	list.tableHead:SetHeight(tableHeadHeight)
	list.tableHead:SetPoint("BOTTOMLEFT", list.scrollBox, "TOPLEFT")
	list.tableHead:SetPoint("BOTTOMRIGHT", list.scrollBox, "TOPRIGHT")

	-- selling: Planner.SellingRows; width: the list's width; openGroups: the folded groups the player opened.
	function list.Fill(selling, width, openGroups)
		local rowWidth = width - scrollSpace
		local function columnWidth(head, sample)
			return math.max(textWidth(measures.caption, head), textWidth(measures.body, sample))
		end
		-- Each column starts as wide as its widest usual text, so a row that changes (a post, an undercut) moves no
		-- column, no name wraps anew and no row changes height. Wider texts widen it, and it stays that wide.
		local statusGlyphRoom = 16 + 16
		local widths = { bags = columnWidth(cellHeads.bags, "999"), listed = columnWidth(cellHeads.listed, "999 · 48 h"), listedShort = columnWidth(cellHeads.listed, "999"),
			next = math.max(textWidth(measures.caption, cellHeads.next) + 14 + 5, textWidth(measures.body, "Cancel 9") + actionButtonPadding,
				textWidth(measures.body, "Set price") + actionButtonPadding,
				textWidth(measures.body, "Posting 99") + 20),
			price = columnWidth(cellHeads.price, "99.99g"),
			status = math.max(textWidth(measures.caption, "UNDERCUT 0.0000g") + statusGlyphRoom, textWidth(measures.caption, "UNDERCUT 99.99g") + statusGlyphRoom,
				textWidth(measures.caption, "TO DISENCHANT") + statusGlyphRoom, textWidth(measures.caption, "NOT POSTED") + statusGlyphRoom) }
		for _, row in ipairs(selling.rows) do
			widths.bags = math.max(widths.bags, textWidth(measures.body, tostring(row.bags)))
			widths.listedShort = math.max(widths.listedShort, textWidth(measures.body, tostring(row.ahCount)))
			widths.listed = math.max(widths.listed, textWidth(measures.body, row.ahCount .. " · 48 h"))
			local _, actionText = actionChipOf(row)
			if actionText then widths.next = math.max(widths.next, textWidth(measures.body, actionText) + actionButtonPadding) end
			if row.nextKind == "disenchant" then widths.next = math.max(widths.next, textWidth(measures.body, "Disenchant")) end
			local price = row.postPrice or row.ownLowest
			if price then widths.price = math.max(widths.price, textWidth(measures.body, Style.GoldText(price))) end
			widths.next = math.max(widths.next, textWidth(measures.body, "Posting " .. math.max(row.ahShare, row.postCount or 0)) + 20)
			local _, statusText, statusGlyph = statusOf(row)
			if statusText == "UNDERCUT" then statusText = statusText .. " " .. Style.GoldText(row.undercutBy, "plain") end
			if statusText then widths.status = math.max(widths.status, textWidth(measures.caption, statusText) + 16 + (statusGlyph and 16 or 0)) end
		end
		layout.widest = layout.widest or {}
		for name, columnWidthNow in pairs(widths) do
			widths[name] = math.max(columnWidthNow, layout.widest[name] or 0)
			layout.widest[name] = widths[name]
		end
		-- Right to left: Action, Price, Listed, Bags, Status. The money of a post (deposit, you get) is in the row's hover
		-- and the right card.
		local columns, right
		local function addColumn(name, columnWidthNow, gapAfter)
			columns[name] = { right = right, width = columnWidthNow }
			right = right - columnWidthNow - gapAfter
		end
		-- Names keep at least 120 px (a longer name ends in "..."). Each step that does not fit gives up more: 1 everything,
		-- 2 the time left under Listed (in the hover of ON AH), 3 Bags and Listed (in the right card), only below the
		-- window's one width.
		local columnGap = 12
		local function placeColumns(stage)
			columns, right = {}, -rowEdge
			addColumn("next", widths.next, columnGap)
			addColumn("price", widths.price, columnGap)
			if stage < 3 then
				addColumn("listed", stage >= 2 and widths.listedShort or widths.listed, columnGap)
				addColumn("bags", widths.bags, 20)
			end
			addColumn("status", widths.status, columnGap)
		end
		local stage = 1
		placeColumns(stage)
		while stage < 3 and rowWidth + right - (8 + iconSize + 10) < 120 do
			stage = stage + 1
			placeColumns(stage)
		end
		layout.isListedShort = stage >= 2
		layout.columns, layout.nameRight = columns, rowWidth + right
		fillRow(list.tableHead, { kind = "header", key = "header", height = tableHeadHeight })
		local rows, signatureParts = {}, {}
		-- TO POST counts the rows still to post (a posted row stays in it, green); the others count their rows.
		local groupCounts, groupIcons, postLeft = {}, {}, 0
		for _, row in ipairs(selling.rows) do
			groupCounts[row.group] = (groupCounts[row.group] or 0) + 1
			if row.group == "post" and row.nextKind == "post" then postLeft = postLeft + 1 end
			groupIcons[row.group] = groupIcons[row.group] or {}
			if #groupIcons[row.group] < maxGroupIcons then table.insert(groupIcons[row.group], { itemID = row.itemID, quality = row.quality }) end
		end
		local lastGroup
		for _, row in ipairs(selling.rows) do
			local isOpen = not foldable[row.group] or openGroups[row.group] == true
			if row.group ~= lastGroup then
				lastGroup = row.group
				local countText = row.group == "post" and tostring(postLeft) or tostring(groupCounts[row.group])
				local icons = row.group == "offAuction" and not isOpen and groupIcons[row.group] or nil
				rows[#rows + 1] = { kind = "group", key = "group:" .. row.group, group = row.group, countText = countText, height = groupHeight,
					note = row.group == "hidden" and "not checked" or nil, isOpen = isOpen, icons = icons }
				signatureParts[#signatureParts + 1] = row.group .. tostring(isOpen)
			end
			if isOpen then
				-- Every item row has one height: a long name ends in "...", never wraps.
				rows[#rows + 1] = { kind = "item", key = row.itemID, row = row, nameWidth = textWidth(measures.tableName, row.name), height = itemRowHeight }
				signatureParts[#signatureParts + 1] = row.itemID
			end
		end
		Style.ShowListData(list.scrollBox, table.concat(signatureParts, ","), rows, function() return CreateDataProvider(rows) end, fillRow)
	end

	-- The Stats view: totals in tiles, then per item sold, unsold, sell rate, average price, earned and deposits lost
	-- (Planner.AllAuctionStats, all time), sorted by the clicked head; a total last.
	list.soldArea = CreateFrame("Frame", nil, list)
	list.soldArea:SetPoint("TOPLEFT", 0, -topY)
	list.soldArea:SetPoint("BOTTOMRIGHT")
	local statColumns = { "sold", "unsold", "rate", "average", "earned", "deposits" }
	local statHeads = { name = "Item", sold = "Sold", unsold = "Unsold", rate = "Sell rate", average = "Avg price", earned = "Earned", deposits = "Deposits lost" }
	local tileKeys = { { "sold", "Sold" }, { "unsold", "Unsold" }, { "rate", "Sell rate" }, { "earned", "Earned" }, { "deposits", "Deposits lost" } }
	local tileHeight, rateBarWidth, headY = 58, 56, 58 + 12
	list.tiles = {}
	for index, tile in ipairs(tileKeys) do
		local frame = CreateFrame("Frame", nil, list.soldArea)
		frame:SetHeight(tileHeight)
		frame.fill = Style.RoundedFill(frame, Style.radius.control)
		frame.fill:SetColor("ink", 0.35)
		frame.label = Style.Text(frame, Style.size.caption, "textDim")
		frame.label:SetPoint("TOPLEFT", 12, -8)
		frame.label:SetText(tile[2])
		frame.value = Style.Text(frame, Style.size.title, "text", true)
		frame.value:SetPoint("TOPLEFT", 12, -28)
		list.tiles[index] = frame
	end
	local sortKey, isAscending = "earned", false
	list.heads = {}
	for _, key in ipairs({ "name", "sold", "unsold", "rate", "average", "earned", "deposits" }) do
		local head = CreateFrame("Button", nil, list.soldArea)
		head:SetHeight(headerHeight)
		head.label = Style.Text(head, Style.size.caption, "textDim")
		head.label:SetText(statHeads[key])
		head.arrow = Style.Glyph(head, "arrow", 12, "gold")
		head:SetScript("OnClick", function()
			if sortKey == key then isAscending = not isAscending else sortKey, isAscending = key, key == "name" end
			actions.ShowSold(true)
		end)
		list.heads[key] = head
	end
	list.statsArea = CreateFrame("Frame", nil, list.soldArea)
	list.statsArea:SetPoint("TOPLEFT", 0, -(headY + headerHeight))
	list.statsArea:SetPoint("BOTTOMRIGHT")
	list.soldEmpty = Style.Text(list.soldArea, Style.size.body, "textDim")
	list.soldEmpty:SetPoint("TOPLEFT", 8, -(headY + headerHeight + 12))
	list.soldEmpty:SetText("No auction has ended yet")
	local statsLayout = {}
	local function statTexts(values, isTotal)
		local rate = sellRate(values)
		local average = averagePrice(values)
		local unsold = values.expired + values.cancelled
		return { sold = countText(values.sold), unsold = countText(unsold, "amber"), rate = rate and (rate .. "%") or Style.Colorize("faint", "–"),
			average = average and Style.GoldText(average) or Style.Colorize("faint", "–"),
			earned = values.earned > 0 and Style.GoldText(values.earned) or Style.Colorize("faint", "–"), deposits = depositsText(values.deposits),
			hasBar = rate ~= nil and not isTotal, rateValue = rate }
	end
	local function fillStatRow(row, data)
		if not row.cells then
			row.icon = Style.Icon(row, iconSize)
			row.name = Style.Wrap(Style.Text(row, Style.size.body), 2)
			row.cells = {}
			for _, key in ipairs(statColumns) do
				row.cells[key] = Style.Text(row, Style.size.body)
				row.cells[key]:SetJustifyH("RIGHT")
			end
			row.rateBack = Style.Fill(row, "ARTWORK", "amber", 0.35)
			row.rateBack:SetSize(rateBarWidth, 6)
			row.rateFill = Style.Fill(row, "OVERLAY", "green")
			row.rateFill:SetHeight(6)
			row.line = Style.Hairline(row, 0.1)
			row.line:SetPoint("TOPLEFT")
			row.line:SetPoint("TOPRIGHT")
			row:EnableMouse(true)
			row:SetScript("OnEnter", function(self)
				local item = self.data.item
				if not item then return end
				showItemTooltip(self, item.itemID)
				addResultLines(item.itemID)
				GameTooltip:Show()
			end)
			row:SetScript("OnLeave", function() GameTooltip:Hide() end)
			Planner.SearchItemOnRightClick(row, function(self) return self.data.item and self.data.item.itemID end)
		end
		row.data = data
		row:SetHeight(data.height)
		local item, isTotal = data.item, data.kind == "total"
		local centerY = -data.height / 2
		row.line:SetShown(isTotal)
		row.icon:SetShown(item ~= nil)
		local x = 8
		if item then
			row.icon:SetIcon(C_Item.GetItemIconByID(item.itemID), item.quality)
			row.icon:ClearAllPoints()
			row.icon:SetPoint("LEFT", row, "TOPLEFT", x, centerY)
			x = x + iconSize + 10
			setQualityName(row.name, item)
		else
			row.name:SetText("All items")
			Style.SetTextColor(row.name, "text")
		end
		row.name:SetFontObject(Style.FontObject(Style.size.body, isTotal))
		row.name:ClearAllPoints()
		row.name:SetPoint("LEFT", row, "TOPLEFT", x, centerY)
		row.name:SetWidth(statsLayout.nameRight - x)
		row.name:SetHeight(data.nameLines * 20)
		local texts = statTexts(data.values, isTotal)
		for _, key in ipairs(statColumns) do
			local cell = row.cells[key]
			cell:SetFontObject(Style.FontObject(Style.size.body, isTotal))
			Style.SetTextColor(cell, "text")
			cell:SetWidth(statsLayout.columns[key].width)
			cell:ClearAllPoints()
			cell:SetPoint("RIGHT", row, "TOPRIGHT", statsLayout.columns[key].right, centerY)
			cell:SetText(texts[key])
		end
		row.rateBack:SetShown(texts.hasBar)
		row.rateFill:SetShown(texts.hasBar and texts.rateValue > 0)
		if texts.hasBar then
			local barRight = statsLayout.columns.rate.right - statsLayout.rateTextWidth - 8
			row.rateBack:ClearAllPoints()
			row.rateBack:SetPoint("RIGHT", row, "TOPRIGHT", barRight, centerY)
			row.rateFill:ClearAllPoints()
			row.rateFill:SetPoint("LEFT", row.rateBack, "LEFT")
			row.rateFill:SetWidth(math.max(1, rateBarWidth * texts.rateValue / 100))
		end
	end
	local statsView = CreateScrollBoxListLinearView()
	statsView:SetElementExtentCalculator(function(_, data) return data.height end)
	statsView:SetElementInitializer("Frame", fillStatRow)
	list.soldScrollBox = Style.ScrollList(list.statsArea, statsView)

	local function sortValue(stats, key)
		if key == "unsold" then return stats.expired + stats.cancelled end
		if key == "rate" then return sellRate(stats) or -1 end
		if key == "average" then return averagePrice(stats) or -1 end
		return stats[key]
	end

	function list.FillSold(width)
		local rowWidth = width - scrollSpace
		local items, totals = {}, { sold = 0, expired = 0, cancelled = 0, earned = 0, deposits = 0, items = 0 }
		for itemID, stats in pairs(Planner.AllAuctionStats()) do
			items[#items + 1] = { itemID = itemID, stats = stats, name = Planner.ItemName({ itemID = itemID, name = "" }), quality = select(3, C_Item.GetItemInfo(itemID)) }
			for key in pairs(totals) do totals[key] = totals[key] + stats[key] end
		end
		table.sort(items, function(first, second)
			if sortKey ~= "name" then
				local firstValue, secondValue = sortValue(first.stats, sortKey), sortValue(second.stats, sortKey)
				if firstValue ~= secondValue then
					if isAscending then return firstValue < secondValue end
					return firstValue > secondValue
				end
			end
			if first.name ~= second.name then
				if sortKey == "name" and not isAscending then return first.name > second.name end
				return first.name < second.name
			end
			return first.itemID < second.itemID
		end)
		-- The tiles: the totals, five in a row.
		local tileWidth = (width - 4 * 8) / 5
		local totalTexts = statTexts(totals, true)
		for index, tile in ipairs(list.tiles) do
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", (index - 1) * (tileWidth + 8), 0)
			tile:SetWidth(tileWidth)
			local key = tileKeys[index][1]
			tile.value:SetText(key == "unsold" and Style.Colorize("amber", tostring(totals.expired + totals.cancelled)) or totalTexts[key])
		end
		-- Right to left, each as wide as its head or its widest value.
		local widths = {}
		for _, key in ipairs(statColumns) do widths[key] = textWidth(measures.caption, statHeads[key]) + (key == sortKey and 16 or 0) end
		local rateTextWidth = textWidth(measures.body, "100%")
		widths.rate = math.max(widths.rate, rateBarWidth + 8 + rateTextWidth)
		local function widen(values, measure)
			local texts = statTexts(values)
			for _, key in ipairs(statColumns) do widths[key] = math.max(widths[key], textWidth(measure, texts[key])) end
		end
		for _, item in ipairs(items) do widen(item.stats, measures.body) end
		widen(totals, measures.bodySemibold)
		local columns, right = {}, -rowEdge
		for index = #statColumns, 1, -1 do
			local key = statColumns[index]
			columns[key] = { right = right, width = widths[key] }
			right = right - widths[key] - 20
		end
		statsLayout.columns, statsLayout.nameRight, statsLayout.rateTextWidth = columns, rowWidth + right, rateTextWidth
		-- The heads: fixed over the list; the sorted one is light with its arrow (up when it goes up).
		for key, head in pairs(list.heads) do
			local isSorted = key == sortKey
			Style.SetTextColor(head.label, isSorted and "title" or "textDim")
			head.arrow:SetShown(isSorted)
			head.arrow:SetRotation(isAscending and math.pi or 0)
			local labelWidth = textWidth(measures.caption, statHeads[key])
			head.label:ClearAllPoints()
			head.arrow:ClearAllPoints()
			head:ClearAllPoints()
			if key == "name" then
				head:SetPoint("TOPLEFT", 0, -headY)
				head:SetWidth(8 + labelWidth + 20)
				head.label:SetPoint("LEFT", 8, 0)
				head.arrow:SetPoint("LEFT", head.label, "RIGHT", 4, 0)
			else
				head:SetPoint("TOPRIGHT", list.soldArea, "TOPRIGHT", columns[key].right, -headY)
				head:SetWidth(columns[key].width)
				head.label:SetPoint("RIGHT")
				head.arrow:SetPoint("RIGHT", head.label, "LEFT", -4, 0)
			end
		end
		local rows, signatureParts = {}, {}
		for _, item in ipairs(items) do
			local nameRoom = statsLayout.nameRight - (8 + iconSize + 10)
			local nameLines = lineCount(measures.body, item.name, nameRoom) > 1 and 2 or 1
			rows[#rows + 1] = { kind = "item", key = item.itemID, item = item, values = item.stats, nameLines = nameLines, height = math.max(rowHeight, 8 + nameLines * 20 + 8) }
			signatureParts[#signatureParts + 1] = item.itemID .. ":" .. nameLines
		end
		if #items > 0 then rows[#rows + 1] = { kind = "total", key = "total", values = totals, nameLines = 1, height = rowHeight } end
		list.soldEmpty:SetShown(#items == 0)
		for _, head in pairs(list.heads) do head:SetShown(#items > 0) end
		Style.ShowListData(list.soldScrollBox, table.concat(signatureParts, ",") .. ":" .. rowWidth .. ":" .. sortKey .. tostring(isAscending) .. ":"
			.. Planner.auctionResultsVersion, rows, function() return CreateDataProvider(rows) end, fillStatRow)
	end

	-- isSold: the Stats view instead of your items and the bag tray.
	function list.ShowView(isSold)
		if list.isSold == isSold then return end
		list.isSold = isSold
		list.switch:Select(isSold and 2 or 1)
		list.bags:SetShown(not isSold)
		list.scrollArea:SetShown(not isSold)
		list.tableHead:SetShown(not isSold)
		list.soldArea:SetShown(isSold)
		if not isSold then list.soldEmpty:Hide() end
	end
	return list
end

----------------------------------------------------------------------------------------------------
-- The picked item: where it sells, its way and post count, your auctions, ON AH (the listings in the AH's order,
-- yours as a fill), its value and SOLD by day
----------------------------------------------------------------------------------------------------
local wayNames = { ah = "AH", vendor = "Vendor", de = "Disenchant", keep = "Keep" }
local wayIndex = { ah = 1, vendor = 2, de = 3, keep = 4 }

-- Why Disenchant cannot be picked for a row, nil when it can.
local function disenchantOffReason(row)
	if not row.isDisenchantable then return "Cannot be disenchanted" end
	if not Planner.IsDisenchantCounted() then return "Count disenchanting is off in the Professions settings" end
	if row.bags > 0 and row.boundCount >= row.bags and not Planner.CanDisenchant(row.itemID, true) then
		return "Soulbound: disenchant it on a character with Enchanting"
	end
end

-- The bill under POST AT: the tops of its four lines, and its height with the note under the last.
local billLineTops, billHeight = { 0, 26, 60, 86 }, 86 + 24 + 20
-- How long after a wheel that scrolled the card the count box passes the wheel on to the card.
local wheelScrollHold = 0.6
-- ON AH in the right card: the listings shown before your own, the lowest first.
local maxLadderListings = 5

local priceBoxWidth = 136
local function buildDetail(card, measures)
	local Chart = Planner.Chart
	local panel = CreateFrame("Frame", nil, card)
	panel:SetPoint("TOPLEFT", 16, -16)
	panel:SetPoint("BOTTOMRIGHT", -16, 16)
	panel:Hide()
	panel.icon = Style.Icon(panel, 44)
	panel.icon:SetPoint("TOPLEFT")
	panel.icon:EnableMouse(true)
	panel.icon:SetScript("OnEnter", function(self) if panel.row then showRowTooltip(self, panel.row) end end)
	panel.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(panel.icon, function() return panel.row and panel.row.itemID end)
	panel.name = Style.Wrap(Style.Text(panel, Style.size.title, "text", true), 2)
	-- Under the name: the row's status pill and the age of its last check.
	panel.status = Style.Chip(panel)
	panel.statusGlyph = Style.Glyph(panel.status, "check", 12, "green")
	panel.statusGlyph:SetPoint("LEFT", 9, 0)
	panel.checkedAgo = Style.Text(panel, Style.size.caption, "textDim")
	-- Hide: the item goes to the Hidden group, never checked or posted; its row there shows it again.
	panel.remove = Style.GlyphButton(panel, "ban", function() Planner.SetSellingHidden(panel.itemID, not (panel.row and panel.row.isHidden)) end)
	panel.remove:SetPoint("TOPRIGHT", 0, -8)
	Style.SetTooltip(panel.remove, function()
		if panel.row and panel.row.isHidden then return "Show again", "Checked and posted again" end
		return "Hide", "Moves it to Hidden: not checked at AH, not posted"
	end)
	panel.area = Style.ScrollArea(panel)
	panel.area:SetPoint("BOTTOMRIGHT")
	-- The card moved under the mouse: the count box passes the wheel on for a moment (below).
	panel.area.onScrolled = function() panel.lastScrollAt = GetTime() end
	local content = panel.area.content
	local function caption(text)
		local label = Style.Text(content, Style.size.caption, "gold", true)
		label:SetText(text)
		return label
	end
	-- SELL AT: radios AH, Vendor, Disenchant and Keep in two columns, the reset glyph on the caption line when you
	-- picked one.
	panel.wayCaption = caption("SELL AT")
	panel.waySwitch = Style.Radios(content, { "AH", "Vendor", "Disenchant", "Keep" }, function(index)
		Planner.SetSellingWay(panel.row.itemID, ({ "ah", "vendor", "de", "keep" })[index])
	end, 2)
	panel.wayReset = Style.GlyphButton(content, "reset", function() Planner.SetSellingWay(panel.row.itemID, nil) end)
	Style.SetTooltip(panel.wayReset, function() return "Reset to " .. wayNames[panel.row.defaultWay] end)
	-- Under AH OR VENDOR: one click to the way that brings the most, when it is not the way now.
	panel.bestWay = Style.Button(content, "", "secondary", function() Planner.SetSellingWay(panel.row.itemID, panel.row.worth.best) end, "wand")
	-- POST AT: the price, AH's until you type your own (Planner.SetSellingPrice), then how many one post takes
	-- (Planner.SetSellingPostCount): - and + or typed, and the picks 1, Half and All.
	panel.postCaption = caption("POST AT")
	panel.postNote = Style.Text(content, Style.size.caption, "textDim")
	-- Every key counts at once, so the bill and the Post button always show what is typed. Not a price: AH's holds.
	local priceBox = Style.EditBox(content, "Set a price")
	priceBox:SetWidth(priceBoxWidth)
	priceBox:SetTextInsets(10, 26, 0, 0)
	priceBox.unit = Style.Text(priceBox, Style.size.body, "gold")
	priceBox.unit:SetPoint("RIGHT", -10, 0)
	priceBox.unit:SetText("g")
	priceBox:HookScript("OnTextChanged", function(self, isTyped)
		if isTyped and self.itemID == panel.row.itemID then Planner.SetSellingPrice(panel.row, Planner.ReadGold(self:GetText())) end
	end)
	priceBox:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
	priceBox:HookScript("OnEditFocusLost", function(self) self:SetText(panel.row.priceNow and goldEntryText(panel.row.priceNow) or "") end)
	priceBox:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		Planner.SetSellingPrice(panel.row, nil)
	end)
	panel.priceBox = priceBox
	panel.priceReset = Style.GlyphButton(content, "reset", function()
		priceBox:ClearFocus()
		Planner.SetSellingPrice(panel.row, nil)
	end)
	Style.SetTooltip(panel.priceReset, function() return "Reset to AH's price" end)
	panel.priceNote = Style.Text(content, Style.size.caption, "textDim")
	-- A count above the free copies takes ones your plans keep: said under the count.
	panel.takenNote = Style.Wrap(Style.Text(content, Style.size.caption, "amber"))
	local function setPerPost(value) Planner.SetSellingPostCount(panel.row, value) end
	panel.postStepper = Style.NumberStepper(content, setPerPost)
	-- The mouse wheel over the count box steps the count; anywhere else it scrolls the card. A wheel that was
	-- scrolling the card in the last moment keeps scrolling it, so the box sliding under the mouse changes nothing.
	panel.postStepper.value:EnableMouseWheel(true)
	panel.postStepper.value:SetScript("OnMouseWheel", function(self, delta)
		if panel.lastScrollAt and GetTime() - panel.lastScrollAt < wheelScrollHold then
			if panel.area:ScrollBy(delta) then panel.lastScrollAt = GetTime() end
			return
		end
		local row = panel.row
		-- At the end of its range a step changes nothing, and a saved count above To post stays. The wheel stops at the
		-- free copies: only a click or a typed count takes ones your plans keep.
		local count = row and row.postCount
		if not row or math.max(0, math.min(math.max(row.freeShare, count), count + delta)) == count then return end
		-- A typed number not yet entered would come back when the box loses focus.
		self:ClearFocus()
		setPerPost(count + delta)
	end)
	-- The bill of the next post: count x price, the AH cut, what you get, the deposit and when it comes back.
	panel.bill = CreateFrame("Frame", nil, content)
	panel.bill.lines = {}
	for index = 1, 4 do
		local line = { left = Style.Text(panel.bill, Style.size.body, index == 3 and "text" or "textDim", index == 3),
			right = Style.Text(panel.bill, Style.size.body, "text", index == 3) }
		line.left:SetPoint("TOPLEFT", 0, -billLineTops[index])
		line.right:SetPoint("TOPRIGHT", 0, -billLineTops[index])
		line.right:SetJustifyH("RIGHT")
		panel.bill.lines[index] = line
	end
	panel.bill.lines[3].left:SetText("You get when sold")
	panel.bill.lines[4].left:SetText("Deposit now")
	panel.bill.rule = Style.Hairline(panel.bill, Style.tableLine.row)
	panel.bill.rule:SetPoint("TOPLEFT", 0, -(billLineTops[3] - 6))
	panel.bill.rule:SetPoint("TOPRIGHT", 0, -(billLineTops[3] - 6))
	panel.bill.note = Style.Text(panel.bill, Style.size.caption, "faint")
	panel.bill.note:SetPoint("TOPLEFT", 0, -(billLineTops[4] + 24))
	panel.bill.note:SetText("Back when it sells, lost if it expires")
	panel.postPicks = {}
	for index, pick in ipairs({ function() return 1 end, function(row) return math.max(1, math.floor(row.freeShare / 2)) end, function(row) return row.freeShare end }) do
		local button = Style.Button(content, "1", "quiet", function()
			if index == 3 then Planner.SetSellingPerPost(panel.row.itemID, -1) else setPerPost(pick(panel.row)) end
		end, nil, 28)
		button.countOf = pick
		panel.postPicks[index] = button
	end
	-- The bar: listed, to post, to vendor, to disenchant, and what stays in the bags.
	panel.shareBar = CreateFrame("Frame", nil, content)
	panel.shareBar:SetHeight(10)
	panel.shareParts = {}
	for _, key in ipairs({ "listed", "toPost", "toVendor", "toDisenchant", "keptCarry", "keptProfession", "kept" }) do
		panel.shareParts[key] = Style.Fill(panel.shareBar, "ARTWORK", shareColors[key], 1)
	end
	panel.legend = {}
	for index = 1, 7 do
		local entry = { square = Style.Fill(content, "ARTWORK", "white"), count = Style.Text(content, Style.size.title, "text", true),
			label = Style.Text(content, Style.size.caption, "textDim") }
		entry.square:SetSize(10, 10)
		Style.Wrap(entry.label)
		panel.legend[index] = entry
	end
	panel.captions, panel.lines = {}, {}
	local function lineAt(index)
		local line = panel.lines[index]
		if line then return line end
		line = CreateFrame("Frame", nil, content)
		line:SetHeight(lineHeight + 4)
		line.fill = Style.RoundedFill(line, Style.radius.control)
		line.fill:SetColor("white", 0.05)
		line.left = Style.Text(line, Style.size.body)
		line.left:SetPoint("LEFT", 12, 0)
		line.mid = Style.Text(line, Style.size.body)
		line.chip = Style.Chip(line)
		line.right = Style.Text(line, Style.size.body)
		line.right:SetJustifyH("RIGHT")
		line.cancel = Style.GlyphButton(line, "close", function(self)
			Planner.SellingCancelAuction(self.itemID, self.auctionID)
		end)
		line.cancel:SetPoint("RIGHT", -4, 0)
		Style.SetTooltip(line.cancel, function(self)
			local blocker = InCombatLockdown() and "Not in combat" or Planner.SellingBlocker()
			return "Cancel this auction", blocker or "It comes back by mail. Its deposit is lost."
		end)
		-- The card sits at the window's right edge: its hovers open to the left.
		line:SetScript("OnEnter", function(self)
			if not self.tooltipTitle then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:SetText(self.tooltipTitle, 1, 1, 1)
			local dim = Style.color.textDim
			GameTooltip:AddLine(self.tooltipBody, dim[1], dim[2], dim[3], true)
			GameTooltip:Show()
		end)
		line:SetScript("OnLeave", function() GameTooltip:Hide() end)
		panel.lines[index] = line
		return line
	end

	-- AH OR VENDOR: the sell chance as a number and a bar, then what one brings at AH against the rest way.
	panel.chance = CreateFrame("Frame", nil, content)
	panel.chance:SetHeight(32)
	panel.chance.percent = Style.Text(panel.chance, Style.size.title, "text", true)
	panel.chance.percent:SetPoint("LEFT")
	panel.chance.oneIn = Style.Text(panel.chance, Style.size.caption, "textDim")
	panel.chance.oneIn:SetPoint("RIGHT")
	panel.chance.back = Style.Fill(panel.chance, "ARTWORK", "amber", 0.4)
	panel.chance.back:SetHeight(8)
	panel.chance.fill = Style.Fill(panel.chance, "OVERLAY", "green")
	panel.chance.fill:SetHeight(8)
	panel.chance.fill:SetPoint("LEFT", panel.chance.back, "LEFT")

	-- RESULTS: four tiles and a block per auction; the hover lists them by day.
	panel.results = CreateFrame("Frame", nil, content)
	panel.results:EnableMouse(true)
	panel.results:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(panel.row.name, 1, 1, 1)
		addResultLines(panel.row.itemID)
		Style.ShowTooltip()
	end)
	panel.results:SetScript("OnLeave", function() GameTooltip:Hide() end)
	panel.results.tiles = {}
	for index, label in ipairs({ "Sold", "Avg price", "Unsold", "Deposits lost" }) do
		local tile = CreateFrame("Frame", nil, panel.results)
		tile:SetHeight(resultTileHeight)
		tile.fill = Style.RoundedFill(tile, Style.radius.control)
		tile.fill:SetColor("ink", 0.35)
		tile.label = Style.Text(tile, Style.size.caption, "textDim")
		tile.label:SetPoint("TOPLEFT", 10, -8)
		tile.label:SetPoint("RIGHT", -6, 0)
		tile.label:SetText(label)
		tile.value = Style.Text(tile, Style.size.title, "text", true)
		tile.value:SetPoint("TOPLEFT", 10, -28)
		panel.results.tiles[index] = tile
	end
	panel.results.blocks = {}
	for index = 1, maxStripBlocks do panel.results.blocks[index] = Style.Fill(panel.results, "ARTWORK", "green") end
	-- PRICE: the AH lowest as a line, your sales as dots, prices on the right, dates under it.
	local chart = CreateFrame("Frame", nil, content)
	chart.plot = CreateFrame("Frame", nil, chart)
	chart.plot:SetPoint("TOPLEFT", 0, -8)
	chart.lines = Chart.NewPool(function() return chart.plot:CreateLine(nil, "ARTWORK") end)
	chart.gridLines = Chart.NewPool(function() return chart.plot:CreateLine(nil, "BACKGROUND") end)
	chart.texts = Chart.NewPool(function() return Style.Text(chart, Style.size.caption, "faint") end)
	chart.dots = Chart.NewPool(function() return Chart.CreateDot(chart.plot, "green") end)
	chart.lineKey = Style.Fill(chart, "ARTWORK", "textDim")
	chart.lineKey:SetSize(12, 2)
	chart.lineKey:SetPoint("BOTTOMLEFT", 0, 8)
	chart.lineLabel = Style.Text(chart, Style.size.caption, "textDim")
	chart.lineLabel:SetPoint("LEFT", chart.lineKey, "RIGHT", 6, 0)
	chart.lineLabel:SetText("AH lowest")
	chart.saleKey = Chart.CreateDot(chart, "green")
	chart.saleKey:SetPoint("LEFT", chart.lineLabel, "RIGHT", 16, 0)
	chart.saleLabel = Style.Text(chart, Style.size.caption, "textDim")
	chart.saleLabel:SetPoint("LEFT", chart.saleKey, "RIGHT", 4, 0)
	chart.saleLabel:SetText("Your sales")
	panel.chart = chart
	panel.bestDay = CreateFrame("Frame", nil, content)
	panel.bestDay:EnableMouse(true)
	panel.bestDay:SetScript("OnEnter", function(self)
		local bestDay = panel.row and Planner.ItemBestDay(panel.row.itemID)
		if bestDay then showBestDayTooltip(self, panel.row.name, bestDay) end
	end)
	panel.bestDay:SetScript("OnLeave", function() GameTooltip:Hide() end)
	panel.bestDay.bars, panel.bestDay.letters = {}, {}
	for index = 1, 7 do
		panel.bestDay.bars[index] = Style.Fill(panel.bestDay, "ARTWORK", "white", 0.3)
		panel.bestDay.letters[index] = Style.Text(panel.bestDay, Style.size.caption, "faint")
		panel.bestDay.letters[index]:SetText(weekdayLetters[index])
	end

	-- selling: Planner.SellingRows; width: the inner width.
	function panel.Fill(selling, width)
		local row = selling.picked
		panel.row, panel.itemID = row, row.itemID
		panel:Show()
		panel.icon:SetIcon(C_Item.GetItemIconByID(row.itemID), row.quality)
		setQualityName(panel.name, row)
		panel.remove:Show()
		local nameWidth = width - 44 - 12 - 36
		local nameHeight = lineCount(measures.title, row.name, nameWidth) > 1 and 2 * 22 + Style.lineSpacing or 22
		local statusKind = not row.isHidden and setStatusPill(panel.status, panel.statusGlyph, row) or nil
		local ageText = row.check and not row.isHidden and ("checked " .. checkedAgoText(row.check.at)) or nil
		panel.status:SetShown(statusKind ~= nil)
		panel.checkedAgo:SetShown(ageText ~= nil)
		panel.checkedAgo:SetText(ageText or "")
		local headerHeight = 44
		panel.name:ClearAllPoints()
		if statusKind or ageText then
			-- The name on top, the pill and the check age under it.
			panel.name:SetPoint("TOPLEFT", panel.icon, "TOPRIGHT", 12, 0)
			local statusTop = nameHeight + 4
			panel.status:ClearAllPoints()
			panel.status:SetPoint("TOPLEFT", panel.name, "TOPLEFT", 0, -statusTop)
			panel.checkedAgo:ClearAllPoints()
			local isAgeBeside = statusKind and panel.status:GetWidth() + 8 + textWidth(measures.caption, ageText or "") <= nameWidth
			if isAgeBeside then
				panel.checkedAgo:SetPoint("LEFT", panel.status, "RIGHT", 8, 0)
				headerHeight = math.max(44, statusTop + 24)
			else
				-- Too wide beside the pill (or no pill): the age on its own line, never under the hide glyph.
				local ageTop = statusTop + (statusKind and 24 + 4 or 4)
				panel.checkedAgo:SetPoint("TOPLEFT", panel.name, "TOPLEFT", 0, -ageTop)
				headerHeight = math.max(44, ageTop + 20)
			end
		else
			panel.name:SetPoint("LEFT", panel.icon, "RIGHT", 12, 0)
		end
		panel.name:SetWidth(nameWidth)
		panel.area:ClearAllPoints()
		panel.area:SetPoint("TOPLEFT", 0, -(headerHeight + 8))
		panel.area:SetPoint("BOTTOMRIGHT")
		local y, lineIndex, captionIndex = 0, 0, 0
		local function addCaption(text, rightText)
			captionIndex = captionIndex + 1
			local captionText = panel.captions[captionIndex]
			if not captionText then
				captionText = { left = Style.Text(content, Style.size.caption, "gold", true), right = Style.Text(content, Style.size.caption, "textDim") }
				panel.captions[captionIndex] = captionText
			end
			captionText.left:SetText(text)
			captionText.left:ClearAllPoints()
			captionText.left:SetPoint("TOPLEFT", 0, -(y + 14))
			captionText.left:Show()
			captionText.right:SetText(rightText or "")
			captionText.right:ClearAllPoints()
			captionText.right:SetPoint("TOPRIGHT", 0, -(y + 14))
			captionText.right:Show()
			y = y + 14 + 26
		end
		-- line: { left, mid, chipText, chipKind, right, rightWidth, isFill, auction }. An auction of yours has its cancel
		-- glyph at the right.
		local function addLine(line)
			lineIndex = lineIndex + 1
			local frame = lineAt(lineIndex)
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", 0, -y)
			frame:SetWidth(width)
			frame.fill:SetShown(line.isFill or false)
			frame.left:SetText(line.left or "")
			frame.right:SetText(line.right or "")
			frame.cancel:SetShown(line.auction ~= nil)
			if line.auction then
				frame.cancel.itemID, frame.cancel.auctionID = row.itemID, line.auction.auctionID
				frame.cancel:SetEnabled(not InCombatLockdown() and Planner.SellingBlocker() == nil)
			end
			local rightInset = line.auction and 36 or 12
			frame.right:ClearAllPoints()
			frame.right:SetPoint("RIGHT", -rightInset, 0)
			-- The chip keeps 8 px from a right text ("46 min").
			local rightEdge = rightInset + (line.rightWidth or 40) + (line.right and 8 or 0)
			frame.chip:SetShown(line.chipText ~= nil)
			if line.chipText then
				frame.chip:Set(line.chipKind or "neutral", line.chipText)
				frame.chip:ClearAllPoints()
				frame.chip:SetPoint("RIGHT", -rightEdge, 0)
			end
			frame.tooltipTitle, frame.tooltipBody = line.tooltipTitle, line.tooltipBody
			frame:EnableMouse(line.tooltipTitle ~= nil)
			frame.mid:SetText(line.mid or "")
			frame.mid:ClearAllPoints()
			frame.mid:SetPoint("LEFT", frame.left, "RIGHT", 10, 0)
			frame:Show()
			y = y + lineHeight + 4
		end
		local function placeCaption(label)
			label:ClearAllPoints()
			label:SetPoint("TOPLEFT", 0, -(y + 14))
			y = y + 14 + 26
		end
		-- ON AH, first: the listings of the last check in AH's order (up to 5, more only for yours), yours filled with their
		-- time left and a cancel glyph. Without a check, only yours. The check's age is under the name.
		local check = row.check
		local auctions = row.auctions or {}
		if row.isSearched or check or #auctions > 0 or row.isChecking then
			addCaption("ON AH")
			local isMatched = {}
			local function ownAuctionAt(price)
				for _, auction in ipairs(auctions) do
					if not isMatched[auction] and auction.price == price then
						isMatched[auction] = true
						return auction
					end
				end
			end
			local timeWidth = math.max(textWidth(measures.body, "24 h"), textWidth(measures.body, "59 min"), textWidth(measures.body, "Ending"))
			local function addOwn(price, count, auction)
				addLine({ left = Style.GoldText(price), mid = Style.Colorize("textDim", "×" .. count), chipText = "Yours", isFill = true, auction = auction,
					right = auction and auction.endsAt and Style.Colorize("textDim", timeLeftText(auction.endsAt)) or nil, rightWidth = timeWidth })
			end
			if not check and #auctions == 0 then
				addLine({ left = Style.Colorize("faint", row.isChecking and "Checking" or "Not checked yet") })
			elseif check and #check.listings == 0 and #auctions == 0 then
				addLine({ left = Style.Colorize("faint", "None listed") })
			end
			for index, listing in ipairs(check and check.listings or {}) do
				if listing.isOwn then
					addOwn(listing.price, listing.count, ownAuctionAt(listing.price))
				elseif index <= maxLadderListings then
					local nextListing = check.listings[index + 1]
					local isNewest = index == 1 and not check.isCommodity and nextListing ~= nil and nextListing.price == listing.price
					addLine({ left = Style.GoldText(listing.price), mid = Style.Colorize("textDim", "×" .. listing.count .. (isNewest and "  newest" or "")) })
				end
			end
			for _, auction in ipairs(auctions) do
				if not isMatched[auction] then addOwn(auction.price, auction.count, auction) end
			end
		end
		-- The bar under the count of the next post, so a step shows whose copies it takes; with no post under SELL AT.
		local function hideShareBar()
			panel.shareBar:Hide()
			for _, entry in ipairs(panel.legend) do
				for _, region in pairs(entry) do region:Hide() end
			end
		end
		local function placeShareBar()
			y = y + 14
			hideShareBar()
			local parts = { { "listed", row.ahCount, "listed" }, { "toPost", row.ahShare, "to post" }, { "toVendor", row.vendorCount, "to vendor" },
				{ "toDisenchant", row.disenchantCount, "to disenchant" }, { "keptCarry", row.carryKeep, "kept, in your consumables" },
				{ "keptProfession", row.professionKeep, "kept for Professions plan" }, { "kept", row.keepCount - row.carryKeep - row.professionKeep, "stay in bags" } }
			local total = row.ahCount + row.ahShare + row.vendorCount + row.disenchantCount + row.keepCount
			panel.shareBar:SetShown(total > 0)
			panel.shareBar:ClearAllPoints()
			panel.shareBar:SetPoint("TOPLEFT", 0, -y)
			panel.shareBar:SetWidth(width)
			local x, legendIndex = 0, 0
			local legendWidth = math.floor(width / 3)
			-- A label wraps in its third; a legend line is as high as its most wrapped label.
			local labelRoom, legendLineTop, legendLineLines = legendWidth - 18 - 8, 0, 1
			for _, part in ipairs(parts) do
				local key, count, label = part[1], part[2], part[3]
				local texture = panel.shareParts[key]
				texture:SetShown(count > 0 and total > 0)
				if count > 0 and total > 0 then
					local partWidth = math.max(4, (width - 8) * count / total)
					texture:ClearAllPoints()
					texture:SetPoint("TOPLEFT", x, 0)
					texture:SetSize(partWidth, 10)
					x = x + partWidth + 2
					legendIndex = legendIndex + 1
					local entry = panel.legend[legendIndex]
					if entry then
						-- Three a line: a fourth part starts a second line.
						local legendX = ((legendIndex - 1) % 3) * legendWidth
						if legendIndex > 1 and (legendIndex - 1) % 3 == 0 then
							legendLineTop, legendLineLines = legendLineTop + 48 + (legendLineLines - 1) * 18, 1
						end
						local legendY = y + 18 + legendLineTop
						entry.square:SetColorTexture(unpack(Style.color[shareColors[key]]))
						entry.square:ClearAllPoints()
						entry.square:SetPoint("TOPLEFT", legendX, -(legendY + 6))
						entry.count:SetText((key == "toVendor" or key == "toDisenchant") and Style.Colorize(shareColors[key], tostring(count)) or tostring(count))
						entry.count:ClearAllPoints()
						entry.count:SetPoint("TOPLEFT", legendX + 18, -legendY)
						-- What that share brings: the vendor's gold, or about what its materials sell for.
						if key == "toVendor" then
							label = label .. ", " .. Style.GoldText(count * (select(11, C_Item.GetItemInfo(row.itemID)) or 0), "plain")
						elseif key == "toDisenchant" and row.disenchantWorth then
							label = label .. ", about " .. Style.GoldText(count * row.disenchantWorth, "plain")
						end
						entry.label:SetText(label)
						entry.label:SetWidth(labelRoom)
						legendLineLines = math.max(legendLineLines, lineCount(measures.caption, label, labelRoom))
						entry.label:ClearAllPoints()
						entry.label:SetPoint("TOPLEFT", entry.count, "BOTTOMLEFT", 0, -2)
						for _, region in pairs(entry) do region:Show() end
					end
				end
			end
			if total > 0 then y = y + 18 + legendLineTop + 48 + (legendLineLines - 1) * 18 + 4 end
		end
		-- POST AT, with the price and the count of the next post: every row with a copy AH takes, also one with no price yet
		-- and one your plans keep.
		local canPost = not row.isHidden and not row.isPending and (row.rowAction == "post" or (Planner.isAuctionHouseOpen and (row.isOverridden and row.ahShare or row.postable) > 0))
		-- Override post count sets the count: no count to pick.
		local canPick = canPost and not row.isOverridden
		local priceBox = panel.priceBox
		for _, region in ipairs({ panel.postCaption, panel.postNote, priceBox, panel.priceNote }) do region:SetShown(canPost) end
		panel.priceReset:SetShown(canPost and row.isOwnPrice)
		panel.postStepper:SetShown(canPick)
		panel.takenNote:Hide()
		for _, button in ipairs(panel.postPicks) do button:Hide() end
		-- Another item, or no post any more: what was typed belongs to the old one.
		if priceBox:HasFocus() and (priceBox.itemID ~= row.itemID or not canPost) then priceBox:ClearFocus() end
		priceBox.itemID = row.itemID
		if canPost then
			placeCaption(panel.postCaption)
			panel.postNote:SetText(row.ahShare > 0 and (row.ahShare .. " to post") or "")
			panel.postNote:ClearAllPoints()
			panel.postNote:SetPoint("BOTTOMRIGHT", content, "TOPLEFT", width, -(y - 8))
			-- Not while you type in it.
			if not priceBox:HasFocus() then priceBox:SetText(row.priceNow and goldEntryText(row.priceNow) or "") end
			-- Your own price lasts one AH visit.
			priceBox:SetEnabled(Planner.isAuctionHouseOpen)
			priceBox:ClearAllPoints()
			priceBox:SetPoint("TOPLEFT", 0, -y)
			panel.priceReset:ClearAllPoints()
			panel.priceReset:SetPoint("LEFT", priceBox, "RIGHT", 6, 0)
			local note, noteColor = "", "textDim"
			if row.isOwnPrice or not row.priceNow then note = ""
			elseif row.isGuessPrice then note, noteColor = "Its cost plus half", "amber"
			elseif not row.lowest then note = "Last price" end
			panel.priceNote:SetText(note)
			Style.SetTextColor(panel.priceNote, noteColor)
			panel.priceNote:ClearAllPoints()
			panel.priceNote:SetPoint("LEFT", priceBox, "RIGHT", 10, 0)
			y = y + 32 + 8
		end
		if canPick then
			panel.postStepper:SetValue(row.postCount, 0, Planner.isAuctionHouseOpen and row.postable or row.freeShare)
			panel.postStepper:ClearAllPoints()
			panel.postStepper:SetPoint("TOPLEFT", 0, -y)
			local x, shownCounts = panel.postStepper:GetWidth() + 10, {}
			for index, button in ipairs(panel.postPicks) do
				local count = button.countOf(row)
				local label = index == 3 and ((row.postable > row.freeShare and "Free " or "All ") .. count) or index == 2 and ("Half " .. count) or tostring(count)
				local buttonWidth = textWidth(measures.body, label) + 22
				-- A pick that does not fit the card stays out: - and + and typing still reach every count.
				if not shownCounts[count] and row.freeShare > 1 and x + buttonWidth <= width then
					shownCounts[count] = true
					button:SetLabel(label)
					button:SetKind(count == row.postCount and "secondary" or "quiet")
					button:SetWidth(buttonWidth)
					button:ClearAllPoints()
					button:SetPoint("LEFT", panel.postStepper, "LEFT", x, 0)
					button:Show()
					x = x + button:GetWidth() + 6
				end
			end
			y = y + 32 + 10
			local taken = {}
			if row.takenProfession > 0 then taken[#taken + 1] = "Takes " .. row.takenProfession .. " from your Professions plan" end
			if row.takenCarry > 0 then taken[#taken + 1] = "Takes " .. row.takenCarry .. " from your consumables plan" end
			if taken[1] then
				panel.takenNote:SetText(table.concat(taken, "\n"))
				panel.takenNote:SetWidth(width)
				panel.takenNote:ClearAllPoints()
				panel.takenNote:SetPoint("TOPLEFT", 0, -y)
				panel.takenNote:Show()
				y = y + #taken * 20 + 6
			end
		end
		-- Every copy to post: the caption's count says it.
		if canPost and row.ahShare < row.bags + row.ahCount then placeShareBar() else hideShareBar() end
		-- The bill of the next post, the same numbers as the row's Price, Deposit and You get.
		local net, deposit
		if canPost and row.rowAction == "post" then net, deposit = Planner.SellingPostMoney(row) end
		panel.bill:SetShown(net ~= nil)
		if net then
			local gross = row.postPrice * row.postCount
			local lines = panel.bill.lines
			lines[1].left:SetText(row.postCount .. " × " .. Style.GoldText(row.postPrice, "plain"))
			lines[1].right:SetText(Style.GoldText(gross))
			lines[2].left:SetText("AH cut " .. math.floor(Planner.auctionCut * 100 + 0.5) .. "%")
			lines[2].right:SetText("-" .. Style.GoldText(gross - net))
			lines[3].right:SetText(Style.GoldText(net))
			lines[4].right:SetText(deposit and Style.GoldText(deposit) or Style.Colorize("faint", "–"))
			panel.bill:ClearAllPoints()
			panel.bill:SetPoint("TOPLEFT", 0, -y)
			panel.bill:SetSize(width, billHeight)
			y = y + billHeight + 8
		end
		-- SELL AT
		placeCaption(panel.wayCaption)
		panel.wayReset:SetShown(row.isOwnWay)
		panel.wayReset:ClearAllPoints()
		panel.wayReset:SetPoint("RIGHT", panel.wayCaption, "LEFT", width, 0)
		-- What a plan keeps has no other way.
		local keptText = row.planReason and ("Keep: " .. row.planReason) or nil
		panel.waySwitch:SetOff(1, keptText or row.isAllBound and "Soulbound: cannot be sold at AH" or nil)
		panel.waySwitch:SetOff(2, keptText)
		panel.waySwitch:SetOff(3, keptText or disenchantOffReason(row))
		panel.waySwitch:Select(wayIndex[row.way])
		panel.waySwitch:ClearAllPoints()
		panel.waySwitch:SetPoint("TOPLEFT", 0, -(y - 6))
		panel.waySwitch:SetWidth(width)
		y = y - 6 + panel.waySwitch:GetHeight() + 14
		-- AH OR VENDOR (or DISENCHANT): from 3 posts of your own. What one item brings each way, the best with a chip,
		-- and a button to the best way when it is not the way now.
		local worth = row.worth
		panel.chance:SetShown(worth ~= nil)
		local bestButtonWay = worth and worth.ah and row.way ~= "keep" and worth.best ~= row.way and worth.best or nil
		panel.bestWay:SetShown(bestButtonWay ~= nil)
		if worth then
			local restName = worth.fallbackWay and wayNames[worth.fallbackWay]
			addCaption(restName and ("AH OR " .. restName:upper()) or "AH", worth.ended .. " auctions")
			local chance = panel.chance
			chance:ClearAllPoints()
			chance:SetPoint("TOPLEFT", 0, -y)
			chance:SetWidth(width)
			chance.percent:SetText(math.floor(worth.chance * 100 + 0.5) .. "%")
			local soldText = worth.posts .. " posts"
			chance.oneIn:SetText(soldText)
			local percentWidth = math.max(56, textWidth(measures.title, "100%"))
			local barWidth = width - percentWidth - 12 - textWidth(measures.caption, soldText) - 12
			chance.back:ClearAllPoints()
			chance.back:SetPoint("LEFT", percentWidth + 12, 0)
			chance.back:SetWidth(barWidth)
			chance.fill:SetShown(worth.soldPosts > 0)
			chance.fill:SetWidth(math.max(1, barWidth * worth.chance))
			y = y + 32 + 8
			local wayLooks = { ah = { "auction", "gold" }, de = { "wand", "sellDisenchant" }, vendor = { "vendor", "sellVendor" } }
			-- The Best chip only when there is more than one way to weigh.
			local wayCount = (worth.ah and 1 or 0) + (worth.disenchant and 1 or 0) + (worth.vendor and 1 or 0)
			local function goldOrLoss(copper, look)
				return copper < 0 and Style.Colorize("redHi", "-" .. Style.GoldText(-copper, "plain")) or Style.GoldText(copper, look)
			end
			local function wayLine(way, name, value, tooltipTitle, tooltipBody)
				local look = wayLooks[way]
				local isBest = worth.best == way and wayCount > 1
				local valueText = goldOrLoss(value)
				addLine({ left = Style.GlyphText(look[1], look[2]) .. " " .. Style.Colorize(way == "ah" and "text" or look[2], name),
					right = valueText, isFill = isBest, chipText = isBest and "Best" or nil, chipKind = "green",
					rightWidth = textWidth(measures.body, valueText) + 10, tooltipTitle = tooltipTitle, tooltipBody = tooltipBody })
			end
			if worth.ah then
				local notSold = worth.fallbackWay and (wayNames[worth.fallbackWay] .. " " .. Style.GoldText(worth.fallback, "plain")) or "Back in your bags"
				wayLine("ah", "AH, post again", worth.ah, "AH, post again: " .. goldOrLoss(worth.ah, "plain") .. " each", table.concat({
					"Sells " .. math.floor(worth.chance * 100 + 0.5) .. "% of a post, over " .. worth.posts .. " posts",
					"Sold: " .. Style.GoldText(worth.net, "plain") .. " after the 5% cut",
					"Not sold: " .. notSold .. (worth.depositEach > 0 and (", less the deposit -" .. Style.GoldText(worth.depositEach, "plain")) or ""),
					"A post is all auctions of it that ended the same day" }, "\n"))
			end
			if worth.disenchant then wayLine("de", "Disenchant", worth.disenchant) end
			if worth.vendor then wayLine("vendor", "Vendor", worth.vendor) end
			if bestButtonWay then
				local look = wayLooks[bestButtonWay]
				local button = panel.bestWay
				button:SetGlyph(look[1], look[2])
				button:SetLabel(wayNames[bestButtonWay] .. " instead")
				button:ClearAllPoints()
				button:SetPoint("TOPLEFT", 0, -(y + 6))
				button:SetPoint("RIGHT", content, "LEFT", width, 0)
				y = y + 6 + button:GetHeight()
			end
			y = y + 10
		end
		if not canPost then placeShareBar() end
		-- RESULTS: your own of all time in four tiles, then a block per auction (the last 30, oldest left). The hover lists
		-- them by day.
		local stats = Planner.AuctionStats(row.itemID)
		local results = panel.results
		results:SetShown(stats ~= nil)
		if stats then
			local top = y
			addCaption("RESULTS")
			local average = averagePrice(stats)
			local values = { tostring(stats.sold), average and Style.GoldText(average) or Style.Colorize("faint", "–"),
				Style.Colorize("amber", tostring(stats.expired + stats.cancelled)), depositsText(stats.deposits) }
			-- Four in a line, or two lines of two when a label or value does not fit a quarter.
			local tilesPerLine = 4
			for index, tile in ipairs(results.tiles) do
				local room = (width - 3 * 8) / 4 - 16
				if textWidth(measures.caption, tile.label:GetText()) > room or textWidth(measures.title, values[index]) > room then tilesPerLine = 2 end
			end
			local tileWidth = (width - (tilesPerLine - 1) * 8) / tilesPerLine
			for index, tile in ipairs(results.tiles) do
				local column, line = (index - 1) % tilesPerLine, math.floor((index - 1) / tilesPerLine)
				tile:ClearAllPoints()
				tile:SetPoint("TOPLEFT", column * (tileWidth + 8), -(y - top) - line * (resultTileHeight + 8))
				tile:SetWidth(tileWidth)
				tile.value:SetText(values[index])
			end
			y = y + (4 / tilesPerLine) * (resultTileHeight + 8) - 8 + 10
			local kinds = {}
			for index = #stats.days, 1, -1 do
				local day = stats.days[index]
				for _, part in ipairs({ { "sold", "green", 1 }, { "expired", "amber", 1 }, { "cancelled", "amber", 0.45 } }) do
					for _ = 1, day[part[1]] do kinds[#kinds + 1] = part end
				end
			end
			local firstKind = math.max(1, #kinds - maxStripBlocks + 1)
			local blockCount = #kinds - firstKind + 1
			local blockWidth = math.min(40, (width - (blockCount - 1) * 3) / math.max(1, blockCount))
			for index = 1, maxStripBlocks do
				local block = results.blocks[index]
				local part = kinds[firstKind + index - 1]
				block:SetShown(index <= blockCount and part ~= nil)
				if part then
					Chart.SetColor(block, part[2], part[3])
					block:ClearAllPoints()
					block:SetPoint("TOPLEFT", (index - 1) * (blockWidth + 3), -(y - top))
					block:SetSize(blockWidth, 10)
				end
			end
			if #kinds > 0 then y = y + 10 end
			results:ClearAllPoints()
			results:SetPoint("TOPLEFT", 0, -top)
			results:SetSize(width, y - top)
			y = y + 6
		end
		-- PRICE: AH's lowest by day (Auctionator and the price log), the last 15 days, with your sales as dots at their
		-- price before the AH cut.
		local chart = panel.chart
		local lows, noonOf, scanToday = Planner.ItemDayLows(row.itemID)
		local firstDay = scanToday - (chartDays - 1)
		local points, sales = {}, {}
		for day = firstDay, scanToday do
			if lows[day] then points[#points + 1] = { day, lows[day] } end
		end
		local today = math.floor(time() / 86400)
		for _, day in ipairs(stats and stats.days or {}) do
			local scanDay = scanToday - (today - day.day)
			if day.day > 0 and day.items > 0 and day.earned > 0 and scanDay >= firstDay then
				sales[#sales + 1] = { scanDay, day.earned / day.items / (1 - Planner.auctionCut) }
			end
		end
		-- None for a random-suffix copy: the price log is the base item's, the cheapest of every suffix.
		local isChartShown = #points >= 2 and not row.copyName
		chart:SetShown(isChartShown)
		if isChartShown then
			addCaption("PRICE", chartDays .. " days")
			local low, high = math.huge, 0
			for _, list in ipairs({ points, sales }) do
				for _, point in ipairs(list) do low, high = math.min(low, point[2]), math.max(high, point[2]) end
			end
			local pad = math.max((high - low) * 0.08, 1)
			local plotWidth, plotHeight = width - chartLabelWidth, chartHeight
			local function chartX(day) return (day - firstDay) / (chartDays - 1) * plotWidth end
			local function chartY(price) return (price - (low - pad)) / (high - low + 2 * pad) * plotHeight end
			chart:ClearAllPoints()
			chart:SetPoint("TOPLEFT", 0, -y)
			chart:SetSize(width, plotHeight + 26 + 30)
			chart.plot:SetSize(plotWidth, plotHeight)
			for _, value in ipairs(low == high and { low } or { low, (low + high) / 2, high }) do
				local lineY = chartY(value)
				Chart.DrawLine(chart.gridLines, chart.plot, 0, lineY, plotWidth, lineY, "white", 1, 0.06)
				Chart.AddAxisText(chart, Style.GoldText(math.floor(value + 0.5)), "RIGHT", width, lineY, "RIGHT", "faint")
			end
			for index = 2, #points do
				Chart.DrawLine(chart.lines, chart.plot, chartX(points[index - 1][1]), chartY(points[index - 1][2]), chartX(points[index][1]),
					chartY(points[index][2]), "textDim", 2, 1, true)
			end
			for _, sale in ipairs(sales) do
				local dot = chart.dots:Take()
				dot:ClearAllPoints()
				dot:SetPoint("CENTER", chart.plot, "BOTTOMLEFT", chartX(sale[1]), chartY(sale[2]))
			end
			Chart.AddAxisText(chart, date("%b %d", noonOf(firstDay)), "TOPLEFT", 0, -6, "LEFT", "faint")
			Chart.AddAxisText(chart, date("%b %d", noonOf(firstDay + 7)), "TOP", chartX(firstDay + 7), -6, "CENTER", "faint")
			Chart.AddAxisText(chart, date("%b %d", noonOf(scanToday)), "TOPRIGHT", plotWidth, -6, "RIGHT", "faint")
			chart.lines:Finish()
			chart.gridLines:Finish()
			chart.texts:Finish()
			chart.dots:Finish()
			chart.saleKey:SetShown(#sales > 0)
			chart.saleLabel:SetShown(#sales > 0)
			y = y + plotHeight + 26 + 30
		end
		-- BEST DAY: a bar per weekday, the best green; the day and its change on the right of the caption.
		local bestDay = not row.copyName and Planner.ItemBestDay(row.itemID)
		panel.bestDay:SetShown(bestDay ~= false)
		if bestDay then
			addCaption("BEST DAY", bestDayText(bestDay))
			local low, high
			for _, weekday in ipairs(bestDay.weekdays) do
				if weekday.change then low, high = math.min(low or weekday.change, weekday.change), math.max(high or weekday.change, weekday.change) end
			end
			local slot = width / 7
			local barWidth = math.min(28, slot - 10)
			panel.bestDay:ClearAllPoints()
			panel.bestDay:SetPoint("TOPLEFT", 0, -y)
			panel.bestDay:SetSize(width, bestDayBarHeight + bestDayLetterHeight)
			for index, weekday in ipairs(bestDay.weekdays) do
				local bar, letter = panel.bestDay.bars[index], panel.bestDay.letters[index]
				local isBest = index == bestDay.best
				local height = weekday.change and 4 + (bestDayBarHeight - 4) * (weekday.change - low) / math.max(high - low, minBestDaySpan) or 2
				local rgb = Style.color[isBest and "green" or "white"]
				bar:SetColorTexture(rgb[1], rgb[2], rgb[3], isBest and 1 or weekday.change and 0.3 or 0.12)
				bar:SetWidth(barWidth)
				bar:SetHeight(height)
				bar:ClearAllPoints()
				bar:SetPoint("BOTTOM", panel.bestDay, "TOPLEFT", (index - 0.5) * slot, -bestDayBarHeight)
				Style.SetTextColor(letter, isBest and "green" or index == bestDay.today and "text" or "faint")
				letter:ClearAllPoints()
				letter:SetPoint("TOP", panel.bestDay, "TOPLEFT", (index - 0.5) * slot, -(bestDayBarHeight + 4))
			end
			y = y + bestDayBarHeight + bestDayLetterHeight + 8
		end
		for index = lineIndex + 1, #panel.lines do panel.lines[index]:Hide() end
		for index = captionIndex + 1, #panel.captions do
			panel.captions[index].left:Hide()
			panel.captions[index].right:Hide()
		end
		panel.area:SetContentHeight(y)
	end
	return panel
end

----------------------------------------------------------------------------------------------------
-- At an open vendor: the count of each item to sell on this visit
----------------------------------------------------------------------------------------------------
-- Each row: icon, name, its vendor gold; then "None", a slider, "All" and the count you can type. Then the V items and
-- KEPT. Returns fill(selling, width), which draws them in content from the top and returns their height. The mini
-- planner's vendor view uses it too.
function Planner.CreateVendorRows(content)
	local measures = { body = Style.Text(content, Style.size.body) }
	measures.body:Hide()
	local pool = { rows = {}, marked = {} }
	local function rowAt(index)
		local row = pool.rows[index]
		if row then return row end
		row = CreateFrame("Frame", nil, content)
		row:SetHeight(vendorRowHeight)
		row.icon = Style.Icon(row, iconSize)
		row.icon:SetPoint("TOPLEFT", 0, -8)
		row.icon:EnableMouse(true)
		-- The Junk row: the gray items, each in the tooltip with its count and gold.
		-- A right-click keeps the item, like on the V rows: it moves to KEPT below, where a right-click sells it again.
		-- Not a gray item: KEPT lists none.
		local function keepOnRightClick(_, button)
			if button == "RightButton" and row.canKeep then Planner.SetSellingWay(row.itemID, "keep") end
		end
		row:EnableMouse(true)
		row:SetScript("OnMouseUp", keepOnRightClick)
		row.icon:HookScript("OnMouseUp", keepOnRightClick)
		row.icon:SetScript("OnEnter", function(self)
			if not row.junk then
				showItemTooltip(self, row.itemID)
				if row.canKeep then
					local dim = Style.color.textDim
					GameTooltip:AddLine("Right-click: keep, no V", dim[1], dim[2], dim[3])
					GameTooltip:Show()
				end
				return
			end
			GameTooltip_SetDefaultAnchor(GameTooltip, self)
			GameTooltip:SetText("Junk", 1, 1, 1)
			local dim = Style.color.textDim
			for _, item in ipairs(row.junk) do
				GameTooltip:AddDoubleLine(item.count .. " " .. Planner.ItemName({ itemID = item.itemID, name = "" }), Style.GoldText(item.copper, "plain"),
					dim[1], dim[2], dim[3], dim[1], dim[2], dim[3])
			end
			Style.ShowTooltip()
		end)
		row.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row:SetScript("OnEnter", function(self) row.icon:GetScript("OnEnter")(self) end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row.stack = {}
		for index = 1, 2 do
			row.stack[index] = Style.Icon(row, iconSize)
			row.stack[index]:SetFrameLevel(row:GetFrameLevel() + 1)
			row.stack[index]:SetPoint("TOPLEFT", row.icon, "TOPLEFT", index * 8, 0)
			row.stack[index]:EnableMouse(false)
		end
		row.name = Style.Wrap(Style.Text(row, Style.size.body), 2)
		row.name:SetPoint("TOPLEFT", iconSize + 10, -12)
		row.money = Style.Text(row, Style.size.body, "textDim")
		row.money:SetPoint("TOPRIGHT", 0, -12)
		row.money:SetJustifyH("RIGHT")
		row.none = Style.Button(row, "None", "quiet", function()
			if row.junk then Planner.SetVendorJunk(false) else Planner.SetVendorCount(row.itemID, 0) end
		end, nil, 24)
		row.all = Style.Button(row, "All", "quiet", function()
			if row.junk then Planner.SetVendorJunk(true) else Planner.SetVendorCount(row.itemID, row.bags) end
		end, nil, 24)
		row.slider = Style.Slider(row)
		row.slider:SetValueStep(1)
		row.slider.track:SetFillColor("sellVendor")
		row.slider:SetScript("OnValueChanged", function(self, value)
			value = math.floor(value + 0.5)
			self.track:SetProgress(row.bags > 0 and value / row.bags or 0)
			if not row.isFilling and value ~= row.count.value then Planner.SetVendorCount(row.itemID, value) end
		end)
		row.count = Style.EditBox(row, "")
		row.count:SetNumeric(true)
		row.count:SetJustifyH("CENTER")
		row.count:SetTextInsets(4, 4, 0, 0)
		row.count:SetSize(56, 32)
		row.count:SetScript("OnEscapePressed", function(self)
			self:SetText(tostring(row.count.value or 0))
			self:ClearFocus()
		end)
		row.count:HookScript("OnEditFocusLost", function(self)
			local typed = tonumber(self:GetText())
			if typed and typed ~= row.count.value then Planner.SetVendorCount(row.itemID, math.min(row.bags, typed)) end
		end)
		row.line = Style.Hairline(row, Style.tableLine.row)
		row.line:SetPoint("BOTTOMLEFT")
		row.line:SetPoint("BOTTOMRIGHT")
		pool.rows[index] = row
		return row
	end
	return function(selling, width)
		local y = 0
		for index, vendorRow in ipairs(selling.vendorRows) do
			local row = rowAt(index)
			row.itemID, row.bags, row.junk = vendorRow.itemID, vendorRow.bags, nil
			row.canKeep = not vendorRow.isJunk and vendorRow.quality ~= 0
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			row:SetWidth(width)
			-- Junk: up to 3 icons stacked, "Junk 9 items", All or None.
			local stackIDs = vendorRow.isJunk and vendorRow.icons or {}
			local iconRight = iconSize + 8 * math.max(0, #stackIDs - 1)
			row.icon:SetIcon(C_Item.GetItemIconByID(stackIDs[#stackIDs] or vendorRow.itemID), vendorRow.quality)
			for stackIndex, stackIcon in ipairs(row.stack) do
				local stackItemID = stackIDs[#stackIDs - stackIndex]
				stackIcon:SetShown(stackItemID ~= nil)
				if stackItemID then stackIcon:SetIcon(C_Item.GetItemIconByID(stackItemID), 0) end
			end
			if vendorRow.isJunk then
				row.junk = {}
				for _, item in ipairs(Planner.SellingJunk()) do row.junk[#row.junk + 1] = item end
				row.name:SetText("Junk " .. Style.Colorize("textDim", vendorRow.kinds .. (vendorRow.kinds == 1 and " item" or " items")))
				Style.SetTextColor(row.name, "text")
			else
				setQualityName(row.name, vendorRow)
			end
			row.name:ClearAllPoints()
			row.name:SetPoint("TOPLEFT", iconRight + 10, -12)
			-- What the count brings; at None (greyed) one item's price, or for Junk every gray item's.
			local isOff = vendorRow.count == 0
			local moneyText = not isOff and Style.GoldText(vendorRow.copper)
				or vendorRow.isJunk and Style.GoldText(vendorRow.allCopper) or Style.GoldText(vendorRow.price) .. " each"
			row.money:SetText(moneyText)
			local nameWidth = width - iconRight - 10 - textWidth(measures.body, moneyText) - 12
			row.name:SetWidth(nameWidth)
			-- A name on two lines (the mini planner's narrow card) pushes the controls down.
			local rowHeight = vendorRowHeight + (not vendorRow.isJunk and lineCount(measures.body, vendorRow.name or "", nameWidth) > 1 and 20 or 0)
			row:SetHeight(rowHeight)
			-- None greys the row; it stays, so you can bring it back.
			for _, region in ipairs({ row.icon, row.name, row.money, row.stack[1], row.stack[2] }) do region:SetAlpha(isOff and 0.45 or 1) end
			local controlY = -(rowHeight - 22)
			row.none:ClearAllPoints()
			row.none:SetPoint("LEFT", row, "TOPLEFT", iconSize + 4, controlY)
			row.count:ClearAllPoints()
			row.count:SetPoint("RIGHT", row, "TOPRIGHT", 0, controlY)
			row.all:ClearAllPoints()
			row.all:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
			row.slider:ClearAllPoints()
			row.slider:SetPoint("LEFT", row.none, "RIGHT", 10, 0)
			row.slider:SetPoint("RIGHT", row.all, "LEFT", -10, 0)
			row.isFilling = true
			row.count.value = vendorRow.count
			row.slider:SetMinMaxValues(0, vendorRow.bags)
			row.slider:SetValue(vendorRow.count)
			row.slider.track:SetProgress(vendorRow.bags > 0 and vendorRow.count / vendorRow.bags or 0)
			row.isFilling = false
			row.none:SetEnabled(not isOff)
			row.all:SetEnabled(vendorRow.count < vendorRow.bags)
			if not row.count:HasFocus() then row.count:SetText(tostring(vendorRow.count)) end
			-- Junk is all or none: no slider, no count.
			row.slider:SetShown(not vendorRow.isJunk)
			row.count:SetShown(not vendorRow.isJunk)
			if vendorRow.isJunk then
				row.all:ClearAllPoints()
				row.all:SetPoint("RIGHT", row, "TOPRIGHT", 0, controlY)
			end
			row:Show()
			y = y + rowHeight
		end
		for index = #selling.vendorRows + 1, #pool.rows do pool.rows[index]:Hide() end
		local vendorMarked = selling.VendorMarked()
		local hasMarked = #vendorMarked.marked > 0 or #vendorMarked.kept > 0
		return Planner.FillVendorMarked(content, pool.marked, vendorMarked, y + (y > 0 and hasMarked and 16 or 0), width)
	end
end

local function buildVendorList(card)
	local panel = CreateFrame("Frame", nil, card)
	panel:SetPoint("TOPLEFT", 16, -16)
	panel:SetPoint("BOTTOMRIGHT", -16, 16)
	panel:Hide()
	panel.caption = Style.Text(panel, Style.size.caption, "gold", true)
	panel.caption:SetPoint("TOPLEFT")
	panel.caption:SetText("TO VENDOR")
	panel.area = Style.ScrollArea(panel)
	panel.area:SetPoint("TOPLEFT", 0, -26)
	panel.area:SetPoint("BOTTOMRIGHT")
	local fillRows = Planner.CreateVendorRows(panel.area.content)
	function panel.Fill(selling, width)
		panel:Show()
		panel.area:SetContentHeight(fillRows(selling, width))
	end
	return panel
end

-- Sells the counts of the vendor rows: the Sell button here and in the mini planner.
function Planner.SellVendorRows()
	if InCombatLockdown() then return end
	local itemIDs, counts = {}, {}
	for _, vendorRow in ipairs(Planner.SellingRows().vendorRows) do
		for _, item in ipairs(vendorRow.items) do
			if item.count > 0 then itemIDs[item.itemID], counts[item.itemID] = true, item.count end
		end
	end
	Planner.SellToVendor(itemIDs, counts)
end

----------------------------------------------------------------------------------------------------
-- V items at a vendor: each sells on its own click, never with the Sell button. Right-click keeps one: no V again.
----------------------------------------------------------------------------------------------------
local markedRowHeight, markedIconSize = 48, 28

-- A V like the bags' mark: dark edge, bright fill.
local function vendorBadge(parent, size)
	local badge = CreateFrame("Frame", nil, parent)
	badge:SetSize(size, size)
	Style.Fill(badge, "BACKGROUND", "ink"):SetAllPoints()
	local fill = Style.Fill(badge, "ARTWORK", "sellVendorMark")
	fill:SetPoint("TOPLEFT", 1, -1)
	fill:SetPoint("BOTTOMRIGHT", -1, 1)
	local label = badge:CreateFontString(nil, "OVERLAY")
	label:SetFontObject(Style.FontObject(size - 4, true))
	Style.SetTextColor(label, "ink")
	label:SetPoint("CENTER", 0, 0)
	label:SetText("V")
	return badge
end

local function markedRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(markedRowHeight)
	row:RegisterForClicks("RightButtonUp")
	row.hover = Style.Fill(row, "BACKGROUND", "white", 0.06)
	row.hover:SetAllPoints()
	row.hover:Hide()
	row.icon = Style.Icon(row, markedIconSize)
	row.icon:SetPoint("LEFT", 0, 0)
	row.badge = vendorBadge(row, 14)
	row.badge:SetFrameLevel(row.icon:GetFrameLevel() + 2)
	row.badge:SetPoint("CENTER", row.icon, "TOPRIGHT", -1, -1)
	row.name = Style.Wrap(Style.Text(row, Style.size.body), 2)
	row.count = Style.Text(row, Style.size.caption, "textDim")
	row.count:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
	row.sell = Style.Button(row, "Sell", "secondary", function() Planner.SellToVendor({ [row.itemID] = true }, { [row.itemID] = row.saleCount }) end, nil, 30)
	row.sell:SetPoint("RIGHT")
	row.kept = Style.Text(row, Style.size.caption, "textDim")
	row.kept:SetPoint("RIGHT")
	row.kept:SetText("Kept")
	row:SetScript("OnClick", function() Planner.SetSellingWay(row.itemID, not row.isKept and "keep" or nil) end)
	row:SetScript("OnEnter", function(self)
		self.hover:Show()
		GameTooltip_SetDefaultAnchor(GameTooltip, self)
		-- The bag item's own link: random suffix gear ("of the Owl") shows its real stats.
		GameTooltip:SetHyperlink(self.link)
		local dim = Style.color.textDim
		GameTooltip:AddLine(self.isKept and "Right-click: sell again" or "Right-click: keep, no V", dim[1], dim[2], dim[3])
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function(self)
		self.hover:Hide()
		GameTooltip:Hide()
	end)
	-- Returns its height: a name on two lines pushes "in bags" down.
	function row:Fill(item, width, measure)
		self.itemID, self.link, self.isKept, self.saleCount = item.itemID, item.link, item.isKept, item.count
		self.icon:SetIcon(C_Item.GetItemIconByID(item.itemID), item.quality)
		self.badge:SetShown(not item.isKept)
		setQualityName(self.name, item)
		self.count:SetText(item.count .. " in bags")
		self.sell:SetShown(not item.isKept)
		self.kept:SetShown(item.isKept)
		local rightWidth
		if item.isKept then
			rightWidth = self.kept:GetStringWidth()
		else
			self.sell:SetLabel("Sell", Style.GoldText(item.copper, "plain"))
			self.sell:SetEnabled(not InCombatLockdown())
			rightWidth = self.sell:GetWidth()
		end
		self.name:ClearAllPoints()
		self.name:SetPoint("TOPLEFT", markedIconSize + 10, -5)
		local nameWidth = width - markedIconSize - 10 - math.ceil(rightWidth) - 12
		self.name:SetWidth(nameWidth)
		local height = markedRowHeight + (lineCount(measure, item.name, nameWidth) > 1 and 20 or 0)
		for _, region in ipairs({ self.icon, self.name, self.count }) do region:SetAlpha(item.isKept and 0.55 or 1) end
		self:SetWidth(width)
		self:SetHeight(height)
		self:Show()
		return height
	end
	return row
end

-- Fills the view's V items (view.VendorMarked()) into parent from y down: "V IN YOUR BAGS" with their gold, a row
-- each, then KEPT and the kept ones, dim. pool keeps the frames between fills. Returns the y under the last row.
function Planner.FillVendorMarked(parent, pool, vendorMarked, y, width)
	if not pool.caption then
		pool.badge = vendorBadge(parent, 16)
		pool.caption = Style.Text(parent, Style.size.caption, "gold", true)
		pool.caption:SetText("IN YOUR BAGS")
		pool.money = Style.Text(parent, Style.size.body)
		pool.keptCaption = Style.Text(parent, Style.size.caption, "faint", true)
		pool.keptCaption:SetText("KEPT")
		pool.measure = Style.Text(parent, Style.size.body)
		pool.measure:Hide()
		pool.rows = {}
	end
	local used = 0
	local function place(items)
		for _, item in ipairs(items) do
			used = used + 1
			pool.rows[used] = pool.rows[used] or markedRow(parent)
			local row = pool.rows[used]
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			y = y + row:Fill(item, width, pool.measure)
		end
	end
	local hasMarked, hasKept = #vendorMarked.marked > 0, #vendorMarked.kept > 0
	pool.badge:SetShown(hasMarked)
	pool.caption:SetShown(hasMarked)
	pool.money:SetShown(hasMarked)
	if hasMarked then
		pool.badge:ClearAllPoints()
		pool.badge:SetPoint("TOPLEFT", 0, -y)
		pool.caption:ClearAllPoints()
		pool.caption:SetPoint("LEFT", pool.badge, "RIGHT", 8, 0)
		pool.money:ClearAllPoints()
		pool.money:SetPoint("RIGHT", pool.badge, "LEFT", width, 0)
		pool.money:SetText(Style.GoldText(vendorMarked.copper))
		y = y + 24
		place(vendorMarked.marked)
	end
	pool.keptCaption:SetShown(hasKept)
	if hasKept then
		if hasMarked then y = y + 12 end
		pool.keptCaption:ClearAllPoints()
		pool.keptCaption:SetPoint("TOPLEFT", 0, -y)
		y = y + 22
		place(vendorMarked.kept)
	end
	for index = used + 1, #pool.rows do pool.rows[index]:Hide() end
	return y
end

----------------------------------------------------------------------------------------------------
-- Drop an item anywhere on the tab, like a file on a web page: while an item is on the cursor the whole tab says what a
-- drop does. The zone takes the mouse only then, so everything under it stays clickable. A dropped item is added and
-- picked.
----------------------------------------------------------------------------------------------------
local function buildDropZone(panel)
	local zone = CreateFrame("Button", nil, panel)
	zone:SetAllPoints(panel)
	zone:SetFrameLevel(panel:GetFrameLevel() + 60)
	Style.RoundedFill(zone, Style.radius.card):SetColor("panel2", 0.92)
	Style.Border(zone, "gold", 0.6)
	zone.plus = Style.Glyph(zone, "plus", 28, "gold")
	zone.plus:SetPoint("BOTTOM", zone, "CENTER", 0, 8)
	zone.text = Style.Text(zone, Style.size.body, "gold", true)
	zone.text:SetPoint("TOP", zone, "CENTER", 0, -4)
	zone:Hide()
	local function update()
		local kind, itemID, itemLink = GetCursorInfo()
		local isOn = kind == "item" and itemID ~= nil and not InCombatLockdown() and panel:IsVisible()
		zone:SetShown(isOn)
		if not isOn then return end
		local hasRow, isBound = Planner.SellingHasRow(itemID), Planner.SellingIsBound(itemID)
		zone.text:SetText(hasRow and "Already in Selling" or isBound and "Soulbound" or ("Drop to add " .. (Planner.LinkName(itemLink) or Planner.ItemName({ itemID = itemID, name = "" }))))
		Style.SetTextColor(zone.text, (hasRow or isBound) and "textDim" or "gold")
		zone.plus:SetShown(not (hasRow or isBound))
	end
	-- The cursor is watched only while the tab is on screen.
	panel:HookScript("OnShow", function() zone:RegisterEvent("CURSOR_CHANGED") end)
	panel:HookScript("OnHide", function()
		zone:UnregisterEvent("CURSOR_CHANGED")
		zone:Hide()
	end)
	if panel:IsShown() then zone:RegisterEvent("CURSOR_CHANGED") end
	zone:SetScript("OnEvent", update)
	local function drop()
		local kind, itemID = GetCursorInfo()
		ClearCursor()
		zone:Hide()
		if kind ~= "item" or not itemID or Planner.SellingHasRow(itemID) or Planner.SellingIsBound(itemID) then return end
		Planner.SellingTrack(itemID, true)
		-- With its row, so a pick can search it.
		Planner.SellingPick(itemID)
		Planner.RefreshWindow()
	end
	zone:SetScript("OnReceiveDrag", drop)
	zone:SetScript("OnMouseUp", drop)
	return zone
end

----------------------------------------------------------------------------------------------------
-- The tab
----------------------------------------------------------------------------------------------------
function Planner.BuildSellingTab(panel)
	local measures = {}
	for name, spec in pairs({ body = { Style.size.body }, bodySemibold = { Style.size.body, true }, caption = { Style.size.caption }, captionSemibold = { Style.size.caption, true },
		title = { Style.size.title, true }, tableName = { tableNameSize } }) do
		measures[name] = Style.Text(panel, spec[1], "text", spec[2])
		measures[name]:Hide()
	end
	local actions = {}
	local isSoldView, openGroups = false, {}
	local listCard, detailCard = Style.Card(panel), Style.Card(panel)
	listCard:SetPoint("TOPLEFT")
	detailCard:SetPoint("TOPLEFT", listCard, "TOPRIGHT", gap, 0)
	detailCard:SetPoint("TOPRIGHT")
	local list = buildList(listCard, actions, measures)
	local detail = buildDetail(detailCard, measures)
	local message = Style.Text(detailCard, Style.size.body, "textDim")
	message:SetPoint("TOPLEFT", 16, -16)
	message:SetText("Nothing to sell")

	local vendorList = buildVendorList(detailCard)

	-- The footer under both cards, a bar of its own: at a vendor one Sell button; else Duration, "4 of 5", Skip and the
	-- button for the next item that needs a post or cancel.
	local footer = Style.Card(panel)
	footer:SetPoint("BOTTOMLEFT")
	footer:SetPoint("BOTTOMRIGHT")
	footer:SetHeight(footerHeight)
	local auctionPart = CreateFrame("Frame", nil, footer)
	auctionPart:SetPoint("TOPLEFT", 16, 0)
	auctionPart:SetPoint("BOTTOMRIGHT", -12, 0)
	local settings = ForeverPlannerDB.settings
	local refresh
	auctionPart.durationLabel = Style.Text(auctionPart, Style.size.caption, "textDim")
	auctionPart.durationLabel:SetPoint("LEFT")
	auctionPart.durationLabel:SetText("Duration")
	auctionPart.duration = Style.Segment(auctionPart, durationLabels(), function(index)
		settings.sellingPostDuration = index
		refresh()
	end)
	auctionPart.duration:SetPoint("LEFT", auctionPart.durationLabel, "RIGHT", 8, 0)
	-- Override post count (only at AH): a switch, its label and, while on, "until you leave AH" and a line with the counts.
	auctionPart.override = Style.Switch(auctionPart, function(isOn) Planner.SetSellingPostOverride(isOn) end)
	auctionPart.overrideLabel = Style.Text(auctionPart, Style.size.body, "text")
	auctionPart.overrideLabel:SetText("Override post count")
	auctionPart.overrideLabel:SetPoint("LEFT", auctionPart.override, "RIGHT", 10, 0)
	-- The label is part of the switch's click.
	auctionPart.override:SetHitRectInsets(0, -(10 + textWidth(measures.bodySemibold, "Override post count")), 0, 0)
	auctionPart.overrideUntil = Style.Text(auctionPart, Style.size.caption, "textDim")
	auctionPart.overrideUntil:SetText("until you leave AH")
	auctionPart.overrideUntil:SetPoint("LEFT", auctionPart.overrideLabel, "RIGHT", 12, 0)
	Style.SetTooltip(auctionPart.override, function()
		return "Override post count", "Every item posts the same count per click, instead of its own, until you leave AH"
	end)
	-- The counts line, made at the first use of the override: most visits never need it.
	local function buildOverrideCounts()
		auctionPart.counts = CreateFrame("Frame", nil, auctionPart)
		auctionPart.counts:SetHeight(28)
		local countsLeft = 0
		local function countsText(text)
			local label = Style.Text(auctionPart.counts, Style.size.body, "text")
			label:SetText(text)
			label:SetPoint("LEFT", countsLeft, 0)
			countsLeft = countsLeft + textWidth(measures.body, text) + 8
			return label
		end
		local function countsStepper(kind)
			local stepper = Style.NumberStepper(auctionPart.counts, function(value) Planner.SetSellingOverrideCount(kind, value) end)
			stepper:SetPoint("LEFT", countsLeft, 0)
			countsLeft = countsLeft + stepper:GetWidth() + 8
			return stepper
		end
		countsText("Post")
		auctionPart.eachStepper = countsStepper("each")
		countsText("of each item")
		countsLeft = countsLeft + 20
		countsText("Post")
		auctionPart.stackableStepper = countsStepper("stackable")
		countsText("of each stackable item")
		auctionPart.counts:SetWidth(countsLeft - 8)
		auctionPart.counts:SetPoint("TOPLEFT", auctionPart.override, "BOTTOMLEFT", 0, -12)
	end
	auctionPart.count = Style.Text(auctionPart, Style.size.body, "textDim")
	auctionPart.button = Style.Button(auctionPart, "", "primary", function() Planner.DoSellingNext() end, nil, footerButtonHeight)
	auctionPart.button:HookScript("OnMouseUp", function(_, mouseButton) if mouseButton == "Button4" then Planner.DoSellingNext() end end)
	auctionPart.button:SetPoint("RIGHT")
	-- Skip: the main button moves on to the next item, nothing is sent.
	auctionPart.skip = Style.Button(auctionPart, "Skip", "quiet", function() Planner.SellingSkip() end, nil, footerButtonHeight)
	auctionPart.skip:SetWidth(textWidth(measures.body, "Skip") + 32)
	auctionPart.skip:SetPoint("RIGHT", auctionPart.button, "LEFT", -8, 0)
	Style.SetTooltip(auctionPart.button, function() return auctionPart.tooltipTitle, auctionPart.tooltip end)
	-- A disenchant row's click: the secure Disenchant button over the primary.
	auctionPart.disenchant = Planner.CreateDisenchantButton(auctionPart.button)

	local vendorPart = CreateFrame("Frame", nil, footer)
	vendorPart:SetPoint("TOPLEFT", 16, 0)
	vendorPart:SetPoint("BOTTOMRIGHT", -12, 0)
	vendorPart.button = Style.Button(vendorPart, "", "primary", Planner.SellVendorRows, nil, footerButtonHeight)
	vendorPart.button:SetPoint("RIGHT")
	Style.SetTooltip(vendorPart.button, function() return vendorPart.tooltip and Style.ButtonText(vendorPart.button), vendorPart.tooltip end)

	local function fillVendorFooter(selling, buttonWidth)
		vendorPart.button:SetLabel("Sell " .. selling.vendorCount .. " to vendor", Style.GoldText(selling.vendorCopper, "plain"))
		vendorPart.button:SetWidth(buttonWidth)
		vendorPart.button:SetEnabled(not InCombatLockdown() and selling.vendorCount > 0)
		vendorPart.tooltip = InCombatLockdown() and "Not in combat" or nil
	end

	local function fillAuctionFooter(selling, bodyWidth)
		local button = selling.button
		auctionPart.duration:Select(settings.sellingPostDuration)
		local isOverride, eachCount, stackableCount = Planner.SellingPostOverride()
		local isAtAuction = Planner.isAuctionHouseOpen
		auctionPart.override:SetShown(isAtAuction)
		auctionPart.overrideLabel:SetShown(isAtAuction)
		auctionPart.override:SetOn(isOverride)
		Style.SetTextColor(auctionPart.overrideLabel, isOverride and "title" or "text")
		auctionPart.overrideLabel:SetFontObject(Style.FontObject(Style.size.body, isOverride))
		auctionPart.overrideUntil:SetShown(isOverride)
		if isOverride and not auctionPart.counts then buildOverrideCounts() end
		if auctionPart.counts then auctionPart.counts:SetShown(isOverride) end
		auctionPart.override:ClearAllPoints()
		auctionPart.override:SetPoint("LEFT", auctionPart.duration, "RIGHT", 24, isOverride and 20 or 0)
		if isOverride then
			auctionPart.eachStepper:SetValue(eachCount, 1, 9999)
			auctionPart.stackableStepper:SetValue(stackableCount, 1, 9999)
		end
		auctionPart.count:SetShown(button ~= nil)
		auctionPart.button:SetShown(button ~= nil)
		auctionPart.skip:SetShown(button ~= nil and button.count > 1)
		-- Next to Skip, or to the button when Skip hides: never anchored to a hidden frame.
		auctionPart.count:ClearAllPoints()
		auctionPart.count:SetPoint("RIGHT", auctionPart.skip:IsShown() and auctionPart.skip or auctionPart.button, "LEFT", -16, 0)
		Planner.SetDisenchantTarget(auctionPart.disenchant, button and button.isDisenchant and button.row or nil)
		if not button then return end
		auctionPart.count:SetText(button.index .. " of " .. button.count)
		local overrideWidth, countsWidth = 0, 0
		if isAtAuction then
			overrideWidth = 36 + 10 + textWidth(measures.bodySemibold, "Override post count") + 24
			if isOverride then
				overrideWidth = overrideWidth + 12 + textWidth(measures.caption, "until you leave AH")
				countsWidth = auctionPart.counts:GetWidth() + 24
			end
		end
		local rightWidth = textWidth(measures.body, button.count .. " of " .. button.count) + 16 + (button.count > 1 and (auctionPart.skip:GetWidth() + 8) or 0)
		local durationWidth = textWidth(measures.caption, "Duration") + 8 + auctionPart.duration:GetWidth() + 24
		-- The counts line keeps the button beside both lines while it leaves the button 280 px; else the button sits on
		-- the top line and the counts take the width under it.
		local isTopLine = isOverride and bodyWidth - 28 - durationWidth - math.max(overrideWidth, countsWidth) - rightWidth < 280
		local lineY = isTopLine and 20 or 0
		auctionPart.button:ClearAllPoints()
		auctionPart.button:SetPoint("RIGHT", 0, lineY)
		local buttonLeft = durationWidth + (isTopLine and overrideWidth or math.max(overrideWidth, countsWidth))
			+ rightWidth
		local priceText = button.price and Style.GoldText(button.price, "plain") or nil
		local buttonWidth = bodyWidth - 28 - buttonLeft
		local labelWidth = textWidth(measures.bodySemibold, button.label) + (priceText and (6 + textWidth(measures.body, priceText)) or 0) + 36
		local label = labelWidth > buttonWidth and button.shortLabel or button.label
		auctionPart.button:SetLabel(label, priceText)
		auctionPart.button:SetWidth(buttonWidth)
		-- Read now, not from the view: combat and a waiting post change it without a new view.
		local blocker = Planner.SellingActionBlocker(button.row)
		auctionPart.button:SetEnabled(blocker == nil)
		auctionPart.tooltip = InCombatLockdown() and "Not in combat" or blocker
			or (button.isDisenchant and button.row.disenchantWorth and ("Its materials sell for about " .. Style.GoldText(button.row.disenchantWorth, "plain")
				.. " after the 5% AH cut"))
			or (not button.isDisenchant and button.row.rowAction == "post" and Planner.SellingPostReceipt(button.row) or nil)
		auctionPart.tooltipTitle = (label ~= button.label or auctionPart.tooltip) and (button.label .. (priceText and (" " .. priceText) or "")) or nil
	end

	refresh = function()
		local bodyWidth = math.max(1040 - 2 * gap, panel:GetWidth())
		-- At least as wide as SELL AT's radios: nothing cut.
		local detailWidth = math.max(340, math.floor(bodyWidth * 0.28), 32 + detail.waySwitch.minWidth)
		local listWidth = bodyWidth - gap - detailWidth
		local selling = Planner.SellingRows()
		-- At an open vendor the right card lists what to sell, while there is anything a vendor buys in the bags.
		local vendorMarked = Planner.isMerchantOpen and selling.VendorMarked()
		local isVendor = Planner.isMerchantOpen and (#selling.vendorRows > 0 or #vendorMarked.marked > 0 or #vendorMarked.kept > 0)
		local hasFooter = isVendor or #selling.rows > 0
		local isOverrideFooter = hasFooter and not isVendor and Planner.isAuctionHouseOpen and Planner.SellingPostOverride()
		local footerNow = isOverrideFooter and overrideFooterHeight or footerHeight
		footer:SetHeight(footerNow)
		local inset = hasFooter and (footerNow + gap) or 0
		listCard:SetWidth(listWidth)
		listCard:SetPoint("BOTTOMLEFT", 0, inset)
		detailCard:SetPoint("BOTTOMRIGHT", 0, inset)
		list.ShowView(isSoldView)
		if isSoldView then
			list.FillSold(listWidth - 16)
		else
			list.bags.Fill(selling.BagItems(), listWidth - 16, panel:GetHeight() - inset - 16)
			list.Fill(selling, listWidth - 16, openGroups)
		end
		list.watch:SetShown(Planner.isAuctionHouseOpen)
		if Planner.isAuctionHouseOpen then list.watch:Fill() end
		message:SetShown(not isVendor and selling.picked == nil)
		if isVendor then
			detail:Hide()
			vendorList.Fill(selling, detailWidth - 32)
		else
			vendorList:Hide()
			if selling.picked then detail.Fill(selling, detailWidth - 32) else detail:Hide() end
		end
		footer:SetShown(hasFooter)
		auctionPart:SetShown(hasFooter and not isVendor)
		if not (hasFooter and not isVendor) then Planner.SetDisenchantTarget(auctionPart.disenchant, nil) end
		vendorPart:SetShown(isVendor)
		if isVendor then fillVendorFooter(selling, detailWidth - 28) elseif hasFooter then fillAuctionFooter(selling, bodyWidth) end
	end

	-- A pick redraws only this tab, now.
	function actions.PickRow(row)
		Planner.SellingPick(row.itemID)
		refresh()
	end
	-- Set price on a row AH has no price for: its price field, ready to type.
	function actions.SetPrice(row)
		actions.PickRow(row)
		detail.priceBox:SetFocus()
	end
	-- A folded group opens or closes for this visit of the tab.
	function actions.ToggleGroup(group)
		openGroups[group] = not openGroups[group]
		refresh()
	end
	actions.Refresh = function() refresh() end
	function actions.ShowSold(isSold)
		isSoldView = isSold
		refresh()
	end
	buildDropZone(panel)
	-- The switch lasts one visit of the tab (spec/selling.md).
	panel:HookScript("OnHide", function()
		isSoldView, openGroups = false, {}
	end)

	return function()
		refresh()
	end
end
