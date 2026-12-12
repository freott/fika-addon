-- A fishing session's panel (Professions tab Fishing, its Sessions view and the mini planner): the caption and zone, a
-- big timer, Profit, Profit per hour, Caught and Skill gained, the chance to catch, the supplies and the loot. A live
-- session's timer ticks once a second only while the panel shows. Sessions come from History.lua.
local _, Planner = ...
local Style = Planner.Style

-- Seconds of a session: a live one until now, a past one to its last catch plus about one cast.
function Planner.FishingSessionSeconds(session, isLive, now)
	if isLive then return math.max(1, (now or time()) - session.startAt) end
	return session.endAt - session.startAt + 20
end

local function timerText(seconds)
	return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60)
end

local function perHourText(session, seconds)
	-- Under a minute the rate means nothing yet.
	if seconds < 60 then return Style.Colorize("faint", "–") end
	return Style.GoldText(session.worth / seconds * 3600)
end

-- A supply's time: what is left on the buff plus what the bags hold, in minutes. lure: the pole enchant; food: an aura
-- of the food's spell or name (while you eat), or the Well Fed it gives, whose tooltip says "Fishing" and its +skill (English client).
-- The tooltip is not read in combat, where its text can be secret.
local function isFishingWellFed(aura, bonus)
	if aura.name ~= "Well Fed" or InCombatLockdown() or not (C_TooltipInfo and C_TooltipInfo.GetUnitBuffByAuraInstanceID) then return false end
	for _, line in ipairs((C_TooltipInfo.GetUnitBuffByAuraInstanceID("player", aura.auraInstanceID) or {}).lines or {}) do
		local text = line.leftText or ""
		if text:find("Fishing", 1, true) and text:find("%f[%d]" .. bonus.bonus .. "%f[%D]") then return true end
	end
	return false
end

local function buffSecondsLeft(bonus)
	if bonus.kind == "lure" then
		if not (C_Item.GetWeaponEnchantInfo and Enum and Enum.WeaponSlot) then return 0 end
		for _, enchant in ipairs(C_Item.GetWeaponEnchantInfo(Enum.WeaponSlot.MainHand) or {}) do
			if enchant.hasEnchant and enchant.timeLeft then return enchant.timeLeft / 1000 end
		end
		return 0
	end
	local itemName = C_Item.GetItemInfo(bonus.itemID) or bonus.name
	local spellName, spellID
	if C_Item.GetItemSpell then spellName, spellID = C_Item.GetItemSpell(bonus.itemID) end
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return 0 end
	for index = 1, 40 do
		local aura = C_UnitAuras.GetAuraDataByIndex("player", index, "HELPFUL")
		if not aura then break end
		if (spellID and aura.spellId == spellID) or aura.name == spellName or aura.name == itemName or isFishingWellFed(aura, bonus) then
			return aura.expirationTime and aura.expirationTime > 0 and math.max(0, aura.expirationTime - GetTime()) or 0
		end
	end
	return 0
end

Planner.FishingBuffSeconds = buffSecondsLeft

local function supplyState(bonus)
	local count = C_Item.GetItemCount(bonus.itemID)
	local buffSeconds = buffSecondsLeft(bonus)
	local minutes = count * (bonus.minutes or 0) + buffSeconds / 60
	local colorName = count == 0 and "redHi" or minutes < 15 and "amber" or "green"
	return { count = count, buffSeconds = buffSeconds, minutes = minutes, colorName = colorName }
end

local function minutesText(minutes)
	minutes = math.floor(minutes + 0.5)
	return minutes >= 60 and (math.floor(minutes / 60) .. " h " .. (minutes % 60) .. " min") or (minutes .. " min")
end

Planner.FishingMinutesText = minutesText

-- Chance to catch, in a fishing session and the open zone: "Chance to catch", a chip with the skill you have spare
-- ("+59 spare", green) or are short ("29 short", amber), the percent, then 20 cells, one per 5%, filled up to your
-- chance (red to amber to green; all green at 100%). Hover: your skill, each part of it, the 5% and 100% skills.
-- Fill(needs, width, note) returns its height; note: a dim line under the cells.
local gaugeCells = 20
function Planner.CreateChanceGauge(parent)
	local gauge = CreateFrame("Frame", nil, parent)
	Style.RoundedFill(gauge, Style.radius.card):SetColor("ink", 0.2)
	gauge.caption = Style.Text(gauge, Style.size.caption, "textDim")
	gauge.caption:SetPoint("TOPLEFT", 14, -14)
	gauge.caption:SetText("Chance to catch")
	gauge.percent = Style.Text(gauge, Style.size.heading, "green", true)
	gauge.percent:SetPoint("TOPRIGHT", -14, -10)
	gauge.chip = Style.Chip(gauge, "green")
	gauge.chip:SetPoint("RIGHT", gauge.percent, "LEFT", -8, 0)
	gauge.cells = {}
	for index = 1, gaugeCells do gauge.cells[index] = Style.Fill(gauge, "ARTWORK", "white", 0.08) end
	gauge.rows = {}
	-- A lure or food you did not pick that would help: icon (item tooltip), name, place or source, "+100", the chance with
	-- it and the rows above it, and the button that picks it.
	local function suggestionRow(index)
		local row = gauge.rows[index]
		if row then return row end
		row = CreateFrame("Frame", nil, gauge)
		local line = Style.Hairline(row, Style.tableLine.row)
		line:SetPoint("TOPLEFT")
		line:SetPoint("TOPRIGHT")
		row.icon = Style.Icon(row, 32)
		row.icon:SetPoint("LEFT")
		row.icon:EnableMouse(true)
		row.icon:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			GameTooltip:Show()
		end)
		row.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(row.icon)
		row.button = Style.Button(row, "Add", "primary", function() gauge.onAdd(row.bonus) end, nil, 32)
		row.button:SetPoint("RIGHT")
		row.chance = Style.Text(row, Style.size.body, "text", true)
		row.chance:SetJustifyH("RIGHT")
		row.chance:SetWidth(84)
		row.chance:SetPoint("RIGHT", row, "RIGHT", -(72 + 12), 0)
		row.plus = Style.Text(row, Style.size.body, "text")
		row.plus:SetPoint("RIGHT", row.chance, "LEFT", -8, 0)
		row.name = Style.Wrap(Style.Text(row, Style.size.body, "text"))
		row.name:SetJustifyH("LEFT")
		row.sub = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
		row.sub:SetJustifyH("LEFT")
		row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
		gauge.rows[index] = row
		return row
	end
	gauge:EnableMouse(true)
	gauge:SetScript("OnEnter", function(self)
		local needs = self.needs
		if not needs then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Your fishing " .. needs.reach, 1, 1, 1)
		for _, part in ipairs(needs.parts) do GameTooltip:AddDoubleLine(part.name, part.value, 0.8, 0.8, 0.8, 1, 1, 1) end
		if needs.full then
			GameTooltip:AddLine(" ")
			GameTooltip:AddDoubleLine("100% catch from", tostring(needs.full), 0.8, 0.8, 0.8, 1, 1, 1)
			GameTooltip:AddDoubleLine("5% from", tostring(math.max(1, needs.full - 95)), 0.8, 0.8, 0.8, 1, 1, 1)
		end
		Style.ShowTooltip()
	end)
	gauge:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local colors = {}
	for _, name in ipairs({ "redHi", "amber", "green", "white" }) do colors[name] = Style.color[name] end
	-- onAdd(bonus): picks a suggestion; without it none show.
	function gauge.Fill(needs, width, onAdd)
		gauge.needs, gauge.onAdd = needs, onAdd
		gauge:SetWidth(width)
		local chance = needs.chance or 0
		local percentColor = chance >= 1 and "green" or chance >= 0.5 and "amber" or "redHi"
		-- Where the zone's 100% skill is not known: a faint "?" and empty cells.
		gauge.percent:SetText(not needs.chance and Style.Colorize("faint", "?")
			or Style.Colorize(percentColor, chance == 0 and "Can't fish" or (math.floor(chance * 100 + 0.5) .. "%")))
		local spare = needs.full and (needs.reach - needs.full)
		gauge.chip:SetShown(spare ~= nil and spare ~= 0)
		if spare and spare > 0 then gauge.chip:Set("green", "+" .. spare .. " spare") elseif spare and spare < 0 then gauge.chip:Set("amber", -spare .. " short") end
		local cellGap = 3
		local cellWidth = (width - 28 - (gaugeCells - 1) * cellGap) / gaugeCells
		for index, cell in ipairs(gauge.cells) do
			local at = index / gaugeCells
			local isOn = at <= chance + 0.001
			local name = not isOn and "white" or chance >= 1 and "green" or at < 0.5 and "redHi" or at < 0.85 and "amber" or "green"
			local rgb = colors[name]
			cell:SetColorTexture(rgb[1], rgb[2], rgb[3], isOn and 1 or 0.08)
			cell:ClearAllPoints()
			cell:SetPoint("TOPLEFT", 14 + (index - 1) * (cellWidth + cellGap), -46)
			cell:SetSize(cellWidth, 10)
		end
		local height = 46 + 10 + 14
		local suggestions = onAdd and needs.suggestions or {}
		for index, suggestion in ipairs(suggestions) do
			local row = suggestionRow(index)
			local textWidth = width - 28 - 44 - 72 - 12 - 84 - 8 - 52
			row.bonus = suggestion.bonus
			row.icon.itemID = suggestion.bonus.itemID
			row.icon:SetIcon(C_Item.GetItemIconByID(suggestion.bonus.itemID))
			row.name:SetWidth(textWidth)
			row.name:SetText(Planner.ItemName(suggestion.bonus))
			row.sub:SetWidth(textWidth)
			row.sub:SetText(suggestion.sub)
			row.plus:SetText("+" .. suggestion.bonus.bonus)
			row.chance:SetText(Planner.CatchChanceText(suggestion.chance))
			row.button:SetLabel(suggestion.isSwap and "Swap" or "Add")
			row.button:SetWidth(72)
			local textHeight = row.name:GetStringHeight() + 2 + row.sub:GetStringHeight()
			local rowHeight = math.max(60, textHeight + 16)
			row.name:ClearAllPoints()
			row.name:SetPoint("TOPLEFT", 44, -(rowHeight - textHeight) / 2)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 14, -height)
			row:SetSize(width - 28, rowHeight)
			row:Show()
			height = height + rowHeight
		end
		for index = #suggestions + 1, #gauge.rows do gauge.rows[index]:Hide() end
		gauge:SetHeight(height)
		gauge:Show()
		return height
	end
	return gauge
end

-- A warning: something you have but do not fish with. The game's alert icon, the item's icon, what is wrong in amber
-- semibold, "+25" right, on a strong amber fill with an amber border. Fill(missing, width) returns its height.
function Planner.CreateFishingWarning(parent)
	local warning = CreateFrame("Frame", nil, parent)
	Style.RoundedFill(warning, Style.radius.control):SetColor("amber", 0.22)
	Style.RoundedBorder(warning, Style.radius.control, "amber", 1)
	warning.alert = warning:CreateTexture(nil, "ARTWORK")
	warning.alert:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
	warning.alert:SetSize(24, 24)
	warning.alert:SetPoint("LEFT", 10, 0)
	warning.icon = Style.Icon(warning, 28)
	warning.icon:SetPoint("LEFT", 42, 0)
	warning.text = Style.Wrap(Style.Text(warning, Style.size.body, "amber", true))
	warning.text:SetPoint("LEFT", 80, 0)
	warning.value = Style.Text(warning, Style.size.body, "amber", true)
	warning.value:SetPoint("RIGHT", -12, 0)
	warning.value:SetJustifyH("RIGHT")
	local measure = Style.Text(warning, Style.size.body, "text", true)
	measure:Hide()
	function warning.Fill(missing, width)
		warning:SetWidth(width)
		warning.icon:SetIcon(C_Item.GetItemIconByID(missing.bonus.itemID))
		warning.value:SetText("+" .. missing.bonus.bonus)
		local textWidth = width - 80 - 60
		warning.text:SetWidth(textWidth)
		warning.text:SetText(missing.text)
		local height = math.max(52, Style.LineCount(measure, missing.text, textWidth) * 22 + 20)
		warning:SetHeight(height)
		warning:Show()
		return height
	end
	return warning
end

-- Skill-up: "Skill-up" and its headline right (green), then two cells: catches a point at your skill now, and the time
-- or catches to the rank's end. Fill({ title, perPoint, toEnd, endSkill }, width) returns its height.
function Planner.CreateSkillUpBlock(parent)
	local block = CreateFrame("Frame", nil, parent)
	Style.RoundedFill(block, Style.radius.card):SetColor("ink", 0.2)
	block.caption = Style.Text(block, Style.size.caption, "textDim")
	block.caption:SetPoint("TOPLEFT", 14, -14)
	block.caption:SetText("Skill-up")
	block.title = Style.Text(block, Style.size.heading, "green", true)
	block.title:SetPoint("TOPRIGHT", -14, -10)
	block.cells = {}
	for index = 1, 2 do
		local cell = { value = Style.Text(block, Style.size.body, "text", true), label = Style.Text(block, Style.size.caption, "textDim") }
		cell.label:SetPoint("TOPLEFT", cell.value, "BOTTOMLEFT", 0, -2)
		block.cells[index] = cell
	end
	block:EnableMouse(true)
	Style.SetTooltip(block, function() return "Skill-up", "Catches a point: the guide's table for your skill (Classic numbers, not checked for Forever)." end)
	function block.Fill(data, width)
		block:SetWidth(width)
		block.title:SetText(data.title)
		local texts = { { tostring(data.perPoint), "catches a point" }, { data.toEnd, "to " .. data.endSkill } }
		for index, cell in ipairs(block.cells) do
			cell.value:SetText(texts[index][1])
			cell.label:SetText(texts[index][2])
			cell.value:ClearAllPoints()
			cell.value:SetPoint("TOPLEFT", 14 + (index - 1) * math.floor((width - 28) / 2), -44)
		end
		local height = 44 + 20 + 2 + 20 + 12
		block:SetHeight(height)
		block:Show()
		return height
	end
	return block
end

local boxGap, boxPadding, lootIcon, contentIcon, contentIndent = 8, 14, 28, 24, 28
local countWidth, worthWidth = 52, 80

-- parent: the frame it sits in. Fill(info, width, maxLoot) draws it and returns its height. info: { session, isLive,
-- caption, zone, skillNow, needs (the chance card's), supplies = { bonus, ... } }.
function Planner.CreateFishingSessionPanel(parent)
	local panel = CreateFrame("Frame", nil, parent)
	local measures = {}
	for name, spec in pairs({ body = { Style.size.body }, caption = { Style.size.caption } }) do
		measures[name] = Style.Text(panel, spec[1], "text")
		measures[name]:Hide()
	end
	panel.caption = Style.Text(panel, Style.size.caption, "gold")
	panel.caption:SetPoint("TOPLEFT")
	panel.zone = Style.Text(panel, Style.size.caption, "textDim")
	panel.zone:SetPoint("TOPRIGHT")
	panel.timer = Style.Text(panel, 44, "title", true)
	panel.timer:SetPoint("TOPLEFT", 0, -26)
	panel.endButton = Style.Button(panel, "End session", "secondary", function() Planner.EndFishingSession() end, nil, 28)
	panel.endButton:SetPoint("TOPRIGHT", 0, -36)
	Style.SetTooltip(panel.endButton, function() return "Your next cast starts a new one" end)
	-- Activity: one cell per minute (several per cell past 60), gold where you caught something.
	panel.activity = CreateFrame("Frame", nil, panel)
	panel.activity:SetPoint("TOPLEFT", 0, -82)
	panel.activity:SetHeight(8)
	panel.activity.cells = {}
	panel.activityText = Style.Text(panel, Style.size.caption, "textDim")
	panel.activityText:SetPoint("TOPLEFT", 0, -94)

	-- The activity's hover: each run of minutes fishing or idle, with its clock times.
	panel.activity:EnableMouse(true)
	panel.activity:SetScript("OnEnter", function(self)
		local info = panel.info
		if not info then return end
		local session = info.session
		local minutes = math.max(1, math.ceil(Planner.FishingSessionSeconds(session, info.isLive) / 60))
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(panel.activityText:GetText(), 1, 1, 1)
		local runStart, runActive = 0, (session.activeMinutes or {})[0] == true
		local runs = {}
		for minute = 1, minutes do
			local isActive = minute < minutes and (session.activeMinutes or {})[minute] == true
			if minute == minutes or isActive ~= runActive then
				runs[#runs + 1] = { runActive, runStart, minute }
				runStart, runActive = minute, isActive
			end
		end
		-- The last 12 runs, newest last.
		for index = math.max(1, #runs - 11), #runs do
			local run = runs[index]
			GameTooltip:AddDoubleLine(run[1] and "Fishing" or "Idle", date("%H:%M", session.startAt + run[2] * 60) .. " to "
				.. date("%H:%M", session.startAt + run[3] * 60), 0.8, 0.8, 0.8, 1, 1, 1)
		end
		Style.ShowTooltip()
	end)
	panel.activity:SetScript("OnLeave", function() GameTooltip:Hide() end)

	-- Chance to catch, the warnings and Skill-up, built on the first live draw.
	panel.warnings = {}
	panel.boxes = {}
	for index, label in ipairs({ "Profit", "Per hour", "Caught", "Skill gained" }) do
		local box = CreateFrame("Frame", nil, panel)
		Style.RoundedFill(box, Style.radius.card):SetColor("ink", 0.14)
		box.label = Style.Text(box, Style.size.caption, "textDim")
		box.label:SetPoint("TOPLEFT", boxPadding, -10)
		box.label:SetPoint("TOPRIGHT", -boxPadding, -10)
		box.label:SetText(label)
		box.value = Style.Text(box, Style.size.heading, "text", true)
		box.value:SetPoint("TOPLEFT", boxPadding, -30)
		box.sub = Style.Wrap(Style.Text(box, Style.size.caption, "textDim"))
		box.sub:SetPoint("TOPLEFT", boxPadding, -56)
		box.sub:SetPoint("TOPRIGHT", -boxPadding, -56)
		box:EnableMouse(true)
		Style.SetTooltip(box, function(self) return self.tooltip end)
		panel.boxes[index] = box
	end

	-- Supplies: the picked lure and food as tiles with a ring and a count badge.
	local supplies = CreateFrame("Frame", nil, panel)
	supplies:SetHeight(44)
	Style.Caption(supplies, "Supplies"):SetPoint("LEFT")
	supplies.tiles = {}
	panel.supplies = supplies
	local function supplyTile(index)
		local tile = supplies.tiles[index]
		if tile then return tile end
		tile = CreateFrame("Frame", nil, supplies)
		tile:SetSize(44, 44)
		tile.ring = Style.Fill(tile, "BACKGROUND", "green")
		tile.ring:SetAllPoints()
		tile.icon = Style.Icon(tile, 38)
		tile.icon:SetPoint("CENTER")
		tile.badge = CreateFrame("Frame", nil, tile)
		tile.badge:SetSize(22, 20)
		tile.badge:SetPoint("CENTER", tile, "BOTTOMRIGHT", -2, 2)
		tile.badge:SetFrameLevel(tile.icon:GetFrameLevel() + 2)
		tile.badgeFill = Style.Pill(tile.badge, 20, "green", 1, "ARTWORK")
		tile.count = Style.Text(tile.badge, Style.size.caption, "ink", true)
		tile.count:SetPoint("CENTER")
		tile:EnableMouse(true)
		tile:SetScript("OnEnter", function(self)
			local bonus, state = self.bonus, self.state
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(C_Item.GetItemInfo(bonus.itemID) or bonus.name, 1, 1, 1)
			local what = bonus.kind == "lure" and "Lure on your pole" or "Food buff"
			GameTooltip:AddLine(state.buffSeconds > 0 and (what .. ": " .. minutesText(state.buffSeconds / 60) .. " left") or ("No " .. what:lower()), 0.8, 0.8, 0.8)
			GameTooltip:AddLine(state.count .. " in your bags" .. (bonus.minutes and (": " .. minutesText(state.count * bonus.minutes)) or ""), 0.8, 0.8, 0.8)
			Style.ShowTooltip()
		end)
		tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
		supplies.tiles[index] = tile
		return tile
	end
	local function fillSupplies()
		for index, tile in ipairs(supplies.tiles) do
			local bonus = panel.supplyBonuses[index]
			if bonus then
				tile.state = supplyState(bonus)
				tile.ring:SetColorTexture(unpack(Style.color[tile.state.colorName]))
				tile.badgeFill:SetColor(tile.state.colorName, 1)
				tile.count:SetText(tile.state.count)
			end
		end
	end

	panel.lootCaption = Style.Caption(panel, "Loot")
	panel.rows = {}
	local function lootRow(index)
		local row = panel.rows[index]
		if row then return row end
		row = CreateFrame("Frame", nil, panel)
		row.icon = Style.Icon(row, lootIcon)
		row.name = Style.Wrap(Style.Text(row, Style.size.body, "text"))
		row.count = Style.Text(row, Style.size.body, "textDim")
		row.count:SetJustifyH("RIGHT")
		row.count:SetWidth(countWidth)
		row.count:SetPoint("RIGHT", -(worthWidth + 12), 0)
		row.worth = Style.Text(row, Style.size.body, "text")
		row.worth:SetJustifyH("RIGHT")
		row.worth:SetWidth(worthWidth)
		row.worth:SetPoint("RIGHT")
		row.line = Style.Hairline(row, Style.tableLine.row)
		row.line:SetPoint("BOTTOMLEFT")
		row.line:SetPoint("BOTTOMRIGHT")
		row:EnableMouse(true)
		row:SetScript("OnEnter", function(self)
			if self.tooltip then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(self.name:GetText(), 1, 1, 1)
				GameTooltip:AddLine(self.tooltip, 0.8, 0.8, 0.8)
				Style.ShowTooltip()
				return
			end
			if not self.itemID then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(row)
		panel.rows[index] = row
		return row
	end

	local function worthText(itemID, worth, isContent)
		local value = itemID and (isContent and Planner.SaleValue(itemID) or not isContent and Planner.CatchValue(itemID))
		if worth == 0 and itemID and not value then return Style.Colorize("amber", "No price") end
		return Style.GoldText(worth)
	end

	-- The activity cells: one a minute, up to 60 (then several minutes a cell); gold where you caught something.
	local function fillActivity(session, seconds)
		local minutes = math.max(1, math.ceil(seconds / 60))
		if panel.activity.minutes == minutes and panel.activity.session == session then return end
		panel.activity.minutes, panel.activity.session = minutes, session
		local perCell = math.ceil(minutes / 60)
		local cellCount = math.ceil(minutes / perCell)
		local width = panel:GetWidth()
		local cellWidth = (width - (cellCount - 1) * 2) / cellCount
		local activeMinutes = 0
		for minute in pairs(session.activeMinutes or {}) do
			if minute < minutes then activeMinutes = activeMinutes + 1 end
		end
		for index = 1, math.max(cellCount, #panel.activity.cells) do
			local cell = panel.activity.cells[index]
			if index <= cellCount then
				if not cell then
					cell = Style.Fill(panel.activity, "ARTWORK", "gold", 1)
					panel.activity.cells[index] = cell
				end
				local isActive = false
				for minute = (index - 1) * perCell, index * perCell - 1 do
					if (session.activeMinutes or {})[minute] then isActive = true end
				end
				local gold, white = Style.color.gold, Style.color.white
				if isActive then cell:SetColorTexture(gold[1], gold[2], gold[3], 1) else cell:SetColorTexture(white[1], white[2], white[3], 0.08) end
				cell:ClearAllPoints()
				cell:SetPoint("TOPLEFT", (index - 1) * (cellWidth + 2), 0)
				cell:SetSize(math.max(1, cellWidth), 8)
				cell:Show()
			elseif cell then
				cell:Hide()
			end
		end
		panel.activity:SetWidth(width)
		panel.activityText:SetText("Active " .. activeMinutes .. " of " .. minutes .. " min")
	end

	-- The parts the ticker changes: the timer, Profit per hour and the activity; the supplies every 5 s.
	local ticker, tickCount = nil, 0
	local function tick()
		local info = panel.info
		if not (info and info.isLive and panel:IsVisible()) then
			if ticker then ticker:Cancel() end
			ticker = nil
			return
		end
		if InCombatLockdown() then return end
		local seconds = Planner.FishingSessionSeconds(info.session, true)
		panel.timer:SetText(timerText(seconds))
		panel.boxes[2].value:SetText(perHourText(info.session, seconds))
		fillActivity(info.session, seconds)
		tickCount = tickCount + 1
		if tickCount % 5 == 0 and supplies:IsShown() then fillSupplies() end
	end
	tick = Planner.Measured("timer:fishing session", tick)
	panel.Tick = tick
	local function startTicker()
		if ticker or not (panel.info and panel.info.isLive and panel:IsVisible()) then return end
		ticker = C_Timer.NewTicker(1, tick)
	end
	panel:SetScript("OnShow", startTicker)
	panel:SetScript("OnHide", function()
		if ticker then ticker:Cancel() end
		ticker = nil
	end)

	-- maxLoot: the loot rows shown, the rest in one row whose hover lists them; nil for all. gapHeight: room left free
	-- over the loot, at panel.gapTop, for a card of the tab's own (the Fishing bonus).
	function panel.Fill(info, width, maxLoot, gapHeight)
		panel.info = info
		local session = info.session
		panel:SetWidth(width)
		panel.caption:SetText(info.caption:upper())
		panel.zone:SetText(info.zone or "")
		panel.endButton:SetShown(info.isLive)
		local seconds = Planner.FishingSessionSeconds(session, info.isLive)
		panel.timer:SetText(timerText(seconds))
		panel.activity.minutes = nil
		fillActivity(session, seconds)
		local y = 94 + 20 + 12

		-- The boxes: four in a row, two when narrow; one height for the row.
		local skillTo = math.max(session.skillTo or 0, info.skillNow or 0)
		local caught = session.casts > 0 and math.min(1, session.landed / session.casts)
		local values = {
			{ value = Style.GoldText(session.worth), tooltip = session.hasNoPrice and "Some catches have no price yet" or nil },
			{ value = perHourText(session, seconds) },
			{ value = caught and (math.floor(caught * 100 + 0.5) .. "%") or Style.Colorize("faint", "–"),
				sub = caught and (session.landed .. " of " .. session.casts .. " casts") or nil,
				tooltip = not caught and "Casts were not counted then" or nil },
			{ value = Style.Colorize("green", "+" .. (skillTo - (session.skillFrom or skillTo))), sub = "from " .. (session.skillFrom or skillTo) .. " to " .. skillTo },
		}
		local columns = width >= 480 and 4 or 2
		local boxWidth = math.floor((width - (columns - 1) * boxGap) / columns)
		local rowsOfBoxes = math.ceil(#values / columns)
		for boxRow = 1, rowsOfBoxes do
			local boxHeight = 64
			for column = 1, columns do
				local boxData = values[(boxRow - 1) * columns + column]
				if boxData and boxData.sub then
					local lines = Style.LineCount(measures.caption, boxData.sub, boxWidth - 2 * boxPadding)
					boxHeight = math.max(boxHeight, 56 + lines * 20 + 8)
				end
			end
			for column = 1, columns do
				local index = (boxRow - 1) * columns + column
				local box, boxData = panel.boxes[index], values[index]
				box:ClearAllPoints()
				box:SetPoint("TOPLEFT", (column - 1) * (boxWidth + boxGap), -y)
				box:SetSize(boxWidth, boxHeight)
				box.value:SetText(boxData.value)
				box.sub:SetText(boxData.sub or "")
				box.tooltip = boxData.tooltip
			end
			y = y + boxHeight + boxGap
		end
		y = y + 8

		-- Chance to catch, then what you have but do not fish with, then Skill-up.
		local needs = info.needs
		if needs and needs.full then
			panel.gauge = panel.gauge or Planner.CreateChanceGauge(panel)
			panel.gauge:ClearAllPoints()
			panel.gauge:SetPoint("TOPLEFT", 0, -y)
			y = y + panel.gauge.Fill(needs, width) + 12
		elseif panel.gauge then
			panel.gauge:Hide()
		end
		for _, warning in ipairs(panel.warnings) do warning:Hide() end
		for index, missing in ipairs(info.missing or {}) do
			panel.warnings[index] = panel.warnings[index] or Planner.CreateFishingWarning(panel)
			local warning = panel.warnings[index]
			warning:ClearAllPoints()
			warning:SetPoint("TOPLEFT", 0, -y)
			y = y + warning.Fill(missing, width) + 12
		end
		if info.skillUp then
			panel.skillUp = panel.skillUp or Planner.CreateSkillUpBlock(panel)
			panel.skillUp:ClearAllPoints()
			panel.skillUp:SetPoint("TOPLEFT", 0, -y)
			local skillUp = info.skillUp
			local gained = math.max(0, math.max(session.skillTo or 0, info.skillNow or 0) - (session.skillFrom or info.skillNow or 0))
			local rateText = seconds >= 300 and ("+" .. math.floor(gained / seconds * 3600 + 0.5) .. " an hour") or Style.Colorize("faint", "–")
			-- Time to the rank's end at your pace this session once you fished 10 casts, else your usual pace.
			local pace = session.catches >= 10 and seconds >= 300 and session.catches / seconds * 3600 or skillUp.pace
			y = y + panel.skillUp.Fill({ title = rateText, rateTooltip = "Skill points over the session's time",
				perPoint = skillUp.perPoint, toEnd = Planner.FishingMinutesText(math.ceil(skillUp.catchesToEnd / pace * 60)), endSkill = skillUp.endSkill }, width) + 16
		elseif panel.skillUp then
			panel.skillUp:Hide()
		end

		panel.supplyBonuses = info.supplies or {}
		supplies:SetShown(#panel.supplyBonuses > 0)
		for _, tile in ipairs(supplies.tiles) do tile:Hide() end
		if #panel.supplyBonuses > 0 then
			supplies:ClearAllPoints()
			supplies:SetPoint("TOPLEFT", 0, -y)
			supplies:SetPoint("TOPRIGHT", 0, -y)
			for index, bonus in ipairs(panel.supplyBonuses) do
				local tile = supplyTile(index)
				tile.bonus = bonus
				tile.icon:SetIcon(C_Item.GetItemIconByID(bonus.itemID))
				tile:ClearAllPoints()
				tile:SetPoint("RIGHT", -((#panel.supplyBonuses - index) * (44 + 12) + 4), 0)
				tile:Show()
			end
			fillSupplies()
			y = y + 44 + 20
		end

		-- Loot: each item with its count and worth; an opened one lists what came out and its coins under it.
		panel.gapTop = y
		y = y + (gapHeight or 0)
		panel.lootCaption:ClearAllPoints()
		panel.lootCaption:SetPoint("TOPLEFT", 0, -y)
		y = y + 24
		local lines = {}
		for _, loot in ipairs(session.loot) do
			local name = Planner.CatchLook(loot.itemID).name
			lines[#lines + 1] = { itemID = loot.itemID, name = loot.opened > 0 and (name .. Style.Colorize("textDim", " · Opened")) or name,
				plainName = name .. (loot.opened > 0 and " · Opened" or ""), count = loot.count, worth = loot.worth, indent = 0 }
			for _, content in ipairs(loot.contents) do
				local contentName = Planner.CatchLook(content.itemID).name
				lines[#lines + 1] = { itemID = content.itemID, name = contentName, plainName = contentName, count = content.count, worth = content.worth,
					indent = contentIndent }
			end
			if loot.coins > 0 then
				lines[#lines + 1] = { name = "Coins", plainName = "Coins", worth = loot.coins, indent = contentIndent, isCoins = true }
			end
		end
		-- Past maxLoot items, one row "N more" with their worth; its hover lists them.
		local shownItems, hidden = 0, nil
		for index, line in ipairs(lines) do
			if line.indent == 0 then shownItems = shownItems + 1 end
			if maxLoot and shownItems > maxLoot then
				hidden = {}
				for rest = index, #lines do
					if lines[rest].indent == 0 then hidden[#hidden + 1] = lines[rest] end
				end
				for rest = #lines, index, -1 do lines[rest] = nil end
				break
			end
		end
		if hidden then
			local worth, names = 0, {}
			for _, line in ipairs(hidden) do
				worth = worth + line.worth
				names[#names + 1] = line.plainName .. "  ×" .. line.count .. "  " .. Style.GoldText(line.worth)
			end
			lines[#lines + 1] = { name = #hidden .. " more", plainName = #hidden .. " more", worth = worth, indent = 0, isCoins = true,
				tooltip = table.concat(names, "\n") }
		end
		for _, row in ipairs(panel.rows) do row:Hide() end
		for index, line in ipairs(lines) do
			local row = lootRow(index)
			local iconSize = line.indent > 0 and contentIcon or lootIcon
			local nameX = line.indent + (line.isCoins and (contentIcon + 10) or (iconSize + 10))
			local nameWidth = width - nameX - (countWidth + 12 + worthWidth + 12)
			local nameLines = Style.LineCount(measures.body, line.plainName, nameWidth)
			local height = math.max(40, nameLines * 22 + 16)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			row:SetSize(width, height)
			row.itemID, row.tooltip = line.itemID, line.tooltip
			row.icon:SetShown(not line.isCoins)
			row.icon:SetSize(iconSize, iconSize)
			row.icon:ClearAllPoints()
			row.icon:SetPoint("LEFT", line.indent, 0)
			if line.itemID then row.icon:SetIcon(C_Item.GetItemIconByID(line.itemID)) end
			row.name:ClearAllPoints()
			row.name:SetPoint("LEFT", nameX, 0)
			row.name:SetWidth(nameWidth)
			row.name:SetText(line.name)
			row.count:SetText(line.count and ("×" .. line.count) or "")
			row.worth:SetText(line.isCoins and Style.GoldText(line.worth) or worthText(line.itemID, line.worth, line.indent > 0))
			row:Show()
			y = y + height
		end
		panel:SetHeight(y)
		startTicker()
		return y
	end
	return panel
end

-- "Today 14:10", else "Nov 28 21:40".
function Planner.SessionStartText(at, now)
	local day = date("%Y%m%d", at) == date("%Y%m%d", now or time()) and "Today" or (date("%b ", at) .. tonumber(date("%d", at)))
	return day .. date(" %H:%M", at)
end

local function lengthText(seconds)
	local minutes = math.max(1, math.floor(seconds / 60 + 0.5))
	return minutes >= 60 and (math.floor(minutes / 60) .. " h " .. (minutes % 60) .. " min") or (minutes .. " min")
end

-- The Sessions table: Session (start and zones), Time, Catches, Caught, Skill gained, Profit, Per hour; newest first.
-- A click picks a row (onPick(session)). Fill(sessions, pickedStart, width, liveSession): liveSession counts to now, like
-- the panel (only your own).
local sessionHeads = { "Time", "Catches", "Caught", "Skill gained", "Profit", "Per hour" }
function Planner.CreateFishingSessionList(parent, onPick)
	local list = CreateFrame("Frame", nil, parent)
	local measure = Style.Text(list, Style.size.body, "text")
	measure:Hide()
	local captionMeasure = Style.Text(list, Style.size.caption, "text")
	captionMeasure:Hide()
	local head = CreateFrame("Frame", nil, list)
	head:SetPoint("TOPLEFT")
	head:SetPoint("TOPRIGHT")
	head:SetHeight(32)
	head.line = Style.Hairline(head, Style.tableLine.head)
	head.line:SetPoint("BOTTOMLEFT")
	head.line:SetPoint("BOTTOMRIGHT")
	head.session = Style.Text(head, Style.size.caption, "textDim")
	head.session:SetPoint("LEFT", 8, 0)
	head.session:SetText("Session")
	head.cells = {}
	for index, text in ipairs(sessionHeads) do
		head.cells[index] = Style.Text(head, Style.size.caption, "textDim")
		head.cells[index]:SetJustifyH("RIGHT")
		head.cells[index]:SetText(text)
	end
	local area = Style.ScrollArea(list)
	area:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
	area:SetPoint("BOTTOMRIGHT", -12, 0)
	local rows = {}
	local function row(index)
		if rows[index] then return rows[index] end
		local button = CreateFrame("Button", nil, area.content)
		button.wash = Style.Selection(button)
		button.pickedEdge = Style.RoundedBorder(button, Style.radius.control, "gold", 0)
		button.line = Style.Hairline(button, Style.tableLine.row)
		button.line:SetPoint("BOTTOMLEFT")
		button.line:SetPoint("BOTTOMRIGHT")
		button.title = Style.Text(button, Style.size.body, "text")
		button.title:SetPoint("TOPLEFT", 8, -10)
		button.zones = Style.Wrap(Style.Text(button, Style.size.caption, "textDim"))
		button.zones:SetPoint("TOPLEFT", 8, -34)
		button.cells = {}
		for cellIndex = 1, #sessionHeads do
			button.cells[cellIndex] = Style.Text(button, Style.size.body, "text")
			button.cells[cellIndex]:SetJustifyH("RIGHT")
		end
		Style.AddHighlight(button, 0.04)
		button:SetScript("OnClick", function(self) onPick(self.session) end)
		rows[index] = button
		return button
	end

	function list.Fill(sessions, pickedStart, width, liveSession)
		local now = time()
		local cellTexts = {}
		local widths = {}
		for index, text in ipairs(sessionHeads) do widths[index] = Style.StringWidth(captionMeasure, text) end
		for sessionIndex, session in ipairs(sessions) do
			local seconds = Planner.FishingSessionSeconds(session, session == liveSession, now)
			local caught = session.casts > 0 and math.min(1, session.landed / session.casts)
			local texts = { lengthText(seconds), tostring(session.catches), caught and (math.floor(caught * 100 + 0.5) .. "%") or Style.Colorize("faint", "–"),
				tostring((session.skillTo or 0) - (session.skillFrom or 0)), Style.GoldText(session.worth, "profit"),
				perHourText(session, seconds) }
			cellTexts[sessionIndex] = texts
			for index, text in ipairs(texts) do widths[index] = math.max(widths[index], Style.StringWidth(measure, text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))) end
		end
		local rowWidth = width - 12
		-- Columns right to left, 20 apart; the session takes the rest.
		local rights, right = {}, -8
		for index = #sessionHeads, 1, -1 do
			rights[index] = right
			right = right - widths[index] - 20
		end
		local sessionWidth = rowWidth + right - 8
		for index, cell in ipairs(head.cells) do
			cell:ClearAllPoints()
			cell:SetPoint("RIGHT", head, "RIGHT", rights[index] - 12, 0)
			cell:SetWidth(widths[index])
		end
		for _, button in ipairs(rows) do button:Hide() end
		local y = 0
		for sessionIndex, session in ipairs(sessions) do
			local button = row(sessionIndex)
			local zonesText = table.concat(session.zones, ", ")
			local zoneLines = Style.LineCount(captionMeasure, zonesText, sessionWidth)
			local height = 34 + zoneLines * 20 + 10
			button.session = session
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", 0, -y)
			button:SetSize(rowWidth, height)
			local isPicked = session.startAt == pickedStart
			button.wash:SetShown(isPicked)
			button.wash:SetColor("white", 0.06)
			button.pickedEdge:SetColor("gold", isPicked and 0.6 or 0)
			button.line:SetShown(not isPicked)
			button.title:SetText(Planner.SessionStartText(session.startAt, now))
			button.zones:SetWidth(sessionWidth)
			button.zones:SetText(zonesText)
			for index, cell in ipairs(button.cells) do
				cell:ClearAllPoints()
				cell:SetPoint("RIGHT", button, "TOPRIGHT", rights[index], -height / 2)
				cell:SetWidth(widths[index])
				cell:SetText(cellTexts[sessionIndex][index])
			end
			button:Show()
			y = y + height
		end
		area:SetContentHeight(y)
	end
	return list
end

-- The fishing cast at the bottom of a live session's card: a 40 px primary button, and while you channel Fishing a cast
-- bar in the button's look (Planner.CreateCastBarLook). The button fishes, or first does what is missing: equips your
-- pole, applies your lure, eats your food (Update's action: { verb, short, bonus, macro }). Fishing is protected, so a
-- secure button lies over it; in combat it moves away like the other secure buttons.
local channel
local casts = setmetatable({}, { __mode = "k" })
local fishingIcon = "Interface\\Icons\\Trade_Fishing"

-- Your Fishing channel ({ start, finish } in GetTime seconds), from History's channel events.
function Planner.NoteFishingChannel(isStart)
	-- Every spell's channel stops here; only a Fishing one changes the button.
	if not isStart and not channel then return end
	channel = nil
	if isStart then
		local _, _, _, startMs, endMs = UnitChannelInfo("player")
		if startMs and endMs then channel = { start = startMs / 1000, finish = endMs / 1000 } end
	end
	for cast in pairs(casts) do
		if cast:IsVisible() then cast.Refresh() end
	end
end

function Planner.CreateFishingCast(parent)
	local cast = CreateFrame("Frame", nil, parent)
	cast:SetHeight(40 + 8 + 22)
	cast.button = Style.Button(cast, "Fish", "primary", function() end, nil, 40)
	cast.button:SetPoint("TOPLEFT")
	cast.button:SetPoint("TOPRIGHT")
	cast.button.itemIcon = Style.Icon(cast.button, 28)
	-- Under the button: the key ("No fishing key" without one) and the link to the key page.
	cast.keyText = Style.Text(cast, Style.size.caption, "textDim")
	cast.keyText:SetPoint("BOTTOMLEFT", 0, 3)
	cast.settingsLink = Style.Link(cast, "Key settings", "settings", function() Planner.OpenSettings("Fish key") end)
	cast.settingsLink:SetPoint("BOTTOMRIGHT")
	cast.bar = Planner.CreateCastBarLook(cast, 40)
	cast.bar:SetAllPoints(cast.button)
	cast.bar:SetIcon(fishingIcon)
	cast.secure = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	cast.secure:RegisterForClicks("AnyUp", "AnyDown")
	cast.secure:Hide()
	Planner.secureButtons[cast.secure] = cast.button
	cast.secure:SetScript("PreClick", function() Planner.NoteFishingSwap(cast.action) end)
	for _, scriptName in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		cast.secure:SetScript(scriptName, function()
			local script = cast.button:GetScript(scriptName)
			if script then script(cast.button) end
		end)
	end
	local function follow()
		local now = GetTime()
		if not channel or now >= channel.finish then
			cast:SetScript("OnUpdate", nil)
			channel = nil
			cast.Refresh()
			return
		end
		cast.bar:SetProgress((now - channel.start) / math.max(0.1, channel.finish - channel.start))
		cast.bar:SetLabel("Fishing  " .. math.ceil(channel.finish - now) .. " s")
	end
	-- The button's label with its icon left of it; a long item name falls back to the short label.
	local function setLabel(text, shortText, icon)
		local label = cast.button.label
		label:SetText(text)
		if shortText and label:GetStringWidth() > cast:GetWidth() - 80 then label:SetText(shortText) end
		label:SetWidth(math.ceil(label:GetStringWidth()))
		label:SetPoint("CENTER", 19, 0)
		cast.button.itemIcon:SetIcon(icon)
		cast.button.itemIcon:ClearAllPoints()
		cast.button.itemIcon:SetPoint("RIGHT", label, "LEFT", -10, 0)
	end
	function cast.Refresh()
		local keyText = Planner.FishingKeyText()
		cast.keyText:SetText(keyText and "Key " .. keyText or "No fishing key")
		local isCasting = channel ~= nil and GetTime() < channel.finish
		cast.bar:SetShown(isCasting)
		cast.button:SetShown(not isCasting)
		local action = cast.action
		if action then
			setLabel(action.verb .. " " .. Planner.ItemName(action.bonus), action.short, C_Item.GetItemIconByID(action.bonus.itemID))
		else
			setLabel("Fish", nil, fishingIcon)
		end
		if not InCombatLockdown() then
			cast.secure:SetAttribute("type1", action and "macro" or "spell")
			cast.secure:SetAttribute("macrotext", action and action.macro or nil)
			-- The spell name also tells the combat end handler to put the button back.
			cast.secure:SetAttribute("spell", PROFESSIONS_FISHING or "Fishing")
			cast.secure:SetParent(cast.button)
			cast.secure:SetAllPoints()
			cast.secure:SetShown(not isCasting)
		end
		-- Moves only while you channel; clears itself at the end.
		cast:SetScript("OnUpdate", isCasting and follow or nil)
		if isCasting then follow() end
	end
	function cast.Update(action)
		cast.action = action
		cast.Refresh()
	end
	cast:SetScript("OnHide", function(self)
		self:SetScript("OnUpdate", nil)
		if not InCombatLockdown() then self.secure:Hide() end
	end)
	casts[cast] = true
	return cast
end
