# SteamDrive USB insertion watcher
# This is the reviewable template used by Setup-SteamDrive.ps1.
# The installer replaces the four identity placeholders for each registered USB.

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
   $powershell=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
   $launchArgs='-NoLogo -NoProfile -ExecutionPolicy Bypass -File "'+$found+'" -Mode Launch'
   try {$wt=Get-Command wt.exe -ErrorAction SilentlyContinue;if ($wt) {Start-Process -FilePath $wt.Source -ArgumentList ('-w new --fullscreen --title STEAMDRIVE powershell.exe '+$launchArgs) -ErrorAction Stop} else {Start-Process -FilePath $powershell -ArgumentList $launchArgs -WindowStyle Maximized};$present=$true;Log ('Launched '+$found)} catch {Log ('Launch: '+$_.Exception.Message)}
  } elseif (!$found) {$present=$false}
 Start-Sleep -Milliseconds 900
}
