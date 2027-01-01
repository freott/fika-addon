-- People: players to remember without adding them as friends (a crafter with a rare recipe, a mage with portals),
-- with tags and a note. Saved for the account in FikaPlannerDB.people and shared with every Fika Planner the
-- addon can reach: the guild and Battle.net friends in this game. Anyone can add, change or delete; per entry the
-- newest change wins and a delete stays a delete.
local _, Planner = ...

local prefix = "FPPeople"
local protocolVersion = "1"
Planner.peopleLimits = { note = 500, tag = 24, tags = 8, name = 40, entries = 1000 }
-- Addon messages carry at most 255 bytes: a message goes out in pieces with a "seq:index:total:" head.
local pieceSize = 220
-- Seconds between two pieces: the server drops a fast burst.
local sendGap = 0.3
-- Pieces of a message not complete after this long are dropped.
local pieceTimeout = 60
-- Messages that came in during combat wait for its end; more than this are dropped.
local maxHeldMessages = 300

-- Goes up when an entry changes; the tab and the tooltip index read it.
Planner.peopleVersion = 0

local function store()
	local people = FikaPlannerDB.people
	if not people then
		people = { entries = {}, peers = {} }
		FikaPlannerDB.people = people
	end
	people.entries, people.peers = people.entries or {}, people.peers or {}
	return people
end

-- Words with a capital first letter and single spaces: "kara  dunn" is "Kara Dunn". Letters past ASCII stay.
function Planner.PersonName(text)
	local words = {}
	for word in tostring(text or ""):gmatch("%S+") do
		if word:byte(1) < 128 then word = word:sub(1, 1):upper() .. word:sub(2):lower() end
		words[#words + 1] = word
	end
	local name = table.concat(words, " ")
	return name ~= "" and name:sub(1, Planner.peopleLimits.name) or nil
end

-- A unit's first and last name, or nil for a unit that is not a player or whose name is secret now.
local function unitName(unit)
	if not (unit and UnitExists(unit) and UnitIsPlayer(unit)) then return nil end
	local name = NameUtil and NameUtil.FormatUnitNameForDisplay and NameUtil.FormatUnitNameForDisplay(unit)
	if not name then
		local first, last = UnitName(unit)
		name = first and (last and last ~= "" and (first .. " " .. last) or first)
	end
	if Fika.IsSecret(name) then return nil end
	return Planner.PersonName(name)
end

-- What the editor can fill in from a unit: name, class, level and GUID.
function Planner.PersonFromUnit(unit)
	local name = unitName(unit)
	if not name then return nil end
	local _, classFile = UnitClass(unit)
	local guid, level = UnitGUID(unit), UnitLevel(unit)
	if Fika.IsSecret(guid, level, classFile) then guid, level, classFile = nil, nil, nil end
	return { name = name, classFile = classFile, level = level and level > 0 and level or nil, guid = guid }
end

-- Tags typed as "Crafter, portals" become { "Crafter", "Portals" }: no doubles, at most peopleLimits.tags.
function Planner.ParseTags(text)
	local tags, seen = {}, {}
	for part in tostring(text or ""):gmatch("[^,]+") do
		local tag = Planner.PersonName(part)
		tag = tag and tag:sub(1, Planner.peopleLimits.tag)
		if tag and not seen[tag:lower()] and #tags < Planner.peopleLimits.tags then
			seen[tag:lower()] = true
			tags[#tags + 1] = tag
		end
	end
	return tags
end

----------------------------------------------------------------------------------------------------
-- Reading
----------------------------------------------------------------------------------------------------
-- Live entries (not deleted), by name.
local sortedCache, sortedVersion
function Planner.PeopleEntries()
	if sortedVersion == Planner.peopleVersion and sortedCache then return sortedCache end
	local entries = {}
	for _, entry in pairs(store().entries) do
		if not entry.deleted then entries[#entries + 1] = entry end
	end
	table.sort(entries, function(a, b)
		if a.name:lower() ~= b.name:lower() then return a.name:lower() < b.name:lower() end
		return a.id < b.id
	end)
	sortedCache, sortedVersion = entries, Planner.peopleVersion
	return entries
end

-- Every tag in use with its count, most used first.
function Planner.PeopleTags()
	local counts, names = {}, {}
	for _, entry in ipairs(Planner.PeopleEntries()) do
		for _, tag in ipairs(entry.tags or {}) do
			local key = tag:lower()
			counts[key] = (counts[key] or 0) + 1
			names[key] = names[key] or tag
		end
	end
	local tags = {}
	for key, count in pairs(counts) do tags[#tags + 1] = { tag = names[key], count = count } end
	table.sort(tags, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return a.tag:lower() < b.tag:lower()
	end)
	return tags
end

-- The entries that match a search text (name, tags and note) and a tag (nil for all).
function Planner.FilterPeople(entries, searchText, tag)
	local needle = strtrim(searchText or ""):lower()
	local wantedTag = tag and tag:lower()
	local shown = {}
	for _, entry in ipairs(entries) do
		local hasTag = not wantedTag
		for _, entryTag in ipairs(entry.tags or {}) do
			if entryTag:lower() == wantedTag then hasTag = true end
		end
		-- Links in the note count by their shown text. Before lower: it makes |H and |h the same.
		local note = (entry.note or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
		local text = (entry.name .. " " .. table.concat(entry.tags or {}, " ") .. " " .. note):lower()
		if hasTag and (needle == "" or text:find(needle, 1, true)) then shown[#shown + 1] = entry end
	end
	return shown
end

-- Lowered name and GUID -> entry, for the unit tooltip.
local indexCache, indexVersion
local function personIndex()
	if indexVersion == Planner.peopleVersion and indexCache then return indexCache end
	indexCache = { byName = {}, byGUID = {} }
	for _, entry in ipairs(Planner.PeopleEntries()) do
		indexCache.byName[entry.name:lower()] = entry
		if entry.guid then indexCache.byGUID[entry.guid] = entry end
	end
	indexVersion = Planner.peopleVersion
	return indexCache
end
function Planner.PersonByName(name)
	return name and personIndex().byName[name:lower()]
end
function Planner.PersonByGUID(guid)
	return guid and personIndex().byGUID[guid]
end
-- Whether any saved person has a GUID or a name to look up: the online events return at once without.
function Planner.HasPeople()
	return next(personIndex().byName) ~= nil
end

-- Whether an entry was written by one of this account's characters.
function Planner.IsOwnPerson(entry)
	if not entry.by then return true end
	if entry.by == Planner.PlayerFullName() then return true end
	for _, character in pairs(FikaPlannerDB.characters) do
		if character.fullName == entry.by then return true end
	end
	return false
end

----------------------------------------------------------------------------------------------------
-- The wire: entries and hellos as text
----------------------------------------------------------------------------------------------------
local function encode(value)
	return (tostring(value or ""):gsub("[%%^,|\001-\031]", function(char) return string.format("%%%02X", char:byte()) end))
end
local function decode(text)
	return (text:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end
-- Splits on "^" and keeps empty fields.
local function fields(text)
	local list = {}
	for field in (text .. "^"):gmatch("([^^]*)%^") do list[#list + 1] = field end
	return list
end

local function entryMessage(entry)
	local tags = {}
	for index, tag in ipairs(entry.tags or {}) do tags[index] = encode(tag) end
	return table.concat({ "E", encode(entry.id), entry.at, encode(entry.by), encode(entry.name), encode(entry.classFile),
		entry.level or "", table.concat(tags, ","), encode(entry.note), entry.deleted and "1" or "0", encode(entry.guid) }, "^")
end

-- Notes from others keep color codes and links only: no textures or other escape codes.
local function cleanNote(note)
	note = note:gsub("||", "\001")
	note = note:gsub("|([^cHhr])", "%1"):gsub("\001", "||")
	return note:sub(1, Planner.peopleLimits.note * 3)
end

local function entryFromFields(list)
	local id, at = decode(list[2] or ""), tonumber(list[3])
	if id == "" or #id > 80 or not at then return nil end
	local tags = {}
	for tag in (list[8] or ""):gmatch("[^,]+") do
		if #tags < Planner.peopleLimits.tags then tags[#tags + 1] = decode(tag):sub(1, Planner.peopleLimits.tag) end
	end
	local classFile = decode(list[6] or "")
	local entry = { id = id, at = at, by = decode(list[4] or ""), name = Planner.PersonName(decode(list[5] or "")), tags = tags,
		classFile = classFile ~= "" and RAID_CLASS_COLORS[classFile] and classFile or nil, level = tonumber(list[7]),
		note = cleanNote(decode(list[9] or "")), deleted = list[10] == "1" or nil, guid = list[11] and list[11] ~= "" and decode(list[11]) or nil }
	if entry.by == "" then entry.by = nil end
	if not entry.name then return nil end
	return entry
end

-- A short fingerprint of every entry's id and time: two stores with the same one hold the same.
local digestCache, digestVersion
local function digest()
	if digestVersion == Planner.peopleVersion and digestCache then return digestCache end
	local keys = {}
	for id, entry in pairs(store().entries) do keys[#keys + 1] = id .. ":" .. entry.at end
	table.sort(keys)
	local hash = 5381
	for _, key in ipairs(keys) do
		for index = 1, #key do hash = (hash * 33 + key:byte(index)) % 4294967296 end
	end
	digestCache, digestVersion = string.format("%x.%d", hash, #keys), Planner.peopleVersion
	return digestCache
end

----------------------------------------------------------------------------------------------------
-- Sending: a queue of pieces, one every sendGap seconds, never in combat
----------------------------------------------------------------------------------------------------
-- route: { kind = "GUILD" } or { kind = "BN", id = gameAccountID }.
local sendQueue, isPumping = {}, false
local nextSeq = math.random(1, 9999)

local function sendPiece(piece)
	if piece.route.kind == "BN" then
		if BNSendGameData then BNSendGameData(piece.route.id, prefix, piece.text) end
	elseif C_ChatInfo and C_ChatInfo.SendAddonMessage then
		C_ChatInfo.SendAddonMessage(prefix, piece.text, piece.route.kind)
	end
end

local pump
-- In combat the queue waits: combat end starts it again (startPump).
pump = function()
	if InCombatLockdown() then
		isPumping = false
		return
	end
	local piece = table.remove(sendQueue, 1)
	if piece then sendPiece(piece) end
	if sendQueue[1] then C_Timer.After(sendGap, pump) else isPumping = false end
end

local function startPump()
	if isPumping or not sendQueue[1] then return end
	isPumping = true
	C_Timer.After(0, pump)
end

local function send(route, message)
	nextSeq = nextSeq % 9999 + 1
	local total = math.max(1, math.ceil(#message / pieceSize))
	for index = 1, total do
		sendQueue[#sendQueue + 1] = { route = route,
			text = nextSeq .. ":" .. index .. ":" .. total .. ":" .. message:sub((index - 1) * pieceSize + 1, index * pieceSize) }
	end
	startPump()
end

-- Battle.net friends online in this game right now.
local function friendRoutes()
	local routes = {}
	if not (BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo) then return routes end
	for index = 1, BNGetNumFriends() do
		local account = C_BattleNet.GetFriendAccountInfo(index)
		local game = account and account.gameAccountInfo
		if game and game.isOnline and game.gameAccountID and game.clientProgram == (BNET_CLIENT_WOW or "WoW")
			and (not (game.wowProjectID and WOW_PROJECT_ID) or game.wowProjectID == WOW_PROJECT_ID) then
			routes[#routes + 1] = { kind = "BN", id = game.gameAccountID }
		end
	end
	return routes
end

local function everyRoute()
	local routes = friendRoutes()
	if IsInGuild and IsInGuild() then routes[#routes + 1] = { kind = "GUILD" } end
	return routes
end

local function helloMessage(isReply)
	return table.concat({ "H", protocolVersion, digest(), isReply and "1" or "0", encode(Planner.PlayerFullName()) }, "^")
end

local function sendEverything(route)
	for _, entry in pairs(store().entries) do send(route, entryMessage(entry)) end
end

local function broadcast(message)
	for _, route in ipairs(everyRoute()) do send(route, message) end
end

-- Your auction results (AuctionResults.lua) to everyone, when they changed since the last time.
function Planner.ShareAuctionResults()
	local message = Planner.AuctionResultsMessage(encode)
	if message and Planner.AuctionResultsChanged(message) then broadcast(message) end
end

-- Your AH prices of the Trends items (Trends.lua) to everyone: only the items whose message changed since the last time.
function Planner.SharePrices()
	for _, message in ipairs(Planner.ChangedSharedPrices(Planner.SharedPriceMessages(encode))) do broadcast(message) end
end

-- The AH favorites of your characters (Trends.lua) to everyone, when they changed since the last time.
function Planner.ShareFavorites()
	local message, hasAny = Planner.FavoritesMessage(encode)
	if Planner.FavoritesChanged(message) and (hasAny or Planner.favoritesShared) then
		Planner.favoritesShared = true
		broadcast(message)
	end
end

-- At login: tell everyone what this store holds; who holds something else answers with theirs. Your auction results and
-- prices go along.
function Planner.SayPeopleHello()
	broadcast(helloMessage(false))
	Planner.ShareAuctionResults()
	Planner.SharePrices()
	Planner.ShareFavorites()
end

----------------------------------------------------------------------------------------------------
-- Changing
----------------------------------------------------------------------------------------------------
local function changed()
	Planner.peopleVersion = Planner.peopleVersion + 1
	Planner.RequestRefresh("people")
end

-- Adds an entry (no id) or changes one. fields: name, tags, note, classFile, level, guid. Returns the entry.
function Planner.SavePerson(fields, id)
	local entries = store().entries
	local old = id and entries[id]
	local entry = {
		id = id or (Planner.PlayerFullName():gsub("%s", "") .. "-" .. time() .. "-" .. math.random(1000, 9999)),
		at = math.max(time(), old and old.at + 1 or 0), by = Planner.PlayerFullName(),
		name = Planner.PersonName(fields.name), tags = fields.tags or {}, note = (fields.note or ""):sub(1, Planner.peopleLimits.note * 3),
		classFile = fields.classFile, level = fields.level, guid = fields.guid,
	}
	if not entry.name then return nil end
	entries[entry.id] = entry
	changed()
	broadcast(entryMessage(entry))
	return entry
end

-- A delete stays as a small entry so the delete reaches everyone and an old copy does not bring it back.
function Planner.DeletePerson(id)
	local old = store().entries[id]
	if not old then return end
	local entry = { id = id, at = math.max(time(), old.at + 1), by = Planner.PlayerFullName(), name = old.name, tags = {}, note = "", deleted = true }
	store().entries[id] = entry
	changed()
	broadcast(entryMessage(entry))
end

-- An entry from another player: kept when it is newer than ours.
local function mergeEntry(entry)
	local entries = store().entries
	local old = entries[entry.id]
	if old and (old.at > entry.at or (old.at == entry.at and (old.by or "") >= (entry.by or ""))) then return false end
	if not old and not entry.deleted and #Planner.PeopleEntries() >= Planner.peopleLimits.entries then return false end
	entries[entry.id] = entry
	return true
end

-- Who shared with us lately: name -> time of their last message.
function Planner.PeoplePeers()
	return store().peers
end

----------------------------------------------------------------------------------------------------
-- Receiving
----------------------------------------------------------------------------------------------------
local pieces = {}
local function handleMessage(message, route, sender)
	local list = fields(message)
	local kind = list[1]
	if kind == "H" then
		if list[2] ~= protocolVersion then return end
		local name = decode(list[5] or "")
		if name == Planner.PlayerFullName() then return end
		if name ~= "" then
			store().peers[name] = time()
			if Planner.NotePersonSeen then Planner.NotePersonSeen(nil, name, "addon") end
		end
		-- Someone just logged in: they get our auction results and prices.
		if list[4] ~= "1" then
			local results = Planner.AuctionResultsMessage(encode)
			if results then send(route, results) end
			for _, message in ipairs(Planner.SharedPriceMessages(encode)) do send(route, message) end
			local favorites, hasFavorites = Planner.FavoritesMessage(encode)
			if hasFavorites then send(route, favorites) end
		end
		if list[3] == digest() then return end
		-- A hello gets our hello back and everything we hold; a reply gets everything we hold.
		if list[4] ~= "1" then send(route, helloMessage(true)) end
		sendEverything(route)
		Planner.RequestRefresh("people")
	elseif kind == "E" then
		local entry = entryFromFields(list)
		-- Our own entries come back too (the guild echoes, a friend sends all): only a newer copy changes anything,
		-- and after a reinstall they come home this way.
		if entry and mergeEntry(entry) then changed() end
	elseif kind == "R" then
		Planner.MergeAuctionResults(list, decode(list[4] or ""))
	elseif kind == "P" then
		Planner.MergeSharedPrices(list, decode(list[4] or ""))
	elseif kind == "F" then
		Planner.MergeFavorites(list, decode(list[4] or ""), decode(list[5] or ""))
	end
end

local function handlePiece(text, route, sender)
	local seq, index, total, chunk = text:match("^(%d+):(%d+):(%d+):(.*)$")
	index, total = tonumber(index), tonumber(total)
	if not (seq and index and total and index >= 1 and index <= total and total <= 64) then return end
	if total == 1 then return handleMessage(chunk, route, sender) end
	local key = tostring(sender) .. ":" .. seq
	local now = GetTime()
	for oldKey, partial in pairs(pieces) do
		if now - partial.at > pieceTimeout then pieces[oldKey] = nil end
	end
	local partial = pieces[key] or { at = now, parts = {}, count = 0 }
	pieces[key] = partial
	if not partial.parts[index] then
		partial.parts[index], partial.count = chunk, partial.count + 1
	end
	if partial.count == total then
		pieces[key] = nil
		handleMessage(table.concat(partial.parts), route, sender)
	end
end

local heldMessages = {}
local peopleFrame = CreateFrame("Frame")
local function onPeopleEvent(_, event, ...)
	if event == "PLAYER_REGEN_ENABLED" then
		local held = heldMessages
		heldMessages = {}
		for _, message in ipairs(held) do handlePiece(message[1], message[2], message[3]) end
		startPump()
		return
	end
	local messagePrefix, text, channel, sender = ...
	if messagePrefix ~= prefix or type(text) ~= "string" then return end
	local route
	if event == "BN_CHAT_MSG_ADDON" then
		route = { kind = "BN", id = sender }
	elseif channel == "GUILD" then
		route = { kind = "GUILD" }
	else
		return
	end
	-- In combat a message is only kept; it is read when combat ends.
	if InCombatLockdown() then
		if #heldMessages < maxHeldMessages then heldMessages[#heldMessages + 1] = { text, route, sender } end
		return
	end
	handlePiece(text, route, sender)
end
peopleFrame:SetScript("OnEvent", Planner.MeasuredEvents(onPeopleEvent))
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(prefix) end
for _, eventName in ipairs({ "CHAT_MSG_ADDON", "BN_CHAT_MSG_ADDON", "PLAYER_REGEN_ENABLED" }) do
	pcall(peopleFrame.RegisterEvent, peopleFrame, eventName)
end

----------------------------------------------------------------------------------------------------
-- The game's unit tooltip and right-click menus
----------------------------------------------------------------------------------------------------
-- "People: Crafter, Portals. Can make Flask of the Titans." under a saved player's tooltip.
function Planner.PersonTooltipLine(entry)
	local tags = table.concat(entry.tags or {}, ", ")
	local note = (entry.note or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
	local parts = {}
	if tags ~= "" then parts[#parts + 1] = tags .. "." end
	if note ~= "" then parts[#parts + 1] = note end
	return "People: " .. (#parts > 0 and table.concat(parts, " ") or "saved")
end

local function addTooltipLine(tooltip)
	if not FikaPlannerDB.settings.showPeopleInTooltips or tooltip ~= GameTooltip or not tooltip.GetUnit then return end
	local _, unit = tooltip:GetUnit()
	-- Hovered mobs can give a secret unit token, and UnitGUID errors on it from addon code.
	if not unit or Fika.IsSecret(unit) then return end
	local guid = UnitGUID(unit)
	if Fika.IsSecret(guid) then return end
	local entry = guid and personIndex().byGUID[guid]
	if not entry and not next(personIndex().byName) then return end
	entry = entry or Planner.PersonByName(unitName(unit))
	if not entry then return end
	local gold = Planner.Style.color.gold
	tooltip:AddLine(Planner.PersonTooltipLine(entry), gold[1], gold[2], gold[3], true)
end

-- Warcraft Logs keys a Forever character by region, ruleset and name: /character/eu/pvp/kara%20dunn. Players group only
-- inside their own ruleset, so ours is also theirs. The game rules give it: GetRealmName() is empty in Forever.
function Planner.WarcraftLogsLink(name)
	local isPvP = C_GameRules.IsGameRuleActive(Enum.GameRule.PvPRuleset)
	local isRoleplay = C_GameRules.IsGameRuleActive(Enum.GameRule.RPRuleset)
	local ruleset = isRoleplay and (isPvP and "roleplay-pvp" or "roleplay") or isPvP and "pvp" or "normal"
	-- "Kara-Dunn", as chat links a name, is "Kara Dunn". lower() leaves accented capitals (UTF-8 \195\128 to \195\158).
	local siteName = name:gsub("%-", " "):lower():gsub("\195([\128-\158])", function(letter) return "\195" .. string.char(letter:byte() + 32) end)
	local encodedName = siteName:gsub("%W", function(character) return ("%%%02X"):format(character:byte()) end)
	local zoneID = FikaPlannerDB.settings.warcraftLogsZone
	return ("https://forever.warcraftlogs.com/character/%s/%s/%s%s"):format(GetCurrentRegionName():lower(), ruleset, encodedName,
		zoneID > 0 and "?zone=" .. zoneID or "")
end

function Planner.CopyWarcraftLogsLink(name)
	Planner.ShowCopyText(Planner.WarcraftLogsLink(name), "Warcraft Logs link")
	Planner.MarkCopiedLink(name)
end

function Planner.AddCopyLinkButton(rootDescription, name)
	rootDescription:CreateButton("Copy Warcraft Logs link", function() Planner.CopyWarcraftLogsLink(name) end)
end

-- Unit menus (chat names, target, party, raid, guild): "Save to People", or "Edit in People" for a saved player, and
-- "Copy Warcraft Logs link", also on yourself.
local menuTags = { "MENU_UNIT_FRIEND", "MENU_UNIT_PLAYER", "MENU_UNIT_TARGET", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER",
	"MENU_UNIT_COMMUNITIES_GUILD_MEMBER", "MENU_UNIT_GUILD" }
local function addMenuEntry(_, rootDescription, contextData)
	if not contextData or Fika.IsSecret(contextData.name) then return end
	-- A unit that is no player (an NPC target) gets no entry; a chat name "Kara-Dunn" is "Kara Dunn".
	local person = contextData.unit and Planner.PersonFromUnit(contextData.unit)
		or not contextData.unit and { name = Planner.PersonName((tostring(contextData.name or ""):gsub("%-", " "))) }
	if not (person and person.name) then return end
	rootDescription:CreateDivider()
	if person.name ~= Planner.PersonName(Planner.PlayerFullName()) then
		local saved = Planner.PersonByName(person.name)
		rootDescription:CreateButton(saved and "Edit in People" or "Save to People", function()
			Planner.ShowPeopleEditor(saved and saved.id, person)
		end)
	end
	-- LFG Forever's menu can have a link of its own: addRowMenuButton (NameMarks.lua) looks once every entry is in.
	if not contextData.lfgfPlayerMenu then Planner.AddCopyLinkButton(rootDescription, person.name) end
end

-- A post call cannot be removed: turned off, it returns at once, and after a /reload it is not added at all.
local isTooltipHooked = false
function Planner.HookPeopleTooltip()
	if isTooltipHooked or not FikaPlannerDB.settings.showPeopleInTooltips then return end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType.Unit then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, Planner.Measured("hook:people tooltip", addTooltipLine))
		isTooltipHooked = true
	end
end

function Planner.HookPeople()
	Planner.HookPeopleTooltip()
	Planner.HookChatNames()
	Planner.HookGroupFinders()
	if Menu and Menu.ModifyMenu then
		local measuredMenu = Planner.Measured("hook:people menu", addMenuEntry)
		for _, tag in ipairs(menuTags) do pcall(Menu.ModifyMenu, tag, measuredMenu) end
	end
	C_Timer.After(15, Planner.SayPeopleHello)
end
