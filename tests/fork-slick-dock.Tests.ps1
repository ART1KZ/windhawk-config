. "$PSScriptRoot\_helpers.ps1"

# --- slick-window-arrangement-vsync (Task 6) ---
$slick = [IO.File]::ReadAllText((Join-Path $RepoRoot 'mods\slick-window-arrangement-vsync\slick-window-arrangement-vsync.wh.cpp'))
$slide = [regex]::Match($slick, '(?s)bool SlideNextFrame\(HWND hWnd\) \{.*?\n    \}\r?\n').Value
Assert-True ($slide -ne '') 'slick: SlideNextFrame found'
Assert-True ($slide -notmatch '/ \(1000\.0 / 15\.6\)') 'slick: no fixed 15.6 ms step per timer tick'
Assert-True ($slide -match 'QueryPerformanceCounter') 'slick: frame step from real elapsed time (QPC)'
Assert-True ($slide -match 'std::pow\(') 'slick: velocity decay integrated over real time'
Assert-True ($slick -match '(?s)static void RunSlideFramePump\(.*?(DwmFlush|DCompositionWaitForCompositorClock)') 'slick: frames driven by composition (pump thread), not a 10 ms timer'
Assert-True ($slick -match 'uMsg == g_slideFrameRegisteredMessage') 'slick: subclass proc handles the frame message on the window thread'
Assert-True ($slick -match '(?s)void Wh_ModUninit\(\).*g_slideFramePumpThreads') 'slick: uninit waits for frame pump threads before unload'

# --- taskbar-dock-animation-precise (Task 6) ---
$dock = [IO.File]::ReadAllText((Join-Path $RepoRoot 'mods\taskbar-dock-animation-precise\taskbar-dock-animation-precise.wh.cpp'))
Assert-True ($dock -notmatch 'duration_cast<std::chrono::milliseconds>\(\s*now - g_lastRenderTime') 'dock: frame time not truncated to whole milliseconds'
Assert-True ($dock -match 'std::chrono::duration<double, std::milli>') 'dock: frame time measured in fractional milliseconds'

# --- Task 6 review fixes ---
$pumpThread = [regex]::Match($slick, '(?s)DWORD WINAPI SlideFramePumpThread\(LPVOID param\)\s*\{.*?\n\}').Value
Assert-True ($pumpThread -match 'RunSlideFramePump\(' -and $pumpThread -notmatch 'std::shared_ptr<SlideFramePumpState> state') 'slick: no shared_ptr local in the thread proc that FreeLibraryAndExitThread would leak'
$pump = [regex]::Match($slick, '(?s)static void RunSlideFramePump\(.*?\n\}').Value
Assert-True ($pump -match 'lastProgress' -and $pump -match 'GetTickCount64') 'slick: pump watchdog re-posts a lost frame and stops when the window makes no progress'
Assert-True ($slide -match 'std::pow\(slowdownMultiplier, dt / kNominalTickSeconds\)') 'slick: per-tick decay identical to upstream at any frame rate'
Assert-True ($slide -notmatch 'std::clamp\(dt, 0\.001') 'slick: no 1 ms floor on dt (simulated time must not run ahead)'
Assert-True ($slick -match '(?s)BOOL Wh_ModInit\(\)\s*\{.*?g_uninitializing = false;') 'slick: re-init after a slow unload is not left inert'
Assert-True ($dock -notmatch 'elapsed_ms = std::chrono::duration_cast<std::chrono::milliseconds>') 'dock: bounce timing in fractional milliseconds too'

# MECHREVO Control Center processes: the original Slick hung there on unload (no windows to fling anyway)
. "$RepoRoot\scripts\Windhawk.Common.ps1"
$slickHeader = Get-ModHeader -Path (Join-Path $RepoRoot 'mods\slick-window-arrangement-vsync\slick-window-arrangement-vsync.wh.cpp')
Assert-True ($slickHeader.Exclude -contains 'GCUService.exe' -and $slickHeader.Exclude -contains 'GCUBridge.exe') 'slick: excluded from the MECHREVO Control Center service processes'
