-- /fp dump: how the open window lays out in the real game, as one line of JSON for the AI chat. It walks the shown
-- tab's frames and lists every shown text with its place and size, and the problems: cut text, text over text, and
-- text or buttons that stick out of their button, card or the window. addon/tests/layout-compare.lua compares a paste
-- with the test stubs' layout.

local _, Planner = ...

local maxTexts, maxProblems, maxTextLength = 400, 60, 120

-- false for an unknown edge: JSON arrays keep their places.
local function rounded(value) return value and math.floor(value + 0.5) or false end

-- Color codes take no space; an icon or atlas in the text stays as |T|t, which the stubs measure as one icon.
local function plainText(text)
	local plain = tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]*|t", "|T|t"):gsub("|A[^|]*|a", "|T|t")
	return plain
end

-- Edges from the region's own methods, in the window's scale (a region with its own scale counts in its own); the
-- compare tool passes its own (the stubs know only left and right).
local function regionEdges(region, window)
	local left, right, top, bottom = region:GetLeft(), region:GetRight(), region:GetTop(), region:GetBottom()
	local factor = region:GetEffectiveScale() / window:GetEffectiveScale()
	if factor == 1 or not (left and right and top and bottom) then return left, right, top, bottom end
	return left * factor, right * factor, top * factor, bottom * factor
end

-- Boxes are in window units from the window's top-left corner, y down. Nil edges are unknown (the stubs know no y).
-- The part of box that clip leaves.
local function clipped(box, clip)
	if not clip then return box end
	local result = { left = box.left, right = box.right, top = box.top, bottom = box.bottom }
	if clip.left and result.left then result.left = math.max(result.left, clip.left) end
	if clip.right and result.right then result.right = math.min(result.right, clip.right) end
	if clip.top and result.top then result.top = math.max(result.top, clip.top) end
	if clip.bottom and result.bottom then result.bottom = math.min(result.bottom, clip.bottom) end
	return result
end

local function isEmpty(box)
	return (box.left and box.right and box.right - box.left < 1) or (box.top and box.bottom and box.bottom - box.top < 1)
end

-- How far box sticks out of outer, in px, and on which side; nil when it stays inside (1 px slack).
local function stickingOut(box, outer)
	local worst, side = 1, nil
	local function test(amount, name)
		if amount and amount > worst then worst, side = amount, name end
	end
	if box.left and outer.left then test(outer.left - box.left, "left") end
	if box.right and outer.right then test(box.right - outer.right, "right") end
	if box.top and outer.top then test(outer.top - box.top, "top") end
	if box.bottom and outer.bottom then test(box.bottom - outer.bottom, "bottom") end
	if side then return side, rounded(worst) end
end

-- The box the text draws in, not the font string's own box: a left aligned single line fills only its string width.
local function drawnBox(fontString, box, stringWidth)
	local width = box.right and box.left and box.right - box.left
	if not width or (fontString:GetNumLines() or 1) > 1 or stringWidth >= width then return box end
	local justify = fontString:GetJustifyH() or "LEFT"
	local result = { top = box.top, bottom = box.bottom }
	if justify == "RIGHT" then result.left, result.right = box.right - stringWidth, box.right
	elseif justify == "CENTER" then
		local middle = (box.left + box.right) / 2
		result.left, result.right = middle - stringWidth / 2, middle + stringWidth / 2
	else result.left, result.right = box.left, box.left + stringWidth end
	-- A single line in a taller box: only its line height, so a row-high label does not clash with the next line.
	local lineHeight = fontString:GetStringHeight()
	if lineHeight and box.top and box.bottom and box.bottom - box.top > lineHeight then
		local justifyV = fontString:GetJustifyV() or "MIDDLE"
		if justifyV == "TOP" then result.bottom = box.top + lineHeight
		elseif justifyV == "BOTTOM" then result.top = box.bottom - lineHeight
		else
			local middle = (box.top + box.bottom) / 2
			result.top, result.bottom = middle - lineHeight / 2, middle + lineHeight / 2
		end
	end
	return result
end

local function isClipping(frame)
	return frame:GetObjectType() == "ScrollFrame" or (frame.DoesClipChildren and frame:DoesClipChildren()) or false
end

-- The key the parent keeps this child under, its global name, or its place among the parent's children.
local function childName(parent, child, index)
	for key, value in pairs(parent) do
		if value == child and type(key) == "string" then return key end
	end
	local globalName = child:GetName()
	return type(globalName) == "string" and globalName or ("#" .. index)
end

-- The report for window (the full window or the mini). geometry: a function that gives a region's left, right, top
-- and bottom (default its own methods).
function Planner.LayoutDump(window, tabName, geometry)
	geometry = geometry or regionEdges
	local windowLeft, windowRight, windowTop, windowBottom = geometry(window, window)
	local function relativeBox(region)
		local left, right, top, bottom = geometry(region, window)
		return { left = left and windowLeft and left - windowLeft, right = right and windowLeft and right - windowLeft,
			top = top and windowTop and windowTop - top, bottom = bottom and windowTop and windowTop - bottom }
	end
	local windowBox = relativeBox(window)
	local report = { report = "Fika Planner layout", version = Planner.addonVersion, tab = tabName, scale = window:GetScale(),
		window = { rounded(windowRight and windowLeft and windowRight - windowLeft), rounded(windowTop and windowBottom and windowTop - windowBottom) },
		isAuctionHouseOpen = Planner.isAuctionHouseOpen, texts = {}, problems = {} }
	local summary = { frames = 0, texts = 0, cut = 0, overlaps = 0, outside = 0 }
	local shownTexts = {}
	-- Text over text takes at most a third of the places: an open popover over the rows must not push out the rest.
	local overlapsListed = 0
	local function addProblem(problem)
		if problem[1] == "text over text" then
			if overlapsListed >= maxProblems / 3 then return end
			overlapsListed = overlapsListed + 1
		end
		if #report.problems < maxProblems then report.problems[#report.problems + 1] = problem end
	end

	local function visitText(fontString, parentFrame, parentBox, clip)
		local text = fontString:GetText()
		if not text or text == "" then return end
		local box = (relativeBox(fontString))
		local stringWidth = fontString:GetStringWidth() or 0
		local drawn = drawnBox(fontString, box, stringWidth)
		local seen = clipped(drawn, clip)
		if isEmpty(seen) then return end
		summary.texts = summary.texts + 1
		local plain = plainText(text)
		if #plain > maxTextLength then plain = plain:sub(1, maxTextLength) .. "..." end
		local fontFile, fontSize = fontString:GetFont()
		local isCut = fontString.IsTruncated and fontString:IsTruncated() or false
		local entry = { plain, rounded(box.left), rounded(box.top), rounded(box.right and box.left and box.right - box.left),
			rounded(box.top and box.bottom and box.bottom - box.top), math.floor(stringWidth * 10 + 0.5) / 10,
			fontFile and (fontFile:match("([^\\/]+)$") or fontFile):lower() or "", rounded(fontSize), fontString:GetNumLines() or 1, isCut and 1 or 0 }
		if #report.texts < maxTexts then report.texts[#report.texts + 1] = entry else report.textsOmitted = (report.textsOmitted or 0) + 1 end
		-- A text that ends in "..." on purpose (mayShorten: its hover has the whole text) is no problem.
		if isCut and not fontString.mayShorten then
			summary.cut = summary.cut + 1
			-- The width the whole text needs, where the client tells it.
			local neededWidth = fontString.GetUnboundedStringWidth and fontString:GetUnboundedStringWidth() or stringWidth
			addProblem({ "cut", plain, entry[2], entry[3], entry[4], math.floor(neededWidth * 10 + 0.5) / 10 })
		end
		-- A list scrolls up and down, so only its left and right edges cut a text.
		local side, amount = stickingOut({ left = drawn.left, right = drawn.right }, clip or {})
		if side then
			summary.outside = summary.outside + 1
			addProblem({ "cut by its list", plain, side, amount })
		end
		side, amount = stickingOut(seen, windowBox)
		if side then
			summary.outside = summary.outside + 1
			addProblem({ "out of window", plain, side, amount })
		elseif parentFrame:IsObjectType("Button") then
			side, amount = stickingOut(drawn, parentBox)
			if side then
				summary.outside = summary.outside + 1
				addProblem({ "out of its button", plain, side, amount })
			end
		end
		if seen.left and seen.right and seen.top and seen.bottom then
			shownTexts[#shownTexts + 1] = { plain = plain, box = seen, strata = parentFrame:GetFrameStrata() }
		end
	end

	-- isScrollChild: frame's parent clips it (a list's scroll target), so frame is not as high as its rows and they
	-- stick out below it by design. Its sides still hold its buttons.
	local function visitFrame(frame, path, box, clip, isScrollChild)
		summary.frames = summary.frames + 1
		local isClippingFrame = isClipping(frame)
		if isClippingFrame then clip = clipped(box, clip) end
		for _, region in ipairs({ frame:GetRegions() }) do
			if region:GetObjectType() == "FontString" and region:IsVisible() then visitText(region, frame, box, clip) end
		end
		for index, child in ipairs({ frame:GetChildren() }) do
			if child:IsVisible() then
				local childBox = (relativeBox(child))
				local seen = clipped(childBox, clip)
				-- Scrolled out of its list; a frame of no size still draws its children.
				if not (clip and not isEmpty(childBox) and isEmpty(seen)) then
					local childPath = path .. "." .. childName(frame, child, index)
					local side, amount = stickingOut(seen, windowBox)
					if side then
						summary.outside = summary.outside + 1
						addProblem({ "frame out of window", childPath, side, amount })
					elseif child:IsObjectType("Button") and not isClippingFrame and frame ~= window then
						side, amount = stickingOut(seen, isScrollChild and { left = box.left, right = box.right } or box)
						if side then
							summary.outside = summary.outside + 1
							addProblem({ "button out of its frame", childPath, side, amount })
						end
					end
					visitFrame(child, childPath, childBox, clip, isClippingFrame)
				end
			end
		end
	end
	visitFrame(window, "window", windowBox, nil)

	-- Text over text: boxes that share more than 2 px both ways. Sorted by top, so each text meets only the ones near it.
	-- Texts of another strata (a popover) are a layer above, not a clash.
	table.sort(shownTexts, function(a, b) return a.box.top < b.box.top end)
	for index, first in ipairs(shownTexts) do
		for otherIndex = index + 1, #shownTexts do
			local second = shownTexts[otherIndex]
			if second.box.top >= first.box.bottom - 2 then break end
			local across = math.min(first.box.right, second.box.right) - math.max(first.box.left, second.box.left)
			local down = math.min(first.box.bottom, second.box.bottom) - math.max(first.box.top, second.box.top)
			-- The same text at the same place is a shadow copy.
			local isSameText = first.plain == second.plain and math.abs(first.box.left - second.box.left) < 1
				and math.abs(first.box.top - second.box.top) < 1
			if across > 2 and down > 2 and not isSameText and first.strata == second.strata then
				summary.overlaps = summary.overlaps + 1
				addProblem({ "text over text", first.plain, second.plain, rounded(across), rounded(down) })
			end
		end
	end
	report.summary = summary
	return report
end

-- /fp dump: the shown tab of the open window. The player's own command, never in combat.
function Planner.ShowLayoutDump()
	if InCombatLockdown() then
		Planner.Print("the layout dump waits until combat ends: type /fp dump again then.")
		return
	end
	local report
	if Planner.IsWindowShown() then
		local tabName = Planner.ShownTab()
		report = Planner.LayoutDump(ForeverPlannerFrame, tabName)
	elseif ForeverPlannerMini and ForeverPlannerMini:IsShown() then
		report = Planner.LayoutDump(ForeverPlannerMini, "Mini")
	else
		Planner.Print("open the window on the tab to check, then type /fp dump.")
		return
	end
	local summary = report.summary
	Planner.Print(string.format("%s: %d texts, %d cut, %d text over text, %d out of place. Copy it and paste it in the AI chat.",
		report.tab, summary.texts, summary.cut, summary.overlaps, summary.outside))
	Planner.ShowCopyText(report)
end
