-- The Fish key page (Options > AddOns > Fika Planner > Fish key): the key itself (click, then press a key), what each
-- press does (pole, gear pieces, lure and food Off, When needed or Always), the sound while fishing and the wait after
-- the last cast. Choices in ForeverPlannerDB.fishingKey (Planner.FishingKeySettings).
local _, Planner = ...
local Style = Planner.Style
local PAD, INDENT, ROW = 16, 32, 48
local modes = { "off", "needed", "always" }
local modeLabels = { "Off", "When needed", "Always" }
local kindNames = { head = "Head", legs = "Legs", feet = "Feet", gloves = "Hands, Fishing enchant" }

local panel = CreateFrame("Frame")
panel:Hide()
local subcategory
local area, content
local render

-- An item on the right of a row: icon, name, a dim line under it.
local function createItemLine(parent)
	local line = CreateFrame("Frame", nil, parent)
	line:SetHeight(40)
	line.icon = Style.Icon(line, 30)
	line.name = Style.Text(line, Style.size.body, "text")
	line.sub = Style.Text(line, Style.size.caption, "textDim")
	line.icon:SetPoint("LEFT")
	line.name:SetPoint("TOPLEFT", line.icon, "TOPRIGHT", 10, 1)
	line.sub:SetPoint("TOPLEFT", line.name, "BOTTOMLEFT", 0, -2)
	line.icon:EnableMouse(true)
	line.icon:SetScript("OnEnter", function(self)
		if not self.itemID then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetItemByID(self.itemID) end
		GameTooltip:Show()
	end)
	line.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(line.icon)
	function line:Set(itemID, name, sub, subColor, link)
		self.icon:SetShown(itemID ~= nil)
		self.icon.itemID, self.icon.link = itemID, link
		if itemID then self.icon:SetIcon(C_Item.GetItemIconByID(itemID)) end
		self.name:SetText(name or "")
		self.sub:SetText(sub or "")
		Style.SetTextColor(self.sub, subColor or "textDim")
		self.name:ClearAllPoints()
		if itemID then self.name:SetPoint("TOPLEFT", self.icon, "TOPRIGHT", 10, 1) else self.name:SetPoint("TOPLEFT", 0, 1) end
		self:SetWidth((itemID and 40 or 0) + math.max(self.name:GetStringWidth(), self.sub:GetStringWidth()) + 2)
	end
	return line
end

local function checkRow(parent, label, onToggle)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(ROW)
	row.box = Style.Checkbox(row, onToggle)
	row.box:SetPoint("LEFT")
	row.label = Style.Text(row, Style.size.body, "text")
	row.label:SetPoint("LEFT", row.box, "RIGHT", 12, 0)
	row.label:SetText(label)
	return row
end

local function sliderRow(parent, label, minValue, maxValue, step, format, onChange)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(36)
	row.label = Style.Text(row, Style.size.body, "text")
	row.label:SetPoint("LEFT")
	row.label:SetText(label)
	row.value = Style.Text(row, Style.size.body, "text", true)
	row.value:SetPoint("RIGHT")
	row.value:SetJustifyH("RIGHT")
	row.value:SetWidth(52)
	row.slider = Style.Slider(row)
	row.slider:SetPoint("LEFT", 110, 0)
	row.slider:SetPoint("RIGHT", row.value, "LEFT", -12, 0)
	row.slider:SetMinMaxValues(minValue, maxValue)
	row.slider:SetValueStep(step)
	local function show(value)
		row.value:SetText(format(value))
		row.slider.track:SetProgress((value - minValue) / (maxValue - minValue))
	end
	row.slider:SetScript("OnValueChanged", function(_, value, isUserInput)
		show(value)
		if isUserInput then onChange(value) end
	end)
	row.slider:EnableMouseWheel(false)
	function row:SetValue(value)
		self.slider:SetValue(value)
		show(value)
	end
	return row
end

-- The key: a click waits for the next key press (with Shift, Ctrl or Alt), Escape stops; it replaces this key's old
-- binding and saves the game's bindings. Not in combat: the game does not change bindings then.
local modifierKeys = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true, RMETA = true }
local keyButton, clearLink, isCapturing

local function stopCapture()
	isCapturing = false
	keyButton:EnableKeyboard(false)
	keyButton:SetScript("OnKeyDown", nil)
end

-- The new key first: when the game refuses it, the old one stays.
local function bindKey(newKey)
	if newKey and not SetBinding(newKey, Planner.fishingKeyBinding) then return end
	for _, oldKey in ipairs({ GetBindingKey(Planner.fishingKeyBinding) }) do
		if oldKey ~= newKey then SetBinding(oldKey) end
	end
	SaveBindings(GetCurrentBindingSet())
end

local function onKeyDown(self, key)
	if InCombatLockdown() then
		stopCapture()
		self:SetPropagateKeyboardInput(true)
		return
	end
	if modifierKeys[key] then return end
	stopCapture()
	if key ~= "ESCAPE" and not InCombatLockdown() then
		bindKey((IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "") .. key)
	end
	render()
end

local function startCapture()
	if InCombatLockdown() then return end
	isCapturing = true
	keyButton:EnableKeyboard(true)
	keyButton:SetPropagateKeyboardInput(false)
	keyButton:SetScript("OnKeyDown", onKeyDown)
	render()
end

-- Built once at the first show; render() fills it from the choices and your bags.
local parts
local function build()
	area = Style.ScrollArea(panel)
	area:SetPoint("TOPLEFT", PAD, -PAD)
	area:SetPoint("BOTTOMRIGHT", -PAD - 12, PAD)
	content = area.content
	parts = { gear = {} }
	local keySettings = Planner.FishingKeySettings()
	local function save(name, value)
		keySettings[name] = value
		Planner.RequestRefresh("bags")
		render()
	end
	parts.title = Style.Text(content, Style.size.heading, "title", true)
	parts.title:SetText("Fish key")
	parts.keyLabel = Style.Text(content, Style.size.body, "text")
	parts.keyLabel:SetText("Key")
	keyButton = Style.Button(content, "", "secondary", function() if isCapturing then stopCapture() render() else startCapture() end end)
	keyButton:SetWidth(140)
	keyButton:SetScript("OnHide", function() if isCapturing then stopCapture() end end)

	clearLink = Style.Link(content, "Clear", nil, function()
		if InCombatLockdown() then return end
		bindKey(nil)
		render()
	end)
	parts.stepsCaption = Style.Caption(content, "Each press does the next step")
	parts.pole = checkRow(content, "Equip your pole", function(isOn) save("pole", isOn) end)
	parts.poleItem = createItemLine(content)
	parts.gearRow = checkRow(content, "Wear your fishing gear", function(isOn) save("gear", isOn) end)
	parts.noGear = Style.Text(content, Style.size.body, "textDim")
	parts.noGear:SetText("No fishing gear in your bags, bank or slots")
	for _, kind in ipairs({ "lure", "food" }) do
		local label = Style.Text(content, Style.size.body, "text")
		label:SetText(kind == "lure" and "Lure" or "Food")
		local segment = Style.Segment(content, modeLabels, function(index) save(kind, modes[index]) end)
		parts[kind] = { label = label, segment = segment, item = createItemLine(content) }
	end
	parts.soundCaption = Style.Caption(content, "While fishing")
	parts.sound = checkRow(content, "Set the sound", function(isOn)
		save("sound", isOn)
		Planner.ApplyFishingSound()
	end)
	parts.volumes = {}
	for _, volume in ipairs(Planner.fishingVolumes) do
		parts.volumes[#parts.volumes + 1] = sliderRow(content, volume.label, 0, 100, 5, function(value) return math.floor(value + 0.5) .. "%" end,
			function(value)
				keySettings.volumes[volume.cvar] = math.floor(value + 0.5) / 100
				Planner.ApplyFishingSound()
			end)
	end
	parts.afterCaption = Style.Caption(content, "After the last cast")
	parts.wait = sliderRow(content, "Back after", 5, 60, 5, function(value) return math.floor(value + 0.5) .. " s" end,
		function(value) keySettings.waitSeconds = math.floor(value + 0.5) end)
	parts.afterText = Style.Text(content, Style.size.body, "textDim")
	parts.afterText:SetText("Your sound, weapon and gear come back")
end

-- A gear piece row: its own check box, icon, name, slot and place, +N.
local function gearRow(index)
	local row = parts.gear[index]
	if row then return row end
	row = CreateFrame("Frame", nil, content)
	row:SetHeight(46)
	row.box = Style.Checkbox(row, function(isOn)
		Planner.FishingKeySettings().gearOff[row.itemID] = not isOn or nil
		Planner.RequestRefresh("bags")
		render()
	end)
	row.box:SetPoint("LEFT")
	row.item = createItemLine(row)
	row.item:SetPoint("LEFT", row.box, "RIGHT", 12, 0)
	row.bonus = Style.Text(row, Style.size.body, "textDim")
	row.bonus:SetPoint("RIGHT")
	parts.gear[index] = row
	return row
end

-- Each fishing gear piece you own: from the guide's head, legs and feet items, and gloves with the Fishing enchant.
local function ownedGear(route)
	local pieces = {}
	local slots = { head = 1, legs = 7, feet = 8 }
	for _, bonus in ipairs(route.bonuses) do
		local slot = slots[bonus.kind]
		if slot then
			local place = GetInventoryItemID("player", slot) == bonus.itemID and "worn" or C_Item.GetItemCount(bonus.itemID) > 0 and "in your bags"
				or C_Item.GetItemCount(bonus.itemID, true) > 0 and "in your bank"
			if place then pieces[#pieces + 1] = { kind = bonus.kind, itemID = bonus.itemID, bonus = bonus.bonus, place = place, name = bonus.name } end
		elseif bonus.kind == "gloves" then
			local wornLink = GetInventoryItemLink("player", 10)
			local link, itemID, place = nil, nil, nil
			if Planner.HasFishingEnchant(wornLink) then link, itemID, place = wornLink, GetInventoryItemID("player", 10), "worn"
			else
				link, itemID = Planner.FishingGlovesInBags()
				place = link and "in your bags"
			end
			if link then pieces[#pieces + 1] = { kind = "gloves", itemID = itemID, bonus = bonus.bonus, place = place, link = link } end
		end
	end
	return pieces
end

render = function()
	if not panel:IsShown() then return end
	local route = Planner.routes.Fishing
	local keySettings = Planner.FishingKeySettings()
	local width = math.max(400, area:GetWidth())
	local y = 0
	local function place(frame, height, x)
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", x or 0, -y)
		frame:SetPoint("RIGHT", content, "RIGHT", 0, 0)
		if height then frame:SetHeight(height) end
		y = y + (height or frame:GetHeight())
	end
	local function placeText(text, height, x)
		text:ClearAllPoints()
		text:SetPoint("TOPLEFT", x or 0, -y)
		y = y + height
	end
	placeText(parts.title, 40)
	-- The key row.
	parts.keyLabel:ClearAllPoints()
	parts.keyLabel:SetPoint("TOPLEFT", 0, -y - 10)
	local keyText = Planner.FishingKeyText()
	keyButton:SetLabel(isCapturing and "Press a key" or keyText or "Set a key")
	keyButton:SetKind(isCapturing and "primary" or "secondary")
	keyButton:ClearAllPoints()
	clearLink:ClearAllPoints()
	clearLink:SetShown(keyText ~= nil and not isCapturing)
	clearLink:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y - 6)
	keyButton:SetPoint("TOPRIGHT", content, "TOPRIGHT", clearLink:IsShown() and -(clearLink:GetWidth() + 16) or 0, -y)
	y = y + 32 + 20
	placeText(parts.stepsCaption, 24)
	if not route then
		area:SetContentHeight(y)
		return
	end
	local steps, _, need = Planner.FishingKitSteps()
	local stepByKind = {}
	for _, step in ipairs(steps) do stepByKind[step.kind] = step end
	-- The pole: the one the key puts on, else the one in your hands.
	parts.pole.box:SetChecked(keySettings.pole)
	local poleY = y
	place(parts.pole, ROW)
	local poleID = GetInventoryItemID("player", INVSLOT_MAINHAND)
	local poleBonus
	for _, bonus in ipairs(route.bonuses) do
		if bonus.kind == "pole" and bonus.itemID == poleID then poleBonus = bonus end
	end
	if stepByKind.pole then
		parts.poleItem:Set(stepByKind.pole.bonus.itemID, Planner.ItemName(stepByKind.pole.bonus), "In your bags")
	elseif poleBonus then
		parts.poleItem:Set(poleBonus.itemID, Planner.ItemName(poleBonus), "In your hands", "green")
	else
		parts.poleItem:Set(nil, "", "No fishing pole in your bags", "amber")
	end
	parts.poleItem:ClearAllPoints()
	parts.poleItem:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -poleY - 4)
	-- The gear: a row per piece you own.
	parts.gearRow.box:SetChecked(keySettings.gear)
	place(parts.gearRow, ROW)
	local pieces = ownedGear(route)
	for index, piece in ipairs(pieces) do
		local row = gearRow(index)
		row:Show()
		row.itemID = piece.itemID
		row.box:SetChecked(not keySettings.gearOff[piece.itemID])
		row.box:SetEnabled(keySettings.gear and piece.place ~= "in your bank")
		local name = C_Item.GetItemInfo(piece.itemID) or piece.name or ""
		row.item:Set(piece.itemID, name, kindNames[piece.kind] .. ", " .. piece.place, piece.place == "worn" and "green" or "textDim", piece.link)
		row.bonus:SetText("+" .. piece.bonus)
		row:SetAlpha(keySettings.gear and 1 or 0.5)
		place(row, 46, INDENT)
	end
	for index = #pieces + 1, #parts.gear do parts.gear[index]:Hide() end
	parts.noGear:SetShown(#pieces == 0)
	if #pieces == 0 then placeText(parts.noGear, 32, INDENT) end
	-- The lure and the food: the mode, and the item with whether the zone you are in needs it.
	for _, kind in ipairs({ "lure", "food" }) do
		local part = parts[kind]
		local mode = keySettings[kind]
		for index, candidate in ipairs(modes) do
			if candidate == mode then part.segment:Select(index) end
		end
		part.label:ClearAllPoints()
		part.label:SetPoint("TOPLEFT", 0, -y - 16)
		part.segment:ClearAllPoints()
		part.segment:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y - 8)
		y = y + ROW
		local item = stepByKind[kind] and stepByKind[kind].bonus
		if not item then
			local picks = Planner.RoutePlan("self", route.name).bonusPicks or {}
			for _, bonus in ipairs(route.bonuses) do
				if bonus.kind == kind and C_Item.GetItemCount(bonus.itemID) > 0 and (not item or bonus.itemID == picks[kind] or item.itemID ~= picks[kind] and bonus.bonus > item.bonus) then
					item = bonus
				end
			end
		end
		local zone = need.zone ~= "" and need.zone or nil
		local sub, subColor = nil, "textDim"
		if mode == "needed" and zone then
			sub = need[kind] and "Needed in " .. zone or "Not needed in " .. zone
		end
		if item then
			part.item:Set(item.itemID, Planner.ItemName(item), sub or "In your bags", subColor)
		else
			part.item:Set(nil, "", "None in your bags", "amber")
		end
		part.item:ClearAllPoints()
		part.item:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y)
		part.item:SetAlpha(mode == "off" and 0.5 or 1)
		y = y + 48
	end
	-- The sound and the wait.
	y = y + 12
	placeText(parts.soundCaption, 24)
	parts.sound.box:SetChecked(keySettings.sound)
	place(parts.sound, ROW)
	for index, volume in ipairs(Planner.fishingVolumes) do
		local row = parts.volumes[index]
		row:SetValue((keySettings.volumes[volume.cvar] or 0) * 100)
		row:SetAlpha(keySettings.sound and 1 or 0.5)
		row.slider:EnableMouse(keySettings.sound)
		place(row, 36, INDENT)
	end
	y = y + 12
	placeText(parts.afterCaption, 24)
	parts.wait:SetValue(keySettings.waitSeconds)
	place(parts.wait, 36)
	placeText(parts.afterText, 28)
	content:SetWidth(width)
	area:SetContentHeight(y)
end

panel:SetScript("OnShow", function()
	if not parts then build() end
	render()
end)

-- A fight stops the wait for a key, so no key of the fight is caught (called at combat start by FishingKey.lua).
function Planner.StopFishingKeyCapture()
	if not isCapturing then return end
	stopCapture()
	render()
end

function Planner.RegisterFishingKeyPage(parentCategory)
	if not (Settings.RegisterCanvasLayoutSubcategory and parentCategory) then return end
	subcategory = Settings.RegisterCanvasLayoutSubcategory(parentCategory, panel, "Fish key")
end

function Planner.OpenFishingKeyPage()
	if subcategory and not InCombatLockdown() then Settings.OpenToCategory(subcategory:GetID()) end
end
