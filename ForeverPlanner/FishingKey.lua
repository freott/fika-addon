-- The fishing key (Options > Keybindings > Fika): the Fish button's action without the window. Each press does the
-- next missing step: equip your pole, apply your lure, eat your food (the Fishing bonus card's picks; None skips it),
-- then cast. The step is worked out at the press itself (PreClick), so nothing runs between presses. While the bobber is out the same key reels in. While you fish the sound is set for the splash, and some
-- time after the last cast ends it goes back to what it was.
local _, Planner = ...

Planner.fishingKeyBinding = "CLICK ForeverPlannerFishingButton:LeftButton"
local FISHING_POLE_SUBCLASS = 20 -- Enum.ItemWeaponSubclass.Fishingpole
local FISHING_GLOVES_ENCHANT = 846
-- The gear slots a fishing piece goes in, by its kind in the guide.
local gearSlots = { head = 1, legs = 7, feet = 8 }
local HANDS_SLOT = 10

-- Angleur's soft target values: without them the interact key does not reach the bobber.
Planner.fishingReelCVars = { SoftTargetInteract = "3", SoftTargetInteractRange = "15", SoftTargetInteractRangeIsHard = "0",
	SoftTargetInteractArc = "2" }
-- The sound while fishing: the volume CVars of the key page's sliders, in its order.
Planner.fishingVolumes = { { cvar = "Sound_MasterVolume", label = "Master" }, { cvar = "Sound_SFXVolume", label = "Effects" },
	{ cvar = "Sound_MusicVolume", label = "Music" }, { cvar = "Sound_AmbienceVolume", label = "Ambience" },
	{ cvar = "Sound_DialogVolume", label = "Dialog" } }
local keyDefaults = { pole = true, gear = true, lure = "needed", food = "needed", sound = true, waitSeconds = 10,
	volumes = { Sound_MasterVolume = 1, Sound_SFXVolume = 1, Sound_MusicVolume = 0, Sound_AmbienceVolume = 0, Sound_DialogVolume = 0 } }

-- The key page's choices (account wide), with the defaults filled in.
function Planner.FishingKeySettings()
	ForeverPlannerDB.fishingKey = ForeverPlannerDB.fishingKey or {}
	local keySettings = ForeverPlannerDB.fishingKey
	for name, value in pairs(keyDefaults) do
		if keySettings[name] == nil and type(value) ~= "table" then keySettings[name] = value end
	end
	keySettings.volumes = keySettings.volumes or {}
	for cvar, value in pairs(keyDefaults.volumes) do
		if keySettings.volumes[cvar] == nil then keySettings.volumes[cvar] = value end
	end
	keySettings.gearOff = keySettings.gearOff or {}
	return keySettings
end

-- The CVars set while fishing: the soft target values always, the sound only when the page has it on.
local function fishingCVars()
	local keySettings = Planner.FishingKeySettings()
	local values = {}
	for name, value in pairs(Planner.fishingReelCVars) do values[name] = value end
	if keySettings.sound then
		values.Sound_EnableAllSound, values.Sound_EnableSFX = "1", "1"
		for _, volume in ipairs(Planner.fishingVolumes) do values[volume.cvar] = tostring(keySettings.volumes[volume.cvar] or 0) end
	end
	return values
end

local function fishingSkill()
	local _, _, _, fishingIndex = GetProfessions()
	if not fishingIndex then return 0 end
	local _, _, rank = GetProfessionInfo(fishingIndex)
	return rank or 0
end

function Planner.HasFishingEnchant(link)
	return link ~= nil and tonumber(link:match("item:%-?%d+:(%-?%d+)")) == FISHING_GLOVES_ENCHANT
end

-- Gloves with the Fishing enchant in your bags: their link and item, or nil. Read once per bags version.
local glovesScan = {}
function Planner.FishingGlovesInBags()
	if glovesScan.version ~= Planner.bagsVersion then
		glovesScan = { version = Planner.bagsVersion }
		for bag = 0, NUM_BAG_SLOTS or 4 do
			for slot = 1, C_Container.GetContainerNumSlots(bag) do
				local info = C_Container.GetContainerItemInfo(bag, slot)
				local minLevel = info and select(5, C_Item.GetItemInfo(info.itemID)) or 0
				if not glovesScan.link and info and Planner.HasFishingEnchant(info.hyperlink) and minLevel <= UnitLevel("player") then
					glovesScan.link, glovesScan.itemID = info.hyperlink, info.itemID
				end
			end
		end
	end
	return glovesScan.link, glovesScan.itemID
end

-- The lure on your pole, as a guide bonus, or nil when none is on. Read from the pole's tooltip ("Fishing Lure (+100
-- Fishing Skill)", English client); without it the bonus card's pick, else the last lure the key or the Fish button put on.
function Planner.LureOnPole()
	if Planner.FishingBuffSeconds({ kind = "lure" }) == 0 then return nil end
	local route = Planner.routes.Fishing
	if not route then return nil end
	local amount
	local poleID = GetInventoryItemID("player", INVSLOT_MAINHAND)
	local isPole = false
	for _, bonus in ipairs(route.bonuses) do
		if bonus.kind == "pole" and bonus.itemID == poleID then isPole = true end
	end
	if not isPole and poleID then
		local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(poleID)
		isPole = classID == Enum.ItemClass.Weapon and subclassID == FISHING_POLE_SUBCLASS
	end
	if not isPole then return nil end
	-- Tooltip text can be secret in combat on this client.
	local data = not InCombatLockdown() and C_TooltipInfo and C_TooltipInfo.GetInventoryItem and C_TooltipInfo.GetInventoryItem("player", INVSLOT_MAINHAND)
	for _, line in ipairs(data and data.lines or {}) do
		local text = line.leftText or ""
		if text:find("Lure", 1, true) then amount = amount or tonumber(text:match("%+(%d+)")) end
	end
	local picked = (Planner.RoutePlan("self", route.name).bonusPicks or {}).lure
	local applied = ForeverPlannerDB.fishingLureApplied
	local found
	for _, bonus in ipairs(route.bonuses) do
		if bonus.kind == "lure" then
			if amount and bonus.bonus == amount and (not found or bonus.itemID == picked) then found = bonus end
			if not amount and bonus.itemID == picked then found = bonus end
			if not amount and not found and bonus.itemID == applied then found = bonus end
		end
	end
	if amount and not found then return { kind = "lure", bonus = amount, name = "Lure" } end
	return found
end

-- The 100% skill in the guide where you are, or nil when not known. A spot with an area (Bay of Storms) counts only
-- inside that sub-zone; the rest of its zone uses the zone's own spot.
function Planner.FishingZoneSkill(zone, subZone)
	local route = Planner.routes.Fishing
	local zoneSkill
	for _, spot in ipairs(route and route.steps[1] and route.steps[1].spots or {}) do
		if spot.zone == zone and spot.area == subZone then return spot.skill end
		if spot.zone == zone and not spot.area then zoneSkill = spot.skill end
	end
	return zoneSkill
end

-- Every step the Fish button and the fishing key still have to do before a cast, in order: the pole, each fishing gear
-- piece, the lure and the food. Each { kind, verb, short, text, macro, bonus, slot }. A lure or food "When needed" only
-- while your skill with the steps before it is short of the zone's 100% skill (always where that is not known).
-- Out of combat. Also returns isEating (you eat a fishing food, its Well Fed has not come yet) and need ({ zone,
-- fullSkill, lure, food }: whether a lure and a food are needed in the zone you are in).
function Planner.FishingKitSteps()
	local route = Planner.routes.Fishing
	if not route then return {}, false end
	local keySettings = Planner.FishingKeySettings()
	local savedPicks = Planner.RoutePlan("self", route.name).bonusPicks or {}
	local skill, level = fishingSkill(), UnitLevel("player")
	local function canUse(bonus) return (bonus.fishing or 0) <= skill and (bonus.level or 0) <= level end
	-- The pick when it is in your bags, else the best one there you can use.
	local function inBags(kind)
		local best
		for _, bonus in ipairs(route.bonuses) do
			if bonus.kind == kind and C_Item.GetItemCount(bonus.itemID) > 0 and canUse(bonus) and not (kind ~= "pole" and keySettings.gearOff[bonus.itemID])
				and (bonus.itemID == savedPicks[kind] or not best or best.itemID ~= savedPicks[kind] and bonus.bonus > best.bonus) then
				best = bonus
			end
		end
		return best
	end
	local function wornBonus(kind, slot)
		local itemID = GetInventoryItemID("player", slot)
		for _, bonus in ipairs(route.bonuses) do
			if bonus.kind == kind and bonus.itemID == itemID then return bonus end
		end
	end
	local steps, reach = {}, skill
	local function add(step) steps[#steps + 1] = step end
	-- The pole.
	local mainHandID = GetInventoryItemID("player", INVSLOT_MAINHAND)
	local isPoleOn = false
	if mainHandID then
		local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(mainHandID)
		isPoleOn = classID == Enum.ItemClass.Weapon and subclassID == FISHING_POLE_SUBCLASS
	end
	local wornPole = wornBonus("pole", INVSLOT_MAINHAND)
	isPoleOn = isPoleOn or wornPole ~= nil
	if wornPole then reach = reach + wornPole.bonus end
	if not isPoleOn and keySettings.pole then
		local pole = inBags("pole")
		if pole then
			reach = reach + pole.bonus
			add({ kind = "pole", verb = "Equip", short = "Equip pole", text = "%s is not equipped", macro = "/equip item:" .. pole.itemID, bonus = pole,
				slot = INVSLOT_MAINHAND })
		end
	end
	-- The gear: a piece per slot, the head, legs and feet from the guide, and gloves with the Fishing enchant.
	for _, kind in ipairs({ "head", "legs", "feet" }) do
		local worn = wornBonus(kind, gearSlots[kind])
		if worn then reach = reach + worn.bonus
		elseif keySettings.gear then
			local piece = inBags(kind)
			if piece then
				reach = reach + piece.bonus
				add({ kind = kind, verb = "Equip", short = "Equip gear", text = "%s is not worn", macro = "/equip item:" .. piece.itemID, bonus = piece,
					slot = gearSlots[kind] })
			end
		end
	end
	local glovesBonus = 0
	for _, bonus in ipairs(route.bonuses) do
		if bonus.kind == "gloves" then glovesBonus = bonus.bonus end
	end
	if Planner.HasFishingEnchant(GetInventoryItemLink("player", HANDS_SLOT)) then reach = reach + glovesBonus
	elseif keySettings.gear then
		local link, itemID = Planner.FishingGlovesInBags()
		if link and not keySettings.gearOff[itemID] then
			reach = reach + glovesBonus
			add({ kind = "gloves", verb = "Equip", short = "Equip gear", text = "%s is not worn", macro = "/equip " .. link,
				bonus = { kind = "gloves", itemID = itemID, bonus = glovesBonus, name = link:match("%[(.-)%]") or "Gloves" }, slot = HANDS_SLOT })
		end
	end
	-- The lure and the food: on, or wanted.
	local zone = GetRealZoneText()
	local fullSkill = Planner.FishingZoneSkill(zone, GetSubZoneText())
	-- For the key page: is each wanted now, from your skill with the steps before it.
	local need = { zone = zone, fullSkill = fullSkill }
	local function isWanted(mode)
		if mode == "always" then return true end
		return mode == "needed" and (not fullSkill or reach < fullSkill)
	end
	need.lure = isWanted("needed")
	local isLureOn = isPoleOn and Planner.FishingBuffSeconds({ kind = "lure" }) > 0
	local lure = inBags("lure")
	if isLureOn then
		local onPole = Planner.LureOnPole()
		if onPole then reach = reach + onPole.bonus end
	elseif lure and isWanted(keySettings.lure) then
		-- Before the pole is on the lure waits for it, but the food already counts on it.
		if isPoleOn then
			add({ kind = "lure", verb = "Apply", short = "Apply lure", text = "%s is not on your pole", macro = "/use item:" .. lure.itemID .. "\n/use " .. INVSLOT_MAINHAND,
				bonus = lure })
		end
		reach = reach + lure.bonus
	end
	-- A food is on while you eat it or its Well Fed is on.
	local isFoodOn, isEating = false, false
	for _, bonus in ipairs(route.bonuses) do
		if bonus.kind == "food" then
			local _, eatSpellID = C_Item.GetItemSpell(bonus.itemID)
			if eatSpellID and C_UnitAuras.GetPlayerAuraBySpellID(eatSpellID) then isEating = true
			elseif Planner.FishingBuffSeconds(bonus) > 0 then isFoodOn = true end
		end
	end
	need.food = isWanted("needed")
	local food = not isFoodOn and not isEating and inBags("food")
	if food and isWanted(keySettings.food) then
		add({ kind = "food", verb = "Eat", short = "Eat food", text = "%s buff is not on you", macro = "/use item:" .. food.itemID, bonus = food })
	end
	return steps, isEating and not isFoodOn, need
end

-- The key's next step: { verb, bonus, macro }, or nil to cast. While you eat before Well Fed comes (10 s) an empty
-- macro, so no press stands you up and wastes the food.
function Planner.FishingKeyStep()
	local steps, isEating = Planner.FishingKitSteps()
	if isEating then return { verb = "Wait", macro = "" } end
	return steps[1]
end

----------------------------------------------------------------------------------------------------
-- The key's button, its reel binding and the fishing sound
----------------------------------------------------------------------------------------------------
-- Shown but invisible and off screen: a hidden secure button does nothing on its key.
local button = CreateFrame("Button", "ForeverPlannerFishingButton", UIParent, "SecureActionButtonTemplate")
button:RegisterForClicks("AnyUp", "AnyDown")
button:SetAttribute("useOnKeyDown", true)
button:SetAttribute("type", "macro")
button:SetSize(1, 1)
button:SetAlpha(0)
button:SetPoint("TOPRIGHT", UIParent, "TOPLEFT", -10, 0)
_G["BINDING_NAME_" .. Planner.fishingKeyBinding] = "Fish: pole, gear, lure, food, cast, reel in"

local keyFrame = CreateFrame("Frame")
local keyEvents = { "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP" }
local keys = {}
local isBindingsAfterCombat = false
local isReelWanted, isReelBound, isReelTimerPending = false, false, false
local isChanneling, idleTimer = false, nil

local updateEvents

-- Before the key or the Fish button puts on a pole or a gear piece, what that slot holds is noted with what goes on
-- (a pole also empties the off hand). A click's edges and a failed /equip leave only a note: the next cast keeps it
-- (`fishingGearBefore`, once until it comes back) only where the slot now holds the fishing item, so the wait after the
-- last cast can put the old one back.
local pendingSwaps = {}
function Planner.NoteFishingSwap(step)
	if step and step.kind == "lure" then ForeverPlannerDB.fishingLureApplied = step.bonus.itemID end
	if not (step and step.slot) or InCombatLockdown() then return end
	local function note(slot, fishingItemID)
		local link = GetInventoryItemLink("player", slot)
		if link then pendingSwaps[slot] = { link = link, fishing = fishingItemID } end
	end
	note(step.slot, step.bonus.itemID)
	if step.slot == INVSLOT_MAINHAND then note(INVSLOT_OFFHAND, 0) end
	updateEvents()
end

local function keepSwaps()
	if not next(pendingSwaps) then return end
	local before = ForeverPlannerDB.fishingGearBefore or {}
	for slot, entry in pairs(pendingSwaps) do
		local itemID = GetInventoryItemID("player", slot)
		if not before[slot] and (itemID == entry.fishing or entry.fishing == 0 and not itemID) then before[slot] = entry end
	end
	pendingSwaps = {}
	ForeverPlannerDB.fishingGearBefore = next(before) and before or nil
end

-- At the press, out of combat: the next step's macro. It runs on key down; the release only sets the macro again.
button:SetScript("PreClick", function(self, _, isDown)
	if InCombatLockdown() then return end
	local step = Planner.FishingKeyStep()
	if isDown then Planner.NoteFishingSwap(step) end
	self:SetAttribute("macrotext", step and step.macro or "/cast " .. (PROFESSIONS_FISHING or "Fishing"))
end)

-- The key bound to the fishing key, for the Fish button's tooltip, or nil.
function Planner.FishingKeyText()
	local key = GetBindingKey(Planner.fishingKeyBinding)
	return key and GetBindingText(key) or nil
end

-- IsKeyDown takes the key without its modifiers: "SHIFT-F" is held when F is.
local function baseKey(key)
	local base = key
	repeat
		local before = base
		base = base:gsub("^ALT%-", ""):gsub("^CTRL%-", ""):gsub("^SHIFT%-", ""):gsub("^META%-", "")
	until base == before
	return base
end

-- While the bobber is out the key's binding is the interact key, which reels in. The binding never changes while the
-- key is held (Angleur's rule: a change under a held key fires the new binding on release), so it waits for release.
local function applyReelBinding()
	isReelTimerPending = false
	if InCombatLockdown() or isReelWanted == isReelBound then return end
	for _, key in ipairs(keys) do
		if IsKeyDown(baseKey(key)) then
			isReelTimerPending = true
			C_Timer.After(0.1, applyReelBinding)
			return
		end
	end
	ClearOverrideBindings(keyFrame)
	if isReelWanted then
		for _, key in ipairs(keys) do SetOverrideBinding(keyFrame, true, key, "INTERACTMOUSEOVER") end
	end
	isReelBound = isReelWanted
end

local function setReelWanted(isWanted)
	isReelWanted = isWanted
	if not isReelTimerPending then applyReelBinding() end
end

-- The values from before fishing are saved, so a reload while fishing still puts them back (saved data is written at
-- logout and reload, not at a crash). Angleur sets its own fishing values at the same cast, first: where it holds one,
-- your value is the one Angleur keeps, else we would save and later put back Angleur's fishing value.
local function startFishingCVars()
	if ForeverPlannerDB.fishingCVarsBefore then return end
	local before = {}
	for name, value in pairs(fishingCVars()) do
		local angleurCVar = type(Angleur_TempCVars) == "table" and Angleur_TempCVars[name]
		before[name] = angleurCVar and angleurCVar.active and angleurCVar.cached or C_CVar.GetCVar(name)
		C_CVar.SetCVar(name, value)
	end
	ForeverPlannerDB.fishingCVarsBefore = before
end

-- A change on the key page while fishing: the sound follows it now. Turned off, your own sound comes back.
function Planner.ApplyFishingSound()
	local before = ForeverPlannerDB.fishingCVarsBefore
	if not before then return end
	local values = fishingCVars()
	for name, value in pairs(before) do
		if name:find("^Sound_") and not values[name] then
			C_CVar.SetCVar(name, value)
			before[name] = nil
		end
	end
	for name, value in pairs(values) do
		if before[name] == nil then before[name] = C_CVar.GetCVar(name) end
		C_CVar.SetCVar(name, value)
	end
end

-- Fishing ends: your sound and soft target values come back, and each slot the key or the Fish button changed gets its
-- item back while it still holds the fishing one (a piece you changed yourself stays). In combat only the sound comes
-- back (sound CVars are not locked in combat); the rest waits for combat end (isRestoreDue), so nothing is missed.
local isRestoreDue = false
function Planner.RestoreFishingCVars()
	if idleTimer then idleTimer:Cancel() end
	idleTimer = nil
	if not ForeverPlannerDB then return end
	local isInCombat = InCombatLockdown()
	local before = ForeverPlannerDB.fishingCVarsBefore
	if before then
		for name, value in pairs(before) do
			if not isInCombat or name:find("^Sound_") then
				C_CVar.SetCVar(name, value)
				before[name] = nil
			end
		end
		if not next(before) then ForeverPlannerDB.fishingCVarsBefore = nil end
	end
	isRestoreDue = isInCombat and (ForeverPlannerDB.fishingCVarsBefore ~= nil or ForeverPlannerDB.fishingGearBefore ~= nil)
	local gearBefore = ForeverPlannerDB.fishingGearBefore
	if gearBefore and not isInCombat then
		for _, slot in ipairs({ INVSLOT_MAINHAND, INVSLOT_OFFHAND, 1, 7, 8, 10 }) do
			local entry = gearBefore[slot]
			local itemID = GetInventoryItemID("player", slot)
			if entry and (itemID == entry.fishing or entry.fishing == 0 and not itemID) then C_Item.EquipItemByName(entry.link, slot) end
		end
		ForeverPlannerDB.fishingGearBefore = nil
		updateEvents()
	end
end

local function startIdleTimer()
	if idleTimer then idleTimer:Cancel() end
	local isHeld = ForeverPlannerDB.fishingCVarsBefore or ForeverPlannerDB.fishingGearBefore
	idleTimer = isHeld and C_Timer.NewTimer(Planner.FishingKeySettings().waitSeconds, function()
		idleTimer = nil
		Planner.RestoreFishingCVars()
	end) or nil
end

-- The cast events listen only while a key is bound, or gear waits to come back. Override bindings fire UPDATE_BINDINGS
-- too, so only a change of the keys themselves does anything.
updateEvents = function()
	local isListening = #keys > 0 or next(pendingSwaps) ~= nil or ForeverPlannerDB and ForeverPlannerDB.fishingGearBefore ~= nil
	for _, eventName in ipairs(keyEvents) do
		if isListening then keyFrame:RegisterUnitEvent(eventName, "player") else keyFrame:UnregisterEvent(eventName) end
	end
end

local function updateKeys()
	local newKeys = { GetBindingKey(Planner.fishingKeyBinding) }
	if table.concat(newKeys, " ") == table.concat(keys, " ") then return end
	keys = newKeys
	updateEvents()
	ClearOverrideBindings(keyFrame)
	isReelBound, isReelWanted = false, false
	-- Unbound mid-cast: the channel's end is not heard, so fishing ends here.
	if #keys == 0 and isChanneling and not ForeverPlannerDB.fishingGearBefore then
		isChanneling = false
		Planner.RestoreFishingCVars()
	end
end

local function isFishingSpell(spellID)
	return spellID ~= nil and C_Spell.GetSpellName(spellID) == (PROFESSIONS_FISHING or "Fishing")
end

keyFrame:RegisterEvent("PLAYER_LOGIN")
keyFrame:RegisterEvent("PLAYER_LOGOUT")
keyFrame:RegisterEvent("UPDATE_BINDINGS")
keyFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
keyFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
keyFrame:SetScript("OnEvent", function(_, event, unit, ...)
	if event == "PLAYER_LOGOUT" then
		Planner.RestoreFishingCVars()
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- The last moment secure changes are allowed: no reel binding, and a press in combat does nothing.
		ClearOverrideBindings(keyFrame)
		isReelBound = false
		button:SetAttribute("macrotext", "")
		Planner.StopFishingKeyCapture()
	elseif event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
		local _, spellID = ...
		if not isFishingSpell(spellID) then return end
		isChanneling = event == "UNIT_SPELLCAST_CHANNEL_START"
		-- In combat only the state is noted; combat end binds and starts the wait.
		if InCombatLockdown() then return end
		if isChanneling then
			if idleTimer then idleTimer:Cancel() end
			idleTimer = nil
			keepSwaps()
			-- The sound and soft target are the key's: the Fish button alone leaves them.
			if #keys > 0 then startFishingCVars() end
		else
			startIdleTimer()
		end
		if #keys > 0 then setReelWanted(isChanneling) end
	elseif InCombatLockdown() then
		if event == "UPDATE_BINDINGS" then isBindingsAfterCombat = true end
	elseif event == "PLAYER_LOGIN" then
		Planner.RestoreFishingCVars()
		updateKeys()
		-- The food's eating spell must be loaded for the eating check at the first press.
		for _, bonus in ipairs(Planner.routes.Fishing and Planner.routes.Fishing.bonuses or {}) do
			if bonus.kind == "food" then C_Item.RequestLoadItemDataByID(bonus.itemID) end
		end
	elseif event == "UPDATE_BINDINGS" then
		updateKeys()
		Planner.DefaultSellingKey()
	elseif event == "PLAYER_REGEN_ENABLED" then
		if isBindingsAfterCombat then
			isBindingsAfterCombat = false
			updateKeys()
			Planner.DefaultSellingKey()
		end
		if #keys > 0 then setReelWanted(isChanneling) end
		-- The wait ended in the fight: the rest comes back now. A cast that ended in the fight starts the wait.
		if isRestoreDue and not isChanneling then Planner.RestoreFishingCVars()
		elseif not isChanneling and not idleTimer then startIdleTimer() end
	end
end)
