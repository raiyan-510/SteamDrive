# ============================================================
# STEAM USB GAME LAUNCHER
# Standalone installer + USB launcher
# Windows PowerShell 5.1+
# ============================================================

param(
    [ValidateSet("Install", "Launch")]
    [string]$Mode = "Install"
)

$ErrorActionPreference = "Stop"
$AppFolder = "SteamUSBLauncher"
$AppScript = "SteamUSBLauncher.ps1"
$MarkerFile = "device.id"
$AppVersion = "1.0.0"

$PSExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

# ============================================================
# UTILITIES
# ============================================================

function Write-Header {
    param([string]$Subtitle)

    Clear-Host
    Write-Host ""
    Write-Host "  ======================================================" -ForegroundColor DarkRed
    Write-Host "                 STEAM USB GAME LAUNCHER" -ForegroundColor Red
    Write-Host "  ======================================================" -ForegroundColor DarkRed
    Write-Host "                   $Subtitle" -ForegroundColor Gray
    Write-Host ""
}

function Get-VdfValue {
    param(
        [string]$Content,
        [string]$Key
    )

    $pattern = '"' + [regex]::Escape($Key) + '"\s*"([^"]*)"'
    $match = [regex]::Match($Content, $pattern)

    if ($match.Success) {
        return $match.Groups[1].Value
    }

    return $null
}

# ============================================================
# STEAM DISCOVERY
# ============================================================

function Get-SteamLibraries {

    $roots = @(
        "C:\Program Files (x86)\Steam",
        "C:\Program Files\Steam"
    )

    $registryPaths = @(
        "HKCU:\Software\Valve\Steam",
        "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam",
        "HKLM:\SOFTWARE\Valve\Steam"
    )

    foreach ($registryPath in $registryPaths) {
        try {
            $registry = Get-ItemProperty -Path $registryPath -ErrorAction Stop

            if ($registry.SteamPath) {
                $roots += $registry.SteamPath.Replace("/", "\")
            }

            if ($registry.InstallPath) {
                $roots += $registry.InstallPath.Replace("/", "\")
            }
        }
        catch {}
    }

    $libraries = @{}

    foreach ($root in ($roots | Select-Object -Unique)) {

        if (-not (Test-Path $root)) {
            continue
        }

        $libraries[$root] = $true

        $vdf = Join-Path $root "steamapps\libraryfolders.vdf"

        if (Test-Path $vdf) {

            try {
                $content = Get-Content -LiteralPath $vdf -Raw

                foreach ($match in [regex]::Matches(
                    $content,
                    '"path"\s*"([^"]+)"'
                )) {
                    $libraryPath = $match.Groups[1].Value.Replace('\\', '\')

                    if (Test-Path $libraryPath) {
                        $libraries[$libraryPath] = $true
                    }
                }
            }
            catch {}
        }
    }

    return @($libraries.Keys)
}

function Get-SteamGames {

    $libraries = Get-SteamLibraries
    $found = @{}

    foreach ($library in $libraries) {

        $steamApps = Join-Path $library "steamapps"

        if (-not (Test-Path $steamApps)) {
            continue
        }

        $manifests = Get-ChildItem -LiteralPath $steamApps -Filter "appmanifest_*.acf" -File -ErrorAction SilentlyContinue

        foreach ($manifest in $manifests) {

            try {
                $content = Get-Content -LiteralPath $manifest.FullName -Raw

                $appId = Get-VdfValue $content "appid"
                $name = Get-VdfValue $content "name"

                if (-not $appId -or $appId -notmatch '^\d+$') {
                    continue
                }

                if (-not $name) {
                    if ($appId -eq "431960") {
                        $name = "Wallpaper Engine"
                    }
                    else {
                        $name = "App $appId"
                    }
                }

                if ($name -eq "Steamworks Common Redistributables") {
                    continue
                }

                $found[$appId] = [PSCustomObject]@{
                    Name   = $name
                    AppId  = $appId
                    Folder = $library
                }
            }
            catch {}
        }
    }

    return @(
        $found.Values |
        Sort-Object Name
    )
}

# ============================================================
# GAME SELECTOR
# ============================================================

function Start-GameLauncher {

    $games = @(Get-SteamGames)
    $selected = 0
    $scroll = 0
    $status = "Ready."
    $running = $true

    try {
        [Console]::CursorVisible = $false

        while ($running) {

            [Console]::Clear()

            Write-Host ""
            Write-Host "  ======================================================" -ForegroundColor DarkRed
            Write-Host "                   STEAM GAME LAUNCHER" -ForegroundColor Red
            Write-Host "  ======================================================" -ForegroundColor DarkRed
            Write-Host ""
            Write-Host "  BOSGAME / USB EDITION" -ForegroundColor Cyan
            Write-Host "  Installed games discovered from Steam libraries." -ForegroundColor DarkGray
            Write-Host ""
            Write-Host "  GAMES FOUND: $($games.Count)" -ForegroundColor Yellow
            Write-Host "  ------------------------------------------------------" -ForegroundColor DarkRed

            $visible = [Math]::Max(5, [Console]::WindowHeight - 14)

            if ($selected -lt $scroll) {
                $scroll = $selected
            }

            if ($selected -ge ($scroll + $visible)) {
                $scroll = $selected - $visible + 1
            }

            if ($games.Count -eq 0) {
                Write-Host ""
                Write-Host "  No installed Steam games found." -ForegroundColor Gray
                Write-Host "  Check your Steam installation and libraries." -ForegroundColor DarkGray
            }
            else {

                $end = [Math]::Min($games.Count, $scroll + $visible)

                for ($i = $scroll; $i -lt $end; $i++) {

                    $game = $games[$i]

                    if ($i -eq $selected) {
                        Write-Host ("  > " + $game.Name) -ForegroundColor White
                    }
                    else {
                        Write-Host ("    " + $game.Name) -ForegroundColor Gray
                    }
                }
            }

            Write-Host ""
            Write-Host "  ------------------------------------------------------" -ForegroundColor DarkRed

            if ($games.Count -gt 0) {
                Write-Host "  SELECTED: $($games[$selected].Name)" -ForegroundColor Cyan
                Write-Host "  APP ID:   $($games[$selected].AppId)" -ForegroundColor DarkGray
            }

            Write-Host ""
            Write-Host "  UP/DOWN  Navigate     ENTER  Launch" -ForegroundColor Yellow
            Write-Host "  R        Refresh      Q      Exit" -ForegroundColor Yellow
            Write-Host ""
            Write-Host "  $status" -ForegroundColor DarkGray

            $key = [Console]::ReadKey($true)

            switch ($key.Key) {

                "UpArrow" {
                    if ($selected -gt 0) {
                        $selected--
                    }
                }

                "DownArrow" {
                    if ($selected -lt ($games.Count - 1)) {
                        $selected++
                    }
                }

                "Enter" {
                    if ($games.Count -gt 0) {

                        $game = $games[$selected]

                        try {
                            Start-Process -FilePath "steam://run/$($game.AppId)" -ErrorAction Stop
                            $status = "Launching $($game.Name)..."
                        }
                        catch {
                            $status = "Could not launch Steam: $($_.Exception.Message)"
                        }
                    }
                }

                "R" {
                    $games = @(Get-SteamGames)
                    $selected = 0
                    $scroll = 0
                    $status = "Steam library scan completed."
                }

                "Q" {
                    $running = $false
                }

                "Escape" {
                    $running = $false
                }
            }
        }
    }
    finally {
        [Console]::CursorVisible = $true
        Clear-Host
    }
}

# ============================================================
# USB WATCHER GENERATOR
# The watcher is embedded in the Windows Startup shortcut.
# No separate watcher PS1 is distributed or generated.
# ============================================================

function New-USBWatcher {

    param(
        [string]$DeviceId
    )

    $watcher = @'
$ErrorActionPreference = "SilentlyContinue"

$targetId = "__DEVICE_ID__"
$wasPresent = $false

while ($true) {

    $matchedRoot = $null

    $volumes = Get-CimInstance Win32_LogicalDisk

    foreach ($volume in $volumes) {

        if ($volume.DriveType -notin 2, 3) {
            continue
        }

        $root = "$($volume.DeviceID)\SteamUSBLauncher"
        $marker = Join-Path $root "device.id"
        $script = Join-Path $root "SteamUSBLauncher.ps1"

        if ((Test-Path $marker) -and (Test-Path $script)) {

            $storedId = (Get-Content -LiteralPath $marker -Raw).Trim()

            if ($storedId -eq $targetId) {
                $matchedRoot = $root
                break
            }
        }
    }

    if ($matchedRoot -and -not $wasPresent) {

        $scriptPath = Join-Path $matchedRoot "SteamUSBLauncher.ps1"

        $launchCommand = "& '" + $scriptPath.Replace("'", "''") + "' -Mode Launch"

        $encoded = [Convert]::ToBase64String(
            [Text.Encoding]::Unicode.GetBytes($launchCommand)
        )

        $wt = Get-Command wt.exe -ErrorAction SilentlyContinue

        if ($wt) {

            try {

                $wtPath = $wt.Source

                if (-not $wtPath) {
                    $wtPath = $wt.Definition
                }

                $arguments = '-w new --fullscreen --title "STEAM GAME LAUNCHER" powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -EncodedCommand ' + $encoded

                Start-Process -FilePath $wtPath -ArgumentList $arguments -ErrorAction Stop
            }
            catch {

                Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList "-NoLogo -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded" -WindowStyle Maximized
            }
        }
        else {

            Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList "-NoLogo -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded" -WindowStyle Maximized
        }

        $wasPresent = $true
    }
    elseif (-not $matchedRoot) {

        $wasPresent = $false
    }

    Start-Sleep -Milliseconds 700
}
'@

    return $watcher.Replace("__DEVICE_ID__", $DeviceId)
}

# ============================================================
# INSTALLER
# ============================================================

function Install-USBLauncher {

    Write-Header "ONE-TIME INSTALLATION"

    Write-Host "  Searching for USB-connected external disks..." -ForegroundColor Cyan
    Write-Host ""

    $externalVolumes = @()

    try {

        $usbDisks = @(
            Get-Disk -ErrorAction Stop |
            Where-Object {
                $_.BusType -eq "USB" -and
                -not $_.IsSystem -and
                -not $_.IsBoot
            }
        )

        foreach ($disk in $usbDisks) {

            $partitions = Get-Partition -DiskNumber $disk.Number -ErrorAction SilentlyContinue

            foreach ($partition in $partitions) {

                if (-not $partition.DriveLetter) {
                    continue
                }

                $volume = Get-Volume -DriveLetter $partition.DriveLetter -ErrorAction SilentlyContinue

                if (-not $volume -or -not $volume.FileSystem) {
                    continue
                }

                $externalVolumes += [PSCustomObject]@{
                    DriveLetter = [string]$partition.DriveLetter
                    Label       = $volume.FileSystemLabel
                    FileSystem  = $volume.FileSystem
                    SizeGB      = [Math]::Round($volume.Size / 1GB, 2)
                    DiskNumber  = $disk.Number
                    ReadOnly    = $disk.IsReadOnly -or $partition.IsReadOnly
                }
            }
        }
    }
    catch {
        Write-Host "  Could not enumerate USB disks: $($_.Exception.Message)" -ForegroundColor Red
        return
    }

    if ($externalVolumes.Count -eq 0) {

        Write-Host "  No accessible USB external volumes found." -ForegroundColor Red
        Write-Host "  Connect the USB drive and run this installer again." -ForegroundColor Gray
        return
    }

    Write-Host "  AVAILABLE EXTERNAL USB VOLUMES" -ForegroundColor Yellow
    Write-Host ""

    for ($i = 0; $i -lt $externalVolumes.Count; $i++) {

        $volume = $externalVolumes[$i]

        $readOnlyText = if ($volume.ReadOnly) { " [READ ONLY]" } else { "" }

        Write-Host ("  [{0}] {1}:\  {2}  |  {3}  |  {4} GB{5}" -f ($i + 1), $volume.DriveLetter, $volume.Label, $volume.FileSystem, $volume.SizeGB, $readOnlyText) -ForegroundColor White
    }

    Write-Host ""
    Write-Host "  Only the volume you select will be configured." -ForegroundColor Cyan
    Write-Host ""

    $selection = Read-Host "  Select USB number (Q to cancel)"

    if ($selection -match '^[Qq]$') {
        return
    }

    if ($selection -notmatch '^\d+$') {
        Write-Host "  Invalid selection." -ForegroundColor Red
        return
    }

    $index = [int]$selection - 1

    if ($index -lt 0 -or $index -ge $externalVolumes.Count) {
        Write-Host "  Invalid selection." -ForegroundColor Red
        return
    }

    $selectedVolume = $externalVolumes[$index]

    if ($selectedVolume.ReadOnly) {
        Write-Host "  This USB volume is read-only." -ForegroundColor Red
        return
    }

    $drive = "$($selectedVolume.DriveLetter):"
    $installDirectory = Join-Path "$drive\" $AppFolder
    $usbScript = Join-Path $installDirectory $AppScript
    $markerPath = Join-Path $installDirectory $MarkerFile

    Write-Host ""
    Write-Host "  Selected: $drive  ($($selectedVolume.Label))" -ForegroundColor Cyan
    Write-Host "  Installation directory: $installDirectory" -ForegroundColor Gray
    Write-Host ""

    $confirmation = Read-Host "  Type INSTALL to authorize writing to this USB"

    if ($confirmation -cne "INSTALL") {
        Write-Host "  Installation cancelled." -ForegroundColor Yellow
        return
    }

    # --------------------------------------------------------
    # USB FILES
    # --------------------------------------------------------

    Write-Host ""
    Write-Host "  Configuring USB..." -ForegroundColor Cyan

    New-Item -ItemType Directory -Path $installDirectory -Force | Out-Null

    $deviceId = $null

    if (Test-Path $markerPath) {

        try {
            $existingId = (Get-Content -LiteralPath $markerPath -Raw).Trim()
            $parsedGuid = [Guid]::Empty

            if ([Guid]::TryParse($existingId, [ref]$parsedGuid)) {
                $deviceId = $parsedGuid.ToString()
            }
        }
        catch {}
    }

    if (-not $deviceId) {
        $deviceId = [Guid]::NewGuid().ToString()
    }

    Set-Content -LiteralPath $markerPath -Value $deviceId -Encoding ASCII

    if (-not $PSCommandPath) {
        throw "Run this installer from a saved .ps1 file. Its source path could not be determined."
    }

    $sourceScript = [IO.Path]::GetFullPath($PSCommandPath)
    $destinationScript = [IO.Path]::GetFullPath($usbScript)

    if (-not $sourceScript.Equals($destinationScript, [StringComparison]::OrdinalIgnoreCase)) {
        Copy-Item -LiteralPath $sourceScript -Destination $usbScript -Force
    }

    # --------------------------------------------------------
    # WINDOWS STARTUP SHORTCUT
    # --------------------------------------------------------

    Write-Host "  Configuring automatic USB detection..." -ForegroundColor Cyan

    $startupFolder = [Environment]::GetFolderPath("Startup")

    if (-not (Test-Path $startupFolder)) {
        New-Item -ItemType Directory -Path $startupFolder -Force | Out-Null
    }

    $watcherCode = New-USBWatcher -DeviceId $deviceId

    $watcherEncoded = [Convert]::ToBase64String(
        [Text.Encoding]::Unicode.GetBytes($watcherCode)
    )

    $shortcutName = "Steam USB Launcher $($deviceId.Substring(0, 8)).lnk"
    $shortcutPath = Join-Path $startupFolder $shortcutName

    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)

    $shortcut.TargetPath = $PSExe
    $shortcut.Arguments = "-NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -EncodedCommand $watcherEncoded"
    $shortcut.WorkingDirectory = $env:USERPROFILE
    $shortcut.WindowStyle = 7
    $shortcut.Description = "Detects the configured Steam USB drive and launches its game selector."

    $shortcut.Save()

    # --------------------------------------------------------
    # START WATCHER NOW
    # --------------------------------------------------------

    Write-Host "  Starting background watcher..." -ForegroundColor Cyan

    $existingWatcher = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Name -match '^powershell(_ise)?\.exe$' -and
            $_.CommandLine -like "*$watcherEncoded*"
        } |
        Select-Object -First 1

    if (-not $existingWatcher) {

        Start-Process -FilePath $PSExe -ArgumentList "-NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -EncodedCommand $watcherEncoded" -WindowStyle Hidden
    }

    # --------------------------------------------------------
    # VERIFICATION
    # --------------------------------------------------------

    Write-Header "INSTALLATION COMPLETE"

    Write-Host "  USB CONFIGURATION" -ForegroundColor Cyan
    Write-Host "  Drive:       $drive"
    Write-Host "  Label:       $($selectedVolume.Label)"
    Write-Host "  Identifier:  $deviceId"
    Write-Host "  Launcher:    $usbScript"
    Write-Host ""

    Write-Host "  WINDOWS CONFIGURATION" -ForegroundColor Cyan
    Write-Host "  Startup:     $shortcutPath"
    Write-Host "  Watcher:     Installed" -ForegroundColor Green
    Write-Host ""

    Write-Host "  VERIFICATION" -ForegroundColor Cyan

    if ((Test-Path $usbScript) -and (Test-Path $markerPath) -and (Test-Path $shortcutPath)) {
        Write-Host "  USB launcher:       PASS" -ForegroundColor Green
        Write-Host "  USB identifier:     PASS" -ForegroundColor Green
        Write-Host "  Startup shortcut:   PASS" -ForegroundColor Green
    }
    else {
        Write-Host "  Installation verification failed." -ForegroundColor Red
    }

    Write-Host ""
    Write-Host "  Your USB is now configured." -ForegroundColor Green
    Write-Host "  Safely eject and reconnect it to test automatic launch."
    Write-Host ""
    Write-Host "  No other USB drive will trigger this installation." -ForegroundColor Gray
    Write-Host "  No existing unrelated USB files were intentionally modified." -ForegroundColor Gray
    Write-Host ""

    Read-Host "  Press ENTER to exit"
}

# ============================================================
# MAIN
# ============================================================

try {

    if ($Mode -eq "Launch") {
        Start-GameLauncher
    }
    else {
        Install-USBLauncher
    }
}
catch {

    Write-Host ""
    Write-Host "  INSTALLATION ERROR" -ForegroundColor Red
    Write-Host "  $($_.Exception.Message)" -ForegroundColor Red
    Write-Host ""

    Read-Host "  Press ENTER to exit"
}