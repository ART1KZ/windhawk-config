<#
.SYNOPSIS
    Changes existing Windhawk mod settings in the registry and makes the mods reload them at once.
.DESCRIPTION
    -Set takes items "<modId>:<settingName>=<value>" (several items in one string, comma-separated,
    or as an array). Only settings that already exist are changed, with their existing registry type
    (REG_DWORD or REG_SZ), so a typo cannot create a new value. Afterwards each touched mod gets
    SettingsChangeTime = now (Unix seconds), exactly like a save in Windhawk's UI, so the mod reloads.
    Writing HKLM needs administrator rights: the script asks via UAC and shows the result here.
    -DryRun prints old -> new values and changes nothing.
    Exit codes: 0 ok, 2 bad item (format, unknown mod or setting, non-numeric value for a DWORD),
                5 UAC refused, 7 write failed.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string[]]$Set,
    [switch]$DryRun,
    [string]$LogPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Windhawk.Common.ps1"

$mods = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods'
# powershell -File passes "-Set a,b" as ONE string, not an array (also in the UAC re-launch).
# Only a comma followed by another "<mod>:<name>=" starts a new item, so values may contain commas.
$items = @($Set | ForEach-Object { $_ -split ',(?=\s*[^:=,]+:[^=,]+=)' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

$changes = @()
foreach ($item in $items) {
    if ($item -notmatch '^(?<mod>[^:=]+):(?<name>[^=]+)=(?<value>.*)$') {
        Write-Host "Bad item '$item' (expected <modId>:<setting>=<value>)."
        exit 2
    }
    $mod = $Matches['mod']; $name = $Matches['name']; $value = $Matches['value']
    $settingsKey = "$mods\$mod\Settings"
    if (-not (Test-Path -LiteralPath $settingsKey)) { Write-Host "No settings for mod '$mod'."; exit 2 }
    $item = Get-Item -LiteralPath $settingsKey
    if ($item.Property -notcontains $name) { Write-Host "Mod '$mod' has no setting '$name'."; exit 2 }
    $kind = $item.GetValueKind($name)
    $type = switch ($kind) {
        ([Microsoft.Win32.RegistryValueKind]::DWord) { 'DWord' }
        ([Microsoft.Win32.RegistryValueKind]::String) { 'String' }
        default { $null }
    }
    if (-not $type) { Write-Host "Setting '${mod}:${name}' has registry type $kind; only DWORD and string settings are supported."; exit 2 }
    $number = 0
    if ($type -eq 'DWord' -and -not [int]::TryParse($value, [ref]$number)) {
        Write-Host "Setting '${mod}:${name}' is a 32-bit number; got '$value'."
        exit 2
    }
    $changes += [pscustomobject]@{ Mod = $mod; Name = $name; Old = $item.GetValue($name); New = $value; Type = $type; Key = $settingsKey }
}

foreach ($c in $changes) {
    Write-Host ("{0}{1} {2}: '{3}' -> '{4}' ({5})" -f $(if ($DryRun) { '[dry-run] ' } else { '' }), $c.Mod, $c.Name, $c.Old, $c.New, $c.Type)
}
if ($DryRun) { Write-Host 'Dry run finished; nothing was changed.'; exit 0 }

if (-not (Test-IsAdministrator)) {
    $log = Join-Path ([IO.Path]::GetTempPath()) ('windhawk-set-settings-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
    $childArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Set', ($items -join ','), '-LogPath', $log)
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
    foreach ($c in $changes) {
        $v = if ($c.Type -eq 'DWord') { [int]$c.New } else { $c.New }
        New-ItemProperty -LiteralPath $c.Key -Name $c.Name -PropertyType $c.Type -Value $v -Force | Out-Null
    }
    $now = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    foreach ($mod in @($changes | ForEach-Object { $_.Mod } | Select-Object -Unique)) {
        # Same as a save in Windhawk's UI: the engine reloads this mod's settings.
        New-ItemProperty -LiteralPath "$mods\$mod" -Name 'SettingsChangeTime' -PropertyType DWord -Value $now -Force | Out-Null
        Write-Host "Updated $mod."
    }
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)"
    $exitCode = 7
}
finally {
    if ($LogPath) { Stop-Transcript | Out-Null }
}
exit $exitCode
