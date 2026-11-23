<#
.SYNOPSIS
    Backs up Windhawk (registry settings + %ProgramData%\Windhawk) using built-in tools only.
.DESCRIPTION
    reg.exe export HKLM\SOFTWARE\Windhawk and robocopy of ModsSource, Engine\Mods,
    Engine\ModsWritable and EditorWorkspace, plus windhawk.ini. No admin rights needed.
    Exit codes: 0 = ok, 2 = personal data found (nothing committed).
#>
[CmdletBinding()]
param(
    [string]$Destination,
    [switch]$Commit
)
$ErrorActionPreference = 'Stop'
# Resolved here, not in param(): Windows PowerShell 5.1 leaves $PSScriptRoot empty in parameter defaults.
if (-not $Destination) { $Destination = Join-Path (Split-Path $PSScriptRoot -Parent) 'backup' }
. "$PSScriptRoot\Windhawk.Common.ps1"

$paths = Get-WindhawkPaths
New-Item -ItemType Directory -Force -Path $Destination | Out-Null

& reg.exe export $paths.RegistryKey (Join-Path $Destination 'windhawk.reg') /y | Out-Null
if ($LASTEXITCODE -ne 0) { throw "reg export $($paths.RegistryKey) failed with exit code $LASTEXITCODE" }

foreach ($dir in 'ModsSource', 'Engine\Mods', 'Engine\ModsWritable', 'EditorWorkspace') {
    $src = Join-Path $paths.AppData $dir
    if (-not (Test-Path -LiteralPath $src)) { continue }
    # mod-status holds per-process runtime status files that are locked while mods run; never needed for restore.
    & robocopy.exe $src (Join-Path $Destination $dir) /MIR /XD mod-status /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy $dir failed with exit code $LASTEXITCODE" }
}
Copy-Item -LiteralPath (Join-Path $paths.InstallDir 'windhawk.ini') -Destination $Destination -Force

$hits = @(Find-PersonalData -Path $Destination)
if ($hits.Count -gt 0) {
    Write-Host 'Personal data found in the backup (nothing committed):'
    $hits | Format-Table -AutoSize | Out-String -Width 300 | Write-Host
    exit 2
}

if ($Commit) {
    $repo = Split-Path $PSScriptRoot -Parent
    & git -C $repo add -- $Destination
    & git -C $repo diff --cached --quiet
    if ($LASTEXITCODE -ne 0) {
        & git -C $repo commit -q -m ("backup: " + (Get-Date -Format 'yyyy-MM-dd HH:mm'))
        if ($LASTEXITCODE -ne 0) { throw "git commit failed with exit code $LASTEXITCODE" }
    }
}
Write-Host "Backup written to $Destination"
exit 0
