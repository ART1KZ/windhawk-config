. "$PSScriptRoot\_helpers.ps1"

$dir = Join-Path $RepoRoot 'mods\taskbar-autohide-instant-show-timing'
$src = [IO.File]::ReadAllText((Join-Path $dir 'taskbar-autohide-instant-show-timing.wh.cpp'))

$anim = [regex]::Match($src, '(?s)void DoCustomAnimation\(.*?\r?\n\}\r?\n').Value
Assert-True ($anim -ne '') 'instant-show: DoCustomAnimation found'
Assert-True ($anim -notmatch 'Sleep_Original\(') 'instant-show: no coarse Sleep pacing in the custom animation (T1/T2)'
Assert-True ($anim -match 'CREATE_WAITABLE_TIMER_HIGH_RESOLUTION') 'instant-show: frame cap uses a high-resolution waitable timer'
Assert-True ($anim -match 'ScopedTaskbarRefreshBoost refreshBoost\(frameRate > 60\)') 'instant-show: DRR boost for every animation type above 60 fps'
$loop = [regex]::Match($anim, '(?s)for \(;;\) \{.*').Value
$fadeBlock = [regex]::Match($loop, '(?s)if \(useFade\) \{[^{}]*\}').Value
Assert-True ($fadeBlock -notmatch 'DwmFlush') 'instant-show: DwmFlush is not limited to fade frames inside the loop'
Assert-True ($loop -match 'DwmFlush\(\);') 'instant-show: every frame is aligned to composition with DwmFlush'

Assert-True ($src -match 'SHQueryUserNotificationState') 'instant-show: no TOPMOST promotion over fullscreen/presentation apps (T4)'
Assert-True ($src -match 'HWND_NOTOPMOST') 'instant-show: a taskbar promoted by the mod is demoted again once hidden'
Assert-True (Test-Path (Join-Path $dir 'HIDE-LOGIC.md')) 'instant-show: HIDE-LOGIC.md documents the false-hide analysis'
