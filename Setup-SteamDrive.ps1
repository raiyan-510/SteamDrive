<#
SteamDrive 1.2.4. Windows PowerShell 5.1+ installer and USB launcher.
Supports direct file execution and irm | iex bootstrap invocation.
No USB formatting, repartitioning, or deletion of unrelated files.
#>
[CmdletBinding()]
param([ValidateSet('Install','Launch')][string]$Mode='Install',[switch]$BootstrapChild)
$MinimumPowerShellVersion = [version]'5.1'
$CurrentPowerShellVersion = $PSVersionTable.PSVersion
if ($CurrentPowerShellVersion -lt $MinimumPowerShellVersion) {
    [Console]::WriteLine('STEAMDRIVE')
    [Console]::WriteLine('')
    [Console]::WriteLine('Your PowerShell version is too old.')
    [Console]::WriteLine('Current version: ' + $CurrentPowerShellVersion.ToString())
    [Console]::WriteLine('Required version: ' + $MinimumPowerShellVersion.ToString() + ' or higher')
    [Console]::WriteLine('')
    [Console]::WriteLine('Please upgrade to PowerShell 5.1 or higher to continue.')
    [Console]::WriteLine('SteamDrive cannot start.')
    exit 1
}
$ErrorActionPreference='Stop'
$AppFolder='SteamUSBLauncher';$AppScript='SteamUSBLauncher.ps1';$MarkerFile='device.json';$AppVersion='1.2.4'
$PSExe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

# Invoke-Expression does not provide a reliable script-file path. Re-fetch this
# published script to TEMP, then invoke the file so the installer can copy itself.
$scriptFileAvailable = ![string]::IsNullOrWhiteSpace($PSCommandPath) -and
    (Test-Path -LiteralPath $PSCommandPath -PathType Leaf) -and
    ([IO.Path]::GetFileName($PSCommandPath) -ieq 'Setup-SteamDrive.ps1')
if ($Mode -eq 'Install' -and !$scriptFileAvailable -and !$BootstrapChild) {
    $bootstrapDir = Join-Path ([IO.Path]::GetTempPath()) ('SteamDrive-Setup-' + [Guid]::NewGuid().ToString('N'))
    $bootstrapPath = Join-Path $bootstrapDir 'Setup-SteamDrive.ps1'
    try {
        New-Item -ItemType Directory -Path $bootstrapDir -Force | Out-Null
        Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/raiyan-510/SteamDrive/main/Setup-SteamDrive.ps1?v=1.2.4-watcher-file' -OutFile $bootstrapPath -UseBasicParsing -TimeoutSec 30
        if (!(Test-Path -LiteralPath $bootstrapPath) -or (Get-Item -LiteralPath $bootstrapPath).Length -lt 1024) {
            throw 'The SteamDrive installer could not be downloaded correctly.'
        }
        # Run the temporary child with process-scoped policy bypass; never change the user's persistent policy.
        & $PSExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $bootstrapPath -Mode Install -BootstrapChild
        if ($LASTEXITCODE -ne 0) { throw ('SteamDrive installer process failed with exit code ' + $LASTEXITCODE) }
        return
    } finally {
        Remove-Item -LiteralPath $bootstrapDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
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
function Test-SixelSupport {
    if (!$env:WT_SESSION) { return $false }
    try {
        $pkg = Get-AppxPackage -Name Microsoft.WindowsTerminal -ErrorAction Stop |
            Sort-Object Version -Descending | Select-Object -First 1
        if ($pkg -and $pkg.Version -ge [version]'1.22.0.0') { return $true }
    } catch {}
    return $false
}

function Initialize-SixelRenderer {
    if ('SDSixel' -as [type]) { return }
    Add-Type -AssemblyName System.Drawing
    $drawingAssembly = [System.Drawing.Bitmap].Assembly.Location
    $sixelSource = @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Text;

public static class SDSixel {
    static int Clamp(int n) { return n < 0 ? 0 : (n > 255 ? 255 : n); }
    static int Palette(Color c, int x, int y) {
        int[,] bayer = new int[,] {
            { 0, 8, 2, 10 }, { 12, 4, 14, 6 },
            { 3, 11, 1, 9 }, { 15, 7, 13, 5 }
        };
        int d = bayer[y & 3, x & 3] - 8;
        int r = Clamp(c.R + d * 3) >> 5;
        int g = Clamp(c.G + d * 3) >> 5;
        int b = Clamp(c.B + d * 2) >> 6;
        return (r << 5) | (g << 2) | b;
    }
    static void AppendRun(StringBuilder s, byte[] values) {
        int i = 0;
        while (i < values.Length) {
            byte v = values[i];
            int n = 1;
            while (i + n < values.Length && values[i + n] == v) n++;
            char ch = (char)(v + 63);
            if (n >= 4) s.Append('!').Append(n).Append(ch);
            else for (int k = 0; k < n; k++) s.Append(ch);
            i += n;
        }
    }
    public static byte[] Encode(string path, int maxWidth, int maxHeight) {
        using (Bitmap source = new Bitmap(path)) {
            double scale = Math.Min(1.0, Math.Min((double)maxWidth / source.Width, (double)maxHeight / source.Height));
            int w = Math.Max(1, (int)Math.Round(source.Width * scale));
            int h = Math.Max(1, (int)Math.Round(source.Height * scale));
            using (Bitmap image = new Bitmap(w, h)) {
                using (Graphics g = Graphics.FromImage(image)) {
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.DrawImage(source, 0, 0, w, h);
                }
                StringBuilder s = new StringBuilder(Math.Max(4096, w * h));
                s.Append("\x1bP0;1;0q").Append("\"1;1;").Append(w).Append(';').Append(h);
                for (int c = 0; c < 256; c++) {
                    int r = ((c >> 5) & 7) * 100 / 7;
                    int gr = ((c >> 2) & 7) * 100 / 7;
                    int b = (c & 3) * 100 / 3;
                    s.Append('#').Append(c).Append(";2;").Append(r).Append(';').Append(gr).Append(';').Append(b);
                }
                for (int top = 0; top < h; top += 6) {
                    byte[][] planes = new byte[256][];
                    bool[] used = new bool[256];
                    for (int c = 0; c < 256; c++) planes[c] = new byte[w];
                    int bandHeight = Math.Min(6, h - top);
                    for (int y = 0; y < bandHeight; y++) {
                        for (int x = 0; x < w; x++) {
                            int p = Palette(image.GetPixel(x, top + y), x, top + y);
                            planes[p][x] = (byte)(planes[p][x] | (1 << y));
                            used[p] = true;
                        }
                    }
                    bool first = true;
                    for (int c = 0; c < 256; c++) {
                        if (!used[c]) continue;
                        if (!first) s.Append('$');
                        first = false;
                        s.Append('#').Append(c);
                        AppendRun(s, planes[c]);
                    }
                    if (top + 6 < h) s.Append('-');
                }
                s.Append("\x1b\\");
                return Encoding.ASCII.GetBytes(s.ToString());
            }
        }
    }
}
'@
    Add-Type -TypeDefinition $sixelSource -ReferencedAssemblies $drawingAssembly
}

function Write-At([int]$X,[int]$Y,[string]$Text) {
    $w=[Console]::WindowWidth;$h=[Console]::WindowHeight
    if ($X -lt 0 -or $Y -lt 0 -or $X -ge $w -or $Y -ge $h) { return }
    [Console]::SetCursorPosition($X,$Y)
    [Console]::Write($Text)
}
function Write-PlainAt([int]$X,[int]$Y,[string]$Text,[int]$Width) {
    $visible=[regex]::Replace($Text,([char]27)+'\[[0-?]*[ -/]*[@-~]','')
    $padding=[Math]::Max(0,$Width-$visible.Length)
    Write-At $X $Y ($Text+(' '*$padding))
}
function Get-ArtworkPath([string]$AppId) {
    Join-Path (Join-Path $env:LOCALAPPDATA 'SteamDrive\Artwork') ($AppId+'.jpg')
}
function Start-ArtworkPreload($Games) {
    $cache=Join-Path $env:LOCALAPPDATA 'SteamDrive\Artwork'
    if (!(Test-Path $cache)) { New-Item -ItemType Directory -Path $cache -Force|Out-Null }
    if (!$script:ArtworkPool) {
        $script:ArtworkPool=[RunspaceFactory]::CreateRunspacePool(1,3)
        $script:ArtworkPool.Open()
        $script:ArtworkTasks=New-Object 'System.Collections.Generic.List[object]'
    }
    if ($script:SixelAvailable) {
        try {
            Initialize-SixelRenderer
            Write-Log 'Sixel encoder initialized successfully.'
        } catch {
            Write-Log ('Sixel initialization failed: ' + $_.Exception.ToString())
            $script:SixelAvailable = $false
        }
    }
    foreach ($game in $Games) {
        $path=Get-ArtworkPath $game.AppId
        $sixelPath=$path+'.sixel'
        $hasImage=Test-Path -LiteralPath $path
        $hasSixel=Test-Path -LiteralPath $sixelPath
        if (($hasImage -and (!$script:SixelAvailable -or $hasSixel)) -or ($script:ArtworkTasks | Where-Object {$_.AppId -eq $game.AppId})) { continue }
        $ps=[PowerShell]::Create()
        $ps.RunspacePool=$script:ArtworkPool
        [void]$ps.AddScript({
            param($id,$target,$makeSixel)
            $tmp=$target+'.download'
            try {
                if (!(Test-Path -LiteralPath $target)) {
                    Invoke-WebRequest -Uri ('https://cdn.akamai.steamstatic.com/steam/apps/'+$id+'/header.jpg') -OutFile $tmp -UseBasicParsing -TimeoutSec 15
                    if ((Test-Path -LiteralPath $tmp) -and (Get-Item -LiteralPath $tmp).Length -gt 1024) {
                        Move-Item -LiteralPath $tmp -Destination $target -Force
                    } elseif (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
                }
                if ($makeSixel -and (Test-Path -LiteralPath $target) -and !(Test-Path -LiteralPath ($target+'.sixel'))) {
                    try {
                        [byte[]]$payload=[SDSixel]::Encode($target,460,300)
                        $sixelTmp=$target+'.sixel.download'
                        [IO.File]::WriteAllBytes($sixelTmp,$payload)
                        Move-Item -LiteralPath $sixelTmp -Destination ($target+'.sixel') -Force
                    } catch {
                        throw
                    }
                }
            } catch {
                if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
                throw
            }
        }).AddArgument([string]$game.AppId).AddArgument($path).AddArgument([bool]$script:SixelAvailable)
        $handle=$ps.BeginInvoke()
        $script:ArtworkTasks.Add([pscustomobject]@{AppId=[string]$game.AppId;PowerShell=$ps;Handle=$handle})|Out-Null
    }
}
function Update-ArtworkTasks {
    if (!$script:ArtworkTasks) { return }
    for ($i=$script:ArtworkTasks.Count-1;$i -ge 0;$i--) {
        $task=$script:ArtworkTasks[$i]
        if ($task.Handle.IsCompleted) {
            try {
                [void]$task.PowerShell.EndInvoke($task.Handle)
            } catch {
                Write-Log ('Artwork worker completion failed for ' + $task.AppId + ': ' + $_.Exception.ToString())
            }
            foreach ($workerError in @($task.PowerShell.Streams.Error)) {
                Write-Log ('Artwork worker failed for ' + $task.AppId + ': ' + $workerError.ToString())
            }
            $task.PowerShell.Dispose()
            $script:ArtworkTasks.RemoveAt($i)
        }
    }
}
function Show-Artwork([string]$AppId,[int]$X,[int]$Y,[int]$MaxWidth,[int]$MaxHeight) {
    $file=(Get-ArtworkPath $AppId)+'.sixel'
    if (!(Test-Path -LiteralPath $file) -or !$script:SixelAvailable) { return $false }
    try {
        [Console]::SetCursorPosition($X,$Y)
        [byte[]]$payload=[IO.File]::ReadAllBytes($file)
        [Console]::Out.Flush()
        $stream=[Console]::OpenStandardOutput()
        $stream.Write($payload,0,$payload.Length)
        $stream.Flush()
        return $true
    } catch {
        Write-Log ('Sixel render: '+$_.Exception.Message)
        return $false
    }
}
function Start-GameLauncher {
    $script:ArtworkPool=$null;$script:ArtworkTasks=$null
    $games=@(Get-SteamGames);$selected=0;$status='Scanning artwork in background...'
    $script:SixelAvailable=Test-SixelSupport
    Start-ArtworkPreload $games
    $oldSelected=-1;$lastWidth=0;$lastHeight=0;$artWasShown=$false;$lastArtApp=''
    $lastPending=-1;$cacheCount=0
    $esc=[char]27
    try {
        [Console]::CursorVisible=$false
        [Console]::OutputEncoding=New-Object System.Text.UTF8Encoding($false)
        [Console]::InputEncoding=New-Object System.Text.UTF8Encoding($false)
        [Console]::Clear()
        while ($true) {
            Update-ArtworkTasks
            $width=[Console]::WindowWidth;$height=[Console]::WindowHeight
            if ($width -lt 70 -or $height -lt 22) {
                [Console]::Clear()
                Write-At 2 2 'SteamDrive needs a terminal of at least 70 columns x 22 rows.'
                Write-At 2 4 'Resize the terminal. Press Q or Escape to exit.'
                if ([Console]::KeyAvailable) {$key=[Console]::ReadKey($true);if ($key.Key -in @('Q','Escape')) {return}}
                Start-Sleep -Milliseconds 40
                continue
            }
            $layoutChanged=($width -ne $lastWidth -or $height -ne $lastHeight)
            if ($layoutChanged) {
                [Console]::Clear()
                $listWidth=[Math]::Min(42,[Math]::Max(30,[int]($width*.36)))
                $rightX=$listWidth+5;$rightWidth=$width-$rightX-3
                Write-At 2 1 ($esc+'[1;38;2;255;92;92mSTEAMDRIVE'+$esc+'[0m  '+$esc+'[38;2;145;145;155mv2 UI'+$esc+'[0m')
                Write-At 2 2 ("-"*($width-4))
                Write-At 2 3 ($esc+'[38;2;100;190;255mYOUR LIBRARY'+$esc+'[0m')
                Write-At $rightX 3 ($esc+'[38;2;100;190;255mGAME DETAILS'+$esc+'[0m')
                for ($y=4;$y -lt $height-4;$y++) { Write-At ($listWidth+2) $y '|' }
                Write-At 2 ($height-3) ($esc+'[1;38;2;255;205;90mUP/DOWN'+$esc+'[0m Navigate   '+$esc+'[1;38;2;255;205;90mENTER'+$esc+'[0m Launch   '+$esc+'[1;38;2;255;205;90mR'+$esc+'[0m Refresh   '+$esc+'[1;38;2;255;205;90mQ'+$esc+'[0m Exit')
                Write-At 2 ($height-2) ("-"*($width-4))
                $lastWidth=$width;$lastHeight=$height;$oldSelected=-1;$lastArtApp=''
            }
            $visible=[Math]::Max(1,$height-9)
            $start=[Math]::Max(0,[Math]::Min($selected-[int]($visible/2),$games.Count-$visible))
            $end=[Math]::Min($games.Count,$start+$visible)
            if ($oldSelected -ne $selected -or $layoutChanged) {
                for ($row=0;$row -lt $visible;$row++) {
                    $idx=$start+$row;$y=4+$row
                    if ($idx -lt $games.Count) {
                        $name=[string]$games[$idx].Name
                        $maxName=$listWidth-9
                        if ($name.Length -gt $maxName) {$name=$name.Substring(0,[Math]::Max(0,$maxName-3))+'...'}
                        if ($idx -eq $selected) {Write-PlainAt 2 $y ($esc+'[48;2;48;82;112m'+$esc+'[38;2;255;255;255m > '+$name+$esc+'[0m') $listWidth}
                        else {Write-PlainAt 2 $y ($esc+'[38;2;190;195;205m   '+$name+$esc+'[0m') $listWidth}
                    } else {Write-PlainAt 2 $y '' $listWidth}
                }
                if ($games.Count) {
                    $game=$games[$selected]
                    $detailName=[string]$game.Name
                    if ($detailName.Length -gt $rightWidth) {$detailName=$detailName.Substring(0,[Math]::Max(0,$rightWidth-3))+'...'}
                    Write-PlainAt $rightX 4 $detailName $rightWidth
                    Write-At $rightX 5 ($esc+'[38;2;145;145;155mAPP ID  '+$esc+'[0m'+$game.AppId)
                    Write-At $rightX 6 ($esc+'[38;2;145;145;155mLIBRARY '+$esc+'[0m'+$game.Library)
                    $artX=$rightX;$artY=8
                    $artWidth=[Math]::Max(160,$rightWidth*8);$artHeight=[Math]::Max(96,($height-14)*16)
                    Write-PlainAt $rightX 7 'COVER ART' $rightWidth
                    $artFile=Get-ArtworkPath $game.AppId
                    if (Test-Path -LiteralPath $artFile) {
                        if (!$script:SixelAvailable) {
                            Write-At $rightX 9 'Artwork preview is unavailable.'
                        } elseif ($rightWidth*8 -lt 460 -or ($height-14)*16 -lt 215) {
                            Write-At $rightX 9 'Enlarge the terminal to display the full artwork.'
                        } else {
                            $artWasShown=Show-Artwork -AppId $game.AppId -X $artX -Y $artY -MaxWidth $artWidth -MaxHeight $artHeight
                            if (!$artWasShown) {Write-At $rightX 9 'Artwork preview is still being prepared.'}
                        }
                    } else {
                        Write-At $rightX 9 'Artwork is downloading in the background...'
                    }
                    Write-At $rightX ($height-5) ($esc+'[38;2;145;145;155mSelected game'+$esc+'[0m')
                    Write-PlainAt $rightX ($height-4) $game.Name $rightWidth
                    $lastArtApp=$game.AppId
                } else {
                    Write-At $rightX 5 'No installed Steam games found.'
                }
                $oldSelected=$selected
            }
            if ($games.Count -and $lastArtApp -eq [string]$games[$selected].AppId) {
                $currentPath=Get-ArtworkPath $games[$selected].AppId
                if ((Test-Path -LiteralPath $currentPath) -and !$artWasShown -and $script:SixelAvailable) {
                    $artWasShown=Show-Artwork -AppId $games[$selected].AppId -X $rightX -Y 8 -MaxWidth ([Math]::Max(160,$rightWidth*8)) -MaxHeight ([Math]::Max(96,($height-14)*16))
                }
            }
            $pending=if ($script:ArtworkTasks) {$script:ArtworkTasks.Count} else {0}
            if ($pending -ne $lastPending) {
                $cacheCount=0
                foreach ($gme in $games) {if (Test-Path -LiteralPath (Get-ArtworkPath $gme.AppId)) {$cacheCount++}}
                $lastPending=$pending
            }
            $statusText=if ($pending -gt 0) {"$status | Artwork cache: $cacheCount/$($games.Count) | $pending tasks running"} else {"$status | Artwork cache: $cacheCount/$($games.Count) | Ready"}
            Write-PlainAt 2 ($height-1) $statusText ($width-4)
            if ([Console]::KeyAvailable) {
                $key=[Console]::ReadKey($true)
                switch ($key.Key) {
                    'UpArrow' {if ($selected -gt 0) {$selected--;$artWasShown=$false}}
                    'DownArrow' {if ($selected -lt $games.Count-1) {$selected++;$artWasShown=$false}}
                    'R' {$games=@(Get-SteamGames);$selected=0;$oldSelected=-1;$lastArtApp='';$artWasShown=$false;Start-ArtworkPreload $games;$status='Library refreshed.'}
                    'Enter' {if ($games.Count) {try {Start-Process -FilePath ('steam://run/'+$games[$selected].AppId) -ErrorAction Stop;$status='Launch requested.'} catch {$status='Launch failed: '+$_.Exception.Message};Write-PlainAt 2 ($height-1) $status ($width-4)}}
                    'Q' {return}
                    'Escape' {return}
                }
            } else {Start-Sleep -Milliseconds 16}
        }
    } finally {
        [Console]::CursorVisible=$true
        if ($script:ArtworkTasks) {
            foreach ($task in $script:ArtworkTasks) {try {$task.PowerShell.Stop();$task.PowerShell.Dispose()} catch {}}
        }
        if ($script:ArtworkPool) {try {$script:ArtworkPool.Close();$script:ArtworkPool.Dispose()} catch {}}
        [Console]::Write($esc+'[0m'+$esc+'[?25h')
        [Console]::Clear()
    }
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
   $powershell=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
   $launchArgs='-NoLogo -NoProfile -ExecutionPolicy Bypass -File "'+$found+'" -Mode Launch'
   try {$wt=Get-Command wt.exe -ErrorAction SilentlyContinue;if ($wt) {Start-Process -FilePath $wt.Source -ArgumentList ('-w new --fullscreen --title STEAMDRIVE powershell.exe '+$launchArgs) -ErrorAction Stop} else {Start-Process -FilePath $powershell -ArgumentList $launchArgs -WindowStyle Maximized};$present=$true;Log ('Launched '+$found)} catch {Log ('Launch: '+$_.Exception.Message)}
  } elseif (!$found) {$present=$false}
 Start-Sleep -Milliseconds 900
}
'@
    return $code.Replace('__ID__',$DeviceId).Replace('__VOL__',$VolumeSerial).Replace('__SER__',$DiskSerial).Replace('__UNIQUE__',$DiskUniqueId)
}
function Remove-LegacyDeviceWatchers([string]$VolumeIdentity,[string]$DiskSerial,[string]$DiskUniqueId) {
    $startup=[Environment]::GetFolderPath('Startup')
    if (!(Test-Path -LiteralPath $startup)) { return }
    $shell=$null
    try {
        $shell=New-Object -ComObject WScript.Shell
        foreach ($file in (Get-ChildItem -LiteralPath $startup -Filter 'SteamDrive-*.lnk' -File -ErrorAction SilentlyContinue)) {
            try {
                $shortcut=$shell.CreateShortcut($file.FullName)
                if ($shortcut.Description -ne 'SteamDrive USB insertion watcher') { continue }
                $arguments=[string]$shortcut.Arguments
                if ($arguments -notmatch '(?i)-EncodedCommand\s+([A-Za-z0-9+/=]+)') { continue }
                $encoded=$Matches[1]
                $padded=$encoded
                while (($padded.Length % 4) -ne 0) { $padded+='=' }
                $decoded=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($padded))
                if (!$decoded.Contains($VolumeIdentity)) { continue }
                if ($DiskSerial -and !$decoded.Contains($DiskSerial)) { continue }
                if ($DiskUniqueId -and !$decoded.Contains($DiskUniqueId)) { continue }

                foreach ($process in (Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue)) {
                    if (!$process.CommandLine -or $process.ProcessId -eq $PID -or
                        $process.CommandLine.IndexOf($encoded,[StringComparison]::Ordinal) -lt 0) { continue }
                    try {
                        $owner=Invoke-CimMethod -InputObject $process -MethodName GetOwner -ErrorAction Stop
                        if ($owner.ReturnValue -eq 0 -and $owner.User -eq $env:USERNAME) {
                            Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue
                        }
                    } catch {}
                }
                Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
                Write-Log ('Removed legacy encoded watcher shortcut: '+$file.Name)
            } catch {
                Write-Log ('Legacy watcher cleanup skipped '+$file.Name+': '+$_.Exception.Message)
            }
        }
    } finally {
        if ($shell) { try { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell) } catch {} }
    }
}

function Install-USBLauncher {
    if (!$PSCommandPath -or !(Test-Path -LiteralPath $PSCommandPath)) {throw 'Installer source path unavailable. Use the published one-command bootstrap.'}
    Clear-Host;Write-Host 'STEAMDRIVE 1.2.4 USB INSTALLER' -ForegroundColor Red;Write-Host ''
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
    Remove-LegacyDeviceWatchers $identity.VolumeSerial $identity.DiskSerial $identity.DiskUniqueId
    $watch=New-USBWatcher $deviceId $identity.VolumeSerial $identity.DiskSerial $identity.DiskUniqueId
    $watcherDir=Join-Path $StateDir 'Watchers'
    if (!(Test-Path -LiteralPath $watcherDir)) {New-Item -ItemType Directory -Path $watcherDir -Force|Out-Null}
    $watcherPath=Join-Path $watcherDir ('SteamDrive-'+$deviceId+'.ps1')
    $watcherPathPattern=[regex]::Escape([IO.Path]::GetFullPath($watcherPath))
    foreach ($process in (Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue)) {
        if (!$process.CommandLine -or $process.ProcessId -eq $PID -or
            $process.CommandLine -notmatch ('(?i)-File\s+"?' + $watcherPathPattern + '"?')) { continue }
        try {
            $owner=Invoke-CimMethod -InputObject $process -MethodName GetOwner -ErrorAction Stop
            if ($owner.ReturnValue -eq 0 -and $owner.User -eq $env:USERNAME) {
                Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue
            }
        } catch {}
    }
    $watcherTemp=$watcherPath+'.tmp'
    Set-Content -LiteralPath $watcherTemp -Value $watch -Encoding UTF8
    Move-Item -LiteralPath $watcherTemp -Destination $watcherPath -Force
    $startup=[Environment]::GetFolderPath('Startup');if (!(Test-Path $startup)) {New-Item -ItemType Directory -Path $startup -Force|Out-Null};$link=Join-Path $startup ('SteamDrive-'+$deviceId.Substring(0,8)+'.lnk')
    $watcherArgument='-NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "'+$watcherPath+'"'
    $shell=New-Object -ComObject WScript.Shell;$sc=$shell.CreateShortcut($link);$sc.TargetPath=$PSExe;$sc.Arguments=$watcherArgument;$sc.WorkingDirectory=$watcherDir;$sc.WindowStyle=7;$sc.Description='SteamDrive USB insertion watcher';$sc.Save()
    Start-Process -FilePath $PSExe -ArgumentList $watcherArgument -WindowStyle Hidden
    Write-Host '';Write-Host 'SteamDrive 1.2.4 installed.' -ForegroundColor Green;Write-Host ('Launcher: '+$dest);Write-Host ('Watcher: '+$watcherPath);Write-Host ('Startup watcher: '+$link);Write-Host ('Log: '+$LogFile);Write-Host 'Safely eject and reconnect the USB to test insertion detection.' -ForegroundColor Yellow;[void](Read-Host 'Press ENTER to close')
}
try {if ($Mode -eq 'Launch') {Start-GameLauncher} else {Install-USBLauncher}} catch {Write-Log ('Fatal: '+$_.Exception.Message);Write-Host ('STEAMDRIVE ERROR: '+$_.Exception.Message) -ForegroundColor Red;if ($Mode -eq 'Install') {[void](Read-Host 'Press ENTER to close')}}
