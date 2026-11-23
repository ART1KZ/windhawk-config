. "$PSScriptRoot\_helpers.ps1"

$dir = Join-Path $RepoRoot 'mods\taskbar-autohide-instant-show-timing'
$src = [IO.File]::ReadAllText((Join-Path $dir 'taskbar-autohide-instant-show-timing.wh.cpp'))

function Get-BraceBlock {
    # Text of the balanced { ... } block that starts at the first '{' at or after $Index.
    param([string]$Text, [int]$Index)
    $open = $Text.IndexOf('{', $Index)
    if ($open -lt 0) { return '' }
    $depth = 0
    for ($i = $open; $i -lt $Text.Length; $i++) {
        if ($Text[$i] -eq '{') { $depth++ }
        elseif ($Text[$i] -eq '}') { $depth--; if ($depth -eq 0) { return $Text.Substring($open, $i - $open + 1) } }
    }
    return ''
}

$anim = Get-BraceBlock $src $src.IndexOf('void DoCustomAnimation(')
$hook = Get-BraceBlock $src $src.IndexOf('void WINAPI TrayUI_SlideWindow_Hook(')
Assert-True ($anim -ne '' -and $hook -ne '') 'instant-show: DoCustomAnimation and TrayUI_SlideWindow_Hook found'

# Frame pacing inside the custom animation
Assert-True ($anim -notmatch 'Sleep_Original\(') 'instant-show: no coarse Sleep pacing in the custom animation'
Assert-True ($anim -match 'CREATE_WAITABLE_TIMER_HIGH_RESOLUTION') 'instant-show: frame cap uses a high-resolution waitable timer'
$loop = Get-BraceBlock $anim $anim.IndexOf('for (;;)')
Assert-True ($loop -ne '') 'instant-show: animation loop found'
$fadeBlock = Get-BraceBlock $loop $loop.IndexOf('if (useFade)')
Assert-True ($fadeBlock -ne '') 'instant-show: fade block inside the loop found'
Assert-True ($fadeBlock -notmatch 'DwmFlush') 'instant-show: DwmFlush is not limited to fade frames inside the loop'
Assert-True ($loop -match 'DwmFlush\(\);') 'instant-show: every frame is aligned to composition with DwmFlush'
Assert-True ($src -match 'DwmGetCompositionTimingInfo') 'instant-show: cap decision uses the real refresh period'
Assert-True ($anim -notmatch 'frameSeconds \* 0\.25') 'instant-show: no quarter-frame heuristic (it slept at frameRate == refresh rate)'

# DRR boost taken before the setup flushes, not inside the animation
$firstFlush = $hook.IndexOf('DwmFlush')
$boostAt = $hook.IndexOf('ScopedTaskbarRefreshBoost')
Assert-True ($boostAt -ge 0 -and $boostAt -lt $firstFlush) 'instant-show: boost requested at the start of TrayUI_SlideWindow_Hook, before the setup DwmFlush'
Assert-True ($anim -notmatch 'ScopedTaskbarRefreshBoost') 'instant-show: no second, late boost inside DoCustomAnimation'

# Z-order
Assert-True ($src -notmatch 'HWND_NOTOPMOST') 'instant-show: never demotes the taskbar (it is normally TOPMOST)'
$guard = Get-BraceBlock $src $src.IndexOf('bool IsExclusiveFullscreenOrPresentation(')
Assert-True ($guard -ne '') 'instant-show: fullscreen guard found'
Assert-True ($guard -notmatch 'QUNS_BUSY') 'instant-show: guard does not block the frameless-maximized case the z-order fix exists for'
Assert-True ($guard -match 'QUNS_RUNNING_D3D_FULL_SCREEN' -and $guard -match 'QUNS_PRESENTATION_MODE') 'instant-show: guard covers exclusive fullscreen and presentations'

# Docs
$hideLogic = [IO.File]::ReadAllText((Join-Path $dir 'HIDE-LOGIC.md'))
Assert-True ($hideLogic -match 'taskbar-auto-hide-when-maximized-fg' -and $hideLogic -match '`mode=intersected` \+ `foregroundWindowOnly=1`') 'instant-show: HIDE-LOGIC recommends the -fg fork with intersected + foreground-only'
