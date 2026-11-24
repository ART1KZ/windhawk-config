<#
.SYNOPSIS
    Measures windows-animations-drr frame pacing with the mod's own telemetry.
.DESCRIPTION
    -Mode enable   turns on diagnostics.performance_telemetry and the mod's log output (UAC).
    -Mode run      opens real windows (File Explorer, Edge, a classic Win32 app), minimizes, restores
                   and closes them, captures the mod's log (OutputDebugString) and prints one row per
                   animation. Needs telemetry enabled. Windows flash on screen for about a minute.
    -Mode disable  turns telemetry and log output off again (UAC).
    A frame is "late" when it took longer than one refresh interval. "missed" compares presented frames
    with what the display could show in the animation's real duration.
    -Raw <path> also saves every captured log line.
#>
[CmdletBinding()]
param(
    [ValidateSet('enable', 'run', 'disable')][string]$Mode = 'run',
    [int]$Rounds = 3,
    [string[]]$Targets = @('explorer', 'edge', 'classic'),
    [string]$Raw,
    [switch]$Elevated,
    [string]$LogPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Windhawk.Common.ps1"
$modKey = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods\local@windows-animations-drr'

if ($Mode -ne 'run') {
    $value = if ($Mode -eq 'enable') { 1 } else { 0 }
    if (-not (Test-IsAdministrator)) {
        $log = Join-Path ([IO.Path]::GetTempPath()) 'windhawk-bench-telemetry.log'
        Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
        $childArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Mode', $Mode, '-Elevated', '-LogPath', $log)
        try {
            $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -WindowStyle Hidden `
                -ArgumentList (($childArgs | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' ')
        }
        catch { Write-Host 'Administrator rights were refused; nothing was changed.'; exit 5 }
        if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log | Write-Host }
        exit $p.ExitCode
    }
    try {
        New-ItemProperty -LiteralPath "$modKey\Settings" -Name 'diagnostics.performance_telemetry' -PropertyType DWord -Value $value -Force | Out-Null
        New-ItemProperty -LiteralPath $modKey -Name 'LoggingEnabled' -PropertyType DWord -Value $value -Force | Out-Null
        $now = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        New-ItemProperty -LiteralPath $modKey -Name 'SettingsChangeTime' -PropertyType DWord -Value $now -Force | Out-Null
        $message = "Telemetry and log output: $value"
        $code = 0
    }
    catch { $message = "FAILED: $($_.Exception.Message)"; $code = 7 }
    if ($LogPath) { Set-Content -LiteralPath $LogPath -Value $message }
    Write-Host $message
    exit $code
}

if ((Get-ItemProperty -LiteralPath "$modKey\Settings").'diagnostics.performance_telemetry' -ne 1) {
    Write-Host 'Telemetry is off. Run with -Mode enable first.'
    exit 2
}

Add-Type @"
using System; using System.Text; using System.Threading; using System.Runtime.InteropServices;
using System.Collections.Generic; using System.IO.MemoryMappedFiles;
public static class WhDebugLog {
    static volatile bool stop; static Thread thread;
    public static List<string> Lines = new List<string>();
    public static string Error;
    public static void Start() {
        stop = false;
        thread = new Thread(() => {
            try {
                bool c1, c2;
                using (var ready = new EventWaitHandle(false, EventResetMode.AutoReset, "DBWIN_BUFFER_READY", out c1))
                using (var data = new EventWaitHandle(false, EventResetMode.AutoReset, "DBWIN_DATA_READY", out c2))
                using (var map = MemoryMappedFile.CreateOrOpen("DBWIN_BUFFER", 4096))
                using (var view = map.CreateViewAccessor(0, 4096)) {
                    var buffer = new byte[4092];
                    while (!stop) {
                        ready.Set();
                        if (!data.WaitOne(200)) continue;
                        view.ReadArray(4, buffer, 0, buffer.Length);
                        int n = Array.IndexOf(buffer, (byte)0); if (n < 0) n = buffer.Length;
                        string s = Encoding.Default.GetString(buffer, 0, n).TrimEnd();
                        if (s.IndexOf("windows-animations", StringComparison.Ordinal) < 0) continue;
                        lock (Lines) Lines.Add(DateTime.Now.ToString("HH:mm:ss.fff") + " " + s);
                    }
                }
            } catch (Exception e) { Error = e.Message; }
        });
        thread.IsBackground = true; thread.Start();
    }
    public static void Stop() { stop = true; if (thread != null) thread.Join(2000); }
}
public static class WhBenchWin {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int hh, uint f);
    public struct RECT { public int L, T, R, B; }
    public static List<IntPtr> Find(string cls) {
        var found = new List<IntPtr>();
        EnumWindows((h, l) => {
            if (!IsWindowVisible(h)) return true;
            var s = new StringBuilder(128); GetClassName(h, s, 128);
            RECT r; GetWindowRect(h, out r);
            if (s.ToString() == cls && r.R - r.L > 300 && r.B - r.T > 200) found.Add(h);
            return true;
        }, IntPtr.Zero);
        return found;
    }
}
"@

$WM_SYSCOMMAND = 0x112; $SC_MINIMIZE = 0xF020; $SC_RESTORE = 0xF120; $SC_CLOSE = 0xF060
$edge = Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'
$specs = @{
    explorer = @{ Class = 'CabinetWClass'; Exe = 'explorer.exe'; Args = "$env:WINDIR" }
    edge     = @{ Class = 'Chrome_WidgetWin_1'; Exe = $edge; Args = '--new-window about:blank' }
    classic  = @{ Class = '#32770'; Exe = 'msinfo32.exe'; Args = '' }
}

function Open-TestWindow($spec) {
    $before = [WhBenchWin]::Find($spec.Class)
    if ($spec.Args) { Start-Process -FilePath $spec.Exe -ArgumentList $spec.Args } else { Start-Process -FilePath $spec.Exe }
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 250
        foreach ($h in [WhBenchWin]::Find($spec.Class)) { if ($before -notcontains $h) { return $h } }
    }
    return [IntPtr]::Zero
}

function Invoke-Cycle($h, [string]$label) {
    for ($r = 0; $r -lt $Rounds; $r++) {
        [void][WhBenchWin]::SetForegroundWindow($h); Start-Sleep -Milliseconds 300
        [void][WhBenchWin]::PostMessageW($h, $WM_SYSCOMMAND, [IntPtr]$SC_MINIMIZE, [IntPtr]::Zero); Start-Sleep -Milliseconds 1200
        [void][WhBenchWin]::PostMessageW($h, $WM_SYSCOMMAND, [IntPtr]$SC_RESTORE, [IntPtr]::Zero); Start-Sleep -Milliseconds 1200
    }
}

$benchStart = Get-Date
# powershell -File passes "-Targets a,b" as one string.
$Targets = @($Targets | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
[WhDebugLog]::Start(); Start-Sleep -Milliseconds 400
foreach ($name in $Targets) {
    $spec = $specs[$name]
    if (-not $spec) { Write-Host "Unknown target '$name'."; continue }
    $h = Open-TestWindow $spec
    if ($h -eq [IntPtr]::Zero) { Write-Host "No window appeared for '$name'."; continue }
    Start-Sleep -Milliseconds 1500
    [void][WhBenchWin]::ShowWindow($h, 1)
    [void][WhBenchWin]::SetWindowPos($h, [IntPtr]::Zero, 200, 120, 1400, 900, 0x0014)
    Start-Sleep -Milliseconds 700
    Invoke-Cycle $h "$name normal"
    [void][WhBenchWin]::ShowWindow($h, 3); Start-Sleep -Milliseconds 1200
    Invoke-Cycle $h "$name maximized"
    [void][WhBenchWin]::PostMessageW($h, $WM_SYSCOMMAND, [IntPtr]$SC_CLOSE, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 1800
}
[WhDebugLog]::Stop()
# "explorer.exe <path>" leaves one "explorer.exe /factory ... -Embedding" process per launch
# (about 220 MB each, every mod loaded). Stop the ones this run created.
Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" |
    Where-Object { $_.CommandLine -match '/factory' -and $_.CreationDate -ge $benchStart } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
if ([WhDebugLog]::Error) { Write-Host "Log capture failed: $([WhDebugLog]::Error)" }
$lines = [WhDebugLog]::Lines.ToArray()
if ($Raw) { Set-Content -LiteralPath $Raw -Value $lines -Encoding UTF8 }

$rows = foreach ($line in $lines) {
    if ($line -notmatch 'Perf summary') { continue }
    $kv = @{}
    foreach ($m in [regex]::Matches($line, '(\w+)=(\S+)')) { $kv[$m.Groups[1].Value] = $m.Groups[2].Value }
    $hz = [double]$kv['refresh_hz']; $interval = 1000.0 / [Math]::Max($hz, 1)
    $presented = [int](($kv['frames'] -split '/')[0])
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $total = [double]::Parse($kv['total_ms'], $inv); $first = [double]::Parse($kv['first_ms'], $inv)
    $possible = [Math]::Max(1, [Math]::Floor(($total - $first) / $interval))
    [pscustomobject]@{
        kind     = $kv['kind']
        renderer = '{0}/{1}' -f $kv['renderer'], $kv['presenter']
        hz       = [int]$hz
        source   = $kv['source']
        first_ms = [Math]::Round($first, 1)
        frames   = $presented
        missed   = [Math]::Max(0, $possible - $presented)
        avg_ms   = [Math]::Round([double]::Parse($kv['avg_frame_ms'], $inv), 2)
        worst_ms = [Math]::Round([double]::Parse($kv['worst_frame_ms'], $inv), 2)
        late     = [double]::Parse($kv['worst_frame_ms'], $inv) -gt $interval
        wait_ms  = [Math]::Round([double]::Parse($kv['pace_wait_ms'], $inv), 2)
        total_ms = [Math]::Round($total)
        target   = [int][double]::Parse($kv['target_ms'], $inv)
        status   = $kv['status']
    }
}
Write-Host ("Captured {0} mod log lines, {1} animations." -f $lines.Count, @($rows).Count)
$rows | Format-Table -AutoSize | Out-String -Width 220 | Write-Host
$rows | Group-Object kind, renderer | ForEach-Object {
    $g = $_.Group
    '{0,-28} n={1,-3} first {2,6:N1} ms  avg frame {3,5:N2} ms  worst {4,6:N2} ms  missed/anim {5:N1}  late anims {6}' -f $_.Name, $g.Count,
        ($g | Measure-Object first_ms -Average).Average, ($g | Measure-Object avg_ms -Average).Average,
        ($g | Measure-Object worst_ms -Maximum).Maximum, ($g | Measure-Object missed -Average).Average, @($g | Where-Object late).Count
} | Write-Host
