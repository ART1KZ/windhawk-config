. "$PSScriptRoot\_helpers.ps1"

$script = "$RepoRoot\scripts\copy-mod-settings.ps1"
$modsKey = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods'
$target = 'local@windows-animations-drr'
$targetSettings = "$modsKey\$target\Settings"
$before = Test-Path -LiteralPath $targetSettings

# 1. Dry run lists the original's settings and writes nothing
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -From 'windows-animations' -To $target -DryRun 2>&1 | Out-String
Assert-True ($LASTEXITCODE -eq 0) "dry run exit 0, got $LASTEXITCODE`: $out"
Assert-True ($out -match 'gpu_acceleration|duration_ms|effect_style') 'dry run lists the original settings values'
Assert-True ($out -match [regex]::Escape('reg copy')) 'dry run shows the reg copy command it would run'
Assert-True ((Test-Path -LiteralPath $targetSettings) -eq $before) 'dry run did not touch the fork settings key'

# 2. Unknown source mod: refused with exit 2
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -From 'no-such-mod-xyz' -To $target -DryRun 2>&1 | Out-String
Assert-True ($LASTEXITCODE -eq 2) "unknown source mod exits 2, got $LASTEXITCODE"

# 3. Target must be a local@ fork id
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -From 'windows-animations' -To 'windows-animations' -DryRun 2>&1 | Out-String
Assert-True ($LASTEXITCODE -eq 2) "target without local@ prefix exits 2, got $LASTEXITCODE"
