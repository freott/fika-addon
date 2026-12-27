# Fika

Addons for WoW Forever: Fika Planner (`/fp`), Fika HUD, Fika QoL, Fika Addon Tweaks and Fika. The others need Fika. What they do and all commands: [FikaPlanner/README.md](FikaPlanner/README.md).

## Install

1. Download **[Fika.zip](https://github.com/freott/fika-addon/releases/latest/download/Fika.zip)**. The link always gives the newest version.
2. Close the game.
3. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`. Take every folder of the zip. `Fika`, `FikaPlanner`, `FikaHUD`, `FikaQoL` and `FikaAddonTweaks` are the addons. `ForeverPlanner`, `ForeverHUD` and `AddonTweaks` are their old names: they bring over your settings from an older version.
4. Start the game.

[Auctionator](https://www.curseforge.com/wow/addons/auctionator) is needed for the Auction House buttons.

## Updates

By hand: delete those folders and install the new zip from the same link.

Automatic:

1. Download [watch-addon-updates.ps1](https://github.com/freott/fika-addon/releases/latest/download/watch-addon-updates.ps1) into a folder you keep, like `Documents\Fika`.
2. Right-click it, then **Run with PowerShell**. If it asks about the execution policy, type `Y`. If your game is not in `C:\Program Files (x86)\World of Warcraft`, it asks for your `AddOns` folder.

From then on each new version installs by itself, also after a restart, and a Windows popup says to type /reload.

To stop it, delete `Fika Planner updates` in the Windows startup folder (`shell:startup`).

Changes per version: [Releases](https://github.com/freott/fika-addon/releases).
