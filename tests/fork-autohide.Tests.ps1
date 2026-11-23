. "$PSScriptRoot\_helpers.ps1"

# taskbar-auto-hide-when-maximized-fg: in foreground-only mode, shell UI that is not a work window
# (Alt+Tab switcher, the taskbar itself, Start/Search/notification center) is judged by the last work
# window the user was in (if it is still on screen), never by itself.
$src = [IO.File]::ReadAllText((Join-Path $RepoRoot 'mods\taskbar-auto-hide-when-maximized-fg\taskbar-auto-hide-when-maximized-fg.wh.cpp'))
$transient = [regex]::Match($src, '(?s)bool IsShellTransientWindow\(HWND hWnd\) \{.*?\n\}').Value
Assert-True ($transient -ne '') 'autohide: IsShellTransientWindow defined'
Assert-True ($transient -match 'g_altTabViewHwnd' -and $transient -match 'XamlExplorerHostIslandWindow') 'autohide: Alt+Tab switcher is shell UI'
Assert-True ($transient -match 'IsTaskbarWindow\(') 'autohide: the taskbar itself (click, Win+T) is shell UI'
Assert-True ($transient -match 'Windows\.UI\.Core\.CoreWindow') 'autohide: Start/Search/notification center are shell UI'
Assert-True ($transient -notmatch 'GetMultitaskingViewType') 'autohide: no redundant thread-description lookup per evaluation'

$keep = [regex]::Match($src, '(?s)bool ShouldKeepTaskbarShown\(HWND hTaskbarWnd, HMONITOR monitor\) \{.*?\n\}').Value
$fgBranch = [regex]::Match($keep, '(?s)if \(g_settings\.foregroundWindowOnly\) \{.*?\n    \}').Value
Assert-True ($fgBranch -match 'IsShellTransientWindow\(' -and $fgBranch -match 'g_lastWorkForegroundWnd') 'autohide: shell UI judged by the last work window, inside the foreground-only branch'
Assert-True ($fgBranch -match 'IsIconic\(' -and $fgBranch -match 'IsWindowVisible\(') 'autohide: a minimized or vanished last window means "show the taskbar"'
$multitaskingAt = $keep.IndexOf('g_multitaskingViewHwnd')
$fgAt = $keep.IndexOf('if (g_settings.foregroundWindowOnly)')
Assert-True ($multitaskingAt -ge 0 -and $multitaskingAt -lt $fgAt) 'autohide: the Win+Tab "always show" rule is checked before the foreground-only branch'
Assert-True ($src -notmatch 'keepShown = keptShown;') 'autohide: no call-site override of upstream decisions (Win+Tab, mode=never)'

. "$RepoRoot\scripts\Windhawk.Common.ps1"
Assert-True ((Get-ForkOrigins)['taskbar-auto-hide-when-maximized-fg'] -eq 'taskbar-auto-hide-when-maximized') 'autohide: fork registered with install-fork.ps1'
