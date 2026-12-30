-- When crafting in the profession window stops: a sound and a notice with the next step and its button, or a green "All
-- done" when the goal or the route is done. No notice while that profession's button is in view in
-- the planner or the mini planner. Small, it waits in Fika's bar, also while crafting goes on. The game lets an addon craft only from the player's own click, so the next step never
-- starts by itself. Nothing shows in combat.

local _, Planner = ...
local Style = Planner.Style
local notice
-- The last craft while crafting goes on: { spellID, itemID, name, skillLine }, or nil.
local lastCraft
-- This long after the last craft with no cast, crafting stopped (done, out of reagents, moved). The queue's next cast
-- starts a moment after a craft, and the skill, the bags and the window move first.
local stopWait = 1.5
-- The text sits in a card under the header, 12 in from its edges.
local cardTop, cardPadding = 48, 12
local textWidth = 420 - 32 - 2 * cardPadding - 52
-- The craft's icon before the text, or the green badge of an "All done" in its place, and the text's indent beside them.
local iconSize, badgeSize, textIndent = 40, 32, 52

local fillNotice
local function createNotice()
	notice = CreateFrame("Frame", "ForeverPlannerCraftNotice", UIParent)
	notice:SetFrameStrata("DIALOG")
	notice:SetWidth(Style.noticeWidth)
	notice:Hide()
	Fika.AddNotice(notice)
	Fika.AddToBar(notice, "Craft", function()
		fillNotice(notice.craft)
		notice:SetShown(Style.HasText(notice.title))
	end)
	Style.Notice(notice)
	notice.card = Style.Card(notice)
	notice.card:SetPoint("TOPLEFT", 16, -cardTop)
	notice.card:SetPoint("TOPRIGHT", -16, -cardTop)
	notice.header = Style.NoticeHeader(notice, "Craft")
	notice.icon = Style.Icon(notice.card, iconSize)
	notice.icon:SetPoint("TOPLEFT", cardPadding, -cardPadding)
	notice.icon:EnableMouse(true)
	notice.icon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if self.itemID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:SetSpellByID(notice.craft.spellID) end
		GameTooltip:Show()
	end)
	notice.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(notice.icon)
	-- The badge and the text sit on the card: a child frame draws over its parent's own font strings.
	notice.badge = CreateFrame("Frame", nil, notice.card)
	notice.badge:SetSize(badgeSize, badgeSize)
	notice.badge:SetPoint("CENTER", notice.icon)
	Style.Pill(notice.badge, badgeSize, "green", 0.16)
	notice.badge.glyph = Style.Glyph(notice.badge, "check", 18, "green")
	notice.badge.glyph:SetPoint("CENTER")
	notice.title = Style.Wrap(Style.Text(notice.card, Style.size.body, "text", true), 2)
	notice.next = Style.Wrap(Style.Text(notice.card, Style.size.body, "textDim"), 4)
	-- Hidden font strings in the same fonts, for the line counts.
	notice.titleMeasure = Style.Text(notice, Style.size.body, "text", true)
	notice.nextMeasure = Style.Text(notice, Style.size.body)
	notice.titleMeasure:Hide()
	notice.nextMeasure:Hide()
	notice.button = Style.Button(notice, "", "buy", function()
		notice:MakeSmall()
		if notice.action == "open" then
			Planner.PlanForThisCharacter()
			local windowState = Planner.WindowState()
			windowState.professionName = notice.professionName or windowState.professionName
			Planner.ShowProfessions()
		else
			Planner.ForProfession(notice.professionName, function() Planner.ProfessionsActionClick() end)
		end
	end)
	-- The quieter action beside it, like the tab's: Buy beside Craft, Craft beside Buy.
	notice.secondButton = Style.Button(notice, "", "secondary", function()
		notice:MakeSmall()
		Planner.ForProfession(notice.professionName, function() Planner.ProfessionsActionClick(true) end)
	end)
	Style.SetTooltip(notice.secondButton, function() return notice.secondTooltipTitle, notice.secondTooltip end)
	-- Using a pattern or book is protected: a secure item button over the button, like the tab's.
	notice.useItem = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	notice.useItem:RegisterForClicks("AnyUp", "AnyDown")
	notice.useItem:SetAttribute("type1", "item")
	notice.useItem:Hide()
	Planner.secureButtons[notice.useItem] = notice.button
	-- It passes the button its hover and press, so the button lights up as it does without it.
	for _, scriptName in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		notice.useItem:SetScript(scriptName, function() notice.button:GetScript(scriptName)(notice.button) end)
	end
	notice.useItem:SetScript("PostClick", function() if not InCombatLockdown() then notice:MakeSmall() end end)
end

-- The next step and the Professions tab's button. A state that is no click here (away) says in amber what to do and
-- where. At the goal or at 300: a green "All done" with no button.
function fillNotice(done)
	notice.craft = done
	notice.professionName = done.professionName
	local next = Planner.ProfessionsNextAction and Planner.ForProfession(done.professionName, function() return Planner.ProfessionsNextAction() end)
	local skill = next and next.skill
	local step, state = next and next.step, next and next.barState
	local isMaxed = next and next.isMaxed
	local isFinished = next and (isMaxed or not step)
	-- At the rank's max skill the next step needs a rank, even when it is the same recipe.
	local isAtMaxSkill = not isFinished and next and next.maxSkill and skill >= next.maxSkill
	-- The crafts ran out before the step's end (unlucky skill-ups, or fewer reagents): the same step goes on.
	local doneName = done.name or C_Spell.GetSpellName(done.spellID) or ""
	local isShort = not isFinished and not isAtMaxSkill and step and step.spellID == done.spellID
	-- Without the craft's name or with a cleared goal the title stays empty, and the guard in showNotice skips the notice.
	local title = (doneName == "" or next and next.isGoalCleared) and "" or isShort and (doneName .. " · " .. skill .. " of " .. step.to) or (doneName .. " done" .. (skill and (" · " .. skill) or ""))
	local nextText
	if not next then
		nextText = "Open the planner for the next step."
	elseif isFinished then
		nextText = Style.Colorize("green", isMaxed and "Max skill reached" or "All done")
	elseif isShort then
		-- Your planned crafts are done: the title's "154 of 155" and the Add crafts or Craft button say it.
		local craftsLeft = Planner.CraftsLeft(step, skill)
		nextText = step.plannedCrafts == 0 and "" or (craftsLeft .. (craftsLeft == 1 and " more craft" or " more crafts"))
	elseif isAtMaxSkill then
		nextText = "Max skill reached"
	else
		-- A reagent made before the step is what the button crafts.
		local nextStep = state and state.step or step
		nextText = "Next: " .. Planner.StepTitle(nextStep) .. " ×" .. Planner.CraftsLeft(nextStep, skill)
	end
	local isClick = not isFinished and state and state.isEnabled and (state.mode == "craft" or state.mode == "open" or state.mode == "train"
		or state.mode == "vendor" or state.mode == "ah" or state.mode == "add" or state.mode == "learn")
	-- Beside an off Train only a second button you can click.
	local second = not isFinished and state and state.second and state.second.label and (isClick or state.second.isEnabled) and state.second
	-- At the max skill the next rank comes first, also while reagents are still to buy.
	local whatToDo = state and (isAtMaxSkill and state.rankText or state.noticeText or state.title or state.label)
	if not isFinished and state and not isClick and whatToDo then
		nextText = nextText .. "|n" .. Style.Colorize("amber", whatToDo)
	elseif isClick and state.mode == "ah" and state.title then
		-- A vendor item bought at AH: the vendor's price and place, as over the planner's button.
		nextText = nextText .. "|n" .. Planner.PlaceLineText(state)
	end
	notice.title:SetText(title)
	notice.next:SetText(nextText)
	notice.badge:SetShown(isFinished and true or false)
	notice.icon:SetShown(not isFinished)
	-- Nothing left to come back to: only the X.
	notice:SetCloseOnly(isFinished and true or false)
	local picture = Planner.StepIcon(done)
	notice.icon.itemID = done.itemID
	notice.icon:SetIcon(picture, done.itemID and select(3, C_Item.GetItemInfo(done.itemID)))
	notice:SetBarPicture(picture)
	Style.SetGlyph(notice.badge.glyph, isMaxed and "star" or "check", "green")
	notice.action = isClick and "click" or "open"
	notice.button:SetLabel(isClick and state.label or "Open Fika Planner", isClick and state.price and Style.GoldText(state.price, "plain") or nil)
	-- The planner closed: the same next action as with it open; only without one a button that opens it.
	local isButtonShown = isClick or (not next and not Planner.IsWindowShown())
	notice.button:SetShown(isButtonShown and true or false)
	notice.useItem:SetAttribute("item", isClick and state.mode == "learn" and ("item:" .. state.itemID) or nil)
	notice.useItem:SetParent(notice.button)
	notice.useItem:SetAllPoints()
	notice.useItem:SetShown(isClick and state.mode == "learn" or false)
	Planner.SetLeaveForm(notice.button, isClick and state.mode == "craft" or false)
	Planner.SetLeaveForm(notice.secondButton, second and second.mode == "craft" and second.isEnabled or false)
	notice.title:SetWidth(textWidth)
	notice.next:SetWidth(textWidth)
	local buttonHeight = (isButtonShown or second) and (16 + 32) or 0
	local titleLines = math.min(2, Style.LineCount(notice.titleMeasure, title, textWidth))
	local nextLines = 0
	for part in (nextText:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|n"):gmatch("(.-)|n") do
		nextLines = nextLines + Style.LineCount(notice.nextMeasure, part, textWidth)
	end
	nextLines = nextText == "" and 0 or math.min(4, nextLines)
	local textHeight = math.max(titleLines * 20 + 4 + nextLines * 20, iconSize)
	notice.title:ClearAllPoints()
	local textTop = cardTop + cardPadding
	notice.title:SetPoint("TOPLEFT", notice, "TOPLEFT", 16 + cardPadding + textIndent, -textTop)
	notice.title:SetHeight(titleLines * 20)
	notice.next:ClearAllPoints()
	notice.next:SetPoint("TOPLEFT", notice, "TOPLEFT", 16 + cardPadding + textIndent, -(textTop + titleLines * 20 + 4))
	notice.next:SetHeight(nextLines * 20)
	notice.card:SetHeight(textHeight + 2 * cardPadding)
	local cardBottom = cardTop + textHeight + 2 * cardPadding
	notice.secondButton:SetShown(second and true or false)
	local secondWidth = 0
	if second then
		-- Alone it has its full label, when that fits.
		local priceText = second.price and Style.GoldText(second.price) or nil
		Planner.SetSecondLabel(notice.secondButton, second, isClick and second.shortLabel or second.label, priceText)
		if notice.secondButton:GetWidth() > Style.noticeWidth - 32 then Planner.SetSecondLabel(notice.secondButton, second, second.shortLabel, priceText) end
		notice.secondTooltipTitle, notice.secondTooltip = second.label, second.stopSkill and Planner.CraftStopTooltip(second) or second.blocker
		notice.secondButton:SetEnabled(second.isEnabled)
		notice.secondButton:ClearAllPoints()
		notice.secondButton:SetPoint("TOPLEFT", 16, -(cardBottom + 16))
		secondWidth = notice.secondButton:GetWidth() + 8
	end
	notice.button:ClearAllPoints()
	notice.button:SetPoint("TOPLEFT", 16 + secondWidth, -(cardBottom + 16))
	notice.button:SetPoint("TOPRIGHT", -16, -(cardBottom + 16))
	notice:SetHeight(cardBottom + buttonHeight + 16)
	return isMaxed
end

local function showNotice(done)
	if InCombatLockdown() then return end
	if not notice then createNotice() end
	local waitingCraft = notice.isSmall and notice.craft
	local isMaxed = fillNotice(done)
	local hasText = Style.HasText(notice.title)
	-- 300 gets the level-up sound.
	if hasText then PlaySound(isMaxed and (SOUNDKIT.LEVELUP or 888) or (SOUNDKIT.READY_CHECK or 8960)) end
	if hasText and not Planner.IsProfessionButtonInView(done.professionName) then
		notice:Show()
	elseif waitingCraft then
		-- The small one of another profession stays what it was.
		if waitingCraft.skillLine ~= done.skillLine then fillNotice(waitingCraft) end
		if notice.isCloseOnly or not Style.HasText(notice.title) then notice:Dismiss() end
	end
end

-- The goal changed: a small one with nothing left to do goes.
function Planner.RefreshSmallCraftNotice()
	if not (notice and notice.isSmall) or InCombatLockdown() then return end
	fillNotice(notice.craft)
	if notice.isCloseOnly or not Style.HasText(notice.title) then notice:Dismiss() end
end

-- Crafting stopped when no cast runs stopWait after the last craft; a cast that runs (the next craft) waits for it. Each
-- craft starts the wait again: a timer of an earlier craft sees a newer one and ends.
local craftSerial = 0
local function waitForStop()
	local serial = craftSerial
	C_Timer.After(stopWait, function()
		if serial ~= craftSerial or not lastCraft then return end
		if UnitCastingInfo("player") then
			waitForStop()
			return
		end
		local done = lastCraft
		lastCraft = nil
		if done.startedAtMax then return end
		for _, profession in ipairs(Planner.ReadProfessions()) do
			if profession.skillLine == done.skillLine then done.professionName = profession.name end
		end
		showNotice(done)
	end)
end

-- A recipe of the open profession window was crafted (History.lua), by any Create button: the notice waits for the end.
function Planner.NoteCraftDone(spellID, name, skillLine, itemID)
	-- Crafts that started at the rank's max skill gain nothing: no notice for them.
	local startedAtMax = lastCraft and lastCraft.startedAtMax
	if not lastCraft and GetProfessions then
		for _, professionIndex in pairs({ GetProfessions() }) do
			local _, _, rank, maxRank, _, _, professionSkillLine = GetProfessionInfo(professionIndex)
			if professionSkillLine == skillLine then startedAtMax = rank >= maxRank end
		end
	end
	lastCraft = { spellID = spellID, itemID = itemID, name = name, skillLine = skillLine, startedAtMax = startedAtMax }
	craftSerial = craftSerial + 1
	if notice and notice:IsShown() then notice:MakeSmall() end
	waitForStop()
end

-- The profession window opened or closed: crafting there ended with it, no notice.
function Planner.CancelCraftWatch()
	lastCraft = nil
end

-- The logged-in character's action button for that profession shows in the planner or the mini planner.
function Planner.IsProfessionButtonInView(professionName)
	if Planner.PlanSettings().characterGUID then return false end
	return (Planner.IsProfessionsButtonShown and Planner.IsProfessionsButtonShown(professionName)) or Planner.IsMiniButtonShown(professionName)
end
