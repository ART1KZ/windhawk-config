<#
.SYNOPSIS
    Backs up Windhawk (registry settings + %ProgramData%\Windhawk) using built-in tools only.
.DESCRIPTION
    reg.exe export HKLM\SOFTWARE\Windhawk and robocopy of ModsSource, Engine\Mods,
    Engine\ModsWritable and EditorWorkspace, plus windhawk.ini. No admin rights needed.
    -WindhawkInstallDir selects another Windhawk install (its windhawk.ini decides the data paths).
    Exit codes: 0 = ok, 2 = personal data found (nothing committed),
                3 = -Commit with a destination outside this git repo (nothing written).
#>
[CmdletBinding()]
param(
    [string]$Destination,
    [string]$WindhawkInstallDir,
    [switch]$Commit
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Windhawk.Common.ps1"

# Resolved here, not in param(): Windows PowerShell 5.1 leaves $PSScriptRoot empty in parameter defaults.
$repo = Split-Path $PSScriptRoot -Parent
if (-not $Destination) { $Destination = Join-Path $repo 'backup' }
$Destination = [IO.Path]::GetFullPath($Destination)

if ($Commit) {
    $repoFull = [IO.Path]::GetFullPath($repo).TrimEnd('\') + '\'
    if (-not ($Destination + '\').StartsWith($repoFull, [StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "-Commit needs a destination inside the repo ($repo); got $Destination"
        exit 3
    }
}

$paths = if ($WindhawkInstallDir) { Get-WindhawkPaths -InstallDir $WindhawkInstallDir } else { Get-WindhawkPaths }
New-Item -ItemType Directory -Force -Path $Destination | Out-Null

& reg.exe export $paths.RegistryKey (Join-Path $Destination 'windhawk.reg') /y | Out-Null
if ($LASTEXITCODE -ne 0) { throw "reg export $($paths.RegistryKey) failed with exit code $LASTEXITCODE" }

foreach ($dir in 'ModsSource', 'Engine\Mods', 'Engine\ModsWritable', 'EditorWorkspace') {
    $src = Join-Path $paths.AppData $dir
    if (-not (Test-Path -LiteralPath $src)) { continue }
    # mod-status and mod-task hold short-lived per-process runtime files (locked or deleted while mods run).
    & robocopy.exe $src (Join-Path $Destination $dir) /MIR /XD mod-status mod-task /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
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
    & git -C $repo add -- $Destination
    if ($LASTEXITCODE -ne 0) { throw "git add failed with exit code $LASTEXITCODE" }
    & git -C $repo diff --cached --quiet -- $Destination
    if ($LASTEXITCODE -ne 0) {
        # Pathspec commit: only the scanned backup goes in, whatever else happens to be staged.
        & git -C $repo commit -q -m ("backup: " + (Get-Date -Format 'yyyy-MM-dd HH:mm')) -- $Destination
        if ($LASTEXITCODE -ne 0) { throw "git commit failed with exit code $LASTEXITCODE" }
    }
}
Write-Host "Backup written to $Destination"
exit 0
