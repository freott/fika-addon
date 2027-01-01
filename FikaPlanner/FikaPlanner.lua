-- Fika Planner: profession routes, a gear plan and a consumables plan in one window (/fp), with Auction House
-- searches through Auctionator, plus the export tools (/fe) and macro find and replace. Every file adds to Planner.

local addonName, Planner = ...

Planner.addonName = addonName
Planner.addonVersion = C_AddOns.GetAddOnMetadata(addonName, "Version")
Planner.routes = {}
Planner.recipes = {}
-- Each secure item button and the button it lies over. A secure child makes its window protected, and the game
-- blocks closing a protected frame in combat: combat start moves them to UIParent, combat end puts them back.
Planner.secureButtons = {}

function Planner.Print(message)
	print("|cffd4b06bFika Planner|r: " .. message)
end

-- "today", "yesterday" or "3 days ago" for a saved UTC time like "YYYY-MM-DDThh:mm:ssZ".
function Planner.DaysAgoText(isoTime)
	local year, month, day = isoTime:match("^(%d+)-(%d+)-(%d+)")
	local savedDay = time({ year = tonumber(year), month = tonumber(month), day = tonumber(day), hour = 12 })
	local now = date("!*t")
	local days = math.floor((time({ year = now.year, month = now.month, day = now.day, hour = 12 }) - savedDay) / 86400 + 0.5)
	if days <= 0 then return "today" end
	return days == 1 and "yesterday" or days .. " days ago"
end

-- "just now", "5 minutes ago", "2 hours ago", then days, for a saved UTC time like "YYYY-MM-DDThh:mm:ssZ".
function Planner.SavedAgoText(isoTime)
	local year, month, day, hour, minute, second = isoTime:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
	-- Both times read as local time the same way, so the difference is exact.
	local savedTime = time({ year = tonumber(year), month = tonumber(month), day = tonumber(day), hour = tonumber(hour),
		min = tonumber(minute), sec = tonumber(second), isdst = false })
	local minutes = math.floor((time(date("!*t")) - savedTime) / 60)
	if minutes < 1 then return "just now" end
	if minutes < 60 then return minutes == 1 and "1 minute ago" or minutes .. " minutes ago" end
	local hours = math.floor(minutes / 60)
	if hours < 24 then return hours == 1 and "1 hour ago" or hours .. " hours ago" end
	return Planner.DaysAgoText(isoTime)
end

-- auctionSales*: crafts of one recipe sold at AH by default, -1 for All. minSkillUpChance: the path skips a recipe at a
-- point where one craft gives a point less often than this. auctionMarginOverVendor: how much more than a vendor the AH
-- must pay after the cut. neverListedMarkup: the guess for a craft never listed at AH, as a markup on its reagents.
-- maxCraftCost: the path skips a recipe whose reagents cost more a craft (copper), unless no recipe costs less; -1 no limit. includeLimitedPatterns, includeDropPatterns: the path may plan a bop pattern
-- from a vendor with a stock limit, or from a drop or quest. onlyCityTrainers: only trainers and vendors in Horde capitals.
-- skipPriceSpikes: the path skips a recipe with a price spike (an AH reagent or AH sale), unless no other recipe is left.
-- rollMinPrice (copper), rollVendorRatio: what a loot roll must be worth at AH, and against a vendor, to get its tag.
-- warcraftLogsZone: the raid a copied Warcraft Logs link opens on, 0 for the site's own pick.
-- buysSpareReagents: the Skill up shopping list buys reagents that last to each step's end Planner.spareReagentChance of the time.
Planner.settingDefaults = { windowScale = 1, isMinimapButtonHidden = false, opensByItself = true, openWithProfessionWindow = true,
	openWithAuctionHouse = true, openWithVendor = true, openWithTrainer = true, openWhileFishing = true,
	auctionSalesGear = 5, auctionSalesStackable = 20, sellingOverrideEach = 2, sellingOverrideStackable = 20, minSkillUpChance = 0.33, auctionMarginOverVendor = 0.15, neverListedMarkup = 0.5,
	maxCraftCost = 100000, buysSpareReagents = true, includeLimitedPatterns = false, includeDropPatterns = false, onlyCityTrainers = false,
	skipPriceSpikes = false, sellingPostDuration = 1, isAuctionChecksOff = false,
	showPeopleInTooltips = true, showDisenchantInTooltips = true, tooltipTextSize = 14, warcraftLogsZone = 0,
	showRollPrices = true, rollMinPrice = 10000, rollVendorRatio = 2 }
-- A fixed share, not a slider: a slider for it could not be explained.
Planner.spareReagentChance = 0.9

-- The addon was once called Forever Export: update-addon.ps1 copies that saved file to ForeverPlanner.lua.
local function loadSavedData()
	FikaPlannerDB = Fika.TakeOverOldData(FikaPlannerDB, "ForeverPlanner", { "ForeverPlannerDB", "ForeverExportDB" })
	FikaPlannerDB.characters = FikaPlannerDB.characters or {}
	FikaPlannerDB.vendorsByItem = FikaPlannerDB.vendorsByItem or {}
	-- What each opened vendor really sells of the route reagents: "Kyrai, Orgrimmar" to a set of item ids.
	FikaPlannerDB.vendorItemsByPlace = FikaPlannerDB.vendorItemsByPlace or {}
	-- The stock each opened vendor showed for a pattern: item id to vendor name to a count, -1 for no limit. It wins over the data.
	FikaPlannerDB.patternStockByItem = FikaPlannerDB.patternStockByItem or {}
	FikaPlannerDB.patternStock = nil
	-- Recipes the player blocked: no route on any character uses them. Spell id to true.
	FikaPlannerDB.blockedRecipes = FikaPlannerDB.blockedRecipes or {}
	-- The player's own AH count per recipe, for all characters: spell id to crafts, -1 for All.
	FikaPlannerDB.auctionSalesByRecipe = FikaPlannerDB.auctionSalesByRecipe or {}
	-- Recipe reagents read in the profession window (GameReagents.lua): spell id to "itemID:count,...".
	FikaPlannerDB.gameReagents = FikaPlannerDB.gameReagents or {}
	FikaPlannerDB.gameCraftCounts = FikaPlannerDB.gameCraftCounts or {}
	FikaPlannerDB.tooltipRecipes = FikaPlannerDB.tooltipRecipes or {}
	-- The craft history (History.lua).
	local craftHistory = FikaPlannerDB.craftHistory or { version = 0, characters = {}, crafts = {}, outs = {}, learned = {}, bought = {}, posted = {} }
	FikaPlannerDB.craftHistory = craftHistory
	craftHistory.catches, craftHistory.zones = craftHistory.catches or {}, craftHistory.zones or {}
	-- Fishing sessions start from the catches saved before them, with no cast counts.
	craftHistory.sessions = craftHistory.sessions or Planner.SessionsFromCatches(craftHistory)
	-- Old saves hold crafting runs (Lock in): each run's crafts spread over its range at its cost, its sales and training.
	for guid, runsByRoute in pairs(FikaPlannerDB.runs or {}) do
		table.insert(craftHistory.characters, guid)
		local who = #craftHistory.characters
		for _, routeRuns in pairs(runsByRoute) do
			for _, run in ipairs(routeRuns) do
				local spent, crafts, spellByItem = 0, 0, {}
				for _, line in pairs(run.lines or {}) do
					if line.kind == "bags" or line.kind == "ah" or line.kind == "vendor" then spent = spent + line.copper end
					if line.kind == "left" then spent = spent - line.copper end
				end
				for spellID, itemID in pairs(run.recipes or {}) do spellByItem[itemID] = spellID end
				for itemID, count in pairs(run.crafted or {}) do
					if spellByItem[itemID] then crafts = crafts + count end
				end
				local at, index, points = run.lockedAt or 0, 0, math.max(0, (run.to or 0) - (run.from or 0))
				for itemID, count in pairs(run.crafted or {}) do
					for _ = 1, spellByItem[itemID] and count or 0 do
						local skill = run.from + math.floor(index * points / crafts)
						local nextSkill = run.from + math.floor((index + 1) * points / crafts)
						craftHistory.crafts[#craftHistory.crafts + 1] = table.concat({ at, who, spellByItem[itemID], itemID, skill, nextSkill - skill,
							math.floor(math.max(0, spent) / crafts + 0.5) }, ":")
						index = index + 1
					end
				end
				local route = Planner.routes[run.routeKey or ""]
				for _, line in pairs(run.lines or {}) do
					local soldKind = line.kind == "soldAh" and "a" or line.kind == "soldVendor" and "v"
					if soldKind and line.count > 0 then
						craftHistory.outs[#craftHistory.outs + 1] = table.concat({ run.endedAt or at, soldKind, line.itemID, line.count, line.copper }, ":")
					elseif line.kind == "trainer" and route then
						local rankIndex = #route.ranks
						for candidate = #route.ranks, 1, -1 do
							if run.from < route.ranks[candidate].maxSkill then rankIndex = candidate end
						end
						craftHistory.learned[#craftHistory.learned + 1] = table.concat({ at, who, "r", run.routeKey, 0, rankIndex, 0, line.copper, "t" }, ":")
					end
				end
			end
		end
	end
	FikaPlannerDB.runs = nil
	-- Crafts with Working Overtime learned (SkillUpLog.lua): "rank:spell:skill" to crafts and points gained. The old
	-- skillUpLog counted most crafts twice.
	FikaPlannerDB.skillUpLog = nil
	FikaPlannerDB.skillUps = FikaPlannerDB.skillUps or {}
	-- The time of the old Trends scan of every tracked item.
	FikaPlannerDB.trendScans = nil
	-- Old saves still hold recorded auctions.
	FikaPlannerDB.auctions, FikaPlannerDB.auctionsSavedAt = nil, nil
	-- Old character records lack professions and bags: the last export's move into its record. The rest fills in when
	-- each character logs in.
	for _, character in pairs(FikaPlannerDB.characters) do
		if not character.professions and character.savedAt and character.savedAt == FikaPlannerDB.savedAt then
			character.professions, character.bags = FikaPlannerDB.skills, FikaPlannerDB.bags
		end
		-- The best full sets, now upgradeGroups (SimGroups.lua).
		character.bestSets = nil
	end
	-- Window settings stay out of the export: the AI chat does not need them.
	local settings = FikaPlannerDB.settings or {}
	FikaPlannerDB.settings = settings
	-- Old "Plan for" picks do not fit the window; it asks again.
	settings.planOverrides = nil
	settings.plans = settings.plans or {}
	settings.collapsedRanks = settings.collapsedRanks or {}
	-- The Trends tab's folded groups: "cooldowns", "essences" or "favorites" to true.
	settings.trendFolds = settings.trendFolds or {}
	-- The Characters tab: the cooldown ends already announced (character GUID and craft -> end time) and the last
	-- item searches.
	settings.announcedCooldowns = settings.announcedCooldowns or {}
	-- Items the player marked Keep (Planner.SetKept), by character GUID. Old saves hold them, or the items hidden in
	-- Selling, for the whole account: every saved character gets those, so nothing they kept is suddenly for sale.
	settings.neverSellItemIDs = settings.neverSellItemIDs or {}
	local selling = FikaPlannerDB.selling or {}
	local accountItemIDs = selling.hidden or {}
	if type(next(settings.neverSellItemIDs)) == "number" then
		for itemID in pairs(settings.neverSellItemIDs) do accountItemIDs[itemID] = true end
		settings.neverSellItemIDs = {}
	end
	if next(accountItemIDs) then
		for guid in pairs(FikaPlannerDB.characters) do
			local keptItemIDs = settings.neverSellItemIDs[guid] or {}
			for itemID in pairs(accountItemIDs) do keptItemIDs[itemID] = true end
			settings.neverSellItemIDs[guid] = keptItemIDs
		end
	end
	selling.hidden, selling.added = nil, nil
	-- Items a character's plans keep that the player unlocked in the bags (Planner.SetUnlocked), by character GUID.
	settings.unlockedItemIDs = settings.unlockedItemIDs or {}
	-- The window types the player expanded the mini planner for: these open the full window ("profession", ...).
	settings.openFullWith = settings.openFullWith or {}
	-- Letters to a saved character, by its GUID, until its mailbox shows them (Planner.SettleSentMail).
	FikaPlannerDB.sentMail = FikaPlannerDB.sentMail or {}
	-- Old saves hold one count per item: the next look in that mailbox drops them.
	for guid, letters in pairs(FikaPlannerDB.sentMail) do
		if not letters[1] or type(letters[1]) ~= "table" then FikaPlannerDB.sentMail[guid] = next(letters) and { { time = 0, items = letters } } or nil end
	end
	-- The old "Stock per crafter" steppers.
	settings.cooldownStock = nil
	-- Running cooldowns the player buys reagents for: "GUID:key" to the end it was picked at. One that is over is dropped.
	settings.cooldownsBoughtAhead = settings.cooldownsBoughtAhead or {}
	for pick, endTime in pairs(settings.cooldownsBoughtAhead) do
		if endTime < time() then settings.cooldownsBoughtAhead[pick] = nil end
	end
	-- Old saves keep true for "Keep mine" in a Gear slot: true is now your own piece. "Missing pieces only" is gone.
	settings.showMissingGearOnly = nil
	for _, planSettings in pairs(settings.plans) do
		for key, value in pairs(planSettings.keptGear or {}) do
			if value == true then planSettings.keptGear[key] = "own" end
		end
		if planSettings.window then planSettings.window.showMissingGearOnly = nil end
	end
	-- People (People.lua): the saved players, the tab between Characters and Trends; saved tabs from Trends on move one up.
	if not FikaPlannerDB.people then
		for _, planSettings in pairs(settings.plans) do
			local window = planSettings.window
			if window and window.tabIndex and window.tabIndex >= 6 then window.tabIndex = window.tabIndex + 1 end
		end
	end
	FikaPlannerDB.people = FikaPlannerDB.people or { entries = {}, peers = {} }
	-- The Gear tab's views got other names: "upgrades" was the Sims view.
	if not settings.hasSimsView then
		local renamedViews = { gear = "leveling", upgrades = "sims", shop = "enchants" }
		for _, planSettings in pairs(settings.plans) do
			local window = planSettings.window
			if window then
				window.gearView = renamedViews[window.gearView] or window.gearView
				window.isUpgradeSlots = nil
			end
		end
		settings.hasSimsView = true
	end
	for guid, planSettings in pairs(settings.plans) do Planner.MoveOldGearPicks(planSettings, FikaPlannerDB.characters and FikaPlannerDB.characters[guid]) end
	-- The old spare reagents slider: off stays off.
	if settings.spareReagentChance == 0 then settings.buysSpareReagents = false end
	settings.spareReagentChance = nil
	for key, value in pairs(Planner.settingDefaults) do
		if settings[key] == nil then settings[key] = value end
	end
end

-- What each event, hook and timer costs, for /fp perf: calls, total ms and the slowest call, by label, since the load
-- or /fp perf reset.
Planner.measures = {}
local function measureFor(label)
	local measure = Planner.measures[label]
	if not measure then
		measure = { label = label, calls = 0, totalMs = 0, peakMs = 0 }
		Planner.measures[label] = measure
	end
	return measure
end
-- Takes the returns as varargs, so a measured call allocates nothing.
local function finishMeasure(measure, started, ...)
	local elapsed = debugprofilestop() - started
	measure.calls = measure.calls + 1
	measure.totalMs = measure.totalMs + elapsed
	if elapsed > measure.peakMs then measure.peakMs = elapsed end
	return ...
end
-- fn, timed under label. Make the wrapper once, where fn is registered, never per call.
function Planner.Measured(label, fn)
	local measure = measureFor(label)
	return function(...)
		local started = debugprofilestop()
		return finishMeasure(measure, started, fn(...))
	end
end
-- An OnEvent handler timed per event, as "event:NAME". The handler's own calls of itself are not timed again.
function Planner.MeasuredEvents(handler)
	local eventMeasures = {}
	return function(frame, event, ...)
		local measure = eventMeasures[event]
		if not measure then
			measure = measureFor("event:" .. event)
			eventMeasures[event] = measure
		end
		local started = debugprofilestop()
		return finishMeasure(measure, started, handler(frame, event, ...))
	end
end

-- Item data the planner asked for and still waits for. At the AH Auctionator loads thousands of items; only
-- these redraw.
local waitingItemIDs = {}
-- The Trends search's items with no name yet (Trends.lua): a load event for one of them is read at once.
Planner.searchWanted = {}
-- Moves with each item that arrived: the gear timeline's first levels read required levels.
Planner.itemDataVersion = 0
function Planner.RequestItemData(itemID)
	waitingItemIDs[itemID] = true
	C_Item.RequestLoadItemDataByID(itemID)
end

-- Events come in bursts (a bag sort fires dozens); one redraw a moment later covers them. Each request names what
-- changed ("bags", "prices", "plan", ...); a tab, the sell marks and the snapshot act only on the reasons they read.
local markReasons = { all = true, marks = true, bags = true, prices = true, plan = true, items = true, vendor = true, auctionHouse = true }
local snapshotReasons = { all = true, bags = true, plan = true, money = true, xp = true, mail = true, cooldowns = true }
-- The shown ready toast follows its row's step: an AH, mailbox or bank opening or closing, the bags (a buy too) and
-- mail, item names. Not "buy": it fires on every AH event.
local readyToastReasons = { all = true, bags = true, plan = true, mail = true, items = true, mailbox = true, auctionHouse = true, readyPlace = true, cooldownSupply = true }
-- At AH, while it sells or reagents are missing (also when nothing pays yet), it follows the prices, the Buy and Selling too.
local readyToastPriceReasons = { prices = true, cooldownScan = true, buy = true, selling = true, sellingAction = true }
local isReadyToastDue, isReadyToastPriceOnly, isReadyToastWaiting = false, true, false
local isReadyToastPriced = false
local readyToastTime = -math.huge
function Planner.SetReadyToastPriced(isPriced) isReadyToastPriced = isPriced end
-- Cheap at AH looks again when a price, the bags, the plan or the AH's state may have changed, only at AH.
local cheapNoticeReasons = { all = true, bags = true, plan = true, prices = true, auctionHouse = true, cheapSeen = true }
local isCheapCheckDue = false
-- While it shows, "buy" too, so its Buy buttons come back after a Buy ends. Set by its show and hide.
function Planner.SetCheapNoticeWatchesBuy(isShown)
	cheapNoticeReasons.buy = isShown or nil
end
local windowReasons, isMarksRedrawDue, isMarksPriceOnly, isMarksRedrawWaiting = {}, false, true, false
-- At the AH the sell marks redraw for new prices alone at most every 2 s too: when they last did.
local marksRedrawTime = -math.huge
local isRefreshPending, isPriceRedrawWaiting = false, false
-- At the AH new prices redraw the window at most every 2 s: when it last did.
local priceRedrawTime = -math.huge
local refreshSellMarks = Planner.Measured("timer:redraw-marks", function() Planner.RefreshSellMarks() end)
local refreshWindow = Planner.Measured("timer:redraw-window", function() Planner.RefreshWindow() end)
local function isWindowShown()
	return Planner.IsWindowShown() or (ForeverPlannerMini ~= nil and ForeverPlannerMini:IsShown())
end
local function isPriceOnly(reasons)
	for reason in pairs(reasons) do
		-- The Selling checks' answers come every few seconds at the AH, like prices, and so do the Trends scan's.
		if reason ~= "prices" and reason ~= "listings" and reason ~= "selling" and reason ~= "cooldownScan" then return false end
	end
	return true
end
local redrawWindow
local function redrawWaitedPrices()
	isPriceRedrawWaiting = false
	if InCombatLockdown() then return end
	redrawWindow(true)
end
-- isWaitOver: the 2 s since the last price redraw are over.
redrawWindow = function(isWaitOver)
	if next(windowReasons) == nil then return end
	-- The header's AH scan shows on every tab: a scan's progress and the AH opening redraw only that part.
	if windowReasons.scan or windowReasons.auctionHouse then Planner.RefreshAuctionScan() end
	-- A hidden window draws everything when it shows, and a tab that reads none of the reasons stays as it is.
	if not Planner.ShownTabReads(windowReasons) then
		windowReasons = {}
		return
	end
	if not isWaitOver and Planner.isAuctionHouseOpen and isPriceOnly(windowReasons) and GetTime() + 0.05 < priceRedrawTime + 2 then
		if not isPriceRedrawWaiting then
			isPriceRedrawWaiting = true
			C_Timer.After(priceRedrawTime + 2 - GetTime(), redrawWaitedPrices)
		end
		return
	end
	if windowReasons.prices or windowReasons.listings then priceRedrawTime = GetTime() end
	windowReasons = {}
	refreshWindow()
end
local redrawMarks
local function redrawWaitedMarks()
	isMarksRedrawWaiting = false
	if InCombatLockdown() then return end
	redrawMarks(true)
end
-- isWaitOver: the 2 s since the last redraw at the AH are over.
redrawMarks = function(isWaitOver)
	if not isMarksRedrawDue then return end
	if not isWaitOver and isMarksPriceOnly and Planner.isAuctionHouseOpen and GetTime() + 0.05 < marksRedrawTime + 2 then
		if not isMarksRedrawWaiting then
			isMarksRedrawWaiting = true
			C_Timer.After(marksRedrawTime + 2 - GetTime(), redrawWaitedMarks)
		end
		return
	end
	isMarksRedrawDue, isMarksPriceOnly, marksRedrawTime = false, true, GetTime()
	refreshSellMarks()
end
local checkReadyCooldowns = Planner.Measured("timer:redraw-ready-toast", function() Planner.CheckReadyCooldowns() end)
local redrawReadyToast
local function redrawWaitedToast()
	isReadyToastWaiting = false
	if InCombatLockdown() then return end
	redrawReadyToast(true)
end
-- For prices alone at most every 2 s, like the window. isWaitOver: those are over.
redrawReadyToast = function(isWaitOver)
	if not isReadyToastDue then return end
	if not isWaitOver and isReadyToastPriceOnly and GetTime() + 0.05 < readyToastTime + 2 then
		if not isReadyToastWaiting then
			isReadyToastWaiting = true
			C_Timer.After(readyToastTime + 2 - GetTime(), redrawWaitedToast)
		end
		return
	end
	isReadyToastDue, isReadyToastPriceOnly, readyToastTime = false, true, GetTime()
	checkReadyCooldowns()
end
local checkCheapNotice = Planner.Measured("timer:cheap-at-ah", function() Planner.CheckCheapAtAuction() end)
local function redrawAfterBurst()
	isRefreshPending = false
	-- Combat started in the wait: the reasons stay, and the redraw when it ends draws them.
	if InCombatLockdown() then return end
	redrawMarks(false)
	redrawWindow(false)
	redrawReadyToast(false)
	if isCheapCheckDue then
		isCheapCheckDue = false
		checkCheapNotice()
	end
end
-- reason: what changed, see above; nil is "all".
function Planner.RequestRefresh(reason)
	reason = reason or "all"
	if snapshotReasons[reason] then Planner.RequestSnapshot() end
	if markReasons[reason] then
		isMarksRedrawDue = true
		if reason ~= "prices" then isMarksPriceOnly = false end
	end
	if isWindowShown() then windowReasons[reason] = true end
	if (Planner.IsReadyToastFollowed() or Planner.isReadyReturnDue) and readyToastReasons[reason] then
		isReadyToastDue, isReadyToastPriceOnly = true, false
	elseif readyToastPriceReasons[reason] and Planner.isAuctionHouseOpen and (isReadyToastPriced and Planner.IsReadyToastFollowed() or Planner.isReadyReturnDue) then
		isReadyToastDue = true
		-- The answer to your own post.
		if reason == "sellingAction" then isReadyToastPriceOnly = false end
	end
	if cheapNoticeReasons[reason] and (Planner.isAuctionHouseOpen or reason == "auctionHouse") then isCheapCheckDue = true end
	if isRefreshPending or not (isMarksRedrawDue or isReadyToastDue or isCheapCheckDue or next(windowReasons)) then return end
	isRefreshPending = true
	C_Timer.After(0.2, redrawAfterBurst)
end

-- Goes up when an AH or vendor price may have changed: the best path is computed again then.
Planner.priceVersion = 0
-- Go up when what the caches read may have changed: bagsVersion for the bags, bank, worn gear and bought mail;
-- planVersion for the level, worn gear, skills, recipes, spec and the plan settings.
Planner.bagsVersion, Planner.planVersion, Planner.skillUpLogVersion = 0, 0, 0
-- Goes up when a set in the game's equipment manager is saved, changed or deleted.
Planner.equipmentSetsVersion = 0
local function onPricesChanged()
	if Planner.IsAuctionatorScanning() then return end
	Planner.priceVersion = Planner.priceVersion + 1
	Planner.RequestRefresh("prices")
end

-- The profession window fires its list update many times while it opens; read the recipes once after.
local isRecipeReadPending, isRecipeReadAfterCombat = false, false
local readRecipes = Planner.Measured("timer:recipes", function()
	isRecipeReadPending = false
	-- Combat started in the wait: read when it ends, the window may still be open then.
	if InCombatLockdown() then
		isRecipeReadAfterCombat = true
		return
	end
	Planner.CollectRecipes()
	Planner.planVersion = Planner.planVersion + 1
	Planner.RequestRefresh("plan")
end)
local function requestRecipeRead()
	if isRecipeReadPending then return end
	isRecipeReadPending = true
	C_Timer.After(1, readRecipes)
end

-- The profession window: Blizzard_Professions loads when it first opens, so its frame is hooked then. It
-- opens the planner on that profession, unless the window shows another player's or an NPC's recipes.
-- The name of your profession that matches, when it has a route: bandages are no reason to open the planner.
local function routeProfessionName(isMatch)
	for _, profession in ipairs(Planner.ReadProfessions()) do
		if isMatch(profession) then
			for _, route in pairs(Planner.routes) do
				if route.skillLine == profession.skillLine then return profession.name end
			end
		end
	end
end
local function professionWindowProfession()
	local skillLine = Planner.OpenProfessionSkillLine()
	-- Poisons is no route and the client lists no Poisons profession: its own card (Poisons.lua).
	if skillLine and Planner.poisons and skillLine == Planner.poisons.skillLine and Planner.HasPoisonsCard(Planner.ResolvePlan(true)) then
		return Planner.poisons.name
	end
	return skillLine and routeProfessionName(function(profession) return profession.skillLine == skillLine end)
end
-- A planned profession counts too: the player goes to its trainer to learn it.
local function trainerProfession()
	local trainerSkill
	for index = 1, GetNumTrainerServices() do trainerSkill = trainerSkill or GetTrainerServiceSkillLine(index) end
	if not trainerSkill then return nil end
	for _, profession in ipairs(Planner.ResolvePlan(true).professions) do
		if profession.routeKey and profession.name == trainerSkill then return profession.name end
	end
end

local isProfessionsFrameHooked = false
local function onProfessionWindowShown()
	if ProfessionsFrame and not isProfessionsFrameHooked then
		isProfessionsFrameHooked = true
		ProfessionsFrame:HookScript("OnHide", function()
			Planner.CloseWith("profession")
			Planner.WatchCrafts(false)
			Planner.NoteReadyPlace(false)
		end)
	end
	Planner.WatchCrafts(true)
	Planner.NoteReadyPlace(true)
	Planner.ShowOpenButton("profession", ProfessionsFrame, professionWindowProfession)
	local professionName = professionWindowProfession()
	if not (professionName and Planner.OpensByItselfWith("openWithProfessionWindow")) then return end
	Planner.OpenWith("profession", ProfessionsFrame, professionName)
end

-- The skill line of the player's own profession open in the profession window, or nil. The same lookup as
-- the game's Professions.GetEffectiveSkillLineID.
function Planner.OpenProfessionSkillLine()
	if not (C_TradeSkillUI.GetBaseProfessionInfo and ProfessionsFrame and ProfessionsFrame:IsShown()) then return nil end
	if C_TradeSkillUI.IsTradeSkillLinked() or C_TradeSkillUI.IsNPCCrafting() then return nil end
	local professionInfo = C_TradeSkillUI.GetBaseProfessionInfo()
	local skillLine = professionInfo and (professionInfo.parentProfessionID or professionInfo.professionID)
	return skillLine and skillLine > 0 and skillLine or nil
end

-- Cooldowns change on every spell cast; read them once a moment after a burst. Not in combat: they are
-- read when it ends.
local isCooldownReadPending = false
local readCooldowns = Planner.Measured("timer:cooldowns", function()
	isCooldownReadPending = false
	-- Combat ends with a read.
	if InCombatLockdown() then return end
	if Planner.SaveCooldowns() then Planner.RequestRefresh("cooldowns") end
	-- The bags' tags and the pop-up read it with the Cooldowns tab closed. At AH every answer changes a price: the tab
	-- works it out there.
	if not Planner.isAuctionHouseOpen then Planner.CooldownSupply(time()) end
	Planner.CheckReadyCooldowns()
	Planner.CheckProfitDay()
end)
function Planner.RequestCooldownRead()
	if isCooldownReadPending or InCombatLockdown() then return end
	isCooldownReadPending = true
	C_Timer.After(1, readCooldowns)
end

-- One state read after a burst (a gear set swap fires about 15 PLAYER_EQUIPMENT_CHANGED in one frame): 1 s after the
-- last gear or level event, 2 s after a quest turn-in (the completed list updates a moment after).
local stateReadDue, stateReadScheduledFor
local isStateReadAfterCombat = false
local readStateWhenDue
readStateWhenDue = Planner.Measured("timer:state", function()
	if InCombatLockdown() then
		stateReadDue, stateReadScheduledFor, isStateReadAfterCombat = nil, nil, true
		return
	end
	if stateReadDue > stateReadScheduledFor then
		C_Timer.After(stateReadDue - stateReadScheduledFor, readStateWhenDue)
		stateReadScheduledFor = stateReadDue
		return
	end
	stateReadDue, stateReadScheduledFor = nil, nil
	Planner.CollectState()
	Planner.CheckSimUpgrades()
	Planner.CheckSimGroups()
	Planner.CheckAppliedEnchants()
	Planner.NoteWornGearPicks()
	Planner.RequestRefresh("plan")
end)
-- The last piece of an upgrade group in the bags (SimNotice.lua): one look after a burst of bag events.
local isGroupCheckPending = false
local checkSimGroups = Planner.Measured("timer:sim-groups", function()
	isGroupCheckPending = false
	if InCombatLockdown() then isStateReadAfterCombat = true else Planner.CheckSimGroups() end
end)
-- A picked enchant that went on a piece (EnchantTrade.lua): one look after a burst of bag events, its reagents leave the bags.
local isEnchantCheckPending = false
local checkAppliedEnchants = Planner.Measured("timer:applied-enchants", function()
	isEnchantCheckPending = false
	if InCombatLockdown() then isStateReadAfterCombat = true else Planner.CheckAppliedEnchants() end
end)
function Planner.RequestEnchantCheck()
	if isEnchantCheckPending or not Planner.PlanSettings().enchantShopPicks then return end
	isEnchantCheckPending = true
	C_Timer.After(1, checkAppliedEnchants)
end
local function requestStateRead(delay)
	local due = GetTime() + delay
	if stateReadDue then
		stateReadDue = math.max(stateReadDue, due)
		return
	end
	stateReadDue, stateReadScheduledFor = due, due
	C_Timer.After(delay, readStateWhenDue)
end
Planner.RequestStateRead = requestStateRead

-- The bank, mailbox, Auction House and vendor can only be used while they are open.
local isBankOpen = false
-- The bank is read once after a burst of bag events while it is open, not in the event.
local isBankReadPending = false
local readBank = Planner.Measured("timer:bank", function()
	isBankReadPending = false
	if not isBankOpen then return end
	Planner.CollectBank()
	Planner.bagsVersion = Planner.bagsVersion + 1
	Planner.RequestRefresh("bags")
end)
local function requestBankRead()
	if isBankReadPending then return end
	isBankReadPending = true
	C_Timer.After(0, readBank)
end
-- The profession window opens a moment after TRADE_SKILL_SHOW, which can fire more than once.
local isProfessionWindowCheckPending = false
local checkProfessionWindow = Planner.Measured("timer:profession-window", function()
	isProfessionWindowCheckPending = false
	onProfessionWindowShown()
end)
-- Whether a window opens the planner by itself: the main switch and that window's own (settingKey).
function Planner.OpensByItselfWith(settingKey)
	local settings = FikaPlannerDB.settings
	return settings.opensByItself and settings[settingKey]
end

-- A vendor or trainer opens the planner a moment after its event, when its list is there, and only out of combat.
local pendingOpenWith = {}
local openWithVendor = Planner.Measured("timer:open-with-vendor", function()
	pendingOpenWith.vendor = nil
	if not Planner.isMerchantOpen then return end
	Planner.ShowOpenButton("vendor", MerchantFrame)
	if Planner.OpensByItselfWith("openWithVendor") and not InCombatLockdown() then Planner.OpenWith("vendor", MerchantFrame) end
end)
-- A trainer of a profession you have, with a route, opens it on that profession, also with nothing to train.
local openWithTrainer = Planner.Measured("timer:open-with-trainer", function()
	pendingOpenWith.trainer = nil
	if not Planner.isTrainerOpen then return end
	Planner.ShowOpenButton("trainer", ClassTrainerFrame, trainerProfession)
	local professionName = trainerProfession()
	if professionName and Planner.OpensByItselfWith("openWithTrainer") and not InCombatLockdown() then
		Planner.OpenWith("trainer", ClassTrainerFrame, professionName)
	end
end)
local function requestOpenWith(source, open)
	if pendingOpenWith[source] then return end
	pendingOpenWith[source] = true
	C_Timer.After(0, open)
end
Planner.isMailboxOpen, Planner.isAuctionHouseOpen, Planner.isMerchantOpen, Planner.isTrainerOpen, Planner.isBankOpen = false, false, false, false, false
-- Goes up at each AH open: the shopping list keeps its order for one visit (ShoppingList.lua).
Planner.auctionVisit = 0
local interactionFlags = {}
local interactionReasons = { isMailboxOpen = "mailbox", isAuctionHouseOpen = "auctionHouse", isMerchantOpen = "vendor" }
local eventReasons = { PLAYER_MONEY = "money", CURRENCY_DISPLAY_UPDATE = "money", PLAYER_XP_UPDATE = "xp", UPDATE_MACROS = "macros",
	TRAINER_UPDATE = "trainer" }

local eventFrame = CreateFrame("Frame")
for _, eventName in ipairs({
	"ADDON_LOADED", "PLAYER_LOGIN", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
	"BAG_UPDATE_DELAYED", "AUCTION_HOUSE_CLOSED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
	-- Not PLAYER_LOGOUT: gear reads as empty during logout. Save when gear changes instead.
	"PLAYER_EQUIPMENT_CHANGED", "GET_ITEM_INFO_RECEIVED",
	-- MAIL_CLOSED no longer fires since 10.0; the interaction manager reports the mailbox and the AH.
	"PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
}) do
	eventFrame:RegisterEvent(eventName)
end
-- Which of these this client has is not known, so try them; unknown ones are skipped.
for _, optionalEvent in ipairs({
	"AUCTION_ITEM_LIST_UPDATE", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
	"REPLICATE_ITEM_LIST_UPDATE", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "NEW_RECIPE_LEARNED", "TRADE_SKILL_LIST_UPDATE", "ITEM_DATA_LOAD_RESULT",
	"CURRENCY_DISPLAY_UPDATE", "MERCHANT_SHOW", "MERCHANT_CLOSED", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE",
	"TRAINER_SHOW", "TRAINER_CLOSED", "TRAINER_UPDATE",
	"COMMODITY_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "ITEM_KEY_ITEM_INFO_RECEIVED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_ERROR",
	"AUCTION_MULTISELL_START", "AUCTION_MULTISELL_UPDATE", "AUCTION_MULTISELL_FAILURE",
	-- The Selling checks (Selling.lua): your auctions, a cancel, the sold and expired notices.
	"OWNED_AUCTIONS_UPDATED", "AUCTION_CANCELED", "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",
	-- The Cooldowns and Characters tabs: craft cooldowns, gold and the mailbox.
	"SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN", "PLAYER_MONEY", "MAIL_INBOX_UPDATE",
	-- Gear mailed to a saved character (Auction.lua).
	"MAIL_SEND_SUCCESS", "MAIL_FAILED",
	-- Buying from a planner row (Auction.lua).
	"COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
	"ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR",
	-- A macro changed in the game's macro window: the find and replace list reads the macros again.
	"UPDATE_MACROS",
	-- The refill notice: entering or leaving a city or an inn.
	"PLAYER_UPDATE_RESTING",
	-- XP for the Characters tab (the snapshot saves it).
	"PLAYER_XP_UPDATE",
	-- A set saved, changed or deleted in the equipment manager: the set marks in the bags (SellMarks.lua).
	"EQUIPMENT_SETS_CHANGED",
}) do
	pcall(eventFrame.RegisterEvent, eventFrame, optionalEvent)
end
-- In combat the planner does no work: an event that fires on its own in a fight is kept and handled once when
-- combat ends. Events of an NPC window (AH, vendor, bank, trainer, mail, profession) still count at once.
local eventsHeldInCombat = {}
local npcWindowEventPatterns = { "^PLAYER_REGEN_", "^PLAYER_INTERACTION_", "^AUCTION_", "^COMMODITY_", "^ITEM_SEARCH_",
	"^MERCHANT_", "^TRAINER_", "^BANKFRAME_", "^MAIL_", "^TRADE_SKILL_" }
local function isHeldInCombat(event)
	if not InCombatLockdown() then return false end
	for _, pattern in ipairs(npcWindowEventPatterns) do
		if event:find(pattern) then return false end
	end
	return true
end

local function saveLearnedRecipe(recipeID)
	if not recipeID then return end
	local record = Planner.CharacterRecord()
	record.knownRecipes = record.knownRecipes or {}
	record.knownRecipes[recipeID] = true
end

local function onEvent(_, event, ...)
	-- Item names and required levels arrive after the request; at the AH Auctionator loads thousands of other items, so
	-- these come first and cost nothing. A failed load would ask again on every redraw and redraw forever.
	if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
		local itemID, isLoaded = ...
		if isLoaded then Planner.failedPatterns = nil end
		if Planner.searchWanted[itemID] then
			Planner.OnSearchItemLoaded(itemID, isLoaded)
		elseif isLoaded and Planner.pendingCrafts then
			Planner.CraftNameLoaded(itemID)
		end
		if not (isLoaded and waitingItemIDs[itemID]) then return end
		waitingItemIDs[itemID] = nil
		Planner.itemDataVersion = Planner.itemDataVersion + 1
		-- In combat the redraw when it ends covers it.
		if not InCombatLockdown() then Planner.RequestRefresh("items") end
		return
	end
	-- Gear listings come a page at a time at the AH, for the Gear tab only; an AH event counts in combat too. The AH
	-- watch's bulk answer redraws only a changed price (Auction.lua).
	if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		if not Planner.HandleListingEvent(event, ...) then Planner.RequestRefresh("listings") end
		return
	end
	if event == "REPLICATE_ITEM_LIST_UPDATE" then
		Planner.ReadGearScan()
		return
	end
	if isHeldInCombat(event) then
		-- The replay after combat has no arguments: the learned recipe is saved now.
		if event == "NEW_RECIPE_LEARNED" then saveLearnedRecipe(...) end
		eventsHeldInCombat[event] = true
		return
	end
	if event == "ADDON_LOADED" then
		if ... == addonName then
			Planner.ResetMeasures()
			loadSavedData()
			Planner.LoadGearItems()
			Planner.ApplyGameReagents()
			if next(FikaPlannerDB.tooltipRecipes) then Planner.IndexCraftRecipes() end
			Planner.RegisterSettings()
			interactionFlags[Enum.PlayerInteractionType.MailInfo] = "isMailboxOpen"
			interactionFlags[Enum.PlayerInteractionType.Auctioneer] = "isAuctionHouseOpen"
			if Enum.PlayerInteractionType.Merchant then interactionFlags[Enum.PlayerInteractionType.Merchant] = "isMerchantOpen" end
		end
	elseif event == "PLAYER_LOGIN" then
		-- At login, after the other addons loaded: a tooltip addon that sets these fonts then scales from its own size.
		Planner.Style.SetGameTooltipTextSize(FikaPlannerDB.settings.tooltipTextSize)
		Planner.CreateMinimapButton()
		Planner.HookSellMarks()
		Planner.HookPeople()
		Planner.HookDisenchantTooltip()
		Planner.HookSendMail()
		-- Auctionator saves prices from every AH search, the planner's Shopping searches too: the rows show them.
		local auctionatorApi = Auctionator and Auctionator.API and Auctionator.API.v1
		if auctionatorApi and auctionatorApi.RegisterForDBUpdate then
			auctionatorApi.RegisterForDBUpdate(addonName, Planner.Measured("hook:auctionator-db", onPricesChanged))
		end
		Planner.ListenToAuctionatorScans()
		Planner.ListenToAuctionatorSearches()
		Planner.StartPriceLog()
		Planner.PruneProfitLog(time())
		-- The quest log and skills are not filled in yet at login.
		C_Timer.After(5, function()
			if InCombatLockdown() then isStateReadAfterCombat = true end
			Planner.CollectState()
			Planner.CheckSimUpgrades()
			Planner.CheckSimGroups()
			Planner.CheckAppliedEnchants()
			Planner.NoteWornGearPicks()
			-- Before the pop-up: it says what your AH character has for you.
			if not InCombatLockdown() then Planner.CooldownSupply(time()) end
			Planner.StartReadyNotices()
			Planner.StartProfitLog()
		end)
	elseif event == "QUEST_TURNED_IN" then
		requestStateRead(2)
	elseif event == "PLAYER_LEVEL_UP" or event == "PLAYER_EQUIPMENT_CHANGED" then
		-- The window reads the worn gear and the level itself: it redraws now, the export state follows.
		Planner.bagsVersion, Planner.planVersion = Planner.bagsVersion + 1, Planner.planVersion + 1
		requestStateRead(1)
		Planner.RequestRefresh("plan")
		Planner.RequestRefresh("bags")
	elseif event == "BANKFRAME_OPENED" then
		isBankOpen, Planner.isBankOpen = true, true
		Planner.NoteReadyPlace(true)
		requestBankRead()
	elseif event == "BANKFRAME_CLOSED" then
		isBankOpen, Planner.isBankOpen = false, false
		Planner.NoteReadyPlace(false)
	elseif event == "BAG_UPDATE_DELAYED" then
		Planner.bagsVersion = Planner.bagsVersion + 1
		if isBankOpen then requestBankRead() end
		Planner.HandleBuyEvent(event)
		Planner.ApplyStepCrafts()
		Planner.RequestRefresh("bags")
		if not isGroupCheckPending and Planner.CharacterRecord().upgradeGroups then
			isGroupCheckPending = true
			C_Timer.After(1, checkSimGroups)
		end
		Planner.RequestEnchantCheck()
		if IsResting() then Planner.RequestRefillCheck() end
	elseif event == "PLAYER_UPDATE_RESTING" then
		Planner.RequestRefillCheck()
		-- Rested XP grows 4 times faster in a city or an inn, so the snapshot keeps where the character is.
		Planner.RequestSnapshot()
	elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
		local flagName = interactionFlags[...]
		if flagName then
			Planner[flagName] = event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW"
			if flagName ~= "isMerchantOpen" then Planner.NoteReadyPlace(Planner[flagName]) end
			if flagName == "isAuctionHouseOpen" and Planner.isAuctionHouseOpen then Planner.auctionVisit = Planner.auctionVisit + 1 end
			Planner.RequestRefresh(interactionReasons[flagName])
			if flagName == "isAuctionHouseOpen" then Planner.QuickBuyAuctionChanged() end
		end
		if flagName == "isAuctionHouseOpen" then
			Planner.HandleSellingEvent(event, ...)
			Planner.HandleListingEvent(event, ...)
			if not Planner.isAuctionHouseOpen then
				Planner.CloseWith("auctionHouse")
			else
				-- A moment later, when the game has shown its AH frame (Auctionator's tabs are part of it).
				C_Timer.After(0, function()
					if not Planner.isAuctionHouseOpen then return end
					Planner.ShowOpenButton("auctionHouse", AuctionHouseFrame)
					if Planner.OpensByItselfWith("openWithAuctionHouse") then Planner.OpenWith("auctionHouse", AuctionHouseFrame) end
				end)
			end
		end
	elseif event == "MERCHANT_SHOW" or event == "MERCHANT_CLOSED" then
		-- Auctionator saves the vendor's prices when it opens.
		Planner.isMerchantOpen = event == "MERCHANT_SHOW"
		if Planner.isMerchantOpen then
			Planner.SaveRouteVendors()
			Planner.ResetVendorPicks()
		end
		-- Every reader of the vendor reads the prices too.
		Planner.priceVersion = Planner.priceVersion + 1
		Planner.RequestRefresh("vendor")
		if Planner.isMerchantOpen then requestOpenWith("vendor", openWithVendor) else Planner.CloseWith("vendor") end
	elseif event == "TRAINER_SHOW" or event == "TRAINER_CLOSED" then
		Planner.isTrainerOpen = event == "TRAINER_SHOW"
		Planner.RequestRefresh("trainer")
		if Planner.isTrainerOpen then requestOpenWith("trainer", openWithTrainer) else Planner.CloseWith("trainer") end
	elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
		Planner.HandleBuyEvent(event)
		Planner.HandlePostEvent(event)
		for secureButton, overButton in pairs(Planner.secureButtons) do
			local isBack = event == "PLAYER_REGEN_ENABLED" and (secureButton:GetAttribute("item") or secureButton:GetAttribute("spell")
				or secureButton:GetAttribute("macrotext")) ~= nil
			secureButton:ClearAllPoints()
			secureButton:SetParent(isBack and overButton or UIParent)
			if isBack then secureButton:SetAllPoints() end
			secureButton:SetShown(isBack)
		end
		-- Cooldowns are not read in combat, and the refill notice waits for its end.
		if event == "PLAYER_REGEN_ENABLED" then
			if Planner.heldCraftLoads then
				for id, name in pairs(Planner.heldCraftLoads) do
					Planner.CraftNameLoaded(id, name ~= true and name or nil)
				end
				Planner.heldCraftLoads = nil
			end
			Planner.RequestCooldownRead()
			Planner.RequestRefillCheck()
			-- An enchant picked in the fight.
			Planner.RequestEnchantCheck()
			-- The AH watch's seconds stood still in the fight.
			if Planner.isAuctionHouseOpen then
				Planner.ResumeAuctionWatchSeconds()
				Planner.SendQueuedSearches()
				if Planner.isBrowsingEndHeld then Planner.ResumeAfterBrowsing() end
			end
			if isStateReadAfterCombat then
				isStateReadAfterCombat = false
				requestStateRead(0)
			end
			if isRecipeReadAfterCombat then
				isRecipeReadAfterCombat = false
				requestRecipeRead()
			end
			local heldEvents = eventsHeldInCombat
			eventsHeldInCombat = {}
			for heldEvent in pairs(heldEvents) do onEvent(nil, heldEvent) end
			-- The window shows what combat blocks; it is not redrawn when combat starts.
			Planner.RequestRefresh()
		end
	elseif event == "SPELL_UPDATE_COOLDOWN" or event == "BAG_UPDATE_COOLDOWN" then
		Planner.RequestCooldownRead()
	elseif event == "EQUIPMENT_SETS_CHANGED" then
		Planner.equipmentSetsVersion, Planner.bagsVersion = Planner.equipmentSetsVersion + 1, Planner.bagsVersion + 1
		Planner.RequestRefresh("bags")
	elseif event == "MAIL_SEND_SUCCESS" or event == "MAIL_FAILED" then
		Planner.HandleMailEvent(event)
	elseif event == "MAIL_INBOX_UPDATE" then
		if Planner.isMailboxOpen then
			Planner.CollectMail()
			Planner.HandleSellingEvent(event)
		end
		Planner.RequestRefresh("mail")
	elseif event == "TRADE_SKILL_LIST_UPDATE" then
		requestRecipeRead()
		Planner.RequestCooldownRead()
	elseif event == "TRADE_SKILL_SHOW" then
		-- A moment later, when the game has shown its profession window.
		if not isProfessionWindowCheckPending then
			isProfessionWindowCheckPending = true
			C_Timer.After(0, checkProfessionWindow)
		end
	elseif event == "TRADE_SKILL_CLOSE" then
		-- The profession window's own OnHide closes the planner; this client can keep it open on its book page.
		if not ProfessionsFrame then Planner.CloseWith("profession") end
	elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT" then
		Planner.LogAuction("sent")
		Planner.NoteSellSent()
		Planner.HandlePostEvent(event)
	elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
		Planner.LogAuction("dropped")
		Planner.HandlePostEvent(event)
		Planner.HandleListingEvent(event)
		Planner.HandleSellingEvent(event)
	elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" or event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
		-- The AH takes a message again, or an item's key info loaded: send a waiting Buy search first, then the
		-- list of your auctions, then the queued price searches: a long queue must not hold the list back.
		Planner.HandleBuyEvent(event)
		if event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
			Planner.LogAuction("ready")
			Planner.SellingAuctionReady()
		end
		Planner.HandleSellEvent(event)
	elseif event:find("^AUCTION_") or event:find("^COMMODITY_") or event == "ITEM_SEARCH_RESULTS_UPDATED" then
		Planner.HandleListingEvent(event, ...)
		-- Auctionator's own searches fire the search events too: they redraw only a price the planner shows.
		local isPriceChanged = Planner.HandleSellEvent(event, ...)
		Planner.HandleBuyEvent(event, ...)
		Planner.HandlePostEvent(event)
		Planner.HandleSellingEvent(event, ...)
		if event == "AUCTION_HOUSE_CLOSED" then
			-- Every reader of the AH's state reads its prices and purchases too.
			Planner.RequestRefresh("auctionHouse")
			-- The day's profit is saved with the visit's prices after this read.
			Planner.RequestCooldownRead()
		else
			if isPriceChanged then Planner.RequestRefresh("prices") end
			if not (event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_UPDATED") or Planner.Purchase() then
				Planner.RequestRefresh("buy")
			end
		end
	elseif event == "OWNED_AUCTIONS_UPDATED" then
		Planner.HandleSellingEvent(event)
	elseif event == "SKILL_LINES_CHANGED" or event == "CHAT_MSG_SKILL" or event == "NEW_RECIPE_LEARNED" then
		-- A pattern used or a recipe trained with the profession window closed is saved now, or the path would still want it.
		if event == "NEW_RECIPE_LEARNED" then saveLearnedRecipe(...) end
		Planner.planVersion = Planner.planVersion + 1
		Planner.RequestRefresh("plan")
	else
		-- Gold and Merchant's Favor, XP and the macros: the snapshot saves the first two. A Buy dialog that shows reads
		-- the gold again (Buy on or off, the warning).
		if event == "PLAYER_MONEY" and Planner.Purchase() then Planner.ShowBuyDialog() end
		Planner.RequestRefresh(eventReasons[event])
	end
end
eventFrame:SetScript("OnEvent", Planner.MeasuredEvents(onEvent))

SLASH_FOREVEREXPORT1 = "/fe"
SlashCmdList.FOREVEREXPORT = function(message)
	-- "/fe SORT" and "/fe sort " work too; a mail recipient keeps its case.
	message = strtrim(message or "")
	local command = message:lower()
	if command == "sort" then
		Planner.SortBags()
	elseif command:match("^mail") then
		Planner.AttachNextBand(strtrim(message:sub(5)))
	else
		-- "/fe gear" and the other parts of Planner.exportParts; anything else is the whole export.
		Planner.ShowExport(command)
	end
end
-- The game's own addon profiler, the numbers the AddOn list shows. Its slow frame counts run from the game's start,
-- so a reset keeps them here to show the change.
local slowFrameMetrics = { "CountTimeOver1Ms", "CountTimeOver5Ms", "CountTimeOver10Ms", "CountTimeOver50Ms", "CountTimeOver100Ms" }
local profiledAddons = { "Fika" }
for _, addon in ipairs(Fika.addons) do profiledAddons[#profiledAddons + 1] = addon.folder end
local profilerBaseline, measuredSince = {}, GetTime()
local function profilerMetric(name, metricName)
	local metric = Enum.AddOnProfilerMetric and Enum.AddOnProfilerMetric[metricName]
	return metric and C_AddOnProfiler.GetAddOnMetric(name, metric) or 0
end
local function hasProfiler()
	return C_AddOnProfiler and C_AddOnProfiler.IsEnabled()
end
local function rounded(value, decimals)
	local scale = 10 ^ (decimals or 0)
	return math.floor(value * scale + 0.5) / scale
end

function Planner.ResetMeasures()
	for _, measure in pairs(Planner.measures) do measure.calls, measure.totalMs, measure.peakMs = 0, 0, 0 end
	measuredSince = GetTime()
	if not hasProfiler() then return end
	for _, name in ipairs(profiledAddons) do
		profilerBaseline[name] = {}
		for _, metricName in ipairs(slowFrameMetrics) do profilerBaseline[name][metricName] = profilerMetric(name, metricName) end
	end
end

-- One line of JSON to paste into the AI chat: the game's profiler numbers for our addons and every measure.
-- CPU is a share of the game's frame time; slow frames and measures count since the load or /fp perf reset.
local function showPerformance()
	local report = { report = "Fika Planner performance", version = Planner.addonVersion,
		hudVersion = C_AddOns.GetAddOnMetadata("FikaHUD", "Version"),
		qolVersion = C_AddOns.GetAddOnMetadata("FikaQoL", "Version"),
		addonTweaksVersion = C_AddOns.GetAddOnMetadata("FikaAddonTweaks", "Version"), seconds = rounded(GetTime() - measuredSince),
		fps = rounded(GetFramerate()), isWindowShown = ForeverPlannerFrame and ForeverPlannerFrame:IsShown() or false,
		isAuctionHouseOpen = Planner.isAuctionHouseOpen, isInCombat = InCombatLockdown(), measures = {} }
	local summary
	if hasProfiler() then
		local metric = Enum.AddOnProfilerMetric
		local gameTime, addonsTime = C_AddOnProfiler.GetApplicationMetric(metric.SessionAverageTime), C_AddOnProfiler.GetOverallMetric(metric.SessionAverageTime)
		report.allAddonsCpuSinceStart = gameTime > 0 and rounded(addonsTime / gameTime * 100, 2) or 0
		UpdateAddOnMemoryUsage()
		for _, name in ipairs(profiledAddons) do
			local function cpuShare(metricValue)
				local game, addons = C_AddOnProfiler.GetApplicationMetric(metricValue), C_AddOnProfiler.GetOverallMetric(metricValue)
				local own = C_AddOnProfiler.GetAddOnMetric(name, metricValue)
				local total = game - addons + own
				return total > 0 and rounded(own / total * 100, 2) or 0
			end
			local addonReport = { cpuSinceStart = cpuShare(metric.SessionAverageTime), cpuNow = cpuShare(metric.RecentAverageTime),
				peakMsSinceStart = rounded(profilerMetric(name, "PeakTime"), 1), memoryKB = rounded(GetAddOnMemoryUsage(name)) }
			for _, metricName in ipairs(slowFrameMetrics) do
				local baseline = profilerBaseline[name] and profilerBaseline[name][metricName] or 0
				addonReport[metricName:gsub("^CountTime", "frames")] = profilerMetric(name, metricName) - baseline
			end
			report[name] = addonReport
		end
		local planner = report[addonName]
		summary = string.format("CPU %.2f%% since the game started, %.2f%% now; %d frames over 5 ms since the load or /fp perf reset.",
			planner.cpuSinceStart, planner.cpuNow, planner.framesOver5Ms)
	else
		summary = "this game client has no addon profiler; the report has our own measures only."
	end
	local measured = {}
	for _, measure in pairs(Planner.measures) do
		if measure.calls > 0 then measured[#measured + 1] = measure end
	end
	table.sort(measured, function(a, b) return a.totalMs > b.totalMs end)
	for index, measure in ipairs(measured) do
		report.measures[index] = { measure.label, measure.calls, rounded(measure.totalMs, 1), rounded(measure.peakMs, 2) }
	end
	Planner.Print(summary .. " Copy the report and paste it in the AI chat.")
	Planner.ShowCopyText(report)
end

SLASH_FOREVERPLANNER1 = "/fp"
SLASH_FOREVERPLANNER2 = "/planner"
SlashCmdList.FOREVERPLANNER = function(message)
	message = strtrim(message or ""):lower()
	if message == "minimap" then
		Planner.SetMinimapButtonHidden(not FikaPlannerDB.settings.isMinimapButtonHidden)
	elseif message == "macros" then
		Planner.ShowMacros()
	elseif message == "buy" then
		Planner.ShowQuickBuy()
	elseif message == "perf" then
		showPerformance()
	elseif message == "dump" then
		Planner.ShowLayoutDump()
	elseif message == "ah" then
		Planner.Print("the last messages to AH. Copy the report and paste it in the AI chat.")
		Planner.ShowCopyText(Planner.AuctionLogReport())
	elseif message == "listings" then
		Planner.Print("the known AH gear listings. Copy the report and paste it in the AI chat.")
		Planner.ShowCopyText(Planner.GearListingsReport())
	elseif message == "rolls" then
		Planner.ShowCopyText(Planner.RollReport())
	elseif message == "perf reset" then
		Planner.ResetMeasures()
		Planner.Print("performance counts reset.")
	else
		Planner.ToggleWindow()
	end
end
