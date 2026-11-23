<#
.SYNOPSIS
    Copies a Windhawk mod's settings to its local@ fork, with Windows' own reg.exe.
.DESCRIPTION
    Replaces HKLM\SOFTWARE\Windhawk\Engine\Mods\<To>\Settings with a copy of
    ...\Mods\<From>\Settings (reg delete + reg copy /s), so array settings are not merged, then sets
    the fork's SettingsChangeTime like Windhawk's UI does on a save, so the engine reloads them.
    The fork must already be installed (scripts\install-fork.ps1 or the Windhawk editor).
    Writing HKLM needs administrator rights: the script asks via UAC and shows the result here.
    -DryRun lists the values and the commands, and changes nothing.
    Exit codes: 0 ok, 2 bad arguments (unknown source mod, target not local@, source == target),
                4 fork not installed, 5 UAC refused, 7 reg command failed.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$From,
    [Parameter(Mandatory)][string]$To,
    [switch]$DryRun,
    [string]$LogPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Windhawk.Common.ps1"

$mods = 'HKLM\SOFTWARE\Windhawk\Engine\Mods'
$sourceKey = "$mods\$From\Settings"
$targetModKey = "$mods\$To"
$targetKey = "$targetModKey\Settings"

if (-not $To.StartsWith('local@')) {
    Write-Host "Target must be a local fork id (local@...), got '$To'."
    exit 2
}
if ($From -eq $To) {
    Write-Host 'Source and target are the same mod; nothing to copy.'
    exit 2
}
if (-not (Test-Path -LiteralPath "Registry::$sourceKey")) {
    Write-Host "No settings for mod '$From' ($sourceKey not found)."
    exit 2
}

$values = Get-ItemProperty -LiteralPath "Registry::$sourceKey"
$names = @($values.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object { $_.Name })
Write-Host "Settings of '$From' ($($names.Count) values):"
foreach ($n in $names) { Write-Host ("  {0} = {1}" -f $n, $values.$n) }

if (-not (Test-Path -LiteralPath "Registry::$targetModKey")) {
    Write-Host "Fork '$To' is not installed yet: run scripts\install-fork.ps1 first (see docs/INSTALL.md)."
    exit 4
}

$targetHasSettings = Test-Path -LiteralPath "Registry::$targetKey"
$deleteArgs = @('delete', $targetKey, '/f')
$copyArgs = @('copy', $sourceKey, $targetKey, '/s', '/f')
$deleteText = 'reg ' + (($deleteArgs | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' ')
$copyText = 'reg ' + (($copyArgs | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' ')

if ($DryRun) {
    if ($targetHasSettings) { Write-Host "[dry-run] $deleteText" }
    Write-Host "[dry-run] $copyText"
    Write-Host "[dry-run] SettingsChangeTime = <now> ($To)"
    Write-Host 'Dry run finished; nothing was changed.'
    exit 0
}

if (-not (Test-IsAdministrator)) {
    $log = Join-Path ([IO.Path]::GetTempPath()) ('windhawk-copy-settings-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
    $childArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-From', $From, '-To', $To, '-LogPath', $log)
    Write-Host 'Administrator rights are needed; asking via UAC...'
    try {
        $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru `
            -ArgumentList (($childArgs | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' ')
    }
    catch { Write-Host 'Administrator rights were refused; nothing was changed.'; exit 5 }
    if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log | Write-Host }
    exit $p.ExitCode
}

if ($LogPath) { Start-Transcript -LiteralPath $LogPath -Force | Out-Null }
$exitCode = 0
try {
    if ($targetHasSettings) {
        Write-Host "> $deleteText"
        $r = Invoke-NativeCommand -FilePath 'reg.exe' -Arguments $deleteArgs
        if ($r.ExitCode -ne 0) { throw "reg delete failed ($($r.ExitCode)): $($r.Output)" }
    }
    Write-Host "> $copyText"
    $r = Invoke-NativeCommand -FilePath 'reg.exe' -Arguments $copyArgs
    if ($r.ExitCode -ne 0) { throw "reg copy failed ($($r.ExitCode)): $($r.Output)" }
    # Same as Windhawk's UI on every settings save (Unix time, seconds): the engine reloads them.
    New-ItemProperty -LiteralPath "Registry::$targetModKey" -Name 'SettingsChangeTime' -PropertyType DWord `
        -Value ([int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) -Force | Out-Null
    Write-Host "Settings copied to '$To'."
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)"
    $exitCode = 7
}
finally {
    if ($LogPath) { Stop-Transcript | Out-Null }
}
exit $exitCode
