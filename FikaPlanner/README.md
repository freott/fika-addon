Last checked: 2026-12-24

# Fika Planner

An addon for WoW Forever. It plans the cheapest way to level your professions and buys and crafts for it, and plans gear, consumables and talents per level band. Fika HUD, in the same zip, holds the reminders for your buffs and your group's, biome items in raids and the consumable bar; Fika QoL holds small changes to the game's own UI; Fika Addon Tweaks holds small changes to other addons; Fika Media holds sounds; Fika Grinder shows a grinding route; Fika holds What's new and what they share, and turns each of them on or off.

Profession routes: Alchemy, Leatherworking, Tailoring, Engineering, Blacksmithing, Cooking and First Aid (1 to 300), and Fishing. Gear plans: Enhancement Shaman, Affliction Warlock, Arcane Mage, Beast Mastery Hunter, Fury Warrior, Subtlety Rogue, Shadow Priest, Feral Druid, Retribution Paladin. Consumables: Shaman, Rogue, Druid, Priest, Warlock, Mage, Hunter, Warrior, Paladin. Talents: every class but Rogue. Other professions show "No path yet", other classes an empty plan.

## What you need

- WoW Forever.
- [Auctionator](https://www.curseforge.com/wow/addons/auctionator) for Auction House searches and prices. Without it the planner works, but the AH buttons say "Needs Auctionator".

## Install

1. Download [Fika.zip](https://github.com/freott/fika-addon/releases/latest/download/Fika.zip). The link always gives the newest version.
2. Close the game.
3. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`. Take every folder of the zip. `Fika`, `FikaPlanner`, `FikaHUD`, `FikaQoL`, `FikaAddonTweaks`, `FikaMedia` and `FikaGrinder` are the addons. `ForeverPlanner`, `ForeverHUD` and `AddonTweaks` are their old names: they bring over your settings from an older version.
4. Start the game. At character select, check that Fika Planner, Fika HUD, Fika QoL, Fika Addon Tweaks, Fika Media, Fika Grinder and Fika are on in the AddOns list. The others need Fika.

## Update

- Delete the old folders that start with `Fika`, and `ForeverPlanner`, `ForeverHUD`, `AddonTweaks` and `EUITweaks`. Then install the new zip the same way, every folder in it, and restart the game. Your settings stay: the game keeps them in its `WTF` folder.
- Or run [update-addon.ps1](https://github.com/freott/fika-addon/releases/latest/download/update-addon.ps1) with the game closed. It does this for you.
- Automatic: run [watch-addon-updates.ps1](https://github.com/freott/fika-addon/releases/latest/download/watch-addon-updates.ps1) once (right-click, Run with PowerShell). From then on each new version installs as soon as it comes out, and a Windows popup says to type /reload (or restart the game when it has new files). It starts with Windows and starts again by itself within a minute when it stops. To turn it off, delete the shortcut "Fika Planner updates" in the startup folder (Win+R, `shell:startup`) and restart Windows. If your addon folders are links (junctions) into a git checkout of this repo, it runs `git pull --ff-only` there instead, only on a clean `main`, and links any new addon folder. Run it from the checkout's `tools` folder.
- Had the old Forever Export addon? Delete its `ForeverExport` folder. `update-addon.ps1` does that too and moves its saved data.

## Get old settings back

`update-addon.ps1` and the automatic updates copy the saved files of the Fika addons once a day, before an update, to `World of Warcraft\_forever_\FikaBackups\<date>`. The last 14 days are kept.

1. Close the game.
2. In `_forever_\WTF\Account\<your account>\SavedVariables`, move the files that start with `Fika`, `Forever` or `AddonTweaks` to another folder.
3. Copy the files from the `SavedVariables` folder of the day you want into it. Start the game.

## Commands

| Command | What it does |
|---|---|
| `/fp` or `/planner` | Opens or closes the window. The minimap button does the same. |
| `/fp minimap` | Hides or shows the minimap button. |
| `/fp macros` | Opens the window on Tools: macro find and replace. |
| `/fp buy` | Opens Quick Buy: pick an item, a price and how many you want. At AH each press of its button or key searches, or buys what is under the price. Set the key in Options > Keybindings > Fika. |
| `/fp perf` | Opens a performance report to copy (Ctrl+C) and paste in the AI chat. |
| `/fp perf reset` | Starts the counts of `/fp perf` again from zero. |
| `/fp rolls` | Lists the last loot rolls in chat, each with its AH price and why it got a gold tag or not, and opens a report to copy and paste in the AI chat. |
| `/fp listings` | At the AH: opens a report of the gear listings seen this visit and how the gear plan scores them, to copy and paste in the AI chat. |
| `/fp ah` | Opens a list of the last messages to AH to copy and paste in the AI chat: what was sent, by which addon, and when AH was ready again. For when AH hangs. |
| `/fp dump` | Opens a layout report of the open window's tab to copy and paste in the AI chat: cut texts and texts out of place. |
| `/fe` | Exports your character as text to paste into an AI chat. |
| `/fe prof`, `/fe gear`, `/fe quests`, `/fe macros` | Exports only that part: professions, gear and talents, quests, or macros. |
| `/fe sort` | Sorts the gear in your bags by required level. |
| `/fe mail <name>` | With a mailbox open: attaches the lowest-level gear in your bags (up to 12 items) for that character. |

## Tabs

Open your bank and mailbox once on each character, so the planner knows what is there.

- **Professions**: your path from your skill (cheapest, balanced or fastest) with its craft time, a shopping list, and one button that buys, trains and crafts. "Make gold" lists recipes by profit. [How it works](../spec/professions.md)
- **Selling**: every craft and catch of your characters, the consumables you no longer need, gray junk and any item you add. First in line at AH, the rest to a vendor, or kept. One button posts or cancels the next one, and so does mouse 4 over the Selling tab; at a vendor one button sells the vendor share and the junk. [How it works](../spec/selling.md)
- **Gear**: what to buy now for each slot, the most upgrade for its cost (Upgrades), and a plan of the best pieces for the levels to come with a shopping list that buys at the AH (Leveling). [How it works](../spec/gear.md)
- **Consumables**: what to carry per level band, with have/need per item and Buy. What you do not need shows up in Selling. [How it works](../spec/consumables.md)
- **Talents**: the talent order for your class, and a glow on the next talent in the game's talent window. [How it works](../spec/talents.md)
- **Cooldowns**: when every craft cooldown on your account is ready next, as a timeline, what is ready now, and your profit per day. [How it works](../spec/cooldowns.md)
- **Characters**: level, gold, professions and craft cooldowns of every character on your account, and "Find an item". [How it works](../spec/characters.md)
- **People**: players you want to remember, like a crafter with a rare recipe or a mage with portals: name, tags, a note and whether they are online (guild, friends, group, a Check button, or when you last saw them). Add with the Add button, or right-click a name and pick "Save to People". The list is shared with your guild and Battle.net friends who have the planner. [How it works](../spec/people.md)
- **Tools**: export, bag sort, gear mail and macro find and replace. [How it works](../spec/window.md)

The character picker left of the tabs plans for another of your characters or a class without one. [Window](../spec/window.md), [Auction House](../spec/auction.md).

"Scale" in the title bar sets the window size. Settings: the menu button at the top left.

## Fika HUD: your buffs, group buffs, biome items and consumable bar

Icons above your action bars for buffs you are missing and carry an item for, also in a fight. Click one to use it. In a fight, icons for the buffs and debuffs your group should keep up (pick them first). In a raid, a small bar with the next boss and the items in your bags that are better on it. It turns gold for a slaying potion. Also a bar with your best food, drink, potions and bandage, and a key for your mana gem or mana potion (Options > Keybindings > Fika). Settings: the Fika window (`/fika`). [How it works](../spec/fika-hud.md)

## Fika QoL

Small changes to the game's own UI, each with its own check box: hides the Raid Manager panel and the "You have unspent Talent points" bubble. Settings: the Fika window (`/fika`). [How it works](../spec/fika-qol.md)

## Fika Addon Tweaks

Small changes to other addons: EllesmereUI's Quickdraw gets menus that fill themselves from your bags (and, for a paladin, with your Auras and Blessings) and hides empty items. RestedXP's guide marks quests that lead nowhere, "Side quest" or "Chain end", with XP, items and an Abandon button on hover (needs the Storylines addon). Settings: the Fika window (`/fika`). [How it works](../spec/fika-addon-tweaks.md)

## Fika Media

Sounds for every addon with a sound menu that reads LibSharedMedia, like EllesmereUI: "Jedi" and other short sounds, and spoken callouts ("Kick", "Move", "Soak"). Off in the Fika window (`/fika`) if you do not want them. [How it works](../spec/fika-media.md)

## Fika Grinder

A grinding route for levels 1 to 35, one for Undead of any class and one for a Tauren warrior, one step at a time: where to go, which mobs, how much XP is left, and an arrow to the camp. Want another place, or the camp is full? Pick one of the other camps for your level, and rank them with up to 5 votes up or down each, in the list or on the world map. It also shows the quests of your class (Undead Paladin and Tauren Warrior so far): required ones teach a spell, optional ones give gear, with what you must do first. The world map shows the camps with their levels. It measures your XP per hour at each camp, with Pause and Reset, and keeps it on the page Measured. It is off until you turn it on for a character: the Fika window (`/fika`), Fika Grinder, Route. The routes: [Undead](../../guides/grinding-undead.md), [Tauren warrior](../../guides/grinding-tauren-warrior.md), [how it works](../spec/fika-grinder.md)

## Fika

What's new in all our addons: a popup at login after an update, and the menu button at the top left of the planner. The menu (also `/fika`, or Open Fika in Options > AddOns > Fika) has every setting of the Fika addons and turns each addon on or off (after a reload). The others need it on. [How it works](../spec/fika.md)

## Font

The window uses Noto Sans Regular and SemiBold (`Fika/media/notosans.ttf`, `Fika/media/notosanssb.ttf`) by the Noto Project Authors, under the SIL Open Font License 1.1 (`Fika/media/OFL-NotoSans.txt`). Other client languages than the Latin ones use the game's own font.

## Sources

- Plan data: the guide and class pages, turned into `Data/*.lua` by `tools/addon-data.py`: [spec/data.md](../spec/data.md).
- Auction House searches and prices use Auctionator's public API (`Auctionator.API.v1.MultiSearchAdvanced`, `GetAuctionPriceByItemID`, `GetAuctionAgeByItemID`, `GetVendorPriceByItemID`, `RegisterForDBUpdate`), read in its source on 2026-11-20 and 2026-11-22. Buying uses the game's own calls (`C_AuctionHouse.StartCommoditiesPurchase`, `ConfirmCommoditiesPurchase`, `SendSellSearchQuery`, `PlaceBid`), checked in the 1.60.1 UI source (Blizzard_AuctionHouseBuyDialog) on 2026-11-22. Selling uses `C_AuctionHouse.SendSearchQuery` and `AuctionHouseFrame:SetPostItem`, checked in the 1.60.1 UI source on 2026-11-20. Auctionator has no public API to fill its Selling tab, or to delete a saved shopping list: delete old "Planner: ..." lists by hand in Auctionator.
- The profession window (`TRADE_SKILL_SHOW`, `ProfessionsFrame`, `C_TradeSkillUI.GetBaseProfessionInfo`, `C_TradeSkillUI.OpenRecipe`, `CreateMultipleInputBox`) was checked in the 1.60.1 UI source (Blizzard_Professions with its Forever files) on 2026-11-20.
