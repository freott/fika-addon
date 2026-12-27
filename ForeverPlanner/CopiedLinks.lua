-- A green check in front of a player's name for a day after "Copy Warcraft Logs link" on them: in chat, on the lines
-- already there and on every new line they write, and in the lists of the game's Looking For Group window and of the
-- LFG Forever addon. The right-click menu of those lists gets the button too. The checks show only while the player
-- builds a group: 10 minutes after the last group window closed or the last copy they go, until a window opens again.
local _, Planner = ...

-- After a day the logs can be new, so the check goes.
local markSeconds = 24 * 60 * 60
local hideSeconds = 10 * 60
local isShowing = false
local mark = Planner.Style.GlyphText("check", "green") .. " "
local markPattern = mark:gsub("%p", "%%%0")

-- "Kara-Dunn", "Kara Dunn" and "Kara Dunn-Ruleset" are "kara dunn".
local function nameKey(name)
	local key = name:gsub("%-", " "):lower()
	return key:match("^%S+ %S+") or key
end

local function isMarked(name)
	if not isShowing then return false end
	local copiedAt = ForeverPlannerDB.people.linkCopiedAt[nameKey(name)]
	return copiedAt ~= nil and time() - copiedAt < markSeconds
end

-- The game's filter for the sender's name in a new chat line; nil leaves the name as it is.
local markSender = Planner.Measured("hook:chat names", function(_, shownName, _, senderName)
	if not isShowing then return nil end
	if type(senderName) ~= "string" or (issecretvalue and issecretvalue(senderName)) then return nil end
	return isMarked(senderName) and mark .. shownName or nil
end)

-- A chat line links the name as "|Hplayer:Kara Dunn:120:WHISPER:...|h[Kara Dunn]|h", in a community channel as
-- "|HplayerCommunity:Kara Dunn:...".
local function withMark(message)
	if type(message) ~= "string" or (issecretvalue and issecretvalue(message)) then return message end
	local linkedName = message:match("|Hplayer%a*:([^:|]+)")
	if not linkedName then return message end
	local plain = message:gsub(markPattern, "")
	if not isMarked(linkedName) then return plain end
	return (plain:gsub("|Hplayer%a*:[^|]+|h%[?", function(linkStart) return linkStart .. mark end, 1))
end

local function markShownLines(messageFrame)
	messageFrame:TransformMessages(function(message)
		if type(message) ~= "string" or (issecretvalue and issecretvalue(message)) then return false end
		return withMark(message) ~= message
	end, function(message, ...) return withMark(message), ... end)
end

-- EllesmereUI saves chat lines and shows a saved line again after a loading screen when chat has no line with the same
-- text, so its saved lines get the same check.
local function markSavedLines()
	local savedLines = EllesmereUIChatScrollDB and EllesmereUIChatScrollDB.sessionLog
	if type(savedLines) ~= "table" then return end
	for _, line in ipairs(savedLines) do line.message = withMark(line.message) end
end

----------------------------------------------------------------------------------------------------
-- The lists of Looking For Group and LFG Forever
----------------------------------------------------------------------------------------------------
local markText = Planner.Measured("hook:group finder name", function(nameText, name)
	if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return end
	if isMarked(name) then nameText:SetText(mark .. name) end
end)

-- Both windows write the plain name again on every update of a row, so the check follows each write. The hook's own write
-- starts with the check, which is no copied name.
local hookedNames = {}
local function followRow(row)
	local nameText = row.Name
	if not nameText then return end
	if not hookedNames[nameText] then
		hookedNames[nameText] = true
		hooksecurefunc(nameText, "SetText", markText)
	end
	local text = nameText:GetText()
	if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return end
	local name = text:gsub(markPattern, "")
	local wantedText = isMarked(name) and mark .. name or name
	if wantedText ~= text then nameText:SetText(wantedText) end
end

local followedLists = {}
local function followList(list)
	local scrollBox = list and list.ScrollBox
	if not scrollBox or followedLists[scrollBox] then return end
	followedLists[scrollBox] = true
	ScrollUtil.AddInitializedFrameCallback(scrollBox, function(_, row) followRow(row) end, followedLists)
	scrollBox:ForEachFrame(function(row) followRow(row) end)
end

local function updateMarks()
	for scrollBox in pairs(followedLists) do scrollBox:ForEachFrame(function(row) followRow(row) end) end
	if not (ChatFrameUtil and ChatFrameUtil.AddSenderNameFilter) then return end
	-- EllesmereUI hides the game's chat text and shows its own copy of the lines.
	local ellesmereChat = EllesmereUI and EllesmereUI._ModuleNS and EllesmereUI._ModuleNS.EllesmereUIChat
	local ellesmereWindows = ellesmereChat and ellesmereChat._chatWins or {}
	ChatFrameUtil.ForEachChatFrame(function(chatFrame)
		markShownLines(chatFrame)
		if ellesmereWindows[chatFrame] then markShownLines(ellesmereWindows[chatFrame].smf) end
	end)
	markSavedLines()
end

----------------------------------------------------------------------------------------------------
-- Shown only around the group windows
----------------------------------------------------------------------------------------------------
local groupWindows = {}
local function isGroupWindowOpen()
	for window in pairs(groupWindows) do
		if window:IsVisible() then return true end
	end
	return false
end

local function isGroupBuilding()
	return isGroupWindowOpen() or time() - ForeverPlannerDB.people.groupBuildingAt < hideSeconds
end

-- It reads every chat line, so in combat it waits for its end (PLAYER_REGEN_ENABLED).
local function showOrHideMarks()
	if InCombatLockdown() or isGroupBuilding() == isShowing then return end
	isShowing = not isShowing
	updateMarks()
end

-- The 5 seconds more are for a timer that runs a little ahead of time().
local function hideMarksAfter(seconds)
	C_Timer.After(seconds + 5, showOrHideMarks)
end

local function noteGroupBuilding()
	ForeverPlannerDB.people.groupBuildingAt = time()
	showOrHideMarks()
	hideMarksAfter(hideSeconds)
end

local function followWindow(window)
	if not window or groupWindows[window] then return end
	groupWindows[window] = true
	window:HookScript("OnShow", noteGroupBuilding)
	window:HookScript("OnHide", noteGroupBuilding)
	if window:IsVisible() then noteGroupBuilding() end
end

-- Both windows are made when they first open, so they are looked for at each search result, at each copy and when a
-- window fills its first dropdown (addRowMenuButton).
-- The two tabs of Looking For Group count, not the window: its third tab, the Who List, opens after every /who.
local function followLists()
	followWindow(LFGListingFrame)
	followWindow(LFGBrowseFrame)
	followWindow(LFGForeverFrame)
	followList(LFGBrowseFrame)
	local content = LFGForeverFrame and LFGForeverFrame.Content
	if not content then return end
	followList(content.ListPanel)
	local filterPanel = content.FilterPanel
	followList(filterPanel and filterPanel.WhisperLog)
	followList(filterPanel and filterPanel.PlayerRatings)
end

-- The right-click menu of a row in either list has no tag for Menu.ModifyMenu. It is known by the row under the mouse and
-- by its title, the row's player. The mouse can be on the guild icon inside the row.
local addRowMenuButton = Planner.Measured("hook:group finder menu", function(_, _, rootDescription)
	if LFGForeverFrame and not groupWindows[LFGForeverFrame] or LFGBrowseFrame and not groupWindows[LFGBrowseFrame] then
		C_Timer.After(0, followLists)
	end
	local focus = GetMouseFoci()[1]
	if not focus or focus:IsForbidden() then return end
	local parent = focus:GetParent()
	local resultID = focus.resultID or parent and not parent:IsForbidden() and parent.resultID
	if not resultID then return end
	local result = C_LFGList.GetSearchResultInfo(resultID)
	local name = result and result.leaderName
	if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return end
	local isRowMenu = false
	for _, title in rootDescription:EnumerateElementDescriptions() do
		isRowMenu = MenuUtil.GetElementText(title) == name
		break
	end
	if not isRowMenu then return end
	rootDescription:CreateDivider()
	Planner.AddCopyLinkButton(rootDescription, name)
end)

function Planner.HookGroupFinders()
	if not (Menu and Menu.PopulateDescription and ScrollUtil and GetMouseFoci) then return end
	hooksecurefunc(Menu, "PopulateDescription", addRowMenuButton)
	local searchFrame = CreateFrame("Frame")
	searchFrame:SetScript("OnEvent", Planner.MeasuredEvents(function(_, event)
		if event == "PLAYER_REGEN_ENABLED" then
			showOrHideMarks()
		elseif event == "PLAYER_LOGOUT" then
			-- A /reload closes no window.
			if isGroupWindowOpen() then ForeverPlannerDB.people.groupBuildingAt = time() end
		else
			followLists()
		end
	end))
	searchFrame:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
	searchFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	searchFrame:RegisterEvent("PLAYER_LOGOUT")
end

function Planner.MarkCopiedLink(name)
	ForeverPlannerDB.people.linkCopiedAt[nameKey(name)] = time()
	followLists()
	noteGroupBuilding()
	updateMarks()
end

function Planner.HookChatNames()
	local people = ForeverPlannerDB.people
	people.linkCopiedAt = people.linkCopiedAt or {}
	for key, copiedAt in pairs(people.linkCopiedAt) do
		if time() - copiedAt >= markSeconds then people.linkCopiedAt[key] = nil end
	end
	people.groupBuildingAt = people.groupBuildingAt or 0
	isShowing = isGroupBuilding()
	if isShowing then hideMarksAfter(hideSeconds - (time() - people.groupBuildingAt)) end
	if not (ChatFrameUtil and ChatFrameUtil.AddSenderNameFilter) then return end
	markSavedLines()
	ChatFrameUtil.AddSenderNameFilter(markSender)
end
