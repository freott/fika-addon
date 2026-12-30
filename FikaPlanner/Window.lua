-- The main window (/fp): title bar, the plan picker, the tab bar and the tabs. Also the plan: the class,
-- spec and professions every tab plans for.

local _, Planner = ...
local Style = Planner.Style
-- content: the planner in the window, left of it menuArea for Fika's menu. Another Fika page takes content's place.
local content, menuArea
local mainFrame, planTabSegment, accountTabSegment, toolsButton, header
local tabs = {}
local selectedTabIndex = 1
-- Which window opened the planner ("profession", "auctionHouse", "vendor" or "trainer"); nil when the player opened
-- it. Only an automatic open closes again with its window.
local autoOpenedBy
-- True while the window stands next to the profession window or the AH instead of at its own place.
local isPlacedBeside = false
-- The frame that shows the window that opens only as wide as it is now, on expand and shrink (Planner.SwitchWindow).
local switchClip
-- The three columns need the base size; smaller cuts step names and runs text into the controls.
-- One size, no resize: only the Scale slider and the mini planner make it smaller.
local windowWidth, windowHeight = 1400, 960
Planner.windowHeight = windowHeight
-- How much of the window's width Fika's menu has now: 0 while it is folded in.
local menuWidth = 0
-- Whether the menu is out, or folding out.
local isMenuOut = false
local setMenuShown
local menuAnimator = CreateFrame("Frame", "ForeverPlannerMenuFold")
-- The window gets a new place or scale: a fold still running holds the old ones, so it ends now.
local function endMenuFold()
	if menuAnimator:GetScript("OnUpdate") then setMenuShown(isMenuOut) end
end
local minScale, maxScale = 0.6, 1.25
local scaleSlider
Planner.windowOpenCount = 0

----------------------------------------------------------------------------------------------------
-- The plan
----------------------------------------------------------------------------------------------------
-- Per logged-in character: whom to plan for (another saved character by GUID, or a class without a
-- character, or nil for this character) and the routes planned without the profession.
function Planner.PlanSettings(guid)
	local plans = FikaPlannerDB.settings.plans
	guid = guid or UnitGUID("player")
	plans[guid] = plans[guid] or { plannedRoutes = {} }
	return plans[guid]
end

-- Whose gear picks a plan has: the planned character's, or a class plan's own ("class:ROGUE"), so what you look at for a
-- class never lands on your character's list. Nil for this character.
function Planner.GearPlanKey(plan)
	return plan.characterGUID or (plan.isClassPlan and "class:" .. plan.classFile) or nil
end

-- Per logged-in character: what the window showed when it closed, so it opens the same way after a close or
-- a reload. A step or band is kept by what it is, not by its place in the list, so new data cannot shift it.
function Planner.WindowState()
	local planSettings = Planner.PlanSettings()
	if not planSettings.window then
		planSettings.window = { tabIndex = 1, stepByRoute = {} }
	end
	return planSettings.window
end

-- Plans for this character, for a saved character (characterGUID) or for a class (classFile).
function Planner.SelectPlan(characterGUID, classFile)
	local planSettings = Planner.PlanSettings()
	planSettings.characterGUID, planSettings.classFile = characterGUID, classFile
	Planner.planVersion = Planner.planVersion + 1
	-- The picked steps and bands were for the other plan.
	local windowState = Planner.WindowState()
	windowState.stepByRoute = {}
	windowState.gearLevel, windowState.consumablesBandMinLevel = nil, nil
	windowState.simSlot, windowState.simBiome = nil, nil
	local character = characterGUID and FikaPlannerDB.characters[characterGUID]
	-- Gear for the planned character goes in the mail to them, unless the player typed another name: only an empty
	-- box or the name a plan put there changes. An old record has no last name.
	local db = FikaPlannerDB
	local hasFullName = not character or character.fullName ~= nil
	if hasFullName and (db.mailRecipient == nil or db.mailRecipient == db.planMailRecipient) then
		db.mailRecipient = character and character.fullName or nil
		db.planMailRecipient = db.mailRecipient
	end
	Planner.RefreshWindow()
end

-- "Kara Dunn": names on this client have a first and a last name, and UnitName returns them apart.
function Planner.PlayerFullName()
	return NameUtil.FormatUnitNameForDisplay("player")
end

-- A saved character's name: first and last name, or the first name alone in an old record.
function Planner.CharacterName(character)
	return character.fullName or character.name or "?"
end

-- Whether a typed name is this character, whatever the case or the separator between the two names.
function Planner.IsThisCharacter(name)
	local function normalized(text) return (text:lower():gsub("[%s%-]", "")) end
	return name ~= "" and normalized(name) == normalized(Planner.PlayerFullName())
end

function Planner.ClassName(classFile)
	return LOCALIZED_CLASS_NAMES_MALE[classFile] or classFile
end

-- The class icon atlas, or nil when this client has none for the class.
function Planner.ClassAtlas(classFile)
	local classAtlas = classFile and GetClassAtlas(classFile:lower())
	return classAtlas and C_Texture.GetAtlasInfo(classAtlas) and classAtlas or nil
end

function Planner.SetClassIcon(texture, classFile)
	local classAtlas = Planner.ClassAtlas(classFile)
	if classAtlas then texture:SetAtlas(classAtlas) else texture:SetTexture("Interface\\Icons\\INV_Misc_Book_11") end
end

-- A round class icon in a ring of the class color, for sizes up to 32: our own small pictures (tools/class-badges.py). The
-- game's icons look jagged that small, it shrinks them without smoothing.
function Planner.CreateClassIcon(parent, ringSize)
	local ring = parent:CreateTexture(nil, "ARTWORK", nil, 1)
	ring:SetSize(ringSize, ringSize)
	function ring:SetClass(classFile)
		self:SetTexture(Style.media .. "classes\\" .. (classFile or "warrior"):lower())
	end
	return ring
end

-- The same icon inside a text.
function Planner.ClassIconText(classFile, size)
	return "|T" .. Style.media .. "classes\\" .. (classFile or "warrior"):lower() .. ":" .. size .. ":" .. size .. "|t"
end

-- A character as a tooltip's first line: the class icon and the name in the class color. Shaman blue and warlock purple
-- are lighter, for contrast.
local titleColors = { SHAMAN = "ff5aa5f7", WARLOCK = "ff9c9df4" }
function Planner.CharacterTitle(classFile, name)
	local classColor = RAID_CLASS_COLORS[classFile] or { r = 1, g = 1, b = 1 }
	local hex = titleColors[classFile] or string.format("ff%02x%02x%02x", classColor.r * 255 + 0.5, classColor.g * 255 + 0.5, classColor.b * 255 + 0.5)
	return Planner.ClassIconText(classFile, 18) .. " |c" .. hex .. name .. "|r"
end

function Planner.SortedRouteKeys()
	local routeKeys = {}
	for routeKey in pairs(Planner.routes) do routeKeys[#routeKeys + 1] = routeKey end
	table.sort(routeKeys)
	return routeKeys
end

local function routeKeyForSkillLine(skillLine)
	for routeKey, route in pairs(Planner.routes) do
		if route.skillLine == skillLine then return routeKey end
	end
end

-- The spec from the specialization API, or else the talent tree with the most points: Forever keeps
-- the three Classic trees, read into the export by CollectState.
function Planner.DetectSpecName()
	-- The game's own character frame trusts the spec only where spec selection is on for the class.
	local specInfo = C_SpecializationInfo or {}
	local isSpecSelectionEnabled = specInfo.IsSpecSelectionEnabled and specInfo.IsSpecSelectionEnabled(select(3, UnitClass("player")))
	local specIndex = isSpecSelectionEnabled and specInfo.GetSpecialization and specInfo.GetSpecialization()
	if specIndex and specIndex > 0 then return select(2, specInfo.GetSpecializationInfo(specIndex)) end
	-- The saved talents are the last character's until this one's state is read, 5 s after login.
	local talents = FikaPlannerDB.class == select(2, UnitClass("player")) and FikaPlannerDB.talents or nil
	local bestTreeName, bestPoints = nil, 0
	for _, group in ipairs(talents and talents.groups or {}) do
		if group.group == talents.activeGroup then
			for _, tree in ipairs(group.trees) do
				if tree.points > bestPoints then bestTreeName, bestPoints = tree.name, tree.points end
			end
		end
	end
	return bestTreeName
end

-- The other saved characters, highest level first. Characters are saved account wide, by GUID. A record without a
-- name never had a full snapshot.
function Planner.OtherCharacters()
	local thisGUID, others = UnitGUID("player"), {}
	for guid, character in pairs(FikaPlannerDB.characters) do
		if guid ~= thisGUID and character.class and character.level and (character.fullName or character.name) then
			others[#others + 1] = { guid = guid, character = character }
		end
	end
	table.sort(others, function(left, right)
		if left.character.level ~= right.character.level then return left.character.level > right.character.level end
		return Planner.CharacterName(left.character) < Planner.CharacterName(right.character)
	end)
	return others
end

-- Whom every tab plans for: class, spec, level and professions (a planned one starts at skill 0 with no cap).
-- plan.character is the saved record of another character; its gear, bags and bank give the "have" counts.
function Planner.ResolvePlan(isLoggedInCharacter)
	local planSettings = Planner.PlanSettings()
	local character = not isLoggedInCharacter and planSettings.characterGUID and FikaPlannerDB.characters[planSettings.characterGUID]
	local plan, sourceProfessions
	if character then
		plan = {
			character = character, characterGUID = planSettings.characterGUID, shownClass = character.class,
			classFile = character.class, specName = character.specName, level = character.level,
			plannedRoutes = Planner.PlanSettings(planSettings.characterGUID).plannedRoutes,
			isProfessionsUnknown = character.professions == nil,
		}
		sourceProfessions = character.professions or {}
	else
		local _, detectedClass = UnitClass("player")
		plan = {
			shownClass = detectedClass, classFile = not isLoggedInCharacter and planSettings.classFile or detectedClass,
			specName = (isLoggedInCharacter or not planSettings.classFile)
				and (Planner.DetectSpecName() or Planner.TalentPlanSpecName(detectedClass)) or nil,
			isClassPlan = not isLoggedInCharacter and planSettings.classFile ~= nil,
			level = UnitLevel("player"), plannedRoutes = planSettings.plannedRoutes,
		}
		sourceProfessions = Planner.ReadProfessions()
	end
	plan.professions = {}
	local learnedRouteKeys = {}
	for _, profession in ipairs(sourceProfessions) do
		-- A secondary profession gets a card once it has a route (Cooking).
		local routeKey = routeKeyForSkillLine(profession.skillLine)
		if profession.isPrimary or routeKey then
			plan.professions[#plan.professions + 1] = {
				name = profession.name, icon = profession.icon, rank = profession.rank, max = profession.max, routeKey = routeKey,
			}
			if routeKey then learnedRouteKeys[routeKey] = true end
		end
	end
	for _, routeKey in ipairs(Planner.SortedRouteKeys()) do
		if plan.plannedRoutes[routeKey] and not learnedRouteKeys[routeKey] then
			local route = Planner.routes[routeKey]
			plan.professions[#plan.professions + 1] = {
				name = route.name, icon = route.icon, rank = 0, max = 0, routeKey = routeKey, isPlanned = true,
			}
		end
	end
	-- A rogue's poisons get their own card: no skill route, the poisons to carry (Poisons.lua).
	if Planner.HasPoisonsCard(plan) and not plan.isProfessionsUnknown then
		plan.professions[#plan.professions + 1] = { name = Planner.poisons.name, icon = Planner.poisons.icon, rank = 0, max = 0, isPoisons = true,
			isPlanned = plan.isClassPlan }
	end
	return plan
end

-- "Level 21 Enhancement Shaman", or "Level 21 Shaman" without a spec.
local function levelClassText(level, specName, classFile)
	return string.format("Level %d %s%s", level, specName and (specName .. " ") or "", Planner.ClassName(classFile))
end

-- "Plan for" is on the logged-in character, not on another one or a class.
function Planner.IsPlanForThisCharacter()
	local planSettings = Planner.PlanSettings()
	return not planSettings.characterGUID and not planSettings.classFile
end

-- For a button that is about the logged-in character: "Plan for" goes back to it.
function Planner.PlanForThisCharacter()
	if not Planner.IsPlanForThisCharacter() then Planner.SelectPlan(nil, nil) end
end

-- The "Plan for" menu: this character, the other saved characters, then the class plans without a character.
function Planner.FillPlanForMenu(menu)
	local planSettings = Planner.PlanSettings()
	local _, detectedClass = UnitClass("player")
	menu:AddRadio("This character", Planner.IsPlanForThisCharacter(), function() Planner.SelectPlan(nil, nil) end,
		{ detail = levelClassText(UnitLevel("player"), nil, detectedClass), atlas = Planner.ClassAtlas(detectedClass) })
	local others = Planner.OtherCharacters()
	if #others > 0 then menu:AddCaption("Your other characters") end
	for _, other in ipairs(others) do
		local character = other.character
		menu:AddRadio(Planner.CharacterName(character), planSettings.characterGUID == other.guid,
			function() Planner.SelectPlan(other.guid, nil) end,
			{ detail = levelClassText(character.level, nil, character.class), atlas = Planner.ClassAtlas(character.class) })
	end
	local classFiles = {}
	for classFile in pairs(Planner.gearPlanBuilders) do classFiles[#classFiles + 1] = classFile end
	table.sort(classFiles)
	if #classFiles > 0 then menu:AddCaption("Class plans") end
	for _, classFile in ipairs(classFiles) do
		menu:AddRadio("Any " .. Planner.ClassName(classFile), planSettings.classFile == classFile,
			function() Planner.SelectPlan(nil, classFile) end, { atlas = Planner.ClassAtlas(classFile) })
	end
end

-- The plan picker, on the window's tab bar and at the top of the mini planner: the class icon, the name in its class
-- color, the level, a chevron; a click opens the "Plan for" menu. Its tooltip has the level, the spec and when another
-- character was saved. maxWidth: for the mini, without the level. The full window's follows its tabs (refreshHeader).
local minPickerNameWidth, pickerLeft, tabGap = 60, 16, 8
function Planner.CreatePlanPicker(parent, maxWidth)
	local picker = CreateFrame("Button", nil, parent)
	picker:SetHeight(28)
	Style.RoundedBorder(picker, Style.radius.control, "white", 0.10)
	Style.AddHighlight(picker, 0.06)
	picker.classIcon = picker:CreateTexture(nil, "ARTWORK")
	picker.classIcon:SetSize(18, 18)
	picker.classIcon:SetPoint("LEFT", 6, 0)
	picker.value = Style.Text(picker, Style.size.body, "text")
	picker.value:SetPoint("LEFT", 30, 0)
	picker.value.mayShorten = true
	picker.maxWidth = maxWidth
	if not maxWidth then
		picker.level = Style.Text(picker, Style.size.body, "textDim")
		picker.level:SetPoint("LEFT", picker.value, "RIGHT", 6, 0)
	end
	picker.chevron = Style.Glyph(picker, "chevron", 12, "textDim")
	picker.chevron:SetPoint("RIGHT", -8, 0)
	Style.AttachMenu(picker, Planner.FillPlanForMenu, "TOPLEFT", "BOTTOMLEFT", -4)
	Style.SetTooltip(picker, function(self) return self.tooltipTitle, self.tooltipText end)
	function picker:Fill(plan)
		local planSettings = Planner.PlanSettings()
		-- A class plan shows that class, at this character's level.
		local pickerClass = planSettings.classFile or plan.shownClass
		self.classFile = pickerClass
		Planner.SetClassIcon(self.classIcon, pickerClass)
		local character = plan.character
		local name = character and Planner.CharacterName(character)
			or planSettings.classFile and ("Any " .. Planner.ClassName(planSettings.classFile)) or Planner.PlayerFullName()
		-- Measured without the width of the name before it.
		self.value:SetWidth(0)
		self.value:SetText(name)
		local classColor = RAID_CLASS_COLORS[pickerClass]
		if classColor then self.value:SetTextColor(classColor.r, classColor.g, classColor.b) else Style.SetTextColor(self.value, "text") end
		-- A class plan has no spec.
		self.tooltipTitle = levelClassText(plan.level, not planSettings.classFile and plan.specName or nil, pickerClass)
		-- A name past the room (maxWidth, in the full window set by refreshHeader) ends in "...", the hover has it whole.
		local otherWidth = 30 + 8 + 12 + 8
		if self.level then
			self.level:SetText(tostring(plan.level))
			otherWidth = otherWidth + 6 + math.ceil(self.level:GetStringWidth())
		end
		local fullWidth = math.ceil(self.value:GetStringWidth())
		local nameWidth = math.min(fullWidth, math.max(minPickerNameWidth, self.maxWidth - otherWidth))
		if nameWidth < fullWidth then
			self.value:SetWidth(nameWidth)
			self.tooltipTitle = name .. ": " .. self.tooltipTitle
		end
		self:SetWidth(nameWidth + otherWidth)
		self.tooltipText = character and character.savedAt and ("Saved " .. Planner.SavedAgoText(character.savedAt)) or nil
	end
	return picker
end

----------------------------------------------------------------------------------------------------
-- Header: the plan picker, then the plan tabs; the account tabs on the right
----------------------------------------------------------------------------------------------------
local function createHeader()
	header = CreateFrame("Frame", nil, content)
	header:SetPoint("TOPLEFT", 0, -42)
	header:SetPoint("TOPRIGHT", 0, -42)
	header:SetHeight(36)
	local baseLine = Style.Hairline(header, 0.1)
	baseLine:SetPoint("BOTTOMLEFT", 16, 0)
	baseLine:SetPoint("BOTTOMRIGHT", -16, 0)

	header.planFor = Planner.CreatePlanPicker(header)
	header.planFor:SetPoint("LEFT", pickerLeft, 0)

	-- The AH scan, in the title bar left of "Scale": how old Auctionator's last full scan is, and at the AH a Scan
	-- (one per 15 minutes); while it runs, its progress. The tab bar has no room for it.
	local scan = CreateFrame("Frame", nil, content)
	scan:SetHeight(24)
	scan:SetPoint("RIGHT", scaleSlider.label, "LEFT", -20, 0)
	header.scan = scan
	scan.clock = Style.Glyph(scan, "clock", 14, "textDim")
	scan.clock:SetPoint("LEFT")
	scan.text = Style.Text(scan, Style.size.caption, "textDim")
	scan.text:SetPoint("LEFT", 20, 0)
	scan.bar = Style.Bar(scan, 6, "gold")
	scan.bar:SetWidth(90)
	scan.percent = Style.Text(scan, Style.size.caption, "text")
	scan.button = Style.Button(scan, "Scan", "quiet", function() Planner.StartAuctionatorScan() end, nil, 24)
	Style.SetTooltip(scan.button, function()
		local wait = Planner.ScanWait()
		if wait > 0 then return "Scan", "AH allows one full scan per 15 minutes. Next in " .. math.ceil(wait / 60) .. " min." end
	end)
end

-- The title bar's AH scan part, alone: a scan's progress and the AH opening redraw only this.
function Planner.RefreshAuctionScan()
	if not header then return end
	local scan = header.scan
	local progress = Planner.scanProgress
	local isScanning = progress ~= nil
	scan.clock:SetShown(not isScanning)
	scan.bar:SetShown(isScanning)
	scan.percent:SetShown(isScanning)
	scan.text:ClearAllPoints()
	local width
	if isScanning then
		scan.text:SetText("Scanning AH")
		Style.SetTextColor(scan.text, "textDim")
		scan.text:SetPoint("LEFT")
		scan.bar:ClearAllPoints()
		scan.bar:SetPoint("LEFT", scan.text, "RIGHT", 10, 0)
		scan.bar:SetProgress(progress)
		scan.percent:SetText(math.floor(progress * 100) .. "%")
		scan.percent:ClearAllPoints()
		scan.percent:SetPoint("LEFT", scan.bar, "RIGHT", 8, 0)
		width = scan.text:GetStringWidth() + 10 + 90 + 8 + scan.percent:GetStringWidth()
		scan.button:Hide()
	else
		local scanTime = Planner.AuctionatorScanTime()
		local age = scanTime and time() - scanTime
		scan.text:SetText(age and ("AH " .. Fika.AgoText(age)) or "No AH scan yet")
		Style.SetTextColor(scan.text, (not age or age >= 86400) and "amber" or "textDim")
		scan.text:SetPoint("LEFT", 20, 0)
		width = 20 + scan.text:GetStringWidth()
		-- Away from the AH: the age only.
		scan.button:SetShown(Planner.isAuctionHouseOpen or false)
		if Planner.isAuctionHouseOpen then
			scan.button:SetEnabled(Planner.ScanWait() == 0)
			scan.button:ClearAllPoints()
			scan.button:SetPoint("LEFT", scan.text, "RIGHT", 10, 0)
			width = width + 10 + scan.button:GetWidth()
		end
	end
	scan:SetWidth(math.ceil(width))
end

local function refreshHeader(plan)
	Planner.RefreshAuctionScan()
	header.planFor.maxWidth = mainFrame:GetWidth() - 2 - pickerLeft - tabGap - planTabSegment:GetWidth() - tabGap - accountTabSegment:GetWidth() - 2
	header.planFor:Fill(plan)
end

----------------------------------------------------------------------------------------------------
-- Window
----------------------------------------------------------------------------------------------------
-- reasons: what a tab reads, from the reasons of Planner.RequestRefresh. Every tab and the header also read the plan,
-- item data and "all".
local tabDefinitions = {
	{ name = "Professions", build = function(panel) return Planner.BuildProfessionsTab(panel) end,
		reasons = { path = true, bags = true, prices = true, money = true, cooldowns = true, vendor = true, trainer = true, auctionHouse = true, buy = true, history = true,
			auctionResults = true } },
	{ name = "Gear", build = function(panel) return Planner.BuildGearTab(panel) end,
		reasons = { bags = true, prices = true, listings = true, money = true, mail = true, vendor = true, auctionHouse = true, buy = true, layout = true } },
	{ name = "Consumables", build = function(panel) return Planner.BuildConsumablesTab(panel) end,
		reasons = { bags = true, prices = true, vendor = true, auctionHouse = true, buy = true } },
	{ name = "Selling", build = function(panel) return Planner.BuildSellingTab(panel) end,
		reasons = { selling = true, sellingAction = true, bags = true, prices = true, vendor = true, auctionHouse = true, history = true, auctionResults = true, priceLog = true } },
	{ name = "Talents", build = function(panel) return Planner.BuildTalentsTab(panel) end, reasons = {} },
	{ name = "Characters", build = function(panel) return Planner.BuildCharactersTab(panel) end,
		reasons = { bags = true, money = true, xp = true, mail = true, cooldowns = true } },
	{ name = "People", build = function(panel) return Planner.BuildPeopleTab(panel) end, reasons = { people = true } },
	{ name = "Trends", build = function(panel) return Planner.BuildTrendsTab(panel) end, reasons = { prices = true, priceLog = true, items = true, auctionResults = true, searchNames = true, auctionHouse = true, cooldownScan = true } },
	{ name = "Tools", build = function(panel) return Planner.BuildToolsTab(panel) end,
		reasons = { bags = true, macros = true, mail = true, mailbox = true } },
	{ name = "Cooldowns", build = function(panel) return Planner.BuildCooldownsTab(panel) end,
		reasons = { bags = true, prices = true, mail = true, cooldowns = true, auctionHouse = true, buy = true, money = true, cooldownScan = true } },
}
local sharedReasons = { all = true, plan = true, items = true }
local professionsTabIndex, gearTabIndex, consumablesTabIndex, sellingTabIndex, peopleTabIndex, toolsTabIndex, cooldownsTabIndex = 1, 2, 3, 4, 7, 9, 10
-- The tab bar: the plan tabs after the plan picker, the account tabs on the right, Tools behind the title bar's wrench.
local planTabOrder, accountTabOrder = { 1, 3, 2, 5 }, { 4, 10, 6, 8, 7 }
local function positionIn(order, tabIndex)
	for position, orderTabIndex in ipairs(order) do
		if orderTabIndex == tabIndex then return position end
	end
end
local function setTabBadge(tabIndex, count)
	accountTabSegment:SetBadge(positionIn(accountTabOrder, tabIndex), count)
	-- A badge takes room from the plan picker's name.
	if Planner.IsWindowShown() then refreshHeader(Planner.ResolvePlan()) end
end
-- How many cooldowns are ready, for the badge on the Cooldowns tab (set before the window exists too).
local readyCount = 0
-- The Selling rows that need a post or cancel, for the badge on the Selling tab.
local sellingBadgeCount = 0

-- isAutomatic: the profession window opened the planner on Professions; the tab the player chose last stays saved.
function Planner.SelectTab(tabIndex, isAutomatic)
	selectedTabIndex = tabIndex
	if not isAutomatic then Planner.WindowState().tabIndex = tabIndex end
	planTabSegment:Select(positionIn(planTabOrder, tabIndex))
	accountTabSegment:Select(positionIn(accountTabOrder, tabIndex))
	toolsButton.isSelected = tabIndex == toolsTabIndex
	Style.SetGlyph(toolsButton.glyph, "wrench", toolsButton.isSelected and "gold" or "textDim")
	for index, tab in ipairs(tabs) do tab.panel:SetShown(index == tabIndex) end
	Planner.RefreshWindow()
end

local function savePosition()
	-- A place next to the profession window or the AH is not the window's own place. It is the planner's place, without
	-- the menu left of it.
	if not isPlacedBeside then
		local point, _, relativePoint, x, y = mainFrame:GetPoint()
		FikaPlannerDB.settings.windowPosition = { point = point, relativePoint = relativePoint, x = x + menuWidth, y = y }
	end
end

-- Scales the window and keeps one point of it where it is on screen: anchorX, anchorY from its top-left corner, in
-- window units (the corner itself without them).
local function applyScale(scale, anchorX, anchorY)
	local left, top, oldScale = mainFrame:GetLeft(), mainFrame:GetTop(), mainFrame:GetScale()
	mainFrame:SetScale(scale)
	if not (left and top) then return end
	-- The menu's width on whole pixels of the new scale too: the planner starts at its right edge.
	if menuWidth > 0 then
		menuWidth = Style.SnapToPixel(mainFrame, Fika.menuWidth)
		mainFrame:SetWidth(Style.SnapToPixel(mainFrame, windowWidth) + menuWidth)
		content:SetPoint("TOPLEFT", menuWidth, 0)
	end
	anchorX, anchorY = anchorX or 0, anchorY or 0
	mainFrame:ClearAllPoints()
	mainFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", Style.SnapToPixel(mainFrame, (left + anchorX) * oldScale / scale - anchorX),
		Style.SnapToPixel(mainFrame, (top + anchorY) * oldScale / scale - anchorY))
	savePosition()
end

-- Grows or shrinks the window to the new scale over a short eased animation. A new target mid-way starts
-- from the size on screen now.
local scaleAnimator = CreateFrame("Frame")
local function animateScale(targetScale, anchorX, anchorY)
	endMenuFold()
	local startScale, elapsedTotal = mainFrame:GetScale(), 0
	targetScale = targetScale * Style.PixelScale()
	scaleAnimator:SetScript("OnUpdate", function(self, elapsed)
		elapsedTotal = elapsedTotal + elapsed
		local progress = math.min(elapsedTotal / 0.2, 1)
		local eased = 1 - (1 - progress) ^ 3
		applyScale(startScale + (targetScale - startScale) * eased, anchorX, anchorY)
		if progress == 1 then self:SetScript("OnUpdate", nil) end
	end)
end

-- The center of a scale slider's knob at this value, from the window's top-left corner.
local function knobOffset(slider, scale)
	local knobWidth = slider:GetThumbTexture():GetWidth()
	local fraction = (scale - minScale) / (maxScale - minScale)
	local _, centerY = slider:GetCenter()
	return slider:GetLeft() - mainFrame:GetLeft() + knobWidth / 2 + fraction * (slider:GetWidth() - knobWidth), centerY - mainFrame:GetTop()
end

-- "Scale" in the title bar: on every page. Each step applies at once, and the window
-- grows or shrinks around the knob, so the knob stays under the mouse.
-- It is on the window itself, so every Fika page has it: left of the Tools button, or of the close button on a page
-- without the planner's buttons (PlaceBeside).
local function createScaleControl()
	local valueText = Style.Text(mainFrame, Style.size.caption, "textDim")
	valueText:SetWidth(40)
	valueText:SetJustifyH("RIGHT")
	local slider = Style.Slider(mainFrame)
	function slider:PlaceBeside(button)
		valueText:ClearAllPoints()
		valueText:SetPoint("RIGHT", button, "LEFT", -12, 0)
	end
	slider:PlaceBeside(mainFrame.closeButton)
	slider:SetWidth(96)
	slider:SetPoint("RIGHT", valueText, "LEFT", -10, 0)
	slider:SetMinMaxValues(minScale, maxScale)
	slider:SetValueStep(0.05)
	local label = Style.Text(mainFrame, Style.size.caption, "textDim")
	label:SetText("Scale")
	label:SetPoint("RIGHT", slider, "LEFT", -10, 0)
	slider.label = label
	Style.SetTooltip(slider, function() return "Window scale", "Mouse wheel works." end)

	slider:SetScript("OnValueChanged", function(self, value)
		local scale = math.floor(value * 20 + 0.5) / 20
		valueText:SetText(math.floor(scale * 100 + 0.5) .. "%")
		slider.track:SetProgress((scale - minScale) / (maxScale - minScale))
		if scale == FikaPlannerDB.settings.windowScale then return end
		FikaPlannerDB.settings.windowScale = scale
		animateScale(scale, knobOffset(self, scale))
		-- The mini can be open beside another Fika page.
		if ForeverPlannerMini then ForeverPlannerMini:SetScale(scale * Style.PixelScale()) end
		Planner.RestackNotices()
	end)
	slider:SetScript("OnMouseWheel", function(self, delta) self:SetValue(FikaPlannerDB.settings.windowScale + delta * 0.05) end)
	slider:SetValue(FikaPlannerDB.settings.windowScale)
	return slider
end

-- Fika's menu folds out left of the planner, eased over 0.2 s, or in again: the window grows to the left and the planner
-- stays where it is. Without room on the left the window moves right just enough. At once without isAnimated, in combat and while
-- the scale changes.
function setMenuShown(isShown, isAnimated)
	menuAnimator:SetScript("OnUpdate", nil)
	isMenuOut = isShown
	local fromWidth, toWidth = menuWidth, isShown and Fika.menuWidth or 0
	local plannerLeft, top = mainFrame:GetLeft() + fromWidth, mainFrame:GetTop()
	local toPlannerLeft = math.max(plannerLeft, toWidth)
	menuArea:Show()
	local function place(progress)
		menuWidth = Style.SnapToPixel(mainFrame, fromWidth + (toWidth - fromWidth) * progress)
		mainFrame:SetWidth(Style.SnapToPixel(mainFrame, windowWidth) + menuWidth)
		content:SetPoint("TOPLEFT", menuWidth, 0)
		mainFrame:ClearAllPoints()
		mainFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT",
			Style.SnapToPixel(mainFrame, plannerLeft + (toPlannerLeft - plannerLeft) * progress) - menuWidth, top)
		if progress == 1 then
			menuAnimator:SetScript("OnUpdate", nil)
			menuArea:SetShown(isShown)
		end
	end
	if not isAnimated or InCombatLockdown() or scaleAnimator:GetScript("OnUpdate") then return place(1) end
	local elapsedTotal = 0
	menuAnimator:SetScript("OnUpdate", function(_, elapsed)
		-- A slow frame moves it on by one 30 fps frame at most; a fight that starts ends it at once.
		elapsedTotal = InCombatLockdown() and 0.2 or elapsedTotal + math.min(elapsed, 1 / 30)
		place(1 - (1 - math.min(elapsedTotal / 0.2, 1)) ^ 3)
	end)
end

-- The window's own place: where the player left it, or the middle of the screen.
local function placeHome()
	local position = FikaPlannerDB.settings.windowPosition
	-- The saved place is the planner's: the menu folds out from there again.
	endMenuFold()
	local wasMenuOut = isMenuOut
	if wasMenuOut then setMenuShown(false) end
	mainFrame:SetScale(FikaPlannerDB.settings.windowScale * Style.PixelScale())
	mainFrame:ClearAllPoints()
	if position then
		mainFrame:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
	else
		mainFrame:SetPoint("CENTER")
	end
	Style.SnapWindow(mainFrame)
	isPlacedBeside = false
	if wasMenuOut then setMenuShown(true) end
end

-- Right of the other window when the planner fits, else left, else at the screen's edge on the side with more room.
-- Tops lined up. Coordinates in the planner's own scale.
local function placeBeside(otherFrame)
	local otherLeft, otherRight, otherTop = otherFrame:GetLeft(), otherFrame:GetRight(), otherFrame:GetTop()
	if not (otherFrame:IsShown() and otherLeft and otherRight and otherTop) then return end
	endMenuFold()
	mainFrame:SetScale(FikaPlannerDB.settings.windowScale * Style.PixelScale())
	local toPlanner = otherFrame:GetEffectiveScale() / mainFrame:GetEffectiveScale()
	otherLeft, otherRight, otherTop = otherLeft * toPlanner, otherRight * toPlanner, otherTop * toPlanner
	local screenWidth = UIParent:GetWidth() * UIParent:GetEffectiveScale() / mainFrame:GetEffectiveScale()
	local width, gap = mainFrame:GetWidth(), 8
	local x
	if otherRight + gap + width <= screenWidth then
		x = otherRight + gap
	elseif otherLeft - gap - width >= 0 then
		x = otherLeft - gap - width
	else
		x = screenWidth - otherRight > otherLeft and screenWidth - width or 0
	end
	mainFrame:ClearAllPoints()
	mainFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", Style.SnapToPixel(mainFrame, x), Style.SnapToPixel(mainFrame, otherTop))
	isPlacedBeside = true
end

-- Expand and shrink, after toWindow shows: its close button goes where fromWindow's was (moved in when the window does
-- not fit the screen), so both share the right edge. For 0.2 s, eased, toWindow shows only as wide as a frame that grows
-- or shrinks from fromWindow's width to its own, cut at its left edge: nothing is stretched or see-through, only the
-- width changes. Nothing animates in combat. The full window's place there is not its own /fp place.
function Planner.SwitchWindow(toWindow, toClose, fromWindow, fromClose)
	local fromX, fromY = fromClose:GetCenter()
	local toX, toY = toClose:GetCenter()
	local right, top = toWindow:GetRight(), toWindow:GetTop()
	if not (fromX and toX and right and top) then return end
	-- Both windows have the window scale, so their coordinates match.
	local toScreen = UIParent:GetEffectiveScale() / toWindow:GetEffectiveScale()
	local width, height = toWindow:GetWidth(), toWindow:GetHeight()
	right = math.max(width, math.min(UIParent:GetWidth() * toScreen, right + fromX - toX))
	top = math.max(height, math.min(UIParent:GetHeight() * toScreen, top + fromY - toY))
	toWindow:ClearAllPoints()
	toWindow:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", Style.SnapToPixel(toWindow, right), Style.SnapToPixel(toWindow, top))
	if toWindow == mainFrame then isPlacedBeside = true end
	if InCombatLockdown() then return end
	local fromWidth, toWidth, toHeight = fromWindow:GetWidth(), toWindow:GetWidth(), toWindow:GetHeight()
	if not switchClip then
		switchClip = CreateFrame("Frame", "ForeverPlannerSwitchClip", UIParent)
		switchClip:SetFrameStrata("MEDIUM")
		switchClip:SetToplevel(true)
		switchClip:SetClipsChildren(true)
		switchClip.background = Style.RoundedFill(switchClip, Style.radius.window)
		switchClip.background:SetColor("window", 1)
	end
	local function finish()
		local window = switchClip.toWindow
		switchClip:SetScript("OnUpdate", nil)
		switchClip.toWindow = nil
		switchClip:Hide()
		window:SetParent(UIParent)
		window.background:SetShown(true)
	end
	-- A switch while one still runs: that window ends at once.
	if switchClip.toWindow then finish() end
	-- The clip has scale 1 under UIParent, so the window inside it keeps its own scale: its edges times the scale.
	local scale = toWindow:GetScale()
	switchClip.toWindow = toWindow
	switchClip:ClearAllPoints()
	switchClip:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right * scale, top * scale)
	switchClip:SetHeight(toHeight * scale)
	switchClip:Show()
	switchClip:Raise()
	toWindow:SetParent(switchClip)
	-- The clip's rounded fill is the background, so the cut edge has round corners too.
	toWindow.background:SetShown(false)
	local elapsedTotal, frameCount = 0, 0
	local function step(self, elapsed)
		-- The first frame's time is the click's frame, where the full window drew its tab: it does not count, or the
		-- eased start jumps. A later slow frame moves it on by one 30 fps frame at most.
		frameCount = frameCount + 1
		if frameCount > 2 then elapsedTotal = elapsedTotal + math.min(elapsed, 1 / 30) end
		local progress = math.min(elapsedTotal / 0.2, 1)
		local eased = 1 - (1 - progress) ^ 3
		self:SetWidth((fromWidth + (toWidth - fromWidth) * eased) * scale)
		if progress == 1 then finish() end
	end
	step(switchClip, 0)
	switchClip:SetScript("OnUpdate", step)
end

-- The gear menu in the title bar: when the planner opens by itself, and the way to the game's Settings page.
local function fillSettingsMenu(menu)
	local settings = FikaPlannerDB.settings
	local function toggle(key) return function() settings[key] = not settings[key] end end
	menu:AddCaption("Window")
	menu:AddCheckbox("Open by itself", settings.opensByItself, toggle("opensByItself"))
	if settings.opensByItself then
		menu:AddCheckbox("Profession window", settings.openWithProfessionWindow, toggle("openWithProfessionWindow"), { isIndented = true })
		menu:AddCheckbox("AH", settings.openWithAuctionHouse, toggle("openWithAuctionHouse"), { isIndented = true })
		menu:AddCheckbox("Vendor", settings.openWithVendor, toggle("openWithVendor"), { isIndented = true })
		menu:AddCheckbox("Trainer", settings.openWithTrainer, toggle("openWithTrainer"), { isIndented = true })
		menu:AddCheckbox("Fishing", settings.openWhileFishing, toggle("openWhileFishing"), { isIndented = true })
	end
	-- One drag turns the place beside AH, a vendor and a trainer off; this turns it on again and moves it home now.
	if settings.isWindowMoved then
		menu:AddButton("Reset position", function()
			settings.isWindowMoved, settings.windowPosition = nil, nil
			if not isPlacedBeside then placeHome() end
		end)
	end
	menu:AddButton("All settings", Planner.OpenSettings)
end

local function createMainFrame()
	local settings = FikaPlannerDB.settings
	mainFrame = Style.Window("ForeverPlannerFrame", "Fika Planner", windowWidth, windowHeight)
	-- MEDIUM like the game's own windows, so the windows that open after it come to the front instead of opening hidden
	-- behind it. Clicking it raises it.
	mainFrame:SetFrameStrata("MEDIUM")
	-- Mouse 4 anywhere else on the Selling tab: the footer's Next, the picked row or the next one.
	mainFrame:HookScript("OnMouseUp", function(_, mouseButton)
		if content:IsShown() and selectedTabIndex == sellingTabIndex and mouseButton == "Button4" then Planner.DoSellingNext() end
	end)
	mainFrame:SetScale(settings.windowScale * Style.PixelScale())
	content = CreateFrame("Frame", nil, mainFrame)
	content:SetPoint("TOPLEFT")
	content:SetPoint("BOTTOMRIGHT")
	content:Hide()
	mainFrame.content = content
	menuArea = CreateFrame("Frame", nil, mainFrame)
	menuArea:SetPoint("TOPLEFT")
	menuArea:SetPoint("BOTTOMRIGHT", content, "BOTTOMLEFT")
	menuArea:SetClipsChildren(true)
	menuArea:Hide()
	mainFrame.title:SetParent(content)
	mainFrame.titleLine:SetParent(content)
	mainFrame.titleLine:ClearAllPoints()
	mainFrame.titleLine:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -40)
	mainFrame.titleLine:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -40)
	placeHome()
	mainFrame:SetScript("OnDragStop", function()
		mainFrame:StopMovingOrSizing()
		Style.SnapWindow(mainFrame)
		-- The profession window always places the planner beside it: a drag there is not the window's own place.
		if autoOpenedBy == "profession" and isPlacedBeside then return end
		isPlacedBeside = false
		settings.isWindowMoved = true
		savePosition()
	end)
	mainFrame:Hide()

	local appIcon = content:CreateTexture(nil, "ARTWORK")
	appIcon:SetTexture(Style.appIcon)
	appIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	appIcon:SetSize(20, 20)
	-- Fika's menu: What's new, the addons and their settings. It stays on every page, so it is on the window itself.
	local menuButton = Style.GlyphButton(mainFrame, "menu", Fika.ToggleMenu)
	menuButton:SetPoint("TOPLEFT", content, "TOPLEFT", 14, -6)
	Style.SetTooltip(menuButton, function() return "Fika menu", "What's new, addons and settings" end)
	mainFrame.menuButton = menuButton
	appIcon:SetPoint("TOPLEFT", 52, -10)
	mainFrame.title:ClearAllPoints()
	mainFrame.title:SetPoint("LEFT", appIcon, "RIGHT", 10, 0)
	-- The version from the .toc, so the player can tell which one runs.
	local versionText = Style.Text(content, Style.size.body, "textDim")
	versionText:SetPoint("LEFT", mainFrame.title, "RIGHT", 8, 0)
	versionText:SetText(Planner.addonVersion or "")
	Planner.CreateReadyButton(content, true):SetPoint("LEFT", versionText, "RIGHT", 16, 0)
	-- Shrink: the mini planner instead. At AH it remembers mini again.
	local shrinkButton = Style.GlyphButton(content, "shrink", function()
		-- The mini planner has secure buttons.
		if InCombatLockdown() then return end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		local source = autoOpenedBy
		if source then FikaPlannerDB.settings.openFullWith[source] = nil end
		mainFrame:Hide()
		Planner.ShowMini(source, source ~= nil)
		-- The mini keeps the corner it shrank into as its own place.
		local mini = ForeverPlannerMini
		Planner.SwitchWindow(mini, mini.closeButton, mainFrame, mainFrame.closeButton)
		local point, _, relativePoint, x, y = mini:GetPoint()
		FikaPlannerDB.settings.miniPosition = { point = point, relativePoint = relativePoint, x = x, y = y }
	end)
	shrinkButton:SetPoint("RIGHT", mainFrame.closeButton, "LEFT", -4, 0)
	Style.SetTooltip(shrinkButton, function() return "Mini planner" end)
	local settingsButton = Style.GlyphMenuButton(content, "settings", fillSettingsMenu)
	settingsButton:SetPoint("RIGHT", shrinkButton, "LEFT", -4, 0)
	Style.SetTooltip(settingsButton, function() return "Settings" end)
	-- Tools: the export, bag sort, gear mail and macros. Gold while it shows.
	toolsButton = Style.GlyphButton(content, "wrench", function()
		if selectedTabIndex == toolsTabIndex then return end
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		Planner.SelectTab(toolsTabIndex)
	end)
	toolsButton:SetPoint("RIGHT", settingsButton, "LEFT", -4, 0)
	Style.SetTooltip(toolsButton, function() return "Tools" end)
	scaleSlider = createScaleControl()

	createHeader()
	local function createTabSegment(order)
		local names = {}
		for position, tabIndex in ipairs(order) do names[position] = tabDefinitions[tabIndex].name end
		local segment = Style.Segment(header, names, function(position) Planner.SelectTab(order[position]) end, true)
		segment.baseLine:Hide()
		return segment
	end
	planTabSegment = createTabSegment(planTabOrder)
	planTabSegment:SetPoint("LEFT", header.planFor, "RIGHT", tabGap, 0)
	accountTabSegment = createTabSegment(accountTabOrder)
	accountTabSegment:SetPoint("RIGHT", -2, 0)
	setTabBadge(cooldownsTabIndex, readyCount)
	Planner.RefreshGearDot()

	local body = CreateFrame("Frame", nil, content)
	body:SetPoint("TOPLEFT", 16, -94)
	body:SetPoint("BOTTOMRIGHT", -16, 16)
	for index, tabDefinition in ipairs(tabDefinitions) do
		local panel = CreateFrame("Frame", nil, body)
		panel:SetAllPoints(body)
		panel:Hide()
		tabs[index] = { panel = panel, refresh = tabDefinition.build(panel) }
	end
	mainFrame:SetScript("OnShow", function()
		mainFrame:Raise()
	end)
	-- The planner comes into view: the window opens on it, or it takes the place of another Fika page.
	content:SetScript("OnHide", function() scaleSlider:PlaceBeside(mainFrame.closeButton) end)
	content:SetScript("OnShow", function()
		scaleSlider:PlaceBeside(toolsButton)
		Planner.windowOpenCount = Planner.windowOpenCount + 1
		Planner.HideMini()
		Planner.RefreshWindow()
	end)
	mainFrame:SetScript("OnHide", function() autoOpenedBy = nil end)
	local savedTabIndex = Planner.WindowState().tabIndex
	Planner.SelectTab(tabs[savedTabIndex] and savedTabIndex or professionsTabIndex)
	Fika.AttachPlannerWindow({ frame = mainFrame, content = content, menuArea = menuArea, menuButton = menuButton, SetMenuShown = setMenuShown })
end

-- Opened by the player: at the window's own place, and it stays open when the AH or profession window closes.
function Planner.OpenByPlayer()
	if isPlacedBeside then placeHome() end
	autoOpenedBy = nil
	mainFrame:Show()
end

-- The window built but hidden: the mini planner reads the Professions tab, which the window builds.
function Planner.BuildWindowHidden()
	if mainFrame then return end
	createMainFrame()
	mainFrame:Hide()
end

function Planner.CloseWindow()
	if mainFrame then mainFrame:Hide() end
end

-- /fp and the minimap button: the window as it was left, also on another Fika page.
function Planner.ToggleWindow()
	if not (mainFrame and mainFrame:IsShown()) then Planner.HideMini() end
	Fika.ToggleWindow()
end

-- The window on the planner, whatever Fika page it shows.
local function openPlanner()
	if not Planner.IsWindowShown() then Fika.OpenPlanner() end
end

-- /fp macros: the window on the Tools tab, where macro find and replace is.
function Planner.ShowMacros()
	openPlanner()
	Planner.SelectTab(toolsTabIndex)
end

-- The window on the People tab: from the editor's openers (Add, a row's Edit, the unit menus).
function Planner.ShowPeopleTab()
	openPlanner()
	Planner.SelectTab(peopleTabIndex)
end

-- The shown tab's name and panel, for /fp dump.
function Planner.ShownTab()
	return tabDefinitions[selectedTabIndex].name, tabs[selectedTabIndex] and tabs[selectedTabIndex].panel
end

-- The logged-in character's profession on Gold making with this craft open: from the ready notice's Open button. The
-- open window goes to it; else the mini planner that opens with the profession window shows it.
function Planner.PickGoldCraft(professionName, spellID)
	Planner.PlanForThisCharacter()
	local windowState = Planner.WindowState()
	windowState.professionName = professionName
	windowState.professionViews = windowState.professionViews or {}
	windowState.professionViews[professionName] = "gold"
	windowState.goldRecipeByRoute = windowState.goldRecipeByRoute or {}
	windowState.goldRecipeByRoute[professionName] = spellID
	if Planner.IsWindowShown() then Planner.SelectTab(professionsTabIndex) else Planner.RefreshMini() end
end

-- Whether the window shows the planner, not closed and not on another Fika page.
function Planner.IsWindowShown()
	return mainFrame ~= nil and mainFrame:IsShown() and content:IsShown()
end

-- The window on the Professions tab: from the craft notice.
function Planner.ShowProfessions()
	openPlanner()
	Planner.SelectTab(professionsTabIndex)
end

-- The window on the Cooldowns tab: from the ready notice and the minimap button.
function Planner.ShowCooldowns()
	openPlanner()
	Planner.SelectTab(cooldownsTabIndex)
end

-- The window on Consumables, Carry, for this character: from the refill notice.
function Planner.ShowConsumables()
	openPlanner()
	Planner.PlanForThisCharacter()
	local windowState = Planner.WindowState()
	windowState.consumablesBandMinLevel = nil
	Planner.SelectTab(consumablesTabIndex)
end

-- The window on Gear, Upgrades: from the mini planner's Gear view.
function Planner.ShowGear()
	Planner.WindowState().gearView = "upgrades"
	Planner.SelectTab(gearTabIndex)
end

-- The window on Gear, Sims, with the steps to run the sims open: from the upgrade notice.
function Planner.ShowSimSteps()
	openPlanner()
	Planner.PlanForThisCharacter()
	Planner.WindowState().gearView = "sims"
	Planner.isSimStepsAsked = true
	Planner.SelectTab(gearTabIndex)
end

-- The window on Gear, Sims, on the slot of a piece to wear now: from the same notice.
function Planner.ShowGroupToWear(slotName)
	openPlanner()
	Planner.PlanForThisCharacter()
	local windowState = Planner.WindowState()
	windowState.gearView, windowState.simSlot, windowState.isSimBiomes = "sims", slotName, nil
	Planner.SelectTab(gearTabIndex)
end

-- The window on Gear, Sims, Biomes, on a raid's monster type or kind of zone, without one on the raid's first: from Fika HUD's raid window.
function Fika.OpenBiomeSims(raidName, typeName)
	openPlanner()
	Planner.PlanForThisCharacter()
	local plan = Planner.ResolvePlan(true)
	local model = Planner.BiomeSims(plan, Planner.CollectOwnership(plan))
	-- The sims can be cleared while the raid window is open.
	for _, raid in ipairs(model and model.raids or {}) do
		if raid.name == raidName then typeName = typeName or raid.groups[1].type end
	end
	local windowState = Planner.WindowState()
	windowState.gearView, windowState.isSimBiomes, windowState.simBiome = "sims", true, typeName and raidName .. "|" .. typeName
	Planner.SelectTab(gearTabIndex)
end

-- The amber dot on the Gear tab: this character's upgrade sims are out of date.
function Planner.SetGearDot(isShown)
	if not planTabSegment then return end
	local button = planTabSegment.buttons[positionIn(planTabOrder, gearTabIndex)]
	if not button.dot then
		if not isShown then return end
		button.dot = CreateFrame("Frame", nil, button)
		button.dot:SetSize(8, 8)
		button.dot:SetPoint("LEFT", button.label, "RIGHT", 2, 0)
		Style.Pill(button.dot, 8, "amber", 1, "OVERLAY")
	end
	button.dot:SetShown(isShown)
end

-- The minimap button while something is ready: Cooldowns, or closed when it shows Cooldowns already.
function Planner.ToggleCooldowns()
	if Planner.IsWindowShown() and selectedTabIndex == cooldownsTabIndex then
		mainFrame:Hide()
	else
		Planner.ShowCooldowns()
	end
end

function Planner.SetCooldownsBadge(count)
	if count == readyCount then return end
	readyCount = count
	if accountTabSegment then setTabBadge(cooldownsTabIndex, count) end
end

-- The full window beside otherFrame, closing with it: the mini's expand, or AH after the player expanded the mini there.
-- Always beside the profession window, beside the others unless the player moved the planner. professionName picks
-- the profession; else it stays on the last tab.
function Planner.OpenFullWith(source, otherFrame, professionName)
	if InCombatLockdown() then return end
	if not mainFrame then createMainFrame() end
	Planner.HideMini()
	if otherFrame and (source == "profession" or not FikaPlannerDB.settings.isWindowMoved) then
		placeBeside(otherFrame)
	elseif isPlacedBeside then
		placeHome()
	end
	autoOpenedBy = source
	if professionName then
		Planner.WindowState().professionName = professionName
		Planner.SelectTab(professionsTabIndex, true)
	end
	-- The planner first, so another page the window was closed on does not draw.
	Fika.ShowPlannerPage()
	mainFrame:Show()
end

-- A window opened: the mini planner, or the full window at AH when the player expanded the mini there
-- (settings.openFullWith.auctionHouse). A planner that is open already keeps its size and place: the mini shows the new
-- view, the full window only follows another profession in the profession window that opened it. While the window shows
-- another Fika page the planner is not open: the mini opens beside it, or at AH the planner takes that page's place.
function Planner.OpenWith(source, otherFrame, professionName)
	if InCombatLockdown() then return end
	if not mainFrame then createMainFrame() end
	if Planner.IsWindowShown() then
		if source == "profession" and autoOpenedBy == source and professionName and professionName ~= Planner.WindowState().professionName then
			Planner.WindowState().professionName = professionName
			Planner.SelectTab(professionsTabIndex, true)
		end
		return
	end
	local isMiniShown = Planner.IsMiniShown()
	if professionName then Planner.WindowState().professionName = professionName end
	if source == "auctionHouse" and FikaPlannerDB.settings.openFullWith.auctionHouse and not isMiniShown then
		if mainFrame:IsShown() then Fika.OpenPlanner() else Planner.OpenFullWith(source, otherFrame) end
	else
		Planner.ShowMini(source, true)
	end
end

-- A window closed: the planner closes too if that window opened it. Another Fika page the player went to stays open.
function Planner.CloseWith(source)
	if autoOpenedBy == source then
		autoOpenedBy = nil
		if Planner.IsWindowShown() then mainFrame:Hide() end
	end
	Planner.CloseMiniWith(source)
end

-- Whether the window shows and its tab reads one of these reasons of Planner.RequestRefresh (a set). The mini planner
-- reads what the Professions tab reads.
function Planner.ShownTabReads(reasons)
	local isWindowShown, isMiniShown = Planner.IsWindowShown(), Planner.IsMiniShown()
	if not (isWindowShown or isMiniShown) then return false end
	local tabReasons, miniReasons = tabDefinitions[selectedTabIndex].reasons, tabDefinitions[professionsTabIndex].reasons
	for reason in pairs(reasons) do
		-- The mini planner's AH view lists the Selling rows too.
		if sharedReasons[reason] or (isWindowShown and tabReasons[reason]) or (isMiniShown and (miniReasons[reason] or reason == "selling" or reason == "sellingAction"))
			or (Planner.IsMiniGearShown() and tabDefinitions[gearTabIndex].reasons[reason]) then return true end
	end
	return false
end

-- Redraws the header and the open tab. In combat some values can be secret on this client; a redraw
-- that fails then keeps the last drawing, and the redraw after combat brings it up to date.
function Planner.RefreshWindow()
	Planner.RefreshMini()
	Planner.RefreshCheapNotice()
	if not Planner.IsWindowShown() then return end
	local isDrawn = pcall(function()
		local plan = Planner.ResolvePlan()
		refreshHeader(plan)
		tabs[selectedTabIndex].refresh(plan)
		-- Only the checks at AH find a row that needs an action: away from AH there is none to count.
		local actionCount = Planner.isAuctionHouseOpen and Planner.SellingRows().actionCount or 0
		if actionCount ~= sellingBadgeCount then
			sellingBadgeCount = actionCount
			setTabBadge(sellingTabIndex, actionCount)
		end
	end)
	if not isDrawn and not InCombatLockdown() then
		-- Out of combat a failure is a real bug: draw again without the guard so the error shows.
		local plan = Planner.ResolvePlan()
		refreshHeader(plan)
		tabs[selectedTabIndex].refresh(plan)
	end
end
-- Clicks, tab switches and opening redraw at once, outside the 0.2 s timer: /fp perf shows the click redraws as
-- these calls minus timer:redraw-window.
Planner.RefreshWindow = Planner.Measured("redraw:window-all", Planner.RefreshWindow)
