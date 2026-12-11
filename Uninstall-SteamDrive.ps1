<#
.SYNOPSIS
    Removes the SteamDrive USB launcher installation for the current Windows user.

.DESCRIPTION
    Removes SteamDrive startup watcher shortcuts and matching watcher processes.
    Optionally removes SteamDrive launcher folders from connected USB disks and
    the current user's local SteamDrive cache and logs.

    Steam, installed games, unrelated USB files, and unrelated startup entries
    are never intentionally modified.

.NOTES
    SteamDrive Uninstaller
    Requires Windows PowerShell 5.1 or newer.
    Run as the same Windows user that installed SteamDrive.
#>

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$AppFolder = 'SteamUSBLauncher'
$MarkerFile = 'device.json'
$AppScript = 'SteamUSBLauncher.ps1'
$Startup = [Environment]::GetFolderPath('Startup')
$LocalState = Join-Path $env:LOCALAPPDATA 'SteamDrive'

function Write-Section([string]$Text) {
    Write-Host ''
    Write-Host $Text -ForegroundColor Cyan
    Write-Host ('-' * $Text.Length) -ForegroundColor DarkGray
}

function Get-SteamDriveStartupEntries {
    if (!(Test-Path -LiteralPath $Startup)) { return @() }
    $entries = New-Object 'System.Collections.Generic.List[object]'
    $shell = $null
    try {
        $shell = New-Object -ComObject WScript.Shell
        foreach ($file in (Get-ChildItem -LiteralPath $Startup -Filter 'SteamDrive-*.lnk' -File -ErrorAction SilentlyContinue)) {
            try {
                $shortcut = $shell.CreateShortcut($file.FullName)
                if ($shortcut.Description -ne 'SteamDrive USB insertion watcher' -or $shortcut.TargetPath -notmatch '(?i)\\powershell\.exe$') { continue }
                $deviceId = $null; $watcherPath = $null; $encodedCommand = $null
                $arguments = [string]$shortcut.Arguments
                if ($arguments -match '(?i)-File\s+"([^"]+\.ps1)"') {
                    $watcherPath = $Matches[1]
                    $expectedRoot = [IO.Path]::GetFullPath((Join-Path $LocalState 'Watchers')) + [IO.Path]::DirectorySeparatorChar
                    $fullPath = [IO.Path]::GetFullPath($watcherPath)
                    if (!$fullPath.StartsWith($expectedRoot, [StringComparison]::OrdinalIgnoreCase)) { continue }
                    if ([IO.Path]::GetFileName($fullPath) -match '(?i)^SteamDrive-([0-9a-f-]{36})\.ps1$') { $deviceId = $Matches[1] }
                }
                elseif ($arguments -match '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)') {
                    $encodedCommand = $Matches[1]
                    try {
                        $command = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encodedCommand))
                        if ($command -match ([regex]::Escape('$id') + "\s*=\s*'([0-9a-fA-F-]{36})'")) { $deviceId = $Matches[1] }
                    } catch {
                        # Legacy shortcuts may contain truncated Base64 commands.
                    }
                }
                else { continue }
                $entries.Add([pscustomobject]@{Path=$file.FullName;Name=$file.Name;DeviceId=$deviceId;WatcherPath=$watcherPath;EncodedCommand=$encodedCommand})
            } catch {
                Write-Host ('Skipping unreadable startup shortcut: ' + $file.Name + ' (' + $_.Exception.Message + ')') -ForegroundColor DarkYellow
            }
        }
    } finally {
        if ($shell) { try { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell) } catch {} }
    }
    return $entries.ToArray()
}
function Get-ConnectedSteamDriveInstallations {
    $results = New-Object 'System.Collections.Generic.List[object]'

    foreach ($disk in (Get-Disk -ErrorAction SilentlyContinue | Where-Object {
        $_.BusType -eq 'USB' -and !$_.IsSystem -and !$_.IsBoot
    })) {
        foreach ($partition in (Get-Partition -DiskNumber $disk.Number -ErrorAction SilentlyContinue)) {
            if (!$partition.DriveLetter) { continue }

            $root = [string]$partition.DriveLetter + ':\'
            $appPath = Join-Path $root $AppFolder
            $markerPath = Join-Path $appPath $MarkerFile
            $launcherPath = Join-Path $appPath $AppScript

            if (!(Test-Path -LiteralPath $markerPath -PathType Leaf) -or
                !(Test-Path -LiteralPath $launcherPath -PathType Leaf)) { continue }

            try {
                $marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json
                $parsedGuid = [Guid]::Empty
                if (![Guid]::TryParse([string]$marker.DeviceId, [ref]$parsedGuid)) { continue }

                $results.Add([pscustomobject]@{
                    Drive = $root
                    Label = [string](Get-Volume -DriveLetter $partition.DriveLetter -ErrorAction SilentlyContinue).FileSystemLabel
                    DeviceId = $parsedGuid.ToString()
                    Folder = $appPath
                    DiskNumber = $disk.Number
                })
            } catch {
                Write-Host ('Skipping invalid SteamDrive marker on ' + $root) -ForegroundColor DarkYellow
            }
        }
    }

    return $results.ToArray()
}

function Stop-SteamDriveWatchers($Entries) {
    foreach ($entry in $Entries) {
        $stopped = 0
        foreach ($process in (Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue)) {
            if (!$process.CommandLine -or $process.ProcessId -eq $PID) { continue }
            try {
                $owner = Invoke-CimMethod -InputObject $process -MethodName GetOwner -ErrorAction Stop
                if ($owner.ReturnValue -ne 0 -or $owner.User -ne $env:USERNAME) { continue }
                $matchesWatcher = $false
                if ($entry.WatcherPath) {
                    $quotedPath = [regex]::Escape([IO.Path]::GetFullPath($entry.WatcherPath))
                    $matchesWatcher = $process.CommandLine -match ('(?i)-File\s+"?' + $quotedPath + '"?')
                }
                elseif ($entry.EncodedCommand) {
                    $matchesWatcher = $process.CommandLine.IndexOf($entry.EncodedCommand, [StringComparison]::Ordinal) -ge 0
                }
                elseif ($entry.DeviceId -and $process.CommandLine -match '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)') {
                    try {
                        $decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Matches[1]))
                        $escapedId = [regex]::Escape($entry.DeviceId)
                        $matchesWatcher = $decoded -match ("(?i)" + [regex]::Escape('$id') + "\s*=\s*'" + $escapedId + "'") -and $decoded -match 'Watcher started'
                    } catch {}
                }
                if ($matchesWatcher) { Stop-Process -Id $process.ProcessId -Force -ErrorAction Stop; $stopped++ }
            } catch {
                # A watcher may exit between enumeration and termination.
            }
        }
        Write-Host ("Stopped {0} watcher process(es) for {1}." -f $stopped, $entry.Name) -ForegroundColor Gray
    }
}
function Read-YesNo([string]$Prompt, [bool]$Default = $false) {
    $suffix = if ($Default) { '[Y/n]' } else { '[y/N]' }
    $answer = Read-Host "$Prompt $suffix"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $Default }
    return ($answer -match '^(?i)y(es)?$')
}

try {
    if ($PSVersionTable.PSVersion -lt [version]'5.1') {
        throw 'SteamDrive requires Windows PowerShell 5.1 or newer.'
    }

    Clear-Host
    Write-Host 'STEAMDRIVE UNINSTALLER' -ForegroundColor Red
    Write-Host 'Remove the launcher integration from this Windows user account.'
    Write-Host 'No administrator privileges are required for a normal per-user installation.'

    $startupEntries = @(Get-SteamDriveStartupEntries)
    $usbInstallations = @(Get-ConnectedSteamDriveInstallations)

    Write-Section 'DETECTED STARTUP WATCHERS'
    if ($startupEntries.Count) {
        foreach ($entry in $startupEntries) {
            Write-Host ('  ' + $entry.Name + '  [' + $entry.DeviceId + ']')
        }
    } else {
        Write-Host '  No SteamDrive startup watcher shortcuts found.' -ForegroundColor Yellow
    }

    Write-Section 'DETECTED USB INSTALLATIONS'
    if ($usbInstallations.Count) {
        foreach ($installation in $usbInstallations) {
            Write-Host ('  {0}  {1}  Disk {2}  [{3}]' -f $installation.Drive, $installation.Label, $installation.DiskNumber, $installation.DeviceId)
        }
    } else {
        Write-Host '  No installed SteamDrive USB folders found on connected USB disks.' -ForegroundColor Yellow
    }

    Write-Section 'REMOVAL OPTIONS'
    $removeWatchers = $startupEntries.Count -gt 0 -and (Read-YesNo 'Remove SteamDrive startup shortcuts and stop their matching watcher processes?' $true)
    $removeUsb = $usbInstallations.Count -gt 0 -and (Read-YesNo 'Remove the SteamUSBLauncher folder from the detected USB drives?' $false)
    $removeLocal = (Test-Path -LiteralPath $LocalState) -and (Read-YesNo 'Remove local SteamDrive artwork cache and watcher logs?' $false)

    if (!$removeWatchers -and !$removeUsb -and !$removeLocal) {
        Write-Host ''
        Write-Host 'Nothing selected. No changes were made.' -ForegroundColor Yellow
        return
    }

    Write-Host ''
    Write-Host 'Review the selected actions:' -ForegroundColor Yellow
    if ($removeWatchers) { Write-Host ('  - Remove ' + $startupEntries.Count + ' startup shortcut(s) and stop matching watcher process(es).') }
    if ($removeUsb) { Write-Host ('  - Delete SteamUSBLauncher from ' + $usbInstallations.Count + ' detected USB installation(s).') }
    if ($removeLocal) { Write-Host ('  - Delete ' + $LocalState) }

    if ((Read-Host 'Type UNINSTALL to confirm') -cne 'UNINSTALL') {
        Write-Host 'Cancelled. No changes were made.' -ForegroundColor Yellow
        return
    }

    if ($removeWatchers) {
        Stop-SteamDriveWatchers $startupEntries
        foreach ($entry in $startupEntries) {
            if (Test-Path -LiteralPath $entry.Path) {
                Remove-Item -LiteralPath $entry.Path -Force
                Write-Host ('Removed startup shortcut: ' + $entry.Name) -ForegroundColor Green
            }
        }
    }

    if ($removeUsb) {
        foreach ($installation in $usbInstallations) {
            $expectedRoot = [IO.Path]::GetFullPath($installation.Drive)
            $expectedFolder = [IO.Path]::GetFullPath((Join-Path $expectedRoot $AppFolder))
            $actualFolder = [IO.Path]::GetFullPath($installation.Folder)

            if (!$actualFolder.Equals($expectedFolder, [StringComparison]::OrdinalIgnoreCase)) {
                Write-Host ('Safety check failed. Skipping ' + $installation.Drive) -ForegroundColor Red
                continue
            }

            Remove-Item -LiteralPath $actualFolder -Recurse -Force
            Write-Host ('Removed ' + $actualFolder) -ForegroundColor Green
        }
    }

    if ($removeLocal -and (Test-Path -LiteralPath $LocalState)) {
        $expectedLocal = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'SteamDrive'))
        $actualLocal = [IO.Path]::GetFullPath($LocalState)
        if ($actualLocal.Equals($expectedLocal, [StringComparison]::OrdinalIgnoreCase)) {
            Remove-Item -LiteralPath $actualLocal -Recurse -Force
            Write-Host ('Removed ' + $actualLocal) -ForegroundColor Green
        } else {
            Write-Host 'Local data path safety check failed. Skipping.' -ForegroundColor Red
        }
    }

    Write-Host ''
    Write-Host 'SteamDrive removal completed.' -ForegroundColor Green
    Write-Host 'Steam, installed games, and unrelated USB files were not targeted.'
    [void](Read-Host 'Press ENTER to close')
}
catch {
    Write-Host ''
    Write-Host ('STEAMDRIVE UNINSTALL ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    [void](Read-Host 'Press ENTER to close')
    exit 1
}
