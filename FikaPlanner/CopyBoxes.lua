-- Text to copy (the picked enchants, in the Enchants view and in the list beside the trade window): a box per chat message,
-- its text marked for Ctrl+C (the game cannot write to the clipboard), and "Put in chat".

local _, Planner = ...
local Style = Planner.Style

Planner.enchantCopyTooltip = "Shows your picks as text to send to an enchanter."

-- Returns draw(messages, y, isFocusAsked): puts the boxes into content from y down, no message hides them, and returns the y
-- under them. onEscape: Escape in a box.
function Planner.BuildCopyBoxes(content, width, onEscape)
	local measure = Style.Text(content, Style.size.body)
	measure:Hide()
	local boxes = {}
	local function boxAt(index)
		if boxes[index] then return boxes[index] end
		local box = Style.EditBox(content, "")
		box.isCopyBox = true
		box:SetMultiLine(true)
		box:SetTextInsets(10, 10, 8, 8)
		box:SetSpacing(Style.lineSpacing)
		box:SetWidth(width)
		box:SetScript("OnEnterPressed", nil)
		box:SetScript("OnEscapePressed", onEscape)
		box:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
		-- Only for copying: a typed key puts the text back.
		box:HookScript("OnTextChanged", function(self, isUserInput)
			if not isUserInput then return end
			self:SetText(self.message)
			self:HighlightText()
		end)
		box.hint:SetText("")
		box.key = Style.Text(content, Style.size.body, "textDim")
		box.key:SetText("Ctrl+C copies it")
		box.key:SetPoint("LEFT", box, "BOTTOMLEFT", 0, -24)
		box.toChat = Style.Button(content, "Put in chat", "quiet", function()
			if InCombatLockdown() then return end
			-- A line you are writing gets the text at its cursor, else the chat line opens with it.
			local chatLine = ChatFrameUtil.GetActiveWindow()
			if chatLine then
				chatLine:Insert(box.message)
				chatLine:SetFocus()
			else
				ChatFrameUtil.OpenChat(box.message)
			end
		end, nil, 28)
		box.toChat:SetPoint("RIGHT", box, "BOTTOMRIGHT", 0, -24)
		boxes[index] = box
		return box
	end
	return function(messages, y, isFocusAsked)
		for index, message in ipairs(messages) do
			local box = boxAt(index)
			if box.message ~= message then
				box.message = message
				box:SetText(message)
				if box:HasFocus() then box:HighlightText() end
			end
			local height = Style.LineCount(measure, message, width - 24) * 23 + 16
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", 14, -y)
			box:SetHeight(height)
			box:Show()
			box.key:Show()
			box.toChat:Show()
			y = y + height + 24 + 14 + 14
		end
		for index = #messages + 1, #boxes do
			boxes[index]:Hide()
			boxes[index].key:Hide()
			boxes[index].toChat:Hide()
		end
		if isFocusAsked and messages[1] then
			boxes[1]:SetFocus()
			boxes[1]:HighlightText()
		end
		return y
	end
end
