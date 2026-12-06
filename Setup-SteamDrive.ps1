#requires -Version 5.1
<#
SteamDrive 1.1. Single-file Windows PowerShell 5.1 installer and USB launcher.
Use the published bootstrap to save this script to TEMP before invoking it.
No USB formatting, repartitioning, or deletion of unrelated files.
#>
[CmdletBinding()]
param([ValidateSet('Install','Launch')][string]$Mode='Install')
$ErrorActionPreference='Stop'
$AppFolder='SteamUSBLauncher';$AppScript='SteamUSBLauncher.ps1';$MarkerFile='device.json';$AppVersion='1.1.0'
$PSExe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$StateDir=Join-Path $env:LOCALAPPDATA 'SteamDrive';$LogFile=Join-Path $StateDir 'watcher.log'

function Write-Log([string]$Message) {try {if (!(Test-Path $StateDir)) {New-Item -ItemType Directory -Path $StateDir -Force|Out-Null};Add-Content -LiteralPath $LogFile -Value ("[{0}] {1}" -f (Get-Date -Format s),$Message)} catch {}}
function Get-VdfValue([string]$Text,[string]$Key) {$m=[regex]::Match($Text,('"'+[regex]::Escape($Key)+'"\s*"([^"]*)"'));if ($m.Success) {return $m.Groups[1].Value};return $null}

function Get-SteamLibraries {
    $roots=@((Join-Path ([Environment]::GetEnvironmentVariable('ProgramFiles(x86)')) 'Steam'),(Join-Path $env:ProgramFiles 'Steam'),(Join-Path $env:LOCALAPPDATA 'Programs\Steam'))
    foreach ($rp in @('HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam')) {try {$p=Get-ItemProperty -LiteralPath $rp -ErrorAction Stop;$roots+=@($p.SteamPath,$p.InstallPath)} catch {}}
    $libs=New-Object 'System.Collections.Generic.List[string]'
    foreach ($root in ($roots|Where-Object {$_}|Select-Object -Unique)) {
        $root=$root.Replace('/','\');if (!(Test-Path -LiteralPath $root)) {continue};$root=[IO.Path]::GetFullPath($root)
        if (!$libs.Contains($root)) {$libs.Add($root)}
        $vdf=Join-Path $root 'steamapps\libraryfolders.vdf';if (!(Test-Path $vdf)) {continue}
        try {
            $txt=Get-Content -LiteralPath $vdf -Raw
            foreach ($m in [regex]::Matches($txt,'"path"\s*"((?:[^"\\]|\\.)*)"')) {$p=$m.Groups[1].Value -replace '\\\\','\';if ((Test-Path -LiteralPath $p) -and !$libs.Contains([IO.Path]::GetFullPath($p))) {$libs.Add([IO.Path]::GetFullPath($p))}}
            foreach ($m in [regex]::Matches($txt,'"\d+"\s*"([A-Za-z]:\\\\[^"]+)"')) {$p=$m.Groups[1].Value -replace '\\\\','\';if ((Test-Path -LiteralPath $p) -and !$libs.Contains([IO.Path]::GetFullPath($p))) {$libs.Add([IO.Path]::GetFullPath($p))}}
        } catch {Write-Log ('VDF read: '+$_.Exception.Message)}
    }
    return @($libs)
}
function Get-SteamGames {
    $found=@{}
    foreach ($lib in (Get-SteamLibraries)) {
        $apps=Join-Path $lib 'steamapps';if (!(Test-Path $apps)) {continue}
        foreach ($f in (Get-ChildItem -LiteralPath $apps -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue)) {
            try {$txt=Get-Content -LiteralPath $f.FullName -Raw;$id=Get-VdfValue $txt 'appid';$name=Get-VdfValue $txt 'name';if (!$id -or $id -notmatch '^\d+$' -or $name -eq 'Steamworks Common Redistributables') {continue};if (!$name) {$name='App '+$id};if (!$found.ContainsKey($id)) {$found[$id]=[pscustomobject]@{Name=$name;AppId=$id;Library=$lib}}} catch {Write-Log ('Manifest read: '+$f.Name)}
        }
    }
    return @($found.Values|Sort-Object Name)
}
function Enable-VT {
    try {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class SDConsole {
 [DllImport("kernel32.dll",SetLastError=true)] public static extern IntPtr GetStdHandle(int n);
 [DllImport("kernel32.dll",SetLastError=true)] public static extern bool GetConsoleMode(IntPtr h,out uint m);
 [DllImport("kernel32.dll",SetLastError=true)] public static extern bool SetConsoleMode(IntPtr h,uint m);
}
'@ -ErrorAction SilentlyContinue
        $h=[SDConsole]::GetStdHandle(-11);[uint32]$m=0;if ([SDConsole]::GetConsoleMode($h,[ref]$m)) {return [SDConsole]::SetConsoleMode($h,($m -bor 4))}
    } catch {};return $false
}
function Show-Artwork([string]$AppId,[int]$MaxWidth,[int]$MaxHeight) {
    if ($MaxWidth -lt 12 -or $MaxHeight -lt 4) {return}
    $cache=Join-Path $PSScriptRoot 'artwork';if (!(Test-Path $cache)) {New-Item -ItemType Directory -Path $cache -Force|Out-Null};$file=Join-Path $cache ($AppId+'.jpg')
    if (!(Test-Path $file)) {try {Invoke-WebRequest -Uri ('https://cdn.akamai.steamstatic.com/steam/apps/'+$AppId+'/header.jpg') -OutFile $file -UseBasicParsing -TimeoutSec 8;if ((Get-Item $file).Length -lt 1024) {Remove-Item $file -Force;return}} catch {if (Test-Path $file) {Remove-Item $file -Force};return}}
    if (!(Enable-VT)) {return}
    try {
        Add-Type -AssemblyName System.Drawing;$src=[Drawing.Bitmap]::FromFile($file)
        try {
            $scale=[Math]::Min(($MaxWidth/[double]$src.Width),(($MaxHeight*2)/[double]$src.Height));$w=[Math]::Max(1,[int]($src.Width*$scale));$h=[Math]::Max(2,[int]($src.Height*$scale));if ($h%2) {$h--}
            $dst=New-Object Drawing.Bitmap($w,$h);$g=[Drawing.Graphics]::FromImage($dst)
            try {$g.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic;$g.DrawImage($src,0,0,$w,$h)} finally {$g.Dispose()}
            try {for ($y=0;$y -lt $h;$y+=2) {$line='';for ($x=0;$x -lt $w;$x++) {$a=$dst.GetPixel($x,$y);$b=$dst.GetPixel($x,[Math]::Min($y+1,$h-1));$e=[char]27;$line+=($e+'[38;2;'+$a.R+';'+$a.G+';'+$a.B+'m'+$e+'[48;2;'+$b.R+';'+$b.G+';'+$b.B+'m▀')};Write-Host ($line+([char]27)+'[0m')}} finally {$dst.Dispose()}
        } finally {$src.Dispose()}
    } catch {Write-Log ('Artwork: '+$_.Exception.Message)}
}
function Start-GameLauncher {
    $games=@(Get-SteamGames);$selected=0;$status='Ready. Artwork downloads on first selection.'
    try {
        [Console]::CursorVisible=$false
        while ($true) {
            [Console]::Clear();$width=[Math]::Max(40,[Console]::WindowWidth);$height=[Math]::Max(16,[Console]::WindowHeight)
            Write-Host '';Write-Host '  ================================================================' -ForegroundColor DarkRed;Write-Host '                         STEAMDRIVE' -ForegroundColor Red;Write-Host '  ================================================================' -ForegroundColor DarkRed
            Write-Host ('  INSTALLED GAMES: '+$games.Count) -ForegroundColor Cyan;Write-Host ''
            if (!$games.Count) {Write-Host '  No installed Steam games found.' -ForegroundColor Yellow}
            else {
                $listWidth=[Math]::Min(42,[Math]::Max(24,[int]($width*.42)));$visible=[Math]::Max(4,$height-14);$start=[Math]::Max(0,[Math]::Min($selected-[int]($visible/2),$games.Count-$visible));$end=[Math]::Min($games.Count,$start+$visible)
                for ($i=$start;$i -lt $end;$i++) {$label=$games[$i].Name;if ($label.Length -gt $listWidth-8) {$label=$label.Substring(0,$listWidth-11)+'...'};if ($i -eq $selected) {Write-Host ('  > '+$label) -ForegroundColor Black -BackgroundColor Cyan} else {Write-Host ('    '+$label) -ForegroundColor Gray}}
                Write-Host '';Write-Host ('  SELECTED: '+$games[$selected].Name) -ForegroundColor Cyan;Write-Host ('  APP ID:   '+$games[$selected].AppId) -ForegroundColor DarkGray;Write-Host ''
                Show-Artwork -AppId $games[$selected].AppId -MaxWidth ([Math]::Max(12,$width-$listWidth-8)) -MaxHeight ([Math]::Max(4,[int](($height-13)*.55)))
            }
            Write-Host '';Write-Host '  UP/DOWN Navigate   ENTER Launch   R Refresh   Q/Esc Exit' -ForegroundColor Yellow;Write-Host ('  '+$status) -ForegroundColor DarkGray
            $key=[Console]::ReadKey($true)
            switch ($key.Key) {'UpArrow' {if ($selected -gt 0) {$selected--}} 'DownArrow' {if ($selected -lt $games.Count-1) {$selected++}} 'R' {$games=@(Get-SteamGames);$selected=0;$status='Steam libraries refreshed.'} 'Enter' {if ($games.Count) {try {Start-Process -FilePath ('steam://run/'+$games[$selected].AppId) -ErrorAction Stop;$status='Launch requested: '+$games[$selected].Name} catch {$status='Launch failed: '+$_.Exception.Message}}} 'Q' {return} 'Escape' {return}}
        }
    } finally {[Console]::CursorVisible=$true;Clear-Host}
}
function Get-VolumeIdentity([string]$Letter) {
    $v=Get-Volume -DriveLetter $Letter -ErrorAction Stop;$p=Get-Partition -DriveLetter $Letter -ErrorAction Stop;$d=Get-Disk -Number $p.DiskNumber -ErrorAction Stop
    [pscustomobject]@{VolumeSerial=([string]$v.UniqueId+'|'+[string]$v.FileSystemLabel+'|'+[string]$v.Size);DiskSerial=[string]$d.SerialNumber;DiskUniqueId=[string]$d.UniqueId}
}
function New-USBWatcher([string]$DeviceId,[string]$VolumeSerial,[string]$DiskSerial,[string]$DiskUniqueId) {
    $code=@'
$ErrorActionPreference='SilentlyContinue'
$id='__ID__';$volId='__VOL__';$serial='__SER__';$unique='__UNIQUE__'
$logDir=Join-Path $env:LOCALAPPDATA 'SteamDrive';$log=Join-Path $logDir 'watcher.log';if (!(Test-Path $logDir)) {New-Item -ItemType Directory -Path $logDir -Force|Out-Null}
function Log($m) {try {Add-Content -LiteralPath $log -Value ("[{0}] {1}" -f (Get-Date -Format s),$m)} catch {}}
$mutex=New-Object Threading.Mutex($false,('Local\SteamDrive_'+$id.Replace('-','')));$owned=$false;try {$owned=$mutex.WaitOne(0)} catch {};if (!$owned) {exit}
$present=$false;Log 'Watcher started.'
while ($true) {
 $found=$null
 try {
  foreach ($v in (Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DriveType -in 2,3 })) {
   $root=$v.DeviceID+'\SteamUSBLauncher';$mark=Join-Path $root 'device.json';$script=Join-Path $root 'SteamUSBLauncher.ps1';if (!(Test-Path $mark) -or !(Test-Path $script)) {continue}
   $cfg=Get-Content -LiteralPath $mark -Raw|ConvertFrom-Json;if ($cfg.DeviceId -ne $id -or $cfg.VolumeSerial -ne $volId) {continue}
   $p=Get-Partition -DriveLetter $v.DeviceID.Substring(0,1) -ErrorAction SilentlyContinue;if (!$p) {continue};$d=Get-Disk -Number $p.DiskNumber -ErrorAction SilentlyContinue;if (!$d -or $d.BusType -ne 'USB') {continue}
   if ($serial -and $d.SerialNumber -and $d.SerialNumber -ne $serial) {continue};if ($unique -and $d.UniqueId -and $d.UniqueId -ne $unique) {continue};$found=$script;break
  }
 } catch {Log ('Scan: '+$_.Exception.Message)}
 if ($found -and !$present) {
  $command="& '"+$found.Replace("'","''")+"' -Mode Launch";$enc=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
  try {$wt=Get-Command wt.exe -ErrorAction SilentlyContinue;if ($wt) {Start-Process -FilePath $wt.Source -ArgumentList ('-w new --fullscreen --title STEAMDRIVE powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -EncodedCommand '+$enc) -ErrorAction Stop} else {Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -EncodedCommand '+$enc) -WindowStyle Maximized};$present=$true;Log ('Launched '+$found)} catch {Log ('Launch: '+$_.Exception.Message)}
 } elseif (!$found) {$present=$false}
 Start-Sleep -Milliseconds 900
}
'@
    return $code.Replace('__ID__',$DeviceId).Replace('__VOL__',$VolumeSerial).Replace('__SER__',$DiskSerial).Replace('__UNIQUE__',$DiskUniqueId)
}
function Install-USBLauncher {
    if (!$PSCommandPath -or !(Test-Path -LiteralPath $PSCommandPath)) {throw 'Installer source path unavailable. Use the published one-command bootstrap.'}
    Clear-Host;Write-Host 'STEAMDRIVE 1.1 USB INSTALLER' -ForegroundColor Red;Write-Host ''
    $choices=New-Object 'System.Collections.Generic.List[object]'
    foreach ($disk in (Get-Disk|Where-Object {$_.BusType -eq 'USB' -and !$_.IsSystem -and !$_.IsBoot -and !$_.IsReadOnly})) {
        foreach ($part in (Get-Partition -DiskNumber $disk.Number -ErrorAction SilentlyContinue)) {
            if (!$part.DriveLetter -or $part.IsHidden -or $part.IsSystem -or $part.Size -lt 512MB) {continue}
            try {$v=Get-Volume -DriveLetter $part.DriveLetter -ErrorAction Stop;if (!$v.FileSystem -or $v.Size -lt 512MB -or $v.FileSystemLabel -match '^(VTOYEFI|EFI|SYSTEM)$') {continue};$choices.Add([pscustomobject]@{Letter=[string]$part.DriveLetter;Label=[string]$v.FileSystemLabel;FS=[string]$v.FileSystem;Size=[Math]::Round($v.Size/1GB,2);Disk=$disk;ReadOnly=($part.IsReadOnly -or $disk.IsReadOnly)})} catch {}
        }
    }
    if (!$choices.Count) {Write-Host 'No eligible writable USB data volumes found.' -ForegroundColor Red;return}
    for ($i=0;$i -lt $choices.Count;$i++) {$c=$choices[$i];Write-Host ("[{0}] {1}:\ {2} | {3} | {4} GB | Disk {5} {6}" -f ($i+1),$c.Letter,$c.Label,$c.FS,$c.Size,$c.Disk.Number,$c.Disk.FriendlyName)}
    $n=Read-Host 'Select USB data volume number (Q cancels)';if ($n -match '^[Qq]$') {return};if ($n -notmatch '^\d+$' -or [int]$n -lt 1 -or [int]$n -gt $choices.Count) {throw 'Invalid volume selection.'}
    $c=$choices[[int]$n-1];if ($c.ReadOnly) {throw 'Selected volume is read-only.'};$dir=Join-Path ($c.Letter+':\') $AppFolder;$marker=Join-Path $dir $MarkerFile
    Write-Host '';Write-Host ('Target: '+$c.Letter+':\ '+$c.Label+' ('+$c.Size+' GB)') -ForegroundColor Cyan;Write-Host 'Only files in the SteamDrive folder will be written. No formatting or partition changes.' -ForegroundColor Yellow
    if ((Read-Host 'Type INSTALL to continue') -cne 'INSTALL') {Write-Host 'Cancelled.' -ForegroundColor Yellow;return}
    New-Item -ItemType Directory -Path $dir -Force|Out-Null;$identity=Get-VolumeIdentity $c.Letter;$deviceId=[Guid]::NewGuid().ToString()
    if (Test-Path $marker) {try {$old=Get-Content $marker -Raw|ConvertFrom-Json;if ($old.VolumeSerial -eq $identity.VolumeSerial -and $old.DiskSerial -eq $identity.DiskSerial) {$deviceId=[string]$old.DeviceId}} catch {}}
    [ordered]@{Version=$AppVersion;DeviceId=$deviceId;VolumeSerial=$identity.VolumeSerial;DiskSerial=$identity.DiskSerial;DiskUniqueId=$identity.DiskUniqueId;Installed=(Get-Date).ToString('o')}|ConvertTo-Json|Set-Content -LiteralPath $marker -Encoding UTF8
    $dest=Join-Path $dir $AppScript;$source=[IO.Path]::GetFullPath($PSCommandPath);if (!$source.Equals([IO.Path]::GetFullPath($dest),[StringComparison]::OrdinalIgnoreCase)) {Copy-Item -LiteralPath $source -Destination $dest -Force}
    $watch=New-USBWatcher $deviceId $identity.VolumeSerial $identity.DiskSerial $identity.DiskUniqueId;$enc=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($watch))
    $startup=[Environment]::GetFolderPath('Startup');if (!(Test-Path $startup)) {New-Item -ItemType Directory -Path $startup -Force|Out-Null};$link=Join-Path $startup ('SteamDrive-'+$deviceId.Substring(0,8)+'.lnk')
    $shell=New-Object -ComObject WScript.Shell;$sc=$shell.CreateShortcut($link);$sc.TargetPath=$PSExe;$sc.Arguments='-NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -EncodedCommand '+$enc;$sc.WorkingDirectory=$env:USERPROFILE;$sc.WindowStyle=7;$sc.Description='SteamDrive USB insertion watcher';$sc.Save()
    Start-Process -FilePath $PSExe -ArgumentList ('-NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -EncodedCommand '+$enc) -WindowStyle Hidden
    Write-Host '';Write-Host 'SteamDrive 1.1 installed.' -ForegroundColor Green;Write-Host ('Launcher: '+$dest);Write-Host ('Startup watcher: '+$link);Write-Host ('Log: '+$LogFile);Write-Host 'Safely eject and reconnect the USB to test insertion detection.' -ForegroundColor Yellow;[void](Read-Host 'Press ENTER to close')
}
try {if ($Mode -eq 'Launch') {Start-GameLauncher} else {Install-USBLauncher}} catch {Write-Log ('Fatal: '+$_.Exception.Message);Write-Host ('STEAMDRIVE ERROR: '+$_.Exception.Message) -ForegroundColor Red;if ($Mode -eq 'Install') {[void](Read-Host 'Press ENTER to close')};exit 1}
