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

# --- CPU ink splash redraws only changed blocks (measured 2026-11-24: 5.7 -> 3.0 ms per frame at 2778x1789) ---
$ink = [regex]::Match($wa, '(?s)void RenderInkSplash\(float progress\) \{.*?\n    \}').Value
Assert-True ($ink -ne '') 'ink splash: RenderInkSplash found'
Assert-True ($ink -match 'inkBlockState\.size\(\) != blockCount' -and $ink -match 'ClearCpuCanvas\(\)') 'ink splash: unknown canvas state clears and redraws everything once'
Assert-True ($ink -match 'if \(state == kInkBlockFull\) continue;') 'ink splash: fully revealed blocks are not copied again'
Assert-True ($ink -match 'ClearBlock\(') 'ink splash: a block that leaves the reveal band is erased'
Assert-True ($wa -match 'if \(!incrementalInk\) ClearCpuCanvas\(\);') 'ink splash: the frame loop keeps the ink canvas between frames'
$bootstrap = [regex]::Match($wa, '(?s)bool ShowInkBootstrapFrame\(\) \{.*?\n    \}').Value
Assert-True ($bootstrap -match 'inkBlockState\.clear\(\)') 'ink splash: the bootstrap frame invalidates the block state'
$precalc = [regex]::Match($wa, '(?s)bool PrecalcInkSplash\(\) \{.*?\n    \}').Value
Assert-True ($precalc -match 'inkBlockState\.clear\(\)') 'ink splash: new blocks invalidate the block state'

# --- Launch animation is skipped when the snapshot is one flat colour (File Explorer opened as a black splash) ---
$blank = [regex]::Match($wa, '(?s)static bool IsBlankLaunchSnapshot\(.*?\n\}').Value
Assert-True ($blank -ne '') 'launch: IsBlankLaunchSnapshot found'
Assert-True ($blank -match 'uniform \* 1000 >= sampled \* 995') 'launch: only a snapshot that is flat everywhere, caption included, counts as blank'
$capture = [regex]::Match($wa, '(?s)static bool CaptureLaunchSnapshot\(.*?\n\}').Value
Assert-True ($capture -match 'IsBlankLaunchSnapshot\(bits, width, height\)') 'launch: a blank snapshot aborts the launch animation (native show instead)'

# --- CPU genie (minimize): unmorphed rows are copied, morphed rows step in fixed point (measured 2026-11-24: 3.9 -> 1.6 ms per frame) ---
$genie = [regex]::Match($wa, '(?s)void RenderMinimizeRestore\(float progress, float& fade\) \{.*?\n    \}').Value
Assert-True ($genie -ne '') 'genie: RenderMinimizeRestore found'
Assert-True ($genie -match 'if \(morph <= 0\.0f\)' -and $genie -match 'memcpy\(destinationRow \+ x0') 'genie: rows the morph has not reached are copied'
Assert-True ($genie -match 'sourcePixels\[clamped >> 16\]') 'genie: morphed rows are sampled in 16.16 fixed point'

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
# --- fork.6: Explorer's taskbar thread is not held by minimize/genie setup ---
$uiaLookup = [regex]::Match($wa, '(?s)POINT GetTaskbarButtonPositionAsync\(.*?\n\}').Value
Assert-True ($uiaLookup -ne '') 'taskbar thread: GetTaskbarButtonPositionAsync found'
Assert-True ($uiaLookup -match '\(hasLearnedFallback \|\| onTaskbarThread\)\s*\?\s*0' -and $uiaLookup -match 'GetWindowThreadProcessId\(hTrayForWait, nullptr\) ==\s*GetCurrentThreadId\(\)') 'taskbar thread: the taskbar thread never waits for the UIA dock lookup (it serves it); other Explorer windows still may'
$uiaWorker = [regex]::Match($wa, '(?s)DWORD WINAPI UiaWorkerThread\(LPVOID lpParam\) \{.*?\n\}').Value
Assert-True ($uiaWorker -match 'FindAllBuildCache\(' -and $uiaWorker -match 'AddProperty\(UIA_NamePropertyId\)' -and $uiaWorker -match 'AddProperty\(UIA_BoundingRectanglePropertyId\)') 'taskbar thread: UIA dock lookup fetches names and rectangles in one round trip'
Assert-True ($uiaWorker -match 'get_CachedName\(' -and $uiaWorker -match 'get_CachedBoundingRectangle\(') 'taskbar thread: UIA dock lookup reads cached properties'
Assert-True ($uiaWorker -match 'FindAll\(TreeScope_Descendants') 'taskbar thread: UIA dock lookup falls back to FindAll without a cache'
Assert-True ($wa -match 'constexpr DWORD ShellCallerFirstFrameWaitMs = 100;') 'taskbar thread: first-frame wait cap for Explorer-issued minimizes'
$startAnim = [regex]::Match($wa, '(?s)bool StartAnimation\(HWND hWnd, BOOL rising.*?\n\}').Value
Assert-True ($startAnim -match '(?s)!onTargetThread &&\s*IsShellExplorerProcess\(\) &&\s*!IsClassicShowDesktopOperation\(\) &&\s*firstFrameWaitMs > AnimConstants::ShellCallerFirstFrameWaitMs') 'taskbar thread: Explorer-issued minimize waits at most ShellCallerFirstFrameWaitMs (Show Desktop unchanged)'

# --- fork.6: Alt+Tab ghost behaves like the minimize ghost ---
Assert-True ($switchThread -match 'WS_EX_NOREDIRECTIONBITMAP \|\s*WS_EX_TRANSPARENT') 'alt-tab: switch ghost is click-through'
Assert-True ($switchThread -match 'SetPropW\(hGhost, L"NonRudeHWND"') 'alt-tab: switch ghost is not a fullscreen (rude) window for the shell'
Assert-True ($switchThread -match '(?s)FindTaskbarForMonitor\(.*?SetWindowPos_Original\(\s*hGhost, hTray,.*?ShowWindow_Original\(hGhost, SW_SHOWNOACTIVATE\)') 'alt-tab: switch ghost is shown below the taskbar, with a plain show as fallback'
Assert-True ($wa -match 'GetWindowLongW\(hTray, GWL_EXSTYLE\) & WS_EX_TOPMOST') 'switch ghost: inserted below the taskbar only while the taskbar is topmost'
