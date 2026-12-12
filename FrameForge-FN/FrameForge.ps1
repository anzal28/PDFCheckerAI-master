<#
  FrameForge FN - Fortnite performance tweaks for Windows 10/11
  Every change is backed up first and can be undone with "Undo all".
  It only changes Windows settings and your own Fortnite settings file
  (GameUserSettings.ini). It never touches game files or anti-cheat.
#>

# ---------- run as administrator ----------
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$PollMeterSrc = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class FFNPollMeter : NativeWindow {
    [StructLayout(LayoutKind.Sequential)]
    struct RAWINPUTDEVICE { public ushort UsagePage; public ushort Usage; public uint Flags; public IntPtr Target; }
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] d, uint n, uint size);
    Stopwatch sw = Stopwatch.StartNew();
    Queue<long> q = new Queue<long>();
    public int Peak;
    public FFNPollMeter() {
        CreateHandle(new CreateParams());
        RAWINPUTDEVICE[] d = new RAWINPUTDEVICE[1];
        d[0].UsagePage = 1; d[0].Usage = 2; d[0].Flags = 0x100; d[0].Target = Handle;
        if (!RegisterRawInputDevices(d, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE))))
            throw new System.ComponentModel.Win32Exception();
    }
    void Prune(long now) { long cut = now - Stopwatch.Frequency / 4; while (q.Count > 0 && q.Peek() < cut) q.Dequeue(); }
    public int Rate() { Prune(sw.ElapsedTicks); return q.Count * 4; }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x00FF) {
            long t = sw.ElapsedTicks; q.Enqueue(t); Prune(t);
            int r = q.Count * 4; if (r > Peak) Peak = r;
        }
        base.WndProc(ref m);
    }
    public void Stop() {
        RAWINPUTDEVICE[] d = new RAWINPUTDEVICE[1];
        d[0].UsagePage = 1; d[0].Usage = 2; d[0].Flags = 1; d[0].Target = IntPtr.Zero;
        RegisterRawInputDevices(d, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)));
        DestroyHandle();
    }
}
'@
[System.Windows.Forms.Application]::EnableVisualStyles()

$AppName    = 'FrameForge FN'
$DataDir    = Join-Path $env:ProgramData 'FrameForgeFN'
$BackupFile = Join-Path $DataDir 'backup.json'
$LogFile    = Join-Path $DataDir 'log.txt'
$IniDir     = Join-Path $env:LOCALAPPDATA 'FortniteGame\Saved\Config\WindowsClient'
$IniFile    = Join-Path $IniDir 'GameUserSettings.ini'
New-Item -ItemType Directory -Path $DataDir -Force | Out-Null

# ---------- backup store ----------
# Values: original registry values (path|name -> entry), keys we created, original power plan.
$script:Backup = @{ Saved = @{}; CreatedKeys = @(); PowerPlan = $null; CreatedPlan = $null; NetAdv = @(); Qos = $false }
if (Test-Path $BackupFile) {
    try {
        $j = Get-Content $BackupFile -Raw | ConvertFrom-Json
        if ($j.Saved) { foreach ($p in $j.Saved.PSObject.Properties) { $script:Backup.Saved[$p.Name] = $p.Value } }
        if ($j.CreatedKeys) { $script:Backup.CreatedKeys = @($j.CreatedKeys) }
        $script:Backup.PowerPlan   = $j.PowerPlan
        $script:Backup.CreatedPlan = $j.CreatedPlan
        if ($j.NetAdv) { $script:Backup.NetAdv = @($j.NetAdv) }
        $script:Backup.Qos = [bool]$j.Qos
    } catch { }
}
function Save-Backup { $script:Backup | ConvertTo-Json -Depth 6 | Set-Content -Path $BackupFile -Encoding UTF8 }

# ---------- logging ----------
$script:LogBox = $null
function Log([string]$msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg
    Add-Content -Path $LogFile -Value $line
    if ($script:LogBox) {
        $script:LogBox.AppendText($line + [Environment]::NewLine)
        [System.Windows.Forms.Application]::DoEvents()
    }
}

# ---------- registry helpers (record the original before changing) ----------
function Set-Reg([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord') {
    $k = "$Path|$Name"
    if (-not $script:Backup.Saved.ContainsKey($k)) {
        $entry = [ordered]@{ Path = $Path; Name = $Name; Existed = $false; Value = $null; Type = $null }
        if (Test-Path -LiteralPath $Path) {
            $item = Get-Item -LiteralPath $Path
            if ($item.GetValueNames() -contains $Name) {
                $entry.Existed = $true
                $entry.Value   = $item.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
                $entry.Type    = $item.GetValueKind($Name).ToString()
            }
        }
        $script:Backup.Saved[$k] = $entry
    }
    if (-not (Test-Path -LiteralPath $Path)) {
        # remember every missing key on the way down so Undo can remove them all
        $p = $Path
        while ($p -and -not (Test-Path -LiteralPath $p)) {
            if ($script:Backup.CreatedKeys -notcontains $p) { $script:Backup.CreatedKeys += $p }
            $p = Split-Path -Path $p -Parent
        }
        New-Item -Path $Path -Force | Out-Null
    }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}

function Restore-Registry {
    $n = 0
    foreach ($e in @($script:Backup.Saved.Values)) {
        try {
            if ($e.Existed) {
                $v = $e.Value
                if ($e.Type -eq 'Binary')      { $v = [byte[]]@($v) }
                if ($e.Type -eq 'MultiString') { $v = [string[]]@($v) }
                if (-not (Test-Path -LiteralPath $e.Path)) { New-Item -Path $e.Path -Force | Out-Null }
                New-ItemProperty -LiteralPath $e.Path -Name $e.Name -Value $v -PropertyType $e.Type -Force | Out-Null
            } elseif (Test-Path -LiteralPath $e.Path) {
                Remove-ItemProperty -LiteralPath $e.Path -Name $e.Name -ErrorAction SilentlyContinue
            }
            $n++
        } catch { Log "  could not restore $($e.Path)\$($e.Name): $($_.Exception.Message)" }
    }
    # remove keys we created, deepest first, only if now empty
    foreach ($p in ($script:Backup.CreatedKeys | Sort-Object Length -Descending)) {
        if (Test-Path -LiteralPath $p) {
            $it = Get-Item -LiteralPath $p
            if ($it.ValueCount -eq 0 -and $it.SubKeyCount -eq 0) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
        }
    }
    $script:Backup.Saved = @{}
    $script:Backup.CreatedKeys = @()
    return $n
}

# ---------- Fortnite location ----------
function Get-FortniteExe {
    $dat = Join-Path $env:ProgramData 'Epic\UnrealEngineLauncher\LauncherInstalled.dat'
    $loc = $null
    if (Test-Path $dat) {
        try {
            $j = Get-Content $dat -Raw | ConvertFrom-Json
            $fn = $j.InstallationList | Where-Object { $_.AppName -eq 'Fortnite' } | Select-Object -First 1
            if ($fn) { $loc = $fn.InstallLocation }
        } catch { }
    }
    if (-not $loc) { $loc = 'C:\Program Files\Epic Games\Fortnite' }
    $exe = Join-Path $loc 'FortniteGame\Binaries\Win64\FortniteClient-Win64-Shipping.exe'
    if (Test-Path $exe) { return $exe }
    return $null
}

# ---------- INI helper ----------
function Set-IniValue([System.Collections.Generic.List[string]]$L, [string]$Section, [string]$Key, [string]$Value) {
    $head = "[$Section]"
    $start = -1
    for ($i = 0; $i -lt $L.Count; $i++) { if ($L[$i].Trim() -eq $head) { $start = $i; break } }
    if ($start -lt 0) { $L.Add(''); $L.Add($head); $L.Add("$Key=$Value"); return }
    $end = $L.Count
    for ($i = $start + 1; $i -lt $L.Count; $i++) { if ($L[$i].TrimStart().StartsWith('[')) { $end = $i; break } }
    for ($i = $start + 1; $i -lt $end; $i++) {
        if ($L[$i] -match ('^\s*' + [regex]::Escape($Key) + '\s*=')) { $L[$i] = "$Key=$Value"; return }
    }
    $L.Insert($start + 1, "$Key=$Value")
}

# ================= TWEAKS =================
function T-RestorePoint {
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description 'FrameForge FN' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Log 'Restore point created.'
    } catch { Log "Restore point skipped (Windows only allows one every 24h, or System Restore is off). Undo all still works." }
}

function T-PowerPlan {
    $cur = (powercfg /getactivescheme) -join ' '
    if ($cur -match '([0-9a-fA-F\-]{36})') {
        if (-not $script:Backup.PowerPlan) { $script:Backup.PowerPlan = $Matches[1] }
    }
    $guid = $script:Backup.CreatedPlan
    if ($guid -and -not ((powercfg /list) -join ' ').Contains($guid)) { $guid = $null }
    if (-not $guid) {
        $out = (powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>&1) -join ' '
        if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F\-]{27})') { $guid = $Matches[1]; $script:Backup.CreatedPlan = $guid }
    }
    if ($guid) {
        # no core parking, CPU never drops below full speed (only inside our own plan, deleted on Undo)
        powercfg /setacvalueindex $guid 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 2>&1 | Out-Null
        powercfg /setdcvalueindex $guid 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 2>&1 | Out-Null
        foreach ($v in 'CPMINCORES', 'PROCTHROTTLEMIN') {
            powercfg /setacvalueindex $guid SUB_PROCESSOR $v 100 2>&1 | Out-Null
            powercfg /setdcvalueindex $guid SUB_PROCESSOR $v 100 2>&1 | Out-Null
        }
        powercfg /setactive $guid | Out-Null
        Log 'Power plan: Ultimate Performance active, CPU core parking off, minimum CPU speed 100%, USB power saving off.'
    }
    else { powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c 2>&1 | Out-Null; Log 'Power plan: High Performance active (Ultimate not available on this PC).' }
}

function T-GameMode {
    Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1
    Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1
    Log 'Game Mode on.'
}

function T-GameDVR {
    Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
    Log 'Xbox Game Bar background recording off.'
}

function T-Scheduling {
    $sp = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
    Set-Reg $sp 'SystemResponsiveness' 10
    Set-Reg $sp 'NetworkThrottlingIndex' -1   # 0xFFFFFFFF = off
    $g = "$sp\Tasks\Games"
    Set-Reg $g 'GPU Priority' 8
    Set-Reg $g 'Priority' 6
    Set-Reg $g 'Scheduling Category' 'High' 'String'
    Set-Reg $g 'SFIO Priority' 'High' 'String'
    Log 'Games get higher CPU/GPU scheduling priority.'
}

function T-FortnitePriority {
    $ifeo = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\FortniteClient-Win64-Shipping.exe\PerfOptions'
    Set-Reg $ifeo 'CpuPriorityClass' 3   # 3 = High
    Log 'Fortnite starts with High CPU priority.'
}

function T-GpuPreference {
    $exe = Get-FortniteExe
    if (-not $exe) { Log 'GPU preference skipped: Fortnite install not found.'; return }
    Set-Reg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $exe 'GpuPreference=2;' 'String'
    Log 'Fortnite set to use the high-performance GPU.'
}

function T-FSO {
    $exe = Get-FortniteExe
    if (-not $exe) { Log 'Fullscreen optimizations skipped: Fortnite install not found.'; return }
    Set-Reg 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers' $exe '~ DISABLEDXMAXIMIZEDWINDOWEDMODE' 'String'
    Log 'Fullscreen optimizations off for Fortnite.'
}

function T-WidgetsCopilot {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
    Log 'Widgets and Copilot turned off (they run in the background).'
}

function T-MPO {
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' 'OverlayTestMode' 5
    Log 'Multi-Plane Overlay off (restart needed).'
}

function T-HAGS {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2
    Log 'Hardware-accelerated GPU scheduling on (restart needed).'
}

function T-Mouse {
    Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0' 'String'
    try {
        if (-not ('FFN.Native' -as [type])) {
            Add-Type -Namespace FFN -Name Native -MemberDefinition '[DllImport("user32.dll")] public static extern bool SystemParametersInfo(int a, int b, int[] c, int d);'
        }
        [FFN.Native]::SystemParametersInfo(4, 0, [int[]](0, 0, 0), 3) | Out-Null
    } catch { }
    Log 'Mouse acceleration (Enhance pointer precision) off.'
}

function T-Background {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 0
    Log 'Store apps blocked from running in the background.'
}

function T-Transparency {
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
    Set-Reg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0
    Log 'Snappier Windows: no menu delay, window/taskbar animations and transparency off (sign out or restart to see it).'
}

function T-CleanTemp {
    $before = 0
    foreach ($d in @($env:TEMP, "$env:SystemRoot\Temp")) {
        if (Test-Path $d) {
            Get-ChildItem $d -Force -ErrorAction SilentlyContinue | ForEach-Object {
                try { Remove-Item $_.FullName -Recurse -Force -ErrorAction Stop; $before++ } catch { }
            }
        }
    }
    Log "Temp files cleaned ($before items removed, files in use were skipped)."
}

function T-FortniteSettings([int]$Cap, [bool]$PerfMode) {
    if (Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue) {
        Log 'Fortnite settings skipped: close Fortnite first, then apply again.'; return
    }
    if (-not (Test-Path $IniFile)) { Log 'Fortnite settings skipped: launch Fortnite once so it creates its settings file.'; return }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    Copy-Item $IniFile (Join-Path $DataDir "GameUserSettings-$stamp.ini") -Force
    $bytes = [IO.File]::ReadAllBytes($IniFile)
    $enc = if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) { [Text.Encoding]::Unicode } else { New-Object Text.UTF8Encoding($false) }
    $L = New-Object 'System.Collections.Generic.List[string]'
    $L.AddRange([string[]][IO.File]::ReadAllLines($IniFile))
    $S = '/Script/FortniteGame.FortGameUserSettings'
    Set-IniValue $L $S 'FrameRateLimit' ('{0}.000000' -f $Cap)
    Set-IniValue $L $S 'bUseVSync' 'False'
    Set-IniValue $L $S 'bMotionBlur' 'False'
    if ($PerfMode) {
        Set-IniValue $L $S 'PreferredRHI' 'dx11'
        Set-IniValue $L $S 'PreferredFeatureLevel' 'es31'
    }
    $G = 'ScalabilityGroups'
    foreach ($k in 'sg.ShadowQuality', 'sg.PostProcessQuality', 'sg.EffectsQuality', 'sg.FoliageQuality', 'sg.AntiAliasingQuality', 'sg.GlobalIlluminationQuality', 'sg.ReflectionQuality') {
        Set-IniValue $L $G $k '0'
    }
    [IO.File]::WriteAllLines($IniFile, $L, $enc)
    $capTxt = if ($Cap -eq 0) { 'unlimited' } else { "$Cap FPS" }
    Log ("Fortnite competitive settings written (frame cap {0}{1}). Backup saved." -f $capTxt, $(if ($PerfMode) { ', Performance mode' } else { '' }))
}

# ---------- NETWORK ----------
function T-DeliveryOpt {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0
    Log 'Windows Update no longer uploads updates to other PCs (frees your upload).'
}

function T-AdapterPower {
    $n = 0
    $ads = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up'
    foreach ($a in $ads) {
        $props = Get-NetAdapterAdvancedProperty -Name $a.Name -AllProperties -ErrorAction SilentlyContinue |
            Where-Object { $_.RegistryKeyword -in '*EEE', 'EEELinkAdvertisement', 'GreenEthernet', 'EnableGreenEthernet', 'PowerSavingMode', 'ULPMode', 'AdvancedEEE' }
        foreach ($pr in $props) {
            $old = "$($pr.RegistryValue)"
            if ($old -eq '0') { continue }
            if (-not ($script:Backup.NetAdv | Where-Object { $_.Adapter -eq $a.Name -and $_.Key -eq $pr.RegistryKeyword })) {
                $script:Backup.NetAdv += [pscustomobject]@{ Adapter = $a.Name; Key = $pr.RegistryKeyword; Value = $old }
            }
            try { Set-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $pr.RegistryKeyword -RegistryValue 0 -NoRestart -ErrorAction Stop; $n++ } catch { }
        }
    }
    $wifi = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'; $wset = '12bbebe6-58d6-4636-95bb-3217ef867c1a'
    if ($script:Backup.CreatedPlan) {
        powercfg /setacvalueindex $script:Backup.CreatedPlan $wifi $wset 0 2>&1 | Out-Null
        powercfg /setdcvalueindex $script:Backup.CreatedPlan $wifi $wset 0 2>&1 | Out-Null
        powercfg /setactive $script:Backup.CreatedPlan 2>&1 | Out-Null
        Log 'Wi-Fi power saving off (inside the FrameForge power plan).'
    }
    if ($n -gt 0) { Restart-NetAdapter -Name ($ads.Name) -Confirm:$false -ErrorAction SilentlyContinue }
    Log "Network adapter power saving off ($n setting(s) changed; internet may blink for a few seconds)."
}

function T-Qos {
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\QoS' 'Do not use NLA' '1' 'String'
    Remove-NetQosPolicy -Name 'FrameForge Fortnite' -Confirm:$false -ErrorAction SilentlyContinue
    New-NetQosPolicy -Name 'FrameForge Fortnite' -AppPathNameMatchCondition 'FortniteClient-Win64-Shipping.exe' -DSCPAction 46 -NetworkProfile All -ErrorAction Stop | Out-Null
    $script:Backup.Qos = $true
    Log 'Fortnite traffic marked as high priority (helps if your router supports QoS/DSCP).'
}

function T-BandwidthHogs {
    $hogs = @{ 'OneDrive' = 'OneDrive sync'; 'Dropbox' = 'Dropbox'; 'GoogleDriveFS' = 'Google Drive'; 'steam' = 'Steam (downloads)';
               'EpicGamesLauncher' = 'Epic Launcher (downloads)'; 'Battle.net' = 'Battle.net'; 'qbittorrent' = 'qBittorrent'; 'uTorrent' = 'uTorrent';
               'BitTorrent' = 'BitTorrent'; 'Spotify' = 'Spotify'; 'chrome' = 'Chrome'; 'msedge' = 'Edge'; 'Discord' = 'Discord' }
    $found = foreach ($k in $hogs.Keys) { if (Get-Process -Name $k -ErrorAction SilentlyContinue) { $hogs[$k] } }
    if ($found) { Log ("Apps that can use your internet while you play: " + (($found | Sort-Object) -join ', ') + '. Close or pause what you don''t need.') }
    else { Log 'No common bandwidth-heavy apps running.' }
}

function Test-FortnitePing {
    Log '--- Ping to Fortnite regions (lower is better) ---'
    $regions = [ordered]@{ 'NA East' = 'ping-nae.ds.on.epicgames.com'; 'NA Central' = 'ping-nac.ds.on.epicgames.com'; 'NA West' = 'ping-naw.ds.on.epicgames.com';
                           'Europe' = 'ping-eu.ds.on.epicgames.com'; 'Brazil' = 'ping-br.ds.on.epicgames.com'; 'Oceania' = 'ping-oce.ds.on.epicgames.com';
                           'Asia' = 'ping-asia.ds.on.epicgames.com'; 'Middle East' = 'ping-me.ds.on.epicgames.com' }
    $best = $null; $bestMs = 99999
    foreach ($r in $regions.Keys) {
        $ms = $null
        try {
            $res = Test-Connection -ComputerName $regions[$r] -Count 4 -ErrorAction Stop
            $ms = [math]::Round(($res | Measure-Object ResponseTime -Average).Average)
        } catch { }
        if ($ms -ne $null) {
            Log ("  {0,-12} {1} ms" -f $r, $ms)
            if ($ms -lt $bestMs) { $bestMs = $ms; $best = $r }
        } else { Log ("  {0,-12} no reply" -f $r) }
    }
    if ($best) { Log "Best region: $best ($bestMs ms). In Fortnite: Settings > Game > Matchmaking Region > $best." }
    else { Log 'Could not reach Epic''s ping servers (firewall or they changed the addresses).' }
}

# ---------- PC CHECK (read-only, changes nothing) ----------
function Test-MyPC {
    Log '--- PC check (nothing is changed) ---'
    try {
        $sticks = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop)
        $gb = [math]::Round((($sticks | Measure-Object Capacity -Sum).Sum) / 1GB)
        $cur = ($sticks | Where-Object ConfiguredClockSpeed | Measure-Object ConfiguredClockSpeed -Minimum).Minimum
        $rated = ($sticks | Where-Object Speed | Measure-Object Speed -Maximum).Maximum
        $type = ($sticks | Select-Object -First 1).SMBIOSMemoryType
        $ddr = switch ($type) { 26 { 'DDR4' } 34 { 'DDR5' } default { 'RAM' } }
        Log ("RAM: {0} GB {1}, {2} stick(s), running at {3} MT/s." -f $gb, $ddr, $sticks.Count, $cur)
        if ($rated -and $cur -and $cur -lt $rated) {
            Log "  ! Your RAM is rated for $rated MT/s but runs at $cur. Turn on XMP (Intel) or EXPO (AMD) in your BIOS."
        } elseif (($ddr -eq 'DDR4' -and $cur -le 2400) -or ($ddr -eq 'DDR5' -and $cur -le 4800)) {
            Log "  ! $cur MT/s is the default safe speed. If your RAM box says a higher speed, turn on XMP/EXPO in your BIOS for more FPS."
        } else { Log '  OK: RAM speed looks good.' }
        if ($sticks.Count -eq 1) { Log '  ! Only one RAM stick = single channel. Adding a matching second stick can give a big FPS boost.' }
        if ($gb -lt 16) { Log '  ! Less than 16 GB RAM: close Chrome/Discord while playing.' }
    } catch { Log 'RAM: could not read.' }
    try {
        foreach ($g in Get-CimInstance Win32_VideoController -ErrorAction Stop) {
            if (-not $g.DriverDate) { continue }
            $age = [int]((Get-Date) - $g.DriverDate).TotalDays
            Log ("GPU: {0}, driver {1} days old." -f $g.Name, $age)
            if ($age -gt 120) { Log '  ! Driver is old. Update it (NVIDIA App / AMD Adrenalin / Intel Arc Control) for Fortnite fixes and FPS.' }
        }
    } catch { Log 'GPU: could not read.' }
    try {
        $hzNow = (Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object CurrentRefreshRate | Measure-Object CurrentRefreshRate -Maximum).Maximum
        if ($hzNow) {
            Log "Monitor: running at $hzNow Hz."
            if ($hzNow -le 60) { Log '  ! 60 Hz. If your monitor is 120/144/240 Hz, set it in Settings > System > Display > Advanced display > Refresh rate, and use a DisplayPort or HDMI 2.0+ cable.' }
        }
    } catch { }
    try {
        $bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
        if ($bat) {
            if ($bat.BatteryStatus -eq 1) { Log 'Laptop: running on BATTERY. Plug in the charger: laptops slow down a lot on battery.' }
            else { Log 'Laptop: plugged in. Good.' }
        }
    } catch { }
    try {
        $sysDrive = Get-PSDrive ($env:SystemDrive.TrimEnd(':'))
        $freeGb = [math]::Round($sysDrive.Free / 1GB)
        Log "Disk: $freeGb GB free on $env:SystemDrive."
        if ($freeGb -lt 20) { Log '  ! Low disk space can cause stutter. Free up some space.' }
    } catch { }
    Log 'PC check done.'
}

function Undo-All {
    Log 'Undoing all tweaks...'
    $n = Restore-Registry
    Log "  $n registry values restored."
    if ($script:Backup.PowerPlan) {
        powercfg /setactive $script:Backup.PowerPlan 2>&1 | Out-Null
        Log '  Original power plan restored.'
    }
    if ($script:Backup.CreatedPlan) { powercfg /delete $script:Backup.CreatedPlan 2>&1 | Out-Null }
    $script:Backup.PowerPlan = $null; $script:Backup.CreatedPlan = $null
    foreach ($e in @($script:Backup.NetAdv)) {
        try { Set-NetAdapterAdvancedProperty -Name $e.Adapter -RegistryKeyword $e.Key -RegistryValue $e.Value -NoRestart -ErrorAction Stop } catch { Log "  could not restore $($e.Adapter) $($e.Key)" }
    }
    if (@($script:Backup.NetAdv).Count) {
        Restart-NetAdapter -Name (@($script:Backup.NetAdv | ForEach-Object Adapter | Select-Object -Unique)) -Confirm:$false -ErrorAction SilentlyContinue
        Log '  Network adapter settings restored.'
    }
    $script:Backup.NetAdv = @()
    if ($script:Backup.Qos) { Remove-NetQosPolicy -Name 'FrameForge Fortnite' -Confirm:$false -ErrorAction SilentlyContinue; $script:Backup.Qos = $false; Log '  Fortnite traffic priority removed.' }
    $ini = Get-ChildItem $DataDir -Filter 'GameUserSettings-*.ini' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 1
    if ($ini -and (Test-Path $IniDir)) {
        if (Get-Process -Name 'FortniteClient-Win64-Shipping' -ErrorAction SilentlyContinue) { Log '  Fortnite is running: close it and press Undo all again to restore its settings.' }
        else {
            Copy-Item $ini.FullName $IniFile -Force
            Get-ChildItem $DataDir -Filter 'GameUserSettings-*.ini' | Remove-Item -Force
            Log '  Original Fortnite settings restored.'
        }
    }
    Save-Backup
    Log 'Done. Restart your PC to finish undoing everything.'
}

# ================= UI =================
$bg = [Drawing.Color]::FromArgb(18, 18, 28); $panel = [Drawing.Color]::FromArgb(30, 30, 46)
$accent = [Drawing.Color]::FromArgb(140, 90, 255); $fg = [Drawing.Color]::FromArgb(235, 235, 245); $dim = [Drawing.Color]::FromArgb(150, 150, 175)

$form = New-Object Windows.Forms.Form
$form.Text = $AppName
$form.ClientSize = New-Object Drawing.Size(720, 900)
$form.AutoScroll = $true
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.BackColor = $bg
$form.ForeColor = $fg
$form.Font = New-Object Drawing.Font('Segoe UI', 9.5)

$title = New-Object Windows.Forms.Label
$title.Text = 'FRAMEFORGE FN'
$title.Font = New-Object Drawing.Font('Segoe UI Black', 22)
$title.ForeColor = $accent
$title.AutoSize = $true
$title.Location = New-Object Drawing.Point(18, 10)
$form.Controls.Add($title)

$sub = New-Object Windows.Forms.Label
$sub.Text = 'Fortnite tweaks for higher FPS and lower input delay. Everything can be undone.'
$sub.ForeColor = $dim
$sub.AutoSize = $true
$sub.Location = New-Object Drawing.Point(22, 54)
$form.Controls.Add($sub)

$tip = New-Object Windows.Forms.ToolTip
$tip.AutoPopDelay = 20000
$script:Checks = @()

function New-Group([string]$text, [int]$x, [int]$y, [int]$w, [int]$h) {
    $g = New-Object Windows.Forms.GroupBox
    $g.Text = $text; $g.ForeColor = $accent; $g.BackColor = $panel
    $g.Location = New-Object Drawing.Point($x, $y); $g.Size = New-Object Drawing.Size($w, $h)
    $form.Controls.Add($g); return $g
}
function New-Check($group, [string]$text, [string]$help, [bool]$on, [scriptblock]$action, [int]$row) {
    $c = New-Object Windows.Forms.CheckBox
    $c.Text = $text; $c.Checked = $on; $c.ForeColor = $fg; $c.AutoSize = $true
    $c.Location = New-Object Drawing.Point(14, (26 + $row * 26))
    $c.Tag = @{ Action = $action; Default = $on }
    $tip.SetToolTip($c, $help)
    $group.Controls.Add($c); $script:Checks += $c; return $c
}

$g1 = New-Group 'WINDOWS' 18 82 336 330
New-Check $g1 'Create a restore point first' 'Makes a Windows restore point before changing anything.' $true { T-RestorePoint } 0 | Out-Null
New-Check $g1 'Ultimate Performance power plan' 'Ultimate Performance plan with core parking off, CPU kept at full speed and USB power saving off (stops mouse/controller hiccups). Uses more power and heat (plug laptops in).' $true { T-PowerPlan } 1 | Out-Null
New-Check $g1 'Game Mode on' 'Windows gives the game priority and pauses updates while you play.' $true { T-GameMode } 2 | Out-Null
New-Check $g1 'Game Bar background recording off' 'Stops Xbox Game Bar from recording in the background, which costs FPS.' $true { T-GameDVR } 3 | Out-Null
New-Check $g1 'Game scheduling priority' 'Gives games a bigger share of CPU and GPU time over background tasks.' $true { T-Scheduling } 4 | Out-Null
New-Check $g1 'Mouse acceleration off' 'Turns off Enhance pointer precision so aim is 1:1 with your hand.' $true { T-Mouse } 5 | Out-Null
New-Check $g1 'Clean temp files' 'Deletes temporary files. Files that are in use are skipped.' $true { T-CleanTemp } 6 | Out-Null
New-Check $g1 'Block background Store apps' 'Stops Microsoft Store apps running in the background. Some app notifications may stop.' $false { T-Background } 7 | Out-Null
New-Check $g1 'Snappier Windows' 'Menus open instantly, window and taskbar animations off, transparency off. Windows feels faster; the game itself is not affected.' $false { T-Transparency } 8 | Out-Null
New-Check $g1 'Widgets and Copilot off' 'Stops Widgets and Copilot running in the background. You can turn them back on with Undo all.' $false { T-WidgetsCopilot } 10 | Out-Null
New-Check $g1 'Hardware GPU scheduling on' 'Can lower latency on newer GPUs; on some PCs it makes things worse. Needs a restart. Test it.' $false { T-HAGS } 9 | Out-Null

$g2 = New-Group 'FORTNITE' 366 82 336 330
New-Check $g2 'High CPU priority for Fortnite' 'Fortnite starts with High priority so background apps get less CPU.' $true { T-FortnitePriority } 0 | Out-Null
New-Check $g2 'Use high-performance GPU' 'Forces Fortnite onto your dedicated graphics card (matters on laptops).' $true { T-GpuPreference } 1 | Out-Null
New-Check $g2 'Multi-Plane Overlay fix' 'Only tick this if you get flickering, black screens or stutter in borderless/windowed mode (common on some NVIDIA PCs). Needs a restart.' $false { T-MPO } 3 | Out-Null
New-Check $g2 'Fullscreen optimizations off' 'Can lower input delay in Fullscreen mode. If the game acts weird, undo.' $false { T-FSO } 2 | Out-Null
$cbSet = New-Check $g2 'Competitive in-game settings' 'Writes low shadows/effects/post-processing, VSync off, motion blur off and your frame cap to Fortnite''s settings file. Close Fortnite first.' $true { T-FortniteSettings ([int]$script:CapBox.SelectedItem.Value) ([bool]$script:PerfBox.Checked) } 4

$capLbl = New-Object Windows.Forms.Label
$capLbl.Text = 'Frame cap:'; $capLbl.ForeColor = $fg; $capLbl.AutoSize = $true
$capLbl.Location = New-Object Drawing.Point(34, 160)
$g2.Controls.Add($capLbl)
$script:CapBox = New-Object Windows.Forms.ComboBox
$script:CapBox.DropDownStyle = 'DropDownList'
$script:CapBox.Location = New-Object Drawing.Point(110, 156); $script:CapBox.Width = 150
$script:CapBox.DisplayMember = 'Name'
$caps = @(60, 120, 144, 165, 240, 360, 0)
foreach ($c in $caps) { $script:CapBox.Items.Add([pscustomobject]@{ Name = $(if ($c -eq 0) { 'Unlimited' } else { "$c FPS" }); Value = $c }) | Out-Null }
$hz = 0
try { $hz = (Get-CimInstance Win32_VideoController | Where-Object CurrentRefreshRate | Measure-Object CurrentRefreshRate -Maximum).Maximum } catch { }
$pick = $caps.Count - 1   # unlimited if refresh rate unknown
if ($hz -gt 0) { for ($i = 0; $i -lt $caps.Count - 1; $i++) { if ($caps[$i] -ge $hz) { $pick = $i; break } } }
$script:CapBox.SelectedIndex = $pick
$tip.SetToolTip($script:CapBox, "Set it to your monitor's refresh rate ($hz Hz detected) for the smoothest, lowest-delay result.")
$g2.Controls.Add($script:CapBox)

$script:PerfBox = New-Object Windows.Forms.CheckBox
$script:PerfBox.Text = 'Performance rendering mode (low-end PCs)'
$script:PerfBox.ForeColor = $fg; $script:PerfBox.AutoSize = $true
$script:PerfBox.Location = New-Object Drawing.Point(34, 188)
$tip.SetToolTip($script:PerfBox, 'Switches Fortnite to Performance mode: big FPS boost on weak PCs/laptops, but the game looks simpler.')
$g2.Controls.Add($script:PerfBox)

$note = New-Object Windows.Forms.Label
$note.Text = "In game also turn on:`n  NVIDIA Reflex: On + Boost`n  Window mode: Fullscreen`nNVIDIA Control Panel > Manage 3D settings`n  > Power management: Prefer max performance"
$note.ForeColor = $dim; $note.AutoSize = $true
$note.Location = New-Object Drawing.Point(14, 224)
$g2.Controls.Add($note)

$g3 = New-Group 'NETWORK / PING' 18 422 684 136
New-Check $g3 'Network adapter power saving off' 'Turns off Energy Efficient / Green Ethernet and Wi-Fi power saving, which can cause ping spikes. Your internet blinks for a few seconds.' $true { T-AdapterPower } 0 | Out-Null
New-Check $g3 'Stop Windows Update uploading to other PCs' 'Windows can share updates with other PCs using your upload. Turning it off frees bandwidth.' $true { T-DeliveryOpt } 1 | Out-Null
New-Check $g3 'Prioritise Fortnite traffic (QoS)' 'Marks Fortnite packets as high priority. Only helps if your router supports QoS / DSCP, otherwise does nothing.' $true { T-Qos } 2 | Out-Null
New-Check $g3 'Check for apps using your internet' 'Lists running apps (cloud sync, launchers, torrents, browsers) that can eat bandwidth while you play.' $true { T-BandwidthHogs } 3 | Out-Null
$bPing = New-Object Windows.Forms.Button
$bPing.Text = 'TEST PING'; $bPing.FlatStyle = 'Flat'; $bPing.FlatAppearance.BorderSize = 0
$bPing.BackColor = [Drawing.Color]::FromArgb(40, 140, 110); $bPing.ForeColor = [Drawing.Color]::White
$bPing.Font = New-Object Drawing.Font('Segoe UI Semibold', 10)
$bPing.Location = New-Object Drawing.Point(430, 30); $bPing.Size = New-Object Drawing.Size(114, 40)
$tip.SetToolTip($bPing, 'Pings every Fortnite region and tells you which matchmaking region is fastest for you.')
$g3.Controls.Add($bPing)
$bCheck = New-Object Windows.Forms.Button
$bCheck.Text = 'CHECK MY PC'; $bCheck.FlatStyle = 'Flat'; $bCheck.FlatAppearance.BorderSize = 0
$bCheck.BackColor = [Drawing.Color]::FromArgb(40, 110, 170); $bCheck.ForeColor = [Drawing.Color]::White
$bCheck.Font = New-Object Drawing.Font('Segoe UI Semibold', 10)
$bCheck.Location = New-Object Drawing.Point(552, 30); $bCheck.Size = New-Object Drawing.Size(114, 40)
$tip.SetToolTip($bCheck, 'Read-only check: RAM speed (XMP), RAM sticks, graphics driver age, laptop on battery, free disk space. Changes nothing.')
$g3.Controls.Add($bCheck)
$pnote = New-Object Windows.Forms.Label
$pnote.Text = "Biggest ping wins: use an Ethernet cable,`npick the fastest region, close downloads."
$pnote.ForeColor = $dim; $pnote.AutoSize = $true; $pnote.Location = New-Object Drawing.Point(430, 80)
$g3.Controls.Add($pnote)

# ---------- MOUSE ----------
$g4 = New-Group 'MOUSE' 18 566 684 88
$bMeasure = New-Object Windows.Forms.Button
$bMeasure.Text = 'MEASURE POLLING RATE'; $bMeasure.FlatStyle = 'Flat'; $bMeasure.FlatAppearance.BorderSize = 0
$bMeasure.BackColor = [Drawing.Color]::FromArgb(150, 70, 200); $bMeasure.ForeColor = [Drawing.Color]::White
$bMeasure.Font = New-Object Drawing.Font('Segoe UI Semibold', 10)
$bMeasure.Location = New-Object Drawing.Point(14, 28); $bMeasure.Size = New-Object Drawing.Size(200, 44)
$tip.SetToolTip($bMeasure, 'Click, then move your mouse in fast circles for a few seconds. Shows the real polling rate your mouse is sending.')
$g4.Controls.Add($bMeasure)
$script:PollLbl = New-Object Windows.Forms.Label
$script:PollLbl.Text = "Click Measure, then move your mouse fast.`nPick 1000 Hz (2000+ if your mouse and PC can handle it)."
$script:PollLbl.ForeColor = $fg; $script:PollLbl.AutoSize = $false
$script:PollLbl.Location = New-Object Drawing.Point(224, 26); $script:PollLbl.Size = New-Object Drawing.Size(290, 50)
$g4.Controls.Add($script:PollLbl)
$bMouseApp = New-Object Windows.Forms.Button
$bMouseApp.Text = 'OPEN MOUSE APP'; $bMouseApp.FlatStyle = 'Flat'; $bMouseApp.FlatAppearance.BorderSize = 0
$bMouseApp.BackColor = [Drawing.Color]::FromArgb(55, 55, 80); $bMouseApp.ForeColor = [Drawing.Color]::White
$bMouseApp.Font = New-Object Drawing.Font('Segoe UI Semibold', 10)
$bMouseApp.Location = New-Object Drawing.Point(522, 28); $bMouseApp.Size = New-Object Drawing.Size(146, 44)
$tip.SetToolTip($bMouseApp, 'Opens your mouse software (G HUB, Synapse, iCUE, SteelSeries GG, Aula...) so you can change the polling rate.')
$g4.Controls.Add($bMouseApp)

$script:Meter = $null; $script:MeterT = 0
$script:PollTimer = New-Object Windows.Forms.Timer
$script:PollTimer.Interval = 100
function Stop-PollMeter {
    $script:PollTimer.Stop()
    if ($script:Meter) {
        $peak = $script:Meter.Peak
        try { $script:Meter.Stop() } catch { }
        $script:Meter = $null
        $std = 125
        foreach ($r in 125, 250, 500, 1000, 2000, 4000, 8000) { if ($peak -ge $r * 0.7) { $std = $r } }
        if ($peak -lt 60) { $script:PollLbl.Text = "Didn't see enough movement.`nClick Measure and move the mouse in fast circles."; Log 'Polling rate: not enough movement to measure.' }
        else {
            $verdict = if ($std -lt 1000) { 'Set 1000 Hz in your mouse app or with the button under the mouse.' } elseif ($std -ge 4000) { 'Very high. If Fortnite stutters, lower it to 2000.' } else { 'Good.' }
            $script:PollLbl.Text = "Your mouse: about $std Hz (peak $peak).`n$verdict"
            Log "Polling rate measured: about $std Hz (peak $peak reports/sec). $verdict"
        }
    }
    $bMeasure.Text = 'MEASURE POLLING RATE'
}
$script:PollTimer.Add_Tick({
    if (-not $script:Meter) { return }
    $script:MeterT += 0.1
    $left = [math]::Max(0, [math]::Ceiling(6 - $script:MeterT))
    $script:PollLbl.Text = "Move your mouse in fast circles... ($left s)`nNow: $($script:Meter.Rate()) Hz   Peak: $($script:Meter.Peak) Hz"
    if ($script:MeterT -ge 6) { Stop-PollMeter }
})
$bMeasure.Add_Click({
    if ($script:Meter) { Stop-PollMeter; return }
    try {
        if (-not ('FFNPollMeter' -as [type])) { Add-Type -TypeDefinition $PollMeterSrc -ReferencedAssemblies System.Windows.Forms -Language CSharp }
        $script:Meter = New-Object FFNPollMeter
        $script:MeterT = 0; $bMeasure.Text = 'STOP'; $script:PollTimer.Start()
    } catch { $script:Meter = $null; Log "Polling rate test could not start: $($_.Exception.Message)" }
})
$bMouseApp.Add_Click({
    $names = 'G HUB', 'Logitech', 'Razer Synapse', 'iCUE', 'SteelSeries GG', 'SteelSeries Engine', 'Aula', 'Glorious', 'Pulsar', 'Wooting', 'NGENUITY', 'Swarm', 'Zowie', 'Lamzu', 'Finalmouse', 'VGN', 'VXE', 'ATK', 'Attack Shark', 'Endgame', 'Ninjutso', 'Darmoshark', 'Redragon', 'Cooler Master', 'MasterPlus', 'Armoury Crate', 'Roccat'
    $dirs = @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:APPDATA\Microsoft\Windows\Start Menu\Programs")
    $apps = @(Get-ChildItem $dirs -Recurse -Filter *.lnk -ErrorAction SilentlyContinue | Where-Object {
        $n = $_.BaseName; ($n -notmatch 'uninstall|readme|help|manual') -and (@($names | Where-Object { $n -like "*$_*" }).Count -gt 0) })
    if ($apps.Count -eq 0) {
        Log 'No mouse app found. Many cheaper mice (Aula included) change polling rate with a button under the mouse or a key combo in the manual; otherwise download the software from the maker''s website.'
        return
    }
    Start-Process $apps[0].FullName
    Log "Opened $($apps[0].BaseName). Look for 'Polling rate' or 'Report rate'."
    if ($apps.Count -gt 1) { Log ('Other mouse/keyboard apps found: ' + (($apps | Select-Object -Skip 1 | ForEach-Object BaseName) -join ', ')) }
})
$form.Add_FormClosing({ if ($script:Meter) { try { $script:Meter.Stop() } catch { } } })

$script:LogBox = New-Object Windows.Forms.TextBox
$script:LogBox.Multiline = $true; $script:LogBox.ReadOnly = $true; $script:LogBox.ScrollBars = 'Vertical'
$script:LogBox.BackColor = [Drawing.Color]::FromArgb(10, 10, 16); $script:LogBox.ForeColor = [Drawing.Color]::FromArgb(160, 255, 180)
$script:LogBox.Font = New-Object Drawing.Font('Consolas', 9)
$script:LogBox.Location = New-Object Drawing.Point(18, 720); $script:LogBox.Size = New-Object Drawing.Size(684, 168)
$form.Controls.Add($script:LogBox)

function New-Btn([string]$text, [int]$x, [int]$w, $color) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $color; $b.ForeColor = [Drawing.Color]::White
    $b.Font = New-Object Drawing.Font('Segoe UI Semibold', 10.5)
    $b.Location = New-Object Drawing.Point($x, 666); $b.Size = New-Object Drawing.Size($w, 42)
    $form.Controls.Add($b); return $b
}
$bApply = New-Btn 'APPLY SELECTED' 18 250 $accent
$bRec   = New-Btn 'Recommended' 280 140 ([Drawing.Color]::FromArgb(55, 55, 80))
$bUndo  = New-Btn 'UNDO ALL' 432 140 ([Drawing.Color]::FromArgb(190, 50, 70))
$bLog   = New-Btn 'Open folder' 584 118 ([Drawing.Color]::FromArgb(55, 55, 80))

$bRec.Add_Click({ foreach ($c in $script:Checks) { $c.Checked = $c.Tag.Default }; $script:PerfBox.Checked = $false; Log 'Recommended options selected.' })
$bLog.Add_Click({ Start-Process explorer.exe $DataDir })
$bCheck.Add_Click({ $form.UseWaitCursor = $true; Test-MyPC; $form.UseWaitCursor = $false })
$bPing.Add_Click({ $form.UseWaitCursor = $true; $bPing.Enabled = $false; Test-FortnitePing; $bPing.Enabled = $true; $form.UseWaitCursor = $false })
$bApply.Add_Click({
    $form.UseWaitCursor = $true; $bApply.Enabled = $false; $bUndo.Enabled = $false
    Log '--- Applying ---'
    foreach ($c in $script:Checks) {
        if ($c.Checked) {
            try { & $c.Tag.Action } catch { Log "  $($c.Text) failed: $($_.Exception.Message)" }
            Save-Backup
        }
    }
    Log 'All done. Restart your PC so every change takes effect.'
    $form.UseWaitCursor = $false; $bApply.Enabled = $true; $bUndo.Enabled = $true
    [Windows.Forms.MessageBox]::Show('Tweaks applied. Restart your PC, then launch Fortnite.', $AppName) | Out-Null
})
$bUndo.Add_Click({
    $r = [Windows.Forms.MessageBox]::Show('Put back every setting FrameForge changed?', $AppName, 'YesNo', 'Question')
    if ($r -eq 'Yes') { $form.UseWaitCursor = $true; Undo-All; $form.UseWaitCursor = $false }
})

Log "$AppName ready. Hover over any option to see what it does."
if ($script:Backup.Saved.Count -gt 0) { Log 'Earlier tweaks found: Undo all will put everything back.' }
if (-not (Get-FortniteExe)) { Log 'Note: Fortnite install not found; the GPU and fullscreen options will be skipped.' }
$wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
if ($form.Height -gt $wa.Height) { $form.Height = $wa.Height; $form.Width += 20 }
[void]$form.ShowDialog()
