-- Whether a saved person is online, for the People tab: the guild list, the friend list and the group know for sure;
-- a /who on the player's click knows for 5 minutes; else when we last saw them (target, mouseover, chat, their
-- addon). Only for this player: nothing of it is shared. Seen times are saved in ForeverPlannerDB.people.seen.
local _, Planner = ...

-- A /who answer counts this long.
local whoSeconds = 5 * 60
-- A /who without an answer after this long is given up.
local whoTimeout = 6

-- Goes up when a status may have changed; the tab's key reads it.
Planner.peopleOnlineVersion = 0
local isListDirty = true
-- Lowered name or GUID -> { state = "online" | "offline", source, zone } from the guild, friends and group.
local listsByName, listsByGUID = {}, {}
-- Entry id -> { at = time(), isFound, zone, level } of the last /who.
local whoResults = {}
local pendingWho

local function seenTimes()
	local people = ForeverPlannerDB.people
	people.seen = people.seen or {}
	return people.seen
end

-- "Kara-Dunn" and "kara dunn" are "kara dunn"; a third word (a ruleset or realm suffix) is dropped as a second key.
local function nameKeys(rawName)
	if type(rawName) ~= "string" or rawName == "" then return nil end
	local name = Planner.PersonName((rawName:gsub("%-", " ")))
	if not name then return nil end
	local key = name:lower()
	local firstTwo = key:match("^(%S+ %S+) ")
	return key, firstTwo
end

local function changed()
	Planner.peopleOnlineVersion = Planner.peopleOnlineVersion + 1
	Planner.RequestRefresh("people")
end

----------------------------------------------------------------------------------------------------
-- The guild, friend and group lists: read again only when the tab asks after one of them changed
----------------------------------------------------------------------------------------------------
local function addListed(name, guid, isOnline, source, zone)
	local status = { state = isOnline and "online" or "offline", source = source, zone = isOnline and zone ~= "" and zone or nil }
	local key, firstTwo = nameKeys(name)
	-- The group knows best, then the guild, then friends: a later list does not overwrite an earlier one.
	if key and not listsByName[key] then listsByName[key] = status end
	if firstTwo and not listsByName[firstTwo] then listsByName[firstTwo] = status end
	if guid and not listsByGUID[guid] then listsByGUID[guid] = status end
end

local function readLists()
	isListDirty = false
	listsByName, listsByGUID = {}, {}
	if IsInGroup and IsInGroup() then
		local isRaid = IsInRaid()
		for index = 1, GetNumGroupMembers() do
			local unit = isRaid and ("raid" .. index) or ("party" .. index)
			if UnitExists(unit) and not UnitIsUnit(unit, "player") then
				local person = Planner.PersonFromUnit(unit)
				if person then addListed(person.name, person.guid, UnitIsConnected(unit), "In your group") end
			end
		end
	end
	if IsInGuild and IsInGuild() and GetNumGuildMembers then
		for index = 1, GetNumGuildMembers() do
			local name, _, _, _, _, zone, _, _, isOnline, _, _, _, _, _, _, _, guid = GetGuildRosterInfo(index)
			if name then addListed(name, guid, isOnline, "In your guild list", zone) end
		end
	end
	if C_FriendList and C_FriendList.GetNumFriends then
		for index = 1, C_FriendList.GetNumFriends() do
			local info = C_FriendList.GetFriendInfoByIndex(index)
			if info and info.name then addListed(info.name, info.guid, info.connected, "In your friend list", info.area) end
		end
	end
end

-- The guild list is sent only when asked for: at most once a minute while the tab draws.
local lastRosterAsk = -math.huge
function Planner.AskPeopleLists()
	if GetTime() - lastRosterAsk < 60 or InCombatLockdown() then return end
	lastRosterAsk = GetTime()
	if IsInGuild and IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
end

----------------------------------------------------------------------------------------------------
-- The status of one person
----------------------------------------------------------------------------------------------------
-- "just now", "5 min ago", "3 h ago", "2 days ago".
function Planner.PeopleAgoText(at)
	local minutes = math.floor((time() - at) / 60)
	if minutes < 1 then return "just now" end
	if minutes < 60 then return minutes .. " min ago" end
	if minutes < 24 * 60 then return math.floor(minutes / 60) .. " h ago" end
	local days = math.floor(minutes / (24 * 60))
	return days == 1 and "1 day ago" or days .. " days ago"
end

-- { state = "online" | "offline" | "seen", text, source (tooltip), isSure } or nil when nothing is known.
-- isSure: the guild, friend or group list says it, so a /who adds nothing.
function Planner.PersonStatus(entry)
	if isListDirty then readLists() end
	local listed = entry.guid and listsByGUID[entry.guid] or listsByName[entry.name:lower()]
	if listed then
		local text = listed.state == "online" and ("Online" .. (listed.zone and (", " .. listed.zone) or "")) or "Offline"
		return { state = listed.state, text = text, source = listed.source, isSure = true }
	end
	local who = whoResults[entry.id]
	if who and time() - who.at <= whoSeconds then
		if who.isFound then
			return { state = "online", text = "Online" .. (who.zone and (", " .. who.zone) or ""), source = "Who search " .. Planner.PeopleAgoText(who.at) }
		end
		return { state = "offline", text = "Offline", source = "Who search found nobody " .. Planner.PeopleAgoText(who.at) }
	end
	local seenAt = seenTimes()[entry.id]
	if seenAt then
		local how = ForeverPlannerDB.people.seenHow and ForeverPlannerDB.people.seenHow[entry.id]
		return { state = "seen", text = "Seen " .. Planner.PeopleAgoText(seenAt), source = how or "You saw them" }
	end
	return nil
end

function Planner.IsWhoPending()
	return pendingWho ~= nil
end

----------------------------------------------------------------------------------------------------
-- Seen: target, mouseover, chat lines and their addon
----------------------------------------------------------------------------------------------------
local seenSources = { target = "Your target", mouseover = "Under your mouse", chat = "In chat", addon = "Their Fika Planner said hello" }

-- guid or name of a player just seen; how is a key of seenSources.
function Planner.NotePersonSeen(guid, name, how)
	if not Planner.HasPeople() then return end
	local entry = guid and Planner.PersonByGUID(guid)
	if not entry and name then
		local key, firstTwo = nameKeys(name)
		entry = key and (Planner.PersonByName(key) or (firstTwo and Planner.PersonByName(firstTwo)))
	end
	if not entry then return end
	local seen = seenTimes()
	local wasRecent = seen[entry.id] and time() - seen[entry.id] < 60
	seen[entry.id] = time()
	ForeverPlannerDB.people.seenHow = ForeverPlannerDB.people.seenHow or {}
	ForeverPlannerDB.people.seenHow[entry.id] = seenSources[how] or seenSources.chat
	-- The text says minutes: a second sighting within a minute changes nothing shown.
	if not wasRecent then changed() end
end

-- The GUID first; the name only for people saved without one.
local function noteUnit(unit, how)
	local guid = UnitGUID(unit)
	if not guid or (issecretvalue and issecretvalue(guid)) or not guid:find("^Player") then return end
	if Planner.PersonByGUID(guid) then return Planner.NotePersonSeen(guid, nil, how) end
	local name = NameUtil and NameUtil.FormatUnitNameForDisplay and NameUtil.FormatUnitNameForDisplay(unit)
	if type(name) == "string" and not (issecretvalue and issecretvalue(name)) then Planner.NotePersonSeen(nil, name, how) end
end

----------------------------------------------------------------------------------------------------
-- /who on the player's click
----------------------------------------------------------------------------------------------------
local function finishWho(isAnswered)
	local pending = pendingWho
	if not pending then return end
	pendingWho = nil
	if C_FriendList.SetWhoToUi then C_FriendList.SetWhoToUi(false) end
	-- The game shows its Who list for the answer; it goes again unless the player had it open.
	if isAnswered and not pending.wasFriendsFrameShown and FriendsFrame and FriendsFrame:IsShown() then HideUIPanel(FriendsFrame) end
	changed()
end

local function readWhoResults()
	local pending = pendingWho
	if not pending then return end
	local wanted = pending.name:lower()
	local result = { at = time(), isFound = false }
	for index = 1, C_FriendList.GetNumWhoResults() do
		local info = C_FriendList.GetWhoInfo(index)
		local key, firstTwo = nameKeys(info and info.fullName)
		if key == wanted or firstTwo == wanted then
			result.isFound, result.zone, result.level = true, info.area ~= "" and info.area or nil, info.level
		end
	end
	whoResults[pending.id] = result
	if result.isFound then
		seenTimes()[pending.id] = time()
		ForeverPlannerDB.people.seenHow = ForeverPlannerDB.people.seenHow or {}
		ForeverPlannerDB.people.seenHow[pending.id] = "Who search"
	end
	finishWho(true)
end

-- Check: one /who for this person; the answer comes with WHO_LIST_UPDATE. Not in combat, one at a time.
function Planner.CheckPersonOnline(entry)
	if pendingWho or InCombatLockdown() or not (C_FriendList and C_FriendList.SendWho) then return false end
	pendingWho = { id = entry.id, name = entry.name, wasFriendsFrameShown = FriendsFrame and FriendsFrame:IsShown() or false }
	if C_FriendList.SetWhoToUi then C_FriendList.SetWhoToUi(true) end
	C_FriendList.SendWho('n-"' .. entry.name .. '"')
	local asked = pendingWho
	C_Timer.After(whoTimeout, function()
		if pendingWho == asked then finishWho(false) end
	end)
	changed()
	return true
end

----------------------------------------------------------------------------------------------------
-- Events
----------------------------------------------------------------------------------------------------
local listEvents = { GUILD_ROSTER_UPDATE = true, FRIENDLIST_UPDATE = true, GROUP_ROSTER_UPDATE = true }
local chatEvents = { CHAT_MSG_SAY = true, CHAT_MSG_YELL = true, CHAT_MSG_CHANNEL = true, CHAT_MSG_WHISPER = true, CHAT_MSG_GUILD = true,
	CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true, CHAT_MSG_RAID = true, CHAT_MSG_RAID_LEADER = true }
local isListChangeHeld = false

local onlineFrame = CreateFrame("Frame")
local function onOnlineEvent(_, event, ...)
	if listEvents[event] then
		-- Only noted: the lists are read when the tab draws.
		isListDirty = true
		if InCombatLockdown() then
			isListChangeHeld = true
			return
		end
		changed()
	elseif event == "PLAYER_REGEN_ENABLED" then
		if isListChangeHeld then
			isListChangeHeld = false
			changed()
		end
	elseif InCombatLockdown() or not Planner.HasPeople() then
		-- Sightings are not worth any work in a fight, nor without anyone saved.
		return
	elseif chatEvents[event] then
		local name, guid = select(2, ...), select(12, ...)
		if issecretvalue and (issecretvalue(name) or issecretvalue(guid)) then return end
		Planner.NotePersonSeen(guid, name, "chat")
	elseif event == "PLAYER_TARGET_CHANGED" then
		noteUnit("target", "target")
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		noteUnit("mouseover", "mouseover")
	elseif event == "WHO_LIST_UPDATE" then
		readWhoResults()
	end
end
onlineFrame:SetScript("OnEvent", Planner.MeasuredEvents(onOnlineEvent))
for _, eventName in ipairs({ "GUILD_ROSTER_UPDATE", "FRIENDLIST_UPDATE", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED",
	"UPDATE_MOUSEOVER_UNIT", "WHO_LIST_UPDATE", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_CHANNEL", "CHAT_MSG_WHISPER", "CHAT_MSG_GUILD",
	"CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER" }) do
	pcall(onlineFrame.RegisterEvent, onlineFrame, eventName)
end
