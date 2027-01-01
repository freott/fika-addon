-- Marks in front of a player's name for a day: a log icon after "Copy Warcraft Logs link" on them, a speech bubble after
-- you whispered them. In chat, on the lines already there and on every new line they write, and in the lists of the
-- game's Looking For Group window and of the LFG Forever addon. The right-click menu of those lists gets the link button
-- too. The marks show only while the player builds a group: 10 minutes after the last group window closed or the last
-- copy they go, until a window opens again.
local _, Planner = ...

-- After a day the logs can be new, so the mark goes.
local markSeconds = 24 * 60 * 60
local hideSeconds = 10 * 60
local isShowing = false
local logMark = Planner.Style.GlyphText("log", "green") .. " "
local whisperMark = Planner.Style.GlyphText("whisper", "whisper") .. " "
-- Any glyph of ours: EllesmereUI's saved lines can still have the check that stood here before the log icon.
local markPattern = "|T" .. Planner.Style.media:gsub("%p", "%%%0") .. "glyphs\\[^|]+|t "

-- "Kara-Dunn", "Kara Dunn" and "Kara Dunn-Ruleset" are "kara dunn".
local function nameKey(name)
	local key = name:gsub("%-", " "):lower()
	return key:match("^%S+ %S+") or key
end

local function isWithinDay(markedAt)
	return markedAt ~= nil and time() - markedAt < markSeconds
end

-- "" for a player with no mark.
local function marksOf(name)
	if not isShowing then return "" end
	local key, people = nameKey(name), FikaPlannerDB.people
	local copiedAt, whisperedAt = people.linkCopiedAt[key], people.whisperedAt[key]
	if not copiedAt and not whisperedAt then return "" end
	return (isWithinDay(copiedAt) and logMark or "") .. (isWithinDay(whisperedAt) and whisperMark or "")
end

-- The game's filter for the sender's name in a new chat line; nil leaves the name as it is.
local markSender = Planner.Measured("hook:chat names", function(_, shownName, _, senderName)
	if not isShowing then return nil end
	if type(senderName) ~= "string" or Fika.IsSecret(senderName) then return nil end
	local marks = marksOf(senderName)
	return marks ~= "" and marks .. shownName or nil
end)

-- A chat line links the name as "|Hplayer:Kara Dunn:120:WHISPER:...|h[Kara Dunn]|h", in a community channel as
-- "|HplayerCommunity:Kara Dunn:...".
local function withMarks(message)
	local linkedName = message:match("|Hplayer%a*:([^:|]+)")
	if not linkedName then return message end
	local plain = message:gsub(markPattern, "")
	local marks = marksOf(linkedName)
	if marks == "" then return plain end
	return (plain:gsub("|Hplayer%a*:[^|]+|h%[?", function(linkStart) return linkStart .. marks end, 1))
end

local function markShownLines(messageFrame)
	messageFrame:TransformMessages(function(message)
		if type(message) ~= "string" or Fika.IsSecret(message) then return false end
		return withMarks(message) ~= message
	end, function(message, ...) return withMarks(message), ... end)
end

-- EllesmereUI saves chat lines and shows a saved line again after a loading screen when chat has no line with the same
-- text, so its saved lines get the same marks.
local function markSavedLines()
	local savedLines = EllesmereUIChatScrollDB and EllesmereUIChatScrollDB.sessionLog
	if type(savedLines) ~= "table" then return end
	for _, line in ipairs(savedLines) do
		if type(line.message) == "string" and not Fika.IsSecret(line.message) then line.message = withMarks(line.message) end
	end
end

----------------------------------------------------------------------------------------------------
-- The lists of Looking For Group and LFG Forever
----------------------------------------------------------------------------------------------------
local markText = Planner.Measured("hook:group finder name", function(nameText, name)
	if type(name) ~= "string" or Fika.IsSecret(name) then return end
	local marks = marksOf(name)
	if marks ~= "" then nameText:SetText(marks .. name) end
end)

-- Both windows write the plain name again on every update of a row, so the marks follow each write. The hook's own write
-- starts with a mark, which is no player's name.
local hookedNames = {}
local function followRow(row)
	local nameText = row.Name
	if not nameText then return end
	if not hookedNames[nameText] then
		hookedNames[nameText] = true
		hooksecurefunc(nameText, "SetText", markText)
	end
	local text = nameText:GetText()
	if type(text) ~= "string" or Fika.IsSecret(text) then return end
	local name = text:gsub(markPattern, "")
	local wantedText = marksOf(name) .. name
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
	return isGroupWindowOpen() or time() - FikaPlannerDB.people.groupBuildingAt < hideSeconds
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
	FikaPlannerDB.people.groupBuildingAt = time()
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

-- Only the first whisper to a player in a day adds a mark. The marks are drawn once, a frame later, for all whispers of
-- that frame; in combat they wait for its end (PLAYER_REGEN_ENABLED).
local isWhisperUndrawn = false
local function drawWhisperMarks()
	if not isWhisperUndrawn or InCombatLockdown() then return end
	isWhisperUndrawn = false
	if isShowing then updateMarks() end
end

local function noteWhisper(name)
	if type(name) ~= "string" or Fika.IsSecret(name) then return end
	local whisperedAt, key = FikaPlannerDB.people.whisperedAt, nameKey(name)
	local isMarked = isWithinDay(whisperedAt[key])
	whisperedAt[key] = time()
	if isMarked or not isShowing or isWhisperUndrawn then return end
	isWhisperUndrawn = true
	if not InCombatLockdown() then C_Timer.After(0, drawWhisperMarks) end
end

-- The player a group window's right-click menu is for, nil for any other menu. The menu of LFG Forever's Whispers and
-- Player ratings is the game's friend menu with its own fields. The menu of a row in either list has no tag for
-- Menu.ModifyMenu: it is known by the row under the mouse and by its title, the row's player. The mouse can be on the
-- guild icon inside the row.
local function rowMenuPlayer(rootDescription)
	local contextData = rootDescription.contextData
	if contextData and contextData.lfgfPlayerMenu then return contextData.lfgfPlayerMenuFullName end
	local focus = GetMouseFoci()[1]
	if not focus or focus:IsForbidden() then return nil end
	local parent = focus:GetParent()
	local resultID = focus.resultID or parent and not parent:IsForbidden() and parent.resultID
	if not resultID then return nil end
	local result = C_LFGList.GetSearchResultInfo(resultID)
	local name = result and result.leaderName
	if type(name) ~= "string" or Fika.IsSecret(name) then return nil end
	for _, title in rootDescription:EnumerateElementDescriptions() do
		return MenuUtil.GetElementText(title) == name and name or nil
	end
end

-- LFG Forever has its own "View Warcraft Logs". It then does what our button does (the picked raid, the log icon), so the
-- menu has one line for it.
local addRowMenuButton = Planner.Measured("hook:group finder menu", function(_, _, rootDescription)
	if LFGForeverFrame and not groupWindows[LFGForeverFrame] or LFGBrowseFrame and not groupWindows[LFGBrowseFrame] then
		C_Timer.After(0, followLists)
	end
	local name = rowMenuPlayer(rootDescription)
	if not name then return end
	for _, entry in rootDescription:EnumerateElementDescriptions() do
		local text = MenuUtil.GetElementText(entry)
		if type(text) == "string" and text:find("Warcraft Logs", 1, true) then
			entry:SetResponder(function() Planner.CopyWarcraftLogsLink(name) end)
			return
		end
	end
	rootDescription:CreateDivider()
	Planner.AddCopyLinkButton(rootDescription, name)
end)

function Planner.HookGroupFinders()
	if not (Menu and Menu.PopulateDescription and ScrollUtil and GetMouseFoci) then return end
	hooksecurefunc(Menu, "PopulateDescription", addRowMenuButton)
	local eventFrame = CreateFrame("Frame")
	eventFrame:SetScript("OnEvent", Planner.MeasuredEvents(function(_, event, _, whisperedName)
		if event == "CHAT_MSG_WHISPER_INFORM" then
			noteWhisper(whisperedName)
		elseif event == "PLAYER_REGEN_ENABLED" then
			showOrHideMarks()
			drawWhisperMarks()
		elseif event == "PLAYER_LOGOUT" then
			-- A /reload closes no window.
			if isGroupWindowOpen() then FikaPlannerDB.people.groupBuildingAt = time() end
		else
			followLists()
		end
	end))
	eventFrame:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
	eventFrame:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
	eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	eventFrame:RegisterEvent("PLAYER_LOGOUT")
end

function Planner.MarkCopiedLink(name)
	FikaPlannerDB.people.linkCopiedAt[nameKey(name)] = time()
	followLists()
	noteGroupBuilding()
	updateMarks()
end

function Planner.HookChatNames()
	local people = FikaPlannerDB.people
	people.linkCopiedAt = people.linkCopiedAt or {}
	people.whisperedAt = people.whisperedAt or {}
	for _, markedAtByName in ipairs({ people.linkCopiedAt, people.whisperedAt }) do
		for key, markedAt in pairs(markedAtByName) do
			if not isWithinDay(markedAt) then markedAtByName[key] = nil end
		end
	end
	people.groupBuildingAt = people.groupBuildingAt or 0
	isShowing = isGroupBuilding()
	if isShowing then hideMarksAfter(hideSeconds - (time() - people.groupBuildingAt)) end
	if not (ChatFrameUtil and ChatFrameUtil.AddSenderNameFilter) then return end
	markSavedLines()
	ChatFrameUtil.AddSenderNameFilter(markSender)
end
