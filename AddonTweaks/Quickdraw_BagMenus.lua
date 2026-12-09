-- Quickdraw: bag menus. A menu linked to a topic gets the matching items from your bags after the entries you added
-- yourself. The saved menu never changes.
local _, tweaks = ...
local quickdraw = tweaks.quickdraw
if not quickdraw then return end

local MAX_SLOTS = quickdraw.MAX_SLOTS or 20
local CONSUMABLE = Enum.ItemClass.Consumable

-- Poisons and stones share the type "Other" with campfire kits and ore, so weapon buffs go by item id: every
-- poison and stone of Fika HUD's buff reminder data (ForeverHUD/Data/Reminder.lua), copied here.
local WEAPON_BUFF_ITEM_IDS = {
    [217347] = true, -- Atrophic Poison
    [3775] = true, -- Crippling Poison
    [3776] = true, -- Crippling Poison II
    [2892] = true, -- Deadly Poison
    [2893] = true, -- Deadly Poison II
    [8984] = true, -- Deadly Poison III
    [8985] = true, -- Deadly Poison IV
    [20844] = true, -- Deadly Poison V
    [6947] = true, -- Instant Poison
    [6949] = true, -- Instant Poison II
    [6950] = true, -- Instant Poison III
    [8926] = true, -- Instant Poison IV
    [8927] = true, -- Instant Poison V
    [8928] = true, -- Instant Poison VI
    [5237] = true, -- Mind-numbing Poison
    [6951] = true, -- Mind-numbing Poison II
    [9186] = true, -- Mind-numbing Poison III
    [217346] = true, -- Numbing Poison
    [226374] = true, -- Occult Poison I
    [234444] = true, -- Occult Poison II
    [217345] = true, -- Sebacious Poison
    [10918] = true, -- Wound Poison
    [10920] = true, -- Wound Poison II
    [10921] = true, -- Wound Poison III
    [10922] = true, -- Wound Poison IV
    [20748] = true, -- Brilliant Mana Oil
    [20749] = true, -- Brilliant Wizard Oil
    [2863] = true, -- Coarse Sharpening Stone
    [3240] = true, -- Coarse Weightstone
    [12404] = true, -- Dense Sharpening Stone
    [12643] = true, -- Dense Weightstone
    [18262] = true, -- Elemental Sharpening Stone
    [2871] = true, -- Heavy Sharpening Stone
    [3241] = true, -- Heavy Weightstone
    [20747] = true, -- Lesser Mana Oil
    [20746] = true, -- Lesser Wizard Oil
    [20745] = true, -- Minor Mana Oil
    [20744] = true, -- Minor Wizard Oil
    [2862] = true, -- Rough Sharpening Stone
    [3239] = true, -- Rough Weightstone
    [7964] = true, -- Solid Sharpening Stone
    [7965] = true, -- Solid Weightstone
    [20750] = true, -- Wizard Oil
}

-- And by name for the ones the reminder does not know, like oils. English client only.
local WEAPON_BUFF_NAMES = {
    "Poison", "Sharpening Stone", "Weightstone",
    "Wizard Oil", "Mana Oil", "Frost Oil", "Shadow Oil",
}

-- Copied from EllesmereUI Bags' "Camp Items" (EllesmereUIBags_Categories.lua),
-- which keeps its list private. Plus the Sleeping Bag, which that list leaves out.
local CAMP_ITEM_IDS = {
    [279956] = true, -- Mana Well
    [279970] = true, -- Fermenter
    [279990] = true, -- Alchemy Laboratory
    [279944] = true, -- Sharpening Wheel
    [279988] = true, -- Anvil
    [279955] = true, -- Master Forge
    [279976] = true, -- Enchanted Lute
    [279985] = true, -- Arcane Salvager
    [279987] = true, -- Arcane Forge
    [279950] = true, -- Reagent Bot
    [279949] = true, -- Repair Bot
    [279989] = true, -- Anarchist's Workbench
    [279962] = true, -- Incense Candle
    [279964] = true, -- Greenhouse
    [279947] = true, -- Seed Hybridizer
    [279978] = true, -- Camp Tent
    [279941] = true, -- Tanning Rack
    [279945] = true, -- Sewing Machine
    [279960] = true, -- Lodestone
    [279948] = true, -- Rock Garden
    [279952] = true, -- Molten Foundry
    [279979] = true, -- Camp Chair
    [279969] = true, -- Field Guide
    [279938] = true, -- Trapper's Workbench
    [279973] = true, -- Faction Banner
    [279943] = true, -- Spinning Wheel
    [279959] = true, -- Loom
    [279981] = true, -- Basic Campfire Kit
    [279961] = true, -- Journeyman Campfire Kit
    [279957] = true, -- Cookie's Feast
    [279974] = true, -- Expert Campfire Kit
    [279982] = true, -- Iron Oven
    [279968] = true, -- First Aid Kit
    [279940] = true, -- Toxin Study
    [279951] = true, -- Plague Doctor's Laboratory
    [279967] = true, -- Fish Bowl
    [279965] = true, -- Fishing Rack
    [279966] = true, -- Fishing Hut
    [211527] = true, -- Sleeping Bag
}

-- Every mage-only item with "Scroll" in its name in the game files (build 70959): spell scrolls like Scroll of Minor
-- Evocation, the Comprehension riddles ("Scroll: KEEP CLEF FOCI") and the Scroll of Comprehension. Some share the type
-- "Scroll" with stat scrolls, others are "Other", so they go by id.
local MAGE_SCROLL_IDS = {
    [216879] = true, -- Mysterious Troll Scroll
    [211954] = true, -- Scroll of Arcane Accuracy I
    [213549] = true, -- Scroll of Arcane Angling
    [211957] = true, -- Scroll of Arcane Power I
    [211955] = true, -- Scroll of Arcane Protection - Fire I
    [211956] = true, -- Scroll of Arcane Protection - Frost I
    [211953] = true, -- Scroll of Arcane Recovery I
    [277493] = true, -- Scroll of Cat Familiar
    [215257] = true, -- Scroll of Comprehension
    [277484] = true, -- Scroll of Confuse Beast
    [213551] = true, -- Scroll of Controlled Displacement
    [217495] = true, -- Scroll of Cryoblast
    [277483] = true, -- Scroll of Frog Familiar
    [223171] = true, -- Scroll of Geomancy
    [277499] = true, -- Scroll of Greater Cryoblast
    [277494] = true, -- Scroll of Imbue Accuracy
    [277487] = true, -- Scroll of Imbue Baleflame
    [277496] = true, -- Scroll of Imbue Balefrost
    [275067] = true, -- Scroll of Imbue Chillknife
    [277497] = true, -- Scroll of Imbue Flame
    [277485] = true, -- Scroll of Imbue Frost
    [277500] = true, -- Scroll of Imbue Greater Flame
    [277501] = true, -- Scroll of Imbue Greater Frost
    [277488] = true, -- Scroll of Imbue Iceknife
    [274947] = true, -- Scroll of Imbue Lesser Flame
    [277498] = true, -- Scroll of Imbue Manablade
    [277502] = true, -- Scroll of Imbue Precision
    [277495] = true, -- Scroll of Imbue Quickening
    [277489] = true, -- Scroll of Imbue Spark
    [277503] = true, -- Scroll of Imbue Spellbreak
    [277486] = true, -- Scroll of Imbue Striking
    [277492] = true, -- Scroll of Khadgar's Unlocking
    [213548] = true, -- Scroll of Liminal Passage
    [213564] = true, -- Scroll of Minor Evocation
    [213550] = true, -- Scroll of Polymorph: Odd Melon
    [275069] = true, -- Scroll of Rat Familiar
    [277491] = true, -- Scroll of Rebuke Elemental
    [211800] = true, -- Scroll of Reintegration
    [217496] = true, -- Scroll of the Blade
    [277490] = true, -- Scroll of the Saber
    [277504] = true, -- Scroll of Wit
    [211786] = true, -- Scroll: CHAP BALK WELLES
    [211785] = true, -- Scroll: CWAL
    [281015] = true, -- Scroll: DOST OREM
    [230903] = true, -- Scroll: Essence of Fire
    [230947] = true, -- Scroll: Essence of Frost
    [281016] = true, -- Scroll: FORGOT HOOF THUD
    [281017] = true, -- Scroll: KEEP CLEF FOCI
    [211780] = true, -- Scroll: KWYJIBO
    [211787] = true, -- Scroll: LOWER PING WHOMEVER
    [211854] = true, -- Scroll: OMIT KESA
    [213545] = true, -- Scroll: PEATCHY ATTAX
    [281018] = true, -- Scroll: RARE SERVICHI RADAR
    [230946] = true, -- Scroll: SEENECS FO ROFTS
    [231304] = true, -- Scroll: SERELS PATALIS GNEMIND
    [213546] = true, -- Scroll: SHOOBEEDOOP
    [211855] = true, -- Scroll: STHENIC LUNATE
    [213547] = true, -- Scroll: THAW WORDS
    [213544] = true, -- Scroll: TOPAZ YORAK
    [213543] = true, -- Scroll: UPDOG
    [211853] = true, -- Scroll: VOCE WELL
    [211784] = true, -- Scroll: WUBBA WUBBA
}

-- Toys live in the toy box, not the bags. Added when the character owns them.
local CAMP_TOY_IDS = {
    289439, -- Pouch of Violet Dust
}

-- Chip order. subClass is the game's consumable type number.
tweaks.BAG_TOPICS = {
    { key = "weaponBuffs", label = "Weapon buffs",   itemIDs = WEAPON_BUFF_ITEM_IDS },
    { key = "food",        label = "Food and drink", subClass = 5 },
    -- Thistle Tea is "Food and drink" to the game, but players use it as a potion.
    { key = "potions",     label = "Potions",        subClass = 1, itemIDs = { [7676] = true } },
    { key = "elixirs",     label = "Elixirs",        subClass = 2 },
    { key = "flasks",      label = "Flasks",         subClass = 3 },
    { key = "bandages",    label = "Bandages",       subClass = 7 },
    { key = "mageScrolls", label = "Mage scrolls",   itemIDs = MAGE_SCROLL_IDS },
    { key = "camp",        label = "Camp",           itemIDs = CAMP_ITEM_IDS, toyIDs = CAMP_TOY_IDS },
}

local topicBySubClass, topicByItemID = {}, {}
for _, topic in ipairs(tweaks.BAG_TOPICS) do
    if topic.subClass then topicBySubClass[topic.subClass] = topic end
    for itemID in pairs(topic.itemIDs or {}) do topicByItemID[itemID] = topic end
end

-- topic key -> itemIDs in bag order. nil until the first scan.
local bagItemsByTopic
-- The bag items of the topics in use, as they were last handed to Quickdraw.
local lastSignature

local function IsWeaponBuffName(itemName)
    for _, part in ipairs(WEAPON_BUFF_NAMES) do
        if itemName:find(part, 1, true) then return true end
    end
    return false
end

local function TopicOf(itemID, itemName)
    if topicByItemID[itemID] then return topicByItemID[itemID] end
    local classID, subClassID = select(6, C_Item.GetItemInfoInstant(itemID))
    if classID ~= CONSUMABLE then return nil end
    local topic = topicBySubClass[subClassID]
    if topic then return topic end
    if itemName and IsWeaponBuffName(itemName) then return tweaks.BAG_TOPICS[1] end
    return nil
end

local function ScanBags()
    local byTopic, seen = {}, {}
    for _, topic in ipairs(tweaks.BAG_TOPICS) do byTopic[topic.key] = {} end
    local function ScanBag(bag)
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local itemID = info and info.itemID
            if itemID and not seen[itemID] then
                seen[itemID] = true
                local topic = TopicOf(itemID, info.itemName)
                if topic then
                    local items = byTopic[topic.key]
                    items[#items + 1] = itemID
                end
            end
        end
    end
    for bag = Enum.BagIndex.Backpack, NUM_BAG_SLOTS do ScanBag(bag) end
    if Enum.BagIndex.ReagentBag then ScanBag(Enum.BagIndex.ReagentBag) end
    for _, topic in ipairs(tweaks.BAG_TOPICS) do
        local items = byTopic[topic.key]
        for _, toyID in ipairs(topic.toyIDs or {}) do
            if PlayerHasToy(toyID) then items[#items + 1] = toyID end
        end
    end
    return byTopic
end

-- Bag items by topic key, for the settings page's counts.
tweaks.ScanBagTopics = ScanBags

-- The set of topic keys a menu is linked to, or nil. Converts a single saved topic.
function tweaks.TopicsOf(palette)
    if palette.tweaksBagTopic then
        palette.tweaksBagTopics = { [palette.tweaksBagTopic] = true }
        palette.tweaksBagTopic = nil
    end
    return palette.tweaksBagTopics
end

-- Bag itemIDs matching any of the topics, in topic order. byTopic defaults to
-- a fresh scan, for the settings panel.
function tweaks.MatchingBagItems(topics, byTopic)
    byTopic = byTopic or ScanBags()
    local itemIDs = {}
    for _, topic in ipairs(tweaks.BAG_TOPICS) do
        if topics[topic.key] then
            for _, itemID in ipairs(byTopic[topic.key]) do itemIDs[#itemIDs + 1] = itemID end
        end
    end
    return itemIDs
end

local function TopicsInUse()
    local topicsInUse = {}
    local profile = quickdraw.Profile and quickdraw.Profile()
    for _, palette in pairs(profile and profile.palettes or {}) do
        if type(palette) == "table" then
            for topicKey in pairs(tweaks.TopicsOf(palette) or {}) do topicsInUse[topicKey] = true end
        end
    end
    return topicsInUse
end

local function Signature(byTopic, topicsInUse)
    local parts = {}
    for _, topic in ipairs(tweaks.BAG_TOPICS) do
        if topicsInUse[topic.key] then
            parts[#parts + 1] = topic.key .. ":" .. table.concat(byTopic[topic.key], ",")
        end
    end
    return table.concat(parts, ";")
end

function tweaks.AddBagItems(palette, slots)
    local topics = tweaks.TopicsOf(palette)
    if not topics then return slots end
    if not bagItemsByTopic then
        bagItemsByTopic = ScanBags()
        if not InCombatLockdown() then lastSignature = Signature(bagItemsByTopic, TopicsInUse()) end
    end
    local switchedOff = palette.tweaksSwitchedOffItems or {}

    local withBagItems, alreadyOnMenu = {}, {}
    for i, slot in ipairs(slots) do
        withBagItems[i] = slot
        if slot.kind == "item" or slot.kind == "toy" then alreadyOnMenu[slot.id] = true end
    end
    for _, itemID in ipairs(tweaks.MatchingBagItems(topics, bagItemsByTopic)) do
        if #withBagItems >= MAX_SLOTS then break end
        if not alreadyOnMenu[itemID] and not switchedOff[itemID] then
            local kind = PlayerHasToy(itemID) and "toy" or "item"
            withBagItems[#withBagItems + 1] = { kind = kind, id = itemID }
        end
    end
    return withBagItems
end

-- Called after a topic or an item is switched, so the menu updates right away.
function tweaks.RefreshBagMenus()
    -- Quickdraw refuses changes in combat: PLAYER_REGEN_ENABLED refreshes, as nothing matches a nil signature.
    if InCombatLockdown() then
        lastSignature = nil
        return
    end
    bagItemsByTopic = ScanBags()
    lastSignature = Signature(bagItemsByTopic, TopicsInUse())
    quickdraw.Refresh()
end

-- Rebuilds only when the items of a topic in use change, not on a stack count:
-- a Quickdraw rebuild rewrites about a thousand button attributes.
local function RefreshIfBagItemsChanged()
    if InCombatLockdown() then return end
    -- No menu linked to a topic: no bag scan. AddBagItems scans when a menu needs it.
    local topicsInUse = TopicsInUse()
    local byTopic = next(topicsInUse) and ScanBags() or nil
    local signature = byTopic and Signature(byTopic, topicsInUse) or ""
    if signature == lastSignature then return end
    bagItemsByTopic, lastSignature = byTopic, signature
    quickdraw.Refresh()
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:SetScript("OnEvent", RefreshIfBagItemsChanged)
