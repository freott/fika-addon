-- Quickdraw: hide items you have none of, following Quickdraw's own "Hide Unavailable Actions" toggle.
-- Also owns the one hook the topic menus (Quickdraw_TopicMenus.lua) add through.
if EUI_CLIENT_BLOCKED then return end

local _, tweaks = ...

local moduleNS = EllesmereUI and EllesmereUI._ModuleNS
    and EllesmereUI._ModuleNS["EllesmereUIQuickdraw"]
if not moduleNS then return end

-- rawget: Quickdraw's internals table raises an error on a missing key.
local internals = rawget(moduleNS, "_qdInternals")
local usableMemo = internals and rawget(internals, "usableMemo")
local usableSlots = internals and rawget(internals, "UsableSlots")
if type(usableMemo) ~= "table" or not usableSlots
   or not moduleNS.Refresh or not moduleNS.PaletteProfile then
    print(Fika.Style.Colorize("gold", "Fika Addon Tweaks:") .. " Quickdraw changed. Hiding empty items and topic menus are off.")
    return
end
tweaks.quickdraw = moduleNS

-- itemID -> whether it was in stock when the menus were last filtered.
local stockSeen = {}

local function HideSettingOn(palette)
    local appearance = palette.appearance
    local value = appearance and appearance.hideUnusable
    if value == nil then
        local profile = moduleNS.Profile and moduleNS.Profile()
        value = profile and profile.hideUnusable
    end
    return value ~= false
end

local function InStock(itemID)
    local inStock = C_Item.GetItemCount(itemID) > 0
    stockSeen[itemID] = inStock
    return inStock
end

local function WithoutEmptyItems(slots)
    local kept
    for i = 1, #slots do
        local slot = slots[i]
        local empty = slot.kind == "item" and type(slot.id) == "number" and not InStock(slot.id)
        if empty and not kept then
            kept = {}
            for j = 1, i - 1 do kept[j] = slots[j] end
        elseif not empty and kept then
            kept[#kept + 1] = slot
        end
    end
    return kept or slots
end

local function PaletteIndexOf(paletteToFind)
    local profile = moduleNS.Profile and moduleNS.Profile()
    for index, palette in pairs(profile and profile.palettes or {}) do
        if palette == paletteToFind then return index end
    end
end

-- palette -> true while Quickdraw fills its memo entry from our __index below.
local filling = {}

-- Quickdraw saves every filtered menu here. The drawn menu and the secure
-- buttons both read it, so filtering on save keeps the two in step.
setmetatable(usableMemo, {
    __mode = "k",
    -- On a miss Quickdraw hands its first caller its own unfiltered list, not
    -- the saved one. So fill the entry here first, and every caller reads ours.
    __index = function(memo, palette)
        if filling[palette] then return nil end
        local index = PaletteIndexOf(palette)
        if not index then return nil end
        filling[palette] = true
        usableSlots(palette, moduleNS.PaletteProfile(index))
        filling[palette] = nil
        return rawget(memo, palette)
    end,
    __newindex = function(memo, palette, slots)
        if type(slots) == "table" and type(palette) == "table" then
            if tweaks.AddTopicSlots then slots = tweaks.AddTopicSlots(palette, slots) end
            if HideSettingOn(palette) then slots = WithoutEmptyItems(slots) end
        end
        rawset(memo, palette, slots)
    end,
})

-- Quickdraw refuses menu changes in combat, so a stock change waits for it to end.
local function RefreshIfStockChanged()
    if InCombatLockdown() then return end
    for itemID, wasInStock in pairs(stockSeen) do
        if (C_Item.GetItemCount(itemID) > 0) ~= wasInStock then
            -- The rebuild notes again what the menus show: an item no menu shows any more is not watched.
            wipe(stockSeen)
            moduleNS.Refresh()
            return
        end
    end
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:SetScript("OnEvent", RefreshIfStockChanged)
