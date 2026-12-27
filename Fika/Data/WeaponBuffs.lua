-- Every sharpening stone, weightstone, oil and rogue poison, by item id. Fika HUD's buff reminder and Fika Addon Tweaks'
-- Weapon buffs topic read it. value: what it is worth, on the scale of Fika HUD's Data/Reminder.lua.
-- weaponMask: the weapon subclasses the stone or poison fits, one bit per subclass id.
-- Rogue poisons, every rank: item, enchant, charges, length and weapon mask from the game files of build
-- 1.60.1.70959 (wago.tools ItemXItemEffect, ItemEffect, SpellEffect, SpellItemEnchantment, SpellEquippedItems,
-- read 2026-11-21), required level from the bindonforever items index of that build. value: the required level, so
-- the highest rank wins. charges 0: the poison has none and lasts its 30 minutes. Instant, Deadly, Crippling,
-- Mind-numbing and Wound are an imbue (spell effect 360) and sit beside a stone; Occult, Sebacious, Numbing and
-- Atrophic are a temporary enchant (effect 54), the stone's own place: replacesStone. No poison fits a thrown weapon.
local _, fika = ...
fika.weaponBuffs = {
    -- Stones: value counts the weapon damage, the Elemental stone's 2% crit more.
    [2862] = { name = "Rough Sharpening Stone", kind = "stone", value = 2, requiredLevel = 1, weaponMask = 33219, effect = "+2 weapon damage, 30 min" },
    [2863] = { name = "Coarse Sharpening Stone", kind = "stone", value = 3, requiredLevel = 5, weaponMask = 33219, effect = "+3 weapon damage, 30 min" },
    [2871] = { name = "Heavy Sharpening Stone", kind = "stone", value = 4, requiredLevel = 15, weaponMask = 33219, effect = "+4 weapon damage, 30 min" },
    [3239] = { name = "Rough Weightstone", kind = "stone", value = 2, requiredLevel = 1, weaponMask = 9264, effect = "+2 weapon damage, 30 min" },
    [3240] = { name = "Coarse Weightstone", kind = "stone", value = 3, requiredLevel = 5, weaponMask = 9264, effect = "+3 weapon damage, 30 min" },
    [3241] = { name = "Heavy Weightstone", kind = "stone", value = 4, requiredLevel = 15, weaponMask = 9264, effect = "+4 weapon damage, 30 min" },
    [7964] = { name = "Solid Sharpening Stone", kind = "stone", value = 6, requiredLevel = 25, weaponMask = 33219, effect = "+6 weapon damage, 30 min" },
    [7965] = { name = "Solid Weightstone", kind = "stone", value = 6, requiredLevel = 25, weaponMask = 9264, effect = "+6 weapon damage, 30 min" },
    [12404] = { name = "Dense Sharpening Stone", kind = "stone", value = 8, requiredLevel = 35, weaponMask = 33219, effect = "+8 weapon damage, 30 min" },
    [12643] = { name = "Dense Weightstone", kind = "stone", value = 8, requiredLevel = 35, weaponMask = 9264, effect = "+8 weapon damage, 30 min" },
    [18262] = { name = "Elemental Sharpening Stone", kind = "stone", value = 16, requiredLevel = 50, weaponMask = 42483, effect = "+2% crit, 30 min" },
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
    -- Rogue poisons.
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
}
