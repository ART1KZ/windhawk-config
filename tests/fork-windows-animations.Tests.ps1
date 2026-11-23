. "$PSScriptRoot\_helpers.ps1"

function Get-ForkSource { param([string]$Fork) Join-Path $RepoRoot "mods\$Fork\$Fork.wh.cpp" }

# --- windows-animations-drr: frame pacing on the compositor clock (Task 4) ---
$wa = [IO.File]::ReadAllText((Get-ForkSource 'windows-animations-drr'))
$waitForClock = [regex]::Match($wa, 'const bool waitForClock\s*=([^;]+);').Groups[1].Value
Assert-True ($waitForClock -ne '') 'windows-animations: waitForClock statement found'
Assert-True ($waitForClock -match '!usingGpuBackend') 'windows-animations: GPU frames are not clock-paced (they are vblank-paced already; a second wait halves the rate)'
Assert-True ($wa -match 'else if \(waitForClock && !observedClockTick\)') 'windows-animations: a missed clock tick falls back to DwmFlush'
Assert-True ($wa -match 'nextFrameDeadline = afterPresent\.QuadPart \+ frameIntervalTicks;') 'windows-animations: fallback deadline rebased after a clock-paced frame'
Assert-True ($wa -match 'static DWORD GetAnimationRefreshHz\(') 'windows-animations: refresh lookup with fixed-rate fallback'
Assert-True ($wa -match 'kRefreshCacheTtlMs') 'windows-animations: refresh rate cached with a TTL'
Assert-True ($wa -match 'CreateThreadpoolTimer' -and $wa -match 'WaitForThreadpoolTimerCallbacks') 'windows-animations: boost released after a linger, timer drained on uninit'
Assert-True ($wa -match 'RefreshBoost::Shutdown\(\)') 'windows-animations: Wh_ModUninit drains pending boost releases'
Assert-True ($wa -notmatch 'wait_\(1, &clockEvent_, 34\)') 'windows-animations: clock wait timeout derived from the refresh rate, not 34 ms'
Assert-True ($wa -match 'if \(!boost_ \|\| !wait_\) return;') 'windows-animations: missing dcomp exports fall back silently'
Assert-True ($wa -notmatch 'DXGIDisableVBlankVirtualization') 'windows-animations: never disables vblank virtualization (process-wide, irreversible)'

# --- Alt+Tab responsiveness (user request: delay before the list and after releasing Alt) ---
Assert-True ($wa -match 'constexpr float SwitchStartScale = 0\.97f;') 'alt-tab: switch starts at 97% scale'
Assert-True ($wa -match 'constexpr float SwitchStartOpacity = 0\.45f;') 'alt-tab: switch starts 45% visible, not from fully transparent'
$switchThread = [regex]::Match($wa, '(?s)DWORD WINAPI SwitchingAnimThread\(LPVOID lpParam\) \{.*?\n\}').Value
Assert-True ($switchThread -ne '') 'alt-tab: SwitchingAnimThread found'
$clockAt = $switchThread.IndexOf('ScopedAnimationCompositorClock compositorClock(hWnd);')
$ghostAt = $switchThread.IndexOf('CreateWindowExW(')
Assert-True ($clockAt -ge 0 -and $clockAt -lt $ghostAt) 'alt-tab: 120 Hz boost requested before the ghost window is set up'
Assert-True ($switchThread -notmatch 'initialProps\.opacity = 0;') 'alt-tab: first composed frame already shows the target'
Assert-True ($switchThread -match 'SwitchStartOpacity \+ \(1\.0f - (AnimConstants::)?SwitchStartOpacity\) \* ease') 'alt-tab: fade continues from the start opacity'
$fgProc = [regex]::Match($wa, '(?s)void CALLBACK ForegroundEventProc\(.*?\n\}').Value
Assert-True ($fgProc -match 'kQuickAltTabMs' -and $fgProc -match 'kQuickAltTabDurationMs') 'alt-tab: quick Alt+Tab taps get a short animation'
$explorerFg = [regex]::Match($wa, '(?s)static void StartAltTabSessionPoll\(\) \{.*?\n\}').Value
Assert-True ($explorerFg -match 'AcquireAltTabSessionBoost\(\)') 'alt-tab: boosted refresh for the whole Alt+Tab session (switcher UI too)'
$poll = [regex]::Match($wa, '(?s)DWORD WINAPI AltTabSessionPollThread\(LPVOID lpParam\) \{.*?\n\}').Value
Assert-True ($poll -match 'ReleaseAltTabSessionBoost\(\)') 'alt-tab: session boost released when Alt is released'
