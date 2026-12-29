# Installs each new Fika Planner release as soon as CI publishes it, then shows a Windows popup: /reload, or
# restart the game when the addon got new files (a /reload does not load files the game has not seen yet).
# CI posts each new version to the ntfy.sh topic below; this script keeps a connection open to it, so nothing polls.
# Run it once: it adds itself to the Windows startup folder, starts in the background, and runs at every logon.
# The listening itself runs from a scheduled task that starts it again within a minute when it stops.
# It runs update-addon.ps1 from its own folder, and downloads it there when missing.
# A developer whose Fika folder is a link (junction) into a git checkout gets a git pull there instead:
# update-addon.ps1 never touches linked folders. See Update-LinkedCheckout.
# Usage: powershell -ExecutionPolicy Bypass -File watch-addon-updates.ps1 [-AddOnsPath "D:\Games\World of Warcraft\_forever_\Interface\AddOns"]
param(
	[string]$AddOnsPath = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns",
	[switch]$Listen,
	# The scheduled task passes this. Without it, -Listen (the startup shortcut) only starts that task.
	[switch]$FromTask
)
$ErrorActionPreference = "Stop"
# Some Windows PowerShell 5.1 setups offer only TLS 1.0, which GitHub refuses.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# Same topic as in freott/fika-addon's .github/workflows/release.yml. The topic name is the only key: a stranger who posts to it only starts
# an update from GitHub, since the message text is never used.
$topic = "forever-planner-2ebf8f14cb52120b"
$updateScript = Join-Path $PSScriptRoot "update-addon.ps1"
$logFile = Join-Path $env:TEMP "ForeverPlannerWatch.log"
$taskName = "Fika Planner updates"
$shortcutPath = Join-Path ([Environment]::GetFolderPath("Startup")) "Fika Planner updates.lnk"
# The name before the addons were renamed to Fika.
$oldShortcutPath = Join-Path ([Environment]::GetFolderPath("Startup")) "Forever Planner updates.lnk"

if (-not $Listen) {
	# Run with PowerShell (right-click) closes the window at the end, so ask here instead of telling to run again.
	while (-not (Test-Path $AddOnsPath)) {
		Write-Host "AddOns folder not found: $AddOnsPath"
		$AddOnsPath = (Read-Host "Paste your World of Warcraft\_forever_\Interface\AddOns folder").Trim('" ')
	}
	# A watcher started before this run holds the lock below and still runs the old script: stop it.
	Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
		Where-Object { $_.CommandLine -like "*watch-addon-updates.ps1*-Listen*" } |
		ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
	$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcutPath)
	$shortcut.TargetPath = "powershell.exe"
	$shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -AddOnsPath `"$AddOnsPath`" -Listen"
	$shortcut.WindowStyle = 7
	$shortcut.Save()
	Start-Process $shortcutPath
	Write-Host ""
	Write-Host "  Fika Planner updates now install as soon as they come out." -ForegroundColor Green
	Write-Host "  It starts with Windows. To stop it, delete this shortcut and restart Windows:" -ForegroundColor DarkGray
	Write-Host "  $shortcutPath" -ForegroundColor DarkGray
	Write-Host ""
	Read-Host "  Press Enter to close"
	exit 0
}

trap { Add-Content $logFile "$(Get-Date) Watcher stopped: $_"; break }

# Fires every minute and does nothing while the watcher runs. Without these settings Windows ends a task after 3 days
# and skips it on battery. conhost --headless: a hidden PowerShell window still flashes over a game when it starts.
function Start-WatcherTask {
	$action = New-ScheduledTaskAction -Execute "conhost.exe" `
		-Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -AddOnsPath `"$AddOnsPath`" -Listen -FromTask"
	$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 1)
	$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
	# -Force replaces the task of an older version of this script or of another folder.
	Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
	Start-ScheduledTask -TaskName $taskName
}

if (-not $FromTask) {
	if (Test-Path $oldShortcutPath) {
		if (Test-Path $shortcutPath) { Remove-Item $oldShortcutPath } else { Move-Item $oldShortcutPath $shortcutPath }
	}
	# A PC that does not allow the task still gets a watcher, only without the restart.
	try { Start-WatcherTask; exit 0 } catch { Add-Content $logFile "$(Get-Date) No restart task: $_" }
} elseif (-not (Test-Path $shortcutPath)) {
	# Deleting the shortcut is how the player turns the updates off.
	Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
	exit 0
}

# One watcher at a time, also when the script is run twice.
$mutex = New-Object System.Threading.Mutex($false, "ForeverPlannerWatch")
if (-not $mutex.WaitOne(0)) { exit 0 }

function Get-TocInfo($folder) {
	$tocFile = Join-Path $AddOnsPath "$folder\$folder.toc"
	if (-not (Test-Path $tocFile)) { return @{ Version = $null; Files = "" } }
	$lines = Get-Content $tocFile
	$version = ($lines | Where-Object { $_ -match "^## Version: " } | Select-Object -First 1) -replace "^## Version: ", ""
	$files = ($lines | Where-Object { $_.Trim() -and -not $_.StartsWith("#") } | ForEach-Object { $_.Trim() }) -join "|"
	return @{ Version = $version.Trim(); Files = $files }
}

function Show-Popup($title, $lines) {
	[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
	[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
	$texts = (@($title) + $lines | ForEach-Object { "<text>" + [Security.SecurityElement]::Escape($_) + "</text>" }) -join ""
	$xml = New-Object Windows.Data.Xml.Dom.XmlDocument
	$xml.LoadXml("<toast><visual><binding template=`"ToastGeneric`">$texts</binding></visual><audio silent=`"true`"/></toast>")
	# ::new, not New-Object: New-Object unrolls the XML document into constructor arguments.
	$toast = [Windows.UI.Notifications.ToastNotification]::new($xml)
	# Windows PowerShell's own app id: a script has no app id of its own to show a popup with.
	$powershellAppId = "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe"
	[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($powershellAppId).Show($toast)
	# Our own sound, with the popup's muted: Do not disturb mutes popup sounds while a game runs, even priority ones.
	# MediaPlayer, not SoundPlayer: only MediaPlayer has a volume. It plays in the background, so wait for it to end.
	Add-Type -AssemblyName PresentationCore
	$player = New-Object System.Windows.Media.MediaPlayer
	$player.Volume = 0.3
	$player.Open([Uri]"$env:WINDIR\Media\Windows Proximity Notification.wav")
	$player.Play()
	Start-Sleep -Seconds 3
	$player.Close()
}

# Our addons in a folder: Fika itself, and every addon whose .toc has "## Group: Fika".
function Get-FikaAddonFolders($parent) {
	Get-ChildItem $parent -Directory | Where-Object {
		$tocFile = Join-Path $_.FullName "$($_.Name).toc"
		(Test-Path $tocFile) -and (Select-String -Path $tocFile -Pattern "^## (Group|Title): Fika\s*$" -Quiet)
	} | ForEach-Object { $_.Name }
}

# The git checkout the Fika folder links to (<checkout>\addon\Fika), else $null.
function Get-LinkedCheckout {
	$item = Get-Item -LiteralPath (Join-Path $AddOnsPath "Fika") -Force -ErrorAction SilentlyContinue
	if (-not ($item -and ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint))) { return $null }
	$target = @($item.Target)[0]
	if (-not $target) { return $null }
	$checkout = Split-Path (Split-Path $target -Parent) -Parent
	if (Test-Path (Join-Path $checkout ".git")) { return $checkout }
	return $null
}

# Runs a program hidden, adds its output to the log and returns its exit code. After 10 minutes it is ended: a download
# that hangs would otherwise keep the watcher waiting forever, and the task only restarts a watcher that stopped.
function Invoke-WithTimeLimit($program, $arguments) {
	# Start-Process overwrites its output files, so they go to their own files and are added to the log after.
	$process = Start-Process $program -PassThru -WindowStyle Hidden -RedirectStandardOutput "$logFile.update" -RedirectStandardError "$logFile.update-errors" -ArgumentList $arguments
	# Windows PowerShell only knows the exit code later when the handle was read while the process ran.
	$null = $process.Handle
	$hasEnded = $process.WaitForExit(600000)
	if (-not $hasEnded) { taskkill.exe /PID $process.Id /T /F | Out-Null }
	Get-Content "$logFile.update", "$logFile.update-errors" -ErrorAction SilentlyContinue | Add-Content $logFile
	if (-not $hasEnded) { throw "$program did not finish in 10 minutes." }
	return $process.ExitCode
}

# Linked folders: a fast-forward git pull of main, only on a clean main, so work in progress is never touched. An
# addon folder in the checkout with no link in AddOns yet gets one. Anything skipped goes to the log.
function Update-LinkedCheckout($checkout) {
	$env:GIT_TERMINAL_PROMPT = "0"
	$branch = git -C $checkout rev-parse --abbrev-ref HEAD
	if ($branch -ne "main") { Add-Content $logFile "$(Get-Date) Not pulled: $checkout is on $branch, not main."; return }
	if (git -C $checkout status --porcelain --untracked-files=no) {
		Add-Content $logFile "$(Get-Date) Not pulled: $checkout has changes that are not committed."
		return
	}
	$exitCode = Invoke-WithTimeLimit "git.exe" "-C `"$checkout`" pull --ff-only -q"
	if ($exitCode -ne 0) { Add-Content $logFile "$(Get-Date) git pull failed."; return }
	foreach ($folder in Get-FikaAddonFolders (Join-Path $checkout "addon")) {
		$source = Join-Path $checkout "addon\$folder"
		$link = Join-Path $AddOnsPath $folder
		if (-not (Test-Path -LiteralPath $link)) {
			New-Item -ItemType Junction -Path $link -Target $source | Out-Null
			Add-Content $logFile "$(Get-Date) Linked $link to $source."
		}
	}
}

function Install-Update {
	$before = @{}
	foreach ($folder in Get-FikaAddonFolders $AddOnsPath) { $before[$folder] = Get-TocInfo $folder }
	$checkout = Get-LinkedCheckout
	if (-not (Test-Path $updateScript)) {
		Invoke-WebRequest -UseBasicParsing "https://github.com/freott/fika-addon/releases/latest/download/update-addon.ps1" -OutFile $updateScript -TimeoutSec 60
	}
	# With linked folders update-addon.ps1 only makes the daily backup of the saved data, and git updates the addons.
	$backupOnly = if ($checkout) { " -BackupOnly" } else { "" }
	# A child process: update-addon.ps1 ends with exit, and its errors must not stop the watcher.
	$exitCode = Invoke-WithTimeLimit "powershell.exe" "-NoProfile -ExecutionPolicy Bypass -File `"$updateScript`" -AddOnsPath `"$AddOnsPath`"$backupOnly"
	if ($checkout -and $exitCode -ne 0) { Add-Content $logFile "$(Get-Date) Not pulled: the backup of the saved data failed." }
	elseif ($checkout) { Update-LinkedCheckout $checkout }
	$after = @{}
	foreach ($folder in Get-FikaAddonFolders $AddOnsPath) { $after[$folder] = Get-TocInfo $folder }
	# Fika Planner's folder was called ForeverPlanner before.
	$plannerFolder = if ($after.ContainsKey("FikaPlanner")) { "FikaPlanner" } else { "ForeverPlanner" }
	$newVersion = $after[$plannerFolder].Version
	if (-not $newVersion -or $newVersion -eq $before[$plannerFolder].Version) { return }

	$hasNewFiles = @($after.Keys | Where-Object { $after[$_].Files -ne $before[$_].Files }).Count -gt 0
	$action = if ($hasNewFiles) { "Restart the game: new files" } else { "Type /reload" }
	# The release notes: one "- <note> (<name>)" line per change.
	# A failed fetch (GitHub's hourly limit) only leaves the notes out: the popup must still come.
	$release = try { Invoke-RestMethod "https://api.github.com/repos/freott/fika-addon/releases/tags/forever-planner-$newVersion" -TimeoutSec 60 } catch { $null }
	$notes = @($release.body -split "`n" | Where-Object { $_ -match "^- " } | ForEach-Object { ($_ -replace "^- ", "").Trim() })
	$shownNotes = @($notes | Select-Object -First 2)
	if ($notes.Count -gt 2) { $shownNotes[1] = $shownNotes[1] + " and $($notes.Count - 2) more" }
	Show-Popup "Fika Planner $newVersion" (@($action) + $shownNotes)
}

# The log now only grows, so keep its last 500 lines.
if ((Test-Path $logFile) -and @(Get-Content $logFile).Count -gt 1000) { Set-Content $logFile (Get-Content $logFile -Tail 500) }
Add-Content $logFile "$(Get-Date) Watcher started."
# Catches a release that came out while the PC was off.
try { Install-Update } catch { Add-Content $logFile "$(Get-Date) $_" }

Add-Type -AssemblyName System.Net.Http
$client = New-Object System.Net.Http.HttpClient
$client.Timeout = [System.Threading.Timeout]::InfiniteTimeSpan
$since = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
while ($true) {
	try {
		# since= also returns the messages posted while the connection was down, like after sleep.
		$connection = $client.GetStreamAsync("https://ntfy.sh/$topic/json?since=$since")
		# The client has no timeout of its own, so a connection that hangs after sleep would wait forever.
		if (-not $connection.Wait(60000)) { throw "No answer from ntfy.sh for a minute." }
		$reader = New-Object System.IO.StreamReader $connection.Result
		while ($true) {
			# ntfy sends a keepalive every 45 s. Silence for 2 minutes means a dead connection.
			$readLine = $reader.ReadLineAsync()
			if (-not $readLine.Wait(120000) -or $null -eq $readLine.Result) { break }
			$ntfyEvent = $readLine.Result | ConvertFrom-Json
			$since = $ntfyEvent.time
			if ($ntfyEvent.event -eq "message") {
				try { Install-Update } catch { Add-Content $logFile "$(Get-Date) $_" }
			}
		}
	} catch {
		Add-Content $logFile "$(Get-Date) $_"
	} finally {
		# Windows PowerShell allows 2 connections to a site: two that are left open block every new one.
		$client.CancelPendingRequests()
		if ($reader) { $reader.Dispose(); $reader = $null }
	}
	Start-Sleep -Seconds 30
}
