-- A green check in front of a player's name in chat for a day after "Copy Warcraft Logs link" on them: on the lines
-- already in chat and on every new line they write.
local _, Planner = ...

-- After a day the logs can be new, so the check goes.
local markSeconds = 24 * 60 * 60
local mark = Planner.Style.GlyphText("check", "green") .. " "
local markPattern = mark:gsub("%p", "%%%0")

-- "Kara-Dunn", "Kara Dunn" and "Kara Dunn-Ruleset" are "kara dunn".
local function nameKey(name)
	local key = name:gsub("%-", " "):lower()
	return key:match("^%S+ %S+") or key
end

local function isCopied(name)
	local copiedAt = ForeverPlannerDB.people.linkCopiedAt[nameKey(name)]
	return copiedAt ~= nil and time() - copiedAt < markSeconds
end

-- The game's filter for the sender's name in a new chat line; nil leaves the name as it is.
local markSender = Planner.Measured("hook:chat names", function(_, shownName, _, senderName)
	if not next(ForeverPlannerDB.people.linkCopiedAt) then return nil end
	if type(senderName) ~= "string" or (issecretvalue and issecretvalue(senderName)) then return nil end
	return isCopied(senderName) and mark .. shownName or nil
end)

-- A chat line links the name as "|Hplayer:Kara Dunn:120:WHISPER:...|h[Kara Dunn]|h", in a community channel as
-- "|HplayerCommunity:Kara Dunn:...".
local function withMark(message)
	if type(message) ~= "string" or (issecretvalue and issecretvalue(message)) then return message end
	local linkedName = message:match("|Hplayer%a*:([^:|]+)")
	if not linkedName then return message end
	local plain = message:gsub(markPattern, "")
	if not isCopied(linkedName) then return plain end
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

function Planner.MarkCopiedLink(name)
	ForeverPlannerDB.people.linkCopiedAt[nameKey(name)] = time()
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

function Planner.HookChatNames()
	local people = ForeverPlannerDB.people
	people.linkCopiedAt = people.linkCopiedAt or {}
	for key, copiedAt in pairs(people.linkCopiedAt) do
		if time() - copiedAt >= markSeconds then people.linkCopiedAt[key] = nil end
	end
	if not (ChatFrameUtil and ChatFrameUtil.AddSenderNameFilter) then return end
	markSavedLines()
	ChatFrameUtil.AddSenderNameFilter(markSender)
end
