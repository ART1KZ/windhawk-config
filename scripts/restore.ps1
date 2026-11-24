<#
.SYNOPSIS
    Restores Windhawk from a backup made by backup.ps1 (built-in tools only).
.DESCRIPTION
    Checks run first, without admin rights: Windhawk installed, windhawk.reg present, every mod's
    LibraryFileName DLL present for its Architecture. Then (elevated through UAC, output logged
    and shown in the original window):
      1. windhawk.exe -exit -wait and Stop-Service Windhawk (UI, editor and engine closed).
      2. reg delete ...\Engine\Mods\<id>\Settings for the mods in the backup, so array settings
         are replaced instead of merged. Mods installed after the backup keep their keys.
      3. reg import windhawk.reg.
      4. robocopy /E of ModsSource, Engine\Mods, Engine\ModsWritable, EditorWorkspace (never /MIR).
      5. Start-Service Windhawk (also in finally, whatever failed).
      6. Checks that every mod in the live registry has its DLL.
    windhawk.ini is not restored: it describes the install, not your mods.
    -DryRun prints the exact commands and changes nothing.
    Exit codes: 0 ok, 3 Windhawk could not be stopped (nothing restored), 4 backup incomplete,
                5 UAC refused, 6 Windhawk not installed, 7 failed midway, 8 restored but DLLs missing.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BackupPath,
    [switch]$DryRun,
    [string]$WindhawkInstallDir,
    [string]$LogPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Windhawk.Common.ps1"

$exitMessages = @{
    0 = 'Restore finished.'
    3 = 'Windhawk could not be stopped; nothing was restored.'
    4 = 'Backup is incomplete; nothing was restored.'
    5 = 'Administrator rights were refused; nothing was restored.'
    6 = 'Windhawk is not installed; install it first, then run restore again.'
    7 = 'Restore failed midway; see the log above. The Windhawk service was started again.'
    8 = 'Restore finished, but some mods have no DLL; see the list above.'
}

$BackupPath = Resolve-FullPath $BackupPath
if ($WindhawkInstallDir) { $WindhawkInstallDir = Resolve-FullPath $WindhawkInstallDir }
$paths = if ($WindhawkInstallDir) { Get-WindhawkPaths -InstallDir $WindhawkInstallDir } else { Get-WindhawkPaths }
$exe = Join-Path $paths.InstallDir 'windhawk.exe'
if (-not (Test-Path -LiteralPath $exe)) { Write-Host "Not found: $exe"; Write-Host $exitMessages[6]; exit 6 }

$reg = Join-Path $BackupPath 'windhawk.reg'
if (-not (Test-Path -LiteralPath $reg)) { Write-Host "Not found: $reg"; Write-Host $exitMessages[4]; exit 4 }
$missing = @(Test-WindhawkBackup -BackupPath $BackupPath)
if ($missing.Count -gt 0) {
    Write-Host "DLL missing in the backup for: $($missing -join ', ')"
    Write-Host $exitMessages[4]
    exit 4
}
Write-Host 'Backup integrity: every mod DLL is present.'

# ---- The plan: the same text is printed by -DryRun and executed by a real run ----
$steps = New-Object System.Collections.Generic.List[object]
function Add-Step {
    param([string]$Text, [scriptblock]$Action)
    $steps.Add([pscustomobject]@{ Text = $Text; Action = $Action })
}
function Join-CommandLine { param([string[]]$Parts) ($Parts | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' ' }

$script:FailCode = 7
Add-Step "$(Join-CommandLine @($exe)) -exit -wait" {
    Invoke-NativeCommand -FilePath $exe -Arguments @('-exit', '-wait') | Out-Null
}.GetNewClosure()
Add-Step 'Stop-Service Windhawk' {
    if (Get-Service -Name Windhawk -ErrorAction SilentlyContinue) {
        try { Stop-Service -Name Windhawk -Force } catch { Write-Host "Stop-Service: $($_.Exception.Message)" }
    }
    Get-Process -Name windhawk -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    $svc = Get-Service -Name Windhawk -ErrorAction SilentlyContinue
    if (($svc -and $svc.Status -ne 'Stopped') -or (Get-Process -Name windhawk -ErrorAction SilentlyContinue)) {
        $script:FailCode = 3
        throw 'Windhawk is still running.'
    }
}
foreach ($entry in Get-ModRegistryEntries -RegFile $reg) {
    $settingsKey = "HKLM\SOFTWARE\Windhawk\Engine\Mods\$($entry.ModId)\Settings"
    Add-Step "reg delete $(Join-CommandLine @($settingsKey)) /f" {
        if (Test-Path -LiteralPath "Registry::$settingsKey") {
            $r = Invoke-NativeCommand -FilePath 'reg.exe' -Arguments @('delete', $settingsKey, '/f')
            if ($r.ExitCode -ne 0) { throw "reg delete $settingsKey failed ($($r.ExitCode)): $($r.Output)" }
        }
    }.GetNewClosure()
}
Add-Step "reg import $(Join-CommandLine @($reg))" {
    $r = Invoke-NativeCommand -FilePath 'reg.exe' -Arguments @('import', $reg)
    if ($r.ExitCode -ne 0) { throw "reg import failed ($($r.ExitCode)): $($r.Output)" }
}.GetNewClosure()
foreach ($dir in 'ModsSource', 'Engine\Mods', 'Engine\ModsWritable', 'EditorWorkspace') {
    $src = Join-Path $BackupPath $dir
    if (-not (Test-Path -LiteralPath $src)) { continue }
    $robocopyArgs = @($src, (Join-Path $paths.AppData $dir), '/E', '/XD', 'mod-status', 'mod-task', '/R:1', '/W:1', '/NFL', '/NDL', '/NJH', '/NJS', '/NP')
    Add-Step "robocopy $(Join-CommandLine $robocopyArgs)" {
        $r = Invoke-NativeCommand -FilePath 'robocopy.exe' -Arguments $robocopyArgs
        if ($r.ExitCode -ge 8) { throw "robocopy $($robocopyArgs[0]) failed ($($r.ExitCode)): $($r.Output)" }
    }.GetNewClosure()
}
Add-Step 'Start-Service Windhawk' {
    if (Get-Service -Name Windhawk -ErrorAction SilentlyContinue) { Start-Service -Name Windhawk }
}

if ($DryRun) {
    foreach ($s in $steps) { Write-Host "[dry-run] $($s.Text)" }
    Write-Host 'Dry run finished; nothing was changed.'
    exit 0
}

# ---- Not elevated: re-run elevated, then show its log and result here ----
if (-not (Test-IsAdministrator)) {
    $log = Join-Path ([IO.Path]::GetTempPath()) ('windhawk-restore-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
    $childArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-BackupPath', $BackupPath, '-LogPath', $log)
    if ($WindhawkInstallDir) { $childArgs += @('-WindhawkInstallDir', $WindhawkInstallDir) }
    Write-Host 'Administrator rights are needed; asking via UAC...'
    try { $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList (Join-CommandLine $childArgs) }
    catch { Write-Host $exitMessages[5]; exit 5 }
    if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log | Write-Host }
    $message = $exitMessages[[int]$p.ExitCode]
    Write-Host $(if ($message) { $message } else { "Restore exited with code $($p.ExitCode)." })
    exit $p.ExitCode
}

# ---- Elevated run ----
if ($LogPath) { Start-Transcript -LiteralPath $LogPath -Force | Out-Null }
$exitCode = 0
try {
    foreach ($s in $steps) {
        Write-Host "> $($s.Text)"
        & $s.Action
    }
    $live = Join-Path ([IO.Path]::GetTempPath()) ('windhawk-live-{0}.reg' -f [guid]::NewGuid().ToString('N'))
    try {
        $r = Invoke-NativeCommand -FilePath 'reg.exe' -Arguments @('export', $paths.RegistryKey, $live, '/y')
        if ($r.ExitCode -ne 0) { throw "reg export for the final check failed ($($r.ExitCode))" }
        $liveMissing = @(Test-ModDlls -RegFile $live -ModsDir (Join-Path $paths.AppData 'Engine\Mods'))
    }
    finally { Remove-Item -LiteralPath $live -ErrorAction SilentlyContinue }
    if ($liveMissing.Count -gt 0) {
        Write-Host "No DLL after restore for: $($liveMissing -join ', ')"
        $exitCode = 8
    }
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)"
    $exitCode = $script:FailCode
}
finally {
    $svc = Get-Service -Name Windhawk -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Running') {
        try { Start-Service -Name Windhawk; Write-Host 'Windhawk service started again.' }
        catch { Write-Host "Could not start the Windhawk service: $($_.Exception.Message)" }
    }
    Write-Host $exitMessages[$exitCode]
    Write-Host 'Windhawk was restarted: relaunch running Chromium/Electron apps (Edge, Discord, ...) from Start or the taskbar, or they stay without mods. Check: scripts\check-injection.ps1'
    if ($LogPath) { Stop-Transcript | Out-Null }
}
exit $exitCode
