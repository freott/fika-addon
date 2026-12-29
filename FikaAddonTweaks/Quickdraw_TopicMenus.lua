-- Quickdraw: topic menus. A menu linked to a topic gets the matching items from your bags, or the topic's spells you
-- know, after the entries you added yourself. The saved menu never changes.
local _, tweaks = ...
local quickdraw = tweaks.quickdraw
if not quickdraw then return end

local MAX_SLOTS = quickdraw.MAX_SLOTS or 20
local CONSUMABLE = Enum.ItemClass.Consumable

-- Poisons and stones share the type "Other" with campfire kits and ore, so weapon buffs go by item id (Fika.weaponBuffs).
-- And by name for the ones that list does not know. English client only.
local WEAPON_BUFF_NAMES = {
    "Poison", "Sharpening Stone", "Weightstone",
    "Wizard Oil", "Mana Oil", "Frost Oil", "Shadow Oil",
}

-- The camp objects of Fika.camps, plus the Alliance's Faction Banner and the Sleeping Bag, which it leaves out.
local CAMP_ITEM_IDS = {
    [279973] = true, -- Faction Banner
    [211527] = true, -- Sleeping Bag
}
for _, camp in ipairs(Fika.camps) do CAMP_ITEM_IDS[camp.itemID] = true end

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
tweaks.TOPICS = {
    { key = "weaponBuffs", label = "Weapon buffs",   itemIDs = Fika.weaponBuffs },
    { key = "food",        label = "Food and drink", subClass = 5 },
    -- Thistle Tea is "Food and drink" to the game, but players use it as a potion.
    { key = "potions",     label = "Potions",        subClass = 1, itemIDs = { [7676] = true } },
    { key = "elixirs",     label = "Elixirs",        subClass = 2 },
    { key = "flasks",      label = "Flasks",         subClass = 3 },
    { key = "bandages",    label = "Bandages",       subClass = 7 },
    { key = "mageScrolls", label = "Mage scrolls",   itemIDs = MAGE_SCROLL_IDS },
    { key = "camp",        label = "Camp",           itemIDs = CAMP_ITEM_IDS, toyIDs = CAMP_TOY_IDS },
}
if select(2, UnitClass("player")) == "PALADIN" then
    tweaks.TOPICS[#tweaks.TOPICS + 1] = { key = "auras",     label = "Auras",     spellIDs = Fika.paladinSpellIDs.auras }
    tweaks.TOPICS[#tweaks.TOPICS + 1] = { key = "blessings", label = "Blessings", spellIDs = Fika.paladinSpellIDs.blessings }
end

local topicBySubClass, topicByItemID = {}, {}
for _, topic in ipairs(tweaks.TOPICS) do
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
    if itemName and IsWeaponBuffName(itemName) then return tweaks.TOPICS[1] end
    return nil
end

local function ScanBags()
    local byTopic, seen = {}, {}
    for _, topic in ipairs(tweaks.TOPICS) do byTopic[topic.key] = {} end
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
    for _, topic in ipairs(tweaks.TOPICS) do
        local items = byTopic[topic.key]
        for _, toyID in ipairs(topic.toyIDs or {}) do
            if PlayerHasToy(toyID) then items[#items + 1] = toyID end
        end
    end
    return byTopic
end

-- Bag items by topic key, for the settings page's counts.
tweaks.ScanBags = ScanBags

-- The id of the highest rank you know, or nil. By name the game gives that rank, also when you never learned rank 1.
function tweaks.HighestKnownRank(spellID)
    local spellInfo = C_Spell.GetSpellInfo(C_Spell.GetSpellName(spellID) or spellID)
    for _, rankID in ipairs({ spellInfo and spellInfo.spellID or spellID, spellID }) do
        if C_SpellBook.IsSpellKnown(rankID) or (IsPlayerSpell and IsPlayerSpell(rankID)) then return rankID end
    end
end

-- What a topic adds, as Quickdraw slots: its bag items, or its spells you know. Spells are read fresh each time, as
-- Quickdraw rebuilds the menus itself when you learn one. It casts the highest rank you know from the rank 1 id.
function tweaks.TopicSlots(topic, byTopic)
    local slots = {}
    for _, itemID in ipairs(byTopic[topic.key]) do
        slots[#slots + 1] = { kind = PlayerHasToy(itemID) and "toy" or "item", id = itemID }
    end
    for _, spellID in ipairs(topic.spellIDs or {}) do
        if tweaks.HighestKnownRank(spellID) then slots[#slots + 1] = { kind = "spell", id = spellID } end
    end
    return slots
end

-- Item and spell ids can be the same number, so each has its own saved list.
local SWITCHED_OFF_FIELDS = { item = "tweaksSwitchedOffItems", toy = "tweaksSwitchedOffItems", spell = "tweaksSwitchedOffSpells" }

function tweaks.IsSwitchedOff(palette, slot)
    local switchedOff = palette[SWITCHED_OFF_FIELDS[slot.kind]]
    return switchedOff ~= nil and switchedOff[slot.id] == true
end

function tweaks.SetSwitchedOff(palette, slot, isOff)
    local field = SWITCHED_OFF_FIELDS[slot.kind]
    local switchedOff = palette[field] or {}
    switchedOff[slot.id] = isOff or nil
    palette[field] = next(switchedOff) and switchedOff or nil
end

-- The set of topic keys a menu is linked to, or nil. Converts a single saved topic.
function tweaks.TopicsOf(palette)
    if palette.tweaksBagTopic then
        palette.tweaksBagTopics = { [palette.tweaksBagTopic] = true }
        palette.tweaksBagTopic = nil
    end
    return palette.tweaksBagTopics
end

-- The slots of all the topics, in topic order.
function tweaks.MatchingSlots(topics, byTopic)
    local slots = {}
    for _, topic in ipairs(tweaks.TOPICS) do
        if topics[topic.key] then
            for _, slot in ipairs(tweaks.TopicSlots(topic, byTopic)) do slots[#slots + 1] = slot end
        end
    end
    return slots
end

-- Without the spell topics: they need no bag scan.
local function BagTopicsInUse()
    local topicsInUse = {}
    local profile = quickdraw.Profile and quickdraw.Profile()
    for _, palette in pairs(profile and profile.palettes or {}) do
        if type(palette) == "table" then
            local topics = tweaks.TopicsOf(palette) or {}
            for _, topic in ipairs(tweaks.TOPICS) do
                if topics[topic.key] and not topic.spellIDs then topicsInUse[topic.key] = true end
            end
        end
    end
    return topicsInUse
end

local function Signature(byTopic, topicsInUse)
    local parts = {}
    for _, topic in ipairs(tweaks.TOPICS) do
        if topicsInUse[topic.key] then
            parts[#parts + 1] = topic.key .. ":" .. table.concat(byTopic[topic.key], ",")
        end
    end
    return table.concat(parts, ";")
end

-- What an entry is, to not add it twice. Spells go by name: an entry you added yourself can be another rank.
local function SlotKey(slot)
    if slot.kind == "item" or slot.kind == "toy" then return slot.id end
    if slot.kind == "spell" then return C_Spell.GetSpellName(slot.id) end
end

function tweaks.AddTopicSlots(palette, slots)
    local topics = tweaks.TopicsOf(palette)
    if not topics then return slots end
    if not bagItemsByTopic then
        bagItemsByTopic = ScanBags()
        if not InCombatLockdown() then lastSignature = Signature(bagItemsByTopic, BagTopicsInUse()) end
    end

    local withTopicSlots, alreadyOnMenu = {}, {}
    for i, slot in ipairs(slots) do
        withTopicSlots[i] = slot
        local slotKey = SlotKey(slot)
        if slotKey then alreadyOnMenu[slotKey] = true end
    end
    for _, slot in ipairs(tweaks.MatchingSlots(topics, bagItemsByTopic)) do
        if #withTopicSlots >= MAX_SLOTS then break end
        local slotKey = SlotKey(slot)
        if not (slotKey and alreadyOnMenu[slotKey]) and not tweaks.IsSwitchedOff(palette, slot) then
            withTopicSlots[#withTopicSlots + 1] = slot
        end
    end
    return withTopicSlots
end

-- Called after a topic, an item or a spell is switched, so the menu updates right away.
function tweaks.RefreshTopicMenus()
    -- Quickdraw refuses changes in combat: PLAYER_REGEN_ENABLED refreshes, as nothing matches a nil signature.
    if InCombatLockdown() then
        lastSignature = nil
        return
    end
    bagItemsByTopic = ScanBags()
    lastSignature = Signature(bagItemsByTopic, BagTopicsInUse())
    quickdraw.Refresh()
end

-- Rebuilds only when the items of a topic in use change, not on a stack count:
-- a Quickdraw rebuild rewrites about a thousand button attributes.
local function RefreshIfBagItemsChanged()
    if InCombatLockdown() then return end
    -- No menu linked to a bag topic: no bag scan. AddTopicSlots scans when a menu needs it.
    local topicsInUse = BagTopicsInUse()
    local byTopic = next(topicsInUse) and ScanBags() or nil
    local signature = byTopic and Signature(byTopic, topicsInUse) or ""
    -- Without a bag topic the kept scan gets old: AddTopicSlots scans again when a profile with one loads.
    if not byTopic then bagItemsByTopic = nil end
    if signature == lastSignature then return end
    bagItemsByTopic, lastSignature = byTopic, signature
    quickdraw.Refresh()
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:SetScript("OnEvent", RefreshIfBagItemsChanged)
