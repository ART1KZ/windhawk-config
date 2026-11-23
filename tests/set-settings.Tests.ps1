. "$PSScriptRoot\_helpers.ps1"

$script = "$RepoRoot\scripts\set-mod-settings.ps1"
function Invoke-Set {
    param([string[]]$Arguments)
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 1. Dry run shows old -> new with the existing registry type, and changes nothing
$key = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods\taskbar-auto-hide-when-maximized\Settings'
$before = (Get-ItemProperty -LiteralPath $key).mode
$r = Invoke-Set @('-Set', 'taskbar-auto-hide-when-maximized:mode=maximized,taskbar-auto-hide-when-maximized:foregroundWindowOnly=1', '-DryRun')
Assert-True ($r.ExitCode -eq 0) "dry run exit 0, got $($r.ExitCode): $($r.Output)"
Assert-True ($r.Output -match "mode: '$before' -> 'maximized' \(String\)") 'string setting keeps REG_SZ and shows old -> new'
Assert-True ($r.Output -match "foregroundWindowOnly: .* -> '1' \(DWord\)") 'numeric setting keeps REG_DWORD'
Assert-True ((Get-ItemProperty -LiteralPath $key).mode -eq $before) 'dry run changed nothing'

# 2. Unknown mod or malformed item: exit 2
$r = Invoke-Set @('-Set', 'no-such-mod-xyz:a=1', '-DryRun')
Assert-True ($r.ExitCode -eq 2) "unknown mod exits 2, got $($r.ExitCode)"
$r = Invoke-Set @('-Set', 'taskbar-auto-hide-when-maximized-mode-maximized', '-DryRun')
Assert-True ($r.ExitCode -eq 2) "malformed item exits 2, got $($r.ExitCode)"

# 3. A new setting name (not in the registry yet) is refused: typos must not silently create keys
$r = Invoke-Set @('-Set', 'taskbar-auto-hide-when-maximized:foregroundWindowOnlyTypo=1', '-DryRun')
Assert-True ($r.ExitCode -eq 2) "unknown setting name exits 2, got $($r.ExitCode)"
