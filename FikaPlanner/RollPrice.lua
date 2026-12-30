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

local function placeTag(tag, host, artOverhang)
	tag:SetScale(Style.NoticeScale() * UIParent:GetEffectiveScale() / host:GetEffectiveScale())
	local left = host:GetLeft()
	local isRight = left ~= nil and left * host:GetEffectiveScale() < tagRoom * tag:GetEffectiveScale()
	local offset = artOverhang * host:GetEffectiveScale() / tag:GetEffectiveScale()
	tag:ClearAllPoints()
	if isRight then tag:SetPoint("LEFT", host, "RIGHT", offset + rightGap, 0) else tag:SetPoint("RIGHT", host, "LEFT", -offset, 0) end
	tag.sides.left:SetShown(not isRight)
	tag.sides.right:SetShown(isRight)
	tag:SetWidth(Style.EvenWidth(tag.label:GetStringWidth() + 2 * tagPadding))
end

-- A random-suffix copy's price: from the newer of its last search and the last full scan, else from the other one.
local function suffixPrice(itemLink, itemID)
	local searched, scanned = Planner.SuffixAuctionPrice(itemID, Planner.LinkName(itemLink)), Planner.ScannedSuffixPrice(itemLink, itemID)
	if searched and scanned then return (Planner.CheckedPriceTime(itemID) or 0) >= Planner.GearScan().time and searched or scanned end
	return searched or scanned
end

-- What the roll's stack brings at AH, or nil when it is under the player's limits or has no price.
local function worthAtAuction(itemLink, count)
	local settings = FikaPlannerDB.settings
	local itemID = C_Item.GetItemInfoInstant(itemLink)
	-- The load callback also comes for a load that failed.
	if not itemID or not C_Item.GetItemInfo(itemID) then return nil end
	local price
	if Planner.IsSuffixLink(itemLink, itemID) then price = suffixPrice(itemLink, itemID) else price = Planner.NamedGearPrice(itemID) end
	if not price or price * count < settings.rollMinPrice then return nil end
	if price < Planner.VendorSellPrice(itemID) * settings.rollVendorRatio then return nil end
	return price * count
end

-- host: the frame that shows the roll. It is used again for later rolls, so its tag always starts hidden.
local function markRoll(host, rollID, artOverhang)
	rollIDByHost[host] = rollID
	if tagByHost[host] then tagByHost[host]:Hide() end
	if not FikaPlannerDB.settings.showRollPrices then return end
	local _, _, count, _, isBindOnPickup = GetLootRollItemInfo(rollID)
	local itemLink = GetLootRollItemLink(rollID)
	if not itemLink or isBindOnPickup then return end
	-- At once for a loaded item. Without its data the vendor price and a random suffix are not known.
	Item:CreateFromItemLink(itemLink):ContinueOnItemLoad(function()
		if rollIDByHost[host] ~= rollID or not host:IsShown() then return end
		local worth = worthAtAuction(itemLink, math.max(1, count or 1))
		if not worth then return end
		local tag = tagByHost[host] or createTag(host)
		tagByHost[host] = tag
		tag.label:SetText("AH " .. Style.GoldText(worth, "plain"))
		placeTag(tag, host, artOverhang)
		tag:Show()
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
	if not EllesmereUILootRolls or not FikaPlannerDB.settings.showRollPrices then return end
	newRollIDs[rollID] = true
	if isMarkDue then return end
	isMarkDue = true
	-- A frame later: the list may hear the event after this one.
	C_Timer.After(0, markEllesmereRows)
end))
