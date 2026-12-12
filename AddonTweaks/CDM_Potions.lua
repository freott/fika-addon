-- EllesmereUI Cooldown Manager: "Health Potion" and "Mana Potion" in its Potions & Healthstone list. Each icon shows the
-- best potion in the bags that your level can use. Cooldown, count and tooltip are the Cooldown Manager's own.
if EUI_CLIENT_BLOCKED then return end

local _, tweaks = ...

local cdm = EllesmereUI and EllesmereUI._ModuleNS
    and EllesmereUI._ModuleNS["EllesmereUICooldownManager"]
if not cdm then return end

if type(cdm.CDM_ITEM_PRESETS) ~= "table" or not cdm.ItemPresetForKey
   or not cdm._BumpPotResolveGen or not cdm._MarkPresetCdDirty then
    print(tweaks.Style.Colorize("gold", "Fika Addon Tweaks:") .. " EllesmereUI's Cooldown Manager changed. Its health and mana potion icons are off.")
    return
end

-- { itemID, required level }, the most health or mana first; on a tie the free or bound one first.
-- Left out: Discolored potions (they take 75% back) and Draughts (battlegrounds only).
local potionPresets = {
    {
        key = "fika_health_potion", name = "Health Potion", itemID = 118, iconItemID = 13446,
        potions = {
            { 13446, 45 }, { 18839, 35 }, { 288896, 1 }, { 3928, 35 }, { 287977, 1 }, { 1710, 21 },
            { 268883, 12 }, { 929, 12 }, { 268882, 3 }, { 287967, 1 }, { 858, 3 }, { 268881, 1 }, { 287966, 1 }, { 118, 1 },
        },
    },
    {
        key = "fika_mana_potion", name = "Mana Potion", itemID = 2455, iconItemID = 13444,
        potions = {
            { 13444, 49 }, { 18841, 41 }, { 288897, 1 }, { 13443, 41 }, { 6149, 31 }, { 3827, 22 },
            { 287969, 1 }, { 3385, 14 }, { 287968, 1 }, { 2455, 5 },
        },
    },
}

local presetByKey = {}
for _, preset in ipairs(potionPresets) do
    preset.icon = C_Item.GetItemIconByID(preset.iconItemID)
    preset.displayOrder, preset.altItemIDs = {}, {}
    for _, potion in ipairs(preset.potions) do
        if potion[1] ~= preset.itemID then preset.altItemIDs[#preset.altItemIDs + 1] = potion[1] end
    end
    presetByKey[-preset.itemID] = preset
    table.insert(cdm.CDM_ITEM_PRESETS, preset)
end

-- The Cooldown Manager built this lookup before our presets were in the list.
local itemPresetForKey = cdm.ItemPresetForKey
function cdm.ItemPresetForKey(key) return presetByKey[key] or itemPresetForKey(key) end

local filledForLevel
local function FillForLevel(level)
    if level == filledForLevel then return end
    filledForLevel = level
    for _, preset in ipairs(potionPresets) do
        wipe(preset.displayOrder)
        for _, potion in ipairs(preset.potions) do
            if potion[2] <= level then preset.displayOrder[#preset.displayOrder + 1] = potion[1] end
        end
    end
    cdm._BumpPotResolveGen()
    cdm._MarkPresetCdDirty()
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:SetScript("OnEvent", function(_, event, newLevel)
    if InCombatLockdown() then return end
    FillForLevel(event == "PLAYER_LEVEL_UP" and newLevel or UnitLevel("player"))
end)
tweaks.potionPresets = potionPresets
