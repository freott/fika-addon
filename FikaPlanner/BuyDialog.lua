-- The confirm dialogs: Buy and Sell at AH (the purchase and the post themselves are in Auction.lua), Blacklist and
-- Remove a character. Escape, the close glyph and Cancel all cancel.

local _, Planner = ...
local Style = Planner.Style
local dialogWidth = 440
local dialog, postDialog, blacklistDialog, removeDialog

local function build(frameName, actionText, onAction, onHide, titleText)
	local newDialog = Style.Window(frameName, titleText or "Auction House", dialogWidth, 160)
	newDialog:SetFrameStrata("DIALOG")
	newDialog:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	newDialog.icon = Style.Icon(newDialog, 36)
	newDialog.icon:SetPoint("TOPLEFT", 16, -56)
	local textWidth = dialogWidth - 16 - 36 - 12 - 16
	newDialog.question = Style.Wrap(Style.Text(newDialog, Style.size.body, "text", true))
	newDialog.question:SetPoint("TOPLEFT", newDialog.icon, "TOPRIGHT", 12, 0)
	newDialog.question:SetWidth(textWidth)
	newDialog.detail = Style.Wrap(Style.Text(newDialog, Style.size.body, "textDim"))
	newDialog.detail:SetPoint("TOPLEFT", newDialog.question, "BOTTOMLEFT", 0, -4)
	newDialog.detail:SetWidth(textWidth)
	newDialog.warningGlyph = Style.Glyph(newDialog, "info", 14, "amber")
	newDialog.warning = Style.Wrap(Style.Text(newDialog, Style.size.body, "amber"))
	newDialog.warning:SetPoint("TOPLEFT", newDialog.warningGlyph, "TOPRIGHT", 8, 3)
	newDialog.warning:SetWidth(dialogWidth - 32 - 22)
	newDialog.actionButton = Style.Button(newDialog, actionText, "primary", onAction)
	newDialog.actionButton:SetPoint("BOTTOMRIGHT", -16, 16)
	newDialog.cancelButton = Style.Button(newDialog, "Cancel", "quiet", function() newDialog:Hide() end)
	newDialog.cancelButton:SetPoint("RIGHT", newDialog.actionButton, "LEFT", -8, 0)
	newDialog:SetScript("OnHide", onHide)
	return newDialog
end

-- nil leaves out the question, detail or warning. The action button is off unless isActionOn and hidden once it
-- failed; Cancel turns into Close after a failure. Without itemID the caller sets the icon.
local function fill(shownDialog, itemID, isFailed, isActionOn, isCancelOn, question, detail, warning)
	if itemID then
		local name, _, quality = C_Item.GetItemInfo(itemID)
		shownDialog.icon:SetIcon(C_Item.GetItemIconByID(itemID), quality)
		if not name then Planner.RequestItemData(itemID) end
	end
	Style.SetTextColor(shownDialog.question, isFailed and "amber" or "text")
	shownDialog.question:SetText(question)
	shownDialog.detail:SetText(detail or "")
	local height = 56 + math.max(36, shownDialog.question:GetStringHeight() + (detail and (4 + shownDialog.detail:GetStringHeight()) or 0))
	shownDialog.warningGlyph:SetShown(warning ~= nil)
	shownDialog.warning:SetShown(warning ~= nil)
	if warning then
		shownDialog.warningGlyph:ClearAllPoints()
		shownDialog.warningGlyph:SetPoint("TOPLEFT", 16, -(height + 12 + 3))
		shownDialog.warning:SetText(warning)
		height = height + 12 + shownDialog.warning:GetStringHeight()
	end
	shownDialog:SetHeight(height + 16 + 32 + 16)
	shownDialog.actionButton:SetShown(not isFailed)
	shownDialog.actionButton:SetEnabled(isActionOn)
	shownDialog.cancelButton:SetLabel(isFailed and "Close" or "Cancel")
	shownDialog.cancelButton:SetEnabled(isCancelOn)
	shownDialog.cancelButton:ClearAllPoints()
	if isFailed then shownDialog.cancelButton:SetPoint("BOTTOMRIGHT", -16, 16)
	else shownDialog.cancelButton:SetPoint("RIGHT", shownDialog.actionButton, "LEFT", -8, 0) end
	shownDialog:Show()
end

-- "4 Medium Leather", or the name alone for one.
local function countedName(purchase)
	return purchase.count > 1 and (purchase.count .. " " .. purchase.name) or purchase.name
end

-- Whether a vendor sells this purchase for less (a vendor item bought at the AH anyway).
function Planner.IsVendorCheaper(purchase)
	return purchase.vendorTotal ~= nil and purchase.totalPrice ~= nil and purchase.totalPrice > purchase.vendorTotal
end

function Planner.BuyDialogTexts(purchase)
	local state = purchase.state
	if state == "failed" then return purchase.message, nil, nil end
	if state == "quoting" or state == "searching" then
		return "Buy " .. countedName(purchase) .. "?", "Asking the Auction House for the price.", nil
	end
	local total = purchase.totalPrice
	local question = "Buy " .. countedName(purchase) .. " for " .. Style.GoldText(total) .. "?"
	local detail
	if not purchase.isCommodity then
		detail = "The cheapest listing"
	elseif purchase.count == 1 then
		-- One item: the question already says its price.
		detail = nil
	elseif total % purchase.count == 0 then
		detail = Style.GoldText(total / purchase.count) .. " each"
	else
		detail = "About " .. Style.GoldText(total / purchase.count) .. " each"
	end
	if state == "buying" then return question, "Buying now.", nil end
	local warning
	if total > GetMoney() then
		warning = "You have " .. Style.GoldText(GetMoney()) .. ". That is not enough."
	elseif Planner.IsVendorCheaper(purchase) then
		warning = "A vendor sells " .. (purchase.count > 1 and "them" or "it") .. " for " .. Style.GoldText(purchase.vendorTotal) .. ", "
			.. Style.GoldText(total - purchase.vendorTotal) .. " less."
	elseif Planner.IsPriceJump(purchase.shownTotal, total) then
		warning = string.format("That is %d%% more than the %s the planner showed.", math.floor((total / purchase.shownTotal - 1) * 100 + 0.5),
			Style.GoldText(purchase.shownTotal))
	elseif purchase.isOneClick and Planner.UsualTotalJumped(purchase.itemID, purchase.count, total) then
		local usualTotal = Planner.UsualTotalJumped(purchase.itemID, purchase.count, total)
		warning = string.format("That is %d%% over AH usual, %s.", math.floor((total / usualTotal - 1) * 100 + 0.5), Style.GoldText(usualTotal))
	elseif purchase.isOneClick and not Planner.ItemUsualPrice(purchase.itemID) then
		warning = "Under 3 earlier days of prices, so AH usual is not sure yet."
	elseif purchase.isPriceChanged then
		warning = "The price changed, so nothing was bought yet. Check it, then click Buy again."
	end
	return question, detail, warning
end

function Planner.ShowBuyDialog()
	local purchase = Planner.Purchase()
	-- Quick Buy shows its purchases in its own window.
	if purchase and purchase.isQuick then return end
	if not purchase then
		if dialog then dialog:Hide() end
		return
	end
	-- A one-click Buy shows the dialog only once it has something to ask or to say.
	if purchase.isOneClick and not purchase.isAsked then
		if purchase.state == "quoting" or purchase.state == "buying" then return end
		purchase.isAsked = true
	end
	if not dialog then dialog = build("ForeverPlannerBuyDialog", "Buy", function() Planner.ConfirmPurchase() end, function() Planner.CancelPurchase() end) end
	local question, detail, warning = Planner.BuyDialogTexts(purchase)
	-- Buy stays possible but is not the gold one when a vendor is cheaper.
	local buttonKind = Planner.IsVendorCheaper(purchase) and "quiet" or "primary"
	if dialog.actionButton.kind ~= buttonKind then dialog.actionButton:SetKind(buttonKind) end
	fill(dialog, purchase.itemID, purchase.state == "failed", purchase.state == "confirm" and purchase.totalPrice <= GetMoney() and not InCombatLockdown(),
		purchase.state ~= "buying", question, detail, warning)
end

function Planner.PostDialogTexts(post)
	if post.state == "failed" then return post.message, nil end
	local question = "Post " .. countedName(post) .. " at " .. Style.GoldText(post.unitPrice) .. " each?"
	if post.state == "posting" then return question, "Posting now." end
	-- The game's own name of the duration Auction.lua posts for (index 1).
	return question, "For " .. AUCTION_DURATION_ONE:lower() .. ". AH keeps 5% when it sells."
end

-- Asks before a recipe goes on the blacklist; onConfirm runs on Blacklist.
function Planner.ShowBlacklistDialog(recipe, onConfirm)
	if not blacklistDialog then
		blacklistDialog = build("ForeverPlannerBlacklistDialog", "Blacklist", function()
			blacklistDialog.onConfirm()
			blacklistDialog:Hide()
		end, nil, "Blacklist a recipe")
	end
	blacklistDialog.onConfirm = onConfirm
	fill(blacklistDialog, recipe.itemID, false, true, true, "Blacklist " .. recipe.name .. "?",
		"No path uses it, on any character. The steps that use it now get the next best recipe. Undo it under Blacklist.", nil)
end

function Planner.ShowRemoveCharacterDialog(guid)
	local record = FikaPlannerDB.characters[guid]
	if not removeDialog then
		removeDialog = build("ForeverPlannerRemoveDialog", "Remove", function()
			Planner.RemoveCharacter(removeDialog.guid)
			removeDialog:Hide()
		end, nil, "Remove a character")
	end
	removeDialog.guid = guid
	Planner.SetClassIcon(removeDialog.icon.texture, record.class)
	fill(removeDialog, nil, false, true, true, "Remove " .. Planner.CharacterName(record) .. "?",
		"Clears all that is saved for this character, except past crafts and sales. If it still exists, its next login saves it again.", nil)
end

function Planner.ShowPostDialog()
	local post = Planner.Post()
	if not post then
		if postDialog then postDialog:Hide() end
		return
	end
	if not postDialog then postDialog = build("ForeverPlannerPostDialog", "Post", function() Planner.ConfirmPost() end, function() Planner.CancelPost() end) end
	local question, detail = Planner.PostDialogTexts(post)
	fill(postDialog, post.itemID, post.state == "failed", post.state == "confirm" and not InCombatLockdown(), post.state ~= "posting", question, detail, nil)
end
