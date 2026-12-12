. "$PSScriptRoot\_helpers.ps1"

$script = "$RepoRoot\scripts\install-fork.ps1"
$modsKey = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods'
$before = Test-Path -LiteralPath "$modsKey\local@taskbar-dock-animation-precise"

# 1. Dry run: builds nothing into Windhawk, shows exactly what a real run writes
#    (-CopySettings: the settings copy is planned whether or not the fork is already installed here)
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Fork 'taskbar-dock-animation-precise' -DryRun -CopySettings 2>&1 | Out-String
Assert-True ($LASTEXITCODE -eq 0) "dry run exit 0, got $LASTEXITCODE`: $out"
foreach ($expected in 'local@taskbar-dock-animation-precise', 'LibraryFileName', 'Version = 1.9.2-fork.2', 'Architecture = x86-64', 'Include = explorer.exe', 'Disabled = 1 (original taskbar-dock-animation)', 'reg copy', 'Engine\Mods\64\local@taskbar-dock-animation-precise_1.9.2-fork.2_') {
    Assert-True ($out -match [regex]::Escape($expected)) "dry run shows '$expected'"
}
Assert-True ((Test-Path -LiteralPath "$modsKey\local@taskbar-dock-animation-precise") -eq $before) 'dry run did not create the fork key'

# 2. Mods without @architecture get both 32- and 64-bit DLLs; multiple @exclude lines are joined with |
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Fork 'windows-animations-drr' -DryRun 2>&1 | Out-String
Assert-True ($LASTEXITCODE -eq 0) "windows-animations dry run exit 0, got $LASTEXITCODE"
Assert-True ($out -match [regex]::Escape('Engine\Mods\32\local@windows-animations-drr_')) 'all-architecture mod gets a 32-bit DLL'
Assert-True ($out -match [regex]::Escape('Engine\Mods\64\local@windows-animations-drr_')) 'all-architecture mod gets a 64-bit DLL'
Assert-True ($out -match 'Exclude = TextInputHost\.exe\|ShellExperienceHost\.exe\|') 'multiple @exclude lines joined with |'

# 3. Unknown fork: refused
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Fork 'no-such-fork' -DryRun 2>&1 | Out-String
Assert-True ($LASTEXITCODE -eq 2) "unknown fork exits 2, got $LASTEXITCODE"

# 4. -Fork a,b through powershell -File arrives as ONE string; both forks must still be planned
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Fork 'taskbar-dock-animation-precise,windows-animations-drr' -DryRun 2>&1 | Out-String
Assert-True ($LASTEXITCODE -eq 0) "comma-separated -Fork via -File exits 0, got $LASTEXITCODE`: $out"
Assert-True ($out -match '== local@taskbar-dock-animation-precise' -and $out -match '== local@windows-animations-drr') 'both forks from a comma-separated -Fork are planned'

# 5. A half-installed fork (key without LibraryFileName or without Settings) is not "installed",
#    so a re-run copies the original's settings instead of enabling the fork with empty settings.
. "$RepoRoot\scripts\Windhawk.Common.ps1"
$root = 'Registry::HKEY_CURRENT_USER\Software\windhawk-config-test-' + [guid]::NewGuid().ToString('N')
try {
    New-Item -Path "$root\local@a" -Force | Out-Null
    Assert-True (-not (Test-ForkInstalled -ModsKey $root -ModId 'local@a')) 'key only: not installed'
    New-ItemProperty -LiteralPath "$root\local@a" -Name LibraryFileName -Value 'x.dll' -PropertyType String | Out-Null
    Assert-True (-not (Test-ForkInstalled -ModsKey $root -ModId 'local@a')) 'LibraryFileName without Settings: not installed'
    New-Item -Path "$root\local@a\Settings" -Force | Out-Null
    Assert-True (Test-ForkInstalled -ModsKey $root -ModId 'local@a') 'LibraryFileName + Settings: installed'
    Assert-True (-not (Test-ForkInstalled -ModsKey $root -ModId 'local@missing')) 'missing key: not installed'
}
finally { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
