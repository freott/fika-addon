-- Quick Buy (/fp buy, or its key in Options > Keybindings > Fika): buys one item under a price until you have the
-- number you want. Every press is one step: it searches AH, or buys everything the last search found under the price.
-- AH starts a purchase only inside a press, so a press that finds nothing known searches and the next one buys. The
-- purchase itself is in Auction.lua (Planner.StartPurchase with isQuick).

local _, Planner = ...
local Style = Planner.Style

Planner.quickBuyBinding = "CLICK ForeverPlannerQuickBuyButton:LeftButton"
-- AH allows 100 searches a minute.
local searchGapSeconds = 0.6
-- A search answer older than this is searched again. The server's price still decides, so an old one buys nothing dear.
local freshSeconds = 15
-- The AH watch leaves AH's searches to Quick Buy this long after a press.
local activeSeconds = 10
local maxTarget = 9999
local windowWidth, padding = 400, 16

local window
-- The last search's units under the price, not bought yet: { count, total, at }.
local offer
local searchedAt, pressedAt
-- { text, colorName }: what the last press did.
local status
local refresh

-- { itemID, name, maxPrice (copper each, not included), target, bought, spent }, account wide, so a reload keeps the count.
function Planner.QuickBuySettings()
	ForeverPlannerDB.quickBuy = ForeverPlannerDB.quickBuy or { target = 100, bought = 0, spent = 0 }
	return ForeverPlannerDB.quickBuy
end

-- "1g 20s 75c": prices under a gold differ by coppers, which the planner's "0.05g" does not show.
function Planner.CoinText(copper)
	local amount = math.floor(copper + 0.5)
	local parts = {}
	for _, coin in ipairs({ { math.floor(amount / 10000), "g" }, { math.floor(amount / 100) % 100, "s" }, { amount % 100, "c" } }) do
		if coin[1] > 0 then parts[#parts + 1] = coin[1] .. coin[2] end
	end
	return parts[1] and table.concat(parts, " ") or "0c"
end

-- "5s 40c", "5s40c" or "1g" to copper; nil for anything else. A number alone is no price: "5" could be 5g.
function Planner.ReadCoins(text)
	local rest, copper, lastValue = (text or ""):lower():gsub("%s+", ""), 0, math.huge
	if rest == "" then return nil end
	while rest ~= "" do
		local number, unit, after = rest:match("^(%d+)([gsc])(.*)$")
		local value = unit and ({ g = 10000, s = 100, c = 1 })[unit]
		if not value or value >= lastValue or #number > 6 then return nil end
		copper, lastValue, rest = copper + tonumber(number) * value, value, after
	end
	return copper > 0 and copper or nil
end

-- What to buy from listings sorted cheapest first: only units under maxPrice, at most wanted, and no more than the money pays.
function Planner.QuickBuyOffer(listings, maxPrice, wanted, money)
	local count, total = 0, 0
	for _, listing in ipairs(listings) do
		if listing.price >= maxPrice or count >= wanted then break end
		local taken = math.min(listing.count, wanted - count, math.floor((money - total) / listing.price))
		if taken <= 0 then break end
		count, total = count + taken, total + taken * listing.price
	end
	return count, total
end

local function remaining()
	local settings = Planner.QuickBuySettings()
	return math.max(0, settings.target - settings.bought)
end

local function freshOffer()
	return offer and GetTime() - offer.at <= freshSeconds and offer or nil
end

local function setStatus(text, colorName)
	status = { text = text, colorName = colorName or "textDim" }
	refresh()
end

local function search()
	local now = GetTime()
	if searchedAt and now - searchedAt < searchGapSeconds then return end
	searchedAt = now
	Planner.SearchLowestListings({ Planner.QuickBuySettings().itemID }, true)
end

function Planner.IsQuickBuyActive()
	return pressedAt ~= nil and window ~= nil and window:IsShown() and GetTime() - pressedAt < activeSeconds
end

-- Why a press can do nothing now, or nil. Another purchase of the planner goes first.
local function pressBlocker()
	local settings = Planner.QuickBuySettings()
	if not settings.itemID then return "Pick an item" end
	if not settings.maxPrice then return "Type a price, like 5s 40c" end
	if remaining() == 0 then return "Done" end
	local blocker = Planner.BuyBlocker()
	if blocker then return blocker end
	if not Planner.IsCommodityItem(settings.itemID) then return "Quick Buy buys only items that stack" end
end

-- One press of the button or the key. Only called from a click.
function Planner.QuickBuyPress()
	if InCombatLockdown() then return end
	pressedAt = GetTime()
	local purchase = Planner.Purchase()
	if purchase and purchase.isQuick then
		-- Waiting for AH. The press confirms only when AH did not take the planner's own confirm.
		if purchase.state == "confirm" then Planner.ConfirmPurchase() end
		return
	end
	local blocker = pressBlocker()
	if blocker then
		if blocker ~= "Done" then setStatus(blocker, "amber") end
		return
	end
	local found = freshOffer()
	if not found then
		if not status then setStatus("Searching...") end
		search()
		return
	end
	local settings = Planner.QuickBuySettings()
	offer = nil
	Planner.StartPurchase({ itemID = settings.itemID, name = settings.name, count = found.count, maxTotal = found.total, isQuick = true })
	setStatus("Buying " .. found.count .. "...")
end

----------------------------------------------------------------------------------------------------
-- Answers, called by Auction.lua
----------------------------------------------------------------------------------------------------
function Planner.NoteQuickBuyAnswer(itemID)
	if not (window and window:IsShown()) or InCombatLockdown() then return end
	local settings = Planner.QuickBuySettings()
	local purchase = Planner.Purchase()
	if itemID ~= settings.itemID or not settings.maxPrice or remaining() == 0 or purchase and purchase.isQuick then return end
	local answer = Planner.BuyListings(itemID)
	local listings = answer and answer.listings or {}
	local count, total = Planner.QuickBuyOffer(listings, settings.maxPrice, remaining(), GetMoney())
	offer = count > 0 and { count = count, total = total, at = GetTime() } or nil
	if offer then
		setStatus(count .. " under " .. Planner.CoinText(settings.maxPrice) .. " now", "green")
	elseif not listings[1] then
		setStatus("None at AH")
	elseif listings[1].price < settings.maxPrice then
		setStatus("Not enough gold", "amber")
	else
		setStatus("Lowest now: " .. Planner.CoinText(listings[1].price))
	end
end

function Planner.QuickBuyBought(purchase)
	local settings = Planner.QuickBuySettings()
	if purchase.itemID == settings.itemID then
		settings.bought, settings.spent = settings.bought + purchase.count, settings.spent + purchase.totalPrice
	end
	setStatus("Bought " .. purchase.count .. " for " .. Planner.CoinText(purchase.totalPrice), "green")
	-- The next answer is then ready for the next press.
	if window and window:IsShown() and Planner.isAuctionHouseOpen and not InCombatLockdown() and remaining() > 0 then search() end
end

-- The purchase ended without a buy; nil when AH closed or a fight started.
function Planner.QuickBuyEnded(message)
	offer = nil
	setStatus(message or "Stopped. Nothing was bought.", "amber")
end

function Planner.QuickBuyAuctionChanged()
	offer, searchedAt, status = nil, nil, nil
	refresh()
end

----------------------------------------------------------------------------------------------------
-- Choices
----------------------------------------------------------------------------------------------------
function Planner.SetQuickBuyItem(itemID)
	local settings = Planner.QuickBuySettings()
	local name = C_Item.GetItemInfo(itemID) or Planner.SearchItemName(itemID)
	if not name then Planner.RequestItemData(itemID) end
	if itemID ~= settings.itemID then settings.bought, settings.spent = 0, 0 end
	settings.itemID, settings.name = itemID, name or "item " .. itemID
	offer, status = nil, nil
	refresh()
end

function Planner.SetQuickBuyPrice(text)
	local copper = Planner.ReadCoins(text)
	offer = nil
	if copper then
		Planner.QuickBuySettings().maxPrice, status = copper, nil
		refresh()
	else
		setStatus("Type a price, like 5s 40c", "amber")
	end
end

function Planner.SetQuickBuyTarget(count)
	Planner.QuickBuySettings().target = math.max(1, math.min(maxTarget, count))
	offer, status = nil, nil
	refresh()
end

function Planner.RestartQuickBuy()
	local settings = Planner.QuickBuySettings()
	settings.bought, settings.spent, offer, status = 0, 0, nil, nil
	refresh()
end

----------------------------------------------------------------------------------------------------
-- The window
----------------------------------------------------------------------------------------------------
local function buttonText()
	local settings, purchase, found = Planner.QuickBuySettings(), Planner.Purchase(), freshOffer()
	if settings.itemID and settings.maxPrice and remaining() == 0 then return "Done" end
	if purchase and purchase.isQuick then return "Buying " .. purchase.count end
	if found then return "Buy " .. found.count .. " for " .. Planner.CoinText(found.total) end
	return "Search"
end

local function redraw()
	if not (window and window:IsShown()) then return end
	local settings = Planner.QuickBuySettings()
	window.icon:SetShown(settings.itemID ~= nil)
	if settings.itemID then
		local name, _, quality = C_Item.GetItemInfo(settings.itemID)
		settings.name = name or settings.name
		window.icon:SetIcon(C_Item.GetItemIconByID(settings.itemID), quality)
	end
	if not window.itemBox:HasFocus() then window.itemBox:SetText(settings.name or "") end
	if not window.priceBox:HasFocus() then window.priceBox:SetText(settings.maxPrice and Planner.CoinText(settings.maxPrice) or "") end
	window.target:SetValue(settings.target, 1, maxTarget)
	window.bar:SetProgress(settings.bought / settings.target)
	window.count:SetText(settings.bought .. " of " .. settings.target)
	window.paid:SetText(settings.bought > 0 and ("Paid " .. Planner.CoinText(settings.spent) .. ", "
		.. Planner.CoinText(settings.spent / settings.bought) .. " each") or "")
	window.buyButton:SetLabel(buttonText())
	window.buyButton:SetWidth(windowWidth - 2 * padding)
	window.buyButton:SetEnabled(buttonText() ~= "Done")
	local shown = status
	if not Planner.isAuctionHouseOpen then shown = { text = "Open the Auction House", colorName = "amber" } end
	window.status:SetText(shown and shown.text or "")
	Style.SetTextColor(window.status, shown and shown.colorName or "textDim")
	local key = GetBindingKey(Planner.quickBuyBinding)
	window.key:SetText(key and ("Key: " .. GetBindingText(key)) or "No key yet: Options > Keybindings > Fika")
end
redraw = Planner.Measured("timer:quick buy", redraw)

-- One redraw for a burst of answers, nothing while the window is hidden or in combat.
local isRedrawDue = false
refresh = function()
	if isRedrawDue or not (window and window:IsShown()) or InCombatLockdown() then return end
	isRedrawDue = true
	C_Timer.After(0, function()
		isRedrawDue = false
		redraw()
	end)
end
Planner.RefreshQuickBuy = refresh

-- The item a typed text means: a link or "item:14047", else the first AH item with that name.
local function typedItemID(text)
	local linkedID = tonumber(text:match("item:(%d+)"))
	return linkedID or Planner.SearchAHItems(text, 1).itemIDs[1]
end

local function buildItemBox()
	local box = Style.EditBox(window, "Item: type a name or Shift-click one")
	box:SetPoint("TOPLEFT", padding + 48, -56)
	box:SetPoint("TOPRIGHT", -padding, -56)
	local function pick(text)
		local itemID = typedItemID(text)
		if itemID then
			Planner.SetQuickBuyItem(itemID)
		else
			-- The names are read in the background from the field's first focus on.
			setStatus(Planner.SearchAHItems(text, 1).isReading and "Still reading item names. Try again soon." or "No AH item with that name", "amber")
		end
	end
	function box:Commit()
		local text = strtrim(self:GetText())
		self:ClearFocus()
		if text ~= "" and text ~= Planner.QuickBuySettings().name then pick(text) end
	end
	box:SetScript("OnEnterPressed", box.Commit)
	-- Leaving the field without Enter shows the picked item again.
	box:HookScript("OnEditFocusLost", refresh)
	box:HookScript("OnEditFocusGained", function(self)
		self:HighlightText()
		Planner.PrepareAHItemSearch()
	end)
	local function takeLink(link)
		if box:HasFocus() and type(link) == "string" and link:find("item:%d") then
			box:ClearFocus()
			pick(link)
		end
	end
	if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", takeLink) end
	if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", takeLink) end
	return box
end

local function buildWindow()
	window = Style.Window("ForeverPlannerQuickBuy", "Quick Buy", windowWidth, 330)
	window:Hide()
	window:SetFrameStrata("DIALOG")
	window:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	window.icon = Style.Icon(window, 36)
	window.icon:SetPoint("TOPLEFT", padding, -54)
	window.itemBox = buildItemBox()
	local priceLabel = Style.Text(window, Style.size.body, "textDim")
	priceLabel:SetPoint("TOPLEFT", padding, -111)
	priceLabel:SetText("Under")
	window.priceBox = Style.EditBox(window, "5s 40c")
	window.priceBox:SetPoint("TOPLEFT", padding + 48, -104)
	window.priceBox:SetWidth(120)
	window.priceBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	-- Enter and leaving the field both set it; Escape goes back first, so the same price is set again.
	window.priceBox:HookScript("OnEditFocusLost", function(self) Planner.SetQuickBuyPrice(self:GetText()) end)
	window.priceBox:SetScript("OnEscapePressed", function(self)
		local maxPrice = Planner.QuickBuySettings().maxPrice
		self:SetText(maxPrice and Planner.CoinText(maxPrice) or "")
		self:ClearFocus()
	end)
	window.target = Style.NumberStepper(window, Planner.SetQuickBuyTarget)
	window.target:SetPoint("TOPRIGHT", -padding, -106)
	local targetLabel = Style.Text(window, Style.size.body, "textDim")
	targetLabel:SetPoint("RIGHT", window.target, "LEFT", -10, 0)
	targetLabel:SetText("Total")
	window.bar = Style.Bar(window)
	window.bar:SetPoint("TOPLEFT", padding, -152)
	window.bar:SetPoint("TOPRIGHT", -padding, -152)
	window.count = Style.Text(window, Style.size.body, "text", true)
	window.count:SetPoint("TOPLEFT", padding, -168)
	window.paid = Style.Text(window, Style.size.body, "textDim")
	window.paid:SetPoint("TOPRIGHT", -padding, -168)
	window.buyButton = Style.Button(window, "Search", "primary", function()
		-- A click on a button leaves the focus in a field: what was typed there counts first.
		if window.itemBox:HasFocus() then window.itemBox:Commit() end
		window.priceBox:ClearFocus()
		window.target.value:ClearFocus()
		Planner.QuickBuyPress()
	end)
	window.buyButton:SetPoint("TOPLEFT", padding, -200)
	window.status = Style.Wrap(Style.Text(window, Style.size.body, "textDim"))
	window.status:SetPoint("TOPLEFT", padding, -244)
	window.status:SetPoint("TOPRIGHT", -padding, -244)
	window.key = Style.Text(window, Style.size.caption, "faint")
	window.key:SetPoint("BOTTOMLEFT", padding, 18)
	window.restart = Style.Link(window, "Start over", nil, Planner.RestartQuickBuy)
	window.restart:SetPoint("BOTTOMRIGHT", -padding, 14)
	Style.SetTooltip(window.restart, function() return "Counts from 0 again. The item and the price stay." end)
	window:SetScript("OnShow", redraw)
	window:SetScript("OnHide", function()
		offer, status = nil, nil
		local purchase = Planner.Purchase()
		if purchase and purchase.isQuick then Planner.CancelPurchase() end
	end)
end

function Planner.ShowQuickBuy()
	if InCombatLockdown() then
		Planner.Print("Quick Buy opens after combat.")
		return
	end
	if not window then buildWindow() end
	window:Show()
end

-- The key: the first press opens the window, the next ones are presses of its button. On key down only: one press, one step.
local keyButton = CreateFrame("Button", "ForeverPlannerQuickBuyButton", UIParent)
keyButton:RegisterForClicks("AnyDown")
keyButton:SetScript("OnClick", function()
	if window and window:IsShown() then Planner.QuickBuyPress() else Planner.ShowQuickBuy() end
end)
_G["BINDING_NAME_" .. Planner.quickBuyBinding] = "Quick Buy: search AH, or buy what is under your price"
