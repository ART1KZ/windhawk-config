. "$PSScriptRoot\_helpers.ps1"

# --- slick-window-arrangement-vsync (Task 6) ---
$slick = [IO.File]::ReadAllText((Join-Path $RepoRoot 'mods\slick-window-arrangement-vsync\slick-window-arrangement-vsync.wh.cpp'))
$slide = [regex]::Match($slick, '(?s)bool SlideNextFrame\(HWND hWnd\) \{.*?\n    \}\r?\n').Value
Assert-True ($slide -ne '') 'slick: SlideNextFrame found'
Assert-True ($slide -notmatch '/ \(1000\.0 / 15\.6\)') 'slick: no fixed 15.6 ms step per timer tick'
Assert-True ($slide -match 'QueryPerformanceCounter') 'slick: frame step from real elapsed time (QPC)'
Assert-True ($slide -match 'std::exp\(') 'slick: velocity decay integrated over real time'
Assert-True ($slick -match '(?s)DWORD WINAPI SlideFramePumpThread\(.*?(DwmFlush|DCompositionWaitForCompositorClock)') 'slick: frames driven by composition (pump thread), not a 10 ms timer'
Assert-True ($slick -match 'uMsg == g_slideFrameRegisteredMessage') 'slick: subclass proc handles the frame message on the window thread'
Assert-True ($slick -match '(?s)void Wh_ModUninit\(\).*g_slideFramePumpThreads') 'slick: uninit waits for frame pump threads before unload'

# --- taskbar-dock-animation-precise (Task 6) ---
$dock = [IO.File]::ReadAllText((Join-Path $RepoRoot 'mods\taskbar-dock-animation-precise\taskbar-dock-animation-precise.wh.cpp'))
Assert-True ($dock -notmatch 'duration_cast<std::chrono::milliseconds>\(\s*now - g_lastRenderTime') 'dock: frame time not truncated to whole milliseconds'
Assert-True ($dock -match 'std::chrono::duration<double, std::milli>') 'dock: frame time measured in fractional milliseconds'
