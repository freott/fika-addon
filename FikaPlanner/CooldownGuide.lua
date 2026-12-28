-- The cooldown guide: the card a click on a cooldown opens on the Characters and Cooldowns tabs.

local _, Planner = ...
local Style = Planner.Style

-- Cooldown guide: what a cooldown still needs, in order, and for Mooncloth every moonwell you can use, closest first.
-- The well list shows 6 rows and scrolls for the rest.
local guideWidth, guidePadding, guideRailWidth, guideWellRowHeight, guideWellRowsShown = 460, 16, 30, 44, 6

-- "640 yd", "3,200 yd": to 10 yards, or 100 past a thousand.
function Planner.YardsText(yards)
	local rounded = yards < 1000 and math.floor(yards / 10 + 0.5) * 10 or math.floor(yards / 100 + 0.5) * 100
	local text = tostring(rounded)
	while true do
		local grouped, count = text:gsub("^(%d+)(%d%d%d)", "%1,%2")
		text = grouped
		if count == 0 then break end
	end
	return text .. " yd"
end

-- One per tab that opens it. card: the frame it stays inside.
function Planner.CreateCooldownGuide(card)
	local popover = CreateFrame("Frame", nil, card)
	popover:SetFrameLevel(card:GetFrameLevel() + 60)
	popover:EnableMouse(true)
	popover:SetWidth(guideWidth)
	Style.Popover(popover)
	popover:Hide()
	popover.icon = Style.Icon(popover, 36)
	popover.icon:SetPoint("TOPLEFT", guidePadding, -guidePadding)
	popover.title = Style.Text(popover, Style.size.title, "text", true)
	popover.title:SetPoint("TOPLEFT", popover.icon, "TOPRIGHT", 12, 1)
	popover.title:SetPoint("RIGHT", -48, 0)
	popover.sub = Style.Text(popover, Style.size.caption, "textDim")
	popover.sub:SetPoint("TOPLEFT", popover.title, "BOTTOMLEFT", 0, -2)
	popover.sub:SetPoint("RIGHT", -guidePadding, 0)
	popover.sub:SetWordWrap(true)
	popover.closeButton = Style.GlyphButton(popover, "close", function() popover:Hide() end)
	popover.closeButton:SetPoint("TOPRIGHT", -8, -8)
	popover.lines = {}

	-- One step: the state glyph on the rail, an optional item icon, the text, and the line down to the next step.
	local function stepLine(index)
		local line = popover.lines[index]
		if line then return line end
		line = CreateFrame("Frame", nil, popover)
		line:SetHeight(24)
		line.state = Style.Glyph(line, "ring", 18, "faint")
		line.state:SetPoint("LEFT", guidePadding, 0)
		line.rail = Style.Fill(line, "BORDER", "white", 0.12)
		line.rail:SetWidth(2)
		line.rail:SetPoint("TOP", line.state, "BOTTOM", 0, -4)
		line.item = Style.Icon(line, 20)
		line.item:SetPoint("LEFT", guidePadding + guideRailWidth, 0)
		line.item:EnableMouse(true)
		line.item:SetScript("OnEnter", function(self)
			if not self.itemID then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			GameTooltip:Show()
		end)
		line.item:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(line.item)
		line.text = Style.Text(line, Style.size.body)
		line.text:SetWordWrap(true)
		popover.lines[index] = line
		return line
	end

	-- A row of the well list (a scroll list row): the zone and its spot, and a pin with the distance.
	local function fillWellRow(row, data)
		if not row.pin then
			row.frame = Style.RoundedBorder(row, Style.radius.control, "gold", 0)
			row.line = Style.Hairline(row, 0.10)
			row.line:SetPoint("TOPLEFT")
			row.line:SetPoint("TOPRIGHT")
			row.pin = Style.PinButton(row, function(self)
				local well = self.well
				Planner.PinPlace({ name = "Moonwell", zone = well.zone, x = well.x, y = well.y })
			end)
			row.pin:SetPoint("RIGHT", -8, 0)
			row.zone = Style.Text(row, Style.size.body)
			row.zone:SetPoint("LEFT", 12, 0)
			row.zone:SetPoint("RIGHT", row.pin, "LEFT", -8, 0)
			row.zone:SetWordWrap(true)
			row.pin:HookScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText("Moonwell, " .. self.well.zone)
				GameTooltip:AddLine(string.format("%.1f, %.1f", self.well.x, self.well.y), 1, 1, 1)
				GameTooltip:AddLine("Stand in the water to craft Mooncloth. A click pins it on the map.", nil, nil, nil, true)
				Style.ShowTooltip()
			end)
		end
		local entry = data.entry
		-- The closest one is framed: it is the one to go to. No line under the frame.
		row.frame:SetColor("gold", data.isFramed and 1 or 0)
		row.line:SetShown(data.hasLine)
		row.zone:SetText(entry.well.zone .. "  " .. Style.Colorize("textDim", string.format("%.1f, %.1f", entry.well.x, entry.well.y)))
		row.pin.well = entry.well
		row.pin:SetLabel(entry.yards and Planner.YardsText(entry.yards) or entry.continent or "Map")
	end
	popover.wellArea = CreateFrame("Frame", nil, popover)
	local wellView = CreateScrollBoxListLinearView()
	wellView:SetElementExtent(guideWellRowHeight)
	wellView:SetElementInitializer("Frame", fillWellRow)
	popover.wellList = Style.ScrollList(popover.wellArea, wellView)

	function popover.Redraw()
		local character = popover.character
		if not character then return end
		local guide = Planner.CooldownGuide(character, popover.tracked, popover.profession, time())
		popover.icon:SetIcon(guide.icon)
		popover.title:SetText(guide.title)
		popover.sub:SetText(guide.sub or "")
		local headHeight = math.max(36, popover.title:GetStringHeight() + 2 + (Style.HasText(popover.sub) and popover.sub:GetStringHeight() or 0))
		local y = -(guidePadding + headHeight + 16)
		local lineIndex, isCurrentShown, hasWells = 0, false, false
		local function addLine(state, itemID, text)
			lineIndex = lineIndex + 1
			local line = stepLine(lineIndex)
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", 0, y)
			line:SetPoint("TOPRIGHT", 0, y)
			Style.SetGlyph(line.state, state == "done" and "check" or "ring", state == "done" and "green" or state == "now" and "gold" or "faint")
			line.item:SetShown(itemID ~= nil)
			line.item.itemID = itemID
			if itemID then line.item:SetIcon(C_Item.GetItemIconByID(itemID)) end
			line.text:ClearAllPoints()
			line.text:SetPoint("LEFT", guidePadding + guideRailWidth + (itemID and 28 or 0), 0)
			line.text:SetPoint("RIGHT", -guidePadding, 0)
			line.text:SetText(text)
			Style.SetTextColor(line.text, state == "todo" and "textDim" or "text")
			local lineHeight = math.max(24, math.ceil(line.text:GetStringHeight()))
			line:SetHeight(lineHeight)
			line:Show()
			y = y - lineHeight - 14
			return line
		end
		-- Only a ready cooldown has a step to do now.
		local function nextState(isDone)
			if isDone then return "done" end
			if isCurrentShown or not popover.isReady then return "todo" end
			isCurrentShown = true
			return "now"
		end
		for _, step in ipairs(guide.steps) do
			if step.kind == "item" then
				local where = step.isDone and Style.Colorize("textDim", "in bags")
					or Style.Colorize("amber", Planner.GuideStepPlace(step)) .. (step.where == "ah" and step.price and (" " .. Style.GoldText(step.price)) or "")
				local countText = step.isDone and step.need or (step.inBags .. " / " .. step.need)
				addLine(nextState(step.isDone), step.itemID, countText .. " " .. step.name .. "  " .. where)
			elseif step.kind == "moonwell" then
				addLine(nextState(false), nil, "Go to a moonwell")
				y = y + 14 - 4
				local elements, keys = {}, {}
				local isFirstFramed = step.rows[1] and step.rows[1].yards ~= nil
				for rowIndex, entry in ipairs(step.rows) do
					local key = entry.well.zone .. entry.well.x .. "," .. entry.well.y
					elements[#elements + 1] = { key = key, entry = entry, isFramed = rowIndex == 1 and isFirstFramed,
						hasLine = rowIndex > 1 and not (rowIndex == 2 and isFirstFramed) }
					keys[#keys + 1] = key
				end
				local listHeight = math.min(#elements, guideWellRowsShown) * guideWellRowHeight
				popover.wellArea:ClearAllPoints()
				popover.wellArea:SetPoint("TOPLEFT", guidePadding + guideRailWidth, y)
				popover.wellArea:SetPoint("TOPRIGHT", -guidePadding, y)
				popover.wellArea:SetHeight(listHeight)
				hasWells = true
				Style.ShowListData(popover.wellList, table.concat(keys, ";"), elements, function() return CreateDataProvider(elements) end, fillWellRow)
				y = y - listHeight - 14
			end
		end
		local craftLine = addLine(nextState(false), nil, guide.craftName)
		craftLine.rail:Hide()
		for index = 1, lineIndex - 1 do
			local line = popover.lines[index]
			line.rail:Show()
			line.rail:ClearAllPoints()
			line.rail:SetPoint("TOP", line.state, "BOTTOM", 0, -4)
			line.rail:SetPoint("BOTTOM", popover.lines[index + 1].state, "TOP", 0, 4)
		end
		for index = lineIndex + 1, #popover.lines do popover.lines[index]:Hide() end
		popover.wellArea:SetShown(hasWells)
		popover:SetHeight(-y + guidePadding - 14)
	end

	-- Opens under the tile, over it when the card has no room below, or beside it with no room for either; it stays put
	-- while the tab redraws. A second click on the same tile closes it.
	function popover.Open(character, tracked, profession, isReady, tile)
		if popover:IsShown() and popover.character.guid == character.guid and popover.tracked == tracked then
			popover:Hide()
			return
		end
		popover.character, popover.tracked, popover.profession, popover.isReady, popover.ownerTile = character, tracked, profession, isReady, tile
		popover.Redraw()
		popover:ClearAllPoints()
		local cardLeft, cardTop, cardBottom = card:GetLeft(), card:GetTop(), card:GetBottom()
		if tile and tile:GetLeft() and cardLeft then
			-- The timeline can be drawn smaller than the card (its drawScale).
			local scale = tile:GetEffectiveScale() / card:GetEffectiveScale()
			local tileLeft, tileRight, tileTop, tileBottom = tile:GetLeft() * scale, tile:GetRight() * scale, tile:GetTop() * scale, tile:GetBottom() * scale
			local left = math.max(8, math.min(tileLeft - cardLeft, card:GetWidth() - guideWidth - 8))
			local fitsBelow, fitsAbove = tileBottom - 6 - popover:GetHeight() >= cardBottom, tileTop + 6 + popover:GetHeight() <= cardTop
			if fitsBelow then
				popover:SetPoint("TOPLEFT", card, "TOPLEFT", left, tileBottom - 6 - cardTop)
			elseif fitsAbove then
				popover:SetPoint("BOTTOMLEFT", card, "TOPLEFT", left, tileTop + 6 - cardTop)
			else
				left = tileRight + 6 - cardLeft
				if left + guideWidth > card:GetWidth() - 8 then left = math.max(8, tileLeft - 6 - guideWidth - cardLeft) end
				popover:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", left, 0)
			end
		else
			popover:SetPoint("TOP", card, "TOP", 0, -48)
		end
		popover:Show()
	end
	popover:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
	popover:SetScript("OnHide", function(self)
		self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
		self.character, self.ownerTile = nil, nil
	end)
	-- The tile that opened it toggles it on its own click.
	popover:SetScript("OnEvent", function(self)
		if not self:IsMouseOver() and not (self.ownerTile and self.ownerTile:IsMouseOver()) then self:Hide() end
	end)
	Style.MakeMovable(popover)
	card:HookScript("OnHide", function() popover:Hide() end)
	return popover
end
