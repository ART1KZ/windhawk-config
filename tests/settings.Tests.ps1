. "$PSScriptRoot\_helpers.ps1"

$script = "$RepoRoot\scripts\copy-mod-settings.ps1"
$modsKey = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods'

function Invoke-Copy {
    param([string[]]$Arguments)
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 1. Fork not installed: the original's settings are listed, then exit 4, in a dry run and a real run alike
#    (the real run stops before asking for UAC, so this is safe).
$notInstalled = 'local@no-such-fork-xyz'
Assert-True (-not (Test-Path -LiteralPath "$modsKey\$notInstalled")) 'test fork id is not installed'
foreach ($dry in $true, $false) {
    $args = @('-From', 'windows-animations', '-To', $notInstalled)
    if ($dry) { $args += '-DryRun' }
    $r = Invoke-Copy $args
    Assert-True ($r.ExitCode -eq 4) "not-installed fork exits 4 (dry run: $dry), got $($r.ExitCode)"
    Assert-True ($r.Output -match 'gpu_acceleration|duration_ms|effect_style') 'the original settings values are listed'
}
Assert-True (-not (Test-Path -LiteralPath "$modsKey\$notInstalled")) 'nothing was created for the missing fork'

# 2. Bad arguments: exit 2
$r = Invoke-Copy @('-From', 'no-such-mod-xyz', '-To', $notInstalled, '-DryRun')
Assert-True ($r.ExitCode -eq 2) "unknown source mod exits 2, got $($r.ExitCode)"
$r = Invoke-Copy @('-From', 'windows-animations', '-To', 'windows-animations', '-DryRun')
Assert-True ($r.ExitCode -eq 2) "target without local@ prefix exits 2, got $($r.ExitCode)"
$r = Invoke-Copy @('-From', $notInstalled, '-To', $notInstalled, '-DryRun')
Assert-True ($r.ExitCode -eq 2) "source == target exits 2 (would delete the fork's settings), got $($r.ExitCode)"
