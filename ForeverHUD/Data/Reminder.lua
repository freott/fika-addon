-- Buff reminder data, written once on 2026-11-20 from the WoW Forever game files as wowsims/forever
-- 36331627be has them (assets/database/db.json and assets/db_inputs/spell_store_inputs.json, client 1.60.1).
-- slot: the game's own stacking group of the item's buff (a scroll and an elixir of one stat share it, so
-- either fills the slot). value: what the item is worth, to pick the best one a slot has: its stats in Strength at
-- the leveling weights of about level 40 (characters/shaman/builds.md: Agility 0.5, Intellect 0.55, attack power and
-- spell damage 0.5, 1% crit 8); stats that do no damage (Stamina, Spirit, armor, health, mana) count a little, so
-- the bigger one still wins its own slot; a stone counts its weapon damage, the Elemental stone's 2% crit more.
-- requiredLevel: from the bindonforever items index (build 70938, read 2026-11-21); the bar skips what the character
-- cannot use yet. minutes: the buff's length; buffs under 10 minutes are left out. The buff each item gives is read
-- in game with C_Item.GetItemSpell; only food (Well Fed), the stones and the poisons (their weapon enchant) need ids
-- from here. Stones and poisons have no slot: they fill the hand slots of their kind.
-- Every Food, Strength, Agility, Intellect, Mana regen, Spell damage, Extra elixir and Weapon stone pick in
-- Fika Planner's Data/Consumables.lua is in this list, in the slot of its category.
local _, hud = ...
hud.reminderData = {
    -- The Well Fed aura a Strength food gives; its name finds the Well Fed of every food.
    wellFedSpellID = 1248422,
    -- Class buffs a scroll of the same stat cannot go on top of (player, 2026-11-22); found by name, so every rank
    -- counts. Power Word: Fortitude, Prayer of Fortitude, Divine Spirit, Prayer of Spirit, Arcane Intellect, Arcane
    -- Brilliance (Wowhead Forever spells, read 2026-11-22). A character that knows one is not asked for a scroll of
    -- its stat either: it casts the buff. The first id of each is the one the reminder casts on the player (by name,
    -- so the highest rank known), when the character knows it and the buff is off.
    classBuffSpellIDs = { stamina = { 1243, 21562 }, spirit = { 14752, 27681 }, intellect = { 1459, 23028 } },
    -- Stats whose elixirs do not stack with the class buff either (player, 2026-11-24: Elixir of Lesser Spirit and
    -- Divine Spirit are never both on). Other elixirs still stack as far as we know.
    classBuffBlocksElixir = { spirit = true },
    -- The chip rows on the settings page: each slot with a group gets a chip there, on or off per character.
    slotGroups = {
        { key = "stats", label = "Stats" },
        { key = "spells", label = "Spells" },
        { key = "melee", label = "Melee" },
        { key = "defense", label = "Defense" },
        { key = "other", label = "Other" },
        { key = "utility", label = "Utility" },
    },
    slots = {
        { key = "food", label = "Food" },
        { key = "strength", label = "Strength", group = "stats" },
        { key = "agility", label = "Agility", group = "stats" },
        { key = "stamina", label = "Stamina", group = "stats" },
        { key = "intellect", label = "Intellect", group = "stats" },
        { key = "spirit", label = "Spirit", group = "stats" },
        { key = "armor", label = "Armor", group = "defense" },
        { key = "maxHealth", label = "Max health", group = "defense" },
        { key = "healthRegen", label = "Health regen", group = "defense" },
        { key = "manaRegen", label = "Mana regen", group = "spells" },
        { key = "spellDamage", label = "Spell damage", group = "spells" },
        { key = "attackPower", label = "Attack power", group = "melee" },
        { key = "physicalDamage", label = "Physical damage", group = "melee" },
        -- Spell school elixirs each have their own stacking group in the game files (db.json groupKey 13/4 Fire, 13/16
        -- Frost, 13/32 Shadow, 13/8 Nature, 13/2 Holy, 13/126 all spell damage), so each stacks with Arcane Elixirs.
        { key = "firePower", label = "Fire", group = "spells" },
        { key = "frostPower", label = "Frost", group = "spells" },
        { key = "shadowPower", label = "Shadow", group = "spells" },
        { key = "naturePower", label = "Nature", group = "spells" },
        { key = "holyPower", label = "Holy", group = "spells" },
        { key = "healing", label = "Healing", group = "spells" },
        { key = "hit", label = "Hit", group = "melee" },
        -- Elixir of Wicked Regeneration has no stacking group in the sim data; it gets its own slot, as the game has
        -- no Battle or Guardian split (basics/items.md).
        { key = "healthManaRegen", label = "Health and mana regen", group = "defense" },
        { key = "dodge", label = "Dodge", group = "defense" },
        { key = "shadowResistance", label = "Shadow resistance", group = "defense" },
        { key = "allResistances", label = "All resistances", group = "defense" },
        -- One flask at a time (every flask tooltip). Zanza and Rum are groups of their own in the game files.
        { key = "flask", label = "Flask", group = "other", onlyInRaid = true },
        { key = "zanza", label = "Zanza", group = "other" },
        { key = "rum", label = "Rum", group = "other" },
        { key = "familiar", label = "Familiar", group = "other" },
        -- Elemental Attractor (player, 2026-12-12): its buff Magical Awareness (spell 1297774, 2 hours, read in game)
        -- lets Motes of Unstable Magic drop from spellcasters, so it is asked for only in a dungeon or raid.
        { key = "elementalAttractor", label = "Elemental Attractor", group = "other", buffSpellID = 1297774, onlyInInstance = true },
        -- Utility drinks: off until the player turns one on (player, 2026-11-28).
        { key = "waterBreathing", label = "Water breathing", group = "utility", isOffByDefault = true },
        { key = "waterWalking", label = "Water walking", group = "utility", isOffByDefault = true },
        { key = "detectUndead", label = "Detect Undead", group = "utility", isOffByDefault = true },
        { key = "detectDemon", label = "Detect Demon", group = "utility", isOffByDefault = true },
        { key = "detectInvisibility", label = "Detect invisibility", group = "utility", isOffByDefault = true },
        { key = "stealthDetection", label = "Stealth detection", group = "utility", isOffByDefault = true },
        { key = "comprehension", label = "Comprehension", group = "utility", isOffByDefault = true },
        -- One per hand. A poison slot is for rogues only. hand: Enum.WeaponSlot's name in lower camel case.
        { key = "mainHandPoison", label = "Main hand poison", hand = "mainHand", itemKind = "poison", classFile = "ROGUE" },
        { key = "offHandPoison", label = "Off hand poison", hand = "offHand", itemKind = "poison", classFile = "ROGUE" },
        -- Shamans cannot dual wield in Forever, so an imbue goes on the main hand only.
        { key = "mainHandImbue", label = "Main hand imbue", hand = "mainHand", itemKind = "imbue", classFile = "SHAMAN" },
        { key = "mainHandStone", label = "Main hand stone or oil", hand = "mainHand", itemKind = "stone" },
        { key = "offHandStone", label = "Off hand stone or oil", hand = "offHand", itemKind = "stone" },
        -- Your own buffs, cast on yourself when you know one and none is on (player, 2026-11-24). castSpellIDs: rank 1
        -- of each spell the slot can cast; the first known one is cast (by name, so its highest rank). With
        -- remembersLast the one that was on last comes first. alsoCountSpellIDs: other buffs that fill the slot.
        -- Wowhead Forever spells read 2026-11-24: Inner Fire 10 min or 20 charges (level 12), Mark of the Wild 1 hour,
        -- Gift of the Wild, Thorns 10 min (6), Frost Armor (1), Ice Armor (30) and Mage Armor (34) 30 min, one armor
        -- at a time, Demon Skin (1) and Demon Armor (20) 30 min, Lightning Shield 10 min (8), Trueshot Aura 30 min
        -- (40, a talent). Omen of Clarity is passive in Forever, so it is not here.
        { key = "innerFire", label = "Inner Fire", itemKind = "selfBuff", classFile = "PRIEST", castSpellIDs = { 588 } },
        { key = "markOfTheWild", label = "Mark of the Wild", itemKind = "selfBuff", classFile = "DRUID", castSpellIDs = { 1126 },
            alsoCountSpellIDs = { 21849 } },
        { key = "thorns", label = "Thorns", itemKind = "selfBuff", classFile = "DRUID", castSpellIDs = { 467 } },
        { key = "mageArmor", label = "Armor", itemKind = "selfBuff", classFile = "MAGE", castSpellIDs = { 7302, 168, 6117 },
            remembersLast = true },
        { key = "warlockArmor", label = "Armor", itemKind = "selfBuff", classFile = "WARLOCK", castSpellIDs = { 706, 687 } },
        -- The warlock's demon, when none is out (player, 2026-11-25). castSpellIDs: Summon Imp (level 1, no reagent),
        -- Voidwalker (10), Succubus and Incubus (20), Felhunter (30); all but the Imp take a Soul Shard
        -- (shardItemID). families: the pet's UnitCreatureFamily (English client) to its summon, so the demon out last is
        -- summoned again. sacrificeSpellIDs: the four Demonic Sacrifice buffs (Forever names Burning Shadow, Fel
        -- Stamina, Touch of Fire, Fel Energy); with one on the demon is gone on purpose. Wowhead Forever spells 688,
        -- 697, 712, 713, 691, 18788 to 18792, read 2026-11-25.
        { key = "warlockPet", label = "Pet", itemKind = "pet", classFile = "WARLOCK", castSpellIDs = { 688, 697, 712, 713, 691 },
            freeSpellID = 688, shardItemID = 6265, sacrificeSpellIDs = { 18789, 18790, 18791, 18792 },
            families = { Imp = 688, Voidwalker = 697, Succubus = 712, Incubus = 713, Felhunter = 691 } },
        -- The warlock's Healthstone of the highest rank known, when the bags hold none of that rank (player,
        -- 2026-11-26). ranks: Create Healthstone by rank (levels 10, 22, 34, 46, 58), each with its stone and the two
        -- Improved Healthstone versions of it. Every rank takes a Soul Shard. Wowhead Forever spells 6201, 6202,
        -- 5699, 11729, 11730 and items 5512, 5511, 5509, 5510, 9421, 19004 to 19013, read 2026-11-26.
        { key = "healthstone", label = "Healthstone", itemKind = "healthstone", classFile = "WARLOCK", shardItemID = 6265,
            ranks = {
                { spellID = 6201, name = "Minor Healthstone", itemIDs = { 5512, 19004, 19005 } },
                { spellID = 6202, name = "Lesser Healthstone", itemIDs = { 5511, 19006, 19007 } },
                { spellID = 5699, name = "Healthstone", itemIDs = { 5509, 19008, 19009 } },
                { spellID = 11729, name = "Greater Healthstone", itemIDs = { 5510, 19010, 19011 } },
                { spellID = 11730, name = "Major Healthstone", itemIDs = { 9421, 19012, 19013 } },
            } },
        -- The warlock's Firestone on the main hand (player, 2026-12-01). In Forever it is a weapon imbue, 2 hours, that
        -- stays on beside a wizard oil (the player's weapon tooltip: "Lesser Wizard Oil (30 min)" and "Firestone 1
        -- (2 hours)"). ranks: Create Firestone by rank (levels 28, 36, 46, 56), each with its stone. Every rank takes a
        -- Soul Shard. Wowhead Forever spells 6366, 17951, 17952, 17953 and items 1254, 13699, 13700, 13701, read
        -- 2026-12-01.
        { key = "firestone", label = "Firestone", itemKind = "firestone", classFile = "WARLOCK", hand = "mainHand", shardItemID = 6265,
            ranks = {
                { spellID = 6366, name = "Lesser Firestone", itemID = 1254 },
                { spellID = 17951, name = "Firestone", itemID = 13699 },
                { spellID = 17952, name = "Greater Firestone", itemID = 13700 },
                { spellID = 17953, name = "Major Firestone", itemID = 13701 },
            } },
        -- The mage's mana gems: one of each rank known (player, 2026-12-05). Each gem is Unique and used once, and the
        -- gems share a 2 min cooldown (basics/items.md), so a long fight uses them one after another. ranks: Conjure
        -- Mana Agate, Jade, Citrine and Ruby (levels 28, 38, 48, 58), each with its gem. Wowhead Forever spells 759,
        -- 3552, 10053, 10054 and items 5514, 5513, 8007, 8008, read 2026-12-05.
        { key = "manaGems", label = "Mana gems", itemKind = "manaGem", classFile = "MAGE",
            ranks = {
                { spellID = 759, name = "Mana Agate", itemID = 5514 },
                { spellID = 3552, name = "Mana Jade", itemID = 5513 },
                { spellID = 10053, name = "Mana Citrine", itemID = 8007 },
                { spellID = 10054, name = "Mana Ruby", itemID = 8008 },
            } },
        { key = "lightningShield", label = "Lightning Shield", itemKind = "selfBuff", classFile = "SHAMAN", castSpellIDs = { 324 } },
        { key = "trueshotAura", label = "Trueshot Aura", itemKind = "selfBuff", classFile = "HUNTER", castSpellIDs = { 19506 } },
        -- A hunter aspect, when none is on (player, 2026-12-07). Wowhead Forever spells read 2026-12-07: one aspect at a
        -- time, no duration. castSpellIDs: Hawk (level 10, the default), Falcon (60), Monkey (4), Beast (30); the one on
        -- last is cast. alsoCountSpellIDs: Cheetah (20), Pack (40) and Wild (46) count as on but are never cast.
        -- notWhileMounted: no icon on a mount or a flight. AspectMissing.lua shows a text in combat from the same lists.
        { key = "aspect", label = "Aspect", itemKind = "selfBuff", classFile = "HUNTER", castSpellIDs = { 13165, 469145, 13163, 13161 },
            remembersLast = true, alsoCountSpellIDs = { 5118, 13159, 20043 }, notWhileMounted = true },
        -- Hunter ammo (player, 2026-12-07): under lowCount in the ammo slot's ammo, or in a city (IsResting) while the
        -- ammo bags are not full. anyPlace: shows whatever the Where setting says. Ammo stacks to 200 (Wowhead Forever
        -- item=3030 and item=2515, read 2026-12-07); the quiver's size is read from the bag, so 8, 10 or 16 slots all work.
        { key = "ammo", label = "Ammo", itemKind = "ammo", classFile = "HUNTER", anyPlace = true, lowCount = 200, stackSize = 200,
            emptyTexture = "Interface\\Icons\\INV_Ammo_Arrow_02" },
    },
    -- The poison the rogue build puts on each hand: Instant on the main hand, Deadly on the off hand, for every spec
    -- (characters/rogue/builds.md, Wowhead and our sim, 2026-11-21). Without it in the bags, any other poison shows.
    poisonPerHand = {
        mainHand = { family = "instant", name = "Instant Poison" },
        offHand = { family = "deadly", name = "Deadly Poison" },
    },
    -- Shaman weapon imbues, every rank, by spell id: required level (SpellLevel), enchant id (spell effect 360's misc
    -- value) and weapon mask from the game files as wowsims/forever a73af71451 has them (spells_auto_gen.go, client
    -- 1.60.1, read 2026-11-22); 60 minutes from the Wowhead Forever tooltips (2026-11-22). The bar shows only ranks
    -- the character knows (C_SpellBook.IsSpellKnown).
    imbues = {
        [8017] = { name = "Rockbiter Weapon", family = "rockbiter", rank = 1, requiredLevel = 1, enchantID = 29, weaponMask = 173555 },
        [8018] = { name = "Rockbiter Weapon", family = "rockbiter", rank = 2, requiredLevel = 8, enchantID = 6, weaponMask = 173555 },
        [8019] = { name = "Rockbiter Weapon", family = "rockbiter", rank = 3, requiredLevel = 16, enchantID = 1, weaponMask = 173555 },
        [10399] = { name = "Rockbiter Weapon", family = "rockbiter", rank = 4, requiredLevel = 24, enchantID = 503, weaponMask = 173555 },
        [16314] = { name = "Rockbiter Weapon", family = "rockbiter", rank = 5, requiredLevel = 34, enchantID = 1663, weaponMask = 173555 },
        [16315] = { name = "Rockbiter Weapon", family = "rockbiter", rank = 6, requiredLevel = 44, enchantID = 683, weaponMask = 173555 },
        [16316] = { name = "Rockbiter Weapon", family = "rockbiter", rank = 7, requiredLevel = 54, enchantID = 1664, weaponMask = 173555 },
        [8024] = { name = "Flametongue Weapon", family = "flametongue", rank = 1, requiredLevel = 10, enchantID = 5, weaponMask = 173555 },
        [8027] = { name = "Flametongue Weapon", family = "flametongue", rank = 2, requiredLevel = 18, enchantID = 4, weaponMask = 173555 },
        [8030] = { name = "Flametongue Weapon", family = "flametongue", rank = 3, requiredLevel = 26, enchantID = 3, weaponMask = 173555 },
        [16339] = { name = "Flametongue Weapon", family = "flametongue", rank = 4, requiredLevel = 36, enchantID = 523, weaponMask = 173555 },
        [16341] = { name = "Flametongue Weapon", family = "flametongue", rank = 5, requiredLevel = 46, enchantID = 1665, weaponMask = 173811 },
        [16342] = { name = "Flametongue Weapon", family = "flametongue", rank = 6, requiredLevel = 56, enchantID = 1666, weaponMask = 173555 },
        [8033] = { name = "Frostbrand Weapon", family = "frostbrand", rank = 1, requiredLevel = 20, enchantID = 2, weaponMask = 173555 },
        [8038] = { name = "Frostbrand Weapon", family = "frostbrand", rank = 2, requiredLevel = 28, enchantID = 12, weaponMask = 173555 },
        [10456] = { name = "Frostbrand Weapon", family = "frostbrand", rank = 3, requiredLevel = 38, enchantID = 524, weaponMask = 173555 },
        [16355] = { name = "Frostbrand Weapon", family = "frostbrand", rank = 4, requiredLevel = 48, enchantID = 1667, weaponMask = 173555 },
        [16356] = { name = "Frostbrand Weapon", family = "frostbrand", rank = 5, requiredLevel = 58, enchantID = 1668, weaponMask = 173555 },
        [8232] = { name = "Windfury Weapon", family = "windfury", rank = 1, requiredLevel = 30, enchantID = 283, weaponMask = 173555 },
        [8235] = { name = "Windfury Weapon", family = "windfury", rank = 2, requiredLevel = 40, enchantID = 284, weaponMask = 173555 },
        [10486] = { name = "Windfury Weapon", family = "windfury", rank = 3, requiredLevel = 50, enchantID = 525, weaponMask = 173555 },
        [16362] = { name = "Windfury Weapon", family = "windfury", rank = 4, requiredLevel = 60, enchantID = 1669, weaponMask = 173555 },
    },
    -- The imbue the Enhancement build uses (characters/shaman/builds.md): Rockbiter Weapon before 30, Windfury Weapon
    -- from 30. When the character does not know it, the best other one it knows, in imbueOrder (builds.md: Windfury
    -- beats Flametongue by 11% in our sim, Rockbiter beats Flametongue while leveling).
    imbueBuild = {
        { fromLevel = 1, family = "rockbiter", name = "Rockbiter Weapon" },
        { fromLevel = 30, family = "windfury", name = "Windfury Weapon" },
    },
    imbueOrder = { "windfury", "rockbiter", "flametongue", "frostbrand" },
    -- The temporary enchant of every sharpening stone and weightstone, by enchant id.
    stoneEnchantIDs = {
        [13] = true, -- Coarse Sharpening Stone
        [14] = true, -- Heavy Sharpening Stone
        [19] = true, -- Rough Weightstone
        [20] = true, -- Coarse Weightstone
        [21] = true, -- Heavy Weightstone
        [40] = true, -- Rough Sharpening Stone
        [483] = true, -- Solid Sharpening Stone
        [484] = true, -- Solid Weightstone
        [1643] = true, -- Dense Sharpening Stone
        [1703] = true, -- Dense Weightstone
        [2506] = true, -- Elemental Sharpening Stone
        [2684] = true, -- Consecrated Sharpening Stone
        [2623] = true, -- Minor Wizard Oil
        [2624] = true, -- Minor Mana Oil
        [2625] = true, -- Lesser Mana Oil
        [2626] = true, -- Lesser Wizard Oil
        [2627] = true, -- Wizard Oil
        [2628] = true, -- Brilliant Wizard Oil
        [2629] = true, -- Brilliant Mana Oil
    },
    -- Oils take a stone's place on the weapon. These classes get the oil when they carry both, the others the stone.
    oilFirstClasses = { PRIEST = true, MAGE = true, WARLOCK = true },
    -- weaponMask: the weapon subclasses the stone or poison fits, one bit per subclass id.
    -- Rogue poisons, every rank: item, enchant, charges, length and weapon mask from the game files of build
    -- 1.60.1.70959 (wago.tools ItemXItemEffect, ItemEffect, SpellEffect, SpellItemEnchantment, SpellEquippedItems,
    -- read 2026-11-21), required level from the bindonforever items index of that build. value: the required level, so
    -- the highest rank wins. charges 0: the poison has none and lasts its 30 minutes. Instant, Deadly, Crippling,
    -- Mind-numbing and Wound are an imbue (spell effect 360) and sit beside a stone; Occult, Sebacious, Numbing and
    -- Atrophic are a temporary enchant (effect 54), the stone's own place: replacesStone. No poison fits a thrown weapon.
    items = {
        -- A Unique item used again and again; its buff has its own id above (the slot's buffSpellID).
        [281371] = { name = "Elemental Attractor", kind = "attractor", slot = "elementalAttractor", value = 1, requiredLevel = 1, minutes = 120, effect = "Motes of Unstable Magic, 2 h" },
        -- Added 2026-11-28 from the Wowhead Forever tooltips (read that day); slots from db.json groupKey where it has one.
        -- Left out: the Endless items (Wowhead: not available to players), Noggenfogger (a random effect), buffs under
        -- 10 minutes (Petrification, Giant Growth, Predatory Senses, Demon Slaying), and Juju, Toasted Smorc and
        -- Blessed Sunfruit, whose stacking group is not known. value: the amount, so the bigger one wins its slot;
        -- 2% hit counts as 16 (1% = 8, like crit); Supreme Power's 150 spell damage counts 75, so a caster gets it first.
        -- Well Fed foods the first list missed (Wowhead Forever tooltips, 2026-11-28). Foods for a profession skill or for
        -- speed in one zone are left out: they would take the food slot from a stat food.
        [20516] = { name = "Bobbing Apple", kind = "food", slot = "food", value = 0.2, requiredLevel = 1, minutes = 15, effect = "+Stamina and Spirit, 15 min" },
        [21254] = { name = "Winter Veil Cookie", kind = "food", slot = "food", value = 0.2, requiredLevel = 1, minutes = 15, effect = "+Stamina and Spirit, 15 min" },
        [5525] = { name = "Boiled Clams", kind = "food", slot = "food", value = 0.05, requiredLevel = 1, minutes = 15, effect = "+1 Stamina, 15 min" },
        [5526] = { name = "Clam Chowder", kind = "food", slot = "food", value = 0.15, requiredLevel = 5, minutes = 15, effect = "+3 Stamina, 15 min" },
        [5527] = { name = "Goblin Deviled Clams", kind = "food", slot = "food", value = 0.25, requiredLevel = 15, minutes = 15, effect = "+5 Stamina, 15 min" },
        [16766] = { name = "Undermine Clam Chowder", kind = "food", slot = "food", value = 0.75, requiredLevel = 35, minutes = 15, effect = "+15 Stamina, 15 min" },
        [250081] = { name = "Clam Linguine", kind = "food", slot = "food", value = 1, requiredLevel = 45, minutes = 15, effect = "+20 Stamina, 15 min" },
        [21023] = { name = "Dirge's Kickin' Chimaerok Chops", kind = "food", slot = "food", value = 1.25, requiredLevel = 45, minutes = 15, effect = "+25 Stamina, 15 min" },
        [11584] = { name = "Cactus Apple Surprise", kind = "food", slot = "food", value = 0.2, requiredLevel = 1, minutes = 15, effect = "+2 Stamina and Spirit, 15 min" },
        [7807] = { name = "Candy Bar", kind = "food", slot = "food", value = 0.2, requiredLevel = 1, minutes = 15, effect = "+2 Stamina and Spirit, 15 min" },
        [7808] = { name = "Chocolate Square", kind = "food", slot = "food", value = 0.2, requiredLevel = 1, minutes = 15, effect = "+2 Stamina and Spirit, 15 min" },
        [17198] = { name = "Egg Nog", kind = "food", slot = "food", value = 0.2, requiredLevel = 1, minutes = 15, effect = "+2 Stamina and Spirit, 15 min" },
        [17197] = { name = "Gingerbread Cookie", kind = "food", slot = "food", value = 0.2, requiredLevel = 1, minutes = 15, effect = "+2 Stamina and Spirit, 15 min" },
        [7806] = { name = "Lollipop", kind = "food", slot = "food", value = 0.2, requiredLevel = 1, minutes = 15, effect = "+2 Stamina and Spirit, 15 min" },
        [16971] = { name = "Clamlette Surprise", kind = "food", slot = "food", value = 1.2, requiredLevel = 40, minutes = 15, effect = "+12 Stamina and Spirit, 15 min" },
        [287974] = { name = "Grilled Squid", kind = "food", slot = "food", value = 8, requiredLevel = 1, minutes = 15, effect = "+1% crit, 15 min" },
        [249865] = { name = "Peace Tea", kind = "food", slot = "food", value = 0.4, requiredLevel = 1, minutes = 15, effect = "+2 healing, 15 min" },
        [286152] = { name = "Plated Armorfish", kind = "food", slot = "food", value = 1.5, requiredLevel = 35, minutes = 15, effect = "+150 armor, 15 min" },
        [287973] = { name = "Tender Wolf Steak", kind = "food", slot = "food", value = 7.5, requiredLevel = 1, minutes = 15, effect = "+15 Agility, 15 min" },
        [6373] = { name = "Elixir of Fire Power", kind = "elixir", slot = "firePower", value = 5, requiredLevel = 18, minutes = 30, effect = "+10 Fire spell damage, 30 min" },
        [17708] = { name = "Elixir of Frost Power", kind = "elixir", slot = "frostPower", value = 7.5, requiredLevel = 28, minutes = 30, effect = "+15 Frost spell damage, 30 min" },
        [9264] = { name = "Elixir of Shadow Power", kind = "elixir", slot = "shadowPower", value = 20, requiredLevel = 40, minutes = 30, effect = "+40 Shadow spell damage, 30 min" },
        [250343] = { name = "Elixir of Nature Power", kind = "elixir", slot = "naturePower", value = 20, requiredLevel = 55, minutes = 30, effect = "+40 Nature spell damage, 30 min" },
        [21546] = { name = "Elixir of Holy Power", kind = "elixir", slot = "holyPower", value = 20, requiredLevel = 40, minutes = 30, effect = "+40 Holy spell damage, 30 min" },
        [217398] = { name = "Lesser Arcane Elixir", kind = "elixir", slot = "spellDamage", value = 7, requiredLevel = 28, minutes = 30, effect = "+14 spell damage, 30 min" },
        [250330] = { name = "Minor Cleric's Elixir", kind = "elixir", slot = "healing", value = 1, requiredLevel = 5, minutes = 30, effect = "+10 healing, 30 min" },
        [250331] = { name = "Lesser Cleric's Elixir", kind = "elixir", slot = "healing", value = 2, requiredLevel = 25, minutes = 30, effect = "+20 healing, 30 min" },
        [250332] = { name = "Cleric's Elixir", kind = "elixir", slot = "healing", value = 3, requiredLevel = 45, minutes = 30, effect = "+30 healing, 30 min" },
        [250333] = { name = "Greater Cleric's Elixir", kind = "elixir", slot = "healing", value = 4, requiredLevel = 55, minutes = 30, effect = "+40 healing, 30 min" },
        [22237] = { name = "Dark Desire", kind = "elixir", slot = "hit", value = 16, requiredLevel = 1, minutes = 60, effect = "+2% hit, 1 hour" },
        [23327] = { name = "Fire-toasted Bun", kind = "elixir", slot = "hit", value = 16, requiredLevel = 1, minutes = 60, effect = "+2% hit, 1 hour" },
        [250336] = { name = "Elixir of Wicked Regeneration", kind = "elixir", slot = "healthManaRegen", value = 0.5, requiredLevel = 55, minutes = 30, effect = "+9 health and 10 mana per 5 sec, 30 min" },
        [22192] = { name = "Bloodkelp Elixir of Dodging", kind = "elixir", slot = "dodge", value = 0.3, requiredLevel = 1, minutes = 30, effect = "+3% dodge, 30 min" },
        [9088] = { name = "Gift of Arthas", kind = "elixir", slot = "shadowResistance", value = 0.1, requiredLevel = 38, minutes = 30, effect = "+10 Shadow resistance, 30 min" },
        [22193] = { name = "Bloodkelp Elixir of Resistance", kind = "elixir", slot = "allResistances", value = 0.15, requiredLevel = 1, minutes = 30, effect = "+15 all resistances, 30 min" },
        [13510] = { name = "Flask of the Titans", kind = "flask", slot = "flask", value = 6, requiredLevel = 50, minutes = 120, effect = "+1200 max health, 2 hours" },
        [13511] = { name = "Flask of Distilled Wisdom", kind = "flask", slot = "flask", value = 2, requiredLevel = 50, minutes = 120, effect = "+2000 max mana, 2 hours" },
        [13512] = { name = "Flask of Supreme Power", kind = "flask", slot = "flask", value = 75, requiredLevel = 50, minutes = 120, effect = "+150 spell damage, 2 hours" },
        [13513] = { name = "Flask of Chromatic Resistance", kind = "flask", slot = "flask", value = 1, requiredLevel = 50, minutes = 120, effect = "+25 all resistances, 2 hours" },
        [274273] = { name = "Flask of Natural Accuracy", kind = "flask", slot = "flask", value = 1.5, requiredLevel = 55, minutes = 120, effect = "+30 Stamina, +2% hit in Hyjal and Barrow Deeps, 2 hours" },
        [274274] = { name = "Flask of Natural Aggression", kind = "flask", slot = "flask", value = 1.5, requiredLevel = 55, minutes = 120, effect = "+30 Stamina, +2% crit in Hyjal and Barrow Deeps, 2 hours" },
        [274275] = { name = "Flask of Natural Precision", kind = "flask", slot = "flask", value = 1.5, requiredLevel = 55, minutes = 120, effect = "+30 Stamina, 2% less dodge and parry in Hyjal and Barrow Deeps, 2 hours" },
        [274276] = { name = "Flask of Natural Swiftness", kind = "flask", slot = "flask", value = 1.5, requiredLevel = 55, minutes = 120, effect = "+30 Stamina, +2% haste in Hyjal and Barrow Deeps, 2 hours" },
        [8410] = { name = "R.O.I.D.S.", kind = "elixir", slot = "zanza", value = 25, requiredLevel = 1, minutes = 60, effect = "+25 Strength, 1 hour" },
        [8411] = { name = "Lung Juice Cocktail", kind = "elixir", slot = "zanza", value = 1.25, requiredLevel = 1, minutes = 60, effect = "+25 Stamina, 1 hour" },
        [8412] = { name = "Ground Scorpok Assay", kind = "elixir", slot = "zanza", value = 12.5, requiredLevel = 1, minutes = 60, effect = "+25 Agility, 1 hour" },
        [8423] = { name = "Cerebral Cortex Compound", kind = "elixir", slot = "zanza", value = 13.75, requiredLevel = 1, minutes = 60, effect = "+25 Intellect, 1 hour" },
        [8424] = { name = "Gizzard Gum", kind = "elixir", slot = "zanza", value = 1, requiredLevel = 1, minutes = 60, effect = "+25 Spirit, 1 hour" },
        [20079] = { name = "Spirit of Zanza", kind = "elixir", slot = "zanza", value = 5, requiredLevel = 55, minutes = 120, effect = "+50 Spirit and Stamina, 2 hours" },
        [20709] = { name = "Rumsey Rum Light", kind = "elixir", slot = "rum", value = 0.25, requiredLevel = 1, minutes = 15, effect = "+5 Stamina, 15 min" },
        [17048] = { name = "Rumsey Rum", kind = "elixir", slot = "rum", value = 0.5, requiredLevel = 1, minutes = 15, effect = "+10 Stamina, 15 min" },
        [21114] = { name = "Rumsey Rum Dark", kind = "elixir", slot = "rum", value = 0.5, requiredLevel = 1, minutes = 15, effect = "+10 Stamina, 15 min" },
        [18269] = { name = "Gordok Green Grog", kind = "elixir", slot = "rum", value = 0.5, requiredLevel = 1, minutes = 15, effect = "+10 Stamina, 15 min" },
        [21151] = { name = "Rumsey Rum Black Label", kind = "elixir", slot = "rum", value = 0.75, requiredLevel = 1, minutes = 15, effect = "+15 Stamina, 15 min" },
        [18284] = { name = "Kreeg's Stout Beatdown", kind = "elixir", slot = "rum", value = 0.6, requiredLevel = 1, minutes = 15, effect = "+25 Spirit, -5 Intellect, 15 min" },
        [275069] = { name = "Scroll of Rat Familiar", kind = "scroll", slot = "familiar", value = 1.1, requiredLevel = 5, minutes = 60, effect = "+2 Intellect, 1 hour" },
        [277483] = { name = "Scroll of Frog Familiar", kind = "scroll", slot = "familiar", value = 3.3, requiredLevel = 16, minutes = 60, effect = "+6 Intellect, 1 hour" },
        [277493] = { name = "Scroll of Cat Familiar", kind = "scroll", slot = "familiar", value = 6.6, requiredLevel = 25, minutes = 60, effect = "+12 Intellect, 1 hour" },
        [5996] = { name = "Draught of Water Breathing", kind = "elixir", slot = "waterBreathing", value = 1, requiredLevel = 8, minutes = 30, effect = "Breathe water, 30 min" },
        [18294] = { name = "Draught of Greater Water Breathing", kind = "elixir", slot = "waterBreathing", value = 2, requiredLevel = 35, minutes = 60, effect = "Breathe water, 1 hour" },
        [8827] = { name = "Draught of Water Walking", kind = "elixir", slot = "waterWalking", value = 1, requiredLevel = 24, minutes = 30, effect = "Walk on water, 30 min" },
        [9154] = { name = "Draught of Detect Undead", kind = "elixir", slot = "detectUndead", value = 1, requiredLevel = 36, minutes = 60, effect = "Undead on the minimap, 1 hour" },
        [9233] = { name = "Draught of Detect Demon", kind = "elixir", slot = "detectDemon", value = 1, requiredLevel = 40, minutes = 60, effect = "Demons on the minimap, 1 hour" },
        [3828] = { name = "Draught of Detect Lesser Invisibility", kind = "elixir", slot = "detectInvisibility", value = 1, requiredLevel = 29, minutes = 10, effect = "Detect lesser invisibility, 10 min" },
        [10592] = { name = "Catseye Draught", kind = "elixir", slot = "stealthDetection", value = 1, requiredLevel = 30, minutes = 10, effect = "Better stealth detection, 10 min" },
        [215257] = { name = "Scroll of Comprehension", kind = "scroll", slot = "comprehension", value = 1, requiredLevel = 1, minutes = 60, effect = "+15 Comprehension, 1 hour" },
        [2892] = { name = "Deadly Poison", kind = "poison", family = "deadly", value = 30, requiredLevel = 30, enchantID = 7, charges = 90, weaponMask = 173555, effect = "30 min or 90 charges" },
        [2893] = { name = "Deadly Poison II", kind = "poison", family = "deadly", value = 38, requiredLevel = 38, enchantID = 8, charges = 115, weaponMask = 173555, effect = "30 min or 115 charges" },
        [3775] = { name = "Crippling Poison", kind = "poison", family = "crippling", value = 20, requiredLevel = 20, enchantID = 22, charges = 0, weaponMask = 173555, effect = "30 min" },
        [3776] = { name = "Crippling Poison II", kind = "poison", family = "crippling", value = 50, requiredLevel = 50, enchantID = 603, charges = 0, weaponMask = 173555, effect = "30 min" },
        [5237] = { name = "Mind-numbing Poison", kind = "poison", family = "mindNumbing", value = 24, requiredLevel = 24, enchantID = 35, charges = 75, weaponMask = 173555, effect = "30 min or 75 charges" },
        [6947] = { name = "Instant Poison", kind = "poison", family = "instant", value = 20, requiredLevel = 20, enchantID = 323, charges = 60, weaponMask = 173555, effect = "30 min or 60 charges" },
        [6949] = { name = "Instant Poison II", kind = "poison", family = "instant", value = 28, requiredLevel = 28, enchantID = 324, charges = 85, weaponMask = 173555, effect = "30 min or 85 charges" },
        [6950] = { name = "Instant Poison III", kind = "poison", family = "instant", value = 36, requiredLevel = 36, enchantID = 325, charges = 105, weaponMask = 173555, effect = "30 min or 105 charges" },
        [6951] = { name = "Mind-numbing Poison II", kind = "poison", family = "mindNumbing", value = 38, requiredLevel = 38, enchantID = 23, charges = 115, weaponMask = 173555, effect = "30 min or 115 charges" },
        [8926] = { name = "Instant Poison IV", kind = "poison", family = "instant", value = 44, requiredLevel = 44, enchantID = 623, charges = 130, weaponMask = 173555, effect = "30 min or 130 charges" },
        [8927] = { name = "Instant Poison V", kind = "poison", family = "instant", value = 52, requiredLevel = 52, enchantID = 624, charges = 150, weaponMask = 173555, effect = "30 min or 150 charges" },
        [8928] = { name = "Instant Poison VI", kind = "poison", family = "instant", value = 60, requiredLevel = 60, enchantID = 625, charges = 250, weaponMask = 173555, effect = "30 min or 250 charges" },
        [8984] = { name = "Deadly Poison III", kind = "poison", family = "deadly", value = 46, requiredLevel = 46, enchantID = 626, charges = 135, weaponMask = 173555, effect = "30 min or 135 charges" },
        [8985] = { name = "Deadly Poison IV", kind = "poison", family = "deadly", value = 54, requiredLevel = 54, enchantID = 627, charges = 240, weaponMask = 173555, effect = "30 min or 240 charges" },
        [9186] = { name = "Mind-numbing Poison III", kind = "poison", family = "mindNumbing", value = 52, requiredLevel = 52, enchantID = 643, charges = 225, weaponMask = 173555, effect = "30 min or 225 charges" },
        [10918] = { name = "Wound Poison", kind = "poison", family = "wound", value = 32, requiredLevel = 32, enchantID = 703, charges = 90, weaponMask = 173555, effect = "30 min or 90 charges" },
        [10920] = { name = "Wound Poison II", kind = "poison", family = "wound", value = 40, requiredLevel = 40, enchantID = 704, charges = 115, weaponMask = 173555, effect = "30 min or 115 charges" },
        [10921] = { name = "Wound Poison III", kind = "poison", family = "wound", value = 48, requiredLevel = 48, enchantID = 705, charges = 135, weaponMask = 173555, effect = "30 min or 135 charges" },
        [10922] = { name = "Wound Poison IV", kind = "poison", family = "wound", value = 56, requiredLevel = 56, enchantID = 706, charges = 240, weaponMask = 173555, effect = "30 min or 240 charges" },
        [20844] = { name = "Deadly Poison V", kind = "poison", family = "deadly", value = 60, requiredLevel = 60, enchantID = 2630, charges = 240, weaponMask = 173555, effect = "30 min or 240 charges" },
        [217345] = { name = "Sebacious Poison", kind = "poison", family = "sebacious", value = 60, requiredLevel = 60, enchantID = 7254, charges = 0, replacesStone = true, weaponMask = 173555, effect = "30 min" },
        [217346] = { name = "Numbing Poison", kind = "poison", family = "numbing", value = 60, requiredLevel = 60, enchantID = 7255, charges = 0, replacesStone = true, weaponMask = 173555, effect = "30 min" },
        [217347] = { name = "Atrophic Poison", kind = "poison", family = "atrophic", value = 60, requiredLevel = 60, enchantID = 7256, charges = 0, replacesStone = true, weaponMask = 173555, effect = "30 min" },
        [226374] = { name = "Occult Poison I", kind = "poison", family = "occult", value = 54, requiredLevel = 54, enchantID = 7542, charges = 0, replacesStone = true, weaponMask = 173555, effect = "30 min" },
        [234444] = { name = "Occult Poison II", kind = "poison", family = "occult", value = 60, requiredLevel = 60, enchantID = 7651, charges = 0, replacesStone = true, weaponMask = 173555, effect = "30 min" },

        [724] = { name = "Goretusk Liver Pie", kind = "food", slot = "food", value = 3, requiredLevel = 5, minutes = 15, effect = "+3 Strength, 15 min" },
        [787] = { name = "Slitherskin Mackerel", kind = "food", slot = "food", value = 3, requiredLevel = 1, minutes = 15, effect = "+6 attack power, 15 min" },
        [954] = { name = "Scroll of Strength", kind = "scroll", slot = "strength", value = 5, requiredLevel = 10, minutes = 30, effect = "+5 Strength, 30 min" },
        [955] = { name = "Scroll of Intellect", kind = "scroll", slot = "intellect", value = 2.2, requiredLevel = 5, minutes = 30, effect = "+4 Intellect, 30 min" },
        [1017] = { name = "Seasoned Wolf Kabob", kind = "food", slot = "food", value = 2.5, requiredLevel = 15, minutes = 15, effect = "+5 Agility, 15 min" },
        [1082] = { name = "Redridge Goulash", kind = "food", slot = "food", value = 1.65, requiredLevel = 5, minutes = 15, effect = "+3 Intellect, 15 min" },
        [1180] = { name = "Scroll of Stamina", kind = "scroll", slot = "stamina", value = 0.2, requiredLevel = 5, minutes = 30, effect = "+4 Stamina, 30 min" },
        [1181] = { name = "Scroll of Spirit", kind = "scroll", slot = "spirit", value = 0.15, requiredLevel = 1, minutes = 30, effect = "+3 Spirit, 30 min" },
        [1477] = { name = "Scroll of Agility II", kind = "scroll", slot = "agility", value = 4.5, requiredLevel = 25, minutes = 30, effect = "+9 Agility, 30 min" },
        [1478] = { name = "Scroll of Protection II", kind = "scroll", slot = "armor", value = 1.2, requiredLevel = 15, minutes = 30, effect = "+120 armor, 30 min" },
        [1711] = { name = "Scroll of Stamina II", kind = "scroll", slot = "stamina", value = 0.4, requiredLevel = 20, minutes = 30, effect = "+8 Stamina, 30 min" },
        [1712] = { name = "Scroll of Spirit II", kind = "scroll", slot = "spirit", value = 0.35, requiredLevel = 15, minutes = 30, effect = "+7 Spirit, 30 min" },
        [2289] = { name = "Scroll of Strength II", kind = "scroll", slot = "strength", value = 9, requiredLevel = 25, minutes = 30, effect = "+9 Strength, 30 min" },
        [2290] = { name = "Scroll of Intellect II", kind = "scroll", slot = "intellect", value = 4.4, requiredLevel = 20, minutes = 30, effect = "+8 Intellect, 30 min" },
        [2454] = { name = "Elixir of Minor Strength", kind = "elixir", slot = "strength", value = 4, requiredLevel = 1, minutes = 60, effect = "+4 Strength, 1 hour" },
        [2457] = { name = "Elixir of Minor Agility", kind = "elixir", slot = "agility", value = 2, requiredLevel = 2, minutes = 60, effect = "+4 Agility, 1 hour" },
        [2458] = { name = "Elixir of Minor Fortitude", kind = "elixir", slot = "maxHealth", value = 0.135, requiredLevel = 2, minutes = 60, effect = "+27 max health, 1 hour" },
        [2680] = { name = "Spiced Wolf Meat", kind = "food", slot = "food", value = 0.5, requiredLevel = 1, minutes = 15, effect = "+1 Agility, 15 min" },
        [2681] = { name = "Roasted Boar Meat", kind = "food", slot = "food", value = 1, requiredLevel = 1, minutes = 15, effect = "+1 Strength, 15 min" },
        [2682] = { name = "Cooked Crab Claw", kind = "food", slot = "food", value = 0.55, requiredLevel = 1, minutes = 15, effect = "+1 Intellect, 15 min" },
        [2683] = { name = "Crab Cake", kind = "food", slot = "food", value = 1.65, requiredLevel = 5, minutes = 15, effect = "+3 Intellect, 15 min" },
        [2684] = { name = "Coyote Steak", kind = "food", slot = "food", value = 1.5, requiredLevel = 5, minutes = 15, effect = "+3 Agility, 15 min" },
        [2685] = { name = "Succulent Pork Ribs", kind = "food", slot = "food", value = 5, requiredLevel = 15, minutes = 15, effect = "+5 Strength, 15 min" },
        [2687] = { name = "Dry Pork Ribs", kind = "food", slot = "food", value = 3, requiredLevel = 5, minutes = 15, effect = "+3 Strength, 15 min" },
        [2862] = { name = "Rough Sharpening Stone", kind = "stone", value = 2, requiredLevel = 1, weaponMask = 33219, effect = "+2 weapon damage, 30 min" },
        [2863] = { name = "Coarse Sharpening Stone", kind = "stone", value = 3, requiredLevel = 5, weaponMask = 33219, effect = "+3 weapon damage, 30 min" },
        [2871] = { name = "Heavy Sharpening Stone", kind = "stone", value = 4, requiredLevel = 15, weaponMask = 33219, effect = "+4 weapon damage, 30 min" },
        [2888] = { name = "Beer Basted Boar Ribs", kind = "food", slot = "food", value = 1, requiredLevel = 1, minutes = 15, effect = "+1 Strength, 15 min" },
        [3012] = { name = "Scroll of Agility", kind = "scroll", slot = "agility", value = 2.5, requiredLevel = 10, minutes = 30, effect = "+5 Agility, 30 min" },
        [3013] = { name = "Scroll of Protection", kind = "scroll", slot = "armor", value = 0.6, requiredLevel = 1, minutes = 30, effect = "+60 armor, 30 min" },
        [3220] = { name = "Blood Sausage", kind = "food", slot = "food", value = 3, requiredLevel = 5, minutes = 15, effect = "+3 Strength, 15 min" },
        [3239] = { name = "Rough Weightstone", kind = "stone", value = 2, requiredLevel = 1, weaponMask = 9264, effect = "+2 weapon damage, 30 min" },
        [3240] = { name = "Coarse Weightstone", kind = "stone", value = 3, requiredLevel = 5, weaponMask = 9264, effect = "+3 weapon damage, 30 min" },
        [3241] = { name = "Heavy Weightstone", kind = "stone", value = 4, requiredLevel = 15, weaponMask = 9264, effect = "+4 weapon damage, 30 min" },
        [3383] = { name = "Elixir of Wisdom", kind = "elixir", slot = "intellect", value = 1.65, requiredLevel = 10, minutes = 30, effect = "+3 Intellect, 30 min" },
        [3389] = { name = "Elixir of Lesser Defense", kind = "elixir", slot = "armor", value = 1.5, requiredLevel = 16, minutes = 60, effect = "+150 armor, 1 hour" },
        [3390] = { name = "Elixir of Lesser Agility", kind = "elixir", slot = "agility", value = 4, requiredLevel = 18, minutes = 60, effect = "+8 Agility, 1 hour" },
        [3391] = { name = "Elixir of Ogre Strength", kind = "elixir", slot = "strength", value = 8, requiredLevel = 20, minutes = 60, effect = "+8 Strength, 1 hour" },
        [3662] = { name = "Crocolisk Steak", kind = "food", slot = "food", value = 1.5, requiredLevel = 5, minutes = 15, effect = "+3 Agility, 15 min" },
        [3663] = { name = "Murloc Fin Soup", kind = "food", slot = "food", value = 0.05, requiredLevel = 1, minutes = 15, effect = "+1 Stamina, 15 min" },
        [3664] = { name = "Crocolisk Gumbo", kind = "food", slot = "food", value = 2.5, requiredLevel = 15, minutes = 15, effect = "+5 Agility, 15 min" },
        [3665] = { name = "Curiously Tasty Omelet", kind = "food", slot = "food", value = 0.25, requiredLevel = 15, minutes = 15, effect = "+5 Stamina, 15 min" },
        [3666] = { name = "Gooey Spider Cake", kind = "food", slot = "food", value = 0.25, requiredLevel = 15, minutes = 15, effect = "+5 Stamina, 15 min" },
        [3726] = { name = "Big Bear Steak", kind = "food", slot = "food", value = 3, requiredLevel = 5, minutes = 15, effect = "+3 Strength, 15 min" },
        [3727] = { name = "Hot Lion Chops", kind = "food", slot = "food", value = 2.5, requiredLevel = 15, minutes = 15, effect = "+5 Agility, 15 min" },
        [3728] = { name = "Tasty Lion Steak", kind = "food", slot = "food", value = 5, requiredLevel = 25, minutes = 15, effect = "+10 Agility, 15 min" },
        [3729] = { name = "Soothing Turtle Bisque", kind = "food", slot = "food", value = 0.25, requiredLevel = 15, minutes = 15, effect = "+5 Stamina, 15 min" },
        [3825] = { name = "Elixir of Lesser Fortitude", kind = "elixir", slot = "maxHealth", value = 0.6, requiredLevel = 25, minutes = 60, effect = "+120 max health, 1 hour" },
        [4419] = { name = "Scroll of Intellect III", kind = "scroll", slot = "intellect", value = 6.6, requiredLevel = 35, minutes = 30, effect = "+12 Intellect, 30 min" },
        [4421] = { name = "Scroll of Protection III", kind = "scroll", slot = "armor", value = 1.8, requiredLevel = 30, minutes = 30, effect = "+180 armor, 30 min" },
        [4422] = { name = "Scroll of Stamina III", kind = "scroll", slot = "stamina", value = 0.6, requiredLevel = 35, minutes = 30, effect = "+12 Stamina, 30 min" },
        [4424] = { name = "Scroll of Spirit III", kind = "scroll", slot = "spirit", value = 0.55, requiredLevel = 30, minutes = 30, effect = "+11 Spirit, 30 min" },
        [4425] = { name = "Scroll of Agility III", kind = "scroll", slot = "agility", value = 6.5, requiredLevel = 40, minutes = 30, effect = "+13 Agility, 30 min" },
        [4426] = { name = "Scroll of Strength III", kind = "scroll", slot = "strength", value = 13, requiredLevel = 40, minutes = 30, effect = "+13 Strength, 30 min" },
        [4457] = { name = "Barbecued Buzzard Wing", kind = "food", slot = "food", value = 5.5, requiredLevel = 25, minutes = 15, effect = "+10 Intellect, 15 min" },
        [4592] = { name = "Longjaw Mud Snapper", kind = "food", slot = "food", value = 5, requiredLevel = 5, minutes = 15, effect = "+10 attack power, 15 min" },
        [5095] = { name = "Rainbow Fin Albacore", kind = "food", slot = "food", value = 0.5, requiredLevel = 5, minutes = 15, effect = "+1 spell damage, 15 min" },
        [5472] = { name = "Kaldorei Spider Kabob", kind = "food", slot = "food", value = 0.05, requiredLevel = 1, minutes = 15, effect = "+1 Stamina, 15 min" },
        [5474] = { name = "Roasted Kodo Meat", kind = "food", slot = "food", value = 0.05, requiredLevel = 1, minutes = 15, effect = "+1 Stamina, 15 min" },
        [5477] = { name = "Strider Stew", kind = "food", slot = "food", value = 0.55, requiredLevel = 1, minutes = 15, effect = "+1 Intellect, 15 min" },
        [5479] = { name = "Crispy Lizard Tail", kind = "food", slot = "food", value = 0.15, requiredLevel = 5, minutes = 15, effect = "+3 Stamina, 15 min" },
        [5480] = { name = "Lean Venison", kind = "food", slot = "food", value = 5, requiredLevel = 15, minutes = 15, effect = "+5 Strength, 15 min" },
        [5997] = { name = "Elixir of Minor Defense", kind = "elixir", slot = "armor", value = 0.5, requiredLevel = 1, minutes = 60, effect = "+50 armor, 1 hour" },
        [6038] = { name = "Giant Clam Scorcho", kind = "food", slot = "food", value = 0.5, requiredLevel = 25, minutes = 15, effect = "+10 Stamina, 15 min" },
        [6290] = { name = "Brilliant Smallfish", kind = "food", slot = "food", value = 1, requiredLevel = 1, minutes = 15, effect = "+2 attack power, 15 min" },
        [6887] = { name = "Spotted Yellowtail", kind = "food", slot = "food", value = 11, requiredLevel = 35, minutes = 15, effect = "+22 spell damage, 15 min" },
        [6888] = { name = "Herb Baked Egg", kind = "food", slot = "food", value = 0.05, requiredLevel = 1, minutes = 15, effect = "+1 Stamina, 15 min" },
        [6890] = { name = "Smoked Bear Meat", kind = "food", slot = "food", value = 1, requiredLevel = 1, minutes = 15, effect = "+1 Strength, 15 min" },
        [7964] = { name = "Solid Sharpening Stone", kind = "stone", value = 6, requiredLevel = 25, weaponMask = 33219, effect = "+6 weapon damage, 30 min" },
        [7965] = { name = "Solid Weightstone", kind = "stone", value = 6, requiredLevel = 25, weaponMask = 9264, effect = "+6 weapon damage, 30 min" },
        [8364] = { name = "Mithril Head Trout", kind = "food", slot = "food", value = 10, requiredLevel = 25, minutes = 15, effect = "+20 attack power, 15 min" },
        [8949] = { name = "Elixir of Agility", kind = "elixir", slot = "agility", value = 7.5, requiredLevel = 27, minutes = 60, effect = "+15 Agility, 1 hour" },
        [8951] = { name = "Elixir of Defense", kind = "elixir", slot = "armor", value = 2.5, requiredLevel = 29, minutes = 60, effect = "+250 armor, 1 hour" },
        [9155] = { name = "Arcane Elixir", kind = "elixir", slot = "spellDamage", value = 10, requiredLevel = 37, minutes = 30, effect = "+20 spell damage, 30 min" },
        [9179] = { name = "Elixir of Greater Intellect", kind = "elixir", slot = "intellect", value = 13.75, requiredLevel = 37, minutes = 60, effect = "+25 Intellect, 1 hour" },
        [9187] = { name = "Elixir of Greater Agility", kind = "elixir", slot = "agility", value = 12.5, requiredLevel = 38, minutes = 60, effect = "+25 Agility, 1 hour" },
        [9206] = { name = "Elixir of Greater Strength", kind = "elixir", slot = "strength", value = 25, requiredLevel = 48, minutes = 60, effect = "+25 Strength, 1 hour" },
        [10305] = { name = "Scroll of Protection IV", kind = "scroll", slot = "armor", value = 2.4, requiredLevel = 45, minutes = 30, effect = "+240 armor, 30 min" },
        [10306] = { name = "Scroll of Spirit IV", kind = "scroll", slot = "spirit", value = 0.75, requiredLevel = 45, minutes = 30, effect = "+15 Spirit, 30 min" },
        [10307] = { name = "Scroll of Stamina IV", kind = "scroll", slot = "stamina", value = 0.8, requiredLevel = 50, minutes = 30, effect = "+16 Stamina, 30 min" },
        [10308] = { name = "Scroll of Intellect IV", kind = "scroll", slot = "intellect", value = 8.8, requiredLevel = 50, minutes = 30, effect = "+16 Intellect, 30 min" },
        [10309] = { name = "Scroll of Agility IV", kind = "scroll", slot = "agility", value = 8.5, requiredLevel = 55, minutes = 30, effect = "+17 Agility, 30 min" },
        [10310] = { name = "Scroll of Strength IV", kind = "scroll", slot = "strength", value = 17, requiredLevel = 55, minutes = 30, effect = "+17 Strength, 30 min" },
        [12209] = { name = "Lean Wolf Steak", kind = "food", slot = "food", value = 2.5, requiredLevel = 15, minutes = 15, effect = "+5 Agility, 15 min" },
        [12210] = { name = "Roast Raptor", kind = "food", slot = "food", value = 2.75, requiredLevel = 15, minutes = 15, effect = "+5 Intellect, 15 min" },
        [12212] = { name = "Jungle Stew", kind = "food", slot = "food", value = 7.5, requiredLevel = 35, minutes = 15, effect = "+15 Agility, 15 min" },
        [12213] = { name = "Carrion Surprise", kind = "food", slot = "food", value = 0.15, requiredLevel = 5, minutes = 15, effect = "+3 Stamina, 15 min" },
        [12214] = { name = "Mystery Stew", kind = "food", slot = "food", value = 0.25, requiredLevel = 15, minutes = 15, effect = "+5 Stamina, 15 min" },
        [12215] = { name = "Heavy Kodo Stew", kind = "food", slot = "food", value = 0.5, requiredLevel = 25, minutes = 15, effect = "+10 Stamina, 15 min" },
        [12216] = { name = "Spiced Chili Crab", kind = "food", slot = "food", value = 5.5, requiredLevel = 25, minutes = 15, effect = "+10 Intellect, 15 min" },
        [12218] = { name = "Monster Omelet", kind = "food", slot = "food", value = 0.75, requiredLevel = 35, minutes = 15, effect = "+15 Stamina, 15 min" },
        [12224] = { name = "Crispy Bat Wing", kind = "food", slot = "food", value = 0.55, requiredLevel = 1, minutes = 15, effect = "+1 Intellect, 15 min" },
        [12404] = { name = "Dense Sharpening Stone", kind = "stone", value = 8, requiredLevel = 35, weaponMask = 33219, effect = "+8 weapon damage, 30 min" },
        [12643] = { name = "Dense Weightstone", kind = "stone", value = 8, requiredLevel = 35, weaponMask = 9264, effect = "+8 weapon damage, 30 min" },
        [12820] = { name = "Winterfall Firewater", kind = "elixir", slot = "attackPower", value = 17.5, requiredLevel = 45, minutes = 20, effect = "+35 attack power, 20 min" },
        [13445] = { name = "Elixir of Greater Defense", kind = "elixir", slot = "armor", value = 4.5, requiredLevel = 43, minutes = 60, effect = "+450 armor, 1 hour" },
        [13447] = { name = "Elixir of the Sages", kind = "elixir", slot = "intellect", value = 10.8, requiredLevel = 38, minutes = 60, effect = "+18 Intellect, +18 Spirit, 1 hour" },
        [13452] = { name = "Elixir of the Mongoose", kind = "elixir", slot = "agility", value = 28.5, requiredLevel = 46, minutes = 30, effect = "+25 Agility, +2% crit, 30 min" },
        [13453] = { name = "Elixir of Brute Force", kind = "elixir", slot = "strength", value = 18.9, requiredLevel = 45, minutes = 60, effect = "+18 Strength, +18 Stamina, 1 hour" },
        [13454] = { name = "Greater Arcane Elixir", kind = "elixir", slot = "spellDamage", value = 17.5, requiredLevel = 47, minutes = 60, effect = "+35 spell damage, 1 hour" },
        [13851] = { name = "Hot Wolf Ribs", kind = "food", slot = "food", value = 5, requiredLevel = 25, minutes = 15, effect = "+10 Agility, 15 min" },
        [13927] = { name = "Cooked Glossy Mightfish", kind = "food", slot = "food", value = 15, requiredLevel = 35, minutes = 15, effect = "+30 attack power, 15 min" },
        [13928] = { name = "Grilled Squid", kind = "food", slot = "food", value = 8, requiredLevel = 35, minutes = 15, effect = "+1% crit, 15 min" },
        [13929] = { name = "Hot Smoked Bass", kind = "food", slot = "food", value = 8, requiredLevel = 35, minutes = 15, effect = "+1% crit, 15 min" },
        [13931] = { name = "Nightfin Soup", kind = "food", slot = "food", value = 11, requiredLevel = 35, minutes = 15, effect = "+22 spell damage, 15 min" },
        [13932] = { name = "Poached Sunscale Salmon", kind = "food", slot = "food", value = 20, requiredLevel = 35, minutes = 15, effect = "+40 attack power, 15 min" },
        [13933] = { name = "Lobster Stew", kind = "food", slot = "food", value = 14, requiredLevel = 45, minutes = 15, effect = "+28 spell damage, 15 min" },
        [13934] = { name = "Mightfish Steak", kind = "food", slot = "food", value = 20, requiredLevel = 45, minutes = 15, effect = "+40 attack power, 15 min" },
        [13935] = { name = "Baked Salmon", kind = "food", slot = "food", value = 14, requiredLevel = 45, minutes = 15, effect = "+28 spell damage, 15 min" },
        [17222] = { name = "Spider Sausage", kind = "food", slot = "food", value = 0.75, requiredLevel = 35, minutes = 15, effect = "+15 Stamina, 15 min" },
        [18045] = { name = "Tender Wolf Steak", kind = "food", slot = "food", value = 7.5, requiredLevel = 35, minutes = 15, effect = "+15 Agility, 15 min" },
        [18254] = { name = "Runn Tum Tuber Surprise", kind = "food", slot = "food", value = 8.25, requiredLevel = 35, minutes = 15, effect = "+15 Intellect, 15 min" },
        -- Wizard and mana oils: kind stone (they fill the stone's place), isOil. Enchant id, required level and the
        -- weapons they fit from wowsims/forever db.json (master, read 2026-11-23: temporaryEnchant.effectId, lvl,
        -- weaponInventoryTypeMask 6430720 = one-hand, two-hand, main hand and off hand weapons, so every melee weapon
        -- subclass: mask 42483). Effects from the Wowhead Forever tooltips (2026-11-23). value: spell damage at 0.5, crit
        -- at 8, mana per 5 sec at 0.3, so a wizard oil wins over a mana oil. Blessed Wizard Oil (undead only) is left out.
        [20744] = { name = "Minor Wizard Oil", kind = "stone", isOil = true, value = 4, requiredLevel = 5, weaponMask = 42483, effect = "+8 spell damage and healing, 30 min" },
        [20745] = { name = "Minor Mana Oil", kind = "stone", isOil = true, value = 1.5, requiredLevel = 20, weaponMask = 42483, effect = "5 mana per 5 sec, 30 min" },
        [20746] = { name = "Lesser Wizard Oil", kind = "stone", isOil = true, value = 8, requiredLevel = 30, weaponMask = 42483, effect = "+16 spell damage and healing, 30 min" },
        [20747] = { name = "Lesser Mana Oil", kind = "stone", isOil = true, value = 3, requiredLevel = 40, weaponMask = 42483, effect = "10 mana per 5 sec, 30 min" },
        [20748] = { name = "Brilliant Mana Oil", kind = "stone", isOil = true, value = 4.5, requiredLevel = 45, weaponMask = 42483, effect = "15 mana per 5 sec, +30 healing, 30 min" },
        [20749] = { name = "Brilliant Wizard Oil", kind = "stone", isOil = true, value = 26, requiredLevel = 45, weaponMask = 42483, effect = "+36 spell damage, +1% spell crit, 30 min" },
        [20750] = { name = "Wizard Oil", kind = "stone", isOil = true, value = 12, requiredLevel = 40, weaponMask = 42483, effect = "+24 spell damage and healing, 30 min" },
        [18262] = { name = "Elemental Sharpening Stone", kind = "stone", value = 16, requiredLevel = 50, weaponMask = 42483, effect = "+2% crit, 30 min" },
        [20007] = { name = "Mageblood Elixir", kind = "elixir", slot = "manaRegen", value = 3.6, requiredLevel = 40, minutes = 60, effect = "+12 mana per 5 sec, 1 hour" },
        [20074] = { name = "Heavy Crocolisk Stew", kind = "food", slot = "food", value = 5, requiredLevel = 25, minutes = 15, effect = "+10 Agility, 15 min" },
        [20452] = { name = "Smoked Desert Dumplings", kind = "food", slot = "food", value = 20, requiredLevel = 45, minutes = 15, effect = "+20 Strength, 15 min" },
        [21072] = { name = "Smoked Sagefish", kind = "food", slot = "food", value = 2, requiredLevel = 10, minutes = 15, effect = "+4 spell damage, 15 min" },
        [21217] = { name = "Sagefish Delight", kind = "food", slot = "food", value = 3.5, requiredLevel = 30, minutes = 15, effect = "+7 spell damage, 15 min" },
        [246948] = { name = "Distilled Firewater", kind = "elixir", slot = "attackPower", value = 17.5, requiredLevel = 45, minutes = 20, effect = "+35 attack power, 20 min" },
        [247754] = { name = "Minor Arcane Elixir", kind = "elixir", slot = "spellDamage", value = 2.5, requiredLevel = 1, minutes = 30, effect = "+5 spell damage, 30 min" },
        [247755] = { name = "Elixir of Minor Force", kind = "elixir", slot = "physicalDamage", value = 3, requiredLevel = 1, minutes = 30, effect = "+1 physical damage, 30 min" },
        [249866] = { name = "Royal Tea", kind = "food", slot = "food", value = 0.35, requiredLevel = 5, minutes = 15, effect = "+7 healing power, 15 min" },
        [249867] = { name = "Root Tea", kind = "food", slot = "food", value = 0.55, requiredLevel = 15, minutes = 15, effect = "+11 healing power, 15 min" },
        [249868] = { name = "Triage Tea", kind = "food", slot = "food", value = 1.1, requiredLevel = 25, minutes = 15, effect = "+22 healing power, 15 min" },
        [249869] = { name = "Sunny Tea", kind = "food", slot = "food", value = 1.65, requiredLevel = 35, minutes = 15, effect = "+33 healing power, 15 min" },
        [249870] = { name = "Sage's Tea", kind = "food", slot = "food", value = 2.2, requiredLevel = 45, minutes = 15, effect = "+44 healing power, 15 min" },
        [249871] = { name = "Venomous Smoothie", kind = "food", slot = "food", value = 0.05, requiredLevel = 1, minutes = 15, effect = "+1 Spirit, 15 min" },
        [249872] = { name = "Slimy Smoothie", kind = "food", slot = "food", value = 0.15, requiredLevel = 5, minutes = 15, effect = "+3 Spirit, 15 min" },
        [249873] = { name = "Mrrggl Smrrthle", kind = "food", slot = "food", value = 0.25, requiredLevel = 15, minutes = 15, effect = "+5 Spirit, 15 min" },
        [249874] = { name = "Calcified Smoothie", kind = "food", slot = "food", value = 0.5, requiredLevel = 25, minutes = 15, effect = "+10 Spirit, 15 min" },
        [249875] = { name = "Spicy Smoothie", kind = "food", slot = "food", value = 0.75, requiredLevel = 35, minutes = 15, effect = "+15 Spirit, 15 min" },
        [249876] = { name = "Wicked Smoothie", kind = "food", slot = "food", value = 1, requiredLevel = 45, minutes = 15, effect = "+20 Spirit, 15 min" },
        [250065] = { name = "Savory Stag Sliders", kind = "food", slot = "food", value = 15, requiredLevel = 35, minutes = 15, effect = "+15 Strength, 15 min" },
        [250066] = { name = "Soaring Pamplona", kind = "food", slot = "food", value = 11, requiredLevel = 45, minutes = 15, effect = "+20 Intellect, 15 min" },
        [250067] = { name = "Bat Hachee", kind = "food", slot = "food", value = 11, requiredLevel = 45, minutes = 15, effect = "+20 Intellect, 15 min" },
        [250068] = { name = "Savory Turtle Stew", kind = "food", slot = "food", value = 1, requiredLevel = 45, minutes = 15, effect = "+20 Stamina, 15 min" },
        [250069] = { name = "Flank au Poivre", kind = "food", slot = "food", value = 10, requiredLevel = 45, minutes = 15, effect = "+20 Agility, 15 min" },
        [250070] = { name = "Bear Bruscitti", kind = "food", slot = "food", value = 20, requiredLevel = 45, minutes = 15, effect = "+20 Strength, 15 min" },
        [250071] = { name = "Steaming Stag Steak", kind = "food", slot = "food", value = 20, requiredLevel = 45, minutes = 15, effect = "+20 Strength, 15 min" },
        [250072] = { name = "Swiftstrike Steak", kind = "food", slot = "food", value = 10, requiredLevel = 45, minutes = 15, effect = "+20 Agility, 15 min" },
        [250073] = { name = "Raging Raptor Ribs", kind = "food", slot = "food", value = 5.5, requiredLevel = 25, minutes = 15, effect = "+10 Intellect, 15 min" },
        [250074] = { name = "Bear Brisket", kind = "food", slot = "food", value = 10, requiredLevel = 25, minutes = 15, effect = "+10 Strength, 15 min" },
        [250075] = { name = "Prehistoric Pulled Raptor", kind = "food", slot = "food", value = 11, requiredLevel = 45, minutes = 15, effect = "+20 Intellect, 15 min" },
        [250076] = { name = "Raptor Rouladen", kind = "food", slot = "food", value = 8.25, requiredLevel = 35, minutes = 15, effect = "+15 Intellect, 15 min" },
        [250077] = { name = "Twice-Spiced Raptor Slice", kind = "food", slot = "food", value = 1.65, requiredLevel = 5, minutes = 15, effect = "+3 Intellect, 15 min" },
        [250078] = { name = "Giant Scrambled Eggs", kind = "food", slot = "food", value = 0.5, requiredLevel = 25, minutes = 15, effect = "+10 Stamina, 15 min" },
        [250079] = { name = "Tasty Raptor Bites", kind = "food", slot = "food", value = 0.55, requiredLevel = 1, minutes = 15, effect = "+1 Intellect, 15 min" },
        [250080] = { name = "Breakfast Omelette", kind = "food", slot = "food", value = 0.15, requiredLevel = 5, minutes = 15, effect = "+3 Stamina, 15 min" },
        [250328] = { name = "Elixir of Cunning", kind = "elixir", slot = "agility", value = 26.25, requiredLevel = 55, minutes = 30, effect = "+25 Agility, +25 Intellect, 30 min" },
        [250329] = { name = "Elixir of the Phalanx", kind = "elixir", slot = "maxHealth", value = 7, requiredLevel = 55, minutes = 30, effect = "+400 max health, +500 armor, 30 min" },
        [250334] = { name = "Elixir of Fortitude", kind = "elixir", slot = "maxHealth", value = 1, requiredLevel = 45, minutes = 30, effect = "+200 max health, 30 min" },
        [250335] = { name = "Elixir of Greater Fortitude", kind = "elixir", slot = "maxHealth", value = 2, requiredLevel = 55, minutes = 30, effect = "+400 max health, 30 min" },
        [250337] = { name = "Elixir of the Owl", kind = "elixir", slot = "intellect", value = 29.75, requiredLevel = 55, minutes = 30, effect = "+25 Intellect, +2% crit, 30 min" },
        [250338] = { name = "Elixir of Sages", kind = "elixir", slot = "spirit", value = 17.25, requiredLevel = 55, minutes = 30, effect = "+25 Spirit, +2% crit, 30 min" },
        [250339] = { name = "Minor Mageblood Elixir", kind = "elixir", slot = "manaRegen", value = 0.9, requiredLevel = 5, minutes = 30, effect = "+3 mana per 5 sec, 30 min" },
        [250340] = { name = "Lesser Mageblood Elixir", kind = "elixir", slot = "manaRegen", value = 1.8, requiredLevel = 25, minutes = 30, effect = "+6 mana per 5 sec, 30 min" },
        [250341] = { name = "Greater Mageblood Elixir", kind = "elixir", slot = "manaRegen", value = 6, requiredLevel = 55, minutes = 30, effect = "+20 mana per 5 sec, 30 min" },
        [250342] = { name = "Lesser Arcane Elixir", kind = "elixir", slot = "spellDamage", value = 7.5, requiredLevel = 25, minutes = 30, effect = "+15 spell damage, 30 min" },
        [250344] = { name = "Elixir of Minor Spirit", kind = "elixir", slot = "spirit", value = 0.15, requiredLevel = 5, minutes = 30, effect = "+3 Spirit, 30 min" },
        [250345] = { name = "Elixir of Lesser Spirit", kind = "elixir", slot = "spirit", value = 0.3, requiredLevel = 25, minutes = 30, effect = "+6 Spirit, 30 min" },
        [250346] = { name = "Elixir of Spirit", kind = "elixir", slot = "spirit", value = 0.5, requiredLevel = 45, minutes = 30, effect = "+10 Spirit, 30 min" },
        [250347] = { name = "Elixir of Greater Spirit", kind = "elixir", slot = "spirit", value = 0.9, requiredLevel = 55, minutes = 30, effect = "+18 Spirit, 30 min" },
        [250348] = { name = "Elixir of the Whale", kind = "elixir", slot = "spirit", value = 17.25, requiredLevel = 55, minutes = 30, effect = "+25 Spirit, +2% crit, 30 min" },
        [250349] = { name = "Elixir of Strength", kind = "elixir", slot = "strength", value = 10, requiredLevel = 45, minutes = 30, effect = "+10 Strength, 30 min" },
        [250350] = { name = "Elixir of Ferocity", kind = "elixir", slot = "strength", value = 27, requiredLevel = 55, minutes = 30, effect = "+18 Strength, +18 Agility, 30 min" },
        [250351] = { name = "Elixir of the Grizzly", kind = "elixir", slot = "strength", value = 41, requiredLevel = 55, minutes = 30, effect = "+25 Strength, +2% crit, 30 min" },
        [250353] = { name = "Elixir of Lesser Intellect", kind = "elixir", slot = "intellect", value = 3.3, requiredLevel = 25, minutes = 30, effect = "+6 Intellect, 30 min" },
        [250354] = { name = "Elixir of Intellect", kind = "elixir", slot = "intellect", value = 5.5, requiredLevel = 45, minutes = 30, effect = "+10 Intellect, 30 min" },
        [263509] = { name = "Skywall Souffle", kind = "food", slot = "food", value = 0.05, requiredLevel = 5, minutes = 15, effect = "+1 Stamina, 15 min" },
        [263512] = { name = "Pincer Bites", kind = "food", slot = "food", value = 0.55, requiredLevel = 5, minutes = 15, effect = "+1 Intellect, 15 min" },
        [268912] = { name = "Expiring Crab Cake", kind = "food", slot = "food", value = 0.15, requiredLevel = 5, minutes = 15, effect = "+3 Stamina, 15 min" },
        [268913] = { name = "Expiring Crocolisk Steak", kind = "food", slot = "food", value = 0.15, requiredLevel = 5, minutes = 15, effect = "+3 Stamina, 15 min" },
        [274971] = { name = "Briny Seafood Stew", kind = "food", slot = "food", value = 7, requiredLevel = 25, minutes = 15, effect = "+14 spell damage, 15 min" },
        [274976] = { name = "Plain Ol' Paletusk", kind = "food", slot = "food", value = 10, requiredLevel = 25, minutes = 15, effect = "+10 Strength, 15 min" },
        -- Troll's Blood elixirs, all four ranks the game files list: one slot, as health regen stacks with no other
        -- elixir. Effects and levels from the Wowhead Forever tooltips (2026-11-28); value 0.1 per health per 5 sec.
        [3382] = { name = "Minor Troll's Blood Elixir", kind = "elixir", slot = "healthRegen", value = 0.2, requiredLevel = 1, minutes = 60, effect = "+2 health per 5 sec, 1 hour" },
        [3388] = { name = "Lesser Troll's Blood Elixir", kind = "elixir", slot = "healthRegen", value = 0.6, requiredLevel = 15, minutes = 60, effect = "+6 health per 5 sec, 1 hour" },
        [3826] = { name = "Troll's Blood Elixir", kind = "elixir", slot = "healthRegen", value = 1.2, requiredLevel = 26, minutes = 60, effect = "+12 health per 5 sec, 1 hour" },
        [20004] = { name = "Major Troll's Blood Elixir", kind = "elixir", slot = "healthRegen", value = 2, requiredLevel = 53, minutes = 60, effect = "+20 health per 5 sec, 1 hour" },
    },
}
