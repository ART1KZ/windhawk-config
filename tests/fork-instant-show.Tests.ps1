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
$frame = Get-BraceBlock $src $src.IndexOf('void ApplySlideFrame(')
Assert-True ($frame -ne '' -and $loop -match 'ApplySlideFrame\(') 'instant-show: one frame of the animation is applied by ApplySlideFrame'
Assert-True ($frame -notmatch 'DwmFlush|FlushComposition') 'instant-show: applying a frame never waits for composition (pacing is the caller''s job)'
Assert-True ($loop -match 'FlushComposition\(\)') 'instant-show: every frame is aligned to composition (DwmFlush via FlushComposition)'
Assert-True ($src -match 'DwmGetCompositionTimingInfo') 'instant-show: cap decision uses the real refresh period'
Assert-True ($anim -notmatch 'frameSeconds \* 0\.25') 'instant-show: no quarter-frame heuristic (it slept at frameRate == refresh rate)'

# Display changes: Explorer repositions the taskbar with animate=false (monitor
# plugged in, resolution or refresh rate change). Animating those, with a DwmFlush
# per frame while DWM reconfigures, froze the taskbar thread for 0.4-2 s per call.
Assert-True ($hook -match 'if \(!animate\b') 'instant-show: a non-animated reposition (animate=false) is passed through without the custom animation'
$passThrough = Get-BraceBlock $hook $hook.IndexOf('if (!animate')
Assert-True ($passThrough -match 'TrayUI_SlideWindow_Original\([^;]*false\)' -and $passThrough -match 'g_animationGeneration' -and $passThrough -notmatch 'DwmFlush') 'instant-show: the pass-through snaps without flushes and cancels a running animation'
Assert-True ($hook.IndexOf('if (!animate') -lt $hook.IndexOf('ScopedTaskbarRefreshBoost')) 'instant-show: animate=false is checked before the boost and the setup flushes'
$flushFrame = Get-BraceBlock $src $src.IndexOf('bool FlushComposition(')
Assert-True ($flushFrame -match 'DwmFlush\(\)' -and $flushFrame -match 'kCompositionStallSeconds') 'instant-show: FlushComposition times DwmFlush and detects a stalled composition'
Assert-True ($loop -match 'if \(!FlushComposition\(\)\)' -and $loop -notmatch 'DwmFlush\(\);') 'instant-show: the animation loop ends early when composition stalls'
Assert-True ($hook -match 'IsCompositionStalled\(\)') 'instant-show: right after a stall the taskbar snaps instead of animating'
# Explorer slides with animate=true too during a display change, and the first
# DwmFlush alone then blocks ~1.4 s, so the change is detected before any flush.
$sigAt = $src.IndexOf('std::wstring GetDisplaySignature(')
$sigFn = if ($sigAt -ge 0) { Get-BraceBlock $src $sigAt } else { '' }
Assert-True ($sigFn -match 'EnumDisplayMonitors' -and $sigFn -match 'rcMonitor' -and $sigFn -match 'dmDisplayFrequency' -and $sigFn -match 'dmPelsWidth') 'instant-show: the display signature covers every monitor, its position, resolution and refresh rate'
$changedAt = $hook.IndexOf('DisplayChangedSinceLastSlide()')
Assert-True ($changedAt -ge 0 -and $changedAt -lt $hook.IndexOf('if (!animate') -and $changedAt -lt $hook.IndexOf('FlushComposition()')) 'instant-show: every slide updates the display signature before the snap decision and any flush'

# Asynchronous animation: TrayUI::SlideWindow must return at once. The synchronous
# loop kept the taskbar thread from answering messages for ~250 ms on every show
# and hide (measured 9 Dec 2026); now a pump thread paces frames and posts them.
Assert-True ($hook -match 'StartSlideAsync\(') 'instant-show: the hook starts the custom animation asynchronously'
$start = Get-BraceBlock $src $src.IndexOf('bool StartSlideAsync(')
Assert-True ($start -ne '' -and $start -notmatch 'for \(;;\)' -and $start -match 'SetEvent\(') 'instant-show: StartSlideAsync only registers the animation and wakes the pump'
$pump = Get-BraceBlock $src $src.IndexOf('DWORD WINAPI SlidePumpThreadProc(')
Assert-True ($pump -match 'FlushComposition\(\)' -and $pump -match 'PostMessageW?\(' -and $pump -notmatch 'SetWindowPos') 'instant-show: the pump thread waits for composition and posts frames; it never moves the window itself'
$onFrame = Get-BraceBlock $src $src.IndexOf('void OnSlideFrame(')
Assert-True ($onFrame -match 'ApplySlideFrame\(' -and $onFrame -notmatch 'DwmFlush|FlushComposition\(\)|for \(;;\)') 'instant-show: a frame message applies one step on the taskbar thread without waiting'
$finish = Get-BraceBlock $src $src.IndexOf('void FinishSlide(')
Assert-True ($finish -match 'TrayUI_SlideWindow_Original\([^;]*false\)' -and $finish -match 'g_slideHookCalls') 'instant-show: a finished hide hands over to Windows unless a newer slide superseded it'
Assert-True ($hook -match 'CancelSlide\(' -and $hook -match 'IsSameSlideRunning\(') 'instant-show: a new slide cancels the running one, a repeated identical request does not restart it'
$uninit = Get-BraceBlock $src $src.IndexOf('void Wh_ModBeforeUninit(')
Assert-True ($uninit -match 'StopSlideAnimations\(\)') 'instant-show: unloading finishes running animations and stops the pump thread while the hooks are still in place'
# Explorer's WM_WINDOWPOSCHANGING handler puts the taskbar back unless Explorer itself is
# sliding it, so frames that arrive after SlideWindow returned only faded in place.
$subclass = Get-BraceBlock $src $src.IndexOf('LRESULT CALLBACK SlideTaskbarSubclassProc(')
Assert-True ($subclass -match 'WM_WINDOWPOSCHANGING' -and $subclass -match 'g_slideSelfMove == hWnd' -and $subclass -match 'DefSubclassProc') 'instant-show: the animation''s own moves keep their position against Explorer''s clamp'
Assert-True ($onFrame -match 'ScopedSlideSelfMove' -and $start -match 'EnsureSlideSubclass\(') 'instant-show: frames move the taskbar under the self-move guard, and only a subclassed taskbar animates asynchronously'
Assert-True ($hook -match 'DoCustomAnimation\(') 'instant-show: the synchronous animation stays as the fallback'
Assert-True ($src -match '@version\s+2\.2-fork\.4') 'instant-show: version is fork.4'

# DRR boost taken before the setup flushes, not inside the animation
$firstFlush = $hook.IndexOf('FlushComposition()')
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
