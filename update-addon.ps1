# Downloads the latest Fika Planner release (Fika Planner, Fika HUD, Fika Addon Tweaks and Fika) and installs it into the WoW Forever AddOns folder.
# Removes the old Forever Export and EUI Tweaks addons and, once, moves their saved data to Fika Planner and Fika HUD.
# Also replaces itself and watch-addon-updates.ps1 with the scripts from the latest release, so they never need a manual download.
# Run it by hand with the game closed. watch-addon-updates.ps1 runs it with the game open: new files load on /reload.
# Usage: powershell -ExecutionPolicy Bypass -File update-addon.ps1 [-AddOnsPath "D:\Games\World of Warcraft\_forever_\Interface\AddOns"]
param(
	[string]$AddOnsPath = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns"
)
$ErrorActionPreference = "Stop"
# Without this Windows PowerShell garbles any non-ASCII text in the release notes.
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
# Some Windows PowerShell 5.1 setups offer only TLS 1.0, which GitHub refuses.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

if (-not (Test-Path $AddOnsPath)) {
	Write-Host "AddOns folder not found: $AddOnsPath"
	Write-Host "Run again with -AddOnsPath and your real folder."
	exit 1
}

$downloadFolder = Join-Path $env:TEMP "ForeverPlannerUpdate"
Remove-Item $downloadFolder -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $downloadFolder | Out-Null

$addons = @(
	@{ Folder = "ForeverPlanner"; Name = "Fika Planner" },
	@{ Folder = "ForeverHUD"; Name = "Fika HUD" },
	@{ Folder = "AddonTweaks"; Name = "Fika Addon Tweaks" },
	@{ Folder = "Fika"; Name = "Fika" }
)
function Get-AddonVersion($folder) {
	$tocFile = Join-Path $AddOnsPath "$folder\$folder.toc"
	if (-not (Test-Path $tocFile)) { return $null }
	$match = Select-String -Path $tocFile -Pattern "^## Version: (.+)$"
	if ($match) { return $match.Matches[0].Groups[1].Value.Trim() }
	return $null
}
# A developer can link an addon folder to a git checkout (junction or symlink). Such a folder is never
# removed or written to: Windows PowerShell 5.1's Remove-Item -Recurse follows the link and deletes
# the checkout's files, and unzipping into it would overwrite them.
function Test-IsLinkedFolder($path) {
	$item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
	return [bool]($item -and ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint))
}
function Remove-AddonFolder($folder) {
	$path = Join-Path $AddOnsPath $folder
	if (-not (Test-Path -LiteralPath $path)) { return }
	if (Test-IsLinkedFolder $path) { return }
	Remove-Item -LiteralPath $path -Recurse -Force
}
foreach ($addon in $addons) {
	$addon.OldVersion = Get-AddonVersion $addon.Folder
	$addon.IsLinked = Test-IsLinkedFolder (Join-Path $AddOnsPath $addon.Folder)
}

Write-Host ""
Write-Host "  Downloading the latest release..." -ForegroundColor DarkGray
# The public mirror of the releases, so no GitHub login is needed. The ProgressPreference makes the download fast.
$ProgressPreference = "SilentlyContinue"
foreach ($fileName in "ForeverPlanner.zip", "update-addon.ps1", "watch-addon-updates.ps1") {
	Invoke-WebRequest -UseBasicParsing "https://github.com/freott/fika-addon/releases/latest/download/$fileName" -OutFile (Join-Path $downloadFolder $fileName)
}
$zipFile = Get-Item (Join-Path $downloadFolder "ForeverPlanner.zip")

$unzipFolder = Join-Path $downloadFolder "unzipped"
Expand-Archive -Path $zipFile.FullName -DestinationPath $unzipFolder -Force
Remove-AddonFolder "ForeverExport"
Remove-AddonFolder "EUITweaks"
foreach ($addon in $addons) {
	if ($addon.IsLinked) { continue }
	Remove-AddonFolder $addon.Folder
	$newFolder = Join-Path $unzipFolder $addon.Folder
	if (Test-Path -LiteralPath $newFolder) { Copy-Item -LiteralPath $newFolder -Destination $AddOnsPath -Recurse -Force }
}

# Saved data is stored per addon name. Copying ForeverExport.lua to ForeverPlanner.lua lets the addon
# load the old data on its first start and move it over. Only when the new addon has no data yet.
# EUI Tweaks is now Fika HUD (its Quickdraw parts, saved in Quickdraw's own data, are in Fika Addon Tweaks).
$renamedAddons = @(
	@{ Old = "ForeverExport"; New = "ForeverPlanner" },
	@{ Old = "EUITweaks"; New = "ForeverHUD" }
)
$accountsPath = Join-Path $AddOnsPath "..\..\WTF\Account"
if (Test-Path $accountsPath) {
	foreach ($savedVariablesPath in Get-ChildItem $accountsPath -Directory | ForEach-Object { Join-Path $_.FullName "SavedVariables" }) {
		foreach ($renamed in $renamedAddons) {
			$oldDataFile = Join-Path $savedVariablesPath "$($renamed.Old).lua"
			$newDataFile = Join-Path $savedVariablesPath "$($renamed.New).lua"
			if ((Test-Path $oldDataFile) -and -not (Test-Path $newDataFile)) {
				Copy-Item $oldDataFile $newDataFile
				Write-Host "  Moved the $($renamed.Old) data to $($renamed.New) in $savedVariablesPath." -ForegroundColor DarkGray
			}
		}
	}
}
$line = "  " + ("-" * 52)
Write-Host ""
Write-Host "  WoW Forever addons" -ForegroundColor Cyan
Write-Host $line -ForegroundColor DarkGray
foreach ($addon in $addons) {
	$newVersion = Get-AddonVersion $addon.Folder
	Write-Host ("  {0,-17}" -f $addon.Name) -NoNewline
	if ($addon.IsLinked) {
		Write-Host "linked folder, not touched" -ForegroundColor Yellow
	} elseif (-not $newVersion) {
		Write-Host "not in this release" -ForegroundColor Red
	} elseif (-not $addon.OldVersion) {
		Write-Host ("{0,-8}    {1,-8}" -f "", $newVersion) -NoNewline -ForegroundColor White
		Write-Host "  NEW" -ForegroundColor Yellow
	} elseif ($addon.OldVersion -ne $newVersion) {
		Write-Host ("{0,-8}" -f $addon.OldVersion) -NoNewline -ForegroundColor DarkGray
		Write-Host " -> " -NoNewline -ForegroundColor DarkGray
		Write-Host ("{0,-8}" -f $newVersion) -NoNewline -ForegroundColor Green
		Write-Host "  UPDATED" -ForegroundColor Green
	} else {
		Write-Host ("{0,-8}    {1,-8}" -f "", $newVersion) -NoNewline -ForegroundColor Gray
		Write-Host "  no change" -ForegroundColor DarkGray
	}
}
Write-Host $line -ForegroundColor DarkGray

# The notes of every release after the Fika Planner you had, oldest first.
$oldPlannerVersion = $addons[0].OldVersion
# Notes are a bonus: a failed fetch (GitHub's hourly limit) must not stop the script before it updates itself below.
$releases = try { Invoke-RestMethod "https://api.github.com/repos/freott/fika-addon/releases?per_page=50" } catch { @() }
$newReleases = foreach ($release in $releases) {
	if ($release.tag_name -match "^forever-planner-(\d+\.\d+\.\d+)$") {
		$releaseVersion = [version]$Matches[1]
		$isNewer = (-not $oldPlannerVersion) -or ($releaseVersion -gt [version]$oldPlannerVersion)
		if ($isNewer) { [pscustomobject]@{ Version = $releaseVersion; Body = $release.body } }
	}
}
$newReleases = @($newReleases | Sort-Object Version)
if (-not $oldPlannerVersion) { $newReleases = @($newReleases | Select-Object -Last 1) }
foreach ($release in $newReleases) {
	if (-not $release.Body) { continue }
	Write-Host ""
	Write-Host ("  What's new in " + $release.Version) -ForegroundColor Cyan
	foreach ($noteLine in ($release.Body -split "`n")) {
		if ($noteLine.Trim()) { Write-Host ("    " + $noteLine.TrimEnd()) }
	}
}

Write-Host ""
Write-Host "  Done. Start the game." -ForegroundColor Green
Write-Host ""

# PowerShell has read this whole file already, so it can replace itself; the new copy runs next time.
# A running watcher has read its file too. Not inside a git checkout: there git owns the files.
$isInCheckout = Test-Path (Join-Path $PSScriptRoot "..\.git")
foreach ($scriptName in "update-addon.ps1", "watch-addon-updates.ps1") {
	$newScript = Join-Path $downloadFolder $scriptName
	$currentScript = Join-Path $PSScriptRoot $scriptName
	if ($isInCheckout -or -not (Test-Path $newScript)) { continue }
	if ((Test-Path $currentScript) -and (Get-FileHash $newScript).Hash -eq (Get-FileHash $currentScript).Hash) { continue }
	Copy-Item $newScript $currentScript -Force
	Write-Host "  $scriptName was updated too. The new one runs next time." -ForegroundColor DarkGray
	Write-Host ""
}
