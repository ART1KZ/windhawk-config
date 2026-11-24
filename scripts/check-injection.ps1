<#
.SYNOPSIS
    Lists open app windows and shows whether the Windhawk engine and a mod are loaded in each, and why not.
.DESCRIPTION
    Windhawk 1.7.3 gets into a process in one of two ways:
      - at launch, from a parent process that already has the engine (Explorer, Start, the taskbar);
      - later, from its 32-bit background process (after a Windhawk restart, or when the parent has no
        engine, e.g. a terminal from the exclusion list).
    The second way fails for Chromium and Electron apps (Edge, Discord, Claude, ChatGPT, VS Code, ...):
    they reserve all memory below 4 GB, and a 32-bit process can only allocate there in a 64-bit target
    (VirtualAllocEx -> ERROR_NOT_ENOUGH_MEMORY, see docs\research\chromium-injection.md). Such apps stay
    without mods until they are relaunched from Start or the taskbar.
    Read-only: changes nothing. Windows of elevated programs need an elevated run to be checked.
    Exit codes: 0 nothing to relaunch, 1 some windows need a relaunch (listed with "relaunch").
#>
[CmdletBinding()]
param(
    [string]$ModId = 'local@windows-animations-drr'
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Windhawk.Common.ps1"

if (-not ('WhWindows' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class WhWindows {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int index);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int value, int size);
    // Windows that get a taskbar button: visible, titled, not cloaked, unowned and not a tool window
    // (or WS_EX_APPWINDOW). Returns "pid<TAB>title" lines.
    public static List<string> AppWindows() {
        var result = new List<string>();
        EnumWindows((h, l) => {
            if (!IsWindowVisible(h)) return true;
            int ex = GetWindowLong(h, -20);
            bool tool = (ex & 0x80) != 0, app = (ex & 0x40000) != 0;
            if (!((GetWindow(h, 4) == IntPtr.Zero && !tool) || app)) return true;
            int cloaked;
            if (DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
            var title = new StringBuilder(256);
            if (GetWindowText(h, title, title.Capacity) == 0) return true;
            uint pid;
            GetWindowThreadProcessId(h, out pid);
            result.Add(pid + "\t" + title);
            return true;
        }, IntPtr.Zero);
        return result;
    }
}
'@
}

$paths = Get-WindhawkPaths
$settings = Get-WindhawkEngineSettings -RegistryKey $paths.RegistryKey
$modKey = "Registry::$($paths.RegistryKey)\Engine\Mods\$ModId"
$mod = Get-ItemProperty -LiteralPath $modKey -ErrorAction SilentlyContinue
$modDll = if ($mod) { [IO.Path]::GetFileNameWithoutExtension($mod.LibraryFileName) } else { $null }

$windows = [WhWindows]::AppWindows() | ForEach-Object { $pidText, $title = $_ -split "`t", 2; [pscustomobject]@{ Id = [int]$pidText; Title = $title } }
$rows = foreach ($group in ($windows | Group-Object Id)) {
    $processId = [int]$group.Name
    if ($processId -eq $PID) { continue }
    $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
    if (-not $process) { continue }
    $path = try { $process.Path } catch { $null }

    $modules = $null
    try { $modules = @($process.Modules | ForEach-Object ModuleName) } catch { }

    $status = 'ok'; $reason = ''
    if ($null -eq $modules -or $modules.Count -eq 0) {
        $status = 'unknown'; $reason = 'cannot read modules (elevated program?): run this script as administrator'
    }
    elseif ($modules -notcontains 'windhawk.dll') {
        $excluded = if ($path) { Get-WindhawkExclusionReason -Path $path -Settings $settings } else { $null }
        if ($excluded) { $status = 'excluded'; $reason = $excluded }
        else {
            $status = 'relaunch'
            $reason = switch (Test-Low4GBAvailable -ProcessId $processId) {
                $false { 'no free memory below 4 GB (Chromium/Electron), Windhawk can only inject at launch: relaunch from Start or the taskbar' }
                default { 'no Windhawk engine (started before Windhawk or from a parent without it): relaunch from Start or the taskbar' }
            }
        }
    }
    elseif (-not $mod) { $status = 'no mod'; $reason = "mod $ModId is not installed" }
    elseif ($mod.Disabled) { $status = 'no mod'; $reason = "mod $ModId is disabled" }
    elseif (-not ($modules | Where-Object { $_ -like "$modDll*" })) {
        $status = 'no mod'
        $reason = if ($path -and (Test-WindhawkPathMatch $path $mod.Exclude) -and -not (Test-WindhawkPathMatch $path $settings.Include)) { "excluded by the process list of $ModId" } else { "$ModId did not load here (check its log in Windhawk)" }
    }

    $title = $group.Group[0].Title -replace '\s+', ' '
    [pscustomobject]@{
        Status = $status
        Name   = $process.ProcessName
        PID    = $processId
        Window = $title.Substring(0, [Math]::Min(40, $title.Length))
        Reason = $reason
    }
}

Write-Host "Windhawk injection check, mod: $ModId"
$rows | Sort-Object @{ Expression = { @('relaunch', 'unknown', 'no mod', 'excluded', 'ok').IndexOf($_.Status) } }, Name |
    Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host
$relaunch = @($rows | Where-Object Status -eq 'relaunch')
if ($relaunch.Count) {
    Write-Host ("Relaunch from Start or the taskbar: " + (($relaunch | ForEach-Object Name | Sort-Object -Unique) -join ', '))
    exit 1
}
Write-Host 'Nothing to relaunch.'
exit 0
