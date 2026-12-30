-- The Professions tab: a card per planned profession on top, then two columns: the route (always the best path, by
-- rank) with the open step inside it, and the shopping list with one action button. Logic: Path.lua.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap

local lastOpenCount, lastPlanKey = 0, nil
-- The window's smallest body: the columns never get narrower than at this width.
local minBodyWidth = 1040 - 2 * gap
local leftShare = 0.58
-- History's list has six number columns, so it takes more.
local historyLeftShare = 0.64
-- Make gold buys for this many crafts until the stepper changes it.
local defaultGoldCrafts, maxGoldCrafts = 20, 999
-- The view switch's segments, saved per profession in windowState.professionViews (Skill up is nil).
local viewNames = { "path", "gold" }

-- Selects a recipe in the open profession window and puts a count in its Create box. The game answers
-- OpenRecipe a moment later and resets the box when it shows the recipe, so the count goes in after that.
local pendingCraft
local isCraftingPageHooked = false
local function selectRecipeInProfessionWindow(recipeID, craftCount)
	local craftingPage = ProfessionsFrame.CraftingPage
	if not isCraftingPageHooked then
		isCraftingPageHooked = true
		hooksecurefunc(craftingPage, "ValidateControls", Planner.Measured("hook:profession-controls", function(page)
			local recipeInfo = page.SchematicForm:GetRecipeInfo()
			if pendingCraft and GetTime() <= pendingCraft.untilTime and recipeInfo and recipeInfo.recipeID == pendingCraft.recipeID then
				page.CreateMultipleInputBox:SetValue(pendingCraft.count)
			end
		end))
	end
	pendingCraft = { recipeID = recipeID, count = craftCount, untilTime = GetTime() + 2 }
	C_TradeSkillUI.OpenRecipe(recipeID)
end

-- The best path takes milliseconds and AH events redraw several times a second. It is computed again at once when
-- the skill, goal, known recipes or what you own change; for new prices at most every 5 seconds.
local pathRefreshSeconds = 5
-- Two paths per redraw: yours (locked to its saved recipes) and the best one now, each in its own cache. The full tab
-- also has the best path of the other two speed buttons: only their time and gold show, so new prices wait longer.
local cachedPaths, isPathRedrawPending = {}, false
local measuredBestPath = Planner.Measured("path:best", function(context) return Planner.BestPath(context) end)
local measuredStepOptions = Planner.Measured("path:step-options", function(...) return Planner.StepOptions(...) end)
-- The open step's Instead rows, kept while the path and the open step stay the same. allOptionsShown: step keys whose
-- whole list is open.
local cachedOptions
local allOptionsShown = {}
-- Make gold rows whose chips are all shown, by row key.
local expandedGoldChips = {}
-- An order-free sum over id and count; known recipes are id = true.
local function addCounts(signature, counts)
	for id, count in pairs(counts) do
		local amount = type(count) == "number" and count or 1
		signature = (signature + (id * 1000003 + amount) * (amount + 7)) % 2147483647
	end
	return signature
end
-- The stock's part, kept while the stock is the same table (CollectOwnership makes a new one when the stock changes).
local stockSignature = {}
-- isStockLeftOut: for the speed buttons' paths, which do not follow every bag change.
local function pathSignature(context, planKey, isStockLeftOut)
	local stock = context.stock
	if stockSignature.stock ~= stock then
		stockSignature = { stock = stock, value = addCounts(addCounts(addCounts(0, stock.carriedBags), stock.bank), stock.inMail) }
	end
	local settings = FikaPlannerDB.settings
	local parts = { planKey, context.route.name, context.skill, context.professionMax, isStockLeftOut and 0 or stockSignature.value,
		addCounts(0, context.knownRecipes), addCounts(0, FikaPlannerDB.blockedRecipes), addCounts(0, context.boughtReagents or {}), settings.auctionSalesGear, settings.auctionSalesStackable,
		addCounts(0, FikaPlannerDB.auctionSalesByRecipe), settings.minSkillUpChance, FikaPlannerDB.craftHistory.version,
		settings.auctionMarginOverVendor, settings.neverListedMarkup, settings.maxCraftCost, tostring(settings.includeLimitedPatterns),
		tostring(settings.includeDropPatterns), tostring(settings.onlyCityTrainers), tostring(settings.skipPriceSpikes), tostring(Planner.DisenchantState()), Planner.WorkingOvertimeRank(), "log:" .. context.skillUpLog,
		Planner.gameReagentsVersion }
	parts[#parts + 1] = "goal:" .. (context.goal or "")
	parts[#parts + 1] = "speed:" .. context.secondCost .. "bought:" .. addCounts(0, context.boughtForPath or {})
	for name, other in pairs(context.professions or {}) do parts[#parts + 1] = name .. ":" .. other.rank .. ":" .. other.max end
	for _, locked in ipairs(context.lockedSteps or {}) do parts[#parts + 1] = locked.spellID .. (locked.makesKey or "") .. ":" .. locked.from .. ":" .. locked.to end
	-- Every path sees the variants your path makes (keptMakes), also the best path.
	for spellID, makes in pairs(context.keptMakes or {}) do
		for makerSpellID in pairs(makes) do parts[#parts + 1] = "kept:" .. spellID .. "+" .. makerSpellID end
	end
	return table.concat(parts, "|")
end
-- speedPaths.Pick leaves an entry with pickedFor: "yours" is the button's path as it showed, so the click changes no number;
-- "best" is planned anew. Both keep the age of the prices from before, so the next price redraw comes for all.
local function bestPath(context, planKey, cacheName)
	local signature, now = pathSignature(context, planKey), GetTime()
	local cachedPath = cachedPaths[cacheName]
	local pickedPrices
	if cachedPath and cachedPath.pickedFor then
		if cachedPath.pickedFor == planKey .. context.route.name then
			pickedPrices, cachedPath.signature = cachedPath, cachedPath.steps and signature
		end
		cachedPath.pickedFor = nil
	end
	if cachedPath and cachedPath.signature == signature then
		-- An AH search answer moves a price too, without a new price version.
		if cachedPath.priceVersion == Planner.priceVersion and cachedPath.searchCount == Planner.priceSearchCount then return cachedPath.steps end
		local age = now - cachedPath.computedAt
		if age < pathRefreshSeconds then
			if not isPathRedrawPending then
				isPathRedrawPending = true
				C_Timer.After(pathRefreshSeconds - age, function()
					isPathRedrawPending = false
					for _, cached in pairs(cachedPaths) do if not cached.owner then cached.computedAt = -math.huge end end
					Planner.RequestRefresh("prices")
				end)
			end
			return cachedPath.steps
		end
	end
	local steps, prices = measuredBestPath(context), pickedPrices or { computedAt = now, priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount }
	cachedPaths[cacheName] = { signature = signature, steps = steps, computedAt = prices.computedAt, priceVersion = prices.priceVersion, searchCount = prices.searchCount }
	return steps
end

-- The paths of the speed buttons that are not picked.
local speedPaths = { measuredPriced = Planner.Measured("path:priced", function(context) return Planner.BestPath(context) end), replanSeconds = 30 }
-- Which prices a cached path was planned with.
function speedPaths.PricesOf(cachedPath) return cachedPath.priceVersion .. ":" .. tostring(cachedPath.searchCount) end

-- Your own character's current step counts its planned crafts, on every button like on yours.
function speedPaths.CountCrafts(context, pathSteps, steps, isOwn)
	if not isOwn or not steps[1] then return end
	Planner.PlanStepCrafts({ pathSteps = pathSteps }, steps[1], context.skill, context.stock)
	Planner.LinkPlannedCrafts(context, steps)
end

-- The best paths of the speed buttons that are not picked, planned after the redraw, one a frame; the window redraws once
-- with all of them. By cache name, so a newer context takes the place of a waiting one.
do
	local waitingPlans = {}
	local function planNext()
		local cacheName, waiting = next(waitingPlans)
		if not cacheName then return end
		waitingPlans[cacheName] = nil
		if InCombatLockdown() or not Planner.ShownTabReads({ path = true }) then
			waitingPlans = {}
			return
		end
		local context, planKey = waiting.context, waiting.planKey
		local speedPlan, steps = {}, measuredBestPath(context)
		Planner.SavePath(speedPlan, steps)
		speedPaths.CountCrafts(context, speedPlan.pathSteps, steps, planKey == "self")
		cachedPaths[cacheName] = { pathSteps = speedPlan.pathSteps, pricedSteps = steps, speedSignature = pathSignature(context, planKey, true),
			signature = pathSignature(context, planKey), priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount,
			computedAt = GetTime(), owner = planKey .. context.route.name }
		cachedPaths[cacheName].pricedAt = speedPaths.PricesOf(cachedPaths[cacheName])
		if next(waitingPlans) then C_Timer.After(0, planNext) else Planner.RequestRefresh("path") end
	end
	function speedPaths.PlanLater(context, planKey, cacheName)
		local isIdle = next(waitingPlans) == nil
		local speedContext = {}
		for key, value in pairs(context) do speedContext[key] = value end
		waitingPlans[cacheName] = { context = speedContext, planKey = planKey }
		if isIdle then C_Timer.After(0, planNext) end
	end
end

-- A speed button's saved path (pathSteps) at the prices now, counted like yours: its steps locked, with only their
-- recipes, so it costs little.
function speedPaths.AtPricesNow(context, pathSteps, isOwn)
	local isInPath, recipes, pricedContext = {}, {}, {}
	for _, saved in ipairs(pathSteps) do isInPath[saved.spellID] = true end
	for _, recipe in ipairs(context.recipes) do
		if isInPath[recipe.spellID] then recipes[#recipes + 1] = recipe end
	end
	for key, value in pairs(context) do pricedContext[key] = value end
	pricedContext.lockedSteps, pricedContext.recipes, pricedContext.keptSpells = pathSteps, recipes, isInPath
	pricedContext.keptMakes = Planner.KeptMakes(pathSteps)
	pricedContext.pathReads = { reagents = context.pathReads.reagents, recipes = context.pathReads.recipes }
	local steps = speedPaths.measuredPriced(pricedContext)
	speedPaths.CountCrafts(pricedContext, pathSteps, steps, isOwn)
	return steps
end

-- The paths of the buttons that are not picked: { [speed key] = steps }, and whether all are planned. One new path a
-- frame, after this redraw; until then a button keeps its last one of this route. New prices plan them again when the tab
-- opens, else every 30 s; in between their money follows the prices together with your best path's.
function speedPaths.Read(pathContext, planKey, pathSpeed, isOpening)
	local speedSteps, isAllPlanned, owner = {}, true, planKey .. pathContext.route.name
	for _, speed in ipairs(Planner.pathSpeeds) do
		if speed ~= pathSpeed then
			local cacheName, speedContext = "speed " .. speed.key, {}
			for key, value in pairs(pathContext) do speedContext[key] = value end
			speedContext.secondCost, speedContext.stepCost = speed.secondCost, speed.stepCost
			-- Your swaps are in theirs too, the rest of your path never changes them.
			local swaps = pathContext.lockedSteps or {}
			speedContext.keptSpells, speedContext.keptMakes = {}, Planner.KeptMakes(swaps)
			for _, swap in ipairs(swaps) do speedContext.keptSpells[swap.spellID] = true end
			local cachedPath = cachedPaths[cacheName]
			if cachedPath and cachedPath.owner ~= owner then cachedPath = nil end
			if cachedPath and cachedPath.isLeft then
				cachedPath.speedSignature, cachedPath.isLeft = pathSignature(speedContext, planKey, true), nil
			end
			local isPlanned = cachedPath and cachedPath.speedSignature == pathSignature(speedContext, planKey, true)
			local isNewPrice = isPlanned and (cachedPath.priceVersion ~= Planner.priceVersion or cachedPath.searchCount ~= Planner.priceSearchCount)
			if not isPlanned or isNewPrice and (isOpening or GetTime() - cachedPath.computedAt >= speedPaths.replanSeconds)
				or isOpening and cachedPath.signature ~= pathSignature(speedContext, planKey) then
				speedPaths.PlanLater(speedContext, planKey, cacheName)
			end
			-- One planned for another goal or blacklist keeps its last numbers until its new plan is in.
			-- New stock is no reason: what you buy counts at what you paid.
			if isPlanned and cachedPath.pricedAt ~= speedPaths.PricesOf(cachedPaths.best) then
				cachedPath.pricedSteps = speedPaths.AtPricesNow(speedContext, cachedPath.pathSteps, planKey == "self")
				cachedPath.pricedAt = speedPaths.PricesOf(cachedPaths.best)
			end
			if cachedPath then cachedPath.isPlanned = isPlanned end
			isAllPlanned = isAllPlanned and isPlanned
			speedSteps[speed.key] = cachedPath and cachedPath.pricedSteps
		end
	end
	return speedSteps, isAllPlanned
end

-- A path as Switch to better path and the hidden speed buttons compare it: what you bought for yours is paid, as in the
-- best path (planContext). Kept per saved path (pathSteps) while its shown steps are the same.
function speedPaths.ToCompare(planContext, pathSteps, steps, isOwn)
	speedPaths.compared = speedPaths.compared or setmetatable({}, { __mode = "k" })
	local compared, crafts, bought = speedPaths.compared[steps], steps[1] and steps[1].plannedCrafts, addCounts(0, planContext.boughtForPath)
	if not (compared and compared.crafts == crafts and compared.bought == bought) then
		compared = { crafts = crafts, bought = bought, steps = speedPaths.AtPricesNow(planContext, pathSteps, isOwn) }
		speedPaths.compared[steps] = compared
	end
	return compared.steps
end

-- Takes a speed's path as yours, as its button shows it. The one you leave (yourSteps) stays on its button, unless a
-- better one waits for it or it breaks your settings (isYoursKept false): then it is planned anew. So is the picked one
-- when its button waits for a plan.
function speedPaths.Pick(routePlan, speedKey, yourSteps, isYoursKept, owner)
	local best, picked = cachedPaths.best, cachedPaths["speed " .. speedKey]
	local left = { owner = owner, pathSteps = routePlan.pathSteps, pricedSteps = yourSteps, computedAt = GetTime() }
	if isYoursKept then
		left.isLeft, left.pricedAt = true, speedPaths.PricesOf(best)
		left.signature, left.priceVersion, left.searchCount = best.signature, best.priceVersion, best.searchCount
	end
	cachedPaths["speed " .. Planner.PathSpeed(routePlan).key] = left
	local function atPricesBefore(steps)
		return { pickedFor = owner, steps = steps, computedAt = best.computedAt, priceVersion = best.priceVersion, searchCount = best.searchCount }
	end
	routePlan.speed, routePlan.pathSteps = speedKey, {}
	if picked and picked.owner == owner and picked.isPlanned then
		routePlan.pathSteps, cachedPaths.yours = picked.pathSteps, atPricesBefore(picked.pricedSteps)
	end
	cachedPaths.best = atPricesBefore(nil)
end

-- Each option plans the whole route again, so they are worked out only for the open step, once per path.
local function stepOptions(context, steps, openStep)
	local key = Planner.StepKey(openStep)
	if cachedOptions and cachedOptions.steps == steps and cachedOptions.key == key then
		return cachedOptions.options, cachedOptions.unpricedNames, cachedOptions.blockedRecipes
	end
	local options, unpricedNames, blockedRecipes = measuredStepOptions(context, steps, openStep)
	cachedOptions = { steps = steps, key = key, options = options, unpricedNames = unpricedNames, blockedRecipes = blockedRecipes }
	return options, unpricedNames, blockedRecipes
end

local function professionRoute(profession)
	return profession.routeKey and Planner.routes[profession.routeKey]
end

-- What blocks a profession, or that it is done: "Artisan at level 35", "Expert ready", "Done". For the card's
-- tooltip and the amber end of its skill bar.
local function professionStatus(profession, route, level)
	if not route then return nil end
	local skill = profession.rank
	local stepIndex = Planner.FindStepIndex(route, skill)
	if not stepIndex then return "Done", "green" end
	local nextRank = Planner.NextRank(route, profession.max)
	if not nextRank then return nil end
	local gate = Planner.RankGate(nextRank, profession, level)
	local rankName = profession.max == 0 and "Learn it" or nextRank.name
	if gate.state == "ready" and skill >= profession.max then
		return profession.max == 0 and "Ready to learn" or (rankName .. " ready"), "green"
	end
	if skill < profession.max then return nil end
	if gate.level then return rankName .. " at level " .. gate.level, "amber" end
	return rankName .. " at skill " .. gate.skill, "amber"
end

-- The rank a profession has: the route's rank whose cap is the profession's.
local function rankNameOf(profession, route)
	for _, rank in ipairs(route and route.ranks or {}) do
		if rank.maxSkill == profession.max then return rank.name end
	end
end

local lineCount = Style.LineCount

-- "just now", "3 min ago", "2 h ago".
local function agoText(seconds)
	if seconds < 60 then return "just now" end
	if seconds < 3600 then return math.floor(seconds / 60) .. " min ago" end
	return math.floor(seconds / 3600) .. " h ago"
end

local function textWidth(measure, text)
	return math.ceil(Style.StringWidth(measure, text))
end

----------------------------------------------------------------------------------------------------
-- Money: one coin with two decimals
----------------------------------------------------------------------------------------------------
-- A net cost shown as the profit: red with "-", green with "+". cost below 0 is a profit, like the path's costs.
local function costText(cost)
	if not cost then return Style.Colorize("amber", "No price") end
	return Style.GoldText(-cost, "profit")
end

-- "47 h", "10 min".
local function cooldownHoursText(hours)
	if hours >= 1 then return math.floor(hours + 0.5) .. " h" end
	return math.floor(hours * 60 + 0.5) .. " min"
end

-- A plan menu row for a tracked cooldown: its icon and "Transmute · 47 h", the best profit per day and per use, and
-- its tooltip on hover. profession: { rank } of the planned character, nil for a Legacy perk.
local function cooldownChoice(tracked, record, profession)
	local tooltip = Planner.CooldownTooltip(tracked, record, profession, time())
	local best = tooltip.best
	local look = { onEnter = function(row) Planner.ShowCooldownTooltip(row, tooltip) end }
	if tracked.yields then
		look.subIcon = C_Item.GetItemIconByID(tracked.yields.items[1].itemID)
		look.sub = tracked.yields.min .. " to " .. tracked.yields.max .. " " .. tracked.yields.noun .. " · " .. tracked.cooldownText
	else
		look.subIcon = Planner.CooldownIcon(tracked)
		look.sub = tracked.name .. " · " .. (best and cooldownHoursText(best.hours) or tracked.cooldownText)
	end
	if best then
		look.right = Planner.ProfitRangeText(best.low * 24 / best.hours, best.high * 24 / best.hours) .. "/day"
		local perUse = Style.GoldText(best.low, "profit")
		if best.high ~= best.low then perUse = perUse .. " to " .. Style.GoldText(best.high, "profit") end
		look.rightSub = perUse .. (tracked.yields and " a use" or " a craft")
	else
		look.right = Style.Colorize("amber", "No price")
	end
	return look, best and best.high / best.hours or -math.huge
end

-- Every profession you can still plan, best cooldown profit per day first, then Dedicated Study as a dim Legacy perk
-- line (no pick), then the planned ones to drop.
local function planMenu(menu, onPlan)
	local plan = Planner.ResolvePlan()
	local plannedRoutes = plan.plannedRoutes
	local record = plan.character or FikaPlannerDB.characters[UnitGUID("player")] or {}
	local listedRouteKeys = {}
	for _, profession in ipairs(plan.professions) do
		if profession.routeKey then listedRouteKeys[profession.routeKey] = true end
	end
	local choices = {}
	for _, routeKey in ipairs(Planner.SortedRouteKeys()) do
		if not listedRouteKeys[routeKey] then
			local look, perHour = { sub = " " }, -math.huge
			for _, tracked in ipairs(Planner.trackedCooldowns) do
				if tracked.profession == routeKey then look, perHour = cooldownChoice(tracked, record, { rank = 0 }) end
			end
			look.icon = Planner.routes[routeKey].icon
			choices[#choices + 1] = { routeKey = routeKey, look = look, perHour = perHour }
		end
	end
	table.sort(choices, function(left, right)
		if left.perHour ~= right.perHour then return left.perHour > right.perHour end
		return left.routeKey < right.routeKey
	end)
	for _, choice in ipairs(choices) do
		local routeName = Planner.routes[choice.routeKey].name
		menu:AddChoice(routeName, function()
			plannedRoutes[choice.routeKey] = true
			Planner.planVersion = Planner.planVersion + 1
			onPlan(routeName)
		end, choice.look)
	end
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		if tracked.yields then
			if #choices > 0 then menu:AddSeparator() end
			menu:AddCaption("Legacy perk")
			local look = cooldownChoice(tracked, record, nil)
			menu:AddInfo(tracked.name, { icon = C_Spell.GetSpellTexture(tracked.spellIDs[1]), detail = look.sub, right = look.right, onEnter = look.onEnter })
		end
	end
	for routeKey in pairs(plannedRoutes) do
		if listedRouteKeys[routeKey] then
			menu:AddButton("Stop planning " .. Planner.routes[routeKey].name, function()
				plannedRoutes[routeKey] = nil
				Planner.planVersion = Planner.planVersion + 1
				onPlan(nil)
			end)
		end
	end
end

-- How a recipe is learned, as a short line: "Known", "Trainer · 4.50", "Vendor 1.24", "AH pattern 6.50", "Pattern in
-- your bags", a hard pattern in amber ("Limited vendor 6.84", "Drop", "Quest"), plus "needs skill 205" in amber while
-- the profession is below the recipe's learn skill.
local function learnText(recipe, isKnown, stock, skill)
	if isKnown then return Style.Colorize("green", "Known") end
	local needs = skill < Planner.LearnSkill(recipe) and (" · " .. Style.Colorize("amber", "needs skill " .. Planner.LearnSkill(recipe))) or ""
	if recipe.patternItemID then
		if (stock.inMail[recipe.patternItemID] or 0) > 0 then return "Pattern in your mail" .. needs end
		if (stock.carriedBags[recipe.patternItemID] or 0) + (stock.bank[recipe.patternItemID] or 0) > 0 then return "Pattern in your bags" .. needs end
	end
	if recipe.learn == "ah" then
		local price = Planner.ItemAuctionPrice(recipe.patternItemID)
		return "AH pattern " .. (price and Style.GoldText(price) or Style.Colorize("amber", "No price")) .. needs
	end
	if Planner.IsHardPattern(recipe) then
		local firstSource = recipe.sources and recipe.sources[1]
		local hardText = recipe.cost and ("Limited vendor " .. Style.GoldText(recipe.cost)) or (firstSource.kind == "quest" and "Quest" or "Drop")
		return Style.Colorize("amber", hardText) .. needs
	end
	if recipe.learn == "vendor" or recipe.learn == "bop" then return "Vendor " .. Style.GoldText(recipe.cost or 0) .. needs end
	return "Trainer" .. ((recipe.cost or 0) > 0 and (" · " .. Style.GoldText(recipe.cost)) or "") .. needs
end

-- Where a recipe is learned, for the step's tooltip: "Trainer: Hahrana Ironhide, Camp Mojache, Feralas 74.4 43.1".
local learnPlaceLabels = { trainer = "Trainer", vendor = "Vendor", bop = "Vendor", ah = "Pattern" }
-- Made below, with the money of a craft; the blacklist tooltip uses it too.
local craftMoney

-- Where a hard pattern comes from, as tooltip lines: each vendor with its price and one stock line, each drop with its
-- chance, each quest. A data vendor recipe whose vendor showed a stock limit has its own vendor only.
local function patternSourceLines(recipe)
	local lines, stocks, vendorCount = {}, {}, 0
	for _, source in ipairs(recipe.sources or { { kind = "vendor", name = recipe.where, cost = recipe.cost } }) do
		local where = source.place and (source.name .. ", " .. source.place) or source.name
		if source.kind == "vendor" then
			lines[#lines + 1] = { where, Style.GoldText(source.cost) }
			vendorCount = vendorCount + 1
			stocks[source.stock or -1] = true
		elseif source.kind == "drop" then
			lines[#lines + 1] = { where, source.chance and string.format("%g%%", source.chance) }
		else
			lines[#lines + 1] = { "Quest: " .. where }
		end
	end
	if vendorCount > 0 then
		local stock = next(stocks)
		local isOneStock = next(stocks, stock) == nil and stock > 0
		local stockText = isOneStock and (stock .. " in stock" .. (vendorCount > 1 and " at each" or "")) or "Limited stock"
		table.insert(lines, vendorCount + 1, { stockText, nil, "textDim" })
	end
	return lines
end

----------------------------------------------------------------------------------------------------
-- The profession cards
----------------------------------------------------------------------------------------------------
local cardMinHeight, cardIconSize, plusCardWidth = 40, 24, 56
local cardTextX = 10 + cardIconSize + 10
local maxSkill = 300

-- How a rank is learned when it is not at a trainer: "Quest: Clamlette Surprise", "Book: Expert Cookbook".
local function rankLearnText(rank)
	return rank.learnBy == "quest" and ("Quest: " .. rank.quest) or ("Book: " .. rank.items[1].name)
end

local function createProfessionCard(parent, onClick)
	local card = CreateFrame("Button", nil, parent)
	-- The picked card: a 2 px gold ring, the ring's fill under the card's own fill (frames below the card's level).
	card:SetFrameLevel(parent:GetFrameLevel() + 3)
	local ringFrame = CreateFrame("Frame", nil, card)
	ringFrame:SetAllPoints()
	ringFrame:SetFrameLevel(parent:GetFrameLevel() + 1)
	local ring = Style.RoundedFill(ringFrame, Style.radius.card)
	local innerFrame = CreateFrame("Frame", nil, card)
	innerFrame:SetPoint("TOPLEFT", 2, -2)
	innerFrame:SetPoint("BOTTOMRIGHT", -2, 2)
	innerFrame:SetFrameLevel(parent:GetFrameLevel() + 2)
	local inner = Style.RoundedFill(innerFrame, Style.radius.control)
	card.selection = {}
	function card.selection:SetShown(isShown)
		self.shown = isShown
		ring:SetColor(isShown and "gold" or "panel", 1)
		inner:SetColor(isShown and "panel2" or "panel", 1)
	end
	-- The hover has the card's own corners: the shared control radius would show past them.
	card.highlight = Style.RoundedFill(card, Style.radius.card, "HIGHLIGHT")
	card.highlight:SetShown(false)
	card.highlight:SetColor("white", 0.03)
	card:HookScript("OnEnter", function(self) self.highlight:SetShown(true) end)
	card.icon = Style.Icon(card, cardIconSize)
	card.icon:SetPoint("LEFT", 10, 0)
	-- On the picked card of your own profession the icon opens the profession window.
	card.openButton = Planner.CreateOpenProfessionButton(card, cardIconSize)
	card.openButton:SetPoint("CENTER", card.icon)
	card.name = Style.Wrap(Style.Text(card, Style.size.body, "text", true), 2)
	card.rank = Style.Text(card, Style.size.caption, "textDim")
	card.skill = Style.Text(card, Style.size.body, "text", true)
	card.skillMax = Style.Text(card, Style.size.caption, "faint")
	card:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick(self.profession)
	end)
	Style.SetTooltip(card, function(self)
		local lines = {}
		if self.statusText then lines[#lines + 1] = Style.Colorize(self.statusColor, self.statusText) end
		local profession, route = self.profession, professionRoute(self.profession)
		local nextRank = route and Planner.NextRank(route, profession.max)
		if nextRank then
			lines[#lines + 1] = string.format("Next: %s, to %d", nextRank.name, nextRank.maxSkill)
			if nextRank.learnBy then lines[#lines + 1] = rankLearnText(nextRank) end
			lines[#lines + 1] = Planner.TrainerLines(route, nextRank)
			lines[#lines + 1] = string.format("Skill %d · level %d", nextRank.learnSkill, nextRank.level)
		end
		if #lines == 0 then return nil end
		return profession.name, table.concat(lines, "\n")
	end)
	return card
end

-- The width a card wants: icon, name, rank and skill on one line.
local function professionCardWidth(profession, measures)
	local route = professionRoute(profession)
	local rankText = route and rankNameOf(profession, route) or (not route and not profession.isPoisons and "No path yet") or nil
	-- Poisons has no skill to show: the client lists it with no profession.
	local skillWidth = profession.isPoisons and 0 or textWidth(measures.bodySemibold, tostring(profession.rank)) + 4 + textWidth(measures.caption, "/ " .. maxSkill)
	local rankWidth = rankText and (10 + textWidth(measures.caption, rankText)) or 0
	return cardTextX + textWidth(measures.bodySemibold, profession.name) + rankWidth + 16 + skillWidth + 12
end

-- Fills a card at this width and returns its height. One line when it fits: name, rank and skill, the skill amber while
-- it waits for the next rank; a narrow card drops the rank (it is in the tooltip), then wraps the name.
local function fillProfessionCard(card, profession, level, isSelected, width, measures, isOwnPlan)
	card.profession = profession
	card.selection:SetShown(isSelected)
	card.icon:SetIcon(profession.icon)
	local route = professionRoute(profession)
	-- Fishing has no profession window to open.
	local isOpenable = isSelected and isOwnPlan and not profession.isPlanned and not (route and route.isGathering)
	card.icon:SetShown(not isOpenable)
	card.openButton:SetShown(isOpenable)
	if isOpenable then card.openButton:SetProfession(profession) end
	card.statusText, card.statusColor = professionStatus(profession, route, level)
	local rankText = route and rankNameOf(profession, route) or (not route and not profession.isPoisons and "No path yet") or nil
	card.skill:SetShown(not profession.isPoisons)
	card.skillMax:SetShown(not profession.isPoisons)
	card.skill:SetText(tostring(profession.rank))
	Style.SetTextColor(card.skill, card.statusColor == "amber" and "amber" or "text")
	-- The trained cap, not 300: everyone knows 300 is the end.
	card.skillMax:SetText("/ " .. (profession.max > 0 and profession.max or maxSkill))
	local skillWidth = profession.isPoisons and 0 or textWidth(measures.bodySemibold, tostring(profession.rank)) + 4 + textWidth(measures.caption, card.skillMax:GetText())
	local nameWidth = textWidth(measures.bodySemibold, profession.name)
	local rankWidth = rankText and (10 + textWidth(measures.caption, rankText)) or 0
	local right = width - 12
	local isRankShown = rankText ~= nil and cardTextX + nameWidth + rankWidth + 16 + skillWidth <= right
	local nameRoom = right - skillWidth - 16 - cardTextX
	local nameLines = lineCount(measures.bodySemibold, profession.name, nameRoom) > 1 and 2 or 1
	local height = math.max(cardMinHeight, nameLines * 20 + 20)
	card.name:SetText(profession.name)
	card.name:ClearAllPoints()
	-- Centered, so a card stays centered when its row is taller (another card's name wraps).
	card.name:SetPoint("LEFT", cardTextX, 0)
	card.name:SetWidth(math.min(nameWidth + 1, nameRoom))
	card.name:SetHeight(nameLines * 20)
	card.rank:SetShown(isRankShown)
	if isRankShown then
		card.rank:SetText(rankText)
		card.rank:ClearAllPoints()
		card.rank:SetPoint("BOTTOMLEFT", card.name, "TOPLEFT", nameWidth + 10, -17)
	end
	card.skillMax:ClearAllPoints()
	card.skillMax:SetPoint("BOTTOMRIGHT", card.name, "TOPLEFT", right - cardTextX, -(16 + (nameLines - 1) * 20))
	card.skill:ClearAllPoints()
	card.skill:SetPoint("BOTTOMRIGHT", card.skillMax, "BOTTOMLEFT", -4, -1)
	card:SetSize(width, height)
	card:Show()
	return height
end

-- The dashed "+" card: the plan menu.
local function createPlusCard(parent, generator)
	local button = Style.GlyphMenuButton(parent, "plus", generator)
	button:SetWidth(plusCardWidth)
	Style.SetGlyph(button.glyph, "plus", "gold")
	button.glyph:SetSize(18, 18)
	-- No glyph recolor (it stays gold), but the same faint hover as a profession card.
	button:SetScript("OnEnter", function(self) self.highlight:SetShown(true) end)
	button:SetScript("OnLeave", nil)
	button.highlight:SetColor("white", 0.03)
	button.dashes = {}
	function button:Dash(width, height)
		local index = 0
		local function dash(point, x, y, dashWidth, dashHeight)
			index = index + 1
			local part = self.dashes[index] or Style.Fill(self, "BORDER", "white", 0.2)
			self.dashes[index] = part
			part:ClearAllPoints()
			part:SetPoint(point, x, y)
			part:SetSize(dashWidth, dashHeight)
			part:Show()
		end
		for x = 0, width - 4, 8 do
			dash("TOPLEFT", x, 0, 4, 1)
			dash("BOTTOMLEFT", x, 0, 4, 1)
		end
		for y = 0, height - 4, 8 do
			dash("TOPLEFT", 0, -y, 1, 4)
			dash("TOPRIGHT", 0, -y, 1, 4)
		end
		for extra = index + 1, #self.dashes do self.dashes[extra]:Hide() end
	end
	return button
end

----------------------------------------------------------------------------------------------------
-- The game's skill-up colors
----------------------------------------------------------------------------------------------------
local skillColorOrder = { "orange", "yellow", "skillGreen", "gray" }

local function percentText(chance)
	return math.floor(chance * 100 + 0.5) .. "%"
end

-- The setting a step of your path breaks (Planner.SettingsBreak), in the settings panel's words.
local function settingsBreakText(broken)
	local settings = FikaPlannerDB.settings
	if broken == "spike" then return "Price spike" end
	if broken == "cost" then return "Over " .. (settings.maxCraftCost / 10000) .. "g to make" end
	if broken == "chance" then return "Under " .. percentText(settings.minSkillUpChance) .. " skill-up chance" end
	if broken == "trainer" then return "Trainer outside cities" end
	if broken == "vendor" then return "Vendor outside cities" end
	if broken == "limited" then return "Vendor pattern with limited stock" end
	return "Pattern from drops and quests"
end


----------------------------------------------------------------------------------------------------
-- Right-click on a recipe row at the open AH: the crafted item's name, not exact, so its pattern is listed too.
----------------------------------------------------------------------------------------------------
local function searchCraftAtAuction(recipe)
	if recipe then Planner.SearchItemAtAuction(recipe.itemID, recipe.name) end
end

-- A route step or Make gold row, closed or open.
local function searchRowCraftAtAuction(data)
	if data.kind == "gold" then searchCraftAtAuction(data.recipe)
	elseif data.kind == "step" then searchCraftAtAuction({ itemID = data.step.itemID, name = data.step.recipe })
	elseif data.kind == "done" then searchCraftAtAuction(data.row.recipe)
	elseif data.kind == "doneLearned" then Planner.SearchItemAtAuction(data.row.itemID) end
end

----------------------------------------------------------------------------------------------------
-- Parts of a row that only show a tooltip
----------------------------------------------------------------------------------------------------
-- The row stays lit (and keeps its ban badge) while the mouse is on a part of it that takes the mouse.
local function lightRow(row, isLit)
	if not row then return end
	if isLit then
		row.highlight:SetShown(true)
		row:LockHighlight()
	else
		row:UnlockHighlight()
	end
	if row.SetBanShown and (isLit or not row:IsMouseOver()) then row:SetBanShown(isLit) end
end

-- A tooltip part on a row: a click on it is the row's click. getRow() returns the row, or nil. Call it after the
-- part's own OnEnter and OnLeave are set.
local function passToRow(part, getRow)
	part:SetScript("OnMouseUp", function(self, button)
		-- A part with its own item (an icon) searches that item at AH instead of the row's craft.
		if button == "RightButton" and self.itemID and Planner.SearchItemAtAuction(self.itemID) then return end
		local row = getRow()
		if row and self:IsMouseOver() then row:Click(button) end
	end)
	part:HookScript("OnEnter", function() lightRow(getRow(), true) end)
	part:HookScript("OnLeave", function() lightRow(getRow(), false) end)
end

----------------------------------------------------------------------------------------------------
-- The blacklist button of a recipe row
----------------------------------------------------------------------------------------------------
-- The ban badge inside the row's top-left corner, so the list's edge never cuts it, shown while the mouse is on the
-- row. Nothing moves when it shows, so the mouse never leaves what it is on. onBan() opens the blacklist dialog.
local function addBanButton(row, onBan)
	local button = CreateFrame("Button", nil, row)
	button:SetSize(20, 20)
	button:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -2)
	button:SetFrameLevel(row:GetFrameLevel() + 5)
	Style.Pill(button, 20, "panel2", 1)
	button.fill = CreateFrame("Frame", nil, button)
	button.fill:SetSize(16, 16)
	button.fill:SetPoint("CENTER")
	button.pill = Style.Pill(button.fill, 16, "redHi", 1)
	Style.Glyph(button.fill, "ban", 10, "ink"):SetPoint("CENTER")
	button:Hide()
	button:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onBan()
	end)
	local function setShown(isShown) button:SetShown(isShown and row.canBan or false) end
	row.SetBanShown = function(_, isShown) setShown(isShown) end
	row:HookScript("OnEnter", function() setShown(true) end)
	row:HookScript("OnLeave", function() if not button:IsMouseOver() then setShown(false) end end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Blacklist", 1, 1, 1)
		Style.ShowTooltip()
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
		if not row:IsMouseOver() then setShown(false) end
	end)
	row.banButton = button
	return button
end

----------------------------------------------------------------------------------------------------
-- Recipe chips: how a recipe is learned, the same chips in every place
----------------------------------------------------------------------------------------------------
local chipHeight, chipGap = 24, 6

-- A recipe's camp tool (Tanning Rack, Sewing Machine) for its chip, route pill and Needs row: { tool, auctionPrice,
-- needsSkill, tooltip, tooltipBody }, nil without one. needsSkill: placing it takes more than your skill.
local function campToolInfo(recipe, skill)
	local tool = Planner.CampTool(recipe)
	if not tool then return nil end
	local needsSkill = (skill or 0) < tool.skill
	local auctionPrice = Planner.ItemAuctionPrice(tool.itemID)
	local lines = { "Used up when placed at a campfire",
		"AH " .. (auctionPrice and Style.GoldText(auctionPrice) or Style.Colorize("amber", "No price")) }
	if needsSkill then lines[#lines + 1] = Style.Colorize("amber", "Requires " .. tool.profession .. " " .. tool.skill) end
	if tool.blueprintFrom then lines[#lines + 1] = "Blueprint drops from " .. tool.blueprintFrom end
	return { tool = tool, auctionPrice = auctionPrice, needsSkill = needsSkill, tooltip = tool.name, tooltipBody = table.concat(lines, "\n") }
end

-- A bop pattern's stock at one vendor: nil once the game showed no limit, else { stock, isSeen }. Until the game showed
-- it, it reads "Limited?": Wowhead's stock is wrong both ways, and stock is nil when Wowhead has none.
local function vendorStockState(recipe, source)
	if recipe.learn ~= "bop" then return nil end
	local stock, isSeen = Planner.PatternVendorStock(recipe, source)
	if isSeen and not stock then return nil end
	return { stock = stock, isSeen = isSeen }
end

local function limitedText(state) return state.isSeen and "Limited" or "Limited?" end

-- The stock line of a limited pattern's tooltip.
local function limitedLine(state)
	if state.isSeen then
		return state.stock == 0 and "Limited stock: sold out at your last visit" or ("Limited stock: " .. state.stock .. " seen at the vendor")
	end
	if state.stock then return "Wowhead says " .. state.stock .. " in stock, not seen in game yet" end
	return "May have limited stock: not seen in game yet"
end

-- A vendor source's map spot for a pin, nil without one.
local function sourcePlace(source)
	return source.x and { name = source.name, zone = source.place, x = source.x, y = source.y } or nil
end

-- The chips of a recipe: { kind, glyph, text, place, tooltip } each. BoP first, then the sources cheapest first;
-- known or a pattern you have is one chip. skill: an amber "Skill 205" last while the profession is below it. Its camp
-- tool is the last chip.
local learnChips
local function recipeChips(recipe, isKnown, stock, route, skill)
	local chips = learnChips(recipe, isKnown, stock, route, skill)
	local info = campToolInfo(recipe, skill)
	if info then
		chips[#chips + 1] = { kind = info.needsSkill and "amber" or "neutral", group = info.tool.itemID, tooltip = info.tooltip, tooltipBody = info.tooltipBody,
			text = info.tool.name .. " · AH " .. (info.auctionPrice and Style.GoldText(info.auctionPrice) or Style.Colorize("amber", "No price")) }
	end
	return chips
end

function learnChips(recipe, isKnown, stock, route, skill)
	local chips = {}
	local needs = skill and skill < Planner.LearnSkill(recipe) and { kind = "amber", text = "Skill " .. Planner.LearnSkill(recipe) } or nil
	if isKnown then return { { kind = "green", glyph = "check", text = "Known" } } end
	local patternID = recipe.patternItemID
	if patternID and (stock.inMail[patternID] or 0) > 0 then
		chips[1] = { kind = "amber", glyph = "mail", text = "Pattern in your mail" }
	elseif patternID and (stock.carriedBags[patternID] or 0) > 0 then
		chips[1] = { kind = "green", glyph = "check", text = "Pattern in your bags" }
	elseif patternID and (stock.bank[patternID] or 0) > 0 then
		chips[1] = { kind = "amber", text = "Pattern in your bank" }
	end
	if chips[1] then
		chips[1].isHeld = true
		chips[#chips + 1] = needs
		return chips
	end
	local sources = {}
	if recipe.learn == "trainer" then
		local trainer = route and Planner.FirstTrainer(route, nil, recipe) or { name = Planner.PlaceName(recipe.where or "Trainer") }
		local cost = recipe.cost or 0
		sources[1] = { kind = "neutral", glyph = "pin", text = trainer.name .. (cost > 0 and (" " .. Style.GoldText(cost)) or ""), price = cost, where = trainer.name, zone = trainer.where,
			spot = trainer.x and trainer or nil,
			place = trainer.x and trainer or nil, tooltip = trainer.where and (trainer.name .. ", " .. trainer.where) }
	elseif recipe.learn == "vendor" or recipe.learn == "bop" then
		for _, source in ipairs(recipe.sources or { { kind = "vendor", name = recipe.where and recipe.where:match("^([^,]+)"), cost = recipe.cost } }) do
			if source.kind == "vendor" then
				local place = sourcePlace(source) or (not source.place and Planner.PlaceFromWhere(recipe.where)) or nil
				local state = vendorStockState(recipe, source)
				local zone = source.place or (place and place.zone) or (recipe.where and Planner.PlaceName(recipe.where):match(",%s*([^,]+)$"))
				sources[#sources + 1] = { kind = state and "amber" or "neutral", glyph = "pin",
					text = source.name .. " " .. Style.GoldText(source.cost or 0) .. (state and (" · " .. limitedText(state)) or ""), price = source.cost or 0, place = place,
					where = source.name, zone = zone, spot = place,
					tooltip = (source.place and (source.name .. ", " .. source.place)) or (recipe.where and Planner.PlaceName(recipe.where)),
					tooltipBody = state and limitedLine(state) or nil }
			elseif source.kind == "drop" then
				if not sources.hasDrop then
					sources.hasDrop = true
					sources[#sources + 1] = { kind = "neutral", glyph = "skull", text = "Drop", price = math.huge, tooltip = source.name .. (source.place and (", " .. source.place) or ""),
						where = "Drop: " .. source.name, zone = source.place and (source.place .. (source.chance and (" · " .. source.chance .. "%") or "")) }
				end
			else
				sources[#sources + 1] = { kind = "neutral", glyph = "quest", text = "Quest", price = math.huge, tooltip = source.name .. (source.place and (", " .. source.place) or ""),
					where = "Quest: " .. source.name, zone = source.place }
			end
		end
	end
	-- The game knows a pattern binds even where the data does not. A pattern that does not bind sells at AH too.
	local isBound = recipe.learn == "bop" or (patternID and select(14, C_Item.GetItemInfo(patternID)) == 1)
	if patternID and not isBound and recipe.learn ~= "trainer" then
		local auctionPrice = Planner.ItemAuctionPrice(patternID)
		if auctionPrice or recipe.learn == "ah" then
			sources[#sources + 1] = { kind = "neutral", glyph = "coin", price = auctionPrice or math.huge, where = "AH", isNoPrice = not auctionPrice,
				text = "AH " .. (auctionPrice and Style.GoldText(auctionPrice) or Style.Colorize("amber", "No price")) }
		end
	end
	table.sort(sources, function(left, right)
		if left.price ~= right.price then return left.price < right.price end
		return left.text < right.text
	end)
	if isBound then chips[1] = { kind = "red", glyph = "link", text = "BoP", tooltip = "Binds on pickup, never at AH" } end
	for _, source in ipairs(sources) do chips[#chips + 1] = source end
	-- A pattern's chips are one pill that starts with the pattern's icon, so they read as the pattern's, not the craft's.
	if patternID and recipe.learn ~= "trainer" then
		for _, chip in ipairs(chips) do chip.group = patternID end
	end
	chips[#chips + 1] = needs
	return chips
end

-- How the crafted item did at AH (AuctionResults.lua): a coin and how many sold, a back arrow and how many came back
-- unsold. Nil without any results. isAlways: a tight row shows it next to its first chip, never behind "+N".
local function resultsChip(itemID)
	local results = Planner.AuctionResults(itemID)
	if not results then return nil end
	local unsold = results.expired + results.cancelled
	local soldColor = results.sold > 0 and "green" or "faint"
	local friends = results.players - (results.hasOwn and 1 or 0)
	local who = (results.hasOwn and "you" or "") .. ((results.hasOwn and friends > 0) and " and " or "")
		.. (friends > 0 and (friends .. (friends == 1 and " friend" or " friends")) or "")
	return { kind = "neutral", glyph = "coin", glyphColor = soldColor, text = Style.Colorize(soldColor, tostring(results.sold)),
		unsold = unsold > 0 and tostring(unsold) or nil, isAlways = true,
		tooltip = results.sold .. " sold at AH" .. (unsold > 0 and (", " .. unsold .. " unsold") or ""),
		tooltipBody = (unsold > 0 and ("Unsold: " .. results.expired .. " expired, " .. results.cancelled .. " cancelled\n") or "")
			.. "Last 60 days: " .. who }
end

-- The width of a chip: its label, a glyph, the pill's ends; the first chip of a pattern's pill also its icon; a
-- results chip also its back arrow and unsold count.
local patternIconRoom = 4 + 18
local function chipWidth(measure, chip, isGroupStart)
	if chip.text == "" then return 32 end
	return textWidth(measure, chip.text) + (chip.glyph and 18 or 0) + 20 + (isGroupStart and patternIconRoom or 0)
		+ (chip.unsold and (10 + 12 + 4 + textWidth(measure, chip.unsold)) or 0)
end

-- A pattern's chips side by side as one pill: whether chip index joins the one before and the one after it.
local function chipJoins(shown, index)
	local group = shown[index].group
	local before, after = shown[index - 1], shown[index + 1]
	return group ~= nil and before ~= nil and before.group == group, group ~= nil and after ~= nil and after.group == group
end

-- The width from chip index to the end of its pattern's pill, so the pill wraps as a whole.
local function groupWidth(measure, shown, index)
	local width = chipWidth(measure, shown[index], true)
	local after = index + 1
	while shown[after] and shown[after].group == shown[index].group do
		width = width + chipWidth(measure, shown[after])
		after = after + 1
	end
	return width
end

local function createRecipeChip(parent)
	local chip = CreateFrame("Button", nil, parent)
	chip:SetHeight(chipHeight)
	chip.pill = Style.Pill(chip, chipHeight, "white", 0.05)
	chip.glyph = Style.Glyph(chip, "pin", 12, "textDim")
	chip.glyph:SetPoint("LEFT", 10, 0)
	chip.label = Style.Text(chip, Style.size.caption, "textDim")
	chip.separator = Style.Fill(chip, "ARTWORK", "white", 0.12)
	chip.separator:SetSize(1, 14)
	chip.separator:SetPoint("LEFT")
	chip.patternIcon = CreateFrame("Frame", nil, chip)
	chip.patternIcon:SetSize(18, 18)
	chip.patternIcon:SetPoint("LEFT", 4, 0)
	chip.patternIcon:EnableMouse(true)
	chip.patternIcon.icon = Style.Icon(chip.patternIcon, 18)
	chip.patternIcon.icon:SetAllPoints()
	-- A chip with no click of its own is part of its row: a click is the row's, and the row stays lit under it. The open
	-- step's chips sit on its panel, whose host is the row.
	local function hostRow()
		local owner = chip:GetParent()
		if owner.Click then return owner end
		-- A Needs card's chips sit on the card, the card on the panel.
		local parent = owner:GetParent()
		return parent.host or parent:GetParent().host
	end
	function chip:SetHover(isHovered)
		if self.onClick or self.place then
			self.pill:SetColor(self.colors[1], self.colors[2] + (isHovered and 0.08 or 0))
		else
			lightRow(hostRow(), isHovered)
		end
	end
	-- The pattern's icon shows the pattern's tooltip; a click on it is the chip's.
	chip.patternIcon:SetScript("OnEnter", function(self)
		chip:SetHover(true)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.itemID)
		GameTooltip:Show()
	end)
	chip.patternIcon:SetScript("OnLeave", function()
		chip:SetHover(false)
		GameTooltip:Hide()
	end)
	chip.patternIcon:SetScript("OnMouseUp", function(self, button)
		if button == "RightButton" and Planner.SearchItemAtAuction(self.itemID) then return end
		if self:IsMouseOver() then chip:Click(button) end
	end)
	chip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	chip:SetScript("OnClick", function(self, button)
		if button ~= "RightButton" and self.onClick then
			self.onClick()
		elseif button ~= "RightButton" and self.place then
			Planner.PinPlace(self.place)
		else
			local row = hostRow()
			if row then row:Click(button) end
		end
	end)
	chip:SetScript("OnEnter", function(self) self:SetHover(true) end)
	chip:SetScript("OnLeave", function(self) self:SetHover(false) end)
	Style.SetTooltip(chip, function(self)
		if self.place then return self.tooltip or self.place.name, (self.tooltipBody and (self.tooltipBody .. "\n") or "") .. "Click: map pin" end
		return self.tooltip, self.tooltipBody
	end)
	local kindColors = { neutral = { "white", 0.05, "textDim" }, gold = { "gold", 0.18, "gold" }, green = { "green", 0.12, "green" }, amber = { "amber", 0.12, "amber" },
		red = { "redHi", 0.16, "redHi" } }
	-- joinsBefore, joinsAfter: the chip is part of a pattern's pill (chipJoins); its first chip shows the pattern's icon.
	function chip:Set(data, measure, joinsBefore, joinsAfter)
		local colors = kindColors[data.kind]
		self.colors = colors
		self.pill:SetColor(colors[1], colors[2])
		local leftCap, rightCap, middle = unpack(self.pill.parts)
		leftCap:SetShown(not joinsBefore)
		rightCap:SetShown(not joinsAfter)
		middle:ClearAllPoints()
		if joinsBefore then middle:SetPoint("TOPLEFT") else middle:SetPoint("TOPLEFT", leftCap, "TOPRIGHT") end
		if joinsAfter then middle:SetPoint("BOTTOMRIGHT") else middle:SetPoint("BOTTOMRIGHT", rightCap, "BOTTOMLEFT") end
		self.separator:SetShown(joinsBefore)
		local isGroupStart = data.group ~= nil and not joinsBefore
		self.patternIcon:SetShown(isGroupStart)
		if isGroupStart then
			self.patternIcon.itemID = data.group
			self.patternIcon.icon:SetIcon(C_Item.GetItemIconByID(data.group))
		end
		local left = isGroupStart and patternIconRoom or 0
		Style.SetTextColor(self.label, colors[3])
		self.glyph:SetShown(data.glyph ~= nil)
		if data.glyph then Style.SetGlyph(self.glyph, data.glyph, data.glyphColor or colors[3]) end
		self.glyph:ClearAllPoints()
		if data.text == "" then self.glyph:SetPoint("CENTER") else self.glyph:SetPoint("LEFT", left + 10, 0) end
		self.label:SetText(data.text)
		self.label:ClearAllPoints()
		self.label:SetPoint("LEFT", left + (data.glyph and 28 or 10), 0)
		-- The back arrow and unsold count are made on the first results chip only.
		if data.unsold and not self.unsoldGlyph then
			self.unsoldGlyph = Style.Glyph(self, "arrow", 12, "textDim")
			self.unsoldGlyph:SetRotation(math.pi)
			self.unsoldLabel = Style.Text(self, Style.size.caption, "textDim")
		end
		if self.unsoldGlyph then
			self.unsoldGlyph:SetShown(data.unsold ~= nil)
			self.unsoldLabel:SetShown(data.unsold ~= nil)
		end
		if data.unsold then
			self.unsoldGlyph:ClearAllPoints()
			self.unsoldGlyph:SetPoint("LEFT", self.label, "LEFT", textWidth(measure, data.text) + 10, 0)
			self.unsoldLabel:SetText(data.unsold)
			self.unsoldLabel:ClearAllPoints()
			self.unsoldLabel:SetPoint("LEFT", self.unsoldGlyph, "RIGHT", 4, 0)
		end
		self.place, self.tooltip, self.tooltipBody, self.onClick = data.place, data.tooltip, data.tooltipBody, data.onClick
		local width = chipWidth(measure, data, isGroupStart)
		self:SetWidth(width)
		self:Show()
		return width
	end
	return chip
end

-- The chips shown: in a tight row one chip and "+N" until a click shows all (and a chip that folds them again).
local function shownChips(chips, isTight, isExpanded, onToggle)
	local folded, always = {}, {}
	for _, chip in ipairs(chips) do
		if chip.isAlways then always[#always + 1] = chip else folded[#folded + 1] = chip end
	end
	if not (isTight and #folded > 1) then return chips end
	if not isExpanded then
		local shown = { folded[1], { kind = "neutral", text = "+" .. (#folded - 1), onClick = onToggle, tooltip = "Show all" } }
		for _, chip in ipairs(always) do shown[#shown + 1] = chip end
		return shown
	end
	local shown = {}
	for index, chip in ipairs(chips) do shown[index] = chip end
	shown[#shown + 1] = { kind = "neutral", glyph = "chevron", text = "", onClick = onToggle, tooltip = "Fewer" }
	return shown
end

-- The height chips take in rows of width, laid out like placeChips.
local function chipsHeight(chips, width, measure, isTight, isExpanded)
	local shown = shownChips(chips, isTight, isExpanded)
	if #shown == 0 then return 0 end
	local left, lines = 0, 1
	for index, data in ipairs(shown) do
		local joinsBefore, joinsAfter = chipJoins(shown, index)
		local chipX = chipWidth(measure, data, data.group ~= nil and not joinsBefore)
		local wrapX = (joinsBefore and 0) or (data.group and groupWidth(measure, shown, index)) or chipX
		if left > 0 and not joinsBefore and left + wrapX > width then left, lines = 0, lines + 1 end
		left = left + chipX + (joinsAfter and 0 or chipGap)
	end
	return lines * chipHeight + (lines - 1) * 4
end

-- Lays chips out from x, y in rows of width; a pool on owner.chipPool. Returns the height used and the right edge of
-- the last chip.
local function placeChips(owner, chips, x, y, width, measure, isTight, isExpanded, onToggle)
	owner.chipPool = owner.chipPool or {}
	local shown = shownChips(chips, isTight, isExpanded, onToggle)
	local left, top = x, y
	for index, data in ipairs(shown) do
		local chip = owner.chipPool[index] or createRecipeChip(owner)
		owner.chipPool[index] = chip
		local joinsBefore, joinsAfter = chipJoins(shown, index)
		local chipX = chipWidth(measure, data, data.group ~= nil and not joinsBefore)
		local wrapX = (joinsBefore and 0) or (data.group and groupWidth(measure, shown, index)) or chipX
		if left > x and not joinsBefore and left + wrapX > x + width then
			left, top = x, top + chipHeight + 4
		end
		chip:Set(data, measure, joinsBefore, joinsAfter)
		if data.glyph == "chevron" then chip.glyph:SetRotation(math.pi) else chip.glyph:SetRotation(0) end
		chip:ClearAllPoints()
		chip:SetPoint("TOPLEFT", owner, "TOPLEFT", left, -top)
		left = left + chipX + (joinsAfter and 0 or chipGap)
	end
	for index = #shown + 1, #owner.chipPool do owner.chipPool[index]:Hide() end
	if #shown == 0 then return 0, x end
	return top - y + chipHeight, left - chipGap
end

-- A route row's small amber icon of where an unlearned pattern is: mail, AH or a vendor. Nil for a trainer recipe,
-- a known one or a pattern in the bags.
local reagentWarningLimit = 500000

-- The amber chip of a step over the reagent limit: its reagents in gold, the sum and the sale in its tooltip.
local function reagentWarningChip(warning)
	return { kind = "amber", tone = "amber", glyph = "warning", text = Style.GoldText(warning.reagents, "plain") .. " in reagents", isAlways = true,
		tooltip = "Over " .. Style.GoldText(reagentWarningLimit) .. " in reagents", tooltipBody = warning.crafts .. " crafts × "
			.. Style.GoldText(warning.perCraft) .. " = " .. Style.GoldText(warning.reagents) .. ". They sell for " .. Style.GoldText(warning.sale) .. "." }
end
local placeGlyphTooltips = { mail = "Pattern in your mail", auction = "Pattern to buy at AH", vendor = "Pattern to buy at a vendor",
	drop = "Pattern from a drop or quest" }
local function patternPlaceGlyph(step, stock)
	local recipe = step.source
	if step.isKnown or not recipe or not recipe.patternItemID then return nil end
	if (stock.inMail[recipe.patternItemID] or 0) > 0 then return "mail" end
	if (stock.carriedBags[recipe.patternItemID] or 0) + (stock.bank[recipe.patternItemID] or 0) > 0 then return nil end
	if recipe.learn == "ah" then return "auction" end
	if recipe.learn == "bop" and not Planner.PatternVendor(recipe) then return "drop" end
	if recipe.learn == "vendor" or recipe.learn == "bop" then return "vendor" end
end

-- A vendor pattern you have to fetch: AH has none, or asks more than 0.50g over the vendor. Its vendor's zone, map
-- spot (nil without one), AH price and the vendor source (the one the path buys from), else nil.
local vendorOnlyMargin = 5000
local function vendorOnlyZone(recipe)
	if not (recipe.learn == "vendor" or recipe.learn == "bop") then return nil end
	local auctionPrice = Planner.ItemAuctionPrice(recipe.patternItemID)
	if auctionPrice and auctionPrice <= (recipe.cost or 0) + vendorOnlyMargin then return nil end
	local vendor = Planner.PatternVendor(recipe)
	if vendor and vendor.place then return Planner.PlaceName(vendor.place):match("([^,]+)$"), sourcePlace(vendor), auctionPrice, vendor end
	-- A vendor recipe's map spot comes from its own "where".
	local place = Planner.PlaceFromWhere(recipe.where)
	return place and place.zone or recipe.where and Planner.PlaceName(recipe.where):match(",%s*([^,]+)$"), place, auctionPrice, vendor
end

----------------------------------------------------------------------------------------------------
-- The route list (left)
----------------------------------------------------------------------------------------------------
local rowEdge, scrollSpace, iconX = 12, 14, 14
local stepIconSize = 32
local noAuctionText = "None on AH"
local nameX = iconX + stepIconSize + 12
local rangeColumnWidth, rankRowHeight = 72, 40
local barSegments = 4

-- A step's second line: the recipe's colors over the step's range, each part as long as its skills in the range.
-- Orange runs to the last sure point (Planner.SureSkillEnd).
local function colorParts(step)
	local colors = step.colors
	local starts = { colors.orange, Planner.SureSkillEnd(colors), colors.green, colors.gray, math.huge }
	local parts = {}
	for index = 1, barSegments do
		local from, to = math.max(step.from, starts[index]), math.min(step.to, starts[index + 1])
		if index == 1 then from = step.from end
		if to > from then parts[#parts + 1] = { colorName = skillColorOrder[index], from = from, to = to } end
	end
	return parts
end

local function createRouteRowParts(row, list)
	row.wash = Style.Selection(row)
	row.pickedEdge = Style.RoundedBorder(row, Style.radius.control, "gold", 0)

	row.rankName = Style.Text(row, Style.size.body, "text", true)
	row.rankTo = Style.Text(row, Style.size.caption, "textDim")
	row.rankMeta = Style.StatusLine(row, Style.size.caption)
	row.rankCost = Style.Text(row, Style.size.body)
	row.rankCost:SetJustifyH("RIGHT")
	row.rankSpend = Style.Text(row, Style.size.caption, "textDim")
	row.rankSpend:SetJustifyH("RIGHT")

	row.icon = Style.Icon(row, stepIconSize)
	row.stepName = Style.Wrap(Style.Text(row, Style.size.body), 3)
	row.range = Style.Text(row, Style.size.caption, "textDim")
	row.crafts = Style.Text(row, Style.size.caption)
	row.time = Style.Text(row, Style.size.caption, "textDim")
	row.colorBar = CreateFrame("Frame", nil, row)
	row.colorBar:SetHeight(3)
	row.colorParts = {}
	for index = 1, barSegments do row.colorParts[index] = Style.Fill(row.colorBar, "ARTWORK", "gray") end
	row.marker = Style.Fill(row.colorBar, "OVERLAY", "white")
	row.marker:SetSize(2, 9)
	row.cost = Style.Text(row, Style.size.body)
	row.cost:SetJustifyH("RIGHT")
	row.spend = Style.Text(row, Style.size.caption, "textDim")
	row.spend:SetJustifyH("RIGHT")
	row.chevron = Style.Glyph(row, "chevron", 12, "faint")
	-- A craft with no listing at AH: a chance to set the price. On Make gold and route step rows.
	row.noAuctionBadge = CreateFrame("Frame", nil, row)
	row.noAuctionBadge:SetHeight(18)
	Style.Pill(row.noAuctionBadge, 18, "gold", 0.16)
	local noAuctionLabel = Style.Text(row.noAuctionBadge, Style.size.caption, "goldHover", true)
	noAuctionLabel:SetText(noAuctionText)
	noAuctionLabel:SetPoint("CENTER")
	-- Make gold: a craft's cooldown with a clock after the chips.
	row.clock = Style.Glyph(row, "clock", 12, "textDim")
	-- Where an unlearned pattern is: mail, AH or a vendor.
	row.placeGlyph = Style.Glyph(row, "mail", 14, "amber")
	row.placeHover = CreateFrame("Frame", nil, row)
	row.placeHover:SetAllPoints(row.placeGlyph)
	row.placeHover:EnableMouse(true)
	Style.SetTooltip(row.placeHover, function(self) return placeGlyphTooltips[self.glyphName] end)
	passToRow(row.placeHover, function() return row end)
	row.placeHover:Hide()
	row.cooldown = Style.Text(row, Style.size.caption, "textDim")

	Style.AddHighlight(row, 0.04)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		if button ~= "RightButton" then list.OnRowClick(self.data) else searchRowCraftAtAuction(self.data) end
	end)
	row:HookScript("OnEnter", function(self) list.OnRowEnter(self, self.data) end)
	row:SetScript("OnLeave", function()
		GameTooltip:Hide()
		if list.OnRowLeave then list.OnRowLeave() end
	end)
	addBanButton(row, function() list.OnBan(row.data.recipe or row.data.step.source) end)
end

-- How a route step's craft did at AH (resultsChip): coin and sold, back arrow and unsold, in an 18 px pill. Made on
-- the row's first step with results.
local function resultsBadge(row)
	if row.resultsBadge then return row.resultsBadge end
	local badge = CreateFrame("Frame", nil, row)
	badge:SetHeight(18)
	badge:EnableMouse(true)
	Style.Pill(badge, 18, "white", 0.05)
	badge.coin = Style.Glyph(badge, "coin", 12, "green")
	badge.coin:SetPoint("LEFT", 7, 0)
	badge.sold = Style.Text(badge, Style.size.caption, "textDim")
	badge.sold:SetPoint("LEFT", 7 + 12 + 4, 0)
	badge.arrow = Style.Glyph(badge, "arrow", 12, "textDim")
	badge.arrow:SetRotation(math.pi)
	badge.unsold = Style.Text(badge, Style.size.caption, "textDim")
	badge.unsold:SetPoint("LEFT", badge.arrow, "RIGHT", 4, 0)
	Style.SetTooltip(badge, function(self) return self.tooltip, self.tooltipBody end)
	passToRow(badge, function() return row end)
	row.resultsBadge = badge
	return badge
end

-- What a route step still needs, as small pills on its second line: the pattern (where it is) and the camp tool, each
-- with its icon. A pattern only at a vendor is amber with a pin and the vendor's zone (a click sets the map pin), red
-- with "Limited" when the game showed a stock limit, "Limited?" while only Wowhead says so. Amber: a tool that takes
-- more skill to place than you have. Made on first use.
local needPillPlaces = { mail = "Mail", auction = "AH", vendor = "Vendor", drop = "Drop" }
local pillTones = { neutral = { "white", 0.05, "textDim" }, green = { "green", 0.14, "green" }, amber = { "amber", 0.16, "amber" }, red = { "redHi", 0.18, "redHi" } }
local function needPill(row, index)
	row.needPills = row.needPills or {}
	if row.needPills[index] then return row.needPills[index] end
	local pill = CreateFrame("Frame", nil, row)
	pill:SetHeight(18)
	pill:EnableMouse(true)
	pill.fill = Style.Pill(pill, 18, "white", 0.05)
	pill.icon = pill:CreateTexture(nil, "ARTWORK")
	pill.icon:SetSize(14, 14)
	pill.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	pill.icon:SetPoint("LEFT", 4, 0)
	pill.glyph = Style.Glyph(pill, "warning", 12, "amber")
	pill.glyph:SetPoint("CENTER", pill.icon)
	pill.label = Style.Text(pill, Style.size.caption, "textDim")
	pill.label:SetPoint("LEFT", 4 + 14 + 4, 0)
	pill.pin = Style.Glyph(pill, "pin", 12, "amber")
	pill.pin:SetPoint("LEFT", pill.label, "RIGHT", 4, 0)
	pill.zone = Style.Text(pill, Style.size.caption, "amber")
	pill.zone:SetPoint("LEFT", pill.pin, "RIGHT", 3, 0)
	Style.SetTooltip(pill, function(self) return self.tooltip, self.tooltipBody end)
	passToRow(pill, function() return row end)
	-- A pill with a map spot is a button of its own: it brightens, not only the row.
	pill:HookScript("OnEnter", function(self) if self.place then self.fill:SetColor(self.tone[1], self.tone[2] + 0.14) end end)
	pill:HookScript("OnLeave", function(self) if self.place then self.fill:SetColor(self.tone[1], self.tone[2]) end end)
	local rowMouseUp = pill:GetScript("OnMouseUp")
	pill:SetScript("OnMouseUp", function(self, button)
		if button == "LeftButton" and self.place and self:IsMouseOver() then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			Planner.PinPlace(self.place)
			return
		end
		rowMouseUp(self, button)
	end)
	row.needPills[index] = pill
	return pill
end

-- The pattern pill of a pattern only at a vendor, nil for any other.
local function vendorOnlyPill(recipe)
	local zone, place, auctionPrice, vendor = vendorOnlyZone(recipe)
	if not zone then return nil end
	local state = vendor and vendorStockState(recipe, vendor)
	local lines = {}
	if place or vendor or recipe.where then
		lines[1] = place and (place.name .. ", " .. place.zone) or vendor and (vendor.name .. ", " .. zone) or Planner.PlaceName(recipe.where)
	end
	if state then lines[#lines + 1] = Style.Colorize(state.isSeen and "redHi" or "amber", limitedLine(state)) end
	local price = "Vendor " .. Style.GoldText(vendor and vendor.cost or recipe.cost or 0)
	if recipe.learn == "bop" then
		lines[#lines + 1] = Style.Colorize("redHi", "Binds on pickup, never at AH")
		lines[#lines + 1] = price
	else
		lines[#lines + 1] = price .. " · AH " .. (auctionPrice and Style.GoldText(auctionPrice) or "none")
	end
	if place then lines[#lines + 1] = "Click: map pin" end
	return { itemID = recipe.patternItemID, text = "Pattern ·", zone = zone .. (state and (" · " .. limitedText(state)) or ""),
		tone = state and state.isSeen and "red" or "amber", place = place, tooltip = "Pattern only at a vendor", tooltipBody = table.concat(lines, "\n") }
end

-- The pills of a step: { itemID, text, zone, tone, isAmber, place, tooltip, tooltipBody, width } each.
local function stepNeedPills(step, placeGlyph, stock, skill, captionMeasure, warning)
	local pills = {}
	pills[1] = placeGlyph == "vendor" and vendorOnlyPill(step.source) or nil
	if placeGlyph and not pills[1] then
		pills[1] = { itemID = step.source.patternItemID, text = "Pattern · " .. needPillPlaces[placeGlyph], tooltip = placeGlyphTooltips[placeGlyph] }
	end
	-- Every step says how it is learned: known, a pattern you hold, or a trainer.
	if not pills[1] and step.source then
		local patternID = step.source.patternItemID
		if step.isKnown then
			pills[1] = { glyph = "check", tone = "green", text = "Known", tooltip = "You know this recipe" }
		elseif patternID and (stock.carriedBags[patternID] or 0) > 0 then
			pills[1] = { itemID = patternID, tone = "green", text = "Pattern · Bags", tooltip = "Pattern in your bags" }
		elseif patternID and (stock.bank[patternID] or 0) > 0 then
			pills[1] = { itemID = patternID, tone = "amber", text = "Pattern · Bank", tooltip = "Pattern in your bank" }
		elseif step.source.learn == "trainer" or step.source.learn == "known" then
			pills[1] = { glyph = "hammer", text = "Trainer", tooltip = "Learn at a trainer" }
		end
	end
	local info = campToolInfo(step.source, skill)
	if info then
		pills[#pills + 1] = { itemID = info.tool.itemID, text = info.tool.name, isAmber = info.needsSkill, tooltip = info.tooltip, tooltipBody = info.tooltipBody }
	end
	if warning then pills[#pills + 1] = reagentWarningChip(warning) end
	for _, pill in ipairs(pills) do
		pill.width = 4 + 14 + 4 + textWidth(captionMeasure, pill.text) + (pill.zone and (4 + 12 + 3 + textWidth(captionMeasure, pill.zone)) or 0) + 9
	end
	return pills
end

-- A Make gold row: icon, name, how it is learned (and its cooldown) under it, the profit per craft right.
local function fillGoldRow(row, data, layout)
	local centerY = -data.height / 2
	for _, region in ipairs({ row.rankName, row.rankTo, row.rankCost, row.rankMeta, row.chevron, row.range, row.crafts, row.time, row.colorBar, row.placeGlyph }) do region:Hide() end
	for _, region in ipairs({ row.icon, row.stepName, row.cost }) do region:Show() end
	-- A Fishing zone (goldZone) has no recipe: its zone icon, dim when you can't catch at the full rate there.
	row.icon:SetIcon(data.zone and Planner.ZoneIcon(data.zone) or Planner.StepIcon(data.recipe))
	row.icon:SetDone(data.isDim or false)
	row.icon:SetSize(stepIconSize, stepIconSize)
	row.icon:ClearAllPoints()
	row.icon:SetPoint("LEFT", row, "TOPLEFT", 14, centerY)
	local textX = 14 + stepIconSize + 12
	row.stepName:SetText(data.zone and data.zone.name or data.recipe.name)
	Style.SetTextColor(row.stepName, data.isDim and "textDim" or "text")
	row.stepName:ClearAllPoints()
	row.stepName:SetPoint("TOPLEFT", textX, -9)
	row.stepName:SetPoint("TOPRIGHT", -(rowEdge + layout.costWidth + 12), -9)
	row.stepName:SetHeight(data.nameLines * 20)
	local lineY = 9 + data.nameLines * 20 + 3
	local chipsX = textX
	row.noAuctionBadge:SetShown(data.isNoneOnAuction)
	if data.isNoneOnAuction then
		row.noAuctionBadge:SetWidth(layout.noAuctionWidth)
		row.noAuctionBadge:ClearAllPoints()
		row.noAuctionBadge:SetPoint("TOPLEFT", textX, -(lineY + 3))
		chipsX = textX + layout.noAuctionWidth + 6
	end
	local _, chipsRight = placeChips(row, data.chips, chipsX, lineY, data.chipsRoom, layout.captionMeasure, true, data.isChipsExpanded, data.onToggleChips)
	row.clock:SetShown(data.cooldownText ~= nil)
	row.cooldown:SetShown(data.cooldownText ~= nil)
	if data.cooldownText then
		row.clock:ClearAllPoints()
		row.clock:SetPoint("LEFT", row, "TOPLEFT", chipsRight + 10, -(lineY + chipHeight / 2))
		row.cooldown:SetText(data.cooldownText)
		row.cooldown:ClearAllPoints()
		row.cooldown:SetPoint("LEFT", row.clock, "RIGHT", 4, 0)
	end
	row.centerY = centerY
	row.cost:SetText(data.costText)
	row.cost:SetWidth(layout.costWidth)
	row.cost:ClearAllPoints()
	row.cost:SetPoint("RIGHT", row, "TOPRIGHT", -rowEdge, centerY)
	row.canBan = data.recipe ~= nil
end

-- The open step's row: the open panel inside it (title, chips, bar, Buy, Sell, Profit or Alternatives).
local function fillOpenRow(row, data, layout)
	for _, region in ipairs({ row.rankName, row.rankTo, row.rankMeta, row.rankCost, row.icon, row.stepName, row.range, row.crafts, row.time,
		row.colorBar, row.cost, row.chevron, row.clock, row.cooldown, row.placeGlyph, row.noAuctionBadge }) do region:Hide() end
	for _, chip in ipairs(row.chipPool or {}) do chip:Hide() end
	row.canBan = data.kind ~= "spot"
	local panel = data.kind == "spot" and layout.spotPanel or layout.openPanel
	local otherPanel = data.kind == "spot" and layout.openPanel or layout.spotPanel
	if otherPanel.host == row then
		otherPanel:Hide()
		otherPanel.host = nil
	end
	panel:SetParent(row)
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", layout.openX, -9)
	panel:SetSize(layout.openWidth, data.height - 19)
	panel:SetFrameLevel(row:GetFrameLevel() + 2)
	panel.host = row
	panel.rowData = data
	row.openPanel = panel
	panel:Show()
end

-- A Fishing step: the main catch's icon, the zone, then the range, your catches there and what bites there,
-- the money of your catches right.
local catchIconSize = 18
local function hideCatchIcons(row)
	for _, icon in ipairs(row.catchIcons or {}) do icon:Hide() end
end

local function fillSpotRow(row, data, layout)
	local centerY = -data.height / 2
	for _, region in ipairs({ row.rankName, row.rankTo, row.rankMeta, row.rankCost, row.chevron, row.time, row.colorBar, row.placeGlyph,
		row.noAuctionBadge }) do region:Hide() end
	for _, region in ipairs({ row.icon, row.stepName, row.range, row.crafts, row.cost }) do region:Show() end
	local spot = data.step.spot
	row.icon:SetIcon(Planner.ZoneIcon(spot))
	row.icon:SetDone(data.isDone)
	row.icon:SetSize(stepIconSize, stepIconSize)
	row.icon:ClearAllPoints()
	row.icon:SetPoint("LEFT", row, "TOPLEFT", iconX, centerY)
	row.stepName:SetText(spot.name)
	Style.SetTextColor(row.stepName, data.isDone and "faint" or data.isRed and "redHi" or "text")
	row.stepName:ClearAllPoints()
	row.stepName:SetPoint("TOPLEFT", nameX, -9)
	row.stepName:SetPoint("TOPRIGHT", -(rowEdge + layout.costWidth + 12), -9)
	row.stepName:SetHeight(data.nameLines * 20)
	local lineY = -(9 + data.nameLines * 20 + 1)
	row.range:SetText(data.step.from .. "–" .. data.step.to)
	Style.SetTextColor(row.range, data.isDone and "faint" or "textDim")
	row.range:ClearAllPoints()
	row.range:SetPoint("TOPLEFT", nameX, lineY)
	row.range:SetWidth(rangeColumnWidth)
	row.crafts:SetText(data.craftsText or "")
	Style.SetTextColor(row.crafts, data.isDone and "faint" or "text")
	row.crafts:ClearAllPoints()
	row.crafts:SetPoint("TOPLEFT", nameX + rangeColumnWidth, lineY)
	row.crafts:SetWidth(layout.craftsWidth)
	row.catchIcons = row.catchIcons or {}
	local x = nameX + rangeColumnWidth + layout.craftsWidth + (layout.craftsWidth > 0 and 12 or 0)
	local room = layout.rowWidth - (rowEdge + layout.costWidth + 12) - x
	for index, catch in ipairs(spot.catches) do
		local icon = row.catchIcons[index]
		if (index * (catchIconSize + 4)) > room or index > 4 then
			if icon then icon:Hide() end
		else
			if not icon then
				icon = Style.Icon(row, catchIconSize)
				row.catchIcons[index] = icon
			end
			icon:SetIcon(C_Item.GetItemIconByID(catch.itemID))
			icon:SetDone(data.isDone)
			icon:ClearAllPoints()
			icon:SetPoint("TOPLEFT", x + (index - 1) * (catchIconSize + 4), lineY + 1)
			icon:Show()
		end
	end
	for index = #spot.catches + 1, #row.catchIcons do row.catchIcons[index]:Hide() end
	row.cost:SetText(data.costText or "")
	row.cost:SetWidth(layout.costWidth)
	row.cost:ClearAllPoints()
	row.cost:SetPoint("RIGHT", row, "TOPRIGHT", -rowEdge, centerY)
	row.centerY = centerY
end

-- Done rows draw in fillDoneRow (with the History code below).
local fillDoneRow
local doneKinds = { doneRank = true, done = true, doneLearned = true, now = true }

local function fillRow(row, data, layout)
	local isRank, isStep = data.kind == "rank", data.kind == "step"
	row:SetHeight(data.height)
	row.wash:SetShown(data.highlight ~= nil)
	-- A lift with a thin gold line: the row the footer crafts is lighter than the open one.
	if data.highlight then row.wash:SetColor("white", data.highlight == "craft" and 0.08 or 0.06) end
	row.pickedEdge:SetColor("gold", data.highlight and 0.6 or 0)
	-- A step with a price far above AH usual: an amber fill and edge, and the alert icon on its icon's corner. Made on
	-- the row's first spike.
	if data.isPriceSpike and not row.spikeAlert then
		row.spikeFill = Style.RoundedFill(row, Style.radius.control, "BACKGROUND")
		row.spikeEdge = Style.RoundedBorder(row, Style.radius.control, "amber", 0)
		row.spikeAlert = row.icon:CreateTexture(nil, "OVERLAY")
		row.spikeAlert:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
		row.spikeAlert:SetSize(16, 16)
		row.spikeAlert:SetPoint("CENTER", row.icon, "TOPRIGHT", -2, -2)
	end
	-- Open or lit, it stays amber: its edge takes the gold line's place.
	if row.spikeAlert then
		local isSpike = data.isPriceSpike == true
		row.spikeFill:SetColor("amber", isSpike and 0.16 or 0)
		row.spikeEdge:SetColor("amber", isSpike and 0.7 or 0)
		if isSpike then row.pickedEdge:SetColor("gold", 0) end
		row.spikeAlert:SetShown(isSpike)
	end
	row.canBan = false
	row.spend:Hide()
	row.rankSpend:Hide()
	hideCatchIcons(row)
	-- Before the open step: its title has its own chips, a closed row's badge would show through them.
	if row.resultsBadge then row.resultsBadge:Hide() end
	for _, pill in ipairs(row.needPills or {}) do pill:Hide() end
	row.placeHover:Hide()
	for _, pin in ipairs(row.rankPins or {}) do pin:Hide() end
	if row.done then row.done:Hide() end
	if layout.donePanel.host == row and not data.isDoneOpen then
		layout.donePanel:Hide()
		layout.donePanel.host = nil
	end
	if data.isOpen then
		fillOpenRow(row, data, layout)
		return
	end
	row.openPanel = nil
	for _, panel in ipairs({ layout.openPanel, layout.spotPanel }) do
		if panel.host == row then
			panel:Hide()
			panel.host = nil
		end
	end
	if doneKinds[data.kind] then
		fillDoneRow(row, data, layout)
		return
	end
	if data.kind == "spot" then
		for _, chip in ipairs(row.chipPool or {}) do chip:Hide() end
		row.clock:Hide()
		row.cooldown:Hide()
		fillSpotRow(row, data, layout)
		return
	end
	if data.kind ~= "gold" and data.kind ~= "goldZone" then
		for _, chip in ipairs(row.chipPool or {}) do chip:Hide() end
		row.noAuctionBadge:SetShown(data.kind == "step" and data.isNoneOnAuction or false)
	end
	if data.kind == "gold" or data.kind == "goldZone" then
		fillGoldRow(row, data, layout)
		return
	end
	row.clock:Hide()
	row.cooldown:Hide()
	if data.kind == "goal" then
		-- Under the last step: the goal and that a click shows the rest.
		for _, region in ipairs({ row.rankTo, row.rankCost, row.rankMeta, row.chevron, row.icon, row.stepName, row.cost,
			row.range, row.crafts, row.time, row.colorBar, row.placeGlyph }) do region:Hide() end
		row.rankName:Show()
		row.rankName:SetText(data.text)
		Style.SetTextColor(row.rankName, "gold")
		row.rankName:ClearAllPoints()
		row.rankName:SetPoint("LEFT", row, "TOPLEFT", iconX, -data.height / 2)
		return
	end
	local width = layout.rowWidth
	local centerY = -data.height / 2
	for _, region in ipairs({ row.rankName, row.rankTo, row.rankCost }) do region:SetShown(isRank) end
	row.rankMeta:SetShown(isRank)
	row.chevron:Hide()
	for _, region in ipairs({ row.icon, row.stepName, row.cost }) do region:SetShown(isStep) end
	for _, region in ipairs({ row.range, row.crafts, row.time, row.colorBar }) do region:SetShown(isStep) end
	row.placeGlyph:Hide()
	local costRight = rowEdge
	if isRank then
		local x = iconX
		row.rankName:SetText(data.rank.name)
		Style.SetTextColor(row.rankName, "text")
		row.rankName:ClearAllPoints()
		row.rankName:SetPoint("LEFT", row, "TOPLEFT", x, data.isMetaBelow and -rankRowHeight / 2 + 2 or centerY)
		row.rankTo:SetText("to " .. data.rank.maxSkill)
		Style.SetTextColor(row.rankTo, "textDim")
		row.rankTo:ClearAllPoints()
		row.rankTo:SetPoint("LEFT", row.rankName, "RIGHT", 10, 0)
		row.rankCost:SetText(data.costText or "")
		row.rankCost:ClearAllPoints()
		row.rankCost:SetPoint("RIGHT", row, "TOPRIGHT", -costRight, centerY)
		row.rankSpend:SetShown(data.spendText ~= nil)
		row.rankSpend:SetText(data.spendText or "")
		row.rankSpend:ClearAllPoints()
		row.rankSpend:SetPoint("RIGHT", row, "TOPRIGHT", -(costRight + data.costWidth + 16), centerY)
		do
			local metaX, metaY = x + data.rankWidth + 10 + data.rankToWidth + 12, centerY
			if data.isMetaBelow then metaX, metaY = x, -rankRowHeight / 2 - 16 end
			row.rankMeta:ClearAllPoints()
			row.rankMeta:SetPoint("LEFT", row, "TOPLEFT", metaX, metaY)
			row.rankMeta:SetPoint("RIGHT", row, "TOPRIGHT", -(costRight + data.costWidth + data.spendWidth + 12), metaY)
			row.rankMeta:Set(data.metaText, data.metaColor, data.metaGlyph)
			row.rankMeta:SetShown(data.metaPlace == nil and data.metaPlaces == nil)
			if data.metaPlace or data.metaPlaces then
				-- A rank you can learn now from a trainer or quest giver with a map spot: the name as a map pin, or
				-- with several trainers each town as a pin. Made on first use, most rows never need one.
				row.rankPins = row.rankPins or {}
				for index, place in ipairs(data.metaPlaces or { data.metaPlace }) do
					if not row.rankPins[index] then
						row.rankPins[index] = Style.PinButton(row, function(self) Planner.PinPlace(self.place) end)
						row.rankPins[index]:HookScript("OnEnter", function(self)
							GameTooltip:SetOwner(self, "ANCHOR_TOP")
							GameTooltip:SetText(self.place.name .. ", " .. (self.place.where or self.place.zone), 1, 1, 1)
							Style.ShowTooltip()
						end)
					end
					local pin = row.rankPins[index]
					pin.place = place
					pin:SetLabel(data.metaPlaces and Planner.TrainerTown(place) or data.metaText)
					pin:ClearAllPoints()
					pin:SetPoint("LEFT", row, "TOPLEFT", metaX, metaY)
					pin:Show()
					metaX = metaX + pin:GetWidth() + 8
				end
			end
		end
		return
	end
	local step = data.step
	row.icon:SetIcon(Planner.StepIcon(step))
	row.icon:SetDone(false)
	row.icon:SetSize(stepIconSize, stepIconSize)
	row.icon:ClearAllPoints()
	row.icon:SetPoint("LEFT", row, "TOPLEFT", iconX, centerY)
	row.stepName:SetText(data.nameText or step.recipe)
	Style.SetTextColor(row.stepName, "text")
	local nameTop = 9
	row.stepName:ClearAllPoints()
	row.stepName:SetPoint("TOPLEFT", nameX, -nameTop)
	row.stepName:SetPoint("TOPRIGHT", -(costRight + layout.costWidth + 12), -nameTop)
	row.stepName:SetHeight(data.nameLines * 20)
	row.cost:SetText(data.costText or "")
	row.cost:SetWidth(layout.costWidth)
	row.cost:ClearAllPoints()
	row.centerY = centerY
	-- With the spend line under it, the money sits on the name's first line.
	row.cost:SetPoint("RIGHT", row, "TOPRIGHT", -costRight, isStep and data.spendText and -(nameTop + 10) or centerY)
	row.canBan = isStep
	-- The second line: range, crafts and the recipe's colors over the range.
	local lineY = -(nameTop + data.nameLines * 20 + 1)
	row.spend:SetShown(isStep and data.spendText ~= nil)
	row.spend:SetText(data.spendText or "")
	row.spend:SetWidth(layout.costWidth)
	row.spend:ClearAllPoints()
	row.spend:SetPoint("TOPRIGHT", -costRight, lineY)
	row.range:SetText(step.from .. "–" .. step.to)
	-- Gold: you set this step's end yourself.
	Style.SetTextColor(row.range, data.isEndEdited and "goldHover" or "textDim")
	row.range:ClearAllPoints()
	row.range:SetPoint("TOPLEFT", nameX, lineY)
	row.range:SetWidth(rangeColumnWidth)
	row.crafts:SetText(data.craftsText or "")
	Style.SetTextColor(row.crafts, "text")
	row.crafts:ClearAllPoints()
	row.crafts:SetPoint("TOPLEFT", nameX + rangeColumnWidth, lineY)
	row.crafts:SetWidth(layout.craftsWidth)
	local barLeft = nameX + rangeColumnWidth + layout.craftsWidth + 12
	row.time:SetShown(isStep and data.timeText ~= nil)
	if isStep and layout.timeWidth > 0 then
		row.time:SetText(data.timeText or "")
		row.time:ClearAllPoints()
		row.time:SetPoint("TOPLEFT", barLeft, lineY)
		row.time:SetWidth(layout.timeWidth)
		barLeft = barLeft + layout.timeWidth + 12
	end
	if row.noAuctionBadge:IsShown() then
		row.noAuctionBadge:SetWidth(layout.noAuctionWidth)
		row.noAuctionBadge:ClearAllPoints()
		row.noAuctionBadge:SetPoint("TOPLEFT", barLeft, lineY)
		barLeft = barLeft + layout.noAuctionWidth + 12
	end
	for index, pillData in ipairs(isStep and data.needPills or {}) do
		local pill = needPill(row, index)
		local tone = pillTones[pillData.tone or (pillData.isAmber and "amber") or "neutral"]
		pill.fill:SetColor(tone[1], tone[2])
		pill.icon:SetShown(pillData.itemID ~= nil)
		pill.glyph:SetShown(pillData.glyph ~= nil)
		if pillData.itemID then pill.icon:SetTexture(C_Item.GetItemIconByID(pillData.itemID)) end
		if pillData.glyph then Style.SetGlyph(pill.glyph, pillData.glyph, tone[3]) end
		pill.label:SetText(pillData.text)
		Style.SetTextColor(pill.label, tone[3])
		pill.pin:SetShown(pillData.zone ~= nil)
		pill.zone:SetShown(pillData.zone ~= nil)
		if pillData.zone then
			Style.SetGlyph(pill.pin, "pin", tone[3])
			pill.zone:SetText(pillData.zone)
			Style.SetTextColor(pill.zone, tone[3])
		end
		pill.tooltip, pill.tooltipBody, pill.place, pill.tone = pillData.tooltip, pillData.tooltipBody, pillData.place, tone
		pill:SetWidth(pillData.width)
		pill:ClearAllPoints()
		pill:SetPoint("TOPLEFT", barLeft, lineY)
		pill:Show()
		barLeft = barLeft + pillData.width + 8
	end
	local results = isStep and data.results
	if results then
		local badge = resultsBadge(row)
		Style.SetGlyph(badge.coin, "coin", results.glyphColor)
		badge.sold:SetText(results.text)
		badge.arrow:SetShown(results.unsold ~= nil)
		badge.unsold:SetShown(results.unsold ~= nil)
		badge.arrow:ClearAllPoints()
		badge.arrow:SetPoint("LEFT", 7 + 12 + 4 + data.resultsSoldWidth + 8, 0)
		badge.unsold:SetText(results.unsold or "")
		badge.tooltip, badge.tooltipBody = results.tooltip, results.tooltipBody
		badge:SetWidth(data.resultsWidth)
		badge:ClearAllPoints()
		badge:SetPoint("TOPLEFT", barLeft, lineY)
		badge:Show()
		barLeft = barLeft + data.resultsWidth + 12
	end
	local barWidth = width - (costRight + layout.costWidth + 12) - barLeft
	row.colorBar:SetShown(isStep and barWidth > 20)
	if isStep and barWidth > 20 then
		row.colorBar:ClearAllPoints()
		row.colorBar:SetPoint("TOPLEFT", barLeft, lineY - 8)
		row.colorBar:SetWidth(barWidth)
		local span = step.to - step.from
		local parts = colorParts(step)
		for index, part in ipairs(row.colorParts) do
			local shown = parts[index]
			part:SetShown(shown ~= nil)
			if shown then
				local rgb = Style.color[shown.colorName]
				part:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
				part:ClearAllPoints()
				part:SetPoint("TOPLEFT", (shown.from - step.from) / span * barWidth, 0)
				part:SetSize(math.max(1, (shown.to - shown.from) / span * barWidth), 3)
			end
		end
		row.marker:SetShown(data.isCurrent or false)
		if data.isCurrent then
			row.marker:ClearAllPoints()
			row.marker:SetPoint("CENTER", row.colorBar, "LEFT", math.max(0, math.min(1, (data.skill - step.from) / span)) * barWidth, 0)
		end
	end
end

-- The panel under "Switch to better path": each step that changes, your recipe struck through, the new one with how you
-- learn it, and what the change makes; the total on top is the sum of the rows.
local popoverWidth, popoverPadding, popoverRangeWidth, popoverGainWidth = 500, 16, 72, 80
local function createBestPopover(parent)
	local popover = CreateFrame("Frame", nil, parent)
	popover:SetFrameStrata("TOOLTIP")
	popover:SetWidth(popoverWidth)
	popover:Hide()
	Style.Popover(popover)
	popover.title = Style.Text(popover, Style.size.title, "text", true)
	popover.title:SetPoint("TOPLEFT", popoverPadding, -14)
	popover.title:SetText("Better path")
	popover.total = Style.Text(popover, Style.size.title, "green", true)
	popover.total:SetPoint("TOPRIGHT", -popoverPadding, -14)
	popover.measure = Style.Text(popover, Style.size.body)
	popover.measure:Hide()
	popover.rows = {}
	local contentX = popoverRangeWidth + 12
	local nameWidth = popoverWidth - 2 * popoverPadding - contentX - popoverGainWidth
	local function rowAt(index)
		if popover.rows[index] then return popover.rows[index] end
		local row = CreateFrame("Frame", nil, popover)
		row:SetWidth(popoverWidth - 2 * popoverPadding)
		local line = Style.Hairline(row, 0.1)
		line:SetPoint("TOPLEFT")
		line:SetPoint("TOPRIGHT")
		row.range = Style.Text(row, Style.size.caption, "textDim")
		row.range:SetPoint("LEFT", row, "TOPLEFT", 0, -30)
		row.oldName = Style.Text(row, Style.size.caption, "faint")
		row.oldName:SetPoint("TOPLEFT", contentX, -8)
		row.strike = Style.Hairline(row, 0.5)
		row.strike:SetPoint("LEFT", row.oldName, "LEFT", 0, 0)
		row.strike:SetPoint("RIGHT", row.oldName, "RIGHT", 0, 0)
		row.reason = Style.Text(row, Style.size.caption, "amber")
		row.reason:SetPoint("LEFT", row.oldName, "RIGHT", 10, 0)
		row.newIcon = Style.Icon(row, 18)
		row.newIcon:SetPoint("TOPLEFT", contentX, -30)
		row.newName = Style.Wrap(Style.Text(row, Style.size.body), 2)
		row.newName:SetPoint("TOPLEFT", contentX + 26, -29)
		row.newName:SetWidth(nameWidth - 26)
		row.gain = Style.Text(row, Style.size.body)
		row.gain:SetPoint("RIGHT", row, "TOPRIGHT", 0, -30)
		row.time = Style.Text(row, Style.size.caption, "textDim")
		row.time:SetPoint("RIGHT", row, "TOPRIGHT", 0, -47)
		popover.rows[index] = row
		return row
	end
	function popover:Fill(changes, gain, stock, skill, isFollow)
		if not (changes and gain) then self:Hide() return end
		local brokenCount = 0
		for _, change in ipairs(changes) do
			if change.reason then brokenCount = brokenCount + 1 end
		end
		self.title:SetText(not isFollow and "Better path" or brokenCount == 1 and "1 step breaks your settings"
			or (brokenCount .. " steps break your settings"))
		self.total:SetText(isFollow and Style.GoldText(gain, "profit") or gain)
		local y = 48
		for index, change in ipairs(changes) do
			local row = rowAt(index)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", popoverPadding, -y)
			row.range:SetText(change.from .. "–" .. change.to)
			local yours = change.yours
			row.oldName:SetText(yours and Planner.StepTitle(yours) or "")
			row.strike:SetShown(yours ~= nil)
			row.reason:SetText(change.reason or "")
			row.newIcon:SetIcon(Planner.StepIcon(change.best))
			-- The new recipe and how you learn it: "Azure Silk Pants · Trainer · 6".
			local how = change.best.isKnown and "" or ("  " .. Style.Colorize("textDim", learnText(change.best.source, false, stock, skill)))
			row.newName:SetText(Planner.StepTitle(change.best) .. how)
			local nameLines = Style.LineCount(self.measure, Planner.StepTitle(change.best) .. how, nameWidth - 26) > 1 and 2 or 1
			row.newName:SetHeight(nameLines * 20)
			row.gain:SetText(change.gain and costText(-change.gain) or Style.Colorize("amber", "No price"))
			row.time:SetText(math.abs(change.seconds) >= 30 and Planner.CraftTimeChangeText(-change.seconds) or "")
			local rowHeight = 56 + (nameLines - 1) * 20
			row:SetHeight(rowHeight)
			row:Show()
			y = y + rowHeight
		end
		for index = #changes + 1, #self.rows do self.rows[index]:Hide() end
		self:SetHeight(y + 12)
		self:Show()
	end
	return popover
end

-- The ways a craft is sold, in their order on the goal's line and in its popover: glyph, color, the line's word.
local sellWays = {
	{ way = "ah", glyph = "auction", colorName = "sellAuction", unit = "at AH", head = "AH" },
	{ way = "vendor", glyph = "vendor", colorName = "sellVendor", unit = "vendor", head = "Vendor" },
	{ way = "de", glyph = "wand", colorName = "sellDisenchant", unit = "disenchant", head = "Disenchant" },
}

-- The sell sums; nil when nothing is sold.
local function sellShown(sell)
	local items = {}
	for _, item in ipairs(sell.items) do
		if item.counts[1] + item.counts[2] + item.counts[3] > 0 then items[#items + 1] = item end
	end
	sell.items = items
	return #items > 0 and sell or nil
end

-- The panel under the goal line's Sell: each item still to craft with how many go each way, the sums under them.
-- Only the ways that have crafts get a column.
local sellPopoverMinWidth = 360
local function createSellPopover(parent)
	local popover = CreateFrame("Frame", nil, parent)
	popover:SetFrameStrata("TOOLTIP")
	popover:SetClampedToScreen(true)
	popover:Hide()
	Style.Popover(popover)
	popover.title = Style.Text(popover, Style.size.title, "text", true)
	popover.title:SetPoint("TOPLEFT", popoverPadding, -14)
	popover.measure = Style.Text(popover, Style.size.body)
	popover.measure:Hide()
	popover.heads = {}
	for index, sellWay in ipairs(sellWays) do
		popover.heads[index] = Style.Text(popover, Style.size.caption, "textDim")
		popover.heads[index]:SetText(Style.GlyphText(sellWay.glyph, sellWay.colorName) .. " " .. sellWay.head)
	end
	popover.headLine = Style.Hairline(popover, 0.1)
	popover.rows = {}
	local function rowAt(index)
		if popover.rows[index] then return popover.rows[index] end
		local row = CreateFrame("Frame", nil, popover)
		row:SetHeight(26)
		row.icon = Style.Icon(row, 20)
		row.icon:SetPoint("LEFT", 0, 0)
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("LEFT", 28, 0)
		row.counts = {}
		for wayIndex in ipairs(sellWays) do
			row.counts[wayIndex] = Style.Text(row, Style.size.body)
			row.counts[wayIndex]:SetJustifyH("RIGHT")
		end
		popover.rows[index] = row
		return row
	end
	popover.footLine = Style.Hairline(popover, 0.1)
	popover.foot = rowAt(0)
	popover.foot.icon:Hide()
	for _, text in ipairs(popover.foot.counts) do text:SetFontObject(Style.FontObject(Style.size.body, true)) end
	popover.foot.name:SetFontObject(Style.FontObject(Style.size.body, true))
	-- sell: { goal, items = { { step, counts = { ah, vendor, de } } }, totals = { ah, vendor, de } }.
	function popover:Fill(sell)
		self.title:SetText("Sell to " .. sell.goal)
		local shownWays = {}
		for index in ipairs(sellWays) do
			if sell.totals[index] > 0 then shownWays[#shownWays + 1] = index end
		end
		-- A column as wide as its widest head, the popover as wide as the longest name: nothing is cut.
		local sellCountWidth = 64
		for _, wayIndex in ipairs(shownWays) do sellCountWidth = math.max(sellCountWidth, math.ceil(self.heads[wayIndex]:GetStringWidth()) + 16) end
		local nameWidth = 0
		for _, item in ipairs(sell.items) do nameWidth = math.max(nameWidth, textWidth(self.measure, item.step.recipe)) end
		local innerWidth = math.max(sellPopoverMinWidth - 2 * popoverPadding, 28 + nameWidth + 16 + #shownWays * sellCountWidth)
		local function placeCounts(row, counts)
			for wayIndex, text in ipairs(row.counts) do text:Hide() end
			for column, wayIndex in ipairs(shownWays) do
				local text = row.counts[wayIndex]
				local count = counts[wayIndex]
				text:SetText(count > 0 and tostring(count) or Style.Colorize("faint", "–"))
				text:ClearAllPoints()
				text:SetPoint("RIGHT", row, "RIGHT", -(#shownWays - column) * sellCountWidth, 0)
				text:Show()
			end
		end
		for _, head in ipairs(self.heads) do head:Hide() end
		for column, wayIndex in ipairs(shownWays) do
			local head = self.heads[wayIndex]
			head:ClearAllPoints()
			head:SetPoint("TOPRIGHT", -(popoverPadding + (#shownWays - column) * sellCountWidth), -50)
			head:Show()
		end
		self.headLine:ClearAllPoints()
		self.headLine:SetPoint("TOPLEFT", popoverPadding, -74)
		self.headLine:SetPoint("TOPRIGHT", -popoverPadding, -74)
		local y = 80
		for index, item in ipairs(sell.items) do
			local row = rowAt(index)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", popoverPadding, -y)
			row:SetWidth(innerWidth)
			row.icon:SetIcon(Planner.StepIcon(item.step))
			row.name:SetWidth(nameWidth + 4)
			row.name:SetText(item.step.recipe)
			placeCounts(row, item.counts)
			row:Show()
			y = y + 26
		end
		for index = #sell.items + 1, #self.rows do self.rows[index]:Hide() end
		self.footLine:ClearAllPoints()
		self.footLine:SetPoint("TOPLEFT", popoverPadding, -(y + 4))
		self.footLine:SetPoint("TOPRIGHT", -popoverPadding, -(y + 4))
		local foot = self.foot
		foot:ClearAllPoints()
		foot:SetPoint("TOPLEFT", popoverPadding, -(y + 8))
		foot:SetWidth(innerWidth)
		foot.name:SetText(#sell.items == 1 and "1 item" or (#sell.items .. " items"))
		placeCounts(foot, sell.totals)
		self:SetSize(innerWidth + 2 * popoverPadding, y + 8 + 26 + 12)
		self:Show()
	end
	return popover
end

-- The goal: "× Goal – 250 +". – and + move it 5 skill, the number can be typed, x clears it: nothing to craft or
-- buy, and the number is your skill, dim. The x sits left of "Goal" in space kept for it. onSet(goal).
local function createGoalControl(parent, onSet, captionMeasure)
	local control = CreateFrame("Frame", nil, parent)
	control:SetHeight(28)
	local clearText = "Clear goal: nothing to buy"
	local function target(change)
		local stepped = change > 0 and (math.floor(control.goal / 5) + 1) * 5 or (math.ceil(control.goal / 5) - 1) * 5
		return math.max(control.minGoal, math.min(control.routeEnd, stepped))
	end
	control.stepper = Style.Stepper(control, 28, 44, function(change)
		local goal = target(change)
		if goal ~= control.goal then onSet(goal) end
	end, function(typed)
		local goal = math.max(control.minGoal, math.min(control.routeEnd, typed))
		if goal ~= control.goal then onSet(goal) end
	end)
	control.stepper:SetPoint("RIGHT")
	for _, part in ipairs({ { control.stepper.less, -1 }, { control.stepper.more, 1 } }) do
		part[1]:HookScript("OnEnter", function(self)
			if not self.isOn then return end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			local goal = target(part[2])
			GameTooltip:SetText(goal > control.minGoal and ("Goal " .. goal) or clearText, 1, 1, 1)
			Style.ShowTooltip()
		end)
	end
	control.label = Style.Text(control, Style.size.caption, "textDim")
	control.label:SetText("Goal")
	control.label:SetPoint("RIGHT", control.stepper, "LEFT", -8, 0)
	control.clear = Style.GlyphButton(control, "close", function() onSet(control.minGoal) end)
	control.clear:SetSize(24, 24)
	control.clear.glyph:SetSize(12, 12)
	control.clear:SetPoint("RIGHT", control.label, "LEFT", -4, 0)
	control.clear:HookScript("OnEnter", function()
		GameTooltip:SetOwner(control.clear, "ANCHOR_TOP")
		GameTooltip:SetText(clearText, 1, 1, 1)
		Style.ShowTooltip()
	end)
	control.clear:HookScript("OnLeave", function() GameTooltip:Hide() end)
	control:SetWidth(24 + 4 + textWidth(captionMeasure, "Goal") + 8 + control.stepper:GetWidth())
	-- goal: the path's end now; minGoal: your skill; routeEnd: the route's end.
	function control.Set(goal, minGoal, routeEnd)
		local isCleared = goal == 0
		-- A cleared goal, or one behind your skill, shows your skill.
		goal = math.max(goal, minGoal)
		control.goal, control.minGoal, control.routeEnd = goal, minGoal, routeEnd
		control.stepper:Set(goal, goal > minGoal, goal < routeEnd, isCleared and "textDim" or goal < routeEnd and "goldHover" or "text")
		control.clear:SetShown(not isCleared)
	end
	return control
end

-- The green "Switch to better path" button over the list, the view's primary: a light-to-deep green gradient with a
-- light top edge and a soft shadow, dark text, a trend glyph, then a thin divider and the gain. "Update path" is the
-- same in gold with the settings glyph, and its gain can be a loss.
local function createPathButton(parent, onClick, labelText, topColor, bottomColor, glyphName)
	local button = CreateFrame("Button", nil, parent)
	button:SetHeight(40)
	Style.Shadow(button, 6, Style.radius.control)
	Style.RoundedFill(button, Style.radius.control):SetGradient(topColor or "greenLight", bottomColor or "greenDeep")
	local edge = button:CreateTexture(nil, "BORDER")
	edge:SetColorTexture(1, 1, 1, 0.45)
	edge:SetHeight(1)
	edge:SetPoint("TOPLEFT", Style.radius.control, 0)
	edge:SetPoint("TOPRIGHT", -Style.radius.control, 0)
	Style.AddHighlight(button, 0.14)
	button.label = Style.Text(button, Style.size.body, "ink", true)
	button.label:SetFontObject(Style.FontObject(Style.size.body, true))
	button.label:SetText(labelText or "Switch to better path")
	button.glyph = Style.Glyph(button, glyphName or "trend", 16, "ink")
	button.divider = button:CreateTexture(nil, "ARTWORK")
	button.divider:SetColorTexture(0.067, 0.071, 0.078, 0.28)
	button.divider:SetSize(1, 20)
	button.gain = Style.Text(button, Style.size.body, "ink", true)
	button.gain:SetFontObject(Style.FontObject(Style.size.body, true))
	button:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick()
	end)
	-- From the left edge in whole units: centered on the button, an odd width put the text on half a pixel.
	local function place(self)
		if not self.contentWidth then return end
		local left = math.floor((self:GetWidth() - self.contentWidth) / 2)
		self.glyph:ClearAllPoints()
		self.glyph:SetPoint("LEFT", left, 0)
		self.label:ClearAllPoints()
		self.label:SetPoint("LEFT", left + 24, 0)
		self.divider:ClearAllPoints()
		self.divider:SetPoint("LEFT", left + 24 + self.labelWidth + 12, 0)
		self.gain:ClearAllPoints()
		self.gain:SetPoint("LEFT", left + 24 + self.labelWidth + 25, 0)
	end
	button:SetScript("OnSizeChanged", place)
	-- gain: gold, or a text ("25 min faster").
	function button:SetGain(gain, measure)
		self.gain:SetText(type(gain) == "string" and gain or (gain < 0 and "-" or "+") .. Style.GoldText(gain, "plain"))
		local gainWidth = textWidth(measure, self.gain:GetText())
		self.labelWidth = textWidth(measure, self.label:GetText())
		self.contentWidth = 16 + 8 + self.labelWidth + 25 + gainWidth
		place(self)
	end
	return button
end

----------------------------------------------------------------------------------------------------
-- History (History.lua): the top boxes and the sections (left), the picked row (right)
----------------------------------------------------------------------------------------------------
-- The game fonts have no arrow character: the glyph goes inline, tinted textDim.
local rangeArrow = "|T" .. Style.media .. "glyphs\\arrow:0:0:0:0:32:32:0:32:0:32:133:143:163|t"
Planner.rangeArrow = rangeArrow
local historyIconSize, historyIndent = 28, 18
local historyRowHeights = { header = 30, section = 44 }
local historyBoxHeight = 64
local learnedSourceLabels = { a = "AH", v = "Vendor", t = "Trainer", f = "Gift or drop" }
local outChipKinds = { AH = "green", Vendor = "amber", Expired = "red", Cancelled = "red" }
-- The count columns of a row and of the picked row's card, then Profit after a thin line.
local historyCountHeads = { "Crafts", "AH", "Vendor", "Other", "Unsold" }
local catchCountHeads = { "Caught", "AH", "Vendor", "Other", "Unsold" }
local historyCountFields = { "crafts", "soldAh", "soldVendor", "other", "held" }
local otherTooltip = "Given away or deleted"

local function historyRange(from, to)
	return from .. " " .. rangeArrow .. " " .. to
end

-- A count cell: a faint dash for 0; Unsold amber, a green check when every craft left.
local function historyCountText(field, value)
	if field == "held" and value > 0 then return Style.Colorize("amber", tostring(value)) end
	if value == 0 then return field == "held" and "" or Style.Colorize("faint", "–") end
	return tostring(value)
end

-- The name and icon of a history row: the recipe or catch, its pattern, a lure, or the rank trained.
local function historyRowLook(row, route)
	if row.kind == "recipe" or row.kind == "trainer" then return row.recipe.name, Planner.StepIcon(row.recipe) end
	if row.kind == "tool" then return Planner.ItemName({ itemID = row.itemID, name = "Item " .. row.itemID }), C_Item.GetItemIconByID(row.itemID) end
	if row.kind == "pattern" then
		return Planner.ItemName({ itemID = row.itemID, name = "Pattern: " .. (row.recipe and row.recipe.name or "") }), C_Item.GetItemIconByID(row.itemID)
	end
	return route.ranks[row.rankIndex].name, route.icon
end

-- The list: Spent, Earned, Profit and Unsold boxes, the column heads, then Gold making and each rank (a click opens
-- one and closes the others: its recipes, then what was learned).
local function buildHistoryList(card, onRowClick, measures)
	local list = CreateFrame("Frame", nil, card)
	list:Hide()
	local layout = { rowWidth = 300, countWidths = {}, profitWidth = 0 }
	list.boxes = {}
	for index, label in ipairs({ "Spent", "Earned", "Profit", "Unsold" }) do
		local box = CreateFrame("Frame", nil, list)
		box:SetHeight(historyBoxHeight)
		Style.RoundedFill(box, Style.radius.card):SetColor("ink", 0.14)
		box.label = Style.Text(box, Style.size.caption, "textDim")
		box.label:SetPoint("TOPLEFT", 14, -10)
		box.label:SetText(label)
		box.value = Style.Text(box, Style.size.heading, "text", true)
		box.value:SetPoint("TOPLEFT", 14, -32)
		box.check = Style.Glyph(box, "check", 18, "green")
		box.check:SetPoint("TOPLEFT", 14, -34)
		box:EnableMouse(true)
		Style.SetTooltip(box, function(self) return self.tooltip end)
		list.boxes[index] = box
	end
	list.scrollArea = CreateFrame("Frame", nil, list)
	list.scrollArea:SetPoint("TOPLEFT", 0, -(historyBoxHeight + 8))
	list.scrollArea:SetPoint("BOTTOMRIGHT")

	local function createRowParts(row)
		row.wash = Style.Selection(row)
		row.pickedEdge = Style.RoundedBorder(row, Style.radius.control, "gold", 0)
		row.line = Style.Hairline(row, Style.tableLine.row)
		row.line:SetPoint("BOTTOMLEFT")
		row.line:SetPoint("BOTTOMRIGHT")
		row.chevron = Style.Glyph(row, "chevron", 12, "faint")
		row.title = Style.Text(row, Style.size.body, "text", true)
		row.range = Style.Text(row, Style.size.caption, "textDim")
		row.icon = Style.Icon(row, historyIconSize)
		row.name = Style.Wrap(Style.Text(row, Style.size.body), 2)
		row.sub = Style.Text(row, Style.size.caption, "textDim")
		row.divider = Style.Fill(row, "ARTWORK", "white", 0.08)
		row.divider:SetWidth(1)
		row.cells, row.checks = {}, {}
		for index = 1, #historyCountHeads + 1 do
			row.cells[index] = Style.Text(row, Style.size.body)
			row.cells[index]:SetJustifyH("RIGHT")
		end
		row.check = Style.Glyph(row, "check", 14, "green")
		-- The Other head names what Other holds.
		row.otherHover = CreateFrame("Frame", nil, row)
		row.otherHover:EnableMouse(true)
		Style.SetTooltip(row.otherHover, function() return otherTooltip end)
		Style.AddHighlight(row, 0.04)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if button == "RightButton" then searchCraftAtAuction(self.data.row and self.data.row.recipe) else onRowClick(self.data) end
		end)
		row:HookScript("OnEnter", function(self)
			local recipe = self.data.row and self.data.row.recipe
			if not recipe then return end
			GameTooltip_SetDefaultAnchor(GameTooltip, self)
			GameTooltip:SetItemByID(recipe.itemID)
			GameTooltip:Show()
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	end
	local function fillRow(row, data)
		row.data = data
		row:SetHeight(data.height)
		local kind = data.kind
		local centerY = -data.height / 2
		local isHeader, isSection, isItem = kind == "header", kind == "section", kind == "item"
		row.wash:SetShown(data.isPicked or isSection and data.isOpen or false)
		row.wash:SetColor("white", data.isPicked and 0.06 or 0.04)
		row.pickedEdge:SetColor("gold", data.isPicked and 0.6 or 0)
		row.line:SetShown(not data.isPicked)
		row.line:SetColorTexture(1, 1, 1, isHeader and Style.tableLine.head or Style.tableLine.row)
		row:EnableMouse(not isHeader)
		for _, region in ipairs({ row.icon, row.name, row.sub }) do region:SetShown(isItem) end
		row.title:SetShown(isSection)
		row.range:SetShown(isSection)
		row.chevron:SetShown(isSection)
		-- Columns right to left: Profit, the line, Unsold ... Crafts.
		local right = -rowEdge
		local profitCell = row.cells[#historyCountHeads + 1]
		profitCell:SetFontObject(Style.FontObject(isHeader and Style.size.caption or Style.size.body, isSection))
		Style.SetTextColor(profitCell, isHeader and "textDim" or "text")
		profitCell:SetWidth(layout.profitWidth)
		profitCell:ClearAllPoints()
		profitCell:SetPoint("RIGHT", row, "TOPRIGHT", right, centerY)
		profitCell:SetText(isHeader and "Profit" or data.profitText or "")
		right = right - layout.profitWidth - 12
		row.divider:ClearAllPoints()
		row.divider:SetPoint("TOPRIGHT", row, "TOPRIGHT", right, -6)
		row.divider:SetHeight(data.height - 12)
		row.divider:SetShown(true)
		right = right - 1 - 12
		row.check:Hide()
		row.otherHover:Hide()
		for index = #historyCountHeads, 1, -1 do
			local cell, width = row.cells[index], layout.countWidths[index]
			cell:SetFontObject(Style.FontObject(isHeader and Style.size.caption or Style.size.body, isSection))
			Style.SetTextColor(cell, isHeader and "textDim" or "text")
			cell:SetWidth(width)
			cell:ClearAllPoints()
			cell:SetPoint("RIGHT", row, "TOPRIGHT", right, centerY)
			local text = ""
			if isHeader then
				text = layout.heads[index]
			elseif data.counts then
				local field = historyCountFields[index]
				text = historyCountText(field, data.counts[field])
				if field == "held" and data.counts.held == 0 then
					row.check:ClearAllPoints()
					row.check:SetPoint("RIGHT", row, "TOPRIGHT", right, centerY)
					row.check:Show()
				end
			end
			cell:SetText(text)
			if isHeader and historyCountFields[index] == "other" then
				row.otherHover:ClearAllPoints()
				row.otherHover:SetPoint("RIGHT", row, "TOPRIGHT", right, centerY)
				row.otherHover:SetSize(width, 20)
				row.otherHover:Show()
			end
			right = right - width - 14
		end
		if isSection then
			row.chevron:ClearAllPoints()
			row.chevron:SetPoint("LEFT", row, "TOPLEFT", 8, centerY)
			row.chevron:SetRotation(data.isOpen and 0 or math.pi / 2)
			row.title:SetText(data.title)
			row.title:ClearAllPoints()
			row.title:SetPoint("LEFT", row, "TOPLEFT", 8 + 12 + 10, centerY)
			row.range:SetText(data.rangeText or "")
			row.range:ClearAllPoints()
			row.range:SetPoint("LEFT", row.title, "RIGHT", 10, 0)
		end
		if not isItem then return end
		local x = historyIndent + 8
		row.icon:SetIcon(data.icon)
		row.icon:ClearAllPoints()
		row.icon:SetPoint("LEFT", row, "TOPLEFT", x, centerY)
		local textX = x + historyIconSize + 10
		local textTop = (data.height - (data.nameLines * 20 + (data.subText ~= "" and 21 or 0))) / 2
		row.name:SetText(data.name)
		row.name:ClearAllPoints()
		row.name:SetPoint("TOPLEFT", textX, -textTop)
		row.name:SetWidth(layout.nameRight - textX)
		row.name:SetHeight(data.nameLines * 20)
		row.sub:SetText(data.subText)
		row.sub:ClearAllPoints()
		row.sub:SetPoint("TOPLEFT", textX, -(textTop + data.nameLines * 20 + 1))
	end
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtentCalculator(function(_, data) return data.height end)
	view:SetElementInitializer("Button", function(row, data)
		if not row.title then createRowParts(row) end
		fillRow(row, data)
	end)
	list.scrollBox = Style.ScrollList(list.scrollArea, view)

	-- boxes: { { value, tooltip, isCheck } x4 }; rows: { kind = header, section or item, ... }; sizes each row for this
	-- width.
	function list.Fill(boxes, rows, width, heads)
		layout.heads = heads or historyCountHeads
		local boxGap = 8
		local boxWidth = math.floor((width - 3 * boxGap) / 4)
		for index, box in ipairs(list.boxes) do
			local boxData = boxes[index]
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", (index - 1) * (boxWidth + boxGap), 0)
			box:SetWidth(boxWidth)
			box.value:SetText(boxData.value)
			box.value:SetShown(not boxData.isCheck)
			box.check:SetShown(boxData.isCheck or false)
			box.tooltip = boxData.tooltip
		end
		layout.rowWidth = width - scrollSpace
		for index, head in ipairs(layout.heads) do layout.countWidths[index] = textWidth(measures.caption, head) end
		layout.profitWidth = textWidth(measures.caption, "Profit")
		for _, data in ipairs(rows) do
			local measure = data.kind == "section" and measures.bodySemibold or measures.body
			for index, field in ipairs(historyCountFields) do
				if data.counts then
					layout.countWidths[index] = math.max(layout.countWidths[index], textWidth(measure, tostring(data.counts[field])))
				end
			end
			if data.profitText then layout.profitWidth = math.max(layout.profitWidth, textWidth(measure, data.profitText)) end
		end
		local columnsWidth = rowEdge + layout.profitWidth + 12 + 1 + 12
		for _, countWidth in ipairs(layout.countWidths) do columnsWidth = columnsWidth + countWidth + 14 end
		layout.nameRight = layout.rowWidth - columnsWidth
		local signatureParts = {}
		for _, data in ipairs(rows) do
			if data.kind == "item" then
				local nameRoom = layout.nameRight - (historyIndent + 8 + historyIconSize + 10)
				data.nameLines = lineCount(measures.body, data.name, nameRoom) > 1 and 2 or 1
				data.height = math.max(48, 8 + data.nameLines * 20 + (data.subText ~= "" and 21 or 0) + 8)
			else
				data.height = historyRowHeights[data.kind]
			end
			signatureParts[#signatureParts + 1] = data.key .. ":" .. data.height
		end
		Style.ShowListData(list.scrollBox, table.concat(signatureParts, ","), rows, function() return CreateDataProvider(rows) end, fillRow)
	end
	return list
end

-- The picked row on the right: icon, name, range and Profit; a card with the five counts; then CRAFTED, SOLD, OTHER,
-- UNSOLD and DEPOSITS LOST by day (hover: each craft or item). A learned row: PAID.
local historyLineHeight = 30
local function buildHistoryDetail(card, measures)
	local panel = CreateFrame("Frame", nil, card)
	panel:SetPoint("TOPLEFT", 16, -16)
	panel:SetPoint("BOTTOMRIGHT", -16, 16)
	panel:Hide()
	panel.icon = Style.Icon(panel, 44)
	panel.icon:SetPoint("TOPLEFT")
	panel.profitLabel = Style.Text(panel, Style.size.caption, "textDim")
	panel.profitLabel:SetPoint("TOPRIGHT")
	panel.profitLabel:SetText("Profit")
	panel.profit = Style.Text(panel, Style.size.heading, "text", true)
	panel.profit:SetPoint("TOPRIGHT", 0, -20)
	panel.name = Style.Wrap(Style.Text(panel, Style.size.title, "text", true), 2)
	panel.name:SetPoint("TOPLEFT", 44 + 12, 0)
	panel.sub = Style.Text(panel, Style.size.caption, "textDim")
	panel.sub:SetPoint("TOPLEFT", panel.name, "BOTTOMLEFT", 0, -4)
	panel.countCard = CreateFrame("Frame", nil, panel)
	panel.countCard:SetHeight(historyBoxHeight)
	Style.RoundedFill(panel.countCard, Style.radius.card):SetColor("ink", 0.14)
	panel.counts = {}
	for index in ipairs(historyCountHeads) do
		local column = CreateFrame("Frame", nil, panel.countCard)
		column:SetHeight(historyBoxHeight)
		column.head = Style.Text(column, Style.size.caption, "textDim")
		column.head:SetPoint("TOP", 0, -10)
		column.value = Style.Text(column, Style.size.heading, "text", true)
		column.value:SetPoint("TOP", 0, -32)
		column.check = Style.Glyph(column, "check", 18, "green")
		column.check:SetPoint("TOP", 0, -34)
		if historyCountFields[index] == "other" then
			column:EnableMouse(true)
			Style.SetTooltip(column, function() return otherTooltip end)
		end
		panel.counts[index] = column
	end
	panel.area = Style.ScrollArea(panel)
	local content = panel.area.content
	panel.captions, panel.lines = {}, {}

	local function lineAt(index)
		local line = panel.lines[index]
		if line then return line end
		line = CreateFrame("Button", nil, content)
		line:SetHeight(historyLineHeight)
		line.date = Style.Text(line, Style.size.body, "textDim")
		line.date:SetPoint("LEFT")
		line.left = Style.Text(line, Style.size.body)
		line.chip = Style.Chip(line)
		line.money = Style.Text(line, Style.size.body)
		line.money:SetJustifyH("RIGHT")
		line.money:SetPoint("RIGHT")
		line.count = Style.Text(line, Style.size.body)
		line.count:SetJustifyH("RIGHT")
		line:SetScript("OnEnter", function(self)
			if not self.each then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.tooltipTitle, 1, 1, 1)
			local parts = {}
			for _, copper in ipairs(self.each) do parts[#parts + 1] = Style.GoldText(copper) end
			GameTooltip:AddLine(table.concat(parts, ", "), 1, 1, 1, true)
			Style.ShowTooltip()
		end)
		line:SetScript("OnLeave", function() GameTooltip:Hide() end)
		panel.lines[index] = line
		return line
	end

	-- data: a history row; route: the profession's route; width: the card's inner width; unsold: { { chip, count,
	-- copper } } at today's prices.
	function panel.Fill(data, route, width, unsold)
		panel:Show()
		local name, icon = historyRowLook(data, route)
		panel.icon:SetIcon(icon)
		local isRecipe = data.kind == "recipe"
		local profitText = costText(data.spent - (data.madeBack or 0))
		panel.profit:SetText(profitText)
		local profitWidth = math.max(textWidth(measures.heading, profitText), textWidth(measures.caption, "Profit"))
		panel.name:SetText(name)
		panel.name:SetWidth(width - (44 + 12) - profitWidth - 12)
		if isRecipe then
			panel.sub:SetText(data.isForGold and "Gold making" or historyRange(data.from, data.to))
		else
			panel.sub:SetText((data.kind == "pattern" and "Pattern" or data.kind == "tool" and "Vendor" or "Trainer") .. " · " .. date("%b %d", data.at))
		end
		for index, column in ipairs(panel.counts) do column.head:SetText((data.isCatch and catchCountHeads or historyCountHeads)[index]) end
		local nameLines = lineCount(measures.title, name, width - (44 + 12) - profitWidth - 12) > 1 and 2 or 1
		local top = math.max(44, nameLines * 22 + 4 + 18) + 16
		panel.countCard:SetShown(isRecipe)
		if isRecipe then
			panel.countCard:ClearAllPoints()
			panel.countCard:SetPoint("TOPLEFT", 0, -top)
			panel.countCard:SetWidth(width)
			local columnWidth = width / #historyCountHeads
			for index, column in ipairs(panel.counts) do
				local field = historyCountFields[index]
				column:ClearAllPoints()
				column:SetPoint("TOPLEFT", (index - 1) * columnWidth, 0)
				column:SetWidth(columnWidth)
				column.value:SetText(historyCountText(field, data[field]))
				column.check:SetShown(field == "held" and data.held == 0)
			end
			top = top + historyBoxHeight + 8
		end
		panel.area:ClearAllPoints()
		panel.area:SetPoint("TOPLEFT", 0, -top)
		panel.area:SetPoint("BOTTOMRIGHT")
		-- Chips line up after the widest date.
		local chipX = textWidth(measures.body, "Nov 30") + 16
		local countRight = 96 + 12
		local y, lineIndex, captionIndex = 0, 0, 0
		local function addCaption(text)
			captionIndex = captionIndex + 1
			local caption = panel.captions[captionIndex] or Style.Text(content, Style.size.caption, "gold", true)
			panel.captions[captionIndex] = caption
			caption:SetText(text)
			caption:ClearAllPoints()
			caption:SetPoint("TOPLEFT", 0, -(y + 14))
			caption:Show()
			y = y + 14 + 22
		end
		-- line: { at, leftText, chipKind, chipText, count, copper, each, tooltipTitle }
		local function addLine(line)
			lineIndex = lineIndex + 1
			local frame = lineAt(lineIndex)
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", 0, -y)
			frame:SetWidth(width)
			frame.date:SetText(line.at and date("%b %d", line.at) or "")
			frame.left:SetText(line.leftText or "")
			frame.left:ClearAllPoints()
			frame.left:SetPoint("LEFT", chipX, 0)
			frame.chip:SetShown(line.chipText ~= nil)
			if line.chipText then
				frame.chip:Set(line.chipKind, line.chipText)
				frame.chip:ClearAllPoints()
				frame.chip:SetPoint("LEFT", chipX - 4, 0)
			end
			frame.count:SetText(line.count and ("×" .. line.count) or "")
			frame.count:ClearAllPoints()
			frame.count:SetPoint("RIGHT", -countRight, 0)
			frame.money:SetText(line.isNoMoney and "" or line.copper and Style.GoldText(line.copper) or Style.Colorize("amber", "No price"))
			frame.each, frame.tooltipTitle = line.each, line.tooltipTitle
			frame:Show()
			y = y + historyLineHeight
		end
		local function addDays(caption, days, chipKinds)
			if #days == 0 then return end
			addCaption(caption)
			for _, day in ipairs(days) do
				local dayText = date("%b %d", day.at)
				local isCrafted = day.from ~= nil
				addLine({ at = day.at, leftText = isCrafted and not data.isForGold and historyRange(day.from, day.to) or nil,
					chipKind = not isCrafted and (chipKinds[day.label] or "neutral") or nil, chipText = not isCrafted and day.label or nil,
					count = day.count, copper = day.copper, each = day.each,
					tooltipTitle = isCrafted and (dayText .. ", each craft") or (dayText .. " " .. day.label .. ", each") })
			end
		end
		if data.isCatch then
			-- Each day's catches with the zone; they cost nothing.
			addCaption("CAUGHT")
			for _, day in ipairs(data.crafted) do addLine({ at = day.at, leftText = day.label, count = day.count, isNoMoney = true }) end
		elseif isRecipe then
			addDays("CRAFTED", data.crafted, {})
		end
		if data.opened then
			-- What came out of the ones you opened, at today's sale value; coins as they came.
			addCaption("OPENED")
			for _, entry in ipairs(data.opened.items) do
				local value = Planner.SaleValue(entry.itemID)
				local itemName = Planner.CatchLook(entry.itemID).name
				addLine({ leftText = itemName, count = entry.count, copper = value and value * entry.count, each = value and { value } or nil,
					tooltipTitle = itemName })
			end
			if data.opened.copper > 0 then addLine({ leftText = "Coins", copper = data.opened.copper }) end
		end
		if isRecipe then
			addDays("SOLD", data.sold, outChipKinds)
			addDays("OTHER", data.others, {})
			if #unsold > 0 then addCaption("UNSOLD") end
			for _, place in ipairs(unsold) do
				addLine({ chipKind = "neutral", chipText = place.chip, count = place.count, copper = place.copper })
			end
			addDays("DEPOSITS LOST", data.deposits, { Expired = "red", Cancelled = "red" })
		else
			addCaption("PAID")
			addLine({ at = data.at, chipKind = "neutral", chipText = learnedSourceLabels[data.source], copper = data.spent })
		end
		for index = lineIndex + 1, #panel.lines do panel.lines[index]:Hide() end
		for index = captionIndex + 1, #panel.captions do panel.captions[index]:Hide() end
		panel.area:SetContentHeight(y)
	end
	return panel
end

----------------------------------------------------------------------------------------------------
-- The path you took (History.lua): done rows above your skill in Skill up, and your crafts for gold in Gold making
----------------------------------------------------------------------------------------------------
-- Unsold crafts of a history row: posted ones at AH, the rest in bags, at today's prices: { { chip, count, copper } }
-- and what they make if all sell at AH today, after the cut.
local function unsoldPlaces(row)
	if row.kind ~= "recipe" or row.held <= 0 then return {}, 0 end
	local itemID = row.recipe.itemID
	local value, _, auctionNet = Planner.SaleValue(itemID)
	local postedCount = 0
	for _, post in ipairs(FikaPlannerDB.craftHistory.posted[itemID] or {}) do postedCount = postedCount + post[1] end
	postedCount = math.min(postedCount, row.held)
	local places = {}
	-- Posted copies sell at AH: never the rest way's value.
	local postedValue = auctionNet or value
	if postedCount > 0 then places[1] = { chip = "At AH", count = postedCount, copper = postedValue and postedValue * postedCount } end
	if row.held > postedCount then
		places[#places + 1] = { chip = "In bags", count = row.held - postedCount, copper = value and value * (row.held - postedCount) }
	end
	return places, (auctionNet or value or 0) * row.held
end

local function craftsChangeText(change)
	if change == 0 then return Style.Colorize("textDim", "Same") end
	return change < 0 and Style.Colorize("green", -change .. " fewer") or Style.Colorize("amber", change .. " more")
end
-- The plan's profit. A recipe row's spent never holds its pattern or training (History.lua keeps them as learned rows
-- of the rank), so isRecipe leaves the plan's learn cost out too.
local function planProfitOf(plan, isRecipe)
	return plan.earned - plan.spent + (isRecipe and plan.learn or 0)
end

-- "-98.47g vs plan": a history record's profit ({ plan, spent, madeBack }) against the plan, faint under the money.
local function planText(record, isRecipe)
	if not record.plan then return nil end
	return Style.GoldText((record.madeBack or 0) - record.spent - planProfitOf(record.plan, isRecipe), "profit") .. " vs plan"
end

-- A done row's parts, made on its first done draw: most rows never are one.
local function doneParts(row)
	if row.done then return row.done end
	local done = CreateFrame("Frame", nil, row)
	done:SetAllPoints(row)
	done.result = Style.StatusLine(done, Style.size.caption)
	done.unsold = Style.Text(done, Style.size.caption, "amber")
	done.plan = Style.Text(done, Style.size.caption, "faint")
	done.plan:SetJustifyH("RIGHT")
	done.crafts = Style.Text(done, Style.size.body, "faint")
	done.crafts:SetJustifyH("RIGHT")
	done.line = Style.Fill(done, "ARTWORK", "gold", 0.7)
	done.line:SetHeight(1)
	done.pill = CreateFrame("Frame", nil, done)
	done.pill:SetHeight(20)
	Style.Pill(done.pill, 20, "gold", 1)
	done.pill.label = Style.Text(done.pill, Style.size.caption, "ink", true)
	done.pill.label:SetPoint("CENTER")
	row.done = done
	return done
end

-- Sold and unsold after x: a coin and "7 sold", amber "12 unsold"; a green check "All sold" when none is left.
-- isRight: x is the right edge.
local function placeDoneResults(row, done, data, x, y, isRight)
	local soldWidth, unsoldWidth = data.soldWidth or 0, data.unsoldWidth or 0
	local left = isRight and (x - soldWidth - (unsoldWidth > 0 and soldWidth > 0 and 12 or 0) - unsoldWidth) or x
	if data.soldText then
		done.result:Set(data.soldText, data.held == 0 and "green" or "textDim", data.held == 0 and "check" or "coin")
		if data.held > 0 then Style.SetGlyph(done.result.glyph, "coin", "green") end
		done.result:SetWidth(soldWidth)
		done.result:ClearAllPoints()
		done.result:SetPoint("LEFT", row, "TOPLEFT", left, y)
		done.result:Show()
		left = left + soldWidth + 12
	end
	if data.unsoldText then
		done.unsold:SetText(data.unsoldText)
		done.unsold:ClearAllPoints()
		done.unsold:SetPoint("LEFT", row, "TOPLEFT", left, y)
		done.unsold:Show()
	end
end

-- Done rows: a folded rank (or Gold making), a recipe you crafted, a pattern or training you paid, and the gold line
-- at your skill between what you did and what is planned.
function fillDoneRow(row, data, layout)
	for _, region in ipairs({ row.rankName, row.rankTo, row.rankCost, row.rankMeta, row.chevron, row.icon, row.stepName, row.cost, row.range,
		row.crafts, row.time, row.colorBar, row.placeGlyph, row.noAuctionBadge, row.clock, row.cooldown }) do region:Hide() end
	for _, chip in ipairs(row.chipPool or {}) do chip:Hide() end
	local done = doneParts(row)
	done:Show()
	for _, region in ipairs({ done.result, done.unsold, done.plan, done.crafts, done.line, done.pill }) do region:Hide() end
	row.wash:SetShown(data.isDoneOpen or false)
	if data.isDoneOpen then row.wash:SetColor("white", 0.05) end
	if data.kind == "now" then
		local centerY = -data.height / 2
		done.pill.label:SetText("Skill " .. data.skill)
		done.pill:SetWidth(math.ceil(done.pill.label:GetStringWidth()) + 20)
		done.pill:ClearAllPoints()
		done.pill:SetPoint("LEFT", row, "TOPLEFT", iconX - 4, centerY)
		done.line:ClearAllPoints()
		done.line:SetPoint("LEFT", done.pill, "RIGHT", 10, 0)
		done.line:SetPoint("RIGHT", row, "TOPRIGHT", -rowEdge, centerY)
		done.pill:Show()
		done.line:Show()
		return
	end
	local centerY = -data.titleHeight / 2
	row.cost:SetText(data.costText or "")
	row.cost:SetWidth(layout.costWidth)
	row.cost:ClearAllPoints()
	row.cost:SetPoint("RIGHT", row, "TOPRIGHT", -rowEdge, centerY + (data.planText and 9 or 0))
	row.cost:Show()
	if data.planText then
		done.plan:SetText(data.planText)
		done.plan:ClearAllPoints()
		done.plan:SetPoint("RIGHT", row, "TOPRIGHT", -rowEdge, centerY - 10)
		done.plan:Show()
	end
	local craftsRight = rowEdge + layout.costWidth + 16
	if data.crafts then
		done.crafts:SetText("×" .. data.crafts)
		done.crafts:ClearAllPoints()
		done.crafts:SetPoint("RIGHT", row, "TOPRIGHT", -craftsRight, centerY)
		done.crafts:Show()
	end
	if data.kind == "doneRank" then
		row.rankName:SetText(data.title)
		Style.SetTextColor(row.rankName, "textDim")
		row.rankName:ClearAllPoints()
		row.rankName:SetPoint("LEFT", row, "TOPLEFT", iconX, centerY)
		row.rankName:Show()
		row.rankTo:SetText(data.rangeText or "")
		Style.SetTextColor(row.rankTo, "textDim")
		row.rankTo:ClearAllPoints()
		row.rankTo:SetPoint("LEFT", row.rankName, "RIGHT", 10, 0)
		row.rankTo:SetShown(data.rangeText ~= nil)
		row.chevron:ClearAllPoints()
		row.chevron:SetPoint("LEFT", data.rangeText and row.rankTo or row.rankName, "RIGHT", 8, 0)
		row.chevron:SetRotation(data.isExpanded and 0 or math.pi / 2)
		row.chevron:Show()
		placeDoneResults(row, done, data, layout.rowWidth - craftsRight - layout.doneCraftsWidth - 16, centerY, true)
		return
	end
	row.icon:SetIcon(data.icon)
	row.icon:SetDone(true)
	row.icon:SetSize(stepIconSize, stepIconSize)
	row.icon:ClearAllPoints()
	row.icon:SetPoint("LEFT", row, "TOPLEFT", iconX, centerY)
	row.icon:Show()
	local nameTop = 9
	row.stepName:SetText(data.name)
	Style.SetTextColor(row.stepName, "faint")
	row.stepName:ClearAllPoints()
	row.stepName:SetPoint("TOPLEFT", nameX, -nameTop)
	row.stepName:SetPoint("TOPRIGHT", -(craftsRight + layout.doneCraftsWidth + 12), -nameTop)
	row.stepName:SetHeight(data.nameLines * 20)
	row.stepName:Show()
	local lineY = -(nameTop + data.nameLines * 20 + 1)
	row.range:SetText(data.subText or "")
	Style.SetTextColor(row.range, "textDim")
	row.range:ClearAllPoints()
	row.range:SetPoint("TOPLEFT", nameX, lineY)
	row.range:SetWidth(data.subWidth)
	row.range:Show()
	placeDoneResults(row, done, data, nameX + data.subWidth + 14, lineY - 9)
	local panel = layout.donePanel
	if data.isDoneOpen then
		panel:SetParent(row)
		panel:ClearAllPoints()
		panel:SetPoint("TOPLEFT", row, "TOPLEFT", nameX, -(data.titleHeight + 2))
		panel:SetWidth(layout.doneWidth)
		panel:SetHeight(data.height - data.titleHeight - 12)
		panel.host = row
		panel:Show()
	end
end

-- Plan, Result and Diff cells of Crafts, Spent, Earned and Profit; result: { crafts, spent, madeBack }. Each Diff is
-- what it did to the profit. learnSpent (a rank): the training and patterns in result.spent, shown as their own row
-- against the plan's learn costs; without it (a recipe row) the plan's learn costs are left out. Also returns the
-- result's profit and the plan's. Entries carry key, and isBold on Profit.
local function planTableEntries(result, plan, learnSpent)
	local profit = result.madeBack - result.spent
	local planProfit = plan and planProfitOf(plan, learnSpent == nil)
	local entries = { { "Crafts", plan and tostring(plan.crafts), tostring(result.crafts), plan and craftsChangeText(result.crafts - plan.crafts), key = "crafts" } }
	local craftSpent, planCraftSpent = result.spent - (learnSpent or 0), plan and plan.spent - plan.learn
	entries[#entries + 1] = { "Spent", plan and Style.GoldText(planCraftSpent), Style.GoldText(craftSpent),
		plan and Style.GoldText(planCraftSpent - craftSpent, "profit"), key = "spent" }
	if learnSpent then
		entries[#entries + 1] = { "Training and patterns", plan and Style.GoldText(plan.learn), Style.GoldText(learnSpent),
			plan and Style.GoldText(plan.learn - learnSpent, "profit"), key = "learn" }
	end
	entries[#entries + 1] = { "Earned", plan and Style.GoldText(plan.earned), Style.GoldText(result.madeBack),
		plan and Style.GoldText(result.madeBack - plan.earned, "profit"), key = "earned" }
	entries[#entries + 1] = { "Profit", plan and Style.GoldText(planProfit, "profit"), Style.GoldText(profit, "profit"),
		plan and Style.GoldText(profit - planProfit, "profit"), key = "profit", isBold = true }
	return entries, profit, planProfit
end

-- The open done row: plan against result (Crafts, Spent, Earned, Profit; only the result without a plan), then how
-- the crafts left: SOLD, OTHER, UNSOLD and DEPOSITS LOST by day, beside the table when there is room.
local doneCellWidth, doneListGap, doneListMin = 96, 28, 260
local donePlanHeads = { "Plan", "Result", "Diff" }
local function createDonePanel(parent, measures)
	local panel = CreateFrame("Frame", nil, parent)
	panel:Hide()
	panel.heads, panel.gridRows, panel.captions, panel.lines = {}, {}, {}, {}
	for index = 1, 3 do
		panel.heads[index] = Style.Text(panel, Style.size.caption, "textDim")
		panel.heads[index]:SetJustifyH("RIGHT")
	end
	panel.headLine = Style.Hairline(panel, 0.18)
	local function gridRow(index)
		local row = panel.gridRows[index]
		if row then return row end
		local isBold = index == 4
		row = CreateFrame("Frame", nil, panel)
		row:SetHeight(30)
		row.label = Style.Text(row, Style.size.body, isBold and "text" or "textDim", isBold)
		row.label:SetPoint("LEFT")
		row.cells = {}
		for cell = 1, 3 do
			row.cells[cell] = Style.Text(row, Style.size.body, "text", isBold)
			row.cells[cell]:SetJustifyH("RIGHT")
		end
		row.line = Style.Hairline(row, 0.06)
		row.line:SetPoint("BOTTOMLEFT")
		row.line:SetPoint("BOTTOMRIGHT")
		Style.SetTooltip(row, function(self) return self.tooltip, self.tooltipBody end)
		panel.gridRows[index] = row
		return row
	end
	local function lineAt(index)
		local line = panel.lines[index]
		if line then return line end
		line = CreateFrame("Frame", nil, panel)
		line:SetHeight(historyLineHeight)
		line.date = Style.Text(line, Style.size.body, "textDim")
		line.date:SetPoint("LEFT")
		line.chip = Style.Chip(line)
		line.count = Style.Text(line, Style.size.body, "textDim")
		line.count:SetJustifyH("RIGHT")
		line.money = Style.Text(line, Style.size.body)
		line.money:SetJustifyH("RIGHT")
		line.money:SetPoint("RIGHT")
		line.hairline = Style.Hairline(line, 0.06)
		line.hairline:SetPoint("BOTTOMLEFT")
		line.hairline:SetPoint("BOTTOMRIGHT")
		Style.SetTooltip(line, function(self)
			if not self.each then return end
			local parts = {}
			for _, copper in ipairs(self.each) do parts[#parts + 1] = Style.GoldText(copper) end
			return self.tooltipTitle, table.concat(parts, ", ")
		end)
		panel.lines[index] = line
		return line
	end

	-- data: { row = a history recipe row, unsold = unsoldPlaces, afterSale }. Lays the panel out for width; returns
	-- its height.
	function panel.Fill(data, width)
		local row, plan = data.row, data.row.plan
		local labelWidth = textWidth(measures.body, "Earned") + 24
		local gridWidth = labelWidth + (plan and 3 or 1) * doneCellWidth
		local crafted = {}
		for _, day in ipairs(row.crafted) do
			crafted[#crafted + 1] = date("%b %d", day.at) .. "   " .. historyRange(day.from, day.to) .. "   ×" .. day.count .. "   " .. Style.GoldText(day.copper)
		end
		for _, day in ipairs(row.deposits) do
			crafted[#crafted + 1] = date("%b %d", day.at) .. "   " .. day.label .. " deposit ×" .. day.count .. "   " .. Style.GoldText(day.copper)
		end
		local entries, profit = planTableEntries(row, plan)
		for _, entry in ipairs(entries) do
			if entry.key == "spent" then entry.tooltip, entry.tooltipBody = "Crafted", table.concat(crafted, "\n") end
			if entry.key == "profit" then
				entry.tooltip = row.held > 0 and data.afterSale > 0 and "If unsold sell at AH today" or nil
				entry.tooltipBody = Style.GoldText(profit + data.afterSale, "profit")
			end
		end
		local y = 0
		for index, head in ipairs(panel.heads) do
			if plan then head:SetText(donePlanHeads[index]) end
			head:SetShown(plan ~= nil)
			head:ClearAllPoints()
			head:SetPoint("TOPRIGHT", panel, "TOPLEFT", labelWidth + index * doneCellWidth, -4)
		end
		panel.headLine:SetShown(plan ~= nil)
		if plan then
			panel.headLine:ClearAllPoints()
			panel.headLine:SetPoint("TOPLEFT", 0, -24)
			panel.headLine:SetWidth(gridWidth)
			y = 24
		end
		for index, entry in ipairs(entries) do
			local gridLine = gridRow(index)
			gridLine:ClearAllPoints()
			gridLine:SetPoint("TOPLEFT", 0, -y)
			gridLine:SetWidth(gridWidth)
			gridLine.label:SetText(entry[1])
			for cell = 1, 3 do
				local text = gridLine.cells[cell]
				local value = plan and entry[cell + 1] or (cell == 1 and entry[3] or nil)
				text:SetShown(value ~= nil)
				text:SetText(value or "")
				text:ClearAllPoints()
				text:SetPoint("RIGHT", gridLine, "LEFT", labelWidth + cell * doneCellWidth, 0)
			end
			gridLine.tooltip, gridLine.tooltipBody = entry.tooltip, entry.tooltipBody
			gridLine:EnableMouse(entry.tooltip ~= nil)
			gridLine.line:SetShown(index < #entries)
			gridLine:Show()
			y = y + 30
		end
		local gridHeight = y
		local isBeside = width >= gridWidth + doneListGap + doneListMin
		local listX = isBeside and gridWidth + doneListGap or 0
		local listWidth = width - listX
		y = isBeside and 0 or gridHeight + 8
		local chipX = textWidth(measures.body, "Nov 30") + 12
		local moneyWidth = 0
		local lineIndex, captionIndex = 0, 0
		local function addCaption(text)
			captionIndex = captionIndex + 1
			local caption = panel.captions[captionIndex] or Style.Text(panel, Style.size.caption, "gold", true)
			panel.captions[captionIndex] = caption
			caption:SetText(text)
			caption:ClearAllPoints()
			caption:SetPoint("TOPLEFT", listX, -(y + 4))
			caption:Show()
			y = y + 24
		end
		local function addLine(line)
			lineIndex = lineIndex + 1
			local frame = lineAt(lineIndex)
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", listX, -y)
			frame:SetWidth(listWidth)
			frame.date:SetText(line.at and date("%b %d", line.at) or "")
			frame.chip:SetShown(line.chipText ~= nil)
			if line.chipText then
				frame.chip:Set(line.chipKind, line.chipText)
				frame.chip:ClearAllPoints()
				frame.chip:SetPoint("LEFT", line.at and chipX or 0, 0)
			end
			frame.money:SetText(line.copper and Style.GoldText(line.copper) or Style.Colorize("amber", "No price"))
			moneyWidth = math.max(moneyWidth, textWidth(measures.body, frame.money:GetText()))
			frame.count:SetText("×" .. line.count)
			frame.each, frame.tooltipTitle = line.each, line.tooltipTitle
			frame:EnableMouse(line.each ~= nil)
			frame:Show()
			y = y + historyLineHeight
		end
		local function addDays(caption, days, chipKinds)
			if #days == 0 then return end
			addCaption(caption)
			for _, day in ipairs(days) do
				addLine({ at = day.at, chipKind = chipKinds[day.label] or "neutral", chipText = day.label, count = day.count, copper = day.copper,
					each = day.each, tooltipTitle = date("%b %d", day.at) .. " " .. day.label .. ", each" })
			end
		end
		addDays("SOLD", row.sold, outChipKinds)
		addDays("OTHER", row.others, {})
		if #data.unsold > 0 then addCaption("UNSOLD") end
		for _, place in ipairs(data.unsold) do addLine({ chipKind = "neutral", chipText = place.chip, count = place.count, copper = place.copper }) end
		addDays("DEPOSITS LOST", row.deposits, { Expired = "red", Cancelled = "red" })
		-- Counts line up left of the widest money.
		for index = 1, lineIndex do
			local count = panel.lines[index].count
			count:ClearAllPoints()
			count:SetPoint("RIGHT", panel.lines[index], "RIGHT", -(moneyWidth + 16), 0)
		end
		for index = lineIndex + 1, #panel.lines do panel.lines[index]:Hide() end
		for index = captionIndex + 1, #panel.captions do panel.captions[index]:Hide() end
		return math.max(gridHeight, y)
	end
	return panel
end

-- The done rows of a history section: each recipe you crafted, then what was learned. openKey: the open one's key.
local function doneRowsOf(rows, sectionKey, section, route, openKey)
	for _, historyRow in ipairs(section.rows) do
		local name, icon = historyRowLook(historyRow, route)
		local isRecipe = historyRow.kind == "recipe"
		local key = "done:" .. sectionKey .. ":" .. historyRow.kind .. ":" .. (historyRow.recipe and (historyRow.recipe.spellID or historyRow.recipe.itemID)
			or historyRow.itemID or historyRow.rankIndex) .. ":" .. (historyRow.at or "")
		local data = { kind = isRecipe and "done" or "doneLearned", key = key, row = historyRow, name = name, icon = icon,
			costText = costText(historyRow.spent - (historyRow.madeBack or 0)), planText = isRecipe and planText(historyRow, true) or nil }
		if isRecipe then
			data.crafts, data.held = historyRow.crafts, historyRow.held
			data.subText = historyRow.isForGold and nil or historyRange(historyRow.from, historyRow.to)
			local sold = historyRow.soldAh + historyRow.soldVendor
			data.soldText = historyRow.held == 0 and "All sold" or sold > 0 and (sold .. " sold") or nil
			data.unsoldText = historyRow.held > 0 and (historyRow.held .. " unsold") or nil
			data.isDoneOpen = key == openKey
			if data.isDoneOpen then
				local unsold, afterSale = unsoldPlaces(historyRow)
				data.doneData = { row = historyRow, unsold = unsold, afterSale = afterSale }
			end
		else
			data.subText = learnedSourceLabels[historyRow.source] .. " · " .. date("%b %d", historyRow.at)
		end
		rows[#rows + 1] = data
	end
end

-- A folded rank of done rows (or your crafts for gold): its crafts, sold or unsold, money and plan.
local function doneSectionRow(sectionKey, title, rangeText, section, isExpanded)
	return { kind = "doneRank", key = "doneRank:" .. sectionKey, sectionKey = sectionKey, title = title, rangeText = rangeText, isExpanded = isExpanded,
		crafts = section.crafts > 0 and section.crafts or nil, held = section.held,
		soldText = section.crafts > 0 and section.held == 0 and "All sold" or nil,
		unsoldText = section.held > 0 and (section.held .. " unsold") or nil,
		costText = costText(section.spent - section.madeBack), planText = planText(section),
		section = section }
end

-- A done rank's recipes against the plan: NOT SOLD YET (worth at AH today), SOLD FOR LESS and SOLD FOR MORE (each
-- sold craft against the plan's money per craft for its way: AH crafts against the plan's AH price, the rest against
-- its rest value). Also returns what all the unsold make if they sell at AH today.
-- Under 1 silver each is neither more nor less: GoldText shows such amounts with 4 decimals.
local planEachMin = 100
local function rankPlanGroups(section)
	local unsold, less, more, afterSaleTotal = {}, {}, {}, 0
	for _, row in ipairs(section.rows) do
		if row.kind == "recipe" then
			local _, afterSale = unsoldPlaces(row)
			afterSaleTotal = afterSaleTotal + afterSale
			if row.held > 0 then
				unsold[#unsold + 1] = { row = row, sub = row.held .. " unsold", copper = afterSale,
					money = afterSale > 0 and Style.GoldText(afterSale) or Style.Colorize("amber", "No price"), note = afterSale > 0 and "at AH today" or nil }
			end
			local plan, sold = row.plan, row.soldAh + row.soldVendor
			if plan and plan.crafts > 0 and sold > 0 then
				local average, restCrafts = plan.earned / plan.crafts, plan.crafts - plan.auctionCrafts
				local auctionEach = plan.auctionCrafts > 0 and plan.auctionEarned / plan.auctionCrafts or average
				local restEach = restCrafts > 0 and (plan.earned - plan.auctionEarned) / restCrafts or average
				local eachDiff = (row.madeBack - row.soldAh * auctionEach - row.soldVendor * restEach) / sold
				if math.abs(eachDiff) >= planEachMin then
					local group = eachDiff < 0 and less or more
					group[#group + 1] = { row = row, copper = eachDiff * sold, money = Style.GoldText(eachDiff * sold, "profit"),
						sub = sold .. " sold, " .. Style.GoldText(math.abs(eachDiff), "plain") .. (eachDiff < 0 and " less" or " more") .. " each" }
				end
			end
		end
	end
	table.sort(unsold, function(first, second) return first.copper > second.copper end)
	table.sort(less, function(first, second) return first.copper < second.copper end)
	table.sort(more, function(first, second) return first.copper > second.copper end)
	return { { caption = "NOT SOLD YET", items = unsold }, { caption = "SOLD FOR LESS", items = less }, { caption = "SOLD FOR MORE", items = more } },
		afterSaleTotal
end

-- Hover on a done rank with a plan: Plan, Result and Diff, the profit if the unsold sell at AH today, then
-- rankPlanGroups.
local rankPlanGridRow, rankPlanItemRow, rankPlanMinWidth = 28, 40, 440
local function createRankPlanPopover(parent)
	local popover = CreateFrame("Frame", nil, parent)
	popover:SetFrameStrata("TOOLTIP")
	popover:SetClampedToScreen(true)
	popover:Hide()
	Style.Popover(popover)
	popover.title = Style.Text(popover, Style.size.title, "text", true)
	popover.title:SetPoint("TOPLEFT", popoverPadding, -14)
	popover.range = Style.Text(popover, Style.size.caption, "textDim")
	popover.range:SetPoint("LEFT", popover.title, "RIGHT", 8, 0)
	popover.measure = Style.Text(popover, Style.size.body)
	popover.measure:Hide()
	popover.heads = {}
	for index, head in ipairs(donePlanHeads) do
		popover.heads[index] = Style.Text(popover, Style.size.caption, "textDim")
		popover.heads[index]:SetJustifyH("RIGHT")
		popover.heads[index]:SetText(head)
	end
	popover.headLine = Style.Hairline(popover, 0.18)
	popover.gridRows, popover.captions, popover.items = {}, {}, {}
	local function gridRow(index)
		if popover.gridRows[index] then return popover.gridRows[index] end
		local row = CreateFrame("Frame", nil, popover)
		row:SetHeight(rankPlanGridRow)
		row.label = Style.Text(row, Style.size.body)
		row.label:SetPoint("LEFT")
		row.cells = {}
		for cell = 1, 3 do
			row.cells[cell] = Style.Text(row, Style.size.body, "text")
			row.cells[cell]:SetJustifyH("RIGHT")
		end
		popover.gridRows[index] = row
		return row
	end
	local function itemRow(index)
		if popover.items[index] then return popover.items[index] end
		local row = CreateFrame("Frame", nil, popover)
		row:SetHeight(rankPlanItemRow)
		row.icon = Style.Icon(row, 28)
		row.icon:SetPoint("LEFT")
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("TOPLEFT", 38, -2)
		row.sub = Style.Text(row, Style.size.caption, "faint")
		row.sub:SetPoint("TOPLEFT", 38, -21)
		row.money = Style.Text(row, Style.size.body)
		row.money:SetJustifyH("RIGHT")
		row.note = Style.Text(row, Style.size.caption, "faint")
		row.note:SetJustifyH("RIGHT")
		row.note:SetPoint("TOPRIGHT", 0, -21)
		popover.items[index] = row
		return row
	end
	-- data: a doneRank row's data with a planned section.
	function popover:Fill(data)
		local section = data.section
		self.title:SetText(section.name or data.title)
		self.range:SetText(data.rangeText or "")
		local groups, afterSale = rankPlanGroups(section)
		local learnSpent = 0
		for _, row in ipairs(section.rows) do
			if row.kind ~= "recipe" then learnSpent = learnSpent + row.spent end
		end
		local entries, profit, planProfit = planTableEntries(section, section.plan, learnSpent)
		if section.held > 0 and afterSale > 0 then
			entries[5] = { "If unsold sell at AH today", nil, Style.GoldText(profit + afterSale, "profit"), Style.GoldText(profit + afterSale - planProfit, "profit") }
		end
		local labelWidth = 0
		for _, entry in ipairs(entries) do labelWidth = math.max(labelWidth, textWidth(self.measure, entry[1])) end
		labelWidth = labelWidth + 24
		local nameWidth, moneyWidth = 0, 0
		for _, group in ipairs(groups) do
			for _, item in ipairs(group.items) do
				nameWidth = math.max(nameWidth, textWidth(self.measure, item.row.recipe.name), textWidth(self.measure, item.sub))
				moneyWidth = math.max(moneyWidth, textWidth(self.measure, item.money), item.note and textWidth(self.measure, item.note) or 0)
			end
		end
		local innerWidth = math.max(rankPlanMinWidth - 2 * popoverPadding, labelWidth + 3 * doneCellWidth, 38 + nameWidth + 16 + moneyWidth)
		for index, head in ipairs(self.heads) do
			head:ClearAllPoints()
			head:SetPoint("TOPRIGHT", self, "TOPLEFT", popoverPadding + innerWidth - (3 - index) * doneCellWidth, -50)
		end
		self.headLine:ClearAllPoints()
		self.headLine:SetPoint("TOPLEFT", popoverPadding, -74)
		self.headLine:SetPoint("TOPRIGHT", -popoverPadding, -74)
		local y = 78
		for index, entry in ipairs(entries) do
			local row = gridRow(index)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", popoverPadding, -y)
			row:SetWidth(innerWidth)
			row.label:SetText(entry[1])
			row.label:SetFontObject(Style.FontObject(Style.size.body, entry.isBold))
			Style.SetTextColor(row.label, entry.isBold and "text" or "textDim")
			for cell = 1, 3 do
				local text = row.cells[cell]
				text:SetFontObject(Style.FontObject(Style.size.body, entry.isBold))
				text:SetText(entry[cell + 1] or "")
				text:ClearAllPoints()
				text:SetPoint("RIGHT", row, "RIGHT", -(3 - cell) * doneCellWidth, 0)
			end
			row:Show()
			y = y + rankPlanGridRow
		end
		for index = #entries + 1, #self.gridRows do self.gridRows[index]:Hide() end
		local captionIndex, itemIndex = 0, 0
		for _, group in ipairs(groups) do
			if #group.items > 0 then
				captionIndex = captionIndex + 1
				local caption = self.captions[captionIndex] or Style.Text(self, Style.size.caption, "gold", true)
				self.captions[captionIndex] = caption
				caption:SetText(group.caption)
				caption:ClearAllPoints()
				caption:SetPoint("TOPLEFT", popoverPadding, -(y + 14))
				caption:Show()
				y = y + 38
				for _, item in ipairs(group.items) do
					itemIndex = itemIndex + 1
					local row = itemRow(itemIndex)
					row:ClearAllPoints()
					row:SetPoint("TOPLEFT", popoverPadding, -y)
					row:SetWidth(innerWidth)
					row.icon:SetIcon(Planner.StepIcon(item.row.recipe))
					row.name:SetText(item.row.recipe.name)
					row.sub:SetText(item.sub)
					row.note:SetText(item.note or "")
					row.money:SetText(item.money)
					row.money:ClearAllPoints()
					row.money:SetPoint(item.note and "TOPRIGHT" or "RIGHT", 0, item.note and -2 or 0)
					row:Show()
					y = y + rankPlanItemRow
				end
			end
		end
		for index = captionIndex + 1, #self.captions do self.captions[index]:Hide() end
		for index = itemIndex + 1, #self.items do self.items[index]:Hide() end
		self:SetSize(innerWidth + 2 * popoverPadding, y + 12)
		self:Show()
	end
	return popover
end

-- The plan settings: a "Settings" chip by the view switch opens a panel of sliders and checkboxes.
-- A change plans the paths again at once.
local auctionCountSteps = { 0, 1, 2, 3, 5, 10, 15, 20, 30, 50, 100, -1 }
local chanceSteps = { 0.1, 0.2, 0.25, 0.33, 0.4, 0.5, 0.6, 0.75, 1 }
local marginSteps = { 0, 0.05, 0.1, 0.15, 0.2, 0.3, 0.5, 1 }
local markupSteps = { 0, 0.1, 0.25, 0.5, 0.75, 1, 2, 3, 5, 10 }
-- -1 on the far right: no limit.
local craftCostSteps = { 10000, 20000, 50000, 100000, 200000, 500000, 1000000, -1 }
local function stepIndex(steps, value)
	for index, stepValue in ipairs(steps) do
		if stepValue == value then return index end
	end
	-- A value between the steps sits on the next lower one; -1 (All) on the last.
	local below = 1
	for index, stepValue in ipairs(steps) do
		if stepValue >= 0 and stepValue <= value then below = index end
	end
	return value < 0 and #steps or below
end
local function settingCountText(value)
	return value < 0 and "All" or tostring(value)
end

-- "All" or the count, for AH counts.
local function auctionCountText(count)
	return count == math.huge and "All" or tostring(count)
end

-- The settings panel's width: "Only when AH pays 15% more than a vendor" fits on one line.
local settingsPanelWidth = 520

local function createAuctionSalesChip(card, onChange)
	local chip = CreateFrame("Button", nil, card)
	-- A quiet button: the view switch's label size, and on hover the text brightens.
	chip:SetHeight(32)
	Style.ButtonFace(chip)
	local gear = Style.Glyph(chip, "settings", 14, "textDim")
	gear:SetPoint("LEFT", 12, 0)
	chip.label = Style.Text(chip, Style.size.caption + 1, "textDim")
	chip.label:SetPoint("LEFT", 32, 0)
	chip.label:SetText("Settings")
	local chevron = Style.Glyph(chip, "chevron", 12, "textDim")
	chevron:SetPoint("RIGHT", -10, 0)
	chip:HookScript("OnEnter", function()
		for _, region in ipairs({ gear, chevron }) do region:SetVertexColor(unpack(Style.color.text)) end
		Style.SetTextColor(chip.label, "text")
	end)
	chip:SetScript("OnLeave", function()
		for _, region in ipairs({ gear, chevron }) do region:SetVertexColor(unpack(Style.color.textDim)) end
		Style.SetTextColor(chip.label, "textDim")
	end)

	local panel = CreateFrame("Frame", nil, UIParent)
	panel:SetFrameStrata("FULLSCREEN_DIALOG")
	panel:SetClampedToScreen(true)
	panel:EnableMouse(true)
	panel:SetWidth(settingsPanelWidth)
	panel:Hide()
	Style.Popover(panel)
	local sliders = {}
	-- Every setting the panel shows, for Reset to defaults: get and set its saved value, its default, isChanged, and
	-- lineOf(value): its tooltip line for a value (left text, right text or nil).
	local resettables = {}
	-- The saved values before the last reset, by resettables index, while its Undo shows.
	local undoValues
	local updateFooter
	-- A sentence with the setting's value in it ("Only when AH pays 15% more than a vendor"), the slider under it.
	-- sentence: a format string with one %s for the value, or a function of the value for a step that reads
	-- differently (no limit). Returns the top of the next row.
	local function addSlider(settingKey, sentence, top, steps, valueText)
		local label = Style.Text(panel, Style.size.body, "textDim")
		label:SetPoint("TOPLEFT", 16, -top)
		label:SetPoint("TOPRIGHT", -16, -top)
		local slider = Style.Slider(panel)
		slider:SetPoint("TOPLEFT", 20, -(top + 28))
		slider:SetPoint("TOPRIGHT", -20, -(top + 28))
		slider:SetMinMaxValues(1, #steps)
		slider:SetValueStep(1)
		local function sentenceOf(stepValue)
			return type(sentence) == "function" and sentence(stepValue) or sentence:format(Style.Colorize("text", valueText(stepValue)))
		end
		local function showValue(index)
			label:SetText(sentenceOf(steps[index]))
			slider.track:SetProgress((index - 1) / (#steps - 1))
		end
		slider:SetScript("OnValueChanged", function(_, index)
			index = math.floor(index + 0.5)
			local stepValue = steps[index]
			showValue(index)
			if stepValue == FikaPlannerDB.settings[settingKey] then return end
			FikaPlannerDB.settings[settingKey] = stepValue
			undoValues = nil
			Planner.AuctionCountsChanged()
			onChange()
			updateFooter()
		end)
		slider:SetScript("OnMouseWheel", function(self, delta) self:SetValue(self:GetValue() + delta) end)
		sliders[settingKey] = { slider = slider, steps = steps, showValue = showValue }
		local default = Planner.settingDefaults[settingKey]
		resettables[#resettables + 1] = { default = default,
			get = function() return FikaPlannerDB.settings[settingKey] end,
			set = function(value) FikaPlannerDB.settings[settingKey] = value end,
			isChanged = function() return FikaPlannerDB.settings[settingKey] ~= default end,
			lineOf = function(value) return sentenceOf(value) end }
		return top + 56
	end
	-- A caption, over a hairline unless it is the first; returns the top of its first row.
	local function addSection(caption, top)
		if top > 0 then
			local line = Style.Hairline(panel)
			line:SetPoint("TOPLEFT", 16, -top)
			line:SetPoint("TOPRIGHT", -16, -top)
		end
		Style.Caption(panel, caption):SetPoint("TOPLEFT", 16, -(top + 14))
		return top + 40
	end
	local toggles = {}
	local function onOffText(isOn) return isOn and "On" or "Off" end
	-- A checkbox row; isOn(settings) and setOn(settings, isChecked) map it to its setting, settingKey in
	-- FikaPlannerDB.settings (nil: kept elsewhere, the caller adds its reset). tooltip: { title, body } on hover of
	-- the box and its label. Returns the next row's top.
	local function addToggle(label, top, settingKey, isOn, setOn, tooltip)
		local box = Style.Checkbox(panel, function(isChecked)
			setOn(FikaPlannerDB.settings, isChecked)
			undoValues = nil
			Planner.AuctionCountsChanged()
			onChange()
			updateFooter()
		end)
		box:SetPoint("TOPLEFT", 16, -(top + 2))
		local name = Style.Text(panel, Style.size.body)
		name:SetText(label)
		name:SetPoint("LEFT", box, "RIGHT", 12, 0)
		if tooltip then
			local nameHover = CreateFrame("Frame", nil, panel)
			nameHover:SetAllPoints(name)
			nameHover:EnableMouse(true)
			for _, frame in ipairs({ box, nameHover }) do Style.SetTooltip(frame, function() return tooltip[1], tooltip[2] end) end
		end
		toggles[#toggles + 1] = { box = box, isOn = isOn }
		if settingKey then
			local default = Planner.settingDefaults[settingKey]
			resettables[#resettables + 1] = { default = default,
				get = function() return FikaPlannerDB.settings[settingKey] end,
				set = function(value) FikaPlannerDB.settings[settingKey] = value end,
				isChanged = function() return FikaPlannerDB.settings[settingKey] ~= default end,
				lineOf = function(value) return label, onOffText(isOn({ [settingKey] = value })) end }
		end
		return top + 34
	end
	local function goldText(copper) return (copper / 10000) .. "g" end
	local function maxCountText(count) return count < 0 and "All" or count == 0 and "None" or ("Max " .. count) end
	local top = addSection("Sell at AH", 0)
	top = addSlider("auctionSalesGear", "%s of each item", top, auctionCountSteps, maxCountText)
	top = addSlider("auctionSalesStackable", "%s of each stackable item", top, auctionCountSteps, maxCountText)
	top = addSlider("auctionMarginOverVendor", "Only when AH pays %s more than a vendor", top, marginSteps, percentText)
	top = addSlider("neverListedMarkup", "Not listed at AH: count on %s profit", top, markupSteps, function(markup) return "+" .. percentText(markup) end)
	-- Per character, not in FikaPlannerDB.settings: the setting call is a no-op, Planner.SetDisenchantCounted saves it.
	top = addToggle("Count disenchanting", top + 4, nil, function() return Planner.IsDisenchantCounted() end,
		function(_, isChecked) Planner.SetDisenchantCounted(isChecked) end,
		{ "Count disenchanting", "Off: crafts and gear go to a vendor or AH, and no DE marks in the bags.\n\n"
			.. "For this character only. It starts on when the character has or plans Enchanting." })
	-- Its default is no choice saved: on when the character has or plans Enchanting.
	local function savedDisenchantChoice()
		return FikaPlannerDB.countDisenchanting and FikaPlannerDB.countDisenchanting[UnitGUID("player")]
	end
	resettables[#resettables + 1] = { get = savedDisenchantChoice, set = Planner.SetDisenchantCounted,
		isChanged = function()
			local choice = savedDisenchantChoice()
			return choice ~= nil and choice ~= Planner.IsDisenchantCountedByDefault()
		end,
		lineOf = function(choice)
			if choice == nil then choice = Planner.IsDisenchantCountedByDefault() end
			return "Count disenchanting", onOffText(choice)
		end }
	top = addSection("Skip", top + 4)
	top = addSlider("maxCraftCost", function(copper)
		return copper < 0 and Style.Colorize("text", "No crafts by cost") or ("Crafts over " .. Style.Colorize("text", goldText(copper)) .. " to make")
	end, top, craftCostSteps, goldText)
	top = addSlider("minSkillUpChance", "Recipes under %s skill-up chance", top, chanceSteps, percentText)
	top = addToggle("Recipes with a price spike", top, "skipPriceSpikes", function(settings) return settings.skipPriceSpikes end,
		function(settings, isChecked) settings.skipPriceSpikes = isChecked end,
		{ "Price spike", "A reagent to buy or a craft to sell at AH 50% or more above AH usual.\n\nYour saved path keeps its recipes: Update path shows." })
	top = addSection("Also use", top + 4)
	top = addToggle("Trainers and vendors outside cities", top, "onlyCityTrainers", function(settings) return not settings.onlyCityTrainers end,
		function(settings, isChecked) settings.onlyCityTrainers = not isChecked end)
	top = addToggle("Vendor patterns with limited stock", top, "includeLimitedPatterns", function(settings) return settings.includeLimitedPatterns end,
		function(settings, isChecked) settings.includeLimitedPatterns = isChecked end)
	top = addToggle("Patterns from drops and quests", top, "includeDropPatterns", function(settings) return settings.includeDropPatterns end,
		function(settings, isChecked) settings.includeDropPatterns = isChecked end)
	top = addSection("Shopping", top + 4)
	top = addToggle("Buy spare reagents for bad luck", top, "buysSpareReagents", function(settings) return settings.buysSpareReagents end,
		function(settings, isChecked) settings.buysSpareReagents = isChecked end,
		{ "Spare reagents", "Skill-ups are random, so a step can take more crafts than average.\n\n"
			.. "Example: 10 points at a 50% chance take 20 crafts on average. With reagents for 20, you run out half "
			.. "the time. With spares it buys for 26, and you run out only 1 time in 10.\n\nLeftovers you can sell or use later." })
	local panelHeight = top + 10
	-- The sliders and boxes from the saved settings. The game skips OnValueChanged when the value is the same (a new
	-- slider sits at its minimum): show it here too. A slider on its saved value changes nothing.
	local function showSettings()
		for settingKey, entry in pairs(sliders) do
			local index = stepIndex(entry.steps, FikaPlannerDB.settings[settingKey])
			entry.slider:SetValue(index)
			entry.showValue(index)
		end
		for _, toggle in ipairs(toggles) do toggle.box:SetChecked(toggle.isOn(FikaPlannerDB.settings)) end
	end
	-- Reset to defaults, bottom right under a hairline, only while a setting differs from its default. A click turns it
	-- into Undo, which brings back the values before it until the panel closes or a setting changes.
	local footerLine = Style.Hairline(panel)
	footerLine:SetPoint("TOPLEFT", 16, -(top + 4))
	footerLine:SetPoint("TOPRIGHT", -16, -(top + 4))
	-- Its tooltip: on Reset each changed setting at its default, on Undo each at the value it brings back.
	local function showResetTooltip(link)
		GameTooltip:SetOwner(link, "ANCHOR_RIGHT")
		GameTooltip:SetText(undoValues and "Before the reset" or "Defaults", 1, 1, 1)
		local dim, bright = Style.color.textDim, Style.color.text
		for index, entry in ipairs(resettables) do
			local value
			if undoValues then
				value = undoValues[index]
			else
				value = entry.default
			end
			local left, right = entry.lineOf(value)
			-- On Undo only what the panel would show differently (a Count disenchanting choice equal to the rule does not).
			local nowLeft, nowRight = entry.lineOf(entry.get())
			if undoValues and (left ~= nowLeft or right ~= nowRight) or not undoValues and entry.isChanged() then
				if right then
					GameTooltip:AddDoubleLine(left, right, dim[1], dim[2], dim[3], bright[1], bright[2], bright[3])
				else
					GameTooltip:AddLine(left, dim[1], dim[2], dim[3])
				end
			end
		end
		Style.ShowTooltip()
	end
	local resetLink = Style.Link(panel, "Reset to defaults", nil, function(self)
		local valuesToSet = {}
		if undoValues then
			valuesToSet, undoValues = undoValues, nil
		else
			undoValues = {}
			for index, entry in ipairs(resettables) do
				-- Count disenchanting's default is nil: any saved choice goes, also one equal to the Enchanting rule.
				undoValues[index], valuesToSet[index] = entry.get(), entry.default
			end
		end
		for index, entry in ipairs(resettables) do
			if entry.get() ~= valuesToSet[index] then entry.set(valuesToSet[index]) end
		end
		showSettings()
		Planner.AuctionCountsChanged()
		onChange()
		updateFooter()
		showResetTooltip(self)
	end)
	resetLink:SetPoint("TOPRIGHT", -16, -(top + 16))
	resetLink:HookScript("OnEnter", showResetTooltip)
	resetLink:HookScript("OnLeave", function() GameTooltip:Hide() end)
	function updateFooter()
		local isShown = undoValues ~= nil
		for _, entry in ipairs(resettables) do isShown = isShown or entry.isChanged() end
		resetLink:SetLabel(undoValues and "Undo" or "Reset to defaults")
		resetLink:SetShown(isShown)
		footerLine:SetShown(isShown)
		panel:SetHeight(isShown and top + 16 + 24 + 16 or panelHeight)
	end
	function chip.Fill()
		chip:SetWidth(32 + math.ceil(chip.label:GetStringWidth()) + 10 + 12 + 10)
		if panel:IsShown() then updateFooter() end
	end
	panel:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
	panel:SetScript("OnHide", function(self)
		self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
		undoValues = nil
	end)
	Style.MakeMovable(panel)
	-- A click on the chip is left to its OnClick, which closes the panel.
	panel:SetScript("OnEvent", function(self)
		if not self:IsMouseOver() and not chip:IsMouseOver() then self:Hide() end
	end)
	chip:HookScript("OnHide", function() panel:Hide() end)
	chip:SetScript("OnClick", function()
		if panel:IsShown() then
			panel:Hide()
			return
		end
		showSettings()
		updateFooter()
		panel:SetScale(chip:GetEffectiveScale() / UIParent:GetEffectiveScale())
		panel:ClearAllPoints()
		-- To the right, over the shopping list: the better path and its gain stay in view while a setting changes.
		panel:SetPoint("TOPLEFT", chip, "TOPRIGHT", 8, 0)
		panel:Show()
	end)
	chip.panel = panel
	return chip
end

local createSwapPopover, planSide, comparePlan

local function buildRouteColumn(card, actions, measures, openPanel, spotPanel)
	local column = {}
	local measure, captionMeasure = measures.body, measures.caption

	-- Skill up | Gold making; at 300 Skill up shows only what you crafted.
	column.viewSwitch = Style.Segment(card, { "Skill up", "Gold making" }, function(index) actions.SelectView(viewNames[index]) end)
	column.viewSwitch:SetPoint("TOPLEFT", 16, -10)
	-- Fishing: Skill up | Gold making | Sessions | History.
	local gatheringViews = { "path", "gold", "sessions", "history" }
	column.gatheringSwitch = Style.Segment(card, { "Skill up", "Gold making", "Sessions", "History" }, function(index) actions.SelectView(gatheringViews[index]) end)
	column.gatheringSwitch:SetPoint("TOPLEFT", 16, -10)
	column.auctionSalesChip = createAuctionSalesChip(card, function() Planner.RefreshWindow() end)
	-- Fishing, Skill up and Gold making: "Include schools", off by default (the zone shares then are open water only).
	local schoolsToggle = CreateFrame("Button", nil, card)
	schoolsToggle:SetHeight(20)
	schoolsToggle.box = Style.Checkbox(schoolsToggle, function(isChecked)
		FikaPlannerDB.fishingIncludeSchools = isChecked or nil
		Planner.RefreshWindow()
	end)
	schoolsToggle.box:SetPoint("LEFT")
	schoolsToggle.label = Style.Text(schoolsToggle, Style.size.body)
	schoolsToggle.label:SetText("Include schools")
	schoolsToggle.label:SetPoint("LEFT", schoolsToggle.box, "RIGHT", 8, 0)
	schoolsToggle:SetWidth(18 + 8 + math.ceil(schoolsToggle.label:GetStringWidth()))
	schoolsToggle:SetScript("OnClick", function(self) self.box:Click() end)
	local function schoolsTooltip()
		return "Include schools", "On: zone shares as Wowhead Forever logs them, school catches too.\nOff: open water only."
	end
	Style.SetTooltip(schoolsToggle, schoolsTooltip)
	Style.SetTooltip(schoolsToggle.box, schoolsTooltip)
	schoolsToggle:Hide()
	column.schoolsToggle = schoolsToggle
	column.perCraft = Style.Text(card, Style.size.caption, "faint")
	column.perCraft:SetText("per craft")
	column.betterButton = createPathButton(card, function() actions.UseBestPath() end)
	column.bestPopover = createBestPopover(card)
	column.bestPopover:SetPoint("TOPLEFT", column.betterButton, "BOTTOMLEFT", 0, -8)
	column.betterButton:HookScript("OnEnter", function()
		column.bestPopover:Fill(column.bestChanges, column.bestGain, column.stock, column.skill)
		column.bestPopover:ClearAllPoints()
		column.bestPopover:SetPoint("TOPLEFT", column.betterButton, "BOTTOMLEFT", 0, -8)
	end)
	column.betterButton:HookScript("OnLeave", function() column.bestPopover:Hide() end)
	column.betterButton:Hide()
	-- Steps of your path break your settings: "Update path" in the same place.
	column.followButton = createPathButton(card, function() actions.UseBestPath(true) end, "Update path", "goldLight", "goldDeep", "settings")
	column.followButton:HookScript("OnEnter", function()
		column.bestPopover:Fill(column.bestChanges, column.bestGain, column.stock, column.skill, true)
		column.bestPopover:ClearAllPoints()
		column.bestPopover:SetPoint("TOPLEFT", column.followButton, "BOTTOMLEFT", 0, -8)
	end)
	column.followButton:HookScript("OnLeave", function() column.bestPopover:Hide() end)
	column.followButton:Hide()
	column.speedButtons = Planner.CreateSpeedButtons(card, function(speedKey) actions.PickSpeed(speedKey) end)
	column.speedButtons:Hide()
	column.goalControl = createGoalControl(card, function(goal) actions.SetGoal(goal) end, captionMeasure)
	column.goalControl:Hide()
	-- The money of every rank still to go, left on the goal's line: in view while the settings panel is open.
	column.planTotal = Style.Text(card, 26, "text", true)
	-- With done rows: what they made ("Profit so far", its plan under it) left of the money still to go ("Profit to 300").
	column.doneCaption = Style.Text(card, Style.size.caption, "textDim")
	column.doneCaption:SetText("Profit so far")
	column.doneTotal = Style.Text(card, 26, "text", true)
	column.donePlan = Style.Text(card, Style.size.caption, "faint")
	column.toGoCaption = Style.Text(card, Style.size.caption, "textDim")
	-- Right of it, how the crafts still to go are sold ("Sell", then "43 at AH  49 vendor"); hover lists each item.
	-- Made on first use, the popover on first hover.
	local function sellBlock()
		if column.sellBlock then return column.sellBlock end
		column.sellBlock = CreateFrame("Frame", nil, card)
		column.sellBlock:EnableMouse(true)
		column.sellBlock:Hide()
		column.sellBlock.caption = Style.Text(column.sellBlock, Style.size.caption, "textDim")
		column.sellBlock.caption:SetPoint("TOPLEFT", 0, 0)
		column.sellBlock.caption:SetText("Sell")
		column.sellBlock.parts = {}
		for index, sellWay in ipairs(sellWays) do
			local part = {}
			part.glyph = Style.Glyph(column.sellBlock, sellWay.glyph, 18, sellWay.colorName)
			part.count = Style.Text(column.sellBlock, 24, "text", true)
			part.unit = Style.Text(column.sellBlock, Style.size.body, "textDim")
			part.unit:SetText(sellWay.unit)
			column.sellBlock.parts[index] = part
		end
		column.sellBlock:SetScript("OnEnter", function(self)
			if not column.sell then return end
			column.sellPopover = column.sellPopover or createSellPopover(card)
			column.sellPopover:Fill(column.sell)
			column.sellPopover:ClearAllPoints()
			column.sellPopover:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -8)
		end)
		local function hidePopover() if column.sellPopover then column.sellPopover:Hide() end end
		column.sellBlock:SetScript("OnLeave", hidePopover)
		column.sellBlock:SetScript("OnHide", hidePopover)
		-- Lays the parts out from the left; returns the block's width.
		function column.sellBlock:Fill(totals)
			local x = 0
			for index, part in ipairs(self.parts) do
				local isShown = totals[index] > 0
				for _, region in pairs(part) do region:SetShown(isShown) end
				if isShown then
					if x > 0 then x = x + 16 end
					part.glyph:ClearAllPoints()
					part.glyph:SetPoint("LEFT", self, "TOPLEFT", x, -32)
					part.count:SetText(tostring(totals[index]))
					part.count:ClearAllPoints()
					part.count:SetPoint("LEFT", self, "TOPLEFT", x + 24, -32)
					local countWidth = math.ceil(part.count:GetStringWidth())
					part.unit:ClearAllPoints()
					part.unit:SetPoint("LEFT", self, "TOPLEFT", x + 24 + countWidth + 6, -35)
					x = x + 24 + countWidth + 6 + math.ceil(part.unit:GetStringWidth())
				end
			end
			self:SetSize(math.max(x, math.ceil(self.caption:GetStringWidth())), 48)
			return self:GetWidth()
		end
		return column.sellBlock
	end

	-- The profession's blacklisted recipes, each with Remove: a link at the card's foot, only when there are some.
	column.blacklistLink = Style.LinkMenu(card, "", "ban", function(menu)
		for _, recipe in ipairs(column.blacklistedRecipes) do
			-- The menu stays open after Remove, so several come off in a row.
			menu:AddChoice(recipe.name, function()
				GameTooltip:Hide()
				actions.ToggleBlocked(recipe.spellID)
			end, { icon = Planner.StepIcon(recipe), keepsOpen = true, itemID = recipe.itemID, itemName = recipe.name,
				sub = column.professionName .. " " .. recipe.colors.orange .. "–" .. recipe.colors.gray, right = Style.Colorize("gold", "Remove"),
				onEnter = function(row)
					row.right:SetText(Style.Colorize("goldHover", "Remove"))
					column.ShowBlacklistTooltip(row, recipe)
				end,
				onLeave = function(row) row.right:SetText(Style.Colorize("gold", "Remove")) end })
		end
	end)
	column.blacklistLink:SetPoint("BOTTOMLEFT", 16, 12)
	column.blacklistLink:Hide()
	-- Your swaps, a link left of Blacklist: the old recipe, the new one, what it costs against the path without it, and
	-- a click to undo it. Made with the first swap: the menu is memory most players never need.
	local function swapsLink()
		if column.swapsLink then return column.swapsLink end
		column.swapsLink = Style.LinkMenu(card, "", "arrow", function(menu)
			for _, data in ipairs(column.swaps) do
				-- The menu stays open after Undo, so several come off in a row.
				menu:AddChoice((data.replaced and Style.Colorize("faint", data.replaced.name) .. " → " or "") .. data.recipe.name,
					function() actions.UndoSwap(data.swap) end,
					{ icon = Planner.StepIcon(data.recipe), keepsOpen = true, itemID = data.recipe.itemID, itemName = data.recipe.name, sub = data.swap.from .. "–" .. data.swap.to, right = costText(data.cost),
						rightSub = Style.Colorize("gold", "Undo") })
			end
		end)
		column.swapsLink:SetPoint("BOTTOMLEFT", 16, 12)
		return column.swapsLink
	end
	-- Recipes with their own AH count, a link right of Blacklist: a recipe that left the path by its count comes back
	-- with Reset. Made with the first own count.
	local function countsLink()
		if column.countsLink then return column.countsLink end
		column.countsLink = Style.LinkMenu(card, "", "auction", function(menu)
			for _, recipe in ipairs(column.changedRecipes) do
				local count, default = Planner.AuctionSalesCount(recipe)
				-- The menu stays open after Reset, so several come off in a row; a reset one leaves it.
				if FikaPlannerDB.auctionSalesByRecipe[recipe.spellID] then menu:AddChoice(recipe.name, function()
					FikaPlannerDB.auctionSalesByRecipe[recipe.spellID] = nil
					Planner.AuctionCountsChanged()
					Planner.RefreshWindow()
				end, { icon = Planner.StepIcon(recipe), keepsOpen = true, itemID = recipe.itemID, itemName = recipe.name,
					sub = Style.Colorize("amber", (count == math.huge and "All" or "×" .. count) .. " at AH")
						.. Style.Colorize("textDim", "  Default " .. (default == math.huge and "All" or "×" .. default)),
					right = Style.Colorize("gold", "Reset"),
					onEnter = function(row) row.right:SetText(Style.Colorize("goldHover", "Reset")) end,
					onLeave = function(row) row.right:SetText(Style.Colorize("gold", "Reset")) end }) end
			end
		end)
		column.countsLink:SetPoint("BOTTOMLEFT", 16, 12)
		return column.countsLink
	end

	local listArea = CreateFrame("Frame", nil, card)
	listArea:SetPoint("TOPLEFT", 8, -12)
	listArea:SetPoint("BOTTOMRIGHT", -8, 12)
	column.listArea = listArea
	local donePanel = createDonePanel(card, measures)
	local layout = { craftsWidth = 0, costWidth = 0, rowWidth = 300, openPanel = openPanel, spotPanel = spotPanel, donePanel = donePanel,
		captionMeasure = captionMeasure }
	local function refillRow(row, data)
		row.data = data
		fillRow(row, data, layout)
		-- The badge follows the mouse, not the frame's last row: shown only on a row the mouse is on that can be banned.
		row:SetBanShown(row:IsMouseOver() or row.banButton:IsMouseOver())
		-- The rank hover follows the row's new data too.
		if column.rankPlanPopover and column.rankPlanPopover:IsShown() and row:IsMouseOver() then
			column.OnRowLeave()
			column.OnRowEnter(row, data)
		end
	end
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtentCalculator(function(_, data) return data.height end)
	view:SetElementInitializer("Button", function(row, data)
		if not row.rankName then createRouteRowParts(row, column) end
		refillRow(row, data)
	end)
	column.scrollBox = Style.ScrollList(listArea, view)
	for _, panel in ipairs({ openPanel, spotPanel }) do
		panel.onTitleEnter = function(owner, data) column.OnRowEnter(owner, data, true) end
		panel.onTitleClick = function(data) actions.CloseStep(data) end
	end

	column.message = Style.Text(card, Style.size.body, "textDim")
	column.message:SetPoint("LEFT", 32, 0)
	column.message:SetPoint("RIGHT", -32, 0)
	column.message:SetJustifyH("CENTER")
	Style.Wrap(column.message)

	function column.OnRowClick(data)
		column.OnRowLeave()
		if data.kind == "doneRank" then
			PlaySound(data.isExpanded and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			actions.ToggleDoneSection(data.sectionKey)
			return
		end
		if data.kind == "done" then
			PlaySound(data.isDoneOpen and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			actions.ToggleDone(data.key)
			return
		end
		if data.kind == "now" or data.kind == "doneLearned" then return end
		if data.kind == "goal" then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			actions.SetGoal(nil)
			return
		end
		if data.kind == "rank" then
			return
		elseif data.kind == "goldZone" then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			actions.PickGoldRecipe(data.zone.name)
		elseif data.isGoldZone then
			return
		elseif IsModifiedClick("CHATLINK") then
			local spellID = (data.recipe or data.step).spellID
			if spellID then HandleModifiedItemClick(C_Spell.GetSpellLink(spellID)) end
		elseif data.kind == "gold" and data.isOpen then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
			actions.PickGoldRecipe(nil)
		elseif data.kind == "gold" then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			actions.PickGoldRecipe(data.recipe.spellID)
		elseif (data.kind == "step" or data.kind == "spot") and data.isOpen then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
			actions.CloseStep(data)
		elseif data.kind == "step" or data.kind == "spot" then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			actions.OpenStep(data)
		end
	end
	function column.OnBan(recipe)
		Planner.ShowBlacklistDialog(recipe, function() actions.ToggleBlocked(recipe.spellID) end)
	end
	-- Route rows use the game's tooltip place: beside the row it would cover the open step.
	function column.OnRowLeave()
		if column.rankPlanPopover then column.rankPlanPopover:Hide() end
	end
	function column.OnRowEnter(row, data, isTitle)
		if data.kind == "doneRank" and data.section.plan then
			if not column.rankPlanPopover then
				column.rankPlanPopover = createRankPlanPopover(card)
				card:HookScript("OnHide", column.OnRowLeave)
			end
			column.rankPlanPopover:Fill(data)
			column.rankPlanPopover:ClearAllPoints()
			column.rankPlanPopover:SetPoint("TOPLEFT", row, "TOPRIGHT", 8, 0)
			return
		end
		if data.kind == "goal" or data.kind == "now" or data.kind == "doneRank" or (data.isOpen and not isTitle) then return end
		if data.kind == "done" or data.kind == "doneLearned" then
			-- What you crafted, or the pattern you paid.
			local itemID = data.kind == "done" and data.row.recipe.itemID or data.row.itemID
			if not itemID then return end
			GameTooltip_SetDefaultAnchor(GameTooltip, row)
			GameTooltip:SetItemByID(itemID)
			GameTooltip:Show()
			return
		end
		if data.kind == "gold" then
			column.ShowGoldTooltip(row, data)
			return
		end
		if data.kind == "spot" or data.kind == "goldZone" then
			-- Where to fish: the zone and its spot, and the guide's note.
			local spot = data.zone or data.step.spot
			GameTooltip_SetDefaultAnchor(GameTooltip, row)
			GameTooltip:SetText(spot.name .. (spot.x and (" " .. spot.x .. ", " .. spot.y) or ""), 1, 1, 1)
			if spot.skill then
				GameTooltip:AddLine("Full catch rate from skill " .. spot.skill, Style.color.textDim[1], Style.color.textDim[2], Style.color.textDim[3], true)
			end
			Style.ShowTooltip()
			return
		end
		if data.kind == "rank" then
			GameTooltip_SetDefaultAnchor(GameTooltip, row)
			GameTooltip:SetText(data.rank.learnBy and rankLearnText(data.rank) or data.trainer.name, 1, 1, 1)
			if data.rank.learnBy then GameTooltip:AddLine(data.trainer.name, 1, 1, 1) end
			GameTooltip:AddLine(string.format("%s · skill %d · level %d", data.trainer.where, data.rank.learnSkill, data.rank.level),
				Style.color.textDim[1], Style.color.textDim[2], Style.color.textDim[3], true)
			Style.ShowTooltip()
			return
		end
		if not data.step.itemID then return end
		local step = data.step
		GameTooltip_SetDefaultAnchor(GameTooltip, row)
		GameTooltip:SetItemByID(step.itemID)
		local lines = {}
		if data.kind == "step" then
			if step.isFallback then
				local unpricedName = step.money.unpriced and Planner.ItemName(step.money.unpriced)
					or Planner.ItemName({ itemID = step.source.patternItemID, name = "Pattern: " .. step.recipe })
				lines[#lines + 1] = { "Guide step: no price for " .. unpricedName, nil, "amber" }
			end
			local placeLabel = learnPlaceLabels[step.source.learn]
			local where = step.source.where
			if step.source.learn == "trainer" then
				where = Planner.TrainerLines(column.routeData, column.routeData.ranks[Planner.RankIndexForStep(column.routeData, step)], step.source)
			end
			if where and placeLabel and not step.isKnown then
				-- Several trainers: the label on its own line over them.
				lines[#lines + 1] = { placeLabel .. (where:find("\n") and ":\n" or ": ") .. where, nil, "textDim" }
			end
			for _, spike in ipairs(data.priceSpikes or {}) do
				lines[#lines + 1] = { Planner.PriceSpikeText(spike), Planner.SpikePercentText(spike.price, spike.usual), "amber" }
			end
			local warning = data.reagentWarning
			if warning then
				lines[#lines + 1] = { Style.GoldText(warning.reagents) .. " in reagents", nil, "amber" }
				lines[#lines + 1] = { warning.crafts .. " crafts × " .. Style.GoldText(warning.perCraft), Style.GoldText(warning.reagents), "textDim" }
				local restCrafts = warning.auctionCrafts and (warning.crafts - warning.auctionCrafts)
				local saleLabel = warning.auctionCrafts and (warning.auctionCrafts .. " at AH, " .. restCrafts .. (warning.restWay == "de" and " to disenchant" or " to a vendor"))
					or (step.money.sellsTo == "ah" and "AH, after 5% cut" or step.money.sellsTo == "de" and "Disenchant it" or "Vendor it")
				lines[#lines + 1] = { saleLabel, Style.GoldText(warning.sale), "textDim" }
			end
		end
		Style.AddTooltipBlock(lines)
	end

	-- A recipe of Make gold: its crafted item, and for one you do not know what learning it costs and when it pays back.
	function column.ShowGoldTooltip(row, data)
		local recipe, money = data.recipe, data.money
		GameTooltip_SetDefaultAnchor(GameTooltip, row)
		local guessLine = money.isGuessOverLimit and { "Reagents", Style.Colorize("amber", Style.GoldText(money.cost) .. " a craft"), "textDim" }
		if data.isKnown then
			GameTooltip:SetItemByID(recipe.itemID)
			if guessLine then Style.AddTooltipBlock({ guessLine }) end
			GameTooltip:Show()
			return
		end
		GameTooltip:SetItemByID(recipe.itemID)
		local lines = {}
		local learnPrice = recipe.learn == "ah" and Planner.ItemAuctionPrice(recipe.patternItemID) or recipe.cost
		if data.isHard then
			lines[#lines + 1] = { "Binds on pickup, never at AH", nil, "amber" }
			for _, line in ipairs(patternSourceLines(recipe)) do lines[#lines + 1] = line end
		else
			local learnLabel = recipe.learn == "ah" and "AH pattern" or learnPlaceLabels[recipe.learn] or "Trainer"
			lines[#lines + 1] = { learnLabel, learnPrice and Style.GoldText(learnPrice) or Style.Colorize("amber", "No price"), "textDim" }
		end
		lines[#lines + 1] = { "Learn at skill", Style.Colorize(data.skill < Planner.LearnSkill(recipe) and "amber" or "text", Planner.LearnSkill(recipe)), "textDim" }
		lines[#lines + 1] = { "Profit per craft", money.profit and costText(-money.profit) or Style.Colorize("amber", "No price"), "textDim" }
		if guessLine then lines[#lines + 1] = guessLine end
		if learnPrice and learnPrice > 0 and money.profit and money.profit > 0 then
			lines[#lines + 1] = { "Pattern paid back after", math.ceil(learnPrice / money.profit) .. " crafts", "textDim" }
		end
		if recipe.needs then lines[#lines + 1] = { "Needs " .. recipe.needs, nil, "amber" } end
		local where = recipe.where
		if recipe.learn == "trainer" then
			where = Planner.TrainerLines(column.routeData, nil, recipe)
		end
		if where and not data.isHard then lines[#lines + 1] = { where, nil, "textDim" } end
		Style.AddTooltipBlock(lines)
	end

	-- A blacklisted recipe: its item, where its pattern comes from, and the money of one craft today.
	function column.ShowBlacklistTooltip(row, recipe)
		GameTooltip:SetOwner(row, "ANCHOR_NONE")
		GameTooltip:SetPoint("TOPLEFT", row, "TOPRIGHT", 8, 0)
		GameTooltip:SetItemByID(recipe.itemID)
		local lines = {}
		if recipe.learn == "trainer" then
			lines[#lines + 1] = { "Trainer", (recipe.cost or 0) > 0 and Style.GoldText(recipe.cost) or nil, "textDim" }
			lines[#lines + 1] = { Planner.TrainerLines(column.routeData, nil, recipe) }
		elseif recipe.learn == "ah" then
			local price = Planner.ItemAuctionPrice(recipe.patternItemID)
			lines[#lines + 1] = { "Pattern at AH", price and Style.GoldText(price) or Style.Colorize("amber", "No price"), "textDim" }
		elseif recipe.learn == "vendor" or recipe.learn == "bop" then
			lines[#lines + 1] = { "Pattern from", nil, "textDim" }
			for _, line in ipairs(patternSourceLines(recipe)) do lines[#lines + 1] = line end
		end
		local money = craftMoney(recipe)
		local auctionPrice = Planner.ItemAuctionPrice(recipe.itemID)
		lines[#lines + 1] = { "Cost to make", money.unpriced and Style.Colorize("amber", "No price") or Style.GoldText(money.cost), "textDim" }
		lines[#lines + 1] = { "Sells at AH for", auctionPrice and Style.GoldText(auctionPrice) or "Not listed", "textDim" }
		lines[#lines + 1] = { "Profit per craft", money.profit and costText(-money.profit) or Style.Colorize("amber", "No price"), "textDim" }
		Style.AddTooltipBlock(lines)
	end

	-- Shows a message in place of the route: no profession, or no route for it.
	function column.ShowMessage(text)
		column.message:SetText(text)
		column.message:Show()
		listArea:Hide()
		if column.historyList then column.historyList:Hide() end
		if column.sessionList then column.sessionList:Hide() end
		if column.poisonList then column.poisonList:Hide() end
		column.betterButton:Hide()
		column.followButton:Hide()
		column.speedButtons:Hide()
		column.goalControl:Hide()
		column.planTotal:Hide()
		for _, region in ipairs({ column.doneCaption, column.doneTotal, column.donePlan, column.toGoCaption }) do region:Hide() end
		if column.sellBlock then column.sellBlock:Hide() end
		if column.sellPopover then column.sellPopover:Hide() end
		column.OnRowLeave()
		column.blacklistLink:Hide()
		if column.swapsLink then column.swapsLink:Hide() end
		if column.countsLink then column.countsLink:Hide() end
		column.viewSwitch:Hide()
		column.gatheringSwitch:Hide()
		column.auctionSalesChip:Hide()
		column.schoolsToggle:Hide()
		column.perCraft:Hide()
	end

	-- The switch on top, then the boxes and the history list: no path, chip, goal or blacklist.
	function column.ShowHistory(boxes, rows, info, cardWidth)
		column.ShowMessage("")
		column.message:Hide()
		column.gatheringSwitch:Show()
		column.gatheringSwitch:Select(4)
		-- Built on the first History draw: most players never open it.
		column.historyList = column.historyList or buildHistoryList(card, function(data) actions.HistoryRowClick(data) end, measures)
		local list = column.historyList
		list:ClearAllPoints()
		list:SetPoint("TOPLEFT", 8, -(10 + 30 + 8))
		list:SetPoint("BOTTOMRIGHT", -8, 12)
		list:Show()
		list.Fill(boxes, rows, cardWidth - 16, info.isGathering and catchCountHeads or nil)
	end

	-- Fishing sessions: the switch on top, then the table (FishingSession.lua).
	function column.ShowSessions(sessions, pickedStart, cardWidth, onPick, liveSession)
		column.ShowMessage("")
		column.message:Hide()
		column.gatheringSwitch:Show()
		column.gatheringSwitch:Select(3)
		column.sessionList = column.sessionList or Planner.CreateFishingSessionList(card, onPick)
		local list = column.sessionList
		list:ClearAllPoints()
		list:SetPoint("TOPLEFT", 8, -(10 + 30 + 8))
		list:SetPoint("BOTTOMRIGHT", -8, 12)
		list:Show()
		list.Fill(sessions, pickedStart, cardWidth - 16, liveSession)
	end

	-- A rogue's poisons (PoisonsList.lua): no switch, chip, goal or blacklist. craftStep: the step the button crafts.
	function column.ShowPoisons(poisonRows, lowerRanks, cardWidth, craftStep)
		-- The other views' parts hide, the list itself never: a hide and show in one redraw drops a click (BUG-CLASSES.md).
		local list = column.poisonList
		local isShown = list and list:IsShown()
		if not isShown then
			column.ShowMessage("")
			column.message:Hide()
		end
		-- Built on the first Poisons draw: only rogues see it.
		list = list or Planner.CreatePoisonList(card, { ChangeCount = actions.SetPoisonCount, ShowTooltip = actions.ShowPoisonTooltip,
			ToggleLowerRanks = actions.TogglePoisonLowerRanks })
		column.poisonList = list
		if not isShown then
			list:ClearAllPoints()
			list:SetPoint("TOPLEFT", 8, -10)
			list:SetPoint("BOTTOMRIGHT", -8, 12)
			list:Show()
		end
		list.Fill(poisonRows, lowerRanks, cardWidth - 16, craftStep, Planner.WindowState().isPoisonLowerRanksOpen)
	end

	-- rows: the route's row data in order.
	function column.Refresh(rows, info, cardWidth)
		column.routeData = info.routeData
		column.message:Hide()
		if column.historyList then column.historyList:Hide() end
		if column.sessionList then column.sessionList:Hide() end
		if column.poisonList then column.poisonList:Hide() end
		listArea:Show()
		layout.craftsWidth, layout.costWidth, layout.timeWidth = 0, 0, 0
		layout.noAuctionWidth = textWidth(captionMeasure, noAuctionText) + 20
		layout.doneCraftsWidth = 0
		for _, data in ipairs(rows) do
			if data.step then layout.craftsWidth = math.max(layout.craftsWidth, textWidth(captionMeasure, data.craftsText or "")) end
			if data.timeText then layout.timeWidth = math.max(layout.timeWidth, textWidth(captionMeasure, data.timeText)) end
			if data.costText then layout.costWidth = math.max(layout.costWidth, textWidth(measure, data.costText)) end
			if data.step and data.spendText then layout.costWidth = math.max(layout.costWidth, textWidth(captionMeasure, data.spendText)) end
			if data.planText then layout.costWidth = math.max(layout.costWidth, textWidth(captionMeasure, data.planText)) end
			if data.crafts then layout.doneCraftsWidth = math.max(layout.doneCraftsWidth, textWidth(measure, "×" .. data.crafts)) end
		end
		layout.rowWidth = cardWidth - 16 - scrollSpace
		local nameWidth = layout.rowWidth - nameX - (rowEdge + layout.costWidth + 12)
		local goldNameWidth = layout.rowWidth - (14 + stepIconSize + 12) - (rowEdge + layout.costWidth + 12)
		local signatureParts = {}
		for _, data in ipairs(rows) do
			if data.step and data.kind == "step" then
				data.placeGlyph = patternPlaceGlyph(data.step, info.stock)
				data.needPills = stepNeedPills(data.step, data.placeGlyph, info.stock, info.skill, captionMeasure, data.reagentWarning)
				data.results = resultsChip(data.step.itemID)
				if data.results then
					data.resultsSoldWidth = textWidth(captionMeasure, data.results.text)
					data.resultsWidth = 7 + 12 + 4 + data.resultsSoldWidth
						+ (data.results.unsold and (8 + 12 + 4 + textWidth(captionMeasure, data.results.unsold)) or 0) + 9
				end
			end
			if doneKinds[data.kind] then
				-- Done rows: sold and unsold widths, a name on up to 2 lines, the open one's panel under its title.
				data.soldWidth = data.soldText and (22 + textWidth(captionMeasure, data.soldText)) or 0
				data.unsoldWidth = data.unsoldText and textWidth(captionMeasure, data.unsoldText) or 0
				if data.kind == "now" then
					data.height = 30
				elseif data.kind == "doneRank" then
					data.height = data.planText and 52 or rankRowHeight + 4
					data.titleHeight = data.height
				else
					local doneNameWidth = layout.rowWidth - nameX - (rowEdge + layout.costWidth + 16 + layout.doneCraftsWidth + 12)
					data.nameLines = lineCount(measure, data.name, doneNameWidth) > 1 and 2 or 1
					data.subWidth = data.subText and math.max(rangeColumnWidth, textWidth(captionMeasure, data.subText)) or 0
					data.titleHeight = 9 + data.nameLines * 20 + 18 + 10
					data.height = data.titleHeight
					if data.isDoneOpen then
						layout.doneWidth = layout.rowWidth - nameX - rowEdge
						data.height = data.titleHeight + 2 + donePanel.Fill(data.doneData, layout.doneWidth) + 12
					end
				end
			elseif data.isOpen then
				layout.openX = (data.kind == "gold" or data.isGoldZone) and 14 or iconX
				layout.openWidth = layout.rowWidth - layout.openX - rowEdge
				local panel = data.kind == "spot" and spotPanel or openPanel
				panel:SetSize(layout.openWidth, 1)
				data.height = 9 + panel.Layout(info.openData, layout.openWidth) + 10
			elseif data.kind == "spot" then
				data.nameLines = lineCount(measure, data.step.spot.name, nameWidth) > 1 and 2 or 1
				data.height = 9 + data.nameLines * 20 + 18 + 10
			elseif data.kind == "goal" then
				data.height = rankRowHeight
			elseif data.kind == "gold" or data.kind == "goldZone" then
				data.nameLines = lineCount(measure, data.zone and data.zone.name or data.recipe.name, goldNameWidth) > 1 and 2 or 1
				local chipsRoom = goldNameWidth - (data.cooldownText and (10 + 12 + 4 + textWidth(captionMeasure, data.cooldownText)) or 0)
					- (data.isNoneOnAuction and layout.noAuctionWidth + 6 or 0)
				data.chipsRoom = chipsRoom
				data.height = 9 + data.nameLines * 20 + 3 + chipsHeight(data.chips, chipsRoom, captionMeasure, true, data.isChipsExpanded) + 10
			elseif data.step then
				-- A step that makes reagents names them dim after its recipe. A name takes up to 3 lines.
				local makes = data.kind == "step" and data.step.makes
				data.nameText = makes and (data.step.recipe .. Style.Colorize("textDim", " + your " .. Planner.MakesText(makes))) or nil
				data.nameLines = math.min(3, lineCount(measure, makes and Planner.StepTitle(data.step) or data.step.recipe, nameWidth))
				data.height = 9 + data.nameLines * 20 + 18 + 10
			else
				data.rankWidth = textWidth(measures.bodySemibold, data.rank.name)
				data.rankToWidth = textWidth(captionMeasure, "to " .. data.rank.maxSkill)
				data.costWidth = data.costText and textWidth(measure, data.costText) or 0
				data.spendWidth = data.spendText and (textWidth(captionMeasure, data.spendText) + 16) or 0
				-- What the rank needs goes under its name when the line has no room for it.
				local metaRoom = layout.rowWidth - (iconX + data.rankWidth + 10 + data.rankToWidth + 12) - (rowEdge + data.costWidth + data.spendWidth + 12)
				local metaWidth = data.metaText and ((data.metaPlace and 42 or 22) + textWidth(captionMeasure, data.metaText)) or 0
				if data.metaPlaces then
					metaWidth = -8
					for _, place in ipairs(data.metaPlaces) do metaWidth = metaWidth + 50 + textWidth(captionMeasure, Planner.TrainerTown(place)) end
				end
				data.isMetaBelow = data.metaText ~= nil and metaWidth > metaRoom
				data.height = data.isMetaBelow and rankRowHeight + 18 or rankRowHeight
			end
			signatureParts[#signatureParts + 1] = data.key .. ":" .. data.height
		end
		-- The view switch on top (not at 300), "per craft" over Make gold's money, then the better path: a green button
		-- while one makes at least 1s more.
		local isGold = info.view == "gold"
		local isGathering = info.view == "gathering" or info.view == "fishingGold"
		local isFishingGold = info.view == "fishingGold"
		local switch = isGathering and column.gatheringSwitch or column.viewSwitch
		column.viewSwitch:SetShown(not isGathering)
		column.gatheringSwitch:SetShown(isGathering)
		switch:Select((isGold or isFishingGold) and 2 or 1)
		column.perCraft:SetShown(isGold or isFishingGold)
		column.perCraft:SetText(isFishingGold and "per hour" or "per craft")
		-- The switch and the Settings chip on top (the chip under it when they do not fit side by side), then in Make
		-- gold "per craft" over the money.
		local chip = column.auctionSalesChip
		chip:SetShown(not isGathering)
		chip.Fill()
		local switchRight = 16 + switch:GetWidth()
		local isChipBeside = isGathering or switchRight + 12 + chip:GetWidth() <= cardWidth - 16
		chip:ClearAllPoints()
		chip:SetPoint("TOPRIGHT", -16, isChipBeside and -11 or -(10 + 30 + 6))
		local toggle = column.schoolsToggle
		toggle:SetShown(isGathering)
		toggle.box:SetChecked(FikaPlannerDB.fishingIncludeSchools == true)
		local isToggleBeside = switchRight + 12 + toggle:GetWidth() <= cardWidth - 16
		toggle:ClearAllPoints()
		toggle:SetPoint("TOPRIGHT", -16, isToggleBeside and -16 or -(10 + 30 + 6))
		if isGathering then isChipBeside = isToggleBeside end
		local top = 10 + 30 + 8 + (isChipBeside and 0 or 34)
		column.perCraft:ClearAllPoints()
		column.perCraft:SetPoint("RIGHT", card, "TOPRIGHT", -(8 + scrollSpace + rowEdge), -(top + 10))
		if isGold or isFishingGold then top = top + 22 end
		local isFollow = not isGold and info.followGain ~= nil
		local hasPathButton = not isGold and (isFollow or info.bestGain ~= nil)
		local pathButton = isFollow and column.followButton or column.betterButton
		column.betterButton:SetShown(hasPathButton and not isFollow)
		column.followButton:SetShown(isFollow)
		if hasPathButton then
			local gain = isFollow and info.followGain or info.bestGain
			pathButton:SetGain(gain, measures.bodySemibold)
			column.bestChanges, column.bestGain, column.stock, column.skill = info.bestChanges, gain, info.stock, info.skill
			if column.bestPopover:IsShown() then column.bestPopover:Fill(info.bestChanges, gain, info.stock, info.skill, isFollow) end
		else
			column.bestPopover:Hide()
		end
		column.blacklistedRecipes, column.professionName = info.blacklistedRecipes, info.professionName
		local hasBlacklist = #info.blacklistedRecipes > 0
		column.blacklistLink:SetShown(hasBlacklist)
		column.swaps = not isGold and info.swaps or {}
		local hasSwaps = #column.swaps > 0
		if hasSwaps then swapsLink():SetLabel("Swaps " .. #column.swaps) end
		if column.swapsLink then column.swapsLink:SetShown(hasSwaps) end
		local footX = hasSwaps and 16 + column.swapsLink:GetWidth() + 24 or 16
		column.blacklistLink:SetPoint("BOTTOMLEFT", footX, 12)
		if hasBlacklist then
			column.blacklistLink:SetLabel("Blacklist " .. #info.blacklistedRecipes)
			footX = footX + column.blacklistLink:GetWidth() + 24
		end
		column.changedRecipes = info.changedRecipes or {}
		local hasCounts = #column.changedRecipes > 0
		if hasCounts then
			countsLink():SetLabel("AH counts " .. #column.changedRecipes)
			column.countsLink:SetPoint("BOTTOMLEFT", footX, 12)
		end
		if column.countsLink then
			column.countsLink:SetShown(hasCounts)
			if not hasCounts then column.countsLink.menu:Hide() end
		end
		local hasFoot = hasBlacklist or hasSwaps or hasCounts
		local y = top + 4
		-- The speed buttons (Skill up only), the total and the goal on their own line, then the better path under them: a
		-- goal change moves none of them. Only a cleared goal has no speed buttons, so its line moves up.
		column.speedButtons:SetShown(not isGold and info.speeds ~= nil)
		if column.speedButtons:IsShown() then
			column.speedButtons:ClearAllPoints()
			column.speedButtons:SetPoint("TOPLEFT", 16, -y)
			y = y + column.speedButtons:Fill(info.speeds, cardWidth - 32, measures) + 12
		end
		local goalControl = column.goalControl
		goalControl:SetShown(not isGold and info.goal ~= nil)
		local hasPlanTotal = goalControl:IsShown() and info.planTotalText ~= nil
		local hasDone = not isGold and info.doneTotalText ~= nil
		column.planTotal:SetShown(hasPlanTotal)
		for _, region in ipairs({ column.doneCaption, column.doneTotal }) do region:SetShown(hasDone) end
		column.donePlan:SetShown(hasDone and info.donePlanText ~= nil)
		column.toGoCaption:SetShown(hasPlanTotal)
		local totalX, lineHeight = 8 + iconX, hasPlanTotal and 16 + 32 or 36
		if hasDone then
			column.doneCaption:ClearAllPoints()
			column.doneCaption:SetPoint("TOPLEFT", card, "TOPLEFT", totalX, -y)
			column.doneTotal:SetText(info.doneTotalText)
			column.doneTotal:ClearAllPoints()
			column.doneTotal:SetPoint("TOPLEFT", card, "TOPLEFT", totalX, -(y + 16))
			column.donePlan:SetText(info.donePlanText or "")
			column.donePlan:ClearAllPoints()
			column.donePlan:SetPoint("TOPLEFT", card, "TOPLEFT", totalX, -(y + 16 + 32))
			lineHeight = 16 + 32 + (info.donePlanText and 18 or 0)
			totalX = totalX + math.ceil(math.max(column.doneTotal:GetStringWidth(), info.donePlanText and column.donePlan:GetStringWidth() or 0,
				column.doneCaption:GetStringWidth())) + 28
		end
		if hasPlanTotal then
			column.toGoCaption:SetText("Profit to " .. info.goal)
			column.toGoCaption:ClearAllPoints()
			column.toGoCaption:SetPoint("TOPLEFT", card, "TOPLEFT", totalX, -y)
			column.planTotal:SetText(info.planTotalText)
			column.planTotal:ClearAllPoints()
			column.planTotal:SetPoint("TOPLEFT", card, "TOPLEFT", totalX, -(y + 16))
			totalX = totalX + math.ceil(math.max(column.planTotal:GetStringWidth(), column.toGoCaption:GetStringWidth())) + 28
		end
		-- Sell after the money; on its own line under it when the goal leaves no room.
		local sell = hasPlanTotal and info.sell
		column.sell = sell or nil
		if sell then
			local block = sellBlock()
			local sellWidth = block:Fill(sell.totals)
			local goalLeft = cardWidth - 16 - goalControl:GetWidth() - 16
			block:ClearAllPoints()
			if totalX + sellWidth <= goalLeft then
				block:SetPoint("TOPLEFT", card, "TOPLEFT", totalX, -y)
			else
				block:SetPoint("TOPLEFT", card, "TOPLEFT", 8 + iconX, -(y + lineHeight + 8))
				lineHeight = lineHeight + 8 + 48
			end
			block:Show()
			if column.sellPopover and column.sellPopover:IsShown() then column.sellPopover:Fill(sell) end
		else
			if column.sellBlock then column.sellBlock:Hide() end
			if column.sellPopover then column.sellPopover:Hide() end
		end
		if goalControl:IsShown() then
			goalControl.Set(info.goal, info.goalMin, info.routeEnd)
			goalControl:ClearAllPoints()
			goalControl:SetPoint("RIGHT", card, "TOPRIGHT", -16, -(y + ((hasDone or hasPlanTotal) and 16 + 16 or 18)))
		end
		if hasDone or goalControl:IsShown() then y = y + lineHeight + 8 end
		for _, button in ipairs({ column.betterButton, column.followButton }) do
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", 16, -y)
			button:SetPoint("TOPRIGHT", -16, -y)
		end
		if hasPathButton then y = y + 40 + 8 end
		listArea:SetPoint("TOPLEFT", 8, y > top + 4 and -y or -top)
		listArea:SetPoint("BOTTOMRIGHT", -8, hasFoot and 44 or 12)
		if not hasBlacklist then column.blacklistLink.menu:Hide() end
		-- The open panel waits on the card while the rows refill, so it never hangs under a released row; the open
		-- row takes it back. It is not hidden, so a click on it in the middle of a redraw still lands.
		local hasOpen = false
		for _, data in ipairs(rows) do
			if data.isOpen then hasOpen = true end
		end
		for _, panel in ipairs({ openPanel, spotPanel }) do
			panel:SetParent(card)
			local isPanelOpen = false
			for _, data in ipairs(rows) do
				if data.isOpen and ((data.kind == "spot") == (panel == spotPanel)) then isPanelOpen = true end
			end
			if not (hasOpen and isPanelOpen) then
				panel:Hide()
				panel.host = nil
			end
		end
		-- The done panel waits on the card too; the open done row takes it back.
		local hasDoneOpen = false
		for _, data in ipairs(rows) do
			if data.isDoneOpen then hasDoneOpen = true end
		end
		donePanel:SetParent(card)
		if not hasDoneOpen then
			donePanel:Hide()
			donePanel.host = nil
		end
		local isRebuilt = Style.ShowListData(column.scrollBox, table.concat(signatureParts, ","), rows,
			function() return CreateDataProvider(rows) end, refillRow)
		-- An open row scrolled out of view has no frame to take its panel back: hidden, it shows again when scrolled in.
		for _, panel in ipairs({ openPanel, spotPanel, donePanel }) do
			if panel:GetParent() == card then
				panel:Hide()
				panel.host = nil
			end
		end
		-- On open the open step sits about a third from the top.
		if info.isOpening and info.openKey then
			column.scrollBox:ScrollToElementDataByPredicate(function(data) return data.key == info.openKey end, 0.33, nil,
				ScrollBoxConstants.NoScrollInterpolation)
		end
		return isRebuilt
	end
	return column
end

----------------------------------------------------------------------------------------------------
-- The money of a craft
----------------------------------------------------------------------------------------------------

-- The money of one craft at today's prices: { reagents = { { reagent, price } }, cost, sale, sellsTo, auctionNet,
-- vendorSell, restValue, restWay, profit, unpriced, isGuess, isGuessOverLimit, listingState }. A reagent costs what buying it costs, so the
-- lines add up to the cost. A guess past the max craft cost is marked: Make gold warns on it.
function craftMoney(recipe, reagents)
	local money = { reagents = {}, cost = 0 }
	for _, reagent in ipairs(reagents or recipe.reagents) do
		local unitPrice = Planner.BuyPrice(reagent.itemID, reagent.vendor, reagent.vendorPrice)
		money.reagents[#money.reagents + 1] = { reagent = reagent, price = unitPrice and unitPrice * reagent.count }
		if unitPrice then money.cost = money.cost + unitPrice * reagent.count elseif not money.unpriced then money.unpriced = reagent end
	end
	local guessReagentLimit = FikaPlannerDB.settings.maxCraftCost < 0 and math.huge or FikaPlannerDB.settings.maxCraftCost
	local isGuessAllowed = not money.unpriced
	local auctionCount = math.max(0, Planner.AuctionSalesCount(recipe) - Planner.HeldCrafts(recipe.itemID))
	money.sale, money.sellsTo, money.auctionNet, money.vendorSell, money.isGuess, money.restValue, money.restWay =
		Planner.SaleValue(recipe.itemID, isGuessAllowed and money.cost or nil, auctionCount)
	money.isGuessOverLimit = money.isGuess and money.cost > guessReagentLimit
	money.listingState = Planner.AuctionListingState(recipe.itemID)
	if not money.unpriced and money.sale then money.profit = money.sale - money.cost end
	return money
end

-- A step whose reagents cost more than 50g is warned, not blacklisted: one expensive craft can put thousands of gold
-- of reagents in the path. All reagents at their buy price, also the ones you own. reagentWarningLimit is on top.

-- { reagents, crafts, perCraft, sale, auctionCrafts } when the step's reagents cost more than the limit, else nil.
local function reagentWarning(step, skill, money)
	if money.unpriced then return nil end
	local crafts = Planner.CraftsLeft(step, skill)
	-- Not what earlier steps make for it.
	local reagents = money.cost * crafts - (step.pathSpendSaving or 0)
	if reagents <= reagentWarningLimit then return nil end
	local stepMoney = step.money
	crafts = math.max(0, crafts - (step.neededCrafts or 0))
	local atAuction = step.auctionCrafts and math.min(step.auctionCrafts, crafts)
	local sale = atAuction and (atAuction * stepMoney.auctionNet + (crafts - atAuction) * (stepMoney.restValue or 0)) or crafts * stepMoney.sale
	return { reagents = reagents, crafts = crafts, perCraft = money.cost, sale = sale, auctionCrafts = atAuction, restWay = stepMoney.restWay }
end

-- The AH count of a recipe for the open recipe's lines: how many of these crafts sell at AH, the default when the
-- player set their own count, and the action that sets it (nil goes back to the default).
local function auctionCountData(recipe, crafts, auctionCrafts)
	local count, default = Planner.AuctionSalesCount(recipe)
	local hasOwn = FikaPlannerDB.auctionSalesByRecipe[recipe.spellID] ~= nil
	local function setCount(value)
		if value and value == (default == math.huge and -1 or default) then value = nil end
		if FikaPlannerDB.auctionSalesByRecipe[recipe.spellID] == value then return end
		FikaPlannerDB.auctionSalesByRecipe[recipe.spellID] = value
		Planner.AuctionCountsChanged()
		Planner.RefreshWindow()
	end
	-- The shown count is cut at the crafts, and on a route step has your held crafts taken off: a step moves the
	-- recipe's own count. All has no number: - starts from what shows (plus the held crafts there), + keeps All.
	local function stepCount(shown, step)
		if count == math.huge and step > 0 then return end
		local base = count == math.huge and shown + (auctionCrafts and Planner.HeldCrafts(recipe.itemID) or 0) or count
		setCount(math.max(0, base + step))
	end
	return { auctionCrafts = math.min(crafts, auctionCrafts or count), defaultAuctionCount = hasOwn and auctionCountText(default) or nil,
		onAuctionCount = setCount, onAuctionStep = stepCount }
end

-- A craft's cooldown as a short text: "2d" for 47 h, "4d" for 95 h, "2h", "10 min". Nil without one.
local function cooldownShortText(spellID)
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		for _, cooldownSpellID in ipairs(tracked.spellIDs or {}) do
			if cooldownSpellID == spellID then
				local hours = (tracked.hoursBySpellID or {})[spellID] or tracked.hours
				if hours >= 24 then return math.floor(hours / 24 + 0.5) .. "d" end
				if hours >= 1 then return math.floor(hours + 0.5) .. "h" end
				return math.floor(hours * 60 + 0.5) .. " min"
			end
		end
	end
end

-- Make gold: every recipe of the profession that is not blacklisted, with its money per craft at today's prices, most
-- profit first, the ones without a price last. Kept while the prices, the known recipes and the skill stay the same.
local cachedGoldRows = {}
local function goldRecipes(recipes, context)
	local cached = cachedGoldRows
	if cached.recipes == recipes and cached.priceVersion == Planner.priceVersion and cached.searchCount == Planner.priceSearchCount
		and cached.knownRecipes == addCounts(0, context.knownRecipes) and cached.skill == context.skill and cached.professionMax == context.professionMax
		and cached.historyVersion == FikaPlannerDB.craftHistory.version and cached.itemDataVersion == Planner.itemDataVersion
		and cached.blocked == addCounts(0, FikaPlannerDB.blockedRecipes) and cached.settingsVersion == FikaPlannerDB.auctionCountsVersion
		and cached.disenchantVersion == Planner.DisenchantVersion() and cached.gameReagentsVersion == Planner.gameReagentsVersion then
		return cached.entries
	end
	local entries = {}
	for _, recipe in ipairs(recipes) do
		if not FikaPlannerDB.blockedRecipes[recipe.spellID] then
			local isKnown = context.knownRecipes[recipe.spellID] or (recipe.learn == "known" and context.professionMax > 0) or false
			entries[#entries + 1] = { recipe = recipe, isKnown = isKnown, money = craftMoney(recipe) }
		end
	end
	table.sort(entries, function(left, right)
		local leftProfit, rightProfit = left.money.profit, right.money.profit
		if (leftProfit ~= nil) ~= (rightProfit ~= nil) then return leftProfit ~= nil end
		local isLeftNone, isRightNone = left.money.listingState ~= nil, right.money.listingState ~= nil
		if isLeftNone ~= isRightNone then return isLeftNone end
		-- A guess past 10g of reagents is a warning, not a top pick.
		local isLeftOver, isRightOver = left.money.isGuessOverLimit or false, right.money.isGuessOverLimit or false
		if isLeftOver ~= isRightOver then return isRightOver end
		if leftProfit and leftProfit ~= rightProfit then return leftProfit > rightProfit end
		return left.recipe.name < right.recipe.name
	end)
	-- Known recipes by content: a learned recipe goes into the same table. Held crafts (the history) take AH slots.
	cachedGoldRows = { recipes = recipes, priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount, itemDataVersion = Planner.itemDataVersion,
		knownRecipes = addCounts(0, context.knownRecipes), historyVersion = FikaPlannerDB.craftHistory.version,
		skill = context.skill, professionMax = context.professionMax, blocked = addCounts(0, FikaPlannerDB.blockedRecipes), entries = entries,
		settingsVersion = FikaPlannerDB.auctionCountsVersion, disenchantVersion = Planner.DisenchantVersion(), gameReagentsVersion = Planner.gameReagentsVersion }
	return entries
end


-- The open step, inside the route list: the title row, the recipe chips, then the skill-up bar, Buy, Sell and Profit,
-- or Alternatives in their place.
local openIconSize, moneyLineHeight, tableRowHeight = 32, 24, 28
local altIconSize, optionsFirstShown = 32, 6
local cardPadding = 12

-- "12 fewer" green, "3 more" amber, "Same" dim.
-- The crafts and profit of steps inside the skill range from to `to`: a step half inside counts its crafts in the
-- range and that share of its money; its pattern or training counts when its first point is inside. Nil profit when a
-- step has no price.
local function rangeMoney(steps, from, to, skill)
	local crafts, profit, seconds = 0, 0, 0
	for _, step in ipairs(steps) do
		local stepStart = math.max(step.from, skill)
		local partFrom, partTo = math.max(stepStart, from), math.min(step.to, to)
		if partTo > partFrom then
			local stepCrafts = Planner.CraftsLeft(step, skill)
			local partCrafts = (partFrom == stepStart and partTo == step.to) and stepCrafts
				or math.min(stepCrafts, Planner.CraftsFor(step.colors, partFrom, partTo, step.extras) or stepCrafts)
			local cost = Planner.StepCost(step, skill)
			if not cost or not profit then
				profit = nil
			else
				local learn = (step.learnCost or 0) + (step.toolCost or 0)
				profit = profit - (stepCrafts > 0 and (cost - learn) * partCrafts / stepCrafts or 0) - (partFrom == stepStart and learn or 0)
			end
			crafts = crafts + partCrafts
			if stepCrafts > 0 then seconds = seconds + Planner.StepSeconds(step, skill) * partCrafts / stepCrafts end
		end
	end
	return crafts, profit, seconds
end

-- One path for the compare popover: its money, crafts and step keys, read once per path.
function planSide(steps, cost, skill)
	local keys, crafts, seconds = {}, 0, 0
	for _, step in ipairs(steps) do
		seconds = seconds + Planner.StepSeconds(step, skill)
		keys[Planner.PathStepKey(step) .. ":" .. step.from .. ":" .. step.to] = true
		crafts = crafts + Planner.CraftsLeft(step, skill)
	end
	return { allSteps = steps, profit = cost, crafts = crafts, seconds = seconds, keys = keys }
end

-- The popover's data for your path now against another (after a swap, or an earlier path): the steps that change,
-- both ways, with the first unchanged one after them. afterChanged lists the other path's changed steps.
function comparePlan(nowSide, afterSide, skill, goal, afterLabel)
	local spanFrom, spanTo, afterChanged = math.huge, -math.huge, {}
	for _, pair in ipairs({ { nowSide, afterSide }, { afterSide, nowSide } }) do
		for _, step in ipairs(pair[1].allSteps) do
			if not pair[2].keys[Planner.PathStepKey(step) .. ":" .. step.from .. ":" .. step.to] then
				spanFrom, spanTo = math.min(spanFrom, step.from), math.max(spanTo, step.to)
				if pair[1] == afterSide then afterChanged[#afterChanged + 1] = step end
			end
		end
	end
	local function spanSteps(steps)
		local shown, isAfterShown = {}, false
		for _, step in ipairs(steps) do
			if step.to > spanFrom and step.from < spanTo then
				shown[#shown + 1] = step
			elseif step.from >= spanTo and not isAfterShown then
				shown[#shown + 1] = step
				isAfterShown = true
			end
		end
		return shown
	end
	local function view(side) return { profit = side.profit, crafts = side.crafts, seconds = side.seconds, keys = side.keys, steps = spanSteps(side.allSteps) } end
	return { goal = goal, skill = skill, afterLabel = afterLabel, now = view(nowSide), after = view(afterSide), afterChanged = afterChanged }
end

-- The popover on Swap: your route to its goal now and after the swap, then the steps that change, both ways.
local swapPopoverWidth, swapPadding = 520, 16
function createSwapPopover(parent)
	local popover = CreateFrame("Frame", nil, parent)
	popover:SetFrameStrata("TOOLTIP")
	popover:SetWidth(swapPopoverWidth)
	popover:Hide()
	Style.Popover(popover)
	popover.texts, popover.icons = {}, {}
	local textCount, iconCount = 0, 0
	local function text(size, colorName, isSemibold)
		textCount = textCount + 1
		local fontString = popover.texts[textCount] or Style.Text(popover, size, colorName, isSemibold)
		popover.texts[textCount] = fontString
		fontString:SetFontObject(Style.FontObject(size, isSemibold))
		Style.SetTextColor(fontString, colorName)
		fontString:ClearAllPoints()
		fontString:SetAlpha(1)
		fontString:Show()
		return fontString
	end
	local function icon()
		iconCount = iconCount + 1
		local iconFrame = popover.icons[iconCount] or Style.Icon(popover, 24)
		popover.icons[iconCount] = iconFrame
		iconFrame:ClearAllPoints()
		iconFrame:SetAlpha(1)
		iconFrame:Show()
		return iconFrame
	end
	popover.names = {}
	local nameCount = 0
	local function nameText(colorName)
		nameCount = nameCount + 1
		local fontString = popover.names[nameCount] or Style.Wrap(Style.Text(popover, Style.size.body, colorName), 3)
		popover.names[nameCount] = fontString
		Style.SetTextColor(fontString, colorName)
		fontString:ClearAllPoints()
		fontString:Show()
		return fontString
	end
	popover.hairline = Style.Hairline(popover, 0.1)
	-- data: comparePlan's { goal, skill, afterLabel, now = { profit, crafts, steps, keys }, after = { ... } }.
	function popover:Fill(data, measure)
		textCount, iconCount, nameCount = 0, 0, 0
		local right = swapPopoverWidth - swapPadding
		local columnWidth = 84
		local y = 14
		local head = text(Style.size.caption, "textDim")
		head:SetText("Your route to " .. data.goal)
		head:SetPoint("TOPLEFT", swapPadding, -y)
		for index, label in ipairs({ "Now", data.afterLabel, "Change" }) do
			local headText = text(Style.size.caption, "textDim")
			headText:SetText(label)
			headText:SetPoint("TOPRIGHT", -(swapPadding + (3 - index) * columnWidth), -y)
		end
		y = y + 24
		local function moneyText(value) return value and costText(-value) or Style.Colorize("amber", "No price") end
		local profitChange = data.now.profit and data.after.profit and (data.after.profit - data.now.profit)
		for _, line in ipairs({
			{ "Profit", moneyText(data.now.profit and -data.now.profit), moneyText(data.after.profit and -data.after.profit), moneyText(profitChange and -profitChange) },
			{ "Crafts", tostring(data.now.crafts), tostring(data.after.crafts), craftsChangeText(data.after.crafts - data.now.crafts) },
			{ "Craft time", Planner.CraftTimeText(data.now.seconds), Planner.CraftTimeText(data.after.seconds), Planner.CraftTimeChangeText(data.after.seconds - data.now.seconds) },
		}) do
			local label = text(Style.size.body, "text", true)
			label:SetText(line[1])
			label:SetPoint("TOPLEFT", swapPadding, -y)
			for index = 2, 4 do
				local value = text(Style.size.body, "text", index == 4)
				value:SetText(line[index])
				value:SetPoint("TOPRIGHT", -(swapPadding + (4 - index) * columnWidth), -y)
			end
			y = y + 26
		end
		self.hairline:ClearAllPoints()
		self.hairline:SetPoint("TOPLEFT", swapPadding, -(y + 4))
		self.hairline:SetPoint("TOPRIGHT", -swapPadding, -(y + 4))
		y = y + 14
		-- Each list: a pattern to buy is its own line before its step; a step both lists share is dim.
		local rangeRight, craftsRight = right - 80 - 12, right - 80 - 12 - 76 - 8
		for _, part in ipairs({ { "Now", data.now.steps, data.after.keys }, { data.afterLabel, data.after.steps, data.now.keys } }) do
			local caption = text(Style.size.caption, "gold")
			caption:SetText(part[1]:upper())
			caption:SetPoint("TOPLEFT", swapPadding, -y)
			y = y + 24
			for _, step in ipairs(part[2]) do
				local isSame = part[3][Planner.PathStepKey(step) .. ":" .. step.from .. ":" .. step.to]
				local cost = Planner.StepCost(step, data.skill)
				local learn, toolCost = step.learnCost or 0, step.toolCost or 0
				local lines = {}
				if learn > 0 then
					local how = step.source.learn == "ah" and "Pattern at AH" or step.source.learn == "trainer" and "Training" or "Pattern at a vendor"
					lines[1] = { icon = step.source.patternItemID and C_Item.GetItemIconByID(step.source.patternItemID) or 134939, name = how, money = costText(learn) }
				end
				local tool = toolCost > 0 and Planner.CampTool(step.source)
				if tool then lines[#lines + 1] = { icon = C_Item.GetItemIconByID(tool.itemID), name = tool.name .. " at AH", money = costText(toolCost) } end
				lines[#lines + 1] = { icon = Planner.StepIcon(step), name = Planner.StepTitle(step), range = step.from .. "–" .. step.to,
					crafts = "×" .. Planner.CraftsLeft(step, data.skill), money = cost and costText(cost - learn - toolCost) or Style.Colorize("amber", "No price") }
				for _, line in ipairs(lines) do
					local alpha = isSame and 0.45 or 1
					local lineIcon = icon()
					lineIcon:SetIcon(line.icon)
					lineIcon:SetPoint("TOPLEFT", swapPadding, -y)
					lineIcon:SetAlpha(alpha)
					local name = nameText(isSame and "textDim" or "text")
					local nameWidth = (line.range and craftsRight - 60 or rangeRight) - (swapPadding + 32)
					name:SetText(line.name)
					name:SetPoint("TOPLEFT", swapPadding + 32, -(y + 2))
					name:SetWidth(nameWidth)
					local nameLines = math.min(3, lineCount(measure, line.name, nameWidth))
					name:SetHeight(nameLines * 20)
					if line.range then
						local range = text(Style.size.caption, "textDim")
						range:SetText(line.range)
						range:SetPoint("TOPRIGHT", -(swapPadding + (right - rangeRight)), -(y + 4))
						local crafts = text(Style.size.caption, "text")
						crafts:SetText(line.crafts)
						crafts:SetPoint("TOPRIGHT", -(swapPadding + (right - craftsRight)), -(y + 4))
						crafts:SetAlpha(alpha)
					end
					local money = text(Style.size.body, "text")
					money:SetText(line.money)
					money:SetPoint("TOPRIGHT", -swapPadding, -(y + 2))
					money:SetAlpha(alpha)
					y = y + math.max(30, nameLines * 20 + 10)
				end
			end
			y = y + 6
		end
		for index = textCount + 1, #self.texts do self.texts[index]:Hide() end
		for index = iconCount + 1, #self.icons do self.icons[index]:Hide() end
		for index = nameCount + 1, #self.names do self.names[index]:Hide() end
		self:SetHeight(y + 8)
		self:Show()
	end
	return popover
end

-- The open step's switch: a dark pill with two parts, the picked one a lighter pill in white; the count of
-- alternatives in its own gold badge. Same weight in both states, so nothing moves on a click.
local pillSwitchHeight = 32
local function createPillSwitch(parent, onSelect)
	local switch = CreateFrame("Frame", nil, parent)
	switch:SetHeight(pillSwitchHeight)
	Style.Pill(switch, pillSwitchHeight, "ink", 0.7)
	switch.buttons = {}
	for index = 1, 2 do
		local button = CreateFrame("Button", nil, switch)
		button:SetHeight(pillSwitchHeight - 6)
		button.wash = Style.Pill(button, pillSwitchHeight - 6, "white", 0)
		button.label = Style.Text(button, Style.size.caption, "textDim")
		button.label:SetPoint("LEFT", 14, 0)
		button:Show()
		button:SetScript("OnEnter", function() if switch.selected ~= index then Style.SetTextColor(button.label, "text") end end)
		button:SetScript("OnLeave", function() if switch.selected ~= index then Style.SetTextColor(button.label, "textDim") end end)
		button:SetScript("OnClick", function()
			if switch.selected == index then return end
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
			onSelect(index)
		end)
		switch.buttons[index] = button
	end
	local second = switch.buttons[2]
	second.badge = CreateFrame("Frame", nil, second)
	second.badge:SetHeight(20)
	Style.Pill(second.badge, 20, "gold", 0.16)
	second.badge.label = Style.Text(second.badge, Style.size.caption, "gold", true)
	second.badge.label:SetPoint("CENTER")
	second.badge:SetPoint("LEFT", second.label, "RIGHT", 8, 0)
	second.badge:Show()
	-- recipeName, the alternatives' count, the picked part (1 or 2).
	function switch:Set(recipeName, count, selected, measure)
		self.selected = selected
		local texts = { recipeName, "Alternatives" }
		local x = 3
		for index, button in ipairs(self.buttons) do
			local isSelected = index == selected
			button.label:SetText(texts[index])
			Style.SetTextColor(button.label, isSelected and "text" or "textDim")
			button.wash:SetColor("white", isSelected and 0.12 or 0)
			local width = textWidth(measure, texts[index]) + 28
			if index == 2 then
				local countText = tostring(count)
				second.badge.label:SetText(countText)
				local badgeWidth = math.max(20, textWidth(measure, countText) + 14)
				second.badge:SetWidth(badgeWidth)
				width = width + 8 + badgeWidth - 6
			end
			button:SetWidth(width)
			button:ClearAllPoints()
			button:SetPoint("LEFT", x, 0)
			x = x + width
		end
		self:SetWidth(x + 3)
		self:Show()
	end
	return switch
end

local function buildOpenPanel(actions, measures, parent)
	local panel = CreateFrame("Frame", nil, parent)
	panel:Hide()
	local measure, captionMeasure = measures.body, measures.caption
	panel.icon = Style.Icon(panel, openIconSize)
	panel.icon:SetPoint("TOPLEFT", 0, -4)
	-- The title has the closed row's icon, font and places, so opening a step only unfolds what is under it.
	panel.name = Style.Wrap(Style.Text(panel, Style.size.body, "text"), 3)
	panel.crafts = Style.Text(panel, Style.size.body, "text", true)
	panel.time = Style.Text(panel, Style.size.body, "textDim")
	panel.money = Style.Text(panel, Style.size.body)
	panel.makesText = Style.Wrap(Style.Text(panel, Style.size.caption, "textDim"))
	panel.switch = createPillSwitch(panel, function(index) panel.onSwitch(index == 2) end)
	panel.skillBar = Planner.CreateSkillBar(panel)
	-- The title's hover: the row's tooltip (the crafted item, where it is learned, a reagent warning).
	-- The title row is a button: a click closes the open step, right-click searches AH; hover shows the row's tooltip.
	panel.titleHover = CreateFrame("Button", nil, panel)
	panel.titleHover:SetPoint("TOPLEFT")
	panel.titleHover:Show()
	panel.titleHover:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	-- The title is part of the open row: the row lights up under it as it does under the rest of the step.
	panel.titleHover:SetScript("OnEnter", function(self)
		if panel.host then
			panel.host.highlight:SetShown(true)
			panel.host:LockHighlight()
		end
		if panel.onTitleEnter then panel.onTitleEnter(self, panel.rowData) end
	end)
	panel.titleHover:SetScript("OnLeave", function()
		if panel.host then panel.host:UnlockHighlight() end
		GameTooltip:Hide()
	end)
	panel.titleHover:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			if panel.rowData then searchRowCraftAtAuction(panel.rowData) end
		elseif panel.onTitleClick then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
			panel.onTitleClick(panel.rowData)
		end
	end)

	-- "236 – [– 240 +]", and an x that puts the path's end back while the end is your own. From one point past the
	-- start to where the recipe goes gray or the route ends.
	local rangeControl = CreateFrame("Frame", nil, panel)
	rangeControl:SetHeight(22)
	rangeControl.fromText = Style.Text(rangeControl, Style.size.caption, "textDim")
	rangeControl.fromText:SetPoint("LEFT")
	rangeControl.stepper = Style.Stepper(rangeControl, 22, 32, function(change) panel.onStepEnd(rangeControl.to + change) end)
	for _, part in ipairs({ { rangeControl.stepper.less, -1 }, { rangeControl.stepper.more, 1 } }) do
		part[1]:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("End at " .. (rangeControl.to + part[2]), 1, 1, 1)
			Style.ShowTooltip()
		end)
	end
	rangeControl.reset = Style.GlyphButton(rangeControl, "close", function() panel.onStepEnd(nil) end)
	rangeControl.reset:SetSize(20, 20)
	rangeControl.reset.glyph:SetSize(12, 12)
	rangeControl.reset:HookScript("OnEnter", function()
		GameTooltip:SetOwner(rangeControl.reset, "ANCHOR_TOP")
		GameTooltip:SetText("Reset to " .. (rangeControl.autoTo or ""), 1, 1, 1)
		Style.ShowTooltip()
	end)
	rangeControl.reset:HookScript("OnLeave", function() GameTooltip:Hide() end)
	-- Places its parts and returns its width.
	function rangeControl.Set(from, to, maxEnd, isEdited, autoTo)
		rangeControl.to, rangeControl.maxEnd, rangeControl.autoTo = to, maxEnd, autoTo
		local fromText = from .. " – "
		rangeControl.fromText:SetText(fromText)
		local x = textWidth(captionMeasure, fromText) + 2
		rangeControl.stepper:SetPoint("LEFT", x, 0)
		rangeControl.stepper:Set(to, to - 1 > from, to + 1 <= maxEnd, isEdited and "goldHover" or "text")
		x = x + rangeControl.stepper:GetWidth()
		rangeControl.reset:SetShown(isEdited)
		if isEdited then
			rangeControl.reset:SetPoint("LEFT", x + 4, 0)
			x = x + 4 + 20
		end
		rangeControl:SetWidth(x)
		return x
	end
	panel.rangeControl = rangeControl
	panel.chipOwner = CreateFrame("Frame", nil, panel)
	panel.chipOwner:SetAllPoints()

	-- A money card: a caption, column heads, lines, a hairline and its total.
	local function moneyCard()
		local card = CreateFrame("Frame", nil, panel)
		Style.RoundedFill(card, Style.radius.card):SetColor("ink", 0.14)
		card.caption = Style.Text(card, Style.size.caption, "gold", true)
		card.caption:SetPoint("TOPLEFT", cardPadding, -10)
		card.heads, card.cells, card.icons, card.lines = {}, {}, {}, {}
		card.hairline = Style.Hairline(card, 0.1)
		return card
	end
	panel.needsCard, panel.buyCard, panel.sellCard = moneyCard(), moneyCard(), moneyCard()
	panel.needsCard.caption:SetText("NEEDS")
	panel.buyCard.caption:SetText("BUY")
	panel.sellCard.caption:SetText("SELL")
	panel.profitLabel = Style.Text(panel, Style.size.body, "text", true)
	panel.profitLabel:SetText("Profit")
	panel.profitValue = Style.Text(panel, Style.size.body, "text", true)
	panel.profitValue:SetJustifyH("RIGHT")

	-- The AH count in Sell: "×10" with a faint dotted underline; the mouse on it shows "– ×10 +" for that recipe only.
	-- Right-click goes back to the default.
	local countLine = CreateFrame("Button", nil, panel.sellCard)
	countLine:SetHeight(tableRowHeight - 4)
	countLine:RegisterForClicks("RightButtonUp")
	countLine.count = Style.Text(countLine, Style.size.body)
	countLine.underline = CreateFrame("Frame", nil, countLine)
	countLine.underline:SetHeight(1)
	countLine.underline:SetPoint("TOPLEFT", countLine.count, "BOTTOMLEFT", 0, -1)
	countLine.underline:SetPoint("TOPRIGHT", countLine.count, "BOTTOMRIGHT", 0, -1)
	countLine.dots = {}
	countLine.stepper = Style.Stepper(countLine, 22, 32, function(step) panel.onAuctionStep(countLine.value, step) end)
	countLine.stepper:SetPoint("LEFT")
	function countLine.SetEditing(isEditing)
		countLine.isEditing = isEditing
		countLine.stepper:SetShown(isEditing)
		countLine.count:SetShown(not isEditing)
		countLine.underline:SetShown(not isEditing)
		countLine.count:ClearAllPoints()
		countLine.count:SetPoint("LEFT")
	end
	-- The dotted underline: 2 px dots, as wide as the count.
	function countLine.SetDots(width)
		local count = math.max(1, math.floor(width / 4))
		for index = 1, count do
			local dot = countLine.dots[index] or Style.Fill(countLine.underline, "ARTWORK", "white", 0.45)
			countLine.dots[index] = dot
			dot:ClearAllPoints()
			dot:SetPoint("TOPLEFT", (index - 1) * 4, 0)
			dot:SetSize(2, 1)
			dot:Show()
		end
		for index = count + 1, #countLine.dots do countLine.dots[index]:Hide() end
	end
	local function leave()
		GameTooltip:Hide()
		if not countLine:IsMouseOver() then countLine.SetEditing(false) end
	end
	for _, part in ipairs({ countLine, countLine.stepper.less, countLine.stepper.more }) do
		part:HookScript("OnEnter", function()
			countLine.SetEditing(true)
			if countLine.defaultText then
				GameTooltip:SetOwner(countLine, "ANCHOR_RIGHT")
				GameTooltip:SetText(countLine.defaultText, 1, 1, 1)
				Style.ShowTooltip()
			end
		end)
		part:HookScript("OnLeave", leave)
	end
	countLine:SetScript("OnClick", function() panel.onAuctionCount(nil) end)
	countLine.SetEditing(false)
	countLine:Hide()
	panel.countLine = countLine
	-- Only the tooltip says the AH price is after the cut.
	panel.auctionPriceHover = CreateFrame("Frame", nil, panel.sellCard)
	panel.auctionPriceHover:EnableMouse(true)
	Style.SetTooltip(panel.auctionPriceHover, function() return panel.isGuess and ("Cost + " .. percentText(FikaPlannerDB.settings.neverListedMarkup) .. ": no AH price yet")
		or "After the 5% AH cut" end)
	passToRow(panel.auctionPriceHover, function() return panel.host end)
	panel.restHover = CreateFrame("Frame", nil, panel.sellCard)
	panel.restHover:EnableMouse(true)
	panel.restHover:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Disenchant", 1, 1, 1)
		Planner.AddDisenchantLines(GameTooltip, self.itemID)
		GameTooltip:AddLine("After the 5% AH cut", Style.color.textDim[1], Style.color.textDim[2], Style.color.textDim[3])
		Style.ShowTooltip()
	end)
	panel.restHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
	passToRow(panel.restHover, function() return panel.host end)

	-- Fills a money card: heads { text } right-aligned columns at rights, rows { icon, itemID, label, cells, isDim },
	-- then the total row. Returns its height.
	local function fillMoneyCard(card, width, heads, rights, rows, total)
		local cellIndex, iconIndex, labelIndex = 0, 0, 0
		local function cell(size, colorName, isSemibold)
			cellIndex = cellIndex + 1
			local fontString = card.cells[cellIndex] or Style.Text(card, size, colorName, isSemibold)
			card.cells[cellIndex] = fontString
			fontString:SetFontObject(Style.FontObject(size, isSemibold))
			Style.SetTextColor(fontString, colorName)
			fontString:ClearAllPoints()
			fontString:Show()
			return fontString
		end
		-- Row labels wrap, so they have their own pool.
		card.labels = card.labels or {}
		local function labelText(colorName)
			labelIndex = labelIndex + 1
			local fontString = card.labels[labelIndex] or Style.Wrap(Style.Text(card, Style.size.body, colorName), 3)
			card.labels[labelIndex] = fontString
			Style.SetTextColor(fontString, colorName)
			fontString:ClearAllPoints()
			fontString:Show()
			return fontString
		end
		local y = 10
		for index, head in ipairs(heads) do
			local headText = cell(Style.size.caption, "textDim")
			headText:SetText(head)
			headText:SetPoint("TOPRIGHT", card, "TOPLEFT", rights[index], -y)
		end
		y = y + 26
		local labelRight = rights[1] - (rights.firstWidth or 0) - 12
		-- A chip's click without its own is the open row's (hostRow: the owner's parent's host).
		card.chipOwners = card.chipOwners or {}
		local chipRowIndex = 0
		for _, row in ipairs(rows) do
			local labelX = cardPadding
			if row.chips then
				chipRowIndex = chipRowIndex + 1
				local owner = card.chipOwners[chipRowIndex]
				if not owner then
					owner = CreateFrame("Frame", nil, card)
					owner:SetAllPoints()
					card.chipOwners[chipRowIndex] = owner
				end
				owner:Show()
				local chipsHeight = placeChips(owner, row.chips, cardPadding + 28, y, width - 2 * cardPadding - 28, captionMeasure)
				row.y = y
				y = y + chipsHeight + 6
			else
				if row.itemID or row.iconTexture then
					iconIndex = iconIndex + 1
					local iconFrame = card.icons[iconIndex]
					if not iconFrame then
						iconFrame = CreateFrame("Frame", nil, card)
						iconFrame:SetSize(20, 20)
						iconFrame:EnableMouse(true)
						iconFrame.icon = Style.Icon(iconFrame, 20)
						iconFrame.icon:SetAllPoints()
						iconFrame:SetScript("OnEnter", function(self)
							if not self.itemID then return end
							GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
							GameTooltip:SetItemByID(self.itemID)
							for line in (self.tooltipBody or ""):gmatch("[^\n]+") do GameTooltip:AddLine(line, 1, 1, 1, true) end
							GameTooltip:Show()
						end)
						iconFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)
						passToRow(iconFrame, function() return panel.host end)
						card.icons[iconIndex] = iconFrame
					end
					iconFrame.itemID, iconFrame.tooltipBody = row.itemID, row.tooltipBody
					iconFrame.icon:SetIcon(row.iconTexture or C_Item.GetItemIconByID(row.itemID))
					iconFrame:ClearAllPoints()
					iconFrame:SetPoint("TOPLEFT", cardPadding, -(y + 2))
					iconFrame:Show()
					labelX = cardPadding + 28
				end
				local label = labelText(row.isDim and "textDim" or "text")
				label:SetText(row.label)
				label:SetPoint("TOPLEFT", labelX, -(y + 2))
				local labelLines = math.min(3, lineCount(measure, row.label, (row.labelRight or labelRight) - labelX))
				label:SetWidth((row.labelRight or labelRight) - labelX)
				label:SetHeight(labelLines * 20)
				for index, value in ipairs(row.cells) do
					if value ~= "" then
						local valueText = cell(Style.size.body, "text")
						valueText:SetText(value)
						valueText:SetPoint("TOPRIGHT", card, "TOPLEFT", rights[index], -(y + 2))
					end
				end
				row.y = y
				y = y + math.max(tableRowHeight, labelLines * 20 + 8)
			end
		end
		for index = chipRowIndex + 1, #card.chipOwners do card.chipOwners[index]:Hide() end
		for index = iconIndex + 1, #card.icons do card.icons[index]:Hide() end
		card.hairline:ClearAllPoints()
		card.hairline:SetPoint("TOPLEFT", cardPadding, -(y + 2))
		card.hairline:SetPoint("TOPRIGHT", -cardPadding, -(y + 2))
		y = y + 10
		local totalLabel = cell(Style.size.body, "text", true)
		totalLabel:SetText(total.label)
		totalLabel:SetPoint("TOPLEFT", cardPadding, -y)
		for index, value in ipairs(total.cells) do
			if value ~= "" then
				local valueText = cell(Style.size.body, "text", true)
				valueText:SetText(value)
				valueText:SetPoint("TOPRIGHT", card, "TOPLEFT", rights[total.columns and total.columns[index] or index], -y)
			end
		end
		y = y + moneyLineHeight + 8
		for index = cellIndex + 1, #card.cells do card.cells[index]:Hide() end
		for index = labelIndex + 1, #card.labels do card.labels[index]:Hide() end
		card:SetSize(width, y)
		card:Show()
		return y
	end

	-- Right edges of columns, right to left, each as wide as its widest text and head.
	local function columnRights(width, columns)
		local rights, right = {}, width - cardPadding
		for index = #columns, 1, -1 do
			local columnWidth = 0
			for _, value in ipairs(columns[index]) do columnWidth = math.max(columnWidth, textWidth(measure, value)) end
			rights[index] = right
			right = right - columnWidth - 16
			if index == 1 then rights.firstWidth = columnWidth end
		end
		return rights
	end

	-- Needs: the pattern (or Training) with what the path pays for it; under it the warning chips (BoP, Limited or
	-- "Limited?" while the stock is only Wowhead's, the pattern in your mail or bank, Skill 165), then each source as a
	-- chip: a vendor or trainer with its zone and map spot (a click sets the map pin), AH, a drop or a quest, each with
	-- its price when there are several. Its camp tool at AH with "Requires Leatherworking 300" while your skill is
	-- below the tool's. Total: what the path counts once for this step. Nil (hidden) for a known recipe without a tool.
	-- The open step's own spiked items: a price in its cards is amber only when a warning over them says why.
	local function spikedItemIDs(data)
		local itemIDs = {}
		for _, spike in ipairs(data.priceSpikes or {}) do itemIDs[spike.itemID] = true end
		return itemIDs
	end

	local function fillNeeds(data, width)
		local step = data.step
		local recipe = step.source
		local info = campToolInfo(recipe, data.skill)
		if step.isKnown and not info then
			panel.needsCard:Hide()
			return 0
		end
		local rows, priceCells = {}, {}
		local function add(row, price)
			row.cells = { price or "" }
			rows[#rows + 1] = row
			priceCells[#priceCells + 1] = price or ""
		end
		if not step.isKnown then
			local chips = learnChips(recipe, false, data.stock, data.routeData, data.skill)
			local flags, sources = {}, {}
			for _, chip in ipairs(chips) do
				-- The card's own line has the pattern's icon, so its chips are not one pattern pill.
				local copy = {}
				for key, value in pairs(chip) do copy[key] = value end
				copy.group = nil
				if chip.where then sources[#sources + 1] = copy else flags[#flags + 1] = copy end
			end
			-- An owned pattern has no sources: its stock does not matter.
			local vendor = #sources > 0 and Planner.PatternVendor(recipe)
			local state = vendor and vendorStockState(recipe, vendor)
			if state then
				table.insert(flags, chips[1] and chips[1].kind == "red" and 2 or 1, { kind = state.isSeen and "red" or "amber", glyph = "warning",
					text = limitedText(state), tooltip = "Limited stock", tooltipBody = limitedLine(state) })
			end
			-- The route row's amber or red "Pattern · zone" pill keeps its color here, with why it warns.
			local onlyPill = patternPlaceGlyph(step, data.stock) == "vendor" and vendorOnlyPill(recipe)
			if onlyPill then
				table.insert(flags, 1, { kind = onlyPill.tone, glyph = "warning", text = recipe.learn == "bop" and "Only at a vendor, binds on pickup" or "Only at a vendor",
					place = onlyPill.place, tooltip = onlyPill.tooltip, tooltipBody = onlyPill.tooltipBody })
			end
			local sourceChips = {}
			for _, chip in ipairs(sources) do
				local price = #sources > 1 and chip.price > 0 and chip.price < math.huge and ("  " .. Style.GoldText(chip.price)) or ""
				local zone = chip.spot and string.format("%s %d, %d", chip.zone, math.floor(chip.spot.x + 0.5), math.floor(chip.spot.y + 0.5)) or chip.zone
				sourceChips[#sourceChips + 1] = chip.where == "AH" and chip or { kind = onlyPill and onlyPill.tone or "neutral", glyph = chip.glyph,
					glyphColor = not onlyPill and chip.place and "gold" or nil,
					text = Style.Colorize("text", chip.where) .. (zone and ("  " .. zone) or "") .. price,
					place = chip.place, tooltip = chip.tooltip, tooltipBody = chip.tooltipBody }
			end
			local learnCost = step.learnCost or 0
			add({ label = recipe.learn == "trainer" and "Training" or ("Pattern: " .. recipe.name), itemID = recipe.patternItemID,
				iconTexture = not recipe.patternItemID and 136243 or nil },
				learnCost > 0 and (spikedItemIDs(data)[recipe.patternItemID] and Style.Colorize("amber", Style.GoldText(learnCost)) or Style.GoldText(learnCost)) or nil)
			if #flags > 0 then add({ chips = flags }) end
			if #sourceChips > 0 then add({ chips = sourceChips }) end
		end
		if info then
			local price = info.auctionPrice and Style.GoldText(info.auctionPrice) or Style.Colorize("amber", "No price")
			add({ label = info.tool.name .. Style.Colorize("textDim", " · AH"), itemID = info.tool.itemID, tooltipBody = info.tooltipBody }, price)
			if info.needsSkill then add({ label = Style.Colorize("amber", "Requires " .. info.tool.profession .. " " .. info.tool.skill) }) end
		end
		local once = (step.learnCost or 0) + (step.toolCost or 0)
		local total = Style.GoldText(once)
		priceCells[#priceCells + 1] = total
		local rights = columnRights(width, { priceCells })
		return fillMoneyCard(panel.needsCard, width, { "" }, rights, rows, { label = "Total", cells = { total } })
	end

	-- Buy: each reagent with Each craft and N crafts, then Spent (with the Needs total). A spiked price is amber; the
	-- warning over the Needs card says why.
	local function fillBuy(data, money, width)
		local crafts = data.crafts
		local rows, eachCells, totalCells = {}, { "Each craft" }, { crafts .. " crafts" }
		for _, entry in ipairs(money.reagents) do
			local reagent = entry.reagent
			local forText = reagent.forName and Style.Colorize("textDim", " · " .. reagent.forName) or ""
			local each = entry.price and Style.GoldText(entry.price) or Style.Colorize("amber", "No price")
			local total = entry.price and Style.GoldText(entry.price * crafts) or ""
			if entry.price and spikedItemIDs(data)[reagent.itemID] then each = Style.Colorize("amber", each) end
			rows[#rows + 1] = { itemID = reagent.itemID, label = reagent.count .. " " .. Planner.ItemName(reagent) .. forText, cells = { each, total } }
			eachCells[#eachCells + 1], totalCells[#totalCells + 1] = each, total
		end
		-- What earlier steps of the path make for this one is paid there.
		local saved = data.step.pathSpendSaving or 0
		if saved > 0 then
			local savedText = "-" .. Style.GoldText(saved, "plain")
			rows[#rows + 1] = { label = Style.Colorize("textDim", "Made in earlier steps"), cells = { "", savedText } }
			totalCells[#totalCells + 1] = savedText
		end
		-- The pattern and tool are in the Needs card; Spent includes them.
		local learn = (data.step.learnCost or 0) + (data.step.toolCost or 0) - saved
		local spentEach = money.unpriced and Style.Colorize("amber", "No price") or Style.GoldText(money.cost)
		local spentTotal = money.unpriced and "" or Style.GoldText(money.cost * crafts + learn)
		eachCells[#eachCells + 1], totalCells[#totalCells + 1] = spentEach, spentTotal
		local rights = columnRights(width, { eachCells, totalCells })
		return fillMoneyCard(panel.buyCard, width, { "Each craft", crafts .. " crafts" }, rights, rows,
			{ label = "Spent", cells = { spentEach, spentTotal } }), not money.unpriced and (money.cost * crafts + learn) or nil
	end

	-- Sell: AH and the rest way (Vendor, or Disenchant when it pays more) with Each craft, Total and Profit each, the AH
	-- count editable, then Earned.
	local function fillSell(data, money, width)
		-- What later steps of the path use is not sold.
		local kept = math.min(data.crafts, data.step.neededCrafts or 0)
		local crafts = data.crafts - kept
		local card = panel.sellCard
		local isAuction = money.sellsTo == "ah"
		local atAuction = isAuction and math.min(crafts, data.auctionCrafts) or 0
		local atVendor = crafts - atAuction
		local rows, earned = {}, 0
		local columns = { { "Each craft" }, { "Total" }, { "Profit each" } }
		local function addRow(label, count, each, isCount)
			local profitEach = each and not money.unpriced and costText(money.cost - each) or ""
			local total = count > 0 and each and Style.GoldText(each * count) or Style.Colorize("textDim", "–")
			if each then earned = earned + each * count end
			local row = { label = label, count = count, isCount = isCount, isDim = count == 0,
				cells = { each and Style.GoldText(each) or Style.Colorize("amber", "No price"), total, profitEach } }
			rows[#rows + 1] = row
			for index, value in ipairs(row.cells) do columns[index][#columns[index] + 1] = value end
			return row
		end
		-- No listing at AH: when it was last seen there.
		if money.listingState then
			local age = money.listingState == "gone" and Planner.AuctionPriceAge(data.step.source.itemID)
			local seenText = money.listingState == "never" and "Never listed"
				or age and ("Last listed " .. (age == 0 and "today" or age == 1 and "1 day ago" or age .. " days ago")) or "Listed before"
			rows[#rows + 1] = { label = Style.Colorize("goldHover", noAuctionText), isInfo = true, cells = { "", "", Style.Colorize("textDim", seenText) } }
			columns[3][#columns[3] + 1] = seenText
		end
		local auctionRow
		if money.auctionNet then
			-- A low count (0, or too few to be worth posting) sends every craft the rest way: it stays editable.
			local isCountEditable = isAuction or (Planner.SellWay(money.auctionNet, money.restValue, nil, money.restWay) == "ah"
				and not (money.isGuess and money.restWay == "de"))
			auctionRow = addRow(money.isGuess and Style.Colorize("amber", "AH guess") or "AH", atAuction, money.auctionNet, isCountEditable)
			if not money.isGuess and spikedItemIDs(data)[data.step.source.itemID] then auctionRow.cells[1] = Style.Colorize("amber", auctionRow.cells[1]) end
		end
		local isDisenchant = money.restWay == "de"
		local keptLabel = "Later steps"
		local restLabel = isDisenchant and (Style.GlyphText("wand", "sellDisenchant") .. " Disenchant") or "Vendor"
		local restRow
		if money.restValue or atVendor > 0 then restRow = addRow(restLabel, atVendor, money.restValue, false) end
		if #rows == 0 then addRow("Sells for", crafts, nil, false) end
		if kept > 0 then rows[#rows + 1] = { label = keptLabel, count = kept, cells = { "", "", "" } } end
		local earnedText = money.sale and Style.GoldText(earned) or Style.Colorize("amber", "No price")
		columns[2][#columns[2] + 1] = earnedText
		local rights = columnRights(width, columns)
		-- The label, then its count: "AH ×10" with the count's own column.
		local countX = cardPadding + math.max(textWidth(measure, "Vendor"), textWidth(measure, restLabel), kept > 0 and textWidth(measure, keptLabel) or 0) + 12
		for _, row in ipairs(rows) do
			if not row.isInfo then row.labelRight = countX - 6 end
		end
		local height = fillMoneyCard(card, width, { "Each craft", "Total", "Profit each" }, rights, rows,
			{ label = "Earned", cells = { earnedText }, columns = { 2 } })
		-- The counts, after the table so they sit on its rows.
		card.countTexts = card.countTexts or {}
		for index, row in ipairs(rows) do
			local countText = card.countTexts[index] or Style.Text(card, Style.size.body, "text")
			card.countTexts[index] = countText
			countText:SetShown(not row.isCount and not row.isInfo)
			countText:SetText("×" .. (row.count or 0))
			Style.SetTextColor(countText, (row.count or 0) == 0 and "textDim" or "text")
			countText:ClearAllPoints()
			countText:SetPoint("TOPLEFT", countX, -(row.y + 2))
		end
		for index = #rows + 1, #card.countTexts do card.countTexts[index]:Hide() end
		countLine:SetShown(auctionRow ~= nil and auctionRow.isCount)
		if countLine:IsShown() then
			-- While the count keeps every craft off AH (too few to be worth posting), the line shows the count itself.
			local shownCount = isAuction and atAuction or math.min(crafts, data.auctionCrafts or 0)
			countLine.value = shownCount
			countLine.count:SetText("×" .. shownCount)
			countLine.stepper:Set("×" .. shownCount, shownCount > 0, true)
			countLine.defaultText = data.defaultAuctionCount and ("Default " .. data.defaultAuctionCount .. ". Right-click resets.") or nil
			countLine:ClearAllPoints()
			countLine:SetPoint("TOPLEFT", countX, -(auctionRow.y))
			local countWidth = textWidth(measure, "×" .. shownCount)
			countLine.stepper:SetValueWidth(math.max(32, countWidth + 8))
			countLine:SetWidth(countLine.stepper:GetWidth())
			countLine.SetDots(countWidth)
			countLine.SetEditing(countLine.isEditing and countLine:IsMouseOver())
			panel.onAuctionCount = data.onAuctionCount
			panel.onAuctionStep = data.onAuctionStep
		end
		panel.isGuess = money.isGuess
		-- The Disenchant row's hover: its materials, like the item tooltip with Shift.
		panel.restHover:SetShown(isDisenchant and restRow ~= nil)
		if isDisenchant and restRow then
			panel.restHover.itemID = data.step.source.itemID
			panel.restHover:ClearAllPoints()
			panel.restHover:SetPoint("TOPLEFT", card, "TOPLEFT", cardPadding, -restRow.y)
			panel.restHover:SetSize(textWidth(measure, restLabel) + 4, tableRowHeight)
		end
		panel.auctionPriceHover:SetShown(auctionRow ~= nil)
		if auctionRow then
			panel.auctionPriceHover:ClearAllPoints()
			panel.auctionPriceHover:SetPoint("TOPRIGHT", card, "TOPLEFT", rights[1], -auctionRow.y)
			panel.auctionPriceHover:SetSize(textWidth(measure, auctionRow.cells[1]) + 4, tableRowHeight)
		end
		return height, money.sale and earned or nil
	end

	-- Alternatives: Yours first, then the planner's order at your speed. Each row covers the open step's range only.
	panel.altHeads = {}
	for index, label in ipairs({ "Crafts", "Per craft", "Total", "Time" }) do
		panel.altHeads[index] = Style.Text(panel, Style.size.caption, "textDim")
		panel.altHeads[index]:SetText(label)
	end
	panel.profitCaption = Style.Text(panel, Style.size.caption, "gold", true)
	panel.profitCaption:SetText("PROFIT")
	panel.profitRule = Style.Hairline(panel, 0.15)
	panel.altRows = {}
	panel.swapPopover = createSwapPopover(panel)
	panel.moreLink = Style.Link(panel, "", nil, function() panel.onToggleOptions() end)
	panel.unpriced = CreateFrame("Frame", nil, panel)
	panel.unpriced:EnableMouse(true)
	panel.unpriced.text = Style.Text(panel.unpriced, Style.size.caption, "textDim")
	panel.unpriced.text:SetPoint("RIGHT")
	Style.SetTooltip(panel.unpriced, function(self) return self.names end)
	passToRow(panel.unpriced, function() return panel.host end)
	panel.expandedChips = {}
	local function altRowAt(index)
		if panel.altRows[index] then return panel.altRows[index] end
		local row = CreateFrame("Button", nil, panel)
		row.wash = Style.Selection(row, "white", 0.05)
		Style.AddHighlight(row, 0.04)
		row.icon = Style.Icon(row, altIconSize)
		row.icon:SetPoint("TOPLEFT", 6, -8)
		row.name = Style.Wrap(Style.Text(row, Style.size.body), 3)
		row.name:SetPoint("TOPLEFT", 6 + altIconSize + 10, -8)
		row.sub = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"), 6)
		row.crafts = Style.Text(row, Style.size.body)
		row.time = Style.Text(row, Style.size.body, "textDim")
		row.perCraft = Style.Text(row, Style.size.body)
		row.total = Style.Text(row, Style.size.body, "text", true)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		-- A left click swaps to the row's recipe (player: a click on a row closed the whole step); its chips hand on
		-- every click. Yours and a reagent you could make do nothing.
		row:SetScript("OnClick", function(self, button)
			if button == "RightButton" then
				if self.data.option then searchCraftAtAuction(self.data.option.recipe) end
			elseif self.data.swapPlan then
				panel.swapPopover:Hide()
				panel.onUseOption(self.data.option)
			end
		end)
		row:HookScript("OnEnter", function(self)
			panel.ShowOptionTooltip(self)
			panel.ShowSwapPopover(self)
		end)
		row:SetScript("OnLeave", function()
			GameTooltip:Hide()
			panel.swapPopover:Hide()
		end)
		addBanButton(row, function() panel.onBan(row.data.option.recipe) end)
		panel.altRows[index] = row
		return row
	end

	-- An option's money per craft, so recipes compare at a glance.
	function panel.ShowOptionTooltip(row)
		local data = row.data
		GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
		if data.unpaid then
			local unpaid = data.unpaid
			GameTooltip:SetText("Crafting " .. unpaid.make.name .. " yourself")
			GameTooltip:AddLine("Your path buys it: crafting it costs more.", 1, 1, 1, true)
			Style.AddTooltipBlock({ { "Making one", Style.GoldText(unpaid.makeCost) }, { "Buying one", Style.GoldText(unpaid.buyCost) },
				{ unpaid.crafts .. " crafts cost more", Style.GoldText(-unpaid.loss, "profit") } })
			return
		end
		-- A row you can swap to shows what the swap does on its right, so the item goes left.
		if data.swapPlan then GameTooltip:SetOwner(row, "ANCHOR_LEFT") end
		GameTooltip:SetItemByID(data.option.recipe.itemID)
		local range = data.rangeText and { { data.rangeText, nil, "textDim" } } or {}
		Style.AddTooltipBlock(range)
	end

	function panel.ShowSwapPopover(row)
		local data = row.data
		if not (data and data.swapPlan) then return end
		local popover = panel.swapPopover
		popover:ClearAllPoints()
		popover:SetPoint("TOPLEFT", row, "TOPRIGHT", 12, 0)
		popover:Fill(data.swapPlan, measure)
	end

	-- The rows of Alternatives from y; returns the height.
	local function fillAlternatives(data, y, width)
		local yours, rows, hiddenCount = nil, {}, 0
		local step = data.step
		for _, option in ipairs(data.options) do
			local crafts, profit, seconds = rangeMoney(option.steps, step.from, step.to, data.skill)
			local entry = { option = option, crafts = crafts, profit = profit, seconds = seconds }
			-- The money covers the whole range: other recipes the option's path takes inside it are named under it.
			local thenParts = {}
			for _, pathStep in ipairs(option.steps) do
				local partFrom, partTo = math.max(pathStep.from, step.from, data.skill), math.min(pathStep.to, step.to)
				if partTo > partFrom and pathStep.spellID ~= option.recipe.spellID then
					thenParts[#thenParts + 1] = pathStep.recipe .. " " .. partFrom .. "–" .. partTo
				end
			end
			entry.thenText = #thenParts > 0 and ("Then " .. table.concat(thenParts, ", ")) or nil
			if option.isInRoute then yours = entry else rows[#rows + 1] = entry end
		end
		-- StepOptions' order: the planner's own score at your speed, best first; without a price last.
		local priced, unpriced = {}, {}
		for _, entry in ipairs(rows) do table.insert(entry.profit and priced or unpriced, entry) end
		for _, entry in ipairs(unpriced) do priced[#priced + 1] = entry end
		rows = priced
		if not data.isAllOptionsShown and #rows > optionsFirstShown then
			hiddenCount = #rows - optionsFirstShown
			for index = #rows, optionsFirstShown + 1, -1 do rows[index] = nil end
		end
		if yours then table.insert(rows, 1, yours) end
		-- A reagent you could make but buy, dim, after yours: no Swap.
		for _, unpaid in ipairs(data.unpaidMakes or {}) do
			table.insert(rows, yours and 2 or 1, { option = { recipe = step.source, run = { step } }, unpaid = unpaid, crafts = unpaid.crafts, profit = -unpaid.loss,
				subText = "Crafting " .. unpaid.make.name .. " yourself: " .. Style.GoldText(unpaid.makeCost) .. " each, buying " .. Style.GoldText(unpaid.buyCost) })
		end
		-- Columns: Crafts, Time, Per craft, Total.
		local craftsWidth, perWidth, totalWidth = textWidth(captionMeasure, "Crafts"), textWidth(captionMeasure, "Per craft"), textWidth(captionMeasure, "Total")
		local timeWidth = textWidth(captionMeasure, "Time")
		for _, entry in ipairs(rows) do
			entry.craftsText = "×" .. entry.crafts
			entry.perText = entry.profit and entry.crafts > 0 and costText(-entry.profit / entry.crafts) or Style.Colorize("amber", "No price")
			entry.totalText = entry.profit and costText(-entry.profit) or Style.Colorize("amber", "No price")
			entry.timeText = entry.seconds and Planner.CraftTimeText(entry.seconds) or ""
			timeWidth = math.max(timeWidth, textWidth(measure, entry.timeText))
			craftsWidth = math.max(craftsWidth, textWidth(measure, entry.craftsText))
			perWidth = math.max(perWidth, textWidth(measure, entry.perText))
			totalWidth = math.max(totalWidth, textWidth(measures.bodySemibold, entry.totalText))
		end
		local totalRight = width - 12
		local perRight = totalRight - totalWidth - 16
		local timeRight = perRight - perWidth - 16
		local craftsRight = timeRight - timeWidth - 16
		local textRoom = craftsRight - craftsWidth - 12 - (6 + altIconSize + 10)
		-- PROFIT over Per craft and Total, a hairline under it.
		panel.profitCaption:ClearAllPoints()
		panel.profitCaption:SetPoint("TOP", panel, "TOPLEFT", (perRight - perWidth + totalRight) / 2, -y)
		panel.profitRule:ClearAllPoints()
		panel.profitRule:SetPoint("TOPLEFT", perRight - perWidth, -(y + 20))
		panel.profitRule:SetPoint("TOPRIGHT", panel, "TOPLEFT", totalRight, -(y + 20))
		y = y + 26
		panel.profitCaption:Show()
		panel.profitRule:Show()
		for index, right in ipairs({ craftsRight, perRight, totalRight, timeRight }) do
			panel.altHeads[index]:ClearAllPoints()
			panel.altHeads[index]:SetPoint("TOPRIGHT", panel, "TOPLEFT", right, -y)
			panel.altHeads[index]:Show()
		end
		y = y + 24
		local yoursSide = yours and planSide(yours.option.steps, yours.option.routeCost, data.skill)
		for index, entry in ipairs(rows) do
			local row = altRowAt(index)
			row.data = entry
			local option = entry.option
			local recipe = option.recipe
			local first, last = option.run[1], option.run[#option.run]
			local isYours = entry == yours
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			row:SetWidth(width)
			row.wash:SetShown(isYours)
			row.icon:SetIcon(Planner.StepIcon(first or step))
			row.icon:SetAlpha(entry.unpaid and 0.6 or 1)
			local name = entry.unpaid and recipe.name or Planner.StepTitle(first or step)
			local nameLines = math.min(3, lineCount(measure, name, textRoom))
			row.name:SetText(name)
			Style.SetTextColor(row.name, entry.unpaid and "textDim" or "text")
			row.name:SetWidth(textRoom)
			row.name:SetHeight(nameLines * 20)
			local textY = 8 + nameLines * 20 + 2
			-- Under the name: its chips, one and "+N" until a click shows all; a reagent you could make says why.
			local chipKey = "chips:" .. Planner.PathStepKey(first or step)
			entry.rangeText = first and (first.from .. "–" .. last.to) or nil
			local subHeight = 0
			row.sub:SetShown(entry.unpaid ~= nil)
			if entry.unpaid then
				row.sub:SetText(entry.subText)
				row.sub:ClearAllPoints()
				row.sub:SetPoint("TOPLEFT", 6 + altIconSize + 10, -textY)
				row.sub:SetWidth(textRoom)
				local subLines = math.min(3, lineCount(captionMeasure, entry.subText:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), textRoom))
				row.sub:SetHeight(subLines * 18)
				subHeight = subLines * 18
				placeChips(row, {}, 0, 0, 0, captionMeasure)
			else
				local chips = recipeChips(recipe, first and first.isKnown or false, data.stock, data.routeData, data.skill)
				chips[#chips + 1] = resultsChip(recipe.itemID)
				subHeight = placeChips(row, chips, 6 + altIconSize + 10, textY, textRoom, captionMeasure, true, panel.expandedChips[chipKey], function()
					panel.expandedChips[chipKey] = not panel.expandedChips[chipKey] or nil
					Planner.RefreshWindow()
				end)
				row.sub:SetShown(entry.thenText ~= nil)
				if entry.thenText then
					local thenY = textY + (subHeight > 0 and subHeight + 4 or 0)
					local thenLines = math.min(6, lineCount(captionMeasure, entry.thenText, textRoom))
					row.sub:SetText(entry.thenText)
					row.sub:ClearAllPoints()
					row.sub:SetPoint("TOPLEFT", 6 + altIconSize + 10, -thenY)
					row.sub:SetWidth(textRoom)
					row.sub:SetHeight(thenLines * 18)
					subHeight = thenY - textY + thenLines * 18
				end
			end
			local height = math.max(altIconSize + 16, textY + subHeight + 8)
			row:SetHeight(height)
			local centerY = -math.min(height / 2, 8 + 10)
			for _, region in ipairs({ row.crafts, row.time, row.perCraft, row.total }) do region:ClearAllPoints() end
			row.crafts:SetText(entry.craftsText)
			row.crafts:SetPoint("RIGHT", row, "TOPLEFT", craftsRight, centerY)
			row.time:SetText(entry.timeText)
			row.time:SetPoint("RIGHT", row, "TOPLEFT", timeRight, centerY)
			row.perCraft:SetText(entry.perText)
			row.perCraft:SetPoint("RIGHT", row, "TOPLEFT", perRight, centerY)
			row.total:SetText(entry.totalText)
			row.total:SetPoint("RIGHT", row, "TOPLEFT", totalRight, centerY)
			row.canBan = not isYours and not entry.unpaid
			-- The row's hover: the plan its click saves, against yours.
			entry.swapPlan = nil
			if row.canBan and yoursSide then
				entry.swapPlan = comparePlan(yoursSide, planSide(option.steps, option.routeCost, data.skill), data.skill, data.goal, "After")
			end
			row:Show()
			y = y + height + 2
		end
		for index = #rows + 1, #panel.altRows do panel.altRows[index]:Hide() end
		local unpricedCount = #data.unpricedOptionNames
		local moreText = hiddenCount > 0 and ("Show " .. hiddenCount .. " more") or data.isAllOptionsShown and #rows > optionsFirstShown + 1 and "Show fewer" or nil
		panel.moreLink:SetShown(moreText ~= nil)
		if moreText then
			panel.moreLink:SetLabel(moreText)
			panel.moreLink:ClearAllPoints()
			panel.moreLink:SetPoint("TOPLEFT", 6, -(y + 6))
		end
		panel.unpriced:SetShown(unpricedCount > 0)
		if unpricedCount > 0 then
			panel.unpriced.text:SetText(unpricedCount .. (unpricedCount == 1 and " recipe" or " recipes") .. ": no price")
			panel.unpriced:ClearAllPoints()
			panel.unpriced:SetPoint("TOPRIGHT", panel, "TOPLEFT", width, -(y + 6))
			panel.unpriced:SetSize(textWidth(captionMeasure, panel.unpriced.text:GetText()) + 4, 22)
			panel.unpriced.names = table.concat(data.unpricedOptionNames, ", ")
		end
		if moreText or unpricedCount > 0 then y = y + 34 end
		return y
	end

	local function hideAlternatives()
		for _, region in ipairs({ panel.profitCaption, panel.profitRule, panel.moreLink, panel.unpriced, panel.swapPopover }) do region:Hide() end
		for _, head in ipairs(panel.altHeads) do head:Hide() end
		for _, row in ipairs(panel.altRows) do row:Hide() end
	end

	-- data: { step, skill, stock, crafts, auctionCrafts, moneyText, ... }; Gold making adds isGold: no range, bar or
	-- Alternatives. Lays the panel out at this width and returns its height.
	function panel.Layout(data, width)
		local step = data.step
		panel.icon:SetIcon(Planner.StepIcon(step))
		local craftsText = step.plannedCrafts == 0 and not data.isGold and Style.Colorize("amber", "×0") or ("×" .. data.crafts)
		local timeText = not data.isGold and Planner.CraftsLeft(step, data.skill) > 0 and Planner.CraftTimeText(Planner.StepSeconds(step, data.skill)) or ""
		local timeWidth = timeText ~= "" and textWidth(measure, timeText) + 12 or 0
		panel.time:SetText(timeText)
		panel.crafts:SetText(craftsText)
		panel.money:SetText(data.moneyText or "")
		local moneyWidth = textWidth(measure, data.moneyText or "")
		local craftsWidth = textWidth(measures.bodySemibold, craftsText)
		panel.money:ClearAllPoints()
		panel.money:SetPoint("TOPRIGHT", panel, "TOPLEFT", width, -10)
		panel.time:ClearAllPoints()
		panel.time:SetPoint("TOPRIGHT", panel, "TOPLEFT", width - moneyWidth - 16, -10)
		panel.crafts:ClearAllPoints()
		panel.crafts:SetPoint("TOPRIGHT", panel, "TOPLEFT", width - moneyWidth - 16 - timeWidth, -10)
		local nameX = openIconSize + 12
		local nameWidth = width - nameX - moneyWidth - 16 - timeWidth - craftsWidth - 12
		local nameLines = math.min(3, lineCount(measure, Planner.StepTitle(step), nameWidth))
		panel.name:SetText(Planner.StepTitle(step))
		panel.name:ClearAllPoints()
		panel.name:SetPoint("TOPLEFT", nameX, 0)
		panel.name:SetWidth(nameWidth)
		panel.name:SetHeight(nameLines * 20)
		panel.titleHover:SetSize(width, nameLines * 20 + 2)
		-- The title's second line: the range control (Skill up), then the chips, wrapping under it.
		local y = nameLines * 20 + 2
		local chipX = nameX
		rangeControl:SetShown(not data.isGold)
		if not data.isGold then
			local rangeWidth = rangeControl.Set(step.from, step.to, data.maxEnd or step.to, data.isEndEdited, data.autoTo)
			panel.onStepEnd = data.onStepEnd
			rangeControl:ClearAllPoints()
			rangeControl:SetPoint("TOPLEFT", nameX, -(y + 2))
			chipX = nameX + rangeWidth + 12
			if chipX + 120 > width then chipX = nameX end
		end
		-- How it is learned and its camp tool are in the Needs card.
		local chips = { resultsChip(step.source.itemID) }
		if data.reagentWarning then table.insert(chips, 1, reagentWarningChip(data.reagentWarning)) end
		local chipTop = (chipX == nameX and not data.isGold) and y + 28 or y
		local chipsHeight = placeChips(panel.chipOwner, chips, chipX, chipTop, width - chipX, captionMeasure)
		y = math.max(chipTop + chipsHeight, y + (data.isGold and 0 or 24), openIconSize) + 8
		-- What the step makes for itself, and how you learn a maker you do not know yet.
		local makesText
		if step.makes then
			makesText = "You make: " .. Planner.MakesText(step.makes)
			for _, make in ipairs(step.makes) do
				if not make.isKnown then
					makesText = makesText .. "|n" .. Style.Colorize("amber", "Learn " .. make.recipe.name) .. " · " .. learnText(make.recipe, false, data.stock, math.huge)
				end
			end
		end
		panel.makesText:SetShown(makesText ~= nil)
		if makesText then
			local lines = 0
			for part in (makesText:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|n"):gmatch("(.-)|n") do
				lines = lines + lineCount(captionMeasure, part, width - nameX)
			end
			panel.makesText:SetText(makesText)
			panel.makesText:ClearAllPoints()
			panel.makesText:SetPoint("TOPLEFT", nameX, -y)
			panel.makesText:SetWidth(width - nameX)
			panel.makesText:SetHeight(lines * 18)
			y = y + lines * 18 + 8
		end
		-- Why the row is amber: one warning per spiked price, over the cards.
		panel.spikeWarnings = panel.spikeWarnings or {}
		for index = #(data.priceSpikes or {}) + 1, #panel.spikeWarnings do panel.spikeWarnings[index]:Hide() end
		for index, spike in ipairs(data.priceSpikes or {}) do
			panel.spikeWarnings[index] = panel.spikeWarnings[index] or Style.Warning(panel)
			local warning = panel.spikeWarnings[index]
			warning:ClearAllPoints()
			warning:SetPoint("TOPLEFT", 0, -y)
			y = y + warning.Fill(spike.itemID, Planner.PriceSpikeText(spike), Planner.SpikePercentText(spike.price, spike.usual), width) + 10
		end
		local needsHeight = fillNeeds(data, width)
		if needsHeight > 0 then
			panel.needsCard:ClearAllPoints()
			panel.needsCard:SetPoint("TOPLEFT", 0, -y)
			y = y + needsHeight + 10
		end
		-- "<recipe> | Alternatives N" while there are any.
		local optionCount = 0
		for _, option in ipairs(data.options or {}) do
			if not option.isInRoute then optionCount = optionCount + 1 end
		end
		local hasSwitch = not data.isGold and optionCount > 0
		local isAlternatives = hasSwitch and data.isAlternatives
		panel.switch:SetShown(hasSwitch)
		if hasSwitch then
			panel.switch:Set(step.recipe, optionCount, isAlternatives and 2 or 1, captionMeasure)
			panel.switch:ClearAllPoints()
			panel.switch:SetPoint("TOPLEFT", 0, -y)
			panel.onSwitch = data.onToggleAlternatives
			y = y + pillSwitchHeight + 12
		end
		if isAlternatives then
			for _, region in ipairs({ panel.skillBar, panel.buyCard, panel.sellCard, panel.profitLabel, panel.profitValue, countLine }) do region:Hide() end
			panel.onUseOption = data.onUseOption
			panel.onBan = function(recipe) Planner.ShowBlacklistDialog(recipe, function() data.onToggleBlocked(recipe.spellID) end) end
			panel.onToggleOptions = function() data.onToggleOptions(data.key) end
			y = fillAlternatives(data, y, width)
			return y + 6
		end
		hideAlternatives()
		panel.skillBar:SetShown(not data.isGold)
		if not data.isGold then
			panel.skillBar:ClearAllPoints()
			panel.skillBar:SetPoint("TOPLEFT", 0, -y)
			panel.skillBar:Set(step, data.skill, width)
			y = y + 44 + 12
		end
		local money = craftMoney(step.source, step.reagents, data.isGold)
		local buyHeight, spent = fillBuy(data, money, width)
		panel.buyCard:ClearAllPoints()
		panel.buyCard:SetPoint("TOPLEFT", 0, -y)
		y = y + buyHeight + 10
		local sellHeight, earned = fillSell(data, money, width)
		panel.sellCard:ClearAllPoints()
		panel.sellCard:SetPoint("TOPLEFT", 0, -y)
		y = y + sellHeight + 12
		panel.profitLabel:Show()
		panel.profitValue:Show()
		panel.profitLabel:ClearAllPoints()
		panel.profitLabel:SetPoint("TOPLEFT", cardPadding, -y)
		panel.profitValue:SetText(spent and earned and costText(spent - earned) or Style.Colorize("amber", "No price"))
		panel.profitValue:ClearAllPoints()
		panel.profitValue:SetPoint("TOPRIGHT", panel, "TOPLEFT", width - cardPadding, -y)
		return y + moneyLineHeight + 8
	end
	return panel
end


----------------------------------------------------------------------------------------------------
-- The chance a cast catches something in a zone, at your skill with bonuses: 0 below the zone's 100% skill less 95 (no
-- cast there), then from 5% up in a straight line to 100% at its 100% skill. The rule is the original game's, measured
-- by players [Classic, unverified]; nil when the zone's skill is not known.
function Planner.CatchChance(reachSkill, fullSkill)
	if not fullSkill then return nil end
	if reachSkill >= fullSkill then return 1 end
	if reachSkill < fullSkill - 95 then return 0 end
	return (reachSkill - fullSkill + 100) / 100
end

-- A fishing zone's icon: its Explore achievement's, else its main catch's.
function Planner.ZoneIcon(spot)
	local icon = spot.achievementID and GetAchievementInfo and select(10, GetAchievementInfo(spot.achievementID))
	return icon or C_Item.GetItemIconByID(spot.catches[1].itemID)
end

-- The open Fishing step: the title with the zone's map pin, the chance to catch with what makes up your skill, then
-- what bites there or Alternatives. Only the web's numbers: your own catches are in History.
----------------------------------------------------------------------------------------------------
local catchLineHeight = 44
local catchHeads = { "Share of casts", "AH price", "Gold per hour" }
local alternativeHeads = { "Chance to catch", "100% catch from", "Gold per hour" }
local catchCardPadding = 14

-- "100%" green, under it amber, under 50% red; "Can't fish" red at 0; nil: a faint "?".
local function chanceText(chance)
	if not chance then return Style.Colorize("faint", "?") end
	if chance == 0 then return Style.Colorize("redHi", "Can't fish") end
	local text = math.floor(chance * 100 + 0.5) .. "%"
	return Style.Colorize(chance >= 1 and "green" or chance >= 0.5 and "amber" or "redHi", text)
end
Planner.CatchChanceText = chanceText

local function buildSpotPanel(measures, parent)
	local panel = CreateFrame("Frame", nil, parent)
	panel:Hide()
	local measure, captionMeasure = measures.body, measures.caption
	panel.icon = Style.Icon(panel, openIconSize)
	panel.icon:SetPoint("TOPLEFT", 0, -4)
	panel.name = Style.Text(panel, Style.size.body, "text")
	panel.range = Style.Text(panel, Style.size.caption, "textDim")
	panel.pin = CreateFrame("Button", nil, panel)
	panel.pin:SetSize(26, 26)
	panel.pin.fill = Style.Pill(panel.pin, 26, "gold", 0.14)
	Style.Glyph(panel.pin, "pin", 14, "goldHover"):SetPoint("CENTER")
	panel.pin:SetScript("OnEnter", function(self)
		self.fill:SetColor("gold", 0.24)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(panel.pinPlace.name)
		GameTooltip:AddLine("Click: map pin", 1, 1, 1)
		Style.ShowTooltip()
	end)
	panel.pin:SetScript("OnLeave", function(self)
		self.fill:SetColor("gold", 0.14)
		GameTooltip:Hide()
	end)
	panel.pin:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Planner.PinPlace(panel.pinPlace)
	end)
	panel.switch = createPillSwitch(panel, function(index) panel.onSwitch(index == 2) end)
	panel.perHour = Style.Text(panel, Style.size.body, "text", true)
	panel.perHour:SetPoint("TOPRIGHT", -6, 0)
	-- Gold making: Buy, Catches and Profit for the minutes of fishing, the minutes and casts right.
	panel.money = CreateFrame("Frame", nil, panel)
	panel.money.parts = {}
	for index = 1, 3 do
		panel.money.parts[index] = { label = Style.Text(panel.money, Style.size.caption, "textDim"), value = Style.Text(panel.money, Style.size.title, "text", true) }
	end
	panel.money.time = Style.Text(panel.money, Style.size.caption, "textDim")
	panel.money.time:SetPoint("BOTTOMRIGHT", -6, 2)
	panel.titleHover = CreateFrame("Button", nil, panel)
	panel.titleHover:SetPoint("TOPLEFT")
	panel.titleHover:Show()
	-- The title is part of the open row: the row lights up under it as it does under the rest of the step.
	panel.titleHover:SetScript("OnEnter", function(self)
		if panel.host then
			panel.host.highlight:SetShown(true)
			panel.host:LockHighlight()
		end
		if panel.onTitleEnter then panel.onTitleEnter(self, panel.rowData) end
	end)
	panel.titleHover:SetScript("OnLeave", function()
		if panel.host then panel.host:UnlockHighlight() end
		GameTooltip:Hide()
	end)
	panel.titleHover:SetScript("OnClick", function()
		if panel.onTitleClick then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
			panel.onTitleClick(panel.rowData)
		end
	end)
	panel.pin:SetFrameLevel(panel.titleHover:GetFrameLevel() + 2)

	-- Chance to catch and Skill-up (FishingSession.lua), as in a fishing session.
	panel.gauge = Planner.CreateChanceGauge(panel)
	panel.skillUp = Planner.CreateSkillUpBlock(panel)

	panel.heads = {}
	for index = 1, 4 do
		panel.heads[index] = Style.Text(panel, Style.size.caption, "textDim")
		if index > 1 then panel.heads[index]:SetJustifyH("RIGHT") end
	end
	panel.headLine = Style.Hairline(panel, Style.tableLine.head)
	-- How Gold per hour is worked out, on its head.
	panel.perHourHover = CreateFrame("Frame", nil, panel)
	panel.perHourHover:EnableMouse(true)
	Style.SetTooltip(panel.perHourHover, function() return panel.perHourTitle, panel.perHourBody end)
	passToRow(panel.perHourHover, function() return panel.host end)
	panel.shareHover = CreateFrame("Frame", nil, panel)
	panel.shareHover:EnableMouse(true)
	Style.SetTooltip(panel.shareHover, function() return "Share of casts", panel.shareBody end)
	passToRow(panel.shareHover, function() return panel.host end)
	panel.lines = {}
	-- A lure or food icon under a zone's chance: its item's tooltip, a click is the row's.
	local function suggestionIcon(line, index)
		local icon = line.suggestionIcons[index]
		if icon then return icon end
		icon = Style.Icon(line, 20)
		icon:EnableMouse(true)
		icon:SetScript("OnEnter", function(self)
			if line.spot then line.wash:SetColor("white", 0.08) end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			GameTooltip:Show()
		end)
		icon:SetScript("OnLeave", function()
			if line.spot then line.wash:SetColor("white", 0) end
			GameTooltip:Hide()
		end)
		icon:SetScript("OnMouseUp", function(self, button)
			if button == "RightButton" and Planner.SearchItemAtAuction(self.itemID) then return end
			if self:IsMouseOver() then line:Click(button) end
		end)
		line.suggestionIcons[index] = icon
		return icon
	end
	local function lineAt(index)
		local line = panel.lines[index]
		if line then return line end
		line = CreateFrame("Button", nil, panel)
		line:SetHeight(catchLineHeight)
		line.wash = Style.RoundedFill(line, 6)
		line.icon = Style.Icon(line, 28)
		line.icon:SetPoint("LEFT", 6, 0)
		line.name = Style.Wrap(Style.Text(line, Style.size.body), 2)
		line.name:SetPoint("TOPLEFT", 6 + 28 + 10, -8)
		line.sub = Style.Wrap(Style.Text(line, Style.size.caption, "redHi"), 2)
		line.sub:SetPoint("TOPLEFT", line.name, "BOTTOMLEFT", 0, -1)
		line.line = Style.Hairline(line, Style.tableLine.row)
		line.line:SetPoint("BOTTOMLEFT")
		line.line:SetPoint("BOTTOMRIGHT")
		line.cells = {}
		for cellIndex = 1, 3 do
			line.cells[cellIndex] = Style.Text(line, Style.size.body)
			line.cells[cellIndex]:SetJustifyH("RIGHT")
		end
		line.suggestionIcons = {}
		line.withChance = Style.Text(line, Style.size.body)
		-- A container's AH cell, "avg 1.40g": a dotted line under the amount, its hover lists the contents.
		line.average = CreateFrame("Frame", nil, line)
		line.average:EnableMouse(true)
		line.average.dots = {}
		line.average:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.name, 1, 1, 1)
			-- Most worth first; past 12 the rest as one line.
			local items = {}
			for _, item in ipairs(self.container.items) do items[#items + 1] = item end
			table.sort(items, function(first, second) return (first.worth or 0) > (second.worth or 0) end)
			local rows, restCount, restWorth = {}, 0, 0
			for index, item in ipairs(items) do
				if index <= 12 then
					local chance = item.chance >= 1 and math.floor(item.chance + 0.5) or item.chance
					rows[#rows + 1] = { (C_Item.GetItemInfo(item.itemID) or ("Item " .. item.itemID)) .. Style.Colorize("textDim", "  " .. chance .. "%"),
						item.worth and Style.GoldText(item.worth) or Style.Colorize("faint", "No price") }
				else
					restCount, restWorth = restCount + 1, restWorth + (item.worth or 0)
				end
			end
			if restCount > 0 then rows[#rows + 1] = { restCount .. " more", Style.GoldText(restWorth), "textDim" } end
			Style.AddTooltipBlock(rows)
		end)
		line.average:SetScript("OnLeave", function() GameTooltip:Hide() end)
		-- A zone row is the click that picks it; a catch row only shows its item.
		Planner.SearchItemOnRightClick(line)
		line:SetScript("OnClick", function(self)
			if self.spot then
				PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
				panel.onUseSpot(self.spot)
			end
		end)
		line:SetScript("OnEnter", function(self)
			if self.spot then self.wash:SetColor("white", 0.08) end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if self.itemID then
				GameTooltip:SetItemByID(self.itemID)
			elseif self.zoneSpot then
				-- A zone: what bites there.
				GameTooltip:SetText(self.zoneSpot.name)
				local rows = {}
				for _, catch in ipairs(self.zoneSpot.catches) do rows[#rows + 1] = { Planner.ItemName(catch), math.floor(catch.share + 0.5) .. "%" } end
				Style.AddTooltipBlock(rows)
			else
				return
			end
			Style.ShowTooltip()
		end)
		line:SetScript("OnLeave", function(self)
			if self.spot then self.wash:SetColor("white", 0) end
			GameTooltip:Hide()
		end)
		panel.lines[index] = line
		return line
	end

	-- data: { step, needs = { reach, full, chance, parts, suggestions }, catches = { { itemID, name, share, auctionPrice, value } },
	-- alternatives = { { spot, chance, estimate, isYours, why, suggestions } }, isAlternatives, onToggleAlternatives,
	-- onUseSpot, onAddBonus }.
	-- Draws and returns the height.
	function panel.Layout(data, width)
		local step = data.step
		local spot = step.spot
		panel.icon:SetIcon(Planner.ZoneIcon(spot))
		local nameX = openIconSize + 12
		panel.name:SetText(spot.name)
		panel.name:ClearAllPoints()
		panel.name:SetPoint("TOPLEFT", nameX, 0)
		panel.pinPlace = spot.x and { name = spot.area or spot.zone, zone = spot.zone, x = spot.x, y = spot.y } or nil
		panel.pin:SetShown(panel.pinPlace ~= nil)
		panel.pin:ClearAllPoints()
		panel.pin:SetPoint("LEFT", panel.name, "LEFT", textWidth(measure, spot.name) + 8, 0)
		-- Gold making: your own gold per hour there under the name, the zone's gold per hour right, then Buy, Catches and
		-- Profit for the minutes of fishing in place of the chance card.
		local gold = data.gold
		panel.range:SetText(gold and (gold.yoursText or "") or (step.from .. "–" .. step.to))
		panel.range:ClearAllPoints()
		panel.range:SetPoint("TOPLEFT", nameX, -22)
		panel.perHour:SetShown(gold ~= nil)
		panel.perHour:SetText(gold and gold.perHourText or "")
		panel.titleHover:SetSize(width, 40)
		local contentWidth = width - nameX
		local y = 48
		panel.gauge:SetShown(gold == nil)
		panel.skillUp:SetShown(gold == nil and data.skillUp ~= nil)
		panel.money:SetShown(gold ~= nil)
		if gold then
			panel.money:ClearAllPoints()
			panel.money:SetPoint("TOPLEFT", nameX, -y)
			panel.money:SetSize(contentWidth, 44)
			local x = 0
			for index, part in ipairs(panel.money.parts) do
				part.label:SetText(gold.parts[index][1])
				part.value:SetText(gold.parts[index][2])
				part.label:ClearAllPoints()
				part.label:SetPoint("TOPLEFT", x, 0)
				part.value:ClearAllPoints()
				part.value:SetPoint("TOPLEFT", x, -20)
				x = x + math.max(textWidth(captionMeasure, gold.parts[index][1]), textWidth(measure, gold.parts[index][2])) + 28
			end
			panel.money.time:SetText(gold.timeText)
			y = y + 44 + 8
		else
			panel.gauge:ClearAllPoints()
			panel.gauge:SetPoint("TOPLEFT", nameX, -y)
			y = y + panel.gauge.Fill(data.needs, contentWidth, data.onAddBonus) + 10
			if data.skillUp then
				panel.skillUp:ClearAllPoints()
				panel.skillUp:SetPoint("TOPLEFT", nameX, -y)
				y = y + panel.skillUp.Fill(data.skillUp, contentWidth) + 14
			end
		end
		-- "<zone> | Alternatives N" while the range has other zones.
		local hasSwitch = not gold and #data.alternatives > 1
		panel.switch:SetShown(hasSwitch)
		if hasSwitch then
			panel.switch:Set(spot.name, #data.alternatives - 1, data.isAlternatives and 2 or 1, captionMeasure)
			panel.onSwitch = data.onToggleAlternatives
			panel.switch:ClearAllPoints()
			panel.switch:SetPoint("TOPLEFT", nameX, -y)
			y = y + pillSwitchHeight + 10
		end
		-- The table: what bites here, or every zone of this range.
		local isAlternatives = hasSwitch and data.isAlternatives
		local heads = isAlternatives and alternativeHeads or catchHeads
		local lines = {}
		if isAlternatives then
			for _, alternative in ipairs(data.alternatives) do
				-- With a lure or food that would help the zone is not out: they stand under the chance with what they make it.
				local suggestions = alternative.suggestions or {}
				local isOut = alternative.chance == 0 and #suggestions == 0
				local zoneSkill = alternative.spot.skill
				lines[#lines + 1] = { icon = Planner.ZoneIcon(alternative.spot), name = alternative.spot.name, sub = alternative.why,
					cells = { chanceText(alternative.chance),
						zoneSkill and (isOut and Style.Colorize("redHi", tostring(zoneSkill)) or tostring(zoneSkill)) or Style.Colorize("faint", "?"),
						alternative.estimate and (isOut and Style.Colorize("textDim", Style.GoldText(alternative.estimate)) or Style.GoldText(alternative.estimate))
							or Style.Colorize("amber", "No price") },
					spot = not alternative.isYours and alternative.spot or nil, isYours = alternative.isYours, isRed = isOut or alternative.why ~= nil,
					zoneSpot = alternative.spot, suggestions = suggestions }
			end
		else
			for _, catch in ipairs(data.catches) do
				lines[#lines + 1] = { icon = C_Item.GetItemIconByID(catch.itemID), name = Planner.ItemName(catch), itemID = catch.itemID,
					container = catch.container and catch.value and catch.container or nil,
					cells = { math.floor(catch.share + 0.5) .. "%",
						catch.container and catch.value and (Style.Colorize("textDim", "avg ") .. Style.GoldText(catch.value))
						or catch.auctionPrice and Style.GoldText(catch.auctionPrice) or Style.Colorize("faint", "–"),
						catch.value and Style.GoldText(catch.value * catch.share / 100 * (data.pace or 240) * (data.needs.chance or 1))
							or Style.Colorize("faint", "–") } }
			end
		end
		local cellWidths = {}
		for index, head in ipairs(heads) do
			cellWidths[index] = textWidth(captionMeasure, head)
			for _, line in ipairs(lines) do
				cellWidths[index] = math.max(cellWidths[index], textWidth(measure, line.cells[index]))
				local suggestions = index == 1 and line.suggestions or {}
				if #suggestions > 0 then
					cellWidths[1] = math.max(cellWidths[1], #suggestions * 24 + 4 + textWidth(measure, chanceText(suggestions[#suggestions].chance)))
				end
			end
		end
		local function cellRight(index)
			local right = width - 6
			for later = #heads, index + 1, -1 do right = right - cellWidths[later] - 24 end
			return right
		end
		panel.heads[1]:SetText(isAlternatives and "Zone" or "Catch")
		panel.heads[1]:ClearAllPoints()
		panel.heads[1]:SetPoint("TOPLEFT", nameX + 6, -(y + 8))
		for index = 1, 3 do
			local head = panel.heads[index + 1]
			head:SetText(heads[index])
			head:ClearAllPoints()
			head:SetPoint("TOPRIGHT", panel, "TOPLEFT", cellRight(index), -(y + 8))
		end
		panel.perHourHover:ClearAllPoints()
		panel.perHourHover:SetPoint("TOPRIGHT", panel, "TOPLEFT", cellRight(3), -(y + 6))
		panel.perHourHover:SetSize(cellWidths[3], 20)
		panel.shareHover:SetShown(not isAlternatives)
		panel.shareHover:ClearAllPoints()
		panel.shareHover:SetPoint("TOPRIGHT", panel, "TOPLEFT", cellRight(1), -(y + 6))
		panel.shareHover:SetSize(cellWidths[1], 20)
		-- Where the shares come from (spotsWithShares).
		if FikaPlannerDB.fishingIncludeSchools then
			panel.shareBody = "From Wowhead Forever, school catches too."
		elseif spot.ownCasts then
			panel.shareBody = "Open water, your " .. spot.ownCasts .. " casts here."
		else
			panel.shareBody = "Open water, from Wowhead Forever." .. (spot.schoolOnly and ("\nLeft out, schools only: " .. table.concat(spot.schoolOnly, ", ") .. ".") or "")
				.. "\nYour own shares once you have " .. Planner.ownSharesMinimumCasts .. " open water casts here."
		end
		panel.perHourTitle = "Gold per cast × " .. math.floor((data.pace or 240) + 0.5) .. " casts an hour"
		panel.perHourBody = data.isPaceOwn and "Your own pace over all your catches, times your chance to catch."
			or "One cast in 15 s, times your chance to catch. Your own pace is in History."
		y = y + 30
		panel.headLine:ClearAllPoints()
		panel.headLine:SetPoint("TOPLEFT", nameX, -y)
		panel.headLine:SetPoint("TOPRIGHT", panel, "TOPLEFT", width, -y)
		for index, lineData in ipairs(lines) do
			local line = lineAt(index)
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", nameX, -y)
			line:SetWidth(contentWidth)
			line.icon:SetIcon(lineData.icon)
			line.name:SetText(lineData.name)
			Style.SetTextColor(line.name, lineData.isYours and "gold" or lineData.isRed and "redHi" or "text")
			local nameWidth = cellRight(1) - nameX - cellWidths[1] - 24 - 44
			line.name:SetWidth(nameWidth)
			line.sub:SetWidth(nameWidth)
			line.sub:SetText(lineData.sub or "")
			line.sub:SetShown(lineData.sub ~= nil)
			local textHeight = 20 * lineCount(measure, lineData.name, nameWidth) + (lineData.sub and 20 * lineCount(captionMeasure, lineData.sub, nameWidth) or 0)
			local suggestions = lineData.suggestions or {}
			local lineHeight = math.max(#suggestions > 0 and 60 or catchLineHeight, textHeight + 16)
			line:SetHeight(lineHeight)
			line.name:ClearAllPoints()
			line.name:SetPoint("TOPLEFT", 44, -(lineHeight - textHeight) / 2)
			line.wash:SetColor("white", lineData.isYours and 0.06 or 0)
			line.itemID, line.spot, line.zoneSpot = lineData.itemID, lineData.spot, lineData.zoneSpot
			for cellIndex, cell in ipairs(line.cells) do
				cell:SetText(lineData.cells[cellIndex])
				cell:SetWidth(cellWidths[cellIndex])
				cell:ClearAllPoints()
				cell:SetPoint("RIGHT", line, "LEFT", cellRight(cellIndex) - nameX, cellIndex == 1 and #suggestions > 0 and 12 or 0)
			end
			-- Under the chance: the lure and food that would help, and the chance with them.
			line.withChance:SetShown(#suggestions > 0)
			if #suggestions > 0 then
				line.withChance:SetText(chanceText(suggestions[#suggestions].chance))
				line.withChance:ClearAllPoints()
				line.withChance:SetPoint("RIGHT", line, "LEFT", cellRight(1) - nameX, -12)
			end
			for suggestionIndex, suggestion in ipairs(suggestions) do
				local icon = suggestionIcon(line, suggestionIndex)
				icon.itemID = suggestion.bonus.itemID
				icon:SetIcon(C_Item.GetItemIconByID(suggestion.bonus.itemID))
				icon:ClearAllPoints()
				icon:SetPoint("RIGHT", line.withChance, "LEFT", -(4 + (#suggestions - suggestionIndex) * 24), 0)
				icon:Show()
			end
			for suggestionIndex = #suggestions + 1, #line.suggestionIcons do line.suggestionIcons[suggestionIndex]:Hide() end
			-- A container's average: hover over its cell, dots under the amount.
			local average = line.average
			average:SetShown(lineData.container ~= nil)
			if lineData.container then
				average.container, average.name = lineData.container, lineData.name
				average:ClearAllPoints()
				average:SetPoint("RIGHT", line, "LEFT", cellRight(2) - nameX, 0)
				average:SetSize(cellWidths[2], 20)
				local amountWidth = textWidth(measure, Style.GoldText(lineData.container.average))
				local dotCount = math.max(1, math.floor(amountWidth / 4))
				for index = 1, dotCount do
					local dot = average.dots[index] or Style.Fill(average, "ARTWORK", "textDim", 0.6)
					average.dots[index] = dot
					dot:ClearAllPoints()
					dot:SetPoint("BOTTOMRIGHT", -(index - 1) * 4, 1)
					dot:SetSize(2, 1)
					dot:Show()
				end
				for index = dotCount + 1, #average.dots do average.dots[index]:Hide() end
			end
			line.line:SetShown(index < #lines)
			line:Show()
			y = y + lineHeight
		end
		for index = #lines + 1, #panel.lines do panel.lines[index]:Hide() end
		panel.onUseSpot = data.onUseSpot
		return y + 4
	end
	return panel
end


----------------------------------------------------------------------------------------------------
-- The tab
----------------------------------------------------------------------------------------------------
-- "Skill 150–225 · 90 crafts", "Skill 150–225 and 270–300 · 127 crafts".
local function rangeText(steps, skill)
	if #steps == 0 then return nil end
	local ranges, crafts = {}, 0
	for _, step in ipairs(steps) do
		crafts = crafts + Planner.CraftsLeft(step, skill)
		local last = ranges[#ranges]
		if last and last.to == step.from then last.to = step.to else ranges[#ranges + 1] = { from = step.from, to = step.to } end
	end
	local parts = {}
	for _, range in ipairs(ranges) do parts[#parts + 1] = range.from .. "–" .. range.to end
	return "Skill " .. table.concat(parts, " and ") .. " · " .. crafts .. (crafts == 1 and " craft" or " crafts")
end

-- The Skill up list's title tooltip, with the spare crafts it buys for (Planner.SpareCrafts) when there are any.
local function shoppingTooltip(steps, skill, spareChance)
	local text = "The reagents and patterns to the goal, less what your bags, bank and mail hold."
	local spare = 0
	for _, step in ipairs(steps) do
		if Planner.CraftsLeft(step, skill) > 0 then spare = spare + Planner.SpareCrafts(step, skill, spareChance) end
	end
	if spare == 0 then return text end
	return text .. "\n\nAlso reagents for " .. spare .. (spare == 1 and " spare craft" or " spare crafts")
		.. ", in case skill-ups come slow."
end

local function rankMeta(rank, trainer, gate)
	if gate.state == "trained" then return "Trained", "green", "check" end
	if gate.state == "ready" then return rank.quest or rank.learnBy and rank.items[1].name or trainer.name, "green", "check" end
	if gate.level then return "needs level " .. gate.level, "amber", "lock" end
	return "needs skill " .. gate.skill, "amber", "lock"
end

-- The AH items of a shopping list, and the reagents of the path Switch to better path offers: their real listings
-- (Planner.CheckListings). A vendor item of the list when AH has a price for
-- it, since the button buys it there; one of the better path only when AH looks close to its price or cheaper.
local function checkListings(shoppingRows, bestSteps)
	if not Planner.isAuctionHouseOpen then return end
	local itemIDs, isAdded = {}, {}
	local function add(itemID, vendorPrice)
		local lowest = vendorPrice and Planner.ItemAuctionPrice(itemID)
		if isAdded[itemID] or vendorPrice and not (lowest and lowest < 2 * vendorPrice) then return end
		itemIDs[#itemIDs + 1], isAdded[itemID] = itemID, true
	end
	for _, row in ipairs(shoppingRows) do
		if row.itemID and not row.itemKey and row.buy > 0 and (row.auctionPrice or not row.vendorPrice) then add(row.itemID) end
	end
	for _, step in ipairs(bestSteps or {}) do
		for _, reagent in ipairs(step.reagents or {}) do
			add(reagent.itemID, reagent.vendor and (Planner.VendorPrice(reagent.itemID) or reagent.vendorPrice) or nil)
		end
	end
	Planner.CheckListings(itemIDs)
end

function Planner.BuildProfessionsTab(panel)
	local measures = {}
	for name, spec in pairs({ body = { Style.size.body }, bodySemibold = { Style.size.body, true }, caption = { Style.size.caption },
		title = { Style.size.title, true }, heading = { Style.size.heading, true } }) do
		measures[name] = Style.Text(panel, spec[1], "text", spec[2])
		measures[name]:Hide()
	end

	-- The profession cards and the "+" card.
	local switch = CreateFrame("Frame", nil, panel)
	switch:SetPoint("TOPLEFT")
	switch:SetPoint("TOPRIGHT")
	switch:SetHeight(cardMinHeight)
	local cards = {}
	-- Two columns: the route with the open step inside it, and the shopping list. History shows its picked row in
	-- place of the shopping list.
	local routeCard, historyCard, shoppingCard = Style.Card(panel), Style.Card(panel), Style.Card(panel)
	routeCard:SetPoint("TOPLEFT", switch, "BOTTOMLEFT", 0, -gap)
	routeCard:SetPoint("BOTTOMLEFT")
	for _, rightCard in ipairs({ historyCard, shoppingCard }) do
		rightCard:SetPoint("TOPLEFT", routeCard, "TOPRIGHT", gap, 0)
		rightCard:SetPoint("BOTTOMRIGHT")
	end
	historyCard:Hide()
	-- Built on first use: a live fishing session's panel on top of the bonus card and shopping list, and a picked
	-- session's in History's place.
	local livePanel, pastPanel, pastArea, fishingCast
	local historyMessage = Style.Text(historyCard, Style.size.body, "textDim")
	historyMessage:SetPoint("TOPLEFT", 16, -16)
	local current
	-- The tab's refresh (set at the end), for the craft notice.
	local refreshTab
	local actions = {}
	local openPanel = buildOpenPanel(actions, measures, routeCard)
	local spotPanel = buildSpotPanel(measures, routeCard)
	local route = buildRouteColumn(routeCard, actions, measures, openPanel, spotPanel)
	-- The open step's view: its recipe or Alternatives, per step key until the window closes. Fishing shows its zones
	-- unless you switched to the picked zone's catches.
	local alternativesShown, catchesShown = {}, {}
	local historyDetail
	local shopping = Planner.BuildShoppingColumn(shoppingCard, actions, measures)
	-- Crafts start only here: the Gear and Consumables footers have no craft bar.
	shopping.footer.craftBar = Planner.CreateCraftBar(shopping.footer.button)
	local planButton = createPlusCard(switch, function(menu)
		planMenu(menu, function(plannedName)
			if plannedName then actions.SelectProfession(plannedName) else Planner.RefreshWindow() end
		end)
	end)
	Style.SetTooltip(planButton, function() return "Plan another profession" end)

	-- state: the bar state to act on, the primary one when nil.
	function actions.ActionClick(state)
		state = state or (current and current.barState)
		if not state or not state.isEnabled then return end
		if state.mode == "craft" then
			-- Your planned crafts were done: plan the crafts for the points left first, so the step's count stays right.
			if state.addCount then Planner.AddStepCrafts(current.routePlan, current.currentStep, current.skill, state.addCount) end
			Planner.CraftStep(state.craftStep or current.currentStep, state.craftCount, current.routePlan and current.route.skillLine, state.craftSpellID, state.skillCap)
		elseif state.mode == "train" then Planner.TrainServices(state.services)
		elseif state.mode == "vendor" then Planner.BuyFromMerchant(state.offers)
		elseif state.mode == "ah" then Planner.StartPurchase(state.purchase)
		elseif state.mode == "sell" then Planner.StartPost(state.post)
		elseif state.mode == "open" then
			-- From the craft notice "Plan for" can have another character: the mini beside your window is for you.
			Planner.PlanForThisCharacter()
			C_TradeSkillUI.OpenTradeSkill(state.skillLine)
		elseif state.mode == "add" then Planner.AddStepCrafts(current.routePlan, current.currentStep, current.skill, state.addCount) end
		Planner.RequestRefresh()
	end
	-- The craft notice's view of the tab: the current step, the skill and the button's state, on Skill up only, or that
	-- the profession is at 300. The notice calls it inside Planner.ForProfession, which reads the state first.
	-- isWholeState: the mini planner's view: the tab's whole state for the same "Plan for", or nil without a path.
	function Planner.ProfessionsNextAction(isWholeState)
		if isWholeState then
			if not panel:IsVisible() then pcall(refreshTab, Planner.ResolvePlan(), true) end
			return current
		end
		-- Fishing has no crafts for the notice.
		if current and current.isGathering then return nil end
		if current and current.isMaxed then return { skill = current.skill, isMaxed = true } end
		if not (current and current.routePlan) then return nil end
		return { step = current.currentStep, skill = current.skill, maxSkill = current.profession.max, barState = current.barState,
			isGoalCleared = current.isGoalCleared }
	end
	-- The craft notice reads and clicks for the crafting profession of the logged-in character, also while the tab shows
	-- another profession or "Plan for" has another character. The tab's own state is read again after.
	function Planner.ForProfession(professionName, action)
		local windowState = Planner.WindowState()
		local shownName = windowState.professionName
		if Planner.IsPlanForThisCharacter() and (not professionName or professionName == shownName) then
			if not panel:IsVisible() then pcall(refreshTab, Planner.ResolvePlan(), true) end
			return action()
		end
		windowState.professionName = professionName or shownName
		pcall(refreshTab, Planner.ResolvePlan(true), true)
		local result = action()
		windowState.professionName = shownName
		pcall(refreshTab, Planner.ResolvePlan(), true)
		return result
	end
	-- The tab shows that profession's action button (or the craft bar in its place).
	function Planner.IsProfessionsButtonShown(professionName)
		local footer = shopping.footer
		return panel:IsVisible() and Planner.WindowState().professionName == professionName
			and (footer.button:IsVisible() or footer.secondButton:IsVisible() or footer.craftBar:IsVisible())
	end
	-- The craft notice's button does what the tab's button does.
	function actions.SecondClick()
		local second = current and current.barState and current.barState.second
		if second then actions.ActionClick(second) end
	end
	-- state: the footer's held AH target (Planner.HoldBuyTarget), nil for the state now.
	function Planner.ProfessionsActionClick(isSecond, state)
		if isSecond then actions.SecondClick() else actions.ActionClick(state) end
	end
	-- A Poisons row's count is the Consumables plan's (Planner.SetCarryCount), so both tabs show the same need.
	function actions.SetPoisonCount(data, count)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		local plan = Planner.ResolvePlan()
		count = math.max(0, count)
		if data.carryRow then
			Planner.SetCarryCount(plan.classFile, data.carryRow.countKey, count, data.carryRow.defaultNeed, plan.characterGUID)
		elseif count > 0 then
			-- A poison not carried: bring back its removed Consumables row, else add it there.
			local removedRow = data.removedRow
			Planner.AddCarryItem(plan.classFile, { itemID = data.recipe.itemID, name = data.recipe.name, count = count, addedLevel = plan.level,
				removedKey = removedRow and removedRow.countKey, defaultCount = removedRow and removedRow.defaultNeed }, plan.characterGUID)
		end
		Planner.RefreshWindow()
		Planner.RequestRefillCheck()
		Planner.CheckCheapAtAuction()
	end
	function actions.TogglePoisonLowerRanks()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		local state = Planner.WindowState()
		state.isPoisonLowerRanksOpen = not state.isPoisonLowerRanksOpen
		Planner.RefreshWindow()
	end
	-- The game's item tooltip, then what one craft takes (the reagents the shopping list buys for).
	function actions.ShowPoisonTooltip(button, data)
		GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(data.recipe.itemID)
		GameTooltip:AddLine(" ")
		local dim, text = Style.color.textDim, Style.color.text
		local reagents = data.reagents
		if data.isUntrained then
			GameTooltip:AddLine("Learn it at a rogue trainer", Style.color.amber[1], Style.color.amber[2], Style.color.amber[3], true)
		elseif #reagents == 0 then
			GameTooltip:AddLine("No reagents with Reagent Economy", dim[1], dim[2], dim[3], true)
		else
			GameTooltip:AddLine("Each craft", dim[1], dim[2], dim[3])
			for _, reagent in ipairs(reagents) do
				local icon = C_Item.GetItemIconByID(reagent.itemID)
				GameTooltip:AddLine((icon and ("|T" .. icon .. ":0|t ") or "") .. reagent.count .. " " .. (C_Item.GetItemInfo(reagent.itemID) or reagent.name),
					text[1], text[2], text[3])
			end
		end
		Style.ShowTooltip()
	end
	function actions.SelectProfession(professionName)
		Planner.WindowState().professionName = professionName
		Planner.RefreshWindow()
	end
	-- A click on the open step's title closes it: no step open until the next click on one.
	function actions.CloseStep(data)
		if data.kind == "gold" or data.isGoldZone then return end
		Planner.WindowState().stepByRoute[current.route.name] = "none"
		Planner.RefreshWindow()
	end
	function actions.OpenStep(data)
		local windowState = Planner.WindowState()
		local key = Planner.StepKey(data.step)
		windowState.stepByRoute[current.route.name] = key
		-- With the profession window open on this profession, the click also selects the recipe there.
		local step = data.step
		if current.isOwnPlan and step.isKnown and Planner.OpenProfessionSkillLine() == current.route.skillLine
			and not Planner.RankNeededForStep(current.route, step, current.profession) then
			local crafts = Planner.CraftCount(step, current.skill, nil, current.profession.max)
			if crafts > 0 then selectRecipeInProfessionWindow(step.spellID, crafts) end
		end
		Planner.RefreshWindow()
	end

	-- Your own end for a step: the path keeps it, the steps after it follow.
	function actions.SetStepEnd(step, to)
		Planner.SetStepEnd(current.routePlan, current.steps, step, to)
		Planner.RefreshWindow()
	end

	-- Swap: the recipe takes that range in your path, the rest is planned again around it, and it stays open. A swap
	-- it covers is replaced.
	function actions.SwapOption(openStep, option)
		local routePlan = current.routePlan
		local first, last = option.run[1], option.run[#option.run]
		-- The step before can be the same recipe, one step with the option's run: the swap starts at the open step.
		local swapFrom = math.max(first.from, openStep.from)
		local swaps = {}
		for _, swap in ipairs(routePlan.swaps or {}) do
			if swap.to <= swapFrom or swap.from >= last.to then swaps[#swaps + 1] = swap end
		end
		swaps[#swaps + 1] = { spellID = first.spellID, makesKey = first.makesKey, from = swapFrom, to = last.to, replacedSpellID = openStep.spellID,
			replacedMakesKey = openStep.makesKey, replacedFrom = openStep.from, replacedTo = openStep.to }
		Planner.SavePath(routePlan, option.steps)
		routePlan.swaps = swaps
		-- The new step stays open as it was: Alternatives and Show more too.
		local oldKey, newKey = Planner.StepKey(openStep), Planner.StepKey(first)
		alternativesShown[newKey], allOptionsShown[newKey] = alternativesShown[oldKey], allOptionsShown[oldKey]
		Planner.WindowState().stepByRoute[current.route.name] = newKey
		Planner.RefreshWindow()
	end
	-- Undo in the Swaps menu: the recipe it replaced is back on that step's range; the rest of your path stays.
	function actions.UndoSwap(swapToUndo)
		local routePlan = current.routePlan
		local swaps = {}
		for _, swap in ipairs(routePlan.swaps or {}) do
			if swap ~= swapToUndo then swaps[#swaps + 1] = swap end
		end
		routePlan.swaps = #swaps > 0 and swaps or nil
		Planner.PutPathStep(routePlan, { spellID = swapToUndo.replacedSpellID, makesKey = swapToUndo.replacedMakesKey,
			from = swapToUndo.replacedFrom or swapToUndo.from, to = swapToUndo.replacedTo or swapToUndo.to })
		Planner.RefreshWindow()
	end

	-- Minutes of fishing to buy lures and food for; the expected count clears your own.
	function actions.SetFishingMinutes(value)
		current.routePlan.fishingMinutes = value ~= current.expectedMinutes and value or nil
		current.routePlan.fishingMinutesFor = current.fishingMinutesFor
		Planner.RefreshWindow()
	end

	function actions.SelectView(view)
		Planner.WindowState().professionViews[current.profession.name] = view
		Planner.RefreshWindow()
	end
	-- Done rows: a folded rank (or your crafts for gold) opens and closes; a done recipe opens under its row.
	function actions.ToggleDoneSection(sectionKey)
		local windowState = Planner.WindowState()
		windowState.doneSections = windowState.doneSections or {}
		local expanded = windowState.doneSections[current.route.name] or {}
		windowState.doneSections[current.route.name] = expanded
		expanded[sectionKey] = not expanded[sectionKey] or nil
		Planner.RefreshWindow()
	end
	function actions.ToggleDone(key)
		local windowState = Planner.WindowState()
		windowState.doneOpen = windowState.doneOpen or {}
		windowState.doneOpen[current.route.name] = windowState.doneOpen[current.route.name] ~= key and key or nil
		Planner.RefreshWindow()
	end
	-- History: a section opens (and closes the open one) or closes, any other row is picked.
	function actions.HistoryRowClick(data)
		local windowState = Planner.WindowState()
		if data.kind == "section" then
			windowState.historyOpenRanks = windowState.historyOpenRanks or {}
			windowState.historyOpenRanks[current.route.name] = not data.isOpen and data.sectionKey or false
		elseif data.kind == "item" then
			windowState.historyPicks = windowState.historyPicks or {}
			windowState.historyPicks[current.route.name] = data.key
		else
			return
		end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Planner.RefreshWindow()
	end
	-- A recipe's spell id, or in Fishing a spot name; nil closes the open recipe.
	function actions.PickGoldRecipe(pick)
		Planner.WindowState().goldRecipeByRoute[current.route.name] = pick
		Planner.RefreshWindow()
	end
	function actions.SetGoldCrafts(value)
		Planner.WindowState().goldCraftsByRoute[current.route.name] = value
		Planner.RefreshWindow()
	end

	function actions.UseBestPath(isFollow)
		Planner.SavePath(current.routePlan, current.bestSteps)
		Planner.RefreshWindow()
	end
	-- A speed button: its path becomes yours.
	function actions.PickSpeed(speedKey)
		speedPaths.Pick(current.routePlan, speedKey, current.steps, current.isYoursKept, current.pathOwner)
		Planner.RefreshWindow()
	end
	function actions.SetGoal(goal)
		local routePlan = current.routePlan
		local routeEnd = current.route.steps[#current.route.steps].to
		local newGoal = goal and goal < routeEnd and goal or nil
		-- 0 is a cleared goal: it stays cleared when your skill goes up.
		if newGoal and newGoal <= current.skill then newGoal = 0 end
		if newGoal == routePlan.goal then return end
		routePlan.goal = newGoal
		Planner.RefreshWindow()
		Planner.RefreshSmallCraftNotice()
		-- The reagents your bags keep for the path change with it.
		Planner.RequestRefresh("marks")
	end


	function actions.ToggleBlocked(spellID)
		Planner.ToggleBlockedRecipe(spellID)
		Planner.RefreshWindow()
	end

	-- Fishing: another spot for a range, kept per range.
	-- A click on the picked one picks none (0); in Gear the pick is per slot.
	function actions.PickBonus(bonus, isPicked)
		local saved = current.routePlan.bonusPicks or {}
		current.routePlan.bonusPicks = saved
		saved[bonus.kind] = isPicked and 0 or bonus.itemID
		Planner.RefreshWindow()
	end

	-- Buy a lure or food the zone does not need all the same (kept per planned character and route).
	function actions.BuyAnyway(kind, isOn)
		current.routePlan.buyAnyway = current.routePlan.buyAnyway or {}
		current.routePlan.buyAnyway[kind] = isOn or nil
		Planner.RefreshWindow()
	end

	function actions.UseSpot(step, spot)
		current.routePlan.spotPicks[step.from] = spot.name
		Planner.RefreshWindow()
	end

	function actions.ShowAlternatives(stepKey, isShown)
		alternativesShown[stepKey] = isShown or nil
		Planner.RefreshWindow()
	end

	function actions.ToggleOptions(stepKey)
		allOptionsShown[stepKey] = not allOptionsShown[stepKey] or nil
		Planner.RefreshWindow()
	end

	-- The cards side by side, each as wide as its text, and the "+" card after the last one. When they do not fit,
	-- each gets an equal share at most.
	local function refreshCards(plan, selectedName, bodyWidth)
		local count = #plan.professions
		local widths, total = {}, plusCardWidth + count * gap
		for index, profession in ipairs(plan.professions) do
			widths[index] = professionCardWidth(profession, measures)
			total = total + widths[index]
		end
		if total > bodyWidth then
			local share = math.floor((bodyWidth - plusCardWidth - count * gap) / math.max(1, count))
			for index = 1, count do widths[index] = math.min(widths[index], share) end
		end
		local height, x = cardMinHeight, 0
		for index, profession in ipairs(plan.professions) do
			local professionCard = cards[index]
			if not professionCard then
				professionCard = createProfessionCard(switch, function(clicked) actions.SelectProfession(clicked.name) end)
				cards[index] = professionCard
			end
			professionCard:ClearAllPoints()
			professionCard:SetPoint("TOPLEFT", x, 0)
			height = math.max(height, fillProfessionCard(professionCard, profession, plan.level, profession.name == selectedName, widths[index], measures,
				plan.character == nil))
			x = x + widths[index] + gap
		end
		for index = count + 1, #cards do cards[index]:Hide() end
		for index = 1, count do cards[index]:SetHeight(height) end
		planButton:ClearAllPoints()
		planButton:SetPoint("TOPLEFT", x, 0)
		planButton:SetHeight(height)
		planButton:Dash(plusCardWidth, height)
		switch:SetHeight(height)
	end

	-- The route (left) and the shopping list, or History's picked row (right).
	local function setColumnWidths(bodyWidth, isHistory, isStateOnly)
		if not isStateOnly then
			historyCard:SetShown(isHistory)
			shoppingCard:SetShown(not isHistory)
		end
		local available = bodyWidth - gap
		local leftWidth = math.floor(available * (isHistory and historyLeftShare or leftShare))
		routeCard:SetWidth(leftWidth)
		return leftWidth, available - leftWidth
	end

	local function showWithoutRoute(text)
		route.ShowMessage(text)
		shoppingCard:Hide()
		historyCard:Hide()
		routeCard:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT")
	end

	-- The shopping list: the total to buy, the groups, and the footer button. emptyTitle: the title when nothing is
	-- listed at all ("Nothing to buy").
	-- listKey: which list this is (the view and route), so each keeps its own order at AH.
	local function refreshShopping(ownership, shoppingRows, barState, rightWidth, emptyTitle, titleTooltipTitle, titleTooltip, crafts, onCraftLimit,
		isOwnPlan, listKey)
		shopping.ShowRows(shoppingRows, barState, { stock = ownership, cardWidth = rightWidth, isOwnPlan = isOwnPlan, emptyTitle = emptyTitle,
			titleTooltipTitle = titleTooltipTitle, titleTooltip = titleTooltip, crafts = crafts, onCraftLimit = onCraftLimit, listKey = listKey })
	end

	-- At the AH with the crafts in the bags: post them (the Consumables post dialog). Nil when the AH has no price.
	local function sellState(recipe, isOwnPlan)
		if not (isOwnPlan and Planner.isAuctionHouseOpen and recipe.itemID) then return nil end
		-- What you marked Keep is never for sale. You make these for gold, so of a consumable you use only what you carry
		-- stays, and of a random-suffix piece your gear plan keeps one.
		local reason = Planner.KeepReason(recipe.itemID)
		if reason and reason.isOwn then return nil end
		local carryRow = reason and reason.kind == "use" and Planner.CarryRowOf(recipe.itemID)
		-- What the Professions and gear plans keep stays in the bags too. Soulbound copies cannot be posted, so they stay first.
		local kept = Planner.KeptCounts()[recipe.itemID] or 0
		if carryRow then kept = kept + carryRow.need elseif reason then kept = math.max(kept, 1) end
		local count = math.max(0, (Planner.CountBagItems()[recipe.itemID] or 0) - math.max(Planner.CountBoundBagItems()[recipe.itemID] or 0, kept))
		local auctionPrice = count > 0 and Planner.SellPrice(recipe.itemID)
		if not auctionPrice then return nil end
		local vendorSell = select(11, C_Item.GetItemInfo(recipe.itemID)) or 0
		local unitPrice = math.max(auctionPrice, vendorSell)
		local blocker = Planner.PostBlocker()
		return { mode = "sell", label = "Sell " .. count .. " " .. recipe.name, shortLabel = "Sell " .. count,
			price = unitPrice * count * (1 - Planner.auctionCut), isEnabled = blocker == nil, blocker = blocker,
			post = { itemID = recipe.itemID, name = recipe.name, count = count, unitPrice = unitPrice } }
	end

	-- History of the planned character (else yours): the boxes for every craft, Gold making and each rank with one
	-- open (by default the last rank with rows), and the picked row on the right.
	local function refreshHistory(plan, profession, routeData, widths, isMaxed)
		local windowState = Planner.WindowState()
		local history = Planner.CraftHistory(plan.characterGUID or UnitGUID("player"), profession.routeKey)
		local sections = {}
		if #history.forGold.rows > 0 then sections[1] = { key = "gold", title = "Gold making", data = history.forGold } end
		for rankIndex, rank in ipairs(routeData.ranks) do
			local section = history.ranks[rankIndex]
			if section then
				local from = rankIndex == 1 and 1 or routeData.ranks[rankIndex - 1].maxSkill
				sections[#sections + 1] = { key = rankIndex, title = rank.name, data = section,
					rangeText = historyRange(from, math.max(from, math.min(rank.maxSkill, profession.rank))) }
			end
		end
		local openKey = windowState.historyOpenRanks and windowState.historyOpenRanks[routeData.name]
		local isOpenSaved = openKey == false
		for _, section in ipairs(sections) do
			if section.key == openKey then isOpenSaved = true end
		end
		if not isOpenSaved then openKey = sections[#sections] and sections[#sections].key end
		local pickedKey = windowState.historyPicks and windowState.historyPicks[routeData.name]
		local rows, picked, firstOpen, firstAny = { { kind = "header", key = "header" } }, nil, nil, nil
		for _, section in ipairs(sections) do
			local isOpen = section.key == openKey
			rows[#rows + 1] = { kind = "section", key = "section:" .. section.key, sectionKey = section.key, title = section.title, rangeText = section.rangeText,
				isOpen = isOpen, counts = section.data.crafts > 0 and section.data or nil, profitText = costText(section.data.spent - section.data.madeBack) }
			for _, row in ipairs(section.data.rows) do
				local name, icon = historyRowLook(row, routeData)
				local subText = row.kind ~= "recipe" and (learnedSourceLabels[row.source] .. " · " .. date("%b %d", row.at))
					or row.isForGold and "" or historyRange(row.from, row.to)
				local item = { kind = "item", key = section.key .. ":" .. row.kind .. ":" .. (row.recipe and (row.recipe.spellID or row.recipe.itemID) or row.itemID
					or row.rankIndex) .. ":" .. (row.at or ""),
					row = row, name = name, icon = icon, subText = subText, counts = row.kind == "recipe" and row or nil,
					profitText = costText(row.spent - (row.madeBack or 0)) }
				if isOpen then rows[#rows + 1] = item end
				if item.key == pickedKey then picked = item end
				firstOpen = firstOpen or (isOpen and item) or nil
				firstAny = firstAny or item
			end
		end
		picked = picked or firstOpen or firstAny
		if picked then picked.isPicked = true end
		-- Unsold crafts: posted ones at AH, the rest in bags, at today's prices.
		local afterSale, unsoldByRow = 0, {}
		for _, section in ipairs(sections) do
			for _, row in ipairs(section.data.rows) do
				local places, rowAfterSale = unsoldPlaces(row)
				unsoldByRow[row], afterSale = places, afterSale + rowAfterSale
			end
		end
		local profit = history.madeBack - history.spent
		local boxes = {
			{ value = Style.GoldText(history.spent), tooltip = history.depositsLost > 0 and ("Includes " .. Style.GoldText(history.depositsLost) .. " lost deposits") or nil },
			{ value = Style.GoldText(history.madeBack) },
			{ value = costText(-profit), tooltip = afterSale > 0 and ("If unsold sell at AH today: " .. costText(-(profit + afterSale))) or nil },
			{ value = history.held > 0 and Style.Colorize("amber", tostring(history.held)) or Style.Colorize("faint", "–"),
				isCheck = history.held == 0 and history.crafts > 0 },
		}
		route.ShowHistory(boxes, rows, { isMaxed = isMaxed, isGathering = routeData.isGathering }, widths[1])
		historyMessage:SetShown(picked == nil)
		if picked then
			historyDetail = historyDetail or buildHistoryDetail(historyCard, measures)
			historyDetail.Fill(picked.row, routeData, widths[2] - 32, unsoldByRow[picked.row] or {})
		else
			historyMessage:SetText(routeData.isGathering and "Nothing caught yet" or "Nothing crafted yet")
		end
	end

	-- Make gold: every recipe by profit per craft (left, the picked one open in its row) and the shopping list for its
	-- crafts. History at 300 draws here, with no shopping list.
	-- The current step whose plan was last offered to the craft history (Planner.NoteStepPlan).
	local notedPlanKey
	-- Whose crafts the done rows show: your own or the planned character's, never a class plan's.
	local function doneHistory(plan, profession)
		local guid = plan.characterGUID or (plan.classFile == plan.shownClass and UnitGUID("player")) or nil
		return guid and Planner.CraftHistory(guid, profession.routeKey)
	end
	local function isDoneSectionExpanded(routeName, sectionKey)
		local sections = Planner.WindowState().doneSections
		return sections and sections[routeName] and sections[routeName][sectionKey] or false
	end
	local function openDoneKey(routeName)
		local doneOpen = Planner.WindowState().doneOpen
		return doneOpen and doneOpen[routeName]
	end

	local function refreshGold(plan, profession, routeData, recipes, ownership, isOwnPlan, isOpening, widths, isMaxed, isStateOnly)
		local windowState = Planner.WindowState()
		windowState.goldRecipeByRoute = windowState.goldRecipeByRoute or {}
		windowState.goldCraftsByRoute = windowState.goldCraftsByRoute or {}
		local skill = profession.rank
		local entries = goldRecipes(recipes, { knownRecipes = ownership.knownRecipes, skill = skill, professionMax = profession.max })
		local picked
		for _, entry in ipairs(entries) do
			if entry.recipe.spellID == windowState.goldRecipeByRoute[routeData.name] then picked = entry end
		end
		-- Without a count of your own, the crafts the AH takes: those that sell at AH, else 20.
		local auctionCount = picked and picked.money.sellsTo == "ah" and Planner.AuctionSalesCount(picked.recipe)
		local crafts = windowState.goldCraftsByRoute[routeData.name]
			or (auctionCount and auctionCount > 0 and auctionCount < math.huge and math.min(auctionCount, maxGoldCrafts)) or defaultGoldCrafts
		-- The picked recipe as a step the shopping list and the button take: its crafts from the skill on.
		local recipe = picked and picked.recipe
		local goldStep = recipe and { recipe = recipe.name, spellID = recipe.spellID, itemID = recipe.itemID, source = recipe, reagents = recipe.reagents,
			isKnown = picked.isKnown, colors = recipe.colors, from = skill + 1, to = skill + 2, crafts = crafts }
		local shoppingRows = goldStep and Planner.ShoppingRows({ goldStep }, skill, ownership, crafts) or {}
		checkListings(shoppingRows)
		local barState = recipe and (sellState(recipe, isOwnPlan) or Planner.ActionBarState({ route = routeData,
			-- No rank to train first: any recipe you have can be crafted at any skill.
			profession = setmetatable({ max = math.huge }, { __index = profession }), level = plan.level, steps = { goldStep },
			currentStep = goldStep, rows = shoppingRows, skill = skill, isOwnPlan = isOwnPlan }))
		current = { route = routeData, profession = profession, skill = skill, isOwnPlan = isOwnPlan, currentStep = goldStep, barState = barState,
			isMaxed = isMaxed, isGold = true, rows = shoppingRows, steps = { goldStep }, ownership = ownership }
		if isStateOnly then return end
		local rows = {}
		-- Your crafts for gold, folded on top: each recipe you crafted, how it sold, what is unsold.
		local history = doneHistory(plan, profession)
		if history and #history.forGold.rows > 0 then
			local isExpanded = isDoneSectionExpanded(routeData.name, "gold")
			rows[1] = doneSectionRow("gold", "Crafted", nil, history.forGold, isExpanded)
			if isExpanded then doneRowsOf(rows, "gold", history.forGold, routeData, openDoneKey(routeData.name)) end
		end
		for _, entry in ipairs(entries) do
			local isPicked = entry == picked
			local isHard = not entry.isKnown and Planner.IsHardPattern(entry.recipe) and Planner.HaveCount(ownership, entry.recipe.patternItemID) == 0
			local chipKey = "gold:" .. entry.recipe.spellID
			local chips = recipeChips(entry.recipe, entry.isKnown, ownership, routeData, skill)
			chips[#chips + 1] = resultsChip(entry.recipe.itemID)
			if entry.money.isGuessOverLimit then
				chips[#chips + 1] = { kind = "amber", glyph = "warning", text = Style.GoldText(entry.money.cost, "plain") .. " a craft", isAlways = true,
					tooltip = "Over your max craft cost of " .. Style.GoldText(FikaPlannerDB.settings.maxCraftCost),
					tooltipBody = "Never on AH: the profit counts on a sale at reagents + " .. math.floor(FikaPlannerDB.settings.neverListedMarkup * 100 + 0.5) .. "%." }
			end
			rows[#rows + 1] = { kind = "gold", key = "gold:" .. entry.recipe.spellID, recipe = entry.recipe, isKnown = entry.isKnown, money = entry.money, isHard = isHard,
				isNoneOnAuction = entry.money.listingState ~= nil,
				skill = skill, chips = chips, cooldownText = cooldownShortText(entry.recipe.spellID),
				isChipsExpanded = expandedGoldChips[chipKey] or false, onToggleChips = function()
					expandedGoldChips[chipKey] = not expandedGoldChips[chipKey] or nil
					Planner.RefreshWindow()
				end,
				costText = entry.money.profit and costText(-entry.money.profit) or Style.Colorize("amber", "No price"), isOpen = isPicked,
				highlight = isPicked and ((barState and barState.highlight == "step") and "craft" or "open") or nil }
		end
		local openData
		if goldStep then
			local countData = auctionCountData(recipe, crafts, nil)
			openData = { isGold = true, step = goldStep, skill = skill, stock = ownership, crafts = crafts, auctionCrafts = countData.auctionCrafts,
				defaultAuctionCount = countData.defaultAuctionCount, onAuctionCount = countData.onAuctionCount, onAuctionStep = countData.onAuctionStep, routeData = routeData,
				moneyText = picked.money.profit and costText(-picked.money.profit * crafts) or Style.Colorize("amber", "No price") }
		end
		local blacklistedRecipes, changedRecipes = {}, {}
		for _, candidate in ipairs(recipes) do
			if FikaPlannerDB.blockedRecipes[candidate.spellID] then blacklistedRecipes[#blacklistedRecipes + 1] = candidate end
			if FikaPlannerDB.auctionSalesByRecipe[candidate.spellID] then changedRecipes[#changedRecipes + 1] = candidate end
		end
		route.Refresh(rows, { isOpening = isOpening, openKey = recipe and ("gold:" .. recipe.spellID), view = "gold", isMaxed = isMaxed, routeData = routeData,
			openData = openData,
			blacklistedRecipes = blacklistedRecipes, changedRecipes = changedRecipes, professionName = profession.name, stock = ownership, skill = skill }, widths[1])
		refreshShopping(ownership, shoppingRows, barState, widths[2], not goldStep and "Nothing to buy" or nil, nil, nil,
			goldStep and { limit = crafts, total = maxGoldCrafts } or nil, actions.SetGoldCrafts, isOwnPlan, "gold:" .. routeData.name)
	end

	-- A rogue's poisons: every poison the recipes make at this level; the short ones are steps for the shopping list and
	-- the button (each from skill 0, no rank, no cap); the Craft button takes the first the bags can make.
	local function refreshPoisons(plan, profession, widths, isStateOnly)
		local ownership = Planner.CollectOwnership(plan)
		local poisonRows, lowerRanks = Planner.PoisonRows(plan, ownership)
		local steps = {}
		for _, row in ipairs(poisonRows) do
			if row.step then steps[#steps + 1] = row.step end
		end
		-- A class plan is no character: nothing to buy or craft for it.
		local isOwnPlan = plan.character == nil and not plan.isClassPlan
		local currentStep = Planner.PoisonCurrentStep(poisonRows, isOwnPlan)
		local shoppingRows = Planner.ShoppingRows(steps, 0, ownership)
		checkListings(shoppingRows)
		if not plan.isClassPlan then Planner.SaveProfessionNeeds(plan.characterGUID, profession.name, shoppingRows) end
		-- A route with no ranks or trainers: the button, the mini planner and its trainer view read these.
		local poisonRoute = { name = Planner.poisons.name, skillLine = Planner.poisons.skillLine, ranks = {}, trainers = {}, steps = {} }
		local barState = currentStep and Planner.ActionBarState({ route = poisonRoute,
			profession = setmetatable({ max = math.huge }, { __index = profession }), level = plan.level, steps = steps,
			currentStep = currentStep, rows = shoppingRows, skill = 0, isOwnPlan = isOwnPlan })
		current = { route = poisonRoute, profession = profession, skill = 0, isOwnPlan = isOwnPlan, currentStep = currentStep, barState = barState,
			isGold = true, rows = shoppingRows, steps = steps, ownership = ownership }
		if isStateOnly then return end
		local craftStep = barState and barState.highlight == "step" and currentStep or nil
		route.ShowPoisons(poisonRows, lowerRanks, widths[1], craftStep)
		refreshShopping(ownership, shoppingRows, barState, widths[2], #steps == 0 and "Nothing to buy" or nil, nil, nil, nil, nil, isOwnPlan,
			"poisons")
	end

	-- Gold per hour from your catches: { worth, seconds } (Planner.CatchRates); nil under a minute of fishing.
	local function perHour(rate)
		return rate and rate.seconds >= 60 and rate.worth / rate.seconds * 3600 or nil
	end

	-- Each zone's gold per cast: every catch at today's sale value (a container at its average contents) by its share of casts; nil when none has a price. Kept
	-- per price version: 30 zones of about 8 catches each.
	local zoneValues = {}
	local function zoneValue(spot)
		-- Weak keys: the zone copies of spotsWithShares are new after a catch.
		if zoneValues.version ~= Planner.priceVersion then zoneValues = setmetatable({ version = Planner.priceVersion }, { __mode = "k" }) end
		local cached = zoneValues[spot]
		if cached == nil then
			local perCatch, isPriced = 0, false
			for _, catch in ipairs(spot.catches) do
				local value = Planner.CatchValue(catch.itemID)
				if value then perCatch, isPriced = perCatch + value * catch.share / 100, true end
			end
			cached = isPriced and perCatch or false
			zoneValues[spot] = cached
		end
		return cached or nil
	end
	-- The zones with the shares the ranking uses. Include schools: the web's shares. Off: open water only, your own shares
	-- where you have 20 open water casts, else the web's without school-only catches, the rest scaled up to fill their place.
	-- A copy per zone, kept while the setting and your catches stay, so a zone stays the same table.
	local shownSpots = {}
	-- Open water casts of your own in a zone before its shares are yours.
	Planner.ownSharesMinimumCasts = 20
	local ownSharesMinimumCasts = Planner.ownSharesMinimumCasts
	local function spotsWithShares(spots)
		local isIncludeSchools = FikaPlannerDB.fishingIncludeSchools == true
		if isIncludeSchools then return spots end
		local own = Planner.OpenWaterCatches()
		if shownSpots.own ~= own then shownSpots = { own = own } end
		local result = {}
		for index, spot in ipairs(spots) do
			local shown = shownSpots[spot]
			if not shown then
				shown = setmetatable({ catches = {} }, { __index = spot })
				-- A sub-zone spot (Bay of Storms) keeps the web's shares: your catches are saved per zone only.
				local mine = not spot.area and own[spot.zone]
				if mine and mine.casts >= ownSharesMinimumCasts then
					shown.ownCasts = mine.casts
					for itemID, count in pairs(mine.counts) do
						local known
						for _, catch in ipairs(spot.catches) do
							if catch.itemID == itemID then known = catch end
						end
						shown.catches[#shown.catches + 1] = { itemID = itemID, name = known and known.name or C_Item.GetItemInfo(itemID) or ("Item " .. itemID), share = count / mine.casts * 100 }
					end
					table.sort(shown.catches, function(first, second)
						if first.share ~= second.share then return first.share > second.share end
						return first.itemID < second.itemID
					end)
				else
					local schoolShare, leftOut = 0, {}
					for _, catch in ipairs(spot.catches) do
						if catch.isSchool then schoolShare, leftOut[#leftOut + 1] = schoolShare + catch.share, catch.name end
					end
					local scale = schoolShare < 100 and 100 / (100 - schoolShare) or 1
					for _, catch in ipairs(spot.catches) do
						if not catch.isSchool then
							shown.catches[#shown.catches + 1] = { itemID = catch.itemID, name = catch.name, share = catch.share * scale }
						end
					end
					shown.schoolOnly = #leftOut > 0 and leftOut or nil
				end
				shownSpots[spot] = shown
			end
			result[index] = shown
		end
		return result
	end
	-- Every zone for a range, by your chance to catch there (your skill with your picks), then by gold per hour: gold
	-- per cast at the shares of spotsWithShares, times 240 casts an hour, times the chance. Unknown skills last. maxReach: your skill
	-- with every bonus you can use, for zones even that does not fully catch.
	local castsPerHour = 240
	local function rankedZones(spots, reachSkill, maxReach)
		local ranked = {}
		for _, spot in ipairs(spots) do
			local chance = Planner.CatchChance(reachSkill, spot.skill)
			local perCatch = zoneValue(spot)
			ranked[#ranked + 1] = { spot = spot, perCatch = perCatch, chance = chance, isInReach = chance == 1, reach = reachSkill, maxReach = maxReach,
				estimate = perCatch and perCatch * castsPerHour * (chance or 1) }
		end
		table.sort(ranked, function(first, second)
			if (first.chance or -1) ~= (second.chance or -1) then return (first.chance or -1) > (second.chance or -1) end
			if (first.estimate or -1) ~= (second.estimate or -1) then return (first.estimate or -1) > (second.estimate or -1) end
			return first.spot.name < second.spot.name
		end)
		return ranked
	end

	-- Fishing bonus: the card's rows and the kinds each picks from; Gear picks one per slot.
	local bonusRowKinds = { { label = "Pole", kinds = { pole = true } }, { label = "Lure", kinds = { lure = true } }, { label = "Food", kinds = { food = true } },
		{ label = "Gear", kinds = { head = true, feet = true, legs = true, gloves = true, line = true }, isGear = true } }
	-- The Fishing gloves enchant in Data/Gear.lua: the formula's bonus is yours when your gloves have it.
	local fishingGlovesEnchantID = 846
	-- Catches a skill point takes at a skill (the guide's table, from Classic) and the minutes of fishing the ranges still to go
	-- take at your pace: every loot of one cast is one catch.
	local function catchesPerPoint(routeData, skill)
		for _, band in ipairs(routeData.catchesPerPoint or {}) do
			if skill < band.to then return band.catches end
		end
		return 0
	end
	local function castPace(rates)
		local total = rates.total
		local isPaceOwn = total.catches >= 20 and total.seconds >= 600
		return isPaceOwn and total.catches / total.seconds * 3600 or 240, isPaceOwn
	end
	local function minutesText(minutes)
		return minutes >= 60 and (math.floor(minutes / 60) .. " h " .. (minutes % 60) .. " min") or (minutes .. " min")
	end
	local function bonusNeedsMet(bonus, skill, level)
		return (bonus.fishing or 0) <= skill and (bonus.level or 0) <= level
	end
	local function bonusPlace(bonus, ownership)
		if bonus.kind == "gloves" then return ownership.wornEnchants.Hands == fishingGlovesEnchantID and "On your gloves" or nil end
		if ownership.equipped[bonus.itemID] then return bonus.kind == "pole" and "In your hands" or "Worn" end
		if (ownership.bags[bonus.itemID] or 0) > 0 then return "In your bags" end
		if (ownership.bank[bonus.itemID] or 0) > 0 then return "In your bank" end
		return nil
	end
	-- The pick per kind: the saved one (0 = none), else the best you own and can use; without a lure, the best vendor one.
	local function bonusPicks(bonuses, saved, ownership, skill, level)
		local picks = {}
		for _, bonus in ipairs(bonuses) do
			local savedID, best = saved[bonus.kind], picks[bonus.kind]
			if savedID then
				if savedID == bonus.itemID then picks[bonus.kind] = bonus end
			elseif bonusNeedsMet(bonus, skill, level) and bonusPlace(bonus, ownership) and (not best or bonus.bonus > best.bonus) then
				picks[bonus.kind] = bonus
			end
		end
		if saved.lure == nil and not picks.lure then
			for _, bonus in ipairs(bonuses) do
				if bonus.kind == "lure" and bonus.vendorPrice and bonusNeedsMet(bonus, skill, level) and (not picks.lure or bonus.bonus > picks.lure.bonus) then
					picks.lure = bonus
				end
			end
		end
		return picks
	end
	-- What the picks add in a range: each counts once its needs are met there.
	local function rangeBonus(picks, rangeSkill, level)
		local total = 0
		for _, bonus in pairs(picks) do
			if bonusNeedsMet(bonus, rangeSkill, level) then total = total + bonus.bonus end
		end
		return total
	end
	-- Your skill with every bonus you can use in a range: the best of each kind whose needs are met there.
	local function maxBonus(bonuses, rangeSkill, level)
		local best = {}
		for _, bonus in ipairs(bonuses) do
			if bonusNeedsMet(bonus, rangeSkill, level) and bonus.bonus > (best[bonus.kind] or 0) then best[bonus.kind] = bonus.bonus end
		end
		local total = 0
		for _, value in pairs(best) do total = total + value end
		return total
	end
	local function bonusSub(bonus, ownership, skill, level)
		local place = bonusPlace(bonus, ownership)
		if place then return Style.Colorize("green", place) end
		local source = bonus.source .. (bonus.vendorPrice and (", " .. Style.GoldText(bonus.vendorPrice)) or "")
		local needs = {}
		if (bonus.fishing or 0) > skill then needs[#needs + 1] = "Fishing " .. bonus.fishing end
		if (bonus.level or 0) > level then needs[#needs + 1] = "Level " .. bonus.level end
		if #needs > 0 then return Style.Colorize("amber", table.concat(needs, ", ")) .. " · " .. source end
		return source
	end
	-- What a zone takes: your skill, the pole and gear you picked, then the lure and food only while they are still
	-- short of the zone's 100% skill (all of them where it is not known). needed: kind to true for a lure or food that
	-- counts there. suggestions: while short, the best lure (one you have or a vendor sells) and food you can use over your
	-- picks (on a tie one you have), each with the chance it and the ones before it make; none when even they do not let you cast there.
	local consumableKinds = { "lure", "food" }
	local gearOrder = { pole = 1, head = 2, feet = 3, legs = 4, gloves = 5, line = 6 }
	local fishingIcon = "Interface\\Icons\\Trade_Fishing"
	local function zoneNeeds(bonuses, picks, rangeSkill, level, fullSkill, ownership)
		local parts, needed = { { icon = fishingIcon, value = tostring(rangeSkill), name = "Your skill" } }, {}
		local reach = rangeSkill
		local gear = {}
		for kind, bonus in pairs(picks) do
			if gearOrder[kind] and bonusNeedsMet(bonus, rangeSkill, level) then gear[#gear + 1] = bonus end
		end
		table.sort(gear, function(first, second) return gearOrder[first.kind] < gearOrder[second.kind] end)
		local kindNames = { pole = "Pole", lure = "Lure", food = "Food", head = "Head", feet = "Feet", legs = "Legs", gloves = "Gloves", line = "Line" }
		local function addPart(bonus)
			reach = reach + bonus.bonus
			parts[#parts + 1] = { itemID = bonus.itemID, value = "+" .. bonus.bonus, name = kindNames[bonus.kind] }
		end
		for _, bonus in ipairs(gear) do addPart(bonus) end
		for _, kind in ipairs(consumableKinds) do
			local bonus = picks[kind]
			if bonus and bonusNeedsMet(bonus, rangeSkill, level) and (not fullSkill or reach < fullSkill) then
				needed[kind] = true
				addPart(bonus)
			end
		end
		local suggestions, withReach = {}, reach
		for _, kind in ipairs(fullSkill and consumableKinds or {}) do
			local pickedBonus = needed[kind] and picks[kind].bonus or 0
			local best
			for _, candidate in ipairs(withReach < fullSkill and bonuses or {}) do
				local isInReach = kind ~= "lure" or candidate.vendorPrice or bonusPlace(candidate, ownership)
				if candidate.kind == kind and isInReach and candidate.bonus > pickedBonus and bonusNeedsMet(candidate, rangeSkill, level) and (not best
					or candidate.bonus > best.bonus or candidate.bonus == best.bonus and not bonusPlace(best, ownership) and bonusPlace(candidate, ownership)) then
					best = candidate
				end
			end
			if best then
				withReach = withReach + best.bonus - pickedBonus
				suggestions[#suggestions + 1] = { bonus = best, isSwap = pickedBonus > 0, chance = Planner.CatchChance(withReach, fullSkill),
					sub = bonusSub(best, ownership, rangeSkill, level) }
			end
		end
		if #suggestions > 0 and suggestions[#suggestions].chance == 0 then suggestions = {} end
		return { parts = parts, reach = reach, full = fullSkill, chance = Planner.CatchChance(reach, fullSkill), needed = needed, suggestions = suggestions }
	end

	-- The Fishing bonus card on top of the shopping list, built on its first draw. A row's click opens its kind's menu
	-- to its left; each pick is a line with its icon (item tooltip), name and sub. Show returns its height.
	local function showItemTooltip(owner, itemID)
		GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(itemID)
		GameTooltip:Show()
	end
	local bonusCard
	-- Fishing's right column scrolls as one: a live session, the bonus card and the shopping list. The footer or the
	-- session's Fish button stays under it.
	local fishingColumn
	local function openFishingColumn()
		if not fishingColumn then
			fishingColumn = CreateFrame("Frame", nil, shoppingCard)
			fishingColumn:SetPoint("TOPLEFT", 16, -16)
			fishingColumn.area = Style.ScrollArea(fishingColumn)
			fishingColumn.area:SetAllPoints()
		end
		fishingColumn:Show()
		shopping.SetHost(fishingColumn.area.content)
	end
	-- top: where the shopping list starts. below: the footer or Fish button under the column, nil for none.
	local function layoutFishingColumn(top, below)
		fishingColumn:ClearAllPoints()
		fishingColumn:SetPoint("TOPLEFT", 16, -16)
		if below then
			fishingColumn:SetPoint("BOTTOMRIGHT", below, "TOPRIGHT", 0, 12)
		else
			fishingColumn:SetPoint("BOTTOMRIGHT", -16, 16)
		end
		fishingColumn.area:SetContentHeight(shopping.PlaceInHost(top))
	end
	local function bonusLine(row, index)
		local line = row.lines[index]
		if line then return line end
		line = {}
		-- The icon takes the hover for its tooltip and hands a click on to the row.
		line.icon = Style.Icon(row, 28)
		line.icon:EnableMouse(true)
		line.icon:SetScript("OnEnter", function(self) showItemTooltip(self, self.itemID) end)
		line.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
		passToRow(line.icon, function() return row end)
		line.name = Style.Wrap(Style.Text(row, Style.size.body, "text"))
		line.name:SetJustifyH("LEFT")
		line.sub = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
		line.sub:SetJustifyH("LEFT")
		line.sub:SetPoint("TOPLEFT", line.name, "BOTTOMLEFT", 0, -2)
		row.lines[index] = line
		return line
	end
	local function showBonusCard(info, width)
		if not bonusCard then
			bonusCard = CreateFrame("Frame", nil, fishingColumn.area.content)
			Style.Caption(bonusCard, "Fishing bonus"):SetPoint("TOPLEFT")
			bonusCard.total = Style.Text(bonusCard, Style.size.caption, "textDim")
			bonusCard.total:SetPoint("TOPRIGHT")
			bonusCard.rows = {}
			for index, rowKind in ipairs(bonusRowKinds) do
				local row = CreateFrame("Button", nil, bonusCard)
				row:SetPoint("LEFT")
				row:SetPoint("RIGHT")
				row.lines = {}
				local kindLabel = Style.Text(row, Style.size.caption, "textDim")
				kindLabel:SetPoint("LEFT", 6, 0)
				kindLabel:SetText(rowKind.label)
				row.noneText = Style.Text(row, Style.size.body, "textDim")
				row.noneText:SetPoint("LEFT", 92, 0)
				row.noneText:SetText("None")
				row.plus = Style.Text(row, Style.size.body, "text")
				row.plus:SetPoint("RIGHT", -26, 0)
				-- A lure or food the zone does not need: the note, and Buy anyway to list it all the same.
				if not rowKind.isGear and not rowKind.kinds.pole then
					local kind = next(rowKind.kinds)
					row.note = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
					row.note:SetJustifyH("LEFT")
					row.anyway = Style.Button(row, "Buy anyway", "secondary", function() bonusCard.info.onBuyAnyway(kind, true) end, nil, 24)
					row.buying = Style.Button(row, "Buying anyway", "quiet", function() bonusCard.info.onBuyAnyway(kind, false) end, "check", 24)
					Style.SetTooltip(row.buying, function() return "Buying anyway", "Click: stop buying" end)
					for _, button in ipairs({ row.anyway, row.buying }) do
						button:SetFrameLevel(row:GetFrameLevel() + 2)
						button:Hide()
					end
				end
				Style.Glyph(row, "chevron", 12, "textDim"):SetPoint("RIGHT", -8, 0)
				local hairline = Style.Hairline(row, 0.06)
				hairline:SetPoint("BOTTOMLEFT")
				hairline:SetPoint("BOTTOMRIGHT")
				Style.AddHighlight(row, 0.04)
				Style.AttachMenu(row, function(menu)
					local shown = bonusCard.info
					for _, bonus in ipairs(shown.bonuses) do
						if rowKind.kinds[bonus.kind] then
							local isLocked = not bonusNeedsMet(bonus, shown.skill, shown.level)
							menu:AddChoice(Planner.ItemName(bonus), not isLocked and function() shown.onPick(bonus) end or nil,
								{ icon = C_Item.GetItemIconByID(bonus.itemID), sub = bonusSub(bonus, shown.ownership, shown.skill, shown.level),
									right = "+" .. bonus.bonus, isSelected = shown.picks[bonus.kind] == bonus, keepsOpen = rowKind.isGear, itemID = bonus.itemID,
									onEnter = function(menuRow) showItemTooltip(menuRow, bonus.itemID) end })
						end
					end
				end, "TOPRIGHT", "TOPLEFT", 0)
				bonusCard.rows[index] = row
			end
		end
		bonusCard.info = info
		bonusCard.total:SetText(info.base .. " + " .. info.bonus .. " = " .. (info.base + info.bonus))
		local textWidthLeft = width - 92 - 70
		local y = 28
		for index, rowKind in ipairs(bonusRowKinds) do
			local row = bonusCard.rows[index]
			local picked, plus = {}, 0
			for _, bonus in ipairs(info.bonuses) do
				if rowKind.kinds[bonus.kind] and info.picks[bonus.kind] == bonus then
					picked[#picked + 1] = bonus
					plus = plus + bonus.bonus
				end
			end
			local lineTop, heights = 0, {}
			for lineIndex, bonus in ipairs(picked) do
				local line = bonusLine(row, lineIndex)
				line.icon.itemID = bonus.itemID
				line.icon:SetIcon(C_Item.GetItemIconByID(bonus.itemID))
				line.name:SetWidth(textWidthLeft)
				line.sub:SetWidth(textWidthLeft)
				line.name:SetText(Planner.ItemName(bonus))
				line.sub:SetText(bonusSub(bonus, info.ownership, info.skill, info.level))
				heights[lineIndex] = math.max(28, line.name:GetStringHeight() + 2 + line.sub:GetStringHeight())
				lineTop = lineTop + heights[lineIndex] + (lineIndex > 1 and 8 or 0)
			end
			for lineIndex = #picked + 1, #row.lines do
				local line = row.lines[lineIndex]
				line.icon:Hide()
				line.name:Hide()
				line.sub:Hide()
			end
			row.noneText:SetShown(#picked == 0)
			local kind = next(rowKind.kinds)
			-- Nil, never false: a false here showed Buy anyway with no place.
			local notNeededIn = row.note and #picked > 0 and info.notNeeded[kind] or nil
			row.plus:SetText(plus > 0 and (notNeededIn and Style.Colorize("faint", "+" .. plus) or ("+" .. plus)) or Style.Colorize("faint", "-"))
			local noteHeight = 0
			if row.note then
				row.note:SetShown(notNeededIn ~= nil)
				local isBuying = notNeededIn ~= nil and info.buyAnyway[kind] == true
				row.anyway:SetShown(notNeededIn ~= nil and not isBuying)
				row.buying:SetShown(isBuying)
				if notNeededIn then
					local button = isBuying and row.buying or row.anyway
					button:SetLabel(isBuying and "Buying anyway" or "Buy anyway")
					row.note:SetText("Not needed in " .. notNeededIn)
					row.note:SetWidth(textWidthLeft - button:GetWidth() - 8)
					noteHeight = math.max(28, row.note:GetStringHeight() + 6)
					lineTop = lineTop + noteHeight
				end
			end
			local height = math.max(48, lineTop + 16)
			local lineY = (height - lineTop) / 2
			for lineIndex = 1, #picked do
				local line = row.lines[lineIndex]
				line.icon:Show()
				line.name:Show()
				line.sub:Show()
				line.icon:ClearAllPoints()
				line.icon:SetPoint("TOPLEFT", 54, -(lineY + (heights[lineIndex] - 28) / 2))
				line.name:ClearAllPoints()
				line.name:SetPoint("TOPLEFT", 92, -lineY)
				lineY = lineY + heights[lineIndex] + 8
			end
			if noteHeight > 0 then
				local noteY = lineY - 8 + 6
				row.note:ClearAllPoints()
				row.note:SetPoint("TOPLEFT", 92, -(noteY + 4))
				for _, button in ipairs({ row.anyway, row.buying }) do
					button:ClearAllPoints()
					button:SetPoint("TOPLEFT", row, "TOPLEFT", 92 + textWidthLeft - button:GetWidth(), -noteY)
				end
			end
			row:SetPoint("TOP", 0, -y)
			row:SetHeight(height)
			y = y + height
		end
		bonusCard:SetHeight(y)
		bonusCard:Show()
		return y
	end

	-- Fishing: each rank's range with where to fish (Alternatives: the range's other spots), your catches and their
	-- money from History, and the shopping list for the book and lures of the ranks still to go. No path, no crafts.
	local refreshSessions, showLiveSession
	-- The picked bonus items to buy into items: a lure or food per its buff minutes where a zone needs it (or with Buy
	-- anyway), other picks with a vendor price once; an item in your hands needs no buying.
	local function addBonusItems(items, buffCounts, bonuses, picks, neededKinds, buyAnyway, minutes, ownership)
		for _, bonus in ipairs(bonuses) do
			local count = bonus.minutes and math.ceil(minutes / bonus.minutes) or 1
			local isWanted = not bonus.minutes or neededKinds[bonus.kind] or buyAnyway[bonus.kind]
			if picks[bonus.kind] == bonus and isWanted and (bonus.vendorPrice or bonus.minutes) and count > 0 and not ownership.equipped[bonus.itemID] then
				items[#items + 1] = { itemID = bonus.itemID, name = bonus.name, count = count, vendor = bonus.vendorPrice ~= nil,
					vendorPrice = bonus.vendorPrice }
				if bonus.minutes then buffCounts[#buffCounts + 1] = bonus.name .. ", " .. bonus.minutes .. " min: " .. count end
			end
		end
	end

	-- Fishing gold making: the zones of the range you are in (the last at 300) by gold per hour at your pace, those you
	-- catch at the full rate with your picks first, the rest dim after them; the picked one open with its catches and
	-- Buy, Catches and Profit for the minutes of fishing. Right: the bonus card and the picked zone's lure and food.
	local defaultFishingMinutes = 60
	local function refreshFishingGold(plan, profession, routeData, bonusStep, picks, ownership, rates, isOwnPlan, isOpening, widths, isStateOnly)
		local windowState = Planner.WindowState()
		windowState.goldRecipeByRoute = windowState.goldRecipeByRoute or {}
		windowState.goldCraftsByRoute = windowState.goldCraftsByRoute or {}
		local skill = profession.rank
		local level = plan.level or UnitLevel("player")
		local routePlan = Planner.RoutePlan(plan.characterGUID or (plan.isClassPlan and ("class:" .. plan.classFile)) or "self", routeData.name)
		local minutes = windowState.goldCraftsByRoute[routeData.name] or defaultFishingMinutes
		local pace, isPaceOwn = castPace(rates)
		local rangeSkill = math.max(skill, bonusStep.from)
		local picked = bonusStep.ranked[1]
		for _, entry in ipairs(bonusStep.ranked) do
			if entry.spot.name == windowState.goldRecipeByRoute[routeData.name] then picked = entry end
		end
		local function zonePerHour(entry) return entry.perCatch and entry.perCatch * pace * (entry.chance or 1) end
		local needs = zoneNeeds(routeData.bonuses, picks, rangeSkill, level, picked.spot.skill, ownership)
		local items, buffCounts = {}, {}
		addBonusItems(items, buffCounts, routeData.bonuses, picks, needs.needed, routePlan.buyAnyway or {}, minutes, ownership)
		local buyCost = 0
		for _, item in ipairs(items) do
			buyCost = buyCost + (Planner.BuyPrice(item.itemID, item.vendor, item.vendorPrice) or 0) * item.count
		end
		local shoppingRows = Planner.ShoppingRows({}, skill, ownership, 0, items)
		checkListings(shoppingRows)
		local barState = Planner.ActionBarState({ route = routeData, profession = profession, level = plan.level, steps = {}, rows = shoppingRows,
			skill = skill, isOwnPlan = isOwnPlan })
		current = { route = routeData, profession = profession, skill = skill, routePlan = routePlan, isOwnPlan = isOwnPlan, barState = barState,
			rows = shoppingRows, steps = {}, ownership = ownership, isGathering = true }
		if isStateOnly then return end
		local rows = {}
		for _, entry in ipairs(bonusStep.ranked) do
			local spot = entry.spot
			local perHourValue = zonePerHour(entry)
			local yours = perHour(rates.byZone[spot.zone])
			local yoursText = yours and ("Yours " .. Style.GoldText(yours))
			local isDim = not entry.isInReach
			local moneyText = perHourValue and (isDim and Style.Colorize("textDim", Style.GoldText(perHourValue)) or Style.GoldText(perHourValue))
				or Style.Colorize("amber", "No price")
			if entry == picked then
				rows[#rows + 1] = { kind = "spot", isGoldZone = true, key = "zone:" .. spot.name, step = { from = bonusStep.from, to = bonusStep.to, spot = spot },
					isOpen = true, costText = moneyText, highlight = "open", yoursText = yoursText }
			else
				local chips = {}
				if spot.x then
					chips[#chips + 1] = { kind = "gold", glyph = "pin", text = "Map pin", place = { name = spot.area or spot.zone, zone = spot.zone, x = spot.x, y = spot.y },
						tooltip = spot.name, isAlways = true }
				end
				if isDim and spot.skill then chips[#chips + 1] = { kind = "amber", text = "Skill " .. spot.skill, tooltip = "Full catch rate from skill " .. spot.skill, isAlways = true } end
				if yoursText then chips[#chips + 1] = { kind = "neutral", glyph = "clock", text = yoursText, tooltip = "Your gold per hour in " .. spot.zone, isAlways = true } end
				rows[#rows + 1] = { kind = "goldZone", key = "zone:" .. spot.name, zone = spot, isDim = isDim, chips = chips,
					costText = moneyText }
			end
		end
		local catches = {}
		for _, catch in ipairs(picked.spot.catches) do
			catches[#catches + 1] = { itemID = catch.itemID, name = catch.name, share = catch.share, auctionPrice = Planner.ItemAuctionPrice(catch.itemID),
				value = Planner.CatchValue(catch.itemID), container = Planner.ContainerValue(catch.itemID) }
		end
		local pickedPerHour = zonePerHour(picked)
		local catchWorth = pickedPerHour and pickedPerHour * minutes / 60
		local yours = perHour(rates.byZone[picked.spot.zone])
		local openData = { step = { from = bonusStep.from, to = bonusStep.to, spot = picked.spot }, needs = needs, catches = catches, alternatives = {},
			pace = pace, isPaceOwn = isPaceOwn,
			gold = { yoursText = yours and ("Yours " .. Style.GoldText(yours) .. " per hour") or nil,
				perHourText = pickedPerHour and Style.GoldText(pickedPerHour) or Style.Colorize("amber", "No price"),
				timeText = minutesText(minutes) .. ", " .. math.floor(pace * minutes / 60 + 0.5) .. " casts",
				parts = { { "Buy", Style.GoldText(buyCost) }, { "Catches", catchWorth and Style.GoldText(catchWorth) or Style.Colorize("amber", "No price") },
					{ "Profit", catchWorth and costText(buyCost - catchWorth) or Style.Colorize("amber", "No price") } } } }
		route.Refresh(rows, { openData = openData, isOpening = isOpening, openKey = "zone:" .. picked.spot.name, stock = ownership, skill = skill,
			view = "fishingGold", routeData = routeData, blacklistedRecipes = {}, changedRecipes = {}, professionName = profession.name }, widths[1])
		local baseSkill = rangeSkill
		openFishingColumn()
		local bonusHeight = showBonusCard({ bonuses = routeData.bonuses, picks = picks, ownership = ownership, skill = skill, level = level,
			base = baseSkill, bonus = needs.reach - baseSkill, notNeeded = {}, buyAnyway = routePlan.buyAnyway or {},
			onBuyAnyway = actions.BuyAnyway,
			onPick = function(bonus) actions.PickBonus(bonus, picks[bonus.kind] == bonus) end }, widths[2] - 32)
		bonusCard:ClearAllPoints()
		bonusCard:SetPoint("TOPLEFT")
		bonusCard:SetPoint("TOPRIGHT")
		local body = { (isPaceOwn and "Your pace, " or "") .. math.floor(pace + 0.5) .. " casts an hour" }
		for _, line in ipairs(buffCounts) do body[#body + 1] = line end
		local shownBarState = barState and barState.mode ~= "away" and barState or nil
		refreshShopping(ownership, shoppingRows, shownBarState, widths[2], #shoppingRows == 0 and "Nothing to buy" or nil, minutesText(minutes) .. " of fishing",
			table.concat(body, "\n"), { limit = minutes, total = 9999, minimum = 10, step = 10, label = "min", prefix = "Fishing time",
				isOwn = windowState.goldCraftsByRoute[routeData.name] ~= nil }, actions.SetGoldCrafts, isOwnPlan, "fishingGold:" .. routeData.name)
		layoutFishingColumn(bonusHeight + 20, shownBarState and shopping.footer)
	end

	local function refreshGathering(plan, profession, routeData, isOpening, widths, isHistory, isStateOnly, isSessions, isGold)
		local windowState = Planner.WindowState()
		local skill = profession.rank
		local isOwnPlan = plan.character == nil
		local ownership = Planner.CollectOwnership(plan)
		local routePlanKey = plan.characterGUID or (plan.isClassPlan and ("class:" .. plan.classFile)) or "self"
		local routePlan = Planner.RoutePlan(routePlanKey, routeData.name)
		routePlan.spotPicks = routePlan.spotPicks or {}
		local level = plan.level or UnitLevel("player")
		local picks = bonusPicks(routeData.bonuses, routePlan.bonusPicks or {}, ownership, skill, level)
		local history = Planner.CraftHistory(plan.characterGUID or UnitGUID("player"), profession.routeKey)
		local rates = Planner.CatchRates(plan.characterGUID or UnitGUID("player"), profession.routeKey)
		local chances = Planner.CatchChances(plan.characterGUID or UnitGUID("player"))
		local steps, currentStep = {}, nil
		for _, routeStep in ipairs(routeData.steps) do
			-- Your skill in the range you are in, else the range's start, plus the bonus of the picks you can use there.
			local rangeSkill = math.max(skill, routeStep.from)
			local spots = spotsWithShares(routeStep.spots)
			local ranked = rankedZones(spots, rangeSkill + rangeBonus(picks, rangeSkill, level), rangeSkill + maxBonus(routeData.bonuses, rangeSkill, level))
			local picked = ranked[1].spot
			for _, spot in ipairs(spots) do
				if spot.name == routePlan.spotPicks[routeStep.from] then picked = spot end
			end
			local step = { spellID = 0, from = routeStep.from, to = routeStep.to, spot = picked, ranked = ranked, reagents = {},
				needs = zoneNeeds(routeData.bonuses, picks, rangeSkill, level, picked.skill, ownership) }
			steps[#steps + 1] = step
			if not currentStep and skill < step.to then currentStep = step end
		end
		local currentRankIndex = currentStep and Planner.RankIndexForStep(routeData, currentStep)
		if isGold and not isHistory and not isSessions then
			refreshFishingGold(plan, profession, routeData, currentStep or steps[#steps], picks, ownership, rates, isOwnPlan, isOpening, widths, isStateOnly)
			return
		end
		-- The shopping list plans every rank still to go: a book rank's book while it is not learned, then the picked bonus
		-- items a vendor sells. The minutes stepper sets how long.
		local stepsToGo, rankItems = {}, {}
		for _, step in ipairs(steps) do
			local rankIndex = Planner.RankIndexForStep(routeData, step)
			local rank = routeData.ranks[rankIndex]
			if not currentRankIndex or rankIndex >= currentRankIndex then
				stepsToGo[#stepsToGo + 1] = step
				if rank.items and profession.max < rank.maxSkill then
					for _, item in ipairs(rank.items) do rankItems[#rankItems + 1] = item end
				end
			end
		end
		-- The minutes of fishing the ranges still to go take: their catches at your pace, or your own count until the ranges change.
		local catches, rangeKeys = 0, {}
		for _, step in ipairs(stepsToGo) do
			for pointSkill = math.max(skill, step.from), step.to - 1 do catches = catches + catchesPerPoint(routeData, pointSkill) end
			rangeKeys[#rangeKeys + 1] = Planner.StepKey(step)
		end
		local pace, isPaceOwn = castPace(rates)
		local expectedMinutes = catches > 0 and math.max(1, math.ceil(catches / pace * 60)) or 0
		local minutesFor = table.concat(rangeKeys, ",")
		if routePlan.fishingMinutes and routePlan.fishingMinutesFor ~= minutesFor then routePlan.fishingMinutes, routePlan.fishingMinutesFor = nil, nil end
		local minutes = #stepsToGo > 0 and (routePlan.fishingMinutes or expectedMinutes) or 0
		-- A lure or food buff per its minutes, other picks once. An item in your hands needs no buying; the bags, bank and
		-- mail count like reagents.
		-- A lure or food only where a range's zone needs it, or with Buy anyway.
		local buffCounts, neededKinds = {}, {}
		local buyAnyway = routePlan.buyAnyway or {}
		for _, step in ipairs(stepsToGo) do
			for kind in pairs(step.needs.needed) do neededKinds[kind] = true end
		end
		addBonusItems(rankItems, buffCounts, routeData.bonuses, picks, neededKinds, buyAnyway, minutes, ownership)
		local shoppingRows = Planner.ShoppingRows({}, skill, ownership, 0, rankItems)
		checkListings(shoppingRows)
		local barState = Planner.ActionBarState({ route = routeData, profession = profession, level = plan.level, steps = {}, rows = shoppingRows,
			skill = skill, isOwnPlan = isOwnPlan })
		current = { route = routeData, profession = profession, skill = skill, routePlan = routePlan, isOwnPlan = isOwnPlan, barState = barState,
			rows = shoppingRows, steps = {}, ownership = ownership, isGathering = true, expectedMinutes = expectedMinutes,
			fishingMinutesFor = minutesFor }
		if isStateOnly then return end
		if isHistory then
			refreshHistory(plan, profession, routeData, widths, false)
			return
		end
		if isSessions then
			refreshSessions(plan, routeData, widths)
			return
		end
		-- A live session of your own shows on top of the right column, the bonus card and shopping list under it.
		local liveSession = isOwnPlan and Planner.LiveFishingSession(UnitGUID("player"))

		local openKey = windowState.stepByRoute[routeData.name]
		local isNoneOpen = openKey == "none"
		local isOpenKeyShown = false
		for _, step in ipairs(steps) do
			if Planner.StepKey(step) == openKey then isOpenKeyShown = true end
		end
		if not isOpenKeyShown then openKey = currentStep and Planner.StepKey(currentStep) end
		if isNoneOpen then openKey = nil end
		windowState.stepByRoute[routeData.name] = isNoneOpen and "none" or openKey
		local rows, openStep = {}, nil
		local barHighlight = barState and barState.highlight
		for rankIndex, rank in ipairs(routeData.ranks) do
			local isDone = currentRankIndex == nil or rankIndex < currentRankIndex
			local section = history.ranks[rankIndex]
			local rankSteps = {}
			for _, step in ipairs(steps) do
				if Planner.RankIndexForStep(routeData, step) == rankIndex then rankSteps[#rankSteps + 1] = step end
			end
			if not isDone then
				local gate = Planner.RankGate(rank, profession, plan.level)
				local trainer = Planner.FirstTrainer(routeData, rank)
				local metaText, metaColor, metaGlyph = rankMeta(rank, trainer, gate)
				local total, hasCost = 0, false
				for _, item in ipairs(gate.state ~= "trained" and rank.items or {}) do
					local unitPrice = Planner.BuyPrice(item.itemID, item.vendor, item.vendorPrice)
					if unitPrice then total, hasCost = total + unitPrice * item.count, true end
				end
				rows[#rows + 1] = { kind = "rank", key = "rank:" .. rank.name, rank = rank, trainer = trainer, steps = rankSteps,
					metaText = metaText, metaColor = metaColor, metaGlyph = metaGlyph, costText = hasCost and costText(total) or nil,
					metaPlace = gate.state == "ready" and rank.learnBy ~= "book" and trainer.x and trainer or nil,
					metaPlaces = gate.state == "ready" and Planner.TrainerPlaces(routeData, rank) or nil,
					highlight = barHighlight == "rank" and rankIndex == currentRankIndex and "gold" or nil }
			end
			for _, step in ipairs(isDone and {} or rankSteps) do
				local key = Planner.StepKey(step)
				local isOpen = key == openKey
				if isOpen then openStep = step end
				-- Your chance to catch in the range's zone, red where you can't cast there.
				local chance = step.needs.chance
				rows[#rows + 1] = { kind = "spot", key = key, step = step, skill = skill, isDone = isDone, isOpen = isOpen,
					craftsText = chance == 0 and Style.Colorize("redHi", "Can't fish below " .. (step.spot.skill - 95)) or Planner.CatchChanceText(chance),
					isRed = chance == 0, costText = "", highlight = isOpen and "open" or nil }
			end
		end

		local openData
		if openStep then
			local catches = {}
			for _, catch in ipairs(openStep.spot.catches) do
				catches[#catches + 1] = { itemID = catch.itemID, name = catch.name, share = catch.share, auctionPrice = Planner.ItemAuctionPrice(catch.itemID),
					value = Planner.CatchValue(catch.itemID), container = Planner.ContainerValue(catch.itemID) }
			end
			-- Every zone of the range, with the lure and food that would help; without one red with the reason where you can't
			-- cast, or where even every bonus you can use falls short of a 100% catch.
			local from = math.max(skill, openStep.from)
			local openKeyNow = Planner.StepKey(openStep)
			local isAlternatives = not catchesShown[openKeyNow]
			local alternatives = {}
			for _, entry in ipairs(openStep.ranked) do
				local fullSkill = entry.spot.skill
				local suggestions = isAlternatives and zoneNeeds(routeData.bonuses, picks, from, level, fullSkill, ownership).suggestions or {}
				local why
				if #suggestions == 0 and entry.chance == 0 then
					why = "Casting starts at " .. (fullSkill - 95) .. ". You reach " .. entry.maxReach
				elseif #suggestions == 0 and fullSkill and entry.maxReach < fullSkill then
					why = "Every bonus you can use takes you to " .. entry.maxReach
				end
				alternatives[#alternatives + 1] = { spot = entry.spot, chance = entry.chance, estimate = entry.estimate, why = why, suggestions = suggestions,
					isYours = entry.spot == openStep.spot }
			end
			-- Skill-up in the range: catches a point at your skill (or the range's start) and the catches to its end, the time at
			-- your pace.
			local catchesToEnd = 0
			for pointSkill = from, openStep.to - 1 do catchesToEnd = catchesToEnd + catchesPerPoint(routeData, pointSkill) end
			local pace = castPace(rates)
			local skillUp = from < openStep.to and { title = "about " .. minutesText(math.max(1, math.ceil(catchesToEnd / pace * 60))),
				perPoint = catchesPerPoint(routeData, from), toEnd = catchesToEnd .. " catches", endSkill = openStep.to } or nil
			openData = { step = openStep, needs = openStep.needs, catches = catches, alternatives = alternatives, isAlternatives = isAlternatives,
				skillUp = skillUp,
				onToggleAlternatives = function(isShown)
					catchesShown[openKeyNow] = not isShown or nil
					Planner.RefreshWindow()
				end,
				onUseSpot = function(spot) actions.UseSpot(openStep, spot) end,
				onAddBonus = function(bonus) actions.PickBonus(bonus, false) end }
		end
		route.Refresh(rows, { openData = openData, isOpening = isOpening, openKey = openKey, stock = ownership, skill = skill, view = "gathering",
			routeData = routeData, blacklistedRecipes = {}, changedRecipes = {}, professionName = profession.name }, widths[1])
		-- The bonus for the range you are in (the last at 300).
		local bonusStep = currentStep or steps[#steps]
		local baseSkill = math.max(skill, bonusStep.from)
		-- A lure or food you picked that the range's zone does not need says so; its total counts only what is needed.
		local notNeeded = {}
		for _, kind in ipairs(consumableKinds) do
			if picks[kind] and bonusNeedsMet(picks[kind], baseSkill, level) and not bonusStep.needs.needed[kind] then notNeeded[kind] = bonusStep.spot.name end
		end
		openFishingColumn()
		local bonusHeight = showBonusCard({ bonuses = routeData.bonuses, picks = picks, ownership = ownership, skill = skill, level = level,
			base = baseSkill, bonus = bonusStep.needs.reach - baseSkill, notNeeded = notNeeded, buyAnyway = routePlan.buyAnyway or {},
			onBuyAnyway = actions.BuyAnyway,
			onPick = function(bonus) actions.PickBonus(bonus, picks[bonus.kind] == bonus) end }, widths[2] - 32)
		-- With a live session the bonus card stands over its loot, so the lure and food are in reach while you fish.
		local shoppingTop, bonusTop, liveInfo = bonusHeight + 20, 0, nil
		if liveSession then
			shoppingTop, liveInfo = showLiveSession(liveSession, widths[2], bonusHeight + 20)
			shoppingTop, bonusTop = shoppingTop + 24, livePanel.gapTop
		end
		bonusCard:ClearAllPoints()
		bonusCard:SetPoint("TOPLEFT", 0, -bonusTop)
		bonusCard:SetPoint("TOPRIGHT", 0, -bonusTop)
		-- The head's stepper: minutes of fishing; its hover shows how the count is made.
		local fishingTitle, fishingBody, fishingStepper
		if #stepsToGo > 0 then
			local lines = {}
			for _, step in ipairs(stepsToGo) do
				local from = math.max(skill, step.from)
				if from < step.to then
					lines[#lines + 1] = "Fishing " .. from .. "–" .. step.to .. ": " .. (step.to - from) .. " points"
				end
			end
			lines[#lines + 1] = catches .. " catches, about " .. catchesPerPoint(routeData, math.max(skill, stepsToGo[1].from)) .. " per point from "
				.. math.max(skill, stepsToGo[1].from)
			lines[#lines + 1] = (isPaceOwn and "Your pace, " or "") .. math.floor(pace + 0.5) .. " catches an hour: " .. minutesText(expectedMinutes)
			for _, line in ipairs(buffCounts) do lines[#lines + 1] = line end
			fishingTitle = minutesText(minutes) .. " of fishing"
			fishingBody = table.concat(lines, "\n")
			fishingStepper = { limit = minutes, total = 9999, minimum = 10, step = 10, label = "min", prefix = "Fishing time", isOwn = routePlan.fishingMinutes ~= nil }
		end
		-- The footer shows only where it can act (a vendor, AH, a trainer, a book): away, the tiles' pins say where to go.
		local shownBarState = barState and barState.mode ~= "away" and barState or nil
		refreshShopping(ownership, shoppingRows, shownBarState, widths[2], nil, fishingTitle,
			fishingBody, fishingStepper, actions.SetFishingMinutes, isOwnPlan, "fishing:" .. routeData.name)
		-- A live session's cast sits where the footer is, while the footer has nothing to do.
		if liveInfo and not shownBarState then
			if not fishingCast then
				fishingCast = Planner.CreateFishingCast(shoppingCard)
				fishingCast:SetPoint("BOTTOMLEFT", 16, 16)
				fishingCast:SetPoint("BOTTOMRIGHT", -16, 16)
			end
			fishingCast:Show()
			fishingCast.showCount = (fishingCast.showCount or 0) + 1
			fishingCast.Update(liveInfo.action)
		end
		layoutFishingColumn(shoppingTop, shownBarState and shopping.footer or liveInfo and fishingCast)
	end

	-- A fishing session's panel info: a live one has the zone you are in, the chance to catch there from your skill with
	-- the picked bonuses, and the picked lure and food. Your own character only.
	local function fishingSessionInfo(session, isLive, caption)
		local plan = Planner.ResolvePlan(true)
		local profession
		for _, candidate in ipairs(plan.professions) do
			local candidateRoute = professionRoute(candidate)
			if candidateRoute and candidateRoute.isGathering then profession = candidate end
		end
		local info = { session = session, isLive = isLive, caption = caption, zone = isLive and GetRealZoneText() or session.zones[1],
			skillNow = isLive and profession and profession.rank or nil }
		if not (isLive and profession) then return info, profession end
		local routeData = professionRoute(profession)
		local level = UnitLevel("player")
		local picks = bonusPicks(routeData.bonuses, Planner.RoutePlan("self", routeData.name).bonusPicks or {}, Planner.CollectOwnership(plan),
			profession.rank, level)
		info.supplies = {}
		for _, kind in ipairs({ "lure", "food" }) do
			if picks[kind] then info.supplies[#info.supplies + 1] = picks[kind] end
		end
		local fullSkill = Planner.FishingZoneSkill(info.zone, GetSubZoneText())
		-- What you fish with now: the pole and gear you wear (the best of each kind), the lure on your pole, a food while
		-- its buff is on. Every part counts, also past 100%, so you see how far over you are.
		local ownership = Planner.CollectOwnership(plan)
		local worn = {}
		for _, bonus in ipairs(routeData.bonuses) do
			local isWorn = bonus.kind == "gloves" and bonusPlace(bonus, ownership) or ownership.equipped[bonus.itemID]
			if gearOrder[bonus.kind] and isWorn and (not worn[bonus.kind] or bonus.bonus > worn[bonus.kind].bonus) then worn[bonus.kind] = bonus end
			if bonus.kind == "food" and Planner.FishingBuffSeconds(bonus) > 0 then worn.food = bonus end
		end
		worn.lure = Planner.LureOnPole()
		local needs = zoneNeeds(routeData.bonuses, worn, profession.rank, level, nil)
		needs.full, needs.chance = fullSkill, Planner.CatchChance(needs.reach, fullSkill)
		info.needs = needs
		-- What the Fish button and the fishing key still do before a cast (the key page's choices): each a warning, the
		-- first the button's action.
		local missing = {}
		for _, step in ipairs(Planner.FishingKitSteps()) do
			missing[#missing + 1] = { kind = step.kind, bonus = step.bonus, verb = step.verb, short = step.short, macro = step.macro, slot = step.slot,
				text = step.text:format(Planner.ItemName(step.bonus)) }
		end
		info.missing, info.action = missing, missing[1]
		-- Skill-up to the rank's end: the catches it takes at the guide's catches a point, and your usual pace.
		if profession.rank < profession.max then
			local catchesToEnd = 0
			for pointSkill = profession.rank, profession.max - 1 do catchesToEnd = catchesToEnd + catchesPerPoint(routeData, pointSkill) end
			info.skillUp = { perPoint = catchesPerPoint(routeData, profession.rank), catchesToEnd = catchesToEnd, endSkill = profession.max,
				pace = castPace(Planner.CatchRates(UnitGUID("player"), profession.routeKey)) }
		end
		return info, profession
	end

	-- The mini planner's Session view: the live session's info and the Fishing profession, or nil.
	function Planner.LiveFishingInfo()
		local session = Planner.LiveFishingSession(UnitGUID("player"))
		if not session then return nil end
		return fishingSessionInfo(session, true, "Fishing session")
	end

	-- Returns its height. Here the loot lists its first 5 items, the rest in one row with a hover.
	function showLiveSession(session, width, gapHeight)
		if not livePanel then
			livePanel = Planner.CreateFishingSessionPanel(fishingColumn.area.content)
			livePanel:SetPoint("TOPLEFT")
		end
		livePanel:Show()
		livePanel.showCount = (livePanel.showCount or 0) + 1
		local info = fishingSessionInfo(session, true, "Fishing session")
		return livePanel.Fill(info, width - 32, 5, gapHeight), info
	end

	-- Sessions: every fishing session of the planned character (else yours) in a table, the picked one on the right like
	-- the live panel, its timer the session's length.
	function refreshSessions(plan, routeData, widths)
		local windowState = Planner.WindowState()
		local guid = plan.characterGUID or UnitGUID("player")
		-- A session with no catch yet shows only while live.
		local live, sessions = Planner.LiveFishingSession(guid), {}
		for _, session in ipairs(Planner.FishingSessions(guid)) do
			if session.catches > 0 or session == live then sessions[#sessions + 1] = session end
		end
		local picked = sessions[1]
		for _, session in ipairs(sessions) do
			if session.startAt == windowState.fishingSessionPick then picked = session end
		end
		route.ShowSessions(sessions, picked and picked.startAt, widths[1], function(session)
			Planner.WindowState().fishingSessionPick = session.startAt
			Planner.RefreshWindow()
		end, plan.characterGUID == nil and live or nil)
		if historyDetail then historyDetail:Hide() end
		historyMessage:SetShown(picked == nil)
		if not pastArea then
			pastArea = Style.ScrollArea(historyCard)
			pastArea:SetPoint("TOPLEFT", 16, -16)
			pastArea:SetPoint("BOTTOMRIGHT", -16, 16)
			pastPanel = Planner.CreateFishingSessionPanel(pastArea.content)
			pastPanel:SetPoint("TOPLEFT")
		end
		pastArea:SetShown(picked ~= nil)
		pastArea.showCount = (pastArea.showCount or 0) + 1
		if not picked then
			historyMessage:SetText("Nothing caught yet")
			return
		end
		local isLive = picked == live
		local caption = Planner.SessionStartText(picked.startAt) .. " to " .. date("%H:%M", picked.endAt)
		local info = isLive and plan.characterGUID == nil and fishingSessionInfo(picked, true, caption) or fishingSessionInfo(picked, false, caption)
		pastArea:SetContentHeight(pastPanel.Fill(info, widths[2] - 32 - 12))
	end

	-- isStateOnly: only the state (current), nothing drawn: for the craft notice and the mini planner.
	local function drawTab(plan, isStateOnly)
		current = nil
		if not isStateOnly and historyDetail then historyDetail:Hide() end
		-- A new open or another "Plan for" pick scrolls to the open step.
		local planKey = plan.characterGUID or plan.classFile or "self"
		local isOpening = lastOpenCount ~= Planner.windowOpenCount or planKey ~= lastPlanKey
		lastOpenCount, lastPlanKey = Planner.windowOpenCount, planKey
		local windowState = Planner.WindowState()
		local profession
		for _, candidate in ipairs(plan.professions) do
			if candidate.name == windowState.professionName or candidate.routeKey == windowState.professionName then profession = candidate end
		end
		if not profession then
			for _, candidate in ipairs(plan.professions) do
				if not profession or (professionRoute(candidate) and not professionRoute(profession)) then profession = candidate end
			end
		end
		windowState.professionName = profession and profession.name
		local bodyWidth = math.max(minBodyWidth, panel:GetWidth())
		if not isStateOnly then refreshCards(plan, windowState.professionName, bodyWidth) end
		windowState.professionViews = windowState.professionViews or {}
		if profession and profession.isPoisons then
			if not isStateOnly and fishingColumn then
				fishingColumn:Hide()
				shopping.SetHost(nil)
			end
			local leftWidth, rightWidth = setColumnWidths(bodyWidth, false, isStateOnly)
			if not isStateOnly then
				shoppingCard:Show()
				routeCard:ClearAllPoints()
				routeCard:SetPoint("TOPLEFT", switch, "BOTTOMLEFT", 0, -gap)
				routeCard:SetPoint("BOTTOMLEFT")
				routeCard:SetWidth(leftWidth)
			end
			refreshPoisons(plan, profession, { leftWidth, rightWidth }, isStateOnly)
			return
		end
		local shownView = profession and windowState.professionViews[profession.name]
		local professionRouteData = profession and professionRoute(profession)
		if not isStateOnly and fishingColumn and not (professionRouteData and professionRouteData.isGathering) then
			fishingColumn:Hide()
			shopping.SetHost(nil)
		end
		-- Only Fishing has History and Sessions views: a craft's history is in its Skill up and Gold making rows.
		local isHistoryView = (shownView == "history" or shownView == "sessions") and professionRouteData ~= nil and professionRouteData.isGathering or false
		local leftWidth, rightWidth = setColumnWidths(bodyWidth, isHistoryView, isStateOnly)

		local recipes = professionRouteData and Planner.recipes[profession.routeKey]
		if isStateOnly and not (professionRouteData and recipes) then return end
		if not profession then
			-- An old record has no professions until that character logs in.
			showWithoutRoute(plan.isProfessionsUnknown
				and string.format("Not saved yet. Log in on %s once.", Planner.CharacterName(plan.character))
				or "No crafting profession")
			return
		end
		if not (professionRouteData and recipes) then
			showWithoutRoute("No path for " .. profession.name .. " yet")
			return
		end
		if not isStateOnly then
			shoppingCard:SetShown(not isHistoryView)
			routeCard:ClearAllPoints()
			routeCard:SetPoint("TOPLEFT", switch, "BOTTOMLEFT", 0, -gap)
			routeCard:SetPoint("BOTTOMLEFT")
			routeCard:SetWidth(leftWidth)
		end

		local routeData = professionRouteData
		local skill = profession.rank
		-- Your log is yours: another character's or a class plan uses the data's colors.
		local skillUpLog = Planner.FollowSkillUpLog(recipes, not plan.character and not plan.isClassPlan and skill or nil)
		local ownership = Planner.CollectOwnership(plan)
		-- Skill up or Gold making, per profession; at 300 Gold making until you pick Skill up.
		local isMaxed = skill >= maxSkill
		windowState.professionViews = windowState.professionViews or {}
		local view = windowState.professionViews[profession.name]
		if routeData.isGathering then
			refreshGathering(plan, profession, routeData, isOpening, { leftWidth, rightWidth }, view == "history", isStateOnly, view == "sessions", view == "gold")
			return
		end
		if view == "gold" or (isMaxed and view ~= "path") then
			refreshGold(plan, profession, routeData, recipes, ownership, plan.character == nil, isOpening, { leftWidth, rightWidth }, isMaxed, isStateOnly)
			return
		end
		-- Ticks are kept per planned character or class, and for this character.
		local routePlanKey = plan.characterGUID or (plan.isClassPlan and ("class:" .. plan.classFile)) or "self"
		local routePlan = Planner.RoutePlan(routePlanKey, routeData.name)
		-- Your other professions, for reagents you can make in them.
		local professions = {}
		for _, other in ipairs(plan.professions) do
			if other.name ~= profession.name then professions[other.name] = { rank = other.rank or 0, max = other.max or 0 } end
		end
		-- Your goal ends the path; nil plans to the route's end, 0 is a cleared goal and plans nothing.
		local routeEnd = routeData.steps[#routeData.steps].to
		local goal = routePlan.goal and routePlan.goal < routeEnd and routePlan.goal or nil
		local pathContext = { route = routeData, recipes = recipes, skill = skill, professionMax = profession.max, professions = professions, goal = goal,
			knownRecipes = ownership.knownRecipes, stock = ownership, pathReads = {}, skillUpLog = skillUpLog }
		-- The speed button picked for this route: how much craft time weighs against gold.
		local pathSpeed
		-- Your path keeps its recipes until your own click changes it; the best path follows the prices, for the button,
		-- and keeps your swaps. A blacklisted recipe's steps and swaps wait until it is off the blacklist.
		Planner.FollowBlacklist(routePlan)
		local function readRoutePlan()
			pathSpeed = Planner.PathSpeed(routePlan)
			pathContext.secondCost, pathContext.stepCost = pathSpeed.secondCost, pathSpeed.stepCost
			pathContext.keptSpells, pathContext.keptMakes = {}, Planner.KeptMakes(routePlan.pathSteps)
			for _, saved in ipairs(routePlan.pathSteps) do pathContext.keptSpells[saved.spellID] = true end
		end
		readRoutePlan()
		pathContext.boughtReagents = routePlan.boughtReagents
		Planner.DropDoneSwaps(routePlan, skill)
		pathContext.lockedSteps = routePlan.swaps
		local recipeBySpell = {}
		for _, recipe in ipairs(recipes) do recipeBySpell[recipe.spellID] = recipe end
		-- The best path is planned with what you bought for yours as paid; your path's own money still counts it.
		local planContext = pathContext
		local function readBought()
			local boughtForPath = Planner.BoughtForPath(routePlan.pathSteps, recipeBySpell, ownership)
			planContext = pathContext
			if boughtForPath then
				planContext = {}
				for key, value in pairs(pathContext) do planContext[key] = value end
				planContext.boughtForPath, planContext.pathReads = boughtForPath, {}
			end
		end
		readBought()
		local bestSteps = bestPath(planContext, routePlanKey, "best")
		if #routePlan.pathSteps == 0 then
			Planner.SavePath(routePlan, bestSteps)
			routePlan.isNewPath = not routePlan.speed or nil
		end
		-- The path of each speed's button; yours is on the picked one.
		local speedSteps = {}
		if not isStateOnly and not isMaxed and #bestSteps > 0 then
			local isAllPlanned
			speedSteps, isAllPlanned = speedPaths.Read(pathContext, routePlanKey, pathSpeed, isOpening)
			-- A new path starts as Balanced. Once all three are planned, one that beats it takes its place; a path you had
			-- before changes only by your click.
			if isAllPlanned and routePlan.isNewPath then
				routePlan.isNewPath = nil
				speedPaths.CountCrafts(pathContext, routePlan.pathSteps, bestSteps, routePlanKey == "self")
				speedSteps[pathSpeed.key] = bestSteps
				local better = not routePlan.speed and Planner.BetterSpeed(speedSteps, skill)
				if better then
					speedPaths.Pick(routePlan, better, bestSteps, true, routePlanKey .. routeData.name)
					readRoutePlan()
					readBought()
					bestSteps = bestPath(planContext, routePlanKey, "best")
				end
				speedSteps = speedPaths.Read(pathContext, routePlanKey, pathSpeed, false)
			end
		end
		-- Each swap in the foot's menu: what it costs against the path with only the other swaps.
		local swaps = {}
		for index, swap in ipairs(routePlan.swaps or {}) do
			local otherSwaps = {}
			for otherIndex, other in ipairs(routePlan.swaps) do
				if otherIndex ~= index then otherSwaps[#otherSwaps + 1] = other end
			end
			planContext.lockedSteps = otherSwaps
			local withoutSteps = bestPath(planContext, routePlanKey, "without swap " .. index)
			swaps[#swaps + 1] = { swap = swap, recipe = recipeBySpell[swap.spellID], replaced = recipeBySpell[swap.replacedSpellID],
				cost = Planner.PathCost(bestSteps, skill) - Planner.PathCost(withoutSteps, skill) }
		end
		pathContext.lockedSteps = routePlan.pathSteps
		local steps = bestPath(pathContext, routePlanKey, "yours")
		Planner.FillPath(routePlan, steps)
		local currentStep = steps[1]
		if currentStep and routePlanKey == "self" then
			Planner.PlanStepCrafts(routePlan, currentStep, skill, ownership)
			Planner.LinkPlannedCrafts(pathContext, steps)
			-- What the path plans for this step is saved once, so its done row can show the plan beside the result. Tried
			-- once per step and planned crafts, not on every redraw.
			local planKey = currentStep.spellID .. ":" .. currentStep.to .. ":" .. tostring(currentStep.plannedCrafts)
			local money = notedPlanKey ~= planKey and (currentStep.plannedCrafts or 0) > 0 and craftMoney(currentStep.source, currentStep.reagents)
			notedPlanKey = planKey
			if money and not money.unpriced and money.sale then
				-- History counts a craft a later step uses at its AH price, so the plan does too.
				local kept = math.min(currentStep.plannedCrafts, currentStep.neededCrafts)
				local keptAndAuctionCrafts = currentStep.auctionCrafts and kept + math.min(currentStep.auctionCrafts, currentStep.plannedCrafts - kept)
				Planner.NoteStepPlan({ spellID = currentStep.spellID, from = skill, to = currentStep.to, crafts = currentStep.plannedCrafts,
					costEach = money.cost, auctionNet = money.sellsTo == "ah" and money.auctionNet or nil, restValue = money.restValue,
					auctionCrafts = keptAndAuctionCrafts, once = (currentStep.learnCost or 0) + (currentStep.toolCost or 0) })
			end
		end
		local currentRankIndex = currentStep and Planner.RankIndexForStep(routeData, currentStep)

		-- The steps of each rank. The shopping list buys for every step to the goal.
		local stepsByRank = {}
		for _, step in ipairs(steps) do
			local rankIndex = Planner.RankIndexForStep(routeData, step)
			stepsByRank[rankIndex] = stepsByRank[rankIndex] or {}
			table.insert(stepsByRank[rankIndex], step)
		end
		-- The items of each rank ahead that is learned from a book or a quest.
		local rankItems, isRankListed = {}, {}
		for _, step in ipairs(steps) do
			local rank = routeData.ranks[Planner.RankIndexForStep(routeData, step)]
			if rank.items and profession.max < rank.maxSkill and not isRankListed[rank] then
				isRankListed[rank] = true
				for _, item in ipairs(rank.items) do rankItems[#rankItems + 1] = item end
			end
		end
		local spareChance = FikaPlannerDB.settings.buysSpareReagents and Planner.spareReagentChance or 0
		local shoppingRows = Planner.ShoppingRows(steps, skill, ownership, nil, rankItems, spareChance)
		checkListings(shoppingRows, bestSteps)
		if not routePlanKey:match("^class:") then Planner.SaveProfessionNeeds(plan.characterGUID, routeData.name, shoppingRows) end
		local isOwnPlan = plan.character == nil
		local spikes = Planner.PathPriceSpikes(steps, skill, shoppingRows, isStateOnly)
		local isGoalCleared = goal == 0
		-- A cleared goal asks for nothing, not even the next rank at a trainer.
		local barState = not isGoalCleared and Planner.ActionBarState({ route = routeData, profession = profession, level = plan.level, steps = steps,
			currentStep = currentStep, rows = shoppingRows, skill = skill, isOwnPlan = isOwnPlan, pathContext = pathContext }) or nil
		-- The skill the crafts stop at by themselves (Planner.CraftStep), for the line over the button.
		if barState and barState.mode == "craft" and currentStep then
			barState.stopSkill, barState.skillNow, barState.skillMax, barState.step = math.min(currentStep.to, profession.max), skill,
				profession.max, barState.step or currentStep
		end
		current = { route = routeData, profession = profession, skill = skill, routePlan = routePlan, currentStep = currentStep,
			isOwnPlan = isOwnPlan, bestSteps = bestSteps, goalSkill = goal or routeEnd, isGoalCleared = isGoalCleared, barState = barState,
			ownership = ownership, steps = steps, rows = shoppingRows, pathOwner = routePlanKey .. routeData.name }
		if isStateOnly then return end

		-- The open step: the one clicked last, else the current one; "none" after a click closed it.
		local openKey = windowState.stepByRoute[routeData.name]
		local isNoneOpen = openKey == "none"
		local isOpenKeyShown = false
		for _, step in ipairs(steps) do
			if Planner.StepKey(step) == openKey then isOpenKeyShown = true end
		end
		-- A step whose range moved (its AH count changed) stays open: the same recipe, its run nearest the old start.
		local goneSpell, goneFrom = nil, nil
		if not isOpenKeyShown and openKey then goneSpell, goneFrom = tostring(openKey):match("^(%d+):(%d+)$") end
		goneSpell, goneFrom = tonumber(goneSpell), tonumber(goneFrom)
		if goneSpell then
			local nearest
			for _, step in ipairs(steps) do
				if step.spellID == goneSpell and (not nearest or math.abs(step.from - goneFrom) < math.abs(nearest.from - goneFrom)) then nearest = step end
			end
			if nearest then openKey, isOpenKeyShown = Planner.StepKey(nearest), true end
		end
		-- A step gone from the path (its recipe blocked) leaves the step that now covers its skill open.
		if goneFrom and not isOpenKeyShown then
			for _, step in ipairs(steps) do
				if step.from <= goneFrom and goneFrom < step.to then openKey, isOpenKeyShown = Planner.StepKey(step), true end
			end
		end
		if not isOpenKeyShown then openKey = currentStep and Planner.StepKey(currentStep) end
		if isNoneOpen then openKey = nil end
		windowState.stepByRoute[routeData.name] = isNoneOpen and "none" or openKey

		-- The rows: the ranks you are done with folded, with what you crafted in them; then each rank still to go with
		-- its steps, the current one with what you crafted in it first, down to the gold line at your skill.
		local rows, openStep = {}, nil
		local planTotal, planHasCost = 0, false
		-- How the crafts still to go are sold, per item in path order: AH up to the step's AH crafts, the rest its rest way.
		local sell = { goal = goal or routeEnd, items = {}, totals = { 0, 0, 0 } }
		local sellItemByID = {}
		local sellWayIndex = { ah = 1, vendor = 2, de = 3 }
		-- What a later step uses (bolts) is kept, not sold.
		local function addSell(step, crafts)
			crafts = crafts - (step.neededCrafts or 0)
			if crafts <= 0 then return end
			local money = step.money or {}
			local atAuction = money.sellsTo == "ah" and math.min(step.auctionCrafts or 0, crafts) or 0
			-- No sale price yet (the item not loaded): a vendor, like the rest of an AH item without a rest way.
			local restIndex = sellWayIndex[money.sellsTo ~= "ah" and money.sellsTo or money.restWay] or 2
			local itemKey = step.itemID or step.spellID
			local item = sellItemByID[itemKey]
			if not item then
				item = { step = step, counts = { 0, 0, 0 } }
				sellItemByID[itemKey] = item
				sell.items[#sell.items + 1] = item
			end
			item.counts[1], sell.totals[1] = item.counts[1] + atAuction, sell.totals[1] + atAuction
			item.counts[restIndex] = item.counts[restIndex] + crafts - atAuction
			sell.totals[restIndex] = sell.totals[restIndex] + crafts - atAuction
		end
		local barHighlight = barState and barState.highlight
		local history = doneHistory(plan, profession)
		local doneOpenKey = openDoneKey(routeData.name)
		-- What a step or rank costs to buy: a dim cart and the gold, under or left of its profit.
		local function spendText(spend)
			return Style.GlyphText("cart", "textDim") .. " " .. Style.Colorize("textDim", Style.GoldText(spend, "plain"))
		end
		-- Each step's reagents at their buy price, read once for its rank's sum and its row.
		local buyMoneyOf = {}
		for rankIndex, rank in ipairs(routeData.ranks) do
			local isDone = currentRankIndex == nil or rankIndex < currentRankIndex
			local rankSteps = stepsByRank[rankIndex] or {}
			local section = history and history.ranks[rankIndex]
			local from = rankIndex == 1 and 1 or routeData.ranks[rankIndex - 1].maxSkill
			if isDone and section then
				local isExpanded = isDoneSectionExpanded(routeData.name, rankIndex)
				rows[#rows + 1] = doneSectionRow(rankIndex, rank.name, historyRange(from, math.max(from, math.min(rank.maxSkill, skill))), section, isExpanded)
				if isExpanded then doneRowsOf(rows, rankIndex, section, routeData, doneOpenKey) end
			end
			if not isDone and #rankSteps > 0 then
				local gate = Planner.RankGate(rank, profession, plan.level)
				-- What you crafted in this rank folds like a past rank. Its own key, so it folds again once the rank is
				-- past. Above an untrained rank, since its training is what to do next; else under it, before the steps.
				local function addDoneRows()
					if section then
						local isExpanded = isDoneSectionExpanded(routeData.name, "now")
						rows[#rows + 1] = doneSectionRow("now", "Done", historyRange(from, math.max(from, skill)), section, isExpanded)
						if isExpanded then doneRowsOf(rows, "now", section, routeData, doneOpenKey) end
					end
					if history and history.done.crafts > 0 then rows[#rows + 1] = { kind = "now", key = "now", skill = skill } end
				end
				local isDoneAbove = rankIndex == currentRankIndex and gate.state ~= "trained"
				if isDoneAbove then addDoneRows() end
				local trainer = Planner.FirstTrainer(routeData, rank)
				local metaText, metaColor, metaGlyph = rankMeta(rank, trainer, gate)
				local total, hasCost, spend = 0, false, 0
				for _, item in ipairs(gate.state ~= "trained" and rank.items or {}) do
					local unitPrice = Planner.BuyPrice(item.itemID, item.vendor, item.vendorPrice)
					if unitPrice then total, hasCost, spend = total + unitPrice * item.count, true, spend + unitPrice * item.count end
				end
				for _, step in ipairs(rankSteps) do
					local cost = Planner.StepCost(step, skill)
					if cost then total, hasCost = total + cost, true end
					local buyMoney = craftMoney(step.source, step.reagents)
					buyMoneyOf[step] = buyMoney
					spend = spend + (Planner.StepSpend(step, skill, not buyMoney.unpriced and buyMoney.cost or nil) or 0)
				end
				if hasCost then planTotal, planHasCost = planTotal + total, true end
				rows[#rows + 1] = { kind = "rank", key = "rank:" .. rank.name, rank = rank, trainer = trainer, steps = rankSteps,
					metaText = metaText, metaColor = metaColor, metaGlyph = metaGlyph, costText = hasCost and costText(total) or nil,
					spendText = hasCost and spend > 0 and spendText(spend) or nil,
					metaPlace = gate.state == "ready" and rank.learnBy ~= "book" and trainer.x and trainer or nil,
					metaPlaces = gate.state == "ready" and Planner.TrainerPlaces(routeData, rank) or nil,
					highlight = barHighlight == "rank" and rank == Planner.NextRank(routeData, profession.max) and "gold" or nil }
				if rankIndex == currentRankIndex and not isDoneAbove then addDoneRows() end
				for _, step in ipairs(rankSteps) do
					local key = Planner.StepKey(step)
					local isCurrent = step == currentStep
					local isOpen = key == openKey
					if isOpen then openStep = step end
					addSell(step, Planner.CraftsLeft(step, skill))
					local stepCost = Planner.StepCost(step, skill)
					local buyMoney = buyMoneyOf[step] or craftMoney(step.source, step.reagents)
					local stepSpend = Planner.StepSpend(step, skill, not buyMoney.unpriced and buyMoney.cost or nil)
					local warning = stepCost and reagentWarning(step, skill, buyMoney)
					local stepCostText = costText(stepCost)
					rows[#rows + 1] = { kind = "step", key = key, step = step, skill = skill, isCurrent = isCurrent, isOpen = isOpen and not isHistory,
						costText = stepCostText, spendText = stepSpend and stepSpend > 0 and spendText(stepSpend) or nil, reagentWarning = warning, isPriceSpike = spikes.byStep[key] ~= nil, priceSpikes = spikes.byStep[key],
						isNoneOnAuction = Planner.AuctionListingState(step.itemID) ~= nil,
						isEndEdited = Planner.IsStepEndEdited(routePlan, step),
						craftsText = isCurrent and step.plannedCrafts == 0 and Style.Colorize("amber", "×0")
							or ("×" .. (isCurrent and Planner.CraftsLeft(step, skill) or step.crafts)),
						timeText = Planner.CraftsLeft(step, skill) > 0 and Planner.CraftTimeText(Planner.StepSeconds(step, skill)) or nil,
						highlight = (barHighlight == "step" and isCurrent) and "craft" or isOpen and "open" or nil }
				end
			end
		end

		-- Under the last step: where the goal ends the path, that it is reached, or that there is none.
		if goal and skill < routeEnd then
			local goalText = isGoalCleared and "No goal" or ("Goal " .. goal .. (skill >= goal and " reached" or ""))
			rows[#rows + 1] = { kind = "goal", key = "goal", text = goalText .. " · Show the rest to " .. routeEnd }
		end

		-- The open step's Instead rows.
		local options, unpricedOptionNames, blockedOptionRecipes
		local unpaidMakes
		if openStep and not isHistory then
			options, unpricedOptionNames, blockedOptionRecipes = stepOptions(pathContext, steps, openStep)
			unpaidMakes = Planner.UnpaidMakes(pathContext, openStep)
		end
		local bestChanges, changesGain = Planner.PathChanges(steps, bestSteps, skill), 0
		local comparedSteps = steps
		if planContext ~= pathContext and #bestChanges > 0 then
			comparedSteps = speedPaths.ToCompare(planContext, routePlan.pathSteps, steps, routePlanKey == "self")
			bestChanges = Planner.PathChanges(comparedSteps, bestSteps, skill)
		end
		local hasUnpricedChange = false
		for _, change in ipairs(bestChanges) do
			changesGain = changesGain + (change.gain or 0)
			hasUnpricedChange = hasUnpricedChange or change.best.money.unpriced ~= nil
		end
		-- Switch to better path: shows when the planner's score is better by an amount to choose by, and it earns that much
		-- more or saves a minute. Not to a step without a price: its gold is not known.
		local bestGain = #bestChanges > 0 and not hasUnpricedChange and bestSteps.score + Planner.smallGold <= comparedSteps.score
			and Planner.PathGainText(comparedSteps.seconds - bestSteps.seconds, comparedSteps.cost - bestSteps.cost) or nil
		-- Settings never change your path: where it uses a recipe they leave out, Update path shows, whatever it costs.
		local followGain
		for _, change in ipairs(bestChanges) do
			local broken = change.yours and Planner.SettingsBreak(pathContext, change.yours, change.from, change.to)
			change.reason = broken and settingsBreakText(broken)
			if broken then followGain = changesGain end
		end
		current.isYoursKept = not followGain and not bestGain

		local blacklistedRecipes, changedRecipes = {}, {}
		for _, recipe in ipairs(recipes or {}) do
			if FikaPlannerDB.blockedRecipes[recipe.spellID] then blacklistedRecipes[#blacklistedRecipes + 1] = recipe end
			if FikaPlannerDB.auctionSalesByRecipe[recipe.spellID] then changedRecipes[#changedRecipes + 1] = recipe end
		end
		-- The open step's panel inside its row.
		local openData
		if openStep and not isHistory then
			local isCurrent = openStep == currentStep
			local openCrafts = isCurrent and Planner.CraftsLeft(openStep, skill) or openStep.crafts
			local countData = auctionCountData(openStep.source, openCrafts, openStep.auctionCrafts or 0)
			local openKeyNow = Planner.StepKey(openStep)
			-- The title's money is the row's: the same number open and closed, its warning too.
			local openMoneyText, openWarning
			for _, row in ipairs(rows) do
				if row.isOpen then openMoneyText, openWarning = row.costText, row.reagentWarning end
			end
			openData = { key = openKeyNow, step = openStep, skill = skill, stock = ownership, crafts = openCrafts, routeData = routeData,
				priceSpikes = spikes.byStep[openKeyNow],
				moneyText = openMoneyText, reagentWarning = openWarning,
				auctionCrafts = countData.auctionCrafts, defaultAuctionCount = countData.defaultAuctionCount, onAuctionCount = countData.onAuctionCount, onAuctionStep = countData.onAuctionStep,
				options = options, unpricedOptionNames = unpricedOptionNames, blockedOptionRecipes = blockedOptionRecipes, unpaidMakes = unpaidMakes,
				onUseOption = function(option) actions.SwapOption(openStep, option) end, onToggleBlocked = actions.ToggleBlocked,
				onStepEnd = function(to) actions.SetStepEnd(openStep, to) end, isEndEdited = Planner.IsStepEndEdited(routePlan, openStep),
				autoTo = Planner.StepAutoEnd(routePlan, openStep), goal = goal or routeEnd,
				maxEnd = math.min(openStep.colors and openStep.colors.gray or openStep.to, goal or routeEnd),
				isAlternatives = alternativesShown[openKeyNow] or false,
				onToggleAlternatives = function(isShown) actions.ShowAlternatives(openKeyNow, isShown) end,
				isAllOptionsShown = allOptionsShown[openKeyNow], onToggleOptions = actions.ToggleOptions }
		end
		-- The picked button shows your own path, so its numbers are those of the steps under it.
		local speeds
		if not isMaxed and not isHistory and currentStep then
			-- The ranks' own costs are the same for every path.
			local ranksCost = planTotal - Planner.PathCost(steps, skill)
			speeds = { skill = skill, ranksCost = ranksCost }
			for index, speed in ipairs(Planner.pathSpeeds) do
				local isPicked = speed == pathSpeed
				-- Not planned yet: no numbers for a frame.
				local path = isPicked and steps or speedSteps[speed.key]
				speeds[index] = path and Planner.SpeedNumbers(path, skill, ranksCost) or {}
				speeds[index].key, speeds[index].isPicked, speeds[index].steps = speed.key, isPicked, path
				local pathSteps = isPicked and routePlan.pathSteps or path and cachedPaths["speed " .. speed.key].pathSteps
				if path and planContext ~= pathContext and pathSteps then
					speeds[index].comparedCost = Planner.PathCost(speedPaths.ToCompare(planContext, pathSteps, path, routePlanKey == "self"), skill) + ranksCost
				end
			end
			Planner.HideWorseSpeeds(speeds)
		end
		if isHistory then
			refreshHistory(plan, profession, routeData, { leftWidth, rightWidth }, false)
		else
			route.Refresh(rows, { openData = openData,
				isOpening = isOpening, openKey = openKey, bestGain = bestGain, followGain = followGain, bestChanges = bestChanges, stock = ownership, skill = skill,
				view = "path", routeData = routeData,
				blacklistedRecipes = blacklistedRecipes, changedRecipes = changedRecipes, professionName = profession.name,
				speeds = speeds, goal = not isMaxed and (goal or routeEnd) or nil, goalMin = math.min(skill, routeEnd), routeEnd = routeEnd, swaps = swaps,
				planTotalText = planHasCost and costText(planTotal) or nil,
				sell = sellShown(sell),
				doneTotalText = history and history.done.crafts > 0 and costText(history.done.spent - history.done.madeBack) or nil,
				donePlanText = history and planText(history.done),
			}, leftWidth)
		end
		if isHistory then return end
		-- The Craft rows' switches, only for a shown list: what your path costs with each made reagent bought, or each
		-- bought one made again.
		local makeSwitches = routePlanKey == "self" and Planner.MakeSwitches(steps, routePlan.boughtReagents, pathContext) or {}
		if #makeSwitches > 0 then
			local yoursCost = Planner.PathCost(steps, skill)
			for _, makeSwitch in ipairs(makeSwitches) do
				local otherCost = Planner.PathCost(Planner.PathOtherWay(pathContext, routePlan, recipeBySpell, makeSwitch.make, not makeSwitch.isOn,
					function(otherContext, name) return bestPath(otherContext, routePlanKey, name) end), skill)
				makeSwitch.saving, makeSwitch.pathCost = makeSwitch.isOn and otherCost - yoursCost or yoursCost - otherCost, yoursCost
			end
		end
		-- A made reagent's Craft row gets its switch; one you buy instead gets a Craft row of its own, switched off.
		local shownRows = {}
		for _, row in ipairs(shoppingRows) do shownRows[#shownRows + 1] = row end
		for _, makeSwitch in ipairs(makeSwitches) do
			local make = makeSwitch.make
			makeSwitch.onToggle = function(isOn)
				Planner.SetReagentMade(routePlan, recipeBySpell, make, isOn)
				Planner.RefreshWindow()
			end
			local madeRow
			for _, row in ipairs(shoppingRows) do
				if makeSwitch.isOn and row.itemID == make.itemID and row.make then madeRow = row end
			end
			if not makeSwitch.isOn then
				madeRow = { itemID = make.itemID, name = make.name, need = 0, toMake = 0, have = 0, bags = 0, bank = 0, buy = 0, inMail = 0,
					section = "craft", make = make }
				shownRows[#shownRows + 1] = madeRow
			end
			if madeRow then madeRow.makeSwitch = makeSwitch end
		end
		refreshShopping(ownership, shownRows, barState, rightWidth, nil,
			rangeText(steps, skill),
			#steps > 0 and shoppingTooltip(steps, skill, FikaPlannerDB.settings.buysSpareReagents and Planner.spareReagentChance or 0) or nil,
			nil, nil, isOwnPlan, "path:" .. routeData.name)
	end
	-- The session panels and the cast button hide after the redraw, only when it did not show them: hidden and shown
	-- again a session timer starts over, and a click in progress is lost.
	refreshTab = function(plan, isStateOnly)
		if isStateOnly then return drawTab(plan, true) end
		local parts = { livePanel, fishingCast, pastArea }
		local showCounts = {}
		for index, part in pairs(parts) do showCounts[index] = part.showCount end
		drawTab(plan, false)
		for index, part in pairs(parts) do
			if part.showCount == showCounts[index] then part:Hide() end
		end
	end
	return refreshTab
end
