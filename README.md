# Fika Planner

Addons for WoW Forever: Fika Planner (`/fp`), Fika HUD, Fika Tweaks and Fika. What they do and all commands: [ForeverPlanner/README.md](ForeverPlanner/README.md).

## Install

1. Download **[ForeverPlanner.zip](https://github.com/freott/fika-planner/releases/latest/download/ForeverPlanner.zip)**. The link always gives the newest version.
2. Close the game.
3. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`. You now have the folders `ForeverPlanner`, `ForeverHUD`, `AddonTweaks` and `Fika` there.
4. Start the game.

[Auctionator](https://www.curseforge.com/wow/addons/auctionator) is needed for the Auction House buttons.

## Updates

By hand: delete the four folders and install the new zip from the same link.

Automatic:

1. Download [watch-addon-updates.ps1](https://github.com/freott/fika-planner/releases/latest/download/watch-addon-updates.ps1) into a folder you keep, like `Documents\Fika`.
2. Right-click it, then **Run with PowerShell**.

From then on each new version installs by itself, also after a restart, and a Windows popup says to type /reload. Game not in `C:\Program Files (x86)\World of Warcraft`? Run it from PowerShell in that folder instead:

```
powershell -ExecutionPolicy Bypass -File watch-addon-updates.ps1 -AddOnsPath "D:\Games\World of Warcraft\_forever_\Interface\AddOns"
```

To stop it, delete `Fika Planner updates` in the Windows startup folder (`shell:startup`).

Changes per version: [Releases](https://github.com/freott/fika-planner/releases).
