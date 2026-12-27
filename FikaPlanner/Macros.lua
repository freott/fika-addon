-- Macro find and replace for the Tools tab, and the banner for a macro that names gear the character no longer has.
-- No frames here, so the offline test can run all of it.

local _, Planner = ...

-- Account macros use indexes 1 to 120, character macros the indexes after that. MAX_ACCOUNT_MACROS is only
-- defined once the macro window has loaded, so it cannot be used here.
local accountMacroSlots = 120
Planner.macroMaxLength = 255

function Planner.ReadMacros()
	local macros = {}
	local accountCount, characterCount = GetNumMacros()
	local function addMacro(index, isCharacter)
		local name, icon, body = GetMacroInfo(index)
		if name then macros[#macros + 1] = { index = index, name = name, icon = icon, body = body or "", isCharacter = isCharacter } end
	end
	for index = 1, accountCount do addMacro(index, false) end
	for index = accountMacroSlots + 1, accountMacroSlots + characterCount do addMacro(index, true) end
	return macros
end

-- Ignores case and matches plain text, not Lua patterns.
function Planner.ReplaceText(text, findText, replaceText)
	local lowerText, lowerFind = text:lower(), findText:lower()
	local parts, position, count = {}, 1, 0
	while true do
		local first, last = lowerText:find(lowerFind, position, true)
		if not first then break end
		parts[#parts + 1] = text:sub(position, first - 1) .. replaceText
		position, count = last + 1, count + 1
	end
	parts[#parts + 1] = text:sub(position)
	return table.concat(parts), count
end

-- The macros that have findText: the macro, its new body, the first line that changes (old and new, and where
-- the found text starts in it), how many lines change, and isTooLong when the new body passes the limit.
function Planner.FindMacroMatches(macros, findText, replaceText)
	local matches = {}
	if strtrim(findText) == "" then return matches end
	local lowerFind = findText:lower()
	for _, macro in ipairs(macros) do
		local newBody, count = Planner.ReplaceText(macro.body, findText, replaceText)
		if count > 0 then
			local match = { macro = macro, newBody = newBody, changedLineCount = 0, isTooLong = #newBody > Planner.macroMaxLength }
			for line in (macro.body .. "\n"):gmatch("(.-)\n") do
				local foundAt = line:lower():find(lowerFind, 1, true)
				if foundAt then
					match.changedLineCount = match.changedLineCount + 1
					if not match.oldLine then
						match.oldLine, match.newLine, match.foundAt = line, (Planner.ReplaceText(line, findText, replaceText)), foundAt
					end
				end
			end
			matches[#matches + 1] = match
		end
	end
	return matches
end

-- Scope, index and name, so a tick survives a redraw.
function Planner.MacroKey(macro)
	return (macro.isCharacter and "character:" or "account:") .. macro.index .. ":" .. macro.name
end

-- Writes the new bodies of these matches. Returns the changed macros with their old bodies, for an undo, or
-- nil and the reason when nothing may change now. A macro whose text changed since the search is left alone.
function Planner.ReplaceInMacros(matches)
	if InCombatLockdown() then return nil, "Not in combat" end
	local changed = {}
	for _, match in ipairs(matches) do
		local macro = match.macro
		local name, icon, body = GetMacroInfo(macro.index)
		if name == macro.name and body == macro.body and not match.isTooLong then
			EditMacro(macro.index, name, icon, match.newBody)
			changed[#changed + 1] = { index = macro.index, name = name, icon = icon, oldBody = macro.body, newBody = match.newBody }
		end
	end
	return changed
end

-- Puts the old bodies back, where the macro still has the body the change gave it.
function Planner.UndoMacroChanges(changed)
	if InCombatLockdown() then return 0 end
	local restoredCount = 0
	for _, change in ipairs(changed) do
		local name, icon, body = GetMacroInfo(change.index)
		if name == change.name and body == change.newBody then
			EditMacro(change.index, name, icon, change.oldBody)
			restoredCount = restoredCount + 1
		end
	end
	return restoredCount
end

-- The item names a macro uses: after #showtooltip, /use, /equip and /equipslot <slot>, without [conditions],
-- split on ";" and ",". Slot and bag numbers are left out.
function Planner.MacroItemNames(body)
	local names = {}
	for line in (body .. "\n"):gmatch("(.-)\n") do
		local command, rest = line:match("^%s*([#/]%a+)%s+(.+)$")
		command = command and command:lower()
		if command == "#showtooltip" or command == "/use" or command == "/equip" or command == "/equipslot" then
			rest = rest:gsub("%b[]", "")
			for part in (rest .. ";"):gmatch("([^;,]*)[;,]") do
				local name = strtrim(part)
				if command == "/equipslot" then name = strtrim((name:gsub("^%d+%s*", ""))) end
				if name ~= "" and not name:match("^[%d%s]+$") then names[name] = true end
			end
		end
	end
	return names
end

-- The gear item that most macros name, that the character no longer has, and that the gear plan replaces.
-- itemByName: lowercase name -> plan item; replacementFor(item): the plan's item for that slot, or nil.
function Planner.MacroGearBanner(macros, itemByName, ownedIDs, replacementFor)
	local macroCounts, itemsByID = {}, {}
	for _, macro in ipairs(macros) do
		local counted = {}
		for name in pairs(Planner.MacroItemNames(macro.body)) do
			local item = itemByName[name:lower()]
			if item and not ownedIDs[item.itemID] and not counted[item.itemID] then
				counted[item.itemID] = true
				itemsByID[item.itemID] = item
				macroCounts[item.itemID] = (macroCounts[item.itemID] or 0) + 1
			end
		end
	end
	local best
	for itemID, macroCount in pairs(macroCounts) do
		local replacement = replacementFor(itemsByID[itemID])
		if replacement and replacement.itemID ~= itemID
			and (not best or macroCount > best.macroCount or (macroCount == best.macroCount and itemID < best.item.itemID)) then
			best = { item = itemsByID[itemID], replacement = replacement, macroCount = macroCount }
		end
	end
	return best
end
