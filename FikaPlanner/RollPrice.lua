-- A gold "AH 4.20g" tag on a loot roll whose item is worth a lot at AH, and one sound. It runs in combat too.

local _, Planner = ...
local Style = Planner.Style

local tagHeight, tagPadding = 24, 8
-- The room a tag needs left of the roll, the same for every tag, so a list never has tags on both sides.
local tagRoom = 110
-- On the right the roll buttons are at the edge: the tag keeps off them.
local rightGap = 6
-- The art of Blizzard's popup is this much wider than its frame at each side (GroupLootFrame.xml, Border).
local blizzardArtOverhang = 4
local soundGapSeconds = 3
local lastSoundAt = -math.huge
local tagByHost, rollIDByHost = {}, {}

local function createTag(host)
	local tag = CreateFrame("Frame", nil, host)
	tag:SetHeight(tagHeight)
	-- Left of the roll it is docked: its edge there is square. Right of it, it stands free.
	tag.sides = {}
	for _, side in ipairs({ "left", "right" }) do
		local outline = CreateFrame("Frame", nil, tag)
		outline:SetAllPoints()
		Style.RoundedFill(outline, Style.radius.control, "BACKGROUND", false, side == "left"):SetColor("ink", 1)
		local fill = CreateFrame("Frame", nil, outline)
		fill:SetPoint("TOPLEFT", 1, -1)
		fill:SetPoint("BOTTOMRIGHT", -1, 1)
		Style.RoundedFill(fill, Style.radius.control, "BACKGROUND", false, side == "left"):SetColor("gold", 1)
		tag.sides[side] = outline
	end
	local textLayer = CreateFrame("Frame", nil, tag)
	textLayer:SetAllPoints()
	-- Over the outline and the fill in it.
	textLayer:SetFrameLevel(tag:GetFrameLevel() + 3)
	tag.label = Style.PillLabel(textLayer, Style.size.body, "ink", true)
	tag.label:SetPoint("CENTER")
	return tag
end

-- The client can hide a frame's place from addons, in a fight too; math on such a value stops the code. The tag then goes
-- left, and a text it cannot measure gets room for "AH 1234.56g".
local unknownTextWidth = 96
local function placeTag(tag, host, artOverhang)
	tag:ClearAllPoints()
	local textWidth = tag.label:GetStringWidth()
	if Fika.IsSecret(textWidth) then textWidth = unknownTextWidth end
	tag:SetScale(Style.NoticeScale() * UIParent:GetEffectiveScale() / host:GetEffectiveScale())
	local left = host:GetLeft()
	local isRight = not Fika.IsSecret(left) and left ~= nil and left * host:GetEffectiveScale() < tagRoom * tag:GetEffectiveScale()
	local offset = artOverhang * host:GetEffectiveScale() / tag:GetEffectiveScale()
	if isRight then tag:SetPoint("LEFT", host, "RIGHT", offset + rightGap, 0) else tag:SetPoint("RIGHT", host, "LEFT", -offset, 0) end
	tag.sides.left:SetShown(not isRight)
	tag.sides.right:SetShown(isRight)
	tag:SetWidth(Style.EvenWidth(textWidth + 2 * tagPadding))
end

-- A random-suffix copy's price: from the newer of its last search and the last full scan, else from the other one.
local function suffixPrice(itemLink, itemID)
	local searched, scanned = Planner.SuffixAuctionPrice(itemID, Planner.LinkName(itemLink)), Planner.ScannedSuffixPrice(itemLink, itemID)
	if searched and scanned then return (Planner.CheckedPriceTime(itemID) or 0) >= Planner.GearScan().time and searched or scanned end
	return searched or scanned
end

-- The last rolls, for /fp rolls: { time, link, count, result (why it has a tag or not), price, vendorPrice, window }.
local keptRolls = 30
-- This session's entry of each roll, and when it came: another roll can get the same id later.
local entryByRollID, entryTimes = {}, {}
local function rollEntry(rollID, isNew)
	local entry = entryByRollID[rollID]
	-- The popup opens before or after this addon hears of the roll, in the same frame.
	if entry and entry.link == GetLootRollItemLink(rollID) and not (isNew and entryTimes[rollID] ~= GetTime()) then return entry end
	local rolls = FikaPlannerDB.rollLog or {}
	FikaPlannerDB.rollLog = rolls
	local _, _, count = GetLootRollItemInfo(rollID)
	entry = { time = time(), link = GetLootRollItemLink(rollID), count = count, result = "no roll window found" }
	rolls[#rolls + 1] = entry
	while #rolls > keptRolls do table.remove(rolls, 1) end
	entryByRollID[rollID], entryTimes[rollID] = entry, GetTime()
	return entry
end

-- What the roll's stack brings at AH, or nil when it is under the player's limits or has no price. Notes why in entry.
local function worthAtAuction(itemLink, count, entry)
	local settings = FikaPlannerDB.settings
	local itemID = C_Item.GetItemInfoInstant(itemLink)
	-- The load callback also comes for a load that failed.
	if not itemID or not C_Item.GetItemInfo(itemID) then
		entry.result = "item data did not load"
		return nil
	end
	local price
	if Planner.IsSuffixLink(itemLink, itemID) then price = suffixPrice(itemLink, itemID) else price = Planner.NamedGearPrice(itemID) end
	entry.price, entry.vendorPrice = price, Planner.VendorSellPrice(itemID)
	if not price then
		entry.result = not Planner.IsSuffixLink(itemLink, itemID) and "no AH price"
			or Planner.GearScan() and "no AH price for this suffix" or "random suffix, and no full AH scan in the last 3 days"
	elseif price * count < settings.rollMinPrice then
		entry.result = "worth too little"
	elseif price < entry.vendorPrice * settings.rollVendorRatio then
		entry.result = "too close to the vendor price"
	else
		entry.result = "the tag could not be drawn"
		return price * count
	end
	return nil
end

-- host: the frame that shows the roll. It is used again for later rolls, so its tag always starts hidden.
local function markRoll(host, rollID, artOverhang)
	rollIDByHost[host] = rollID
	if tagByHost[host] then tagByHost[host]:Hide() end
	local entry = rollEntry(rollID)
	entry.window = artOverhang > 0 and "game" or "EllesmereUI"
	if not FikaPlannerDB.settings.showRollPrices then
		entry.result = "turned off"
		return
	end
	local _, _, count, _, isBindOnPickup = GetLootRollItemInfo(rollID)
	local itemLink = GetLootRollItemLink(rollID)
	if not itemLink or isBindOnPickup then
		entry.result = itemLink and "binds on pickup" or "no item link"
		return
	end
	entry.result = "item data did not load"
	-- At once for a loaded item. Without its data the vendor price and a random suffix are not known.
	Item:CreateFromItemLink(itemLink):ContinueOnItemLoad(function()
		if rollIDByHost[host] ~= rollID or not host:IsShown() then
			entry.result = "closed before the item data came"
			return
		end
		local worth = worthAtAuction(itemLink, math.max(1, count or 1), entry)
		if not worth then return end
		local tag = tagByHost[host] or createTag(host)
		tagByHost[host] = tag
		tag.label:SetText("AH " .. Style.GoldText(worth, "plain"))
		placeTag(tag, host, artOverhang)
		tag:Show()
		entry.result = "tag shown"
		local now = GetTime()
		if now - lastSoundAt < soundGapSeconds then return end
		lastSoundAt = now
		PlaySound(SOUNDKIT.MAP_PING or 3175)
	end)
end

-- Runs for each popup that opens, also one that waited for a free popup. An OnShow hook would taint the popups' layout.
if GroupLootContainer_OpenNewFrame then
	hooksecurefunc("GroupLootContainer_OpenNewFrame", Planner.Measured("hook:roll-popup", function(rollID)
		for index = 1, 4 do
			local popup = _G["GroupLootFrame" .. index]
			if popup and popup:IsShown() and popup.rollID == rollID then markRoll(popup, rollID, blizzardArtOverhang) end
		end
	end))
end

-- EllesmereUI's Loot Rolls list replaces those popups. Its rows are nameless children of EllesmereUILootRolls with data.rollID.
local newRollIDs, isMarkDue = {}, false
local markEllesmereRows = Planner.Measured("timer:roll-rows", function()
	isMarkDue = false
	local rollIDs = newRollIDs
	newRollIDs = {}
	for _, row in ipairs({ EllesmereUILootRolls:GetChildren() }) do
		local rollID = row:IsShown() and type(row.data) == "table" and row.data.rollID
		if rollID and rollIDs[rollID] then
			markRoll(row, rollID, 0)
			-- The list shows a used row again a frame before it is marked. Never a script on Blizzard's popups (taint).
			local tag = tagByHost[row]
			if tag and not tag:GetScript("OnHide") then
				tag:SetScript("OnHide", function() if not row:IsShown() then tag:Hide() end end)
			end
		end
	end
end)
local rollFrame = CreateFrame("Frame")
rollFrame:RegisterEvent("START_LOOT_ROLL")
rollFrame:SetScript("OnEvent", Planner.MeasuredEvents(function(_, _, rollID)
	rollEntry(rollID, true)
	if not EllesmereUILootRolls then return end
	newRollIDs[rollID] = true
	if isMarkDue then return end
	isMarkDue = true
	-- A frame later: the list may hear the event after this one.
	C_Timer.After(0, markEllesmereRows)
end))

-- /fp rolls: each of the last rolls with its price and why it got a tag or not, newest last. Returns what the AI chat needs.
function Planner.RollReport()
	local settings, rolls, scan = FikaPlannerDB.settings, FikaPlannerDB.rollLog or {}, Planner.GearScan()
	if not rolls[1] then Planner.Print("no loot rolls seen yet.") end
	for index = math.max(1, #rolls - 9), #rolls do
		local roll = rolls[index]
		local stack = (roll.count or 1) > 1 and " x" .. roll.count or ""
		local price = roll.price and ", AH " .. Style.GoldText(roll.price * math.max(1, roll.count or 1)) or ""
		Planner.Print(date("%d %b %H:%M ", roll.time) .. (roll.link or "?") .. stack .. price .. ": " .. roll.result)
	end
	return { version = Planner.addonVersion, isOn = settings.showRollPrices, minPrice = settings.rollMinPrice,
		vendorRatio = settings.rollVendorRatio, hasGamePopups = GroupLootContainer_OpenNewFrame ~= nil, hasEllesmereList = EllesmereUILootRolls ~= nil,
		gearScanTime = scan and scan.time, auctionatorScanTime = Planner.AuctionatorScanTime(), now = time(), rolls = rolls }
end
