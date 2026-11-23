<#
.SYNOPSIS
    Restores Windhawk from a backup made by backup.ps1 (built-in tools only).
.DESCRIPTION
    1. Re-launches itself elevated (UAC) when not running as administrator.
    2. Checks that every mod's LibraryFileName DLL is in the backup (Test-WindhawkBackup).
    3. Stops the Windhawk service and windhawk.exe processes.
    4. reg import windhawk.reg into HKLM\SOFTWARE\Windhawk.
    5. Copies ModsSource, Engine\Mods, Engine\ModsWritable and EditorWorkspace back (robocopy /E,
       never /MIR: mods installed after the backup are kept, just like reg import keeps their keys).
    6. Starts the Windhawk service and the tray app (de-elevated through explorer.exe).
    windhawk.ini is not restored: it describes the install, not your mods.
    -DryRun prints the steps and the integrity check and changes nothing.
    Exit codes: 0 = ok, 3 = Windhawk could not be stopped, 4 = backup incomplete, 5 = elevation refused.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BackupPath,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Windhawk.Common.ps1"

$BackupPath = [IO.Path]::GetFullPath($BackupPath)
$paths = Get-WindhawkPaths

function Invoke-Step {
    param([string]$Description, [scriptblock]$Action)
    if ($DryRun) { Write-Host "[dry-run] $Description"; return }
    Write-Host $Description
    & $Action
}

if (-not $DryRun -and -not (Test-IsAdministrator)) {
    Write-Host 'Administrator rights are needed; asking via UAC...'
    try {
        $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-BackupPath', "`"$BackupPath`"")
        exit $p.ExitCode
    }
    catch {
        Write-Host "Elevation refused: $($_.Exception.Message)"
        exit 5
    }
}

$missing = @(Test-WindhawkBackup -BackupPath $BackupPath)
if ($missing.Count -gt 0) {
    Write-Host "Backup is incomplete, DLL missing for: $($missing -join ', ')"
    exit 4
}
Write-Host 'Backup integrity: every mod DLL is present.'

Invoke-Step 'Stop-Service Windhawk; Stop-Process windhawk.exe' {
    if (Get-Service -Name Windhawk -ErrorAction SilentlyContinue) { Stop-Service -Name Windhawk -Force }
    Get-Process -Name windhawk -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
    $svc = Get-Service -Name Windhawk -ErrorAction SilentlyContinue
    if (($svc -and $svc.Status -ne 'Stopped') -or (Get-Process -Name windhawk -ErrorAction SilentlyContinue)) {
        Write-Host 'Windhawk is still running; nothing was restored.'
        exit 3
    }
}

$reg = Join-Path $BackupPath 'windhawk.reg'
Invoke-Step "reg import $reg" {
    & reg.exe import $reg 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "reg import failed with exit code $LASTEXITCODE" }
}

foreach ($dir in 'ModsSource', 'Engine\Mods', 'Engine\ModsWritable', 'EditorWorkspace') {
    $src = Join-Path $BackupPath $dir
    if (-not (Test-Path -LiteralPath $src)) { continue }
    $dst = Join-Path $paths.AppData $dir
    Invoke-Step "robocopy $src $dst /E" {
        & robocopy.exe $src $dst /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy $dir failed with exit code $LASTEXITCODE" }
    }
}

Invoke-Step 'Start-Service Windhawk; start windhawk.exe' {
    if (Get-Service -Name Windhawk -ErrorAction SilentlyContinue) { Start-Service -Name Windhawk }
    $exe = Join-Path $paths.InstallDir 'windhawk.exe'
    # explorer.exe starts the tray app as the normal (non-elevated) user.
    if (Test-Path -LiteralPath $exe) { Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$exe`"" }
}

Write-Host $(if ($DryRun) { 'Dry run finished; nothing was changed.' } else { 'Restore finished.' })
exit 0
