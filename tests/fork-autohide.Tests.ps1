. "$PSScriptRoot\_helpers.ps1"

# taskbar-auto-hide-when-maximized-fg: in foreground-only mode, shell UI that is not a work window
# (Alt+Tab switcher, the taskbar itself, Start/Search/notification center) must not flip the taskbar.
$src = [IO.File]::ReadAllText((Join-Path $RepoRoot 'mods\taskbar-auto-hide-when-maximized-fg\taskbar-auto-hide-when-maximized-fg.wh.cpp'))
$hold = [regex]::Match($src, '(?s)bool ShouldHoldTaskbarStateForForeground\(\) \{.*?\n\}').Value
Assert-True ($hold -ne '') 'autohide: ShouldHoldTaskbarStateForForeground defined'
Assert-True ($hold -match 'g_settings\.foregroundWindowOnly') 'autohide: holding only applies in foreground-only mode'
Assert-True ($hold -match 'g_altTabViewHwnd' -and $hold -match 'XamlExplorerHostIslandWindow') 'autohide: Alt+Tab switcher holds the state'
Assert-True ($hold -match 'IsTaskbarWindow\(') 'autohide: the taskbar itself (click, Win+T) holds the state'
Assert-True ($hold -match 'Windows\.UI\.Core\.CoreWindow') 'autohide: Start/Search/notification center hold the state'
$uses = [regex]::Matches($src, 'if \(ShouldHoldTaskbarStateForForeground\(\)\) \{\s*keepShown = keptShown;').Count
Assert-True ($uses -eq 2) "autohide: both taskbar kinds (primary TrayUI and secondary trays) keep their state, got $uses call sites"

. "$RepoRoot\scripts\Windhawk.Common.ps1"
Assert-True ((Get-ForkOrigins)['taskbar-auto-hide-when-maximized-fg'] -eq 'taskbar-auto-hide-when-maximized') 'autohide: fork registered with install-fork.ps1'
