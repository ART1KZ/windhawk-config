# Windhawk mods on this machine and slightly glitchy/stuttering Windows 11 animations

Scope and method: read-only inspection of this machine (Windhawk 1.7.3, `C:\ProgramData\Windhawk\ModsSource\*.wh.cpp`, `...\Engine\Mods\64\*.dll`, registry `HKLM\SOFTWARE\Windhawk`), byte-level diffs of the local sources against upstream `ramensoftware/windhawk-mods` (exact matching commits), the GitHub issue tracker, Microsoft API docs, and the Windhawk app source/release notes. Nothing was enabled, disabled, edited, compiled, or written outside this notes file and two helper query scripts in the scratch `tools\` folder. Date of research: 2026-11-23.

Context from the user (via coordinator): the `_drr`, `_timing`/`_zorder` and `_weatherfix` builds were deliberately built from the user's own edits because the official versions lagged or had bugs on this machine. So the edits are treated as fixes to evaluate and improve, not as suspects to revert.

## 1. What each animation/UI mod hooks, known bugs/stutter reports, and the latest upstream version

### Takeaway
Every enabled mod except the two edited ones is byte-identical to upstream `main` (current as of 2026-11-23), so there is nothing newer to update to. The stutter therefore comes from known upstream behaviour, not old versions. The most plausible sources are: (a) the XAML-Diagnostics-based Styler family with WindowGlass/LiquidGlass translucency, which has documented "sluggish min/max/Task View animation" reports; (b) Slick Window Arrangement's 10 ms `SetTimer` slide, which is not vsync-paced; (c) Windows Animations' heavy effects and its GPU path; (d) the Explorer trio (content animation, GPU explorer view, smooth scroll), which are all new and fast-changing; and (e) taskbar autohide/dock mods on an Insider build.

### Cited Findings
**Version and freshness check (local vs upstream)**
- Diffing the local sources against upstream `main` gave 0 differing lines for gpu-accelerated-explorer-view, taskbar-dock-animation, smooth-scroll-win32, file-explorer-content-animation, slick-window-arrangement, taskbar-auto-hide-when-maximized, windows-11-taskbar-styler, -start-menu-styler, -notification-center-styler, -file-explorer-styler and taskbar-icon-size. Upstream `main` also reports the installed `@version` for explorer-details-better-file-sizes 1.6, taskbar-notification-icon-spacing 1.5, taskbar-tray-system-icon-tweaks 1.3.2, taskbar-volume-control 1.3.1, -per-app 1.2, modernize-folder-picker-dialog 1.0.0, no-focus-rectangle 1.0.2 and explorer-context-menu-classic 1.0.2 — [upstream mods folder](https://github.com/ramensoftware/windhawk-mods/tree/main/mods). Windhawk's own `C:\ProgramData\Windhawk\userprofile.json` shows `latestVersion == version` for every installed mod (local file).
- Latest upstream commit per mod (equal to the installed version in every case):
  - windows-animations 1.3.7, 2026-10-11 (#6062) — [history](https://github.com/ramensoftware/windhawk-mods/commits/main/mods/windows-animations.wh.cpp)
  - taskbar-autohide-instant-show 2.2, 2026-04-22 (#3856) — [history](https://github.com/ramensoftware/windhawk-mods/commits/main/mods/taskbar-autohide-instant-show.wh.cpp)
  - slick-window-arrangement 1.0.2, 2024-10-01 (#1020); unchanged for more than 2 years — [history](https://github.com/ramensoftware/windhawk-mods/commits/main/mods/slick-window-arrangement.wh.cpp)
  - file-explorer-content-animation 1.0.3, 2026-11-06 (#7023) — [history](https://github.com/ramensoftware/windhawk-mods/commits/main/mods/file-explorer-content-animation.wh.cpp)
  - smooth-scroll-win32 1.0.4, 2026-11-09 (#7122) — [history](https://github.com/ramensoftware/windhawk-mods/commits/main/mods/smooth-scroll-win32.wh.cpp)
  - taskbar-dock-animation 1.9.2, last commit 2026-02-19 (#3337) — [history](https://github.com/ramensoftware/windhawk-mods/commits/main/mods/taskbar-dock-animation.wh.cpp)
  - taskbar-auto-hide-when-maximized 1.2.6, 2026-03-30 (#3688) — [history](https://github.com/ramensoftware/windhawk-mods/commits/main/mods/taskbar-auto-hide-when-maximized.wh.cpp)
  - gpu-accelerated-explorer-view 1.1.1; the mod was created 2026-10-24 and last changed 2026-11-19 (#7549) without a version bump — [history](https://github.com/ramensoftware/windhawk-mods/commits/main/mods/gpu-accelerated-explorer-view.wh.cpp)
  - windows-11-taskbar-styler 1.11.2, 2026-11-17 (#7554) — [history](https://github.com/ramensoftware/windhawk-mods/commits/main/mods/windows-11-taskbar-styler.wh.cpp)
  - windows-11-start-menu-styler 1.8, 2026-11-01
  - windows-11-notification-center-styler 1.8, 2026-10-24
  - windows-11-file-explorer-styler 1.7.2, 2026-10-25
  - taskbar-icon-size 1.3.11, 2026-10-29
  - taskbar-auto-hide-speed (disabled) 1.2, 2026-11-19 — [commits API per path](https://github.com/ramensoftware/windhawk-mods/commits/main/mods)

**windows-animations (ReDrag)**
- Renders minimize, restore, launch, close and window-switch animations via snapshots: a CPU layered-window path and a GPU path that uses a composition swap chain (`CreateSwapChainForComposition`, `SetMaximumFrameLatency(1)`, `GetFrameLatencyWaitableObject`, `Present(0, 0)`). Upstream paces frames to `EnumDisplaySettingsW(...).dmDisplayFrequency` with a high-resolution waitable timer — [local source lines 7250-7260, 7186, 8773-8778, 10216-10270](file:///C:/ProgramData/Windhawk/ModsSource/windows-animations.wh.cpp).
- Open issue #6256 (2026-10-15): the whole screen turns black for a moment on open, minimize or restore when transparency mods are used (Translucent Windows + Explorer Styler). The contributor replied that it is a known issue, "fixed in an upcoming beta build" on Discord, and that "closing windows doesn't trigger this bug". No newer release exists after 1.3.7 — [#6256](https://github.com/ramensoftware/windhawk-mods/issues/6256).
- Open issue #6234: lag under load. The contributor said performance optimizations exist "only for certain effects so far" and asked for the reporter's refresh rate; the reporter is on 120 Hz — [#6234](https://github.com/ramensoftware/windhawk-mods/issues/6234).
- Other open issues: Explorer minimizes to the taskbar center instead of its icon — [#6676](https://github.com/ramensoftware/windhawk-mods/issues/6676); Edge PWAs genie to the Edge icon — [#6415](https://github.com/ramensoftware/windhawk-mods/issues/6415).
- A competing PR, "D3D Window Animations (Smooth & Hz-Aware)", frames Hz-awareness as its selling point, which suggests refresh-rate handling is a recognised weakness — [PR #6225](https://github.com/ramensoftware/windhawk-mods/pull/6225).

**taskbar-autohide-instant-show (Bo0ii)**
- Hooks `TrayUI::SlideWindow` in explorer.exe. It also hooks `Sleep`/`GetTickCount` on the sliding thread and has a custom animation loop that uses `SetWindowPos` and `SetLayeredWindowAttributes` — [local source lines 239-278, 706](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-autohide-instant-show.wh.cpp).
- Open issue #3894, "Low Framerates on Animations after Mod Update" (v2.2): "Setting of framerates at 60, the animation looks like its playing at 30 or 45"; "75 to 80 resembles 60"; it affects every mode "except the slide + fade" mode — [#3894](https://github.com/ramensoftware/windhawk-mods/issues/3894).
- Open issue #6534: the animations stopped working after Insider preview build 26340.x — [#6534](https://github.com/ramensoftware/windhawk-mods/issues/6534).
- Open issue #6848: clicking Start makes the taskbar go down and up for 1 s — [#6848](https://github.com/ramensoftware/windhawk-mods/issues/6848).
- Open issue #4066: the taskbar reappears after fullscreen or shell apps close — [#4066](https://github.com/ramensoftware/windhawk-mods/issues/4066).
- Open issue #4854: incompatible with Taskbar on Top — [#4854](https://github.com/ramensoftware/windhawk-mods/issues/4854).
- Open issue #3808: the taskbar becomes unavailable after an accent-color change — [#3808](https://github.com/ramensoftware/windhawk-mods/issues/3808).

**taskbar-auto-hide-when-maximized (m417z)**
- Hooks `TrayUI::_Hide`, `TrayUI::Unhide`, `TrayUI::WndProc`, `GetStuckMonitor` and `GetStuckRectForMonitor` in explorer.exe — [local source lines 1428-1466](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-auto-hide-when-maximized.wh.cpp).
- A community "multi-monitor fix 1.3.0" PR was closed without merging — [PR #6788](https://github.com/ramensoftware/windhawk-mods/pull/6788).

**slick-window-arrangement (m417z)**
- The slide after a window is flung is driven by `SetTimer(nullptr, 0, 10, proc)`. Every tick moves the window and multiplies the velocity by `(100 - slowdown)/100`, so the decay is per tick, not per unit of time — [local source lines 626, 723-726](file:///C:/ProgramData/Windhawk/ModsSource/slick-window-arrangement.wh.cpp).
- Since Windows 10 2004, processes that have not called `timeBeginPeriod` get no guarantee of better than the default resolution. Since Windows 11, occluded or minimized window-owning processes lose that guarantee as well — [timeBeginPeriod docs](https://learn.microsoft.com/en-us/windows/win32/api/timeapi/nf-timeapi-timebeginperiod).
- Issue history:
  - closed #6779: window jumps about 853 px off-screen in a loop on a mixed-DPI secondary monitor — [#6779](https://github.com/ramensoftware/windhawk-mods/issues/6779)
  - open #5473: Chromium/Electron apps sometimes refuse to aerosnap — [#5473](https://github.com/ramensoftware/windhawk-mods/issues/5473)
  - open #5817: blocks split-screen mode — [#5817](https://github.com/ramensoftware/windhawk-mods/issues/5817)
  - older closed reports: resize frame freezes and windows freeze when snapping — [#516](https://github.com/ramensoftware/windhawk-mods/issues/516), [#56](https://github.com/ramensoftware/windhawk-mods/issues/56)

**file-explorer-content-animation (crazyboyybs)**
- Uses DirectComposition animations (`IDCompositionAnimation`) and `DCompositionWaitForCompositorClock`, reads `dmDisplayFrequency`, and has one `Sleep(8)`. Its 1.0.3 notes say scrolling during an animation "no longer flashes empty, also with smooth scrolling mods" and add a "Styler text compatibility" option for Explorer Styler — [local source lines 33-61, 4427, 4898, 5588](file:///C:/ProgramData/Windhawk/ModsSource/file-explorer-content-animation.wh.cpp).
- Open issue #7135 (2026-11-08): Explorer glitches on its first open after the PC is idle; a small window appears first, then expands. The contributor asked the reporter to disable fade, and the reporter replied "After turning it off, this problem really went away" — [#7135](https://github.com/ramensoftware/windhawk-mods/issues/7135).
- Closed #6996: text fails to invert on build 26300.9818 (this machine's build family); fixed in 1.0.3 — [#6996](https://github.com/ramensoftware/windhawk-mods/issues/6996).
- Other open issues:
  - repeated explorer.exe crashes — [#5283](https://github.com/ramensoftware/windhawk-mods/issues/5283)
  - Control Panel bug — [#5856](https://github.com/ramensoftware/windhawk-mods/issues/5856)
  - Explorer sometimes does not start — [#4317](https://github.com/ramensoftware/windhawk-mods/issues/4317)

**smooth-scroll-win32 (crazyboyybs)**
- Has a pacer thread that loads dcomp.dll with `LoadLibraryExW(... LOAD_LIBRARY_SEARCH_SYSTEM32)` and uses `DCompositionWaitForCompositorClock`. It also derives a frame period from `EnumDisplaySettingsW` `dmDisplayFrequency`, with a 16667 µs fallback — [local source lines 355-363, 2644-2652](file:///C:/ProgramData/Windhawk/ModsSource/smooth-scroll-win32.wh.cpp).
- Open issues:
  - scrolling "jams" near the top in very large folders — [#5462](https://github.com/ramensoftware/windhawk-mods/issues/5462)
  - breaks Control Panel scrolling — [#4069](https://github.com/ramensoftware/windhawk-mods/issues/4069)
  - scrolling focuses an unfocused window — [#3749](https://github.com/ramensoftware/windhawk-mods/issues/3749)

**gpu-accelerated-explorer-view (DarkionAvey)**
- Replaces Explorer's list/grid views with its own GPU renderer. It has its own smooth scrolling, hover animation and touchpad DirectManipulation, and paces on `DCompositionWaitForCompositorClock(1,&wake,INFINITE)` with a `DwmFlush` fallback — [local source lines 4, 25, 35, 2490-2499](file:///C:/ProgramData/Windhawk/ModsSource/gpu-accelerated-explorer-view.wh.cpp).
- Created 2026-10-24, with many open functional issues from November 2026: sorting, rename prompt, drag, theme ignored in Open/Save dialogs, and others — [issue search](https://github.com/ramensoftware/windhawk-mods/issues?q=gpu-accelerated-explorer-view), e.g. [#7790](https://github.com/ramensoftware/windhawk-mods/issues/7790), [#7279](https://github.com/ramensoftware/windhawk-mods/issues/7279). Bugs are tracked in the author's repo — [author repo](https://github.com/DarkionAvey/windhawk-gpu-accelerated-explorer-view/issues).

**taskbar-dock-animation (Ph0en1x-dev)**
- Runs on XAML `CompositionTarget::Rendering`, which fires once per composed frame. Smoothing is frame-rate independent (`alpha = 1 - exp(-lerpSpeed*dtSec)`), but `deltaTime` is truncated to whole milliseconds (`duration_cast<milliseconds>`) — [local source lines 453, 1073-1085](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-dock-animation.wh.cpp).
- Open #3632: a button jumps abruptly instead of easing when the idle animation is interrupted. The contributor says it is fixed only in the separate "Taskbar Dock Animation Plus" mod — [#3632](https://github.com/ramensoftware/windhawk-mods/issues/3632).
- Open #3593: icons freeze expanded when the pointer moves between two displays through the taskbar edge — [#3593](https://github.com/ramensoftware/windhawk-mods/issues/3593).

**windows-11-*-styler (m417z) family**
- These mods use the XAML Diagnostics API. In #1504 (Task View memory leak), m417z wrote that the leak comes from the XAML Diagnostics API itself and that the API "was observed to cause crashes in some cases"; v1.9 improved it — [#1504](https://github.com/ramensoftware/windhawk-mods/issues/1504).
- Open #2493, "Win + tab = sluggish animation": the sluggishness "persists even after exiting win tab when maximizing/minimizing apps". Removing Taskbar Styler eliminates the lag, the Start/Notification Center stylers don't cause it, and there is "no lag when a solid color is used instead of a wallpaper". m417z said v1.9 brought improvements — [#2493](https://github.com/ramensoftware/windhawk-mods/issues/2493).
- A taskbar that hangs while apps update progress continuously was attributed to the styler keeping XAML Diagnostics active — [#570](https://github.com/ramensoftware/windhawk-mods/issues/570).
- Centered/dock-like styler themes (including WindowGlass) stop showing the auto-hidden taskbar on hover after Windows' new taskbar auto-hide animations. Users' workaround: `ViVeTool /reset /id:41356296` — [#3256](https://github.com/ramensoftware/windhawk-mods/issues/3256).
- WindowGlass cuts off the taskbar in fullscreen on dual monitors — [#4498](https://github.com/ramensoftware/windhawk-mods/issues/4498).
- Explorer Styler: the desktop context-menu fade disappears. m417z suspects a XAML Diagnostics side effect and noted that "XAML diagnostics are process-wide" — [#7319](https://github.com/ramensoftware/windhawk-mods/issues/7319).

**taskbar-icon-size**
- Broke on 25H2+ Beta/Dev/Canary (the reporter says taskbar-dock-animation was "also affected"). The maintainer notes that preview builds without published debug symbols are not supported — [#3458](https://github.com/ramensoftware/windhawk-mods/issues/3458).

### Inferences
- With every unedited mod already at its latest upstream code, "update to fix" is not an option. Mitigation has to come from settings, disabling, or local patches.
- Slick's 10 ms USER timer fires at the default timer tick (~15.6 ms) unless the hosting app has raised its resolution. The slide therefore runs at roughly 64 Hz with tick-to-tick jitter and is not aligned to 60 or 120 Hz vblank, so it looks uneven on a 120 Hz panel. Because the decay is per tick, the slide's length and speed also change with the timer resolution of whichever process owns the window.
- Truncating the dock's per-frame `dt` to whole milliseconds (8.33 → 8 at 120 Hz, 16.67 → 16 at 60 Hz) under-advances the smoothing by about 4% and alternates 8/9 ms steps. That is a subtle, mostly invisible jitter, but compounded with `LerpSpeed=36` it makes hover easing feel "floaty".
- Insider build 26300 carries the same risk class as #6534 and #3458: symbol-hooking taskbar mods (`TrayUI::*`, XAML element names) can partially stop applying after a flight, and Windows' new native taskbar animations can interfere.

### Gaps
- No public report specifically about "stutter at 120 Hz / dynamic refresh rate" exists for slick-window-arrangement, smooth-scroll-win32, gpu-accelerated-explorer-view or the dock mod. The 120 Hz analysis above comes from reading the source, not from a reproduction.
- The Windhawk Discord (where the windows-animations beta with the #6256 fix is posted) and Reddit were not searched in depth; the beta's contents are unknown.

## 2. Overlapping hooks and conflicts between the installed mods

### Takeaway
There are four overlap clusters:
- **Window open/close/minimize animations:** windows-animations alone. Slick only animates drag/fling movement, so the two don't double-animate. However, both act on the same windows and Slick's ~64 Hz slide sits next to WA's 120 Hz-paced effects.
- **Taskbar:** the Styler (XAML Diagnostics) plus dock animation (XAML `Rendering`) plus icon-size plus clock and tray mods all restyle the same XAML tree. Autohide-instant-show and auto-hide-when-maximized both drive the same `TrayUI` hide/show state machine.
- **Explorer content:** gpu-accelerated-explorer-view, smooth-scroll-win32, file-explorer-content-animation and Explorer Styler (LiquidGlass + acrylic) all act on the same views or frame.
- **Translucency:** WindowGlass, LiquidGlass and acrylic, combined with snapshot animations, cause the black flash (#6256) and the sluggish Task View/min-max behaviour (#2493).

### Cited Findings
- taskbar-autohide-instant-show and the (disabled) taskbar-auto-hide-speed both hook `TrayUI::SlideWindow`, so they must never be enabled together — [instant-show line 706](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-autohide-instant-show.wh.cpp); [auto-hide-speed line 445](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-auto-hide-speed.wh.cpp).
- auto-hide-when-maximized hooks `TrayUI::_Hide`/`Unhide`/`WndProc` and arms `SetTimer(hWnd, kTrayUITimerHide, 0, nullptr)` — [local source lines 893, 948, 1428-1466](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-auto-hide-when-maximized.wh.cpp). Instant-show's edge detection posts `WM_TIMER` id 3 to the taskbar and, in the local build, promotes it to `HWND_TOPMOST` — [local source ~line 642-656](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-autohide-instant-show.wh.cpp).
- The instant-show issue tracker has reports of the taskbar bouncing (#6848) and reappearing by itself (#4066), and one reporter of #4066 says the similar "Taskbar Auto-Hide Speed" mod does not have this behavior — [#4066](https://github.com/ramensoftware/windhawk-mods/issues/4066), [#6848](https://github.com/ramensoftware/windhawk-mods/issues/6848).
- #3593 was reproduced with taskbar-icon-size, taskbar-labels and notification-icon-spacing enabled alongside the dock mod — [#3593](https://github.com/ramensoftware/windhawk-mods/issues/3593). Icon-size breakage on preview builds also affected dock animation — [#3458](https://github.com/ramensoftware/windhawk-mods/issues/3458).
- Taskbar Styler lag is triggered "by any change to the taskbar — even by apps … like TranslucentTB" — [#2493](https://github.com/ramensoftware/windhawk-mods/issues/2493).
- Windows Animations shows a black screen flash with Translucent Windows + Explorer Styler transparency — [#6256](https://github.com/ramensoftware/windhawk-mods/issues/6256).
- file-explorer-content-animation explicitly handles "smooth scrolling mods" and the Windows 11 File Explorer Styler — [local source lines 33-34, 61](file:///C:/ProgramData/Windhawk/ModsSource/file-explorer-content-animation.wh.cpp).
- gpu-accelerated-explorer-view ships its own smooth scrolling (enabled here: `Navigation.smoothScrolling=1`) — [local source line 35](file:///C:/ProgramData/Windhawk/ModsSource/gpu-accelerated-explorer-view.wh.cpp); registry.
- XAML Diagnostics are process-wide, so a Styler in explorer.exe affects every XAML surface hosted there — [#7319](https://github.com/ramensoftware/windhawk-mods/issues/7319).

### Inferences
- **Smooth scrolling in Explorer can be applied twice.** gpu-accelerated-explorer-view's own smooth scroll and smooth-scroll-win32 may both act on Explorer views. Where GPU view replaces the list view, smooth-scroll-win32 probably has no target. In views GPU view doesn't replace (navigation pane, dialogs, Control Panel), smooth-scroll-win32 still runs. Mixed scroll physics between panes can feel "glitchy". Not reproduced.
- **Explorer-window open/navigate is touched by four mods at once.** windows-animations (launch/restore), file-explorer-content-animation (first-open delay 120 ms + fade), gpu-accelerated-explorer-view (new renderer) and Explorer Styler (acrylic/LiquidGlass + XAML Diagnostics) all act on it. That is the most likely place for a one-frame flash or mis-sized first frame (compare #7135 and #6256).
- **The autohide pair is a state-machine overlap rather than a hook collision.** If auto-hide-when-maximized toggles auto-hide while instant-show is mid-animation or forcing topmost, short show/hide bounces or z-order flicker are plausible.

### Gaps
- No issue was found that directly reports windows-animations conflicting with slick-window-arrangement, or gpu-accelerated-explorer-view conflicting with smooth-scroll-win32. These remain hypotheses for the isolation plan.

## 3. Locally edited mods: what the edits fix, what residual jank remains, and concrete code improvements

### Takeaway
- **windows-animations `_drr`.** It correctly targets a real upstream gap: upstream paces to `EnumDisplaySettings`, which under Dynamic Refresh Rate (DRR) reports the virtualized base rate, and it never requests a boost. The fix is to boost the compositor clock and pace CPU frames on it. Upstream 1.3.7, the latest version, does not contain any of this.
- **taskbar-autohide-instant-show `_timing`.** It fixes the root cause of upstream #3894: a fixed frame count paced by coarse `Sleep`. It also adds a DRR boost and a z-order fix.
- **Residual risks:**
  - `_drr`: the GPU path (enabled in this setup) is still paced by a free-running 120 Hz timer rather than the compositor clock. The boost and clock are only used where dcomp.dll happens to be loaded already.
  - `_timing`: it still relies on `Sleep`, whose granularity in explorer.exe can be about 15.6 ms. It now also sleeps after `DwmFlush` in the fade modes, and boosts DRR only for fade types.
- **dynamic-island `_weatherfix`.** The local source is now identical to upstream 1.4.0. The edit survives only as an orphaned DLL, and the mod is disabled.

### Cited Findings
**windows-animations `_drr` vs upstream 1.3.7** (upstream at commit [b54d0b4](https://github.com/ramensoftware/windhawk-mods/commit/b54d0b4fdde083aa1d4e4e708a17153288a2e114); the diff is about 140 added lines, nothing else changed)
- New `GetDynamicRefreshCeiling(HWND)`: calls `QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS | QDC_VIRTUAL_MODE_AWARE | QDC_VIRTUAL_REFRESH_RATE_AWARE)`, takes only paths with `DISPLAYCONFIG_PATH_BOOST_REFRESH_RATE` on the window's monitor, and returns the target mode `vSyncFreq` (24-1000 Hz). Otherwise it returns 0 — [local source ~line 1207](file:///C:/ProgramData/Windhawk/ModsSource/windows-animations.wh.cpp).
- New `ScopedAnimationCompositorClock`:
  - resolves `DCompositionBoostCompositorClock` and `DCompositionWaitForCompositorClock` via `GetModuleHandleW(L"dcomp.dll")`, with no `LoadLibrary`
  - calls `boost_(TRUE)` for the animation's lifetime and `boost_(FALSE)` in the destructor
  - waits per frame with `wait_(1, &clockEvent_, 34) == WAIT_OBJECT_0 + 1`

  See [local source ~lines 1270-1317](file:///C:/ProgramData/Windhawk/ModsSource/windows-animations.wh.cpp).
- Window-switch thumbnail loop: `FlushDwmOrYield()` is replaced by `if (!compositorClock.RefreshHz() || !compositorClock.WaitForNextFrame()) FlushDwmOrYield();`.
- Main `RunLoop()` changes:
  - `displayRefreshHz = boostedRefreshHz`, so the 120 Hz deadline interval drives `frameIntervalTicks`
  - `waitForClock = boostedRefreshHz && !usingGpuBackend && hasPresentedFrame`
  - the waitable-timer deadline is skipped when a clock tick was observed
  - the CPU path's extra `FlushDwmOrYield()` is dropped when boosted (`!usingGpuBackend && !boostedRefreshHz && ...`)

  See [local source lines 10199-10233, 10276-10296, 10378-10403](file:///C:/ProgramData/Windhawk/ModsSource/windows-animations.wh.cpp).
- What upstream does: it reads `EnumDisplaySettingsW(..., ENUM_CURRENT_SETTINGS)`, uses `dmDisplayFrequency` as `displayRefreshHz`, and paces with `CreateWaitableTimerExW(CREATE_WAITABLE_TIMER_HIGH_RESOLUTION)` — [local source lines 8773-8778, 10226-10233](file:///C:/ProgramData/Windhawk/ModsSource/windows-animations.wh.cpp) (identical upstream).
- Microsoft on DRR:
  - The boost "performs a light-weight configuration change that doesn't issue any notifications" and must be abstracted from most applications, "which continue to believe that the system is running at the lower frequency". Virtualization issues "only every other vblank" — [Compositor clock](https://learn.microsoft.com/en-us/windows/win32/directcomp/compositor-clock/compositor-clock).
  - The compositor clock lets apps "observe the true refresh rate" when boosted.
  - Apps with multiple boost requests "can check the reference count to determine how many times to unboost".
  - Boosting "is completely compatible" when DRR is off (1x).
  - `DCompositionWaitForCompositorClock` returns `WAIT_OBJECT_0 + count` on a clock tick, and the clock "will always wake at the vertical blank of a monitor, or on another timer" — [Compositor clock](https://learn.microsoft.com/en-us/windows/win32/directcomp/compositor-clock/compositor-clock).
  - `DCompositionBoostCompositorClock` "Requests that the system dynamically switch to a higher refresh rate"; minimum build 22000 — [docs](https://learn.microsoft.com/en-us/windows/win32/api/dcomp/nf-dcomp-dcompositionboostcompositorclock).
- DXGI under DRR: "a swap chain is virtualized to always see a fraction of the refresh rate—60Hz if the DRR mode is 120Hz". `DXGIDisableVBlankVirtualization` disables this "for the entire process" and "can't be disabled for the lifetime of the process" (that is, the change can't be reverted) — [DXGIDisableVBlankVirtualization](https://learn.microsoft.com/en-us/windows/win32/api/dxgi1_6/nf-dxgi1_6-dxgidisablevblankvirtualization). The mod does not call it (grep).
- Other mods on this machine already use the compositor clock the "canonical" way:
  - gpu-accelerated-explorer-view: `waitForClock(1,&wake,INFINITE)` and checks `WAIT_OBJECT_0+1` — [local source lines 2490-2499](file:///C:/ProgramData/Windhawk/ModsSource/gpu-accelerated-explorer-view.wh.cpp)
  - smooth-scroll-win32: loads dcomp with `LoadLibraryExW(L"dcomp.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32)` — [local source line 2647](file:///C:/ProgramData/Windhawk/ModsSource/smooth-scroll-win32.wh.cpp)
- This machine's windows-animations settings: `gpu_acceleration=1` for both minimize/restore and close, so most animations take the GPU path, which is not clock-paced in `_drr`.

**taskbar-autohide-instant-show `_timing` vs upstream 2.2** (upstream at commit [8346ae1](https://github.com/ramensoftware/windhawk-mods/commit/8346ae1c33be7e1d792c7e8351455d26862a2aa0))
- Upstream loop: `frameDuration = 1000.0 / frameRate; totalFrames = duration / frameDuration; t = i / totalFrames`. Non-fade modes sleep `Sleep_Original((DWORD)(sleepMs + 0.5))`; fade modes only call `DwmFlush()`.
- Local loop:
  - `t = min(1.0, (TimerGetSeconds() - startTime) / durationSeconds)` (comment: "DwmFlush can span different numbers of milliseconds under DRR")
  - `nextFrameTime = max(now, nextFrameTime + frameSeconds)`, then `Sleep_Original(ceil(sleepMs))` if `sleepMs > 0.5`, now for every mode including fade
  - `ScopedTaskbarRefreshBoost refreshBoost(useFade && frameRate >= 100)`

  See [local source lines 284-306, 322-331, 351-437](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-autohide-instant-show.wh.cpp).
- Z-order addition: in the edge-detection retry loop, if the taskbar is not hidden, lacks `WS_EX_TOPMOST`, and the pointer is inside its rect, the mod calls `SetWindowPos(hTaskbar, HWND_TOPMOST, ..., SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE|SWP_NOOWNERZORDER|SWP_ASYNCWINDOWPOS)`. Comment: "Explorer can unhide the taskbar behind a maximized app" — [local source ~lines 642-657](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-autohide-instant-show.wh.cpp).
- The mod never calls `timeBeginPeriod`/`NtSetTimerResolution` (grep). The timeBeginPeriod docs say processes that haven't called it get no guarantee of better than the default resolution — [timeBeginPeriod](https://learn.microsoft.com/en-us/windows/win32/api/timeapi/nf-timeapi-timebeginperiod).
- #3894's numbers (60 → "30 or 45", 75-80 → "resembles 60", fade mode unaffected) match the Sleep-quantization arithmetic below — [#3894](https://github.com/ramensoftware/windhawk-mods/issues/3894).
- Both the `_zorder` and `_timing` DLLs exist next to the official `taskbar-autohide-instant-show_2.2_378168.dll`. The registry's `LibraryFileName` is `..._timing.dll`, and the current source contains both the timing and z-order changes (local directory listing and registry).

**dynamic-island-for-windows**
- The local source diffs to zero lines against upstream 1.4.0 ([commit 54af632](https://github.com/ramensoftware/windhawk-mods/commit/54af632874bbd94e0a49897b9c0905e9ebe97635)). `Engine\Mods\64` holds both `_495192.dll` and `_weatherfix.dll`, but the registry `LibraryFileName` is `dynamic-island-for-windows_1.4.0_495192.dll` and the mod is `Disabled=1` (local).

### Inferences
**Which upstream bug each edit addresses**
- `_drr`. Under "Dynamic (120 Hz)" mode, `EnumDisplaySettings` returns the virtualized base rate (60), going by Microsoft's description of DRR virtualization. Upstream then (1) caps its waitable-timer pacing at 60 fps and (2) never requests a boost, so animations render at 60 while the cursor and scrolling run at 120. The user's edit fixes both. Upstream has no equivalent as of 1.3.7. #6234 (lag at 120 Hz) is the closest upstream thread, so the edit is not superseded.
- `_timing`. Explorer runs at the default ~15.625 ms timer tick, so:
  - `Sleep(16)` lasts about 2 ticks (~31 ms, ~32 fps);
  - `Sleep(12-13)` lasts about 1 tick (~15.6 ms, ~64 fps);
  - with a fixed `totalFrames`, oversleeping also stretches the animation's wall-clock duration.

  This reproduces #3894 exactly. The time-based `t` fixes the duration stretch and makes the animation robust to variable `DwmFlush` periods under DRR.
- `_zorder`. Addresses the taskbar being unhidden underneath a maximized window, a symptom adjacent to #4066, #6848 and #4854 (no exact upstream issue found).

**Residual jank risks and suggested patches**

*windows-animations `_drr`*

W1. **The GPU path is not clock-paced.**
- The setting `gpu_acceleration=1` is the common path here. In the GPU path, `waitForClock` is false (`!usingGpuBackend`), so pacing is the DXGI frame-latency waitable plus a free-running high-resolution timer at 1/120 s.
- A timer that is not phase-locked to vblank drifts against DWM's 120 Hz cadence. The result is an occasional doubled or skipped frame (beat jitter), which reads as "slightly glitchy".
- Suggestion: use the compositor clock for both backends and keep the latency waitable only for back-pressure.
  ```cpp
  const bool waitForClock = boostedRefreshHz && hasPresentedFrame; // drop !usingGpuBackend
  ...
  const bool observedClockTick = waitForClock && compositorClock.WaitForNextFrame();
  if (refreshDeadlinePacing && !observedClockTick) WaitForRefreshDeadline();
  // keep the reserveGpuFrameSlot (frame-latency waitable) wait as is
  ```
- Do not "fix" this with `DXGIDisableVBlankVirtualization()`. The mod is injected into arbitrary apps, and that call is process-wide and cannot be undone (Microsoft docs).

W2. **Boost and clock only work where dcomp.dll is already loaded.**
- `GetModuleHandleW(L"dcomp.dll")` returns null in classic Win32 apps that never load DirectComposition. Those apps silently fall back to upstream behaviour: 60 Hz-capped pacing under DRR, with no boost.
- Result: some apps animate at 120 and others at 60, which feels inconsistent.
- Suggestion (same pattern as smooth-scroll-win32):
  ```cpp
  static HMODULE DcompModule() {
      static HMODULE m = LoadLibraryExW(L"dcomp.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
      return m;
  }
  // in ScopedAnimationCompositorClock: const HMODULE module = DcompModule();
  ```

W3. **The boost arrives late.**
- The boost is requested only when the render loop starts, after snapshot preparation. The first frames can therefore present at 60 before DWM switches to 120, giving a visible cadence step at the start.
- Each animation also unboosts at the end, so rapid sequences (Win+D, several minimizes) can ping-pong 60↔120.
- Suggestions:
  - Boost at the earliest hook point (when the minimize/restore/close is intercepted).
  - Release with a short linger (~200 ms), e.g. a refcounted global plus a one-shot timer that does `boost(FALSE)` only if no new animation started.

W4. **QueryDisplayConfig runs on every animation start.**
- The full `QueryDisplayConfig` + `DisplayConfigGetDeviceInfo` sweep sits on the critical path. Its cost is not measured here and can be milliseconds on some drivers.
- Suggestion: cache per `HMONITOR` and invalidate on `WM_DISPLAYCHANGE` or after ~2 s. Or derive the true period from the clock itself, which also tracks Fn+R 60↔120 switches without a query:
  ```cpp
  LARGE_INTEGER a, b, f; QueryPerformanceFrequency(&f);
  wait_(0, nullptr, 34); QueryPerformanceCounter(&a);
  wait_(0, nullptr, 34); QueryPerformanceCounter(&b);
  double hz = double(f.QuadPart) / double(b.QuadPart - a.QuadPart); // ≈120 when boosted
  ```

W5. **The 34 ms wait timeout is long.**
- If a tick doesn't come, one frame stalls 34 ms (about 4 frames at 120 Hz) before falling back to the timer or `DwmFlush`.
- Suggestion: use a timeout of about 2× the expected interval: `wait_(1, &clockEvent_, max(10u, 2000u / refreshHz_))`.

W6. **Not covered by the edit.**
- Effect cost: the configured `ink_splash` and `perlin` are among the heavier effects, and the author says optimizations exist "only for certain effects so far" (#6234).
- The black flash with translucency (#6256) is an upstream bug, fix pending.

*taskbar-autohide-instant-show `_timing`*

T1. **Sleep after DwmFlush in fade modes, including the configured `slideFade`.**
- `DwmFlush` already blocks to the next composition. Whenever it returns more than 0.5 ms before `nextFrameTime`, the added `Sleep_Original(1..)` can last up to a whole ~15.6 ms tick, which skips 1-2 vblanks at 120 Hz. Upstream's fade path did not sleep.
- Fix: in fade/DwmFlush modes, let `DwmFlush` (or the compositor clock) be the only pacer. Throttle only when the user asks for fewer fps than the display delivers, using a high-resolution waitable timer instead of `Sleep`.

T2. **Slide-only modes still pace on Sleep alone, without a boost.**
- At the default tick, a 120 fps target yields at most ~64 fps with uneven steps, and these modes don't request the DRR boost.
- Suggested shape:
  ```cpp
  ScopedTaskbarRefreshBoost refreshBoost(frameRate > 60);       // all modes, not only fade
  static HANDLE timer = CreateWaitableTimerExW(nullptr, nullptr,
      CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
  ...
  // after SetWindowPos/SetLayeredWindowAttributes for this frame:
  DwmFlush();                                                   // vsync-align every mode
  if (t >= 1.0) break;
  const double now = TimerGetSeconds();
  nextFrameTime = (std::max)(now, nextFrameTime + frameSeconds);
  if (frameRate < currentRefreshHz && nextFrameTime - now > 0.0005) {   // cap only below refresh
      LARGE_INTEGER due{ .QuadPart = -(LONGLONG)((nextFrameTime - now) * 1e7) };
      SetWaitableTimer(timer, &due, 0, nullptr, nullptr, FALSE);
      WaitForSingleObject(timer, 50);
  }
  ```
- `currentRefreshHz` can come from the same compositor-clock period measurement as W4. Alternatively, replace `DwmFlush` with `DCompositionWaitForCompositorClock(0, nullptr, 50)`.

T3. **The native-slide path (`Sleep_Hook`) still has the same granularity.**
- It sleeps `(int)(frameTotalTime - frameElapsedTime + 0.5)` ms (unchanged upstream code). This matters only if the animation type is switched back to the native slide.

T4. **The z-order fight risk.**
- Forcing `HWND_TOPMOST` can fight Explorer's own topmost management for fullscreen or "rude" windows, causing flicker or the taskbar staying over fullscreen content.
- Suggested guard, plus restoring the original state when the taskbar hides again if the mod promoted it:
  ```cpp
  QUERY_USER_NOTIFICATION_STATE s{};
  if (SUCCEEDED(SHQueryUserNotificationState(&s)) &&
      (s == QUNS_BUSY || s == QUNS_RUNNING_D3D_FULL_SCREEN || s == QUNS_PRESENTATION_MODE))
      return;  // don't promote over fullscreen content
  ```

T5. **Insider fragility.** #6534 shows that instant-show's animations can break on newer Insider flights. The local edits don't address symbol or hook drift.

*dynamic-island `_weatherfix`*
- Because the current source equals upstream 1.4.0, re-enabling the mod would load the official build. The weather fix would have to be re-applied from wherever its source was kept. It is irrelevant to the current stutter because the mod is disabled.

### Gaps
- It is not verified on this machine whether `GetDynamicRefreshCeiling` actually returns 120 (that requires DRR "Dynamic" mode and AMD driver support for the boost flag) or how the Fn+R OEM toggle maps to DRR vs fixed modes.
- The phase behaviour of the composition swap chain's frame-latency waitable under DRR boost (virtualized or not) is not documented in the sources read. The W1 beat-jitter claim is reasoning, not measurement.
- The Windows Animations telemetry option (`diagnostics.performance_telemetry`, currently 0) could quantify frame pacing, but enabling it changes settings and was out of scope.

## 4. Current mod settings that affect smoothness (read from HKLM\SOFTWARE\Windhawk\Engine\Mods\<id>\Settings)

### Takeaway
No setting is outright broken. The notable smoothness-relevant choices are:
- heavy effects in windows-animations: `ink_splash`, `perlin`, GPU on;
- a lowered dock `LerpSpeed` (36 vs default 60);
- Slick's sliding animation turned on;
- the Explorer content-animation fade, the setting implicated in #7135;
- double smooth-scrolling paths in Explorer;
- WindowGlass/LiquidGlass translucency on every surface.

### Cited Findings
All of the following come from a local registry read (`HKLM\SOFTWARE\Windhawk\Engine\Mods\<id>\Settings`):
- **windows-animations:**
  - minimize/restore: minimize, restore and launch animation all 1; `effect_style=ink_splash`, `duration_ms=320`, `gpu_acceleration=1`
  - close: `close_animation=1`, `effect_style=perlin`, `duration_ms=315`, `shatter_block_size=5`, `gpu_acceleration=1`
  - window switch: `switch_animation=1`, `duration_ms=167`
  - `performance_telemetry=0`
  - Exclude list includes dwm.exe, TextInputHost, ShellExperienceHost, StartMenuExperienceHost, SearchHost and mmc
- **taskbar-autohide-instant-show (`_timing`):** `animationType=slideFade`, `showDuration/hideDuration=200`, `frameRate=120`, `showSpeedup/hideSpeedup=400`, `unhideDelay=1`, `hideDelay=1`, `edgeDetection=1`.
- **taskbar-auto-hide-when-maximized:** `mode=intersected`, `foregroundWindowOnly=0`, `primaryMonitorOnly=0`.
- **taskbar-auto-hide-speed (disabled):** `frameRate=90`, `vsync=1`, `showSpeedup/hideSpeedup=250`.
- **slick-window-arrangement:** `SnapWindowsWhenDragging=1`, `SnapWindowsDistance=25`, `SlidingAnimation=1`, `SnapWindowsWhenSliding=1`, `SlidingAnimationSlowdown=15` (the default per [local source line 51](file:///C:/ProgramData/Windhawk/ModsSource/slick-window-arrangement.wh.cpp)), Alt disables snapping.
- **smooth-scroll-win32:** `springConstant=500`, `dampingX10=12`, `overshoot=0`, `smoothOnly=0`.
- **file-explorer-content-animation:** `duration=250`, `distance=40`, `fade=1`, `motion=1`, `stagger=0`, `pageTransitions=0`, `animateNavPane=0`, `stylerTextCompatibility=0`, `firstOpenDelay=120`, `navigationDelay=40`.
- **gpu-accelerated-explorer-view:** `Navigation.smoothScrolling=1`, `Hover.animateHover=1`, `touchpadDirectManipulation=1`, `showScrollbar=1`, `zebraStripes=1`.
- **taskbar-dock-animation:**
  - `AnimationType=0`, `MaxScale=130`, `EffectRadius=100`, `SpacingFactor=50`, `BounceDelay=500`, `FocusDuration=150`
  - `LerpSpeed=36` — the default is 60 per [local source line 206](file:///C:/ProgramData/Windhawk/ModsSource/taskbar-dock-animation.wh.cpp)
- **taskbar-icon-size:** `TaskbarHeight=72`, `IconSize=32`, `TaskbarButtonWidth=44`.
- **Stylers:**
  - Taskbar: `WindowGlass_variant_FullLength` (plus JetBrains Mono on the clock/date TextBlocks, and a `RenderTransform` on DateInnerTextBlock)
  - Start menu: `WindowGlass`
  - Notification center: `WindowGlass`
  - File Explorer: `LiquidGlass` + `backgroundTranslucentEffect=acrylicblur`
  - `xamlDiagnosticsHandling=alert`
- **change-more-fonts:** JetBrains Mono replacement with GDI and DirectWrite hooks active.
- **Engine and app:** `SafeMode=0`, `InjectIntoGames=0`, `InjectIntoCriticalProcesses=0`, `AlwaysCompileModsLocally=0`.

### Inferences
- **`LerpSpeed=36`** makes hover magnification lag the pointer more than the default does. Combined with whole-millisecond `dt` truncation, this can read as "rubbery" rather than smooth. Try the default 60.
- **`fade=1` in file-explorer-content-animation** is the exact option whose removal fixed the first-open-after-idle glitch in #7135.
- **Slick's `SlidingAnimation=1`** turns every window fling into a timer-driven ~64 Hz glide, which is the most likely visible "glitch" while moving windows on a 120 Hz panel.
- **`unhideDelay=1`/`hideDelay=1`** in instant-show and `mode=intersected` in auto-hide-when-maximized make hide/show very eager. This increases the chance of bounce-type artifacts (#6848, #4066), especially when a maximized window intersects the taskbar.

### Gaps
- Per-setting defaults for windows-animations' effects, and their relative GPU cost, were not benchmarked.

## 5. Ordered isolation plan and recommended settings

### Takeaway
Treat the two edited mods as the baseline you want to keep and test everything else against them. Isolate by cluster: window movement, taskbar, Explorer, then translucency. Pin the display mode first, because DRR switching is itself a variable. Use Windhawk's per-mod toggles; Safe Mode or exiting Windhawk gives a no-mods baseline.

### Cited Findings
- Windhawk 1.7.3 has an app-level `SafeMode` setting, stored as `HKLM\SOFTWARE\Windhawk\Settings\SafeMode` (currently 0). Its UI exposes safe mode, "Check for updates" and per-mod enable/disable — local registry; [installed UI bundle](file:///C:/Program%20Files/Windhawk/UI/resources/app/extensions/windhawk/dist/extension.js).
- The maintainers' debug procedure: disable the mod → Advanced tab → set "Debug logging: Detailed debug logs" → "Show log output" → enable the mod → reproduce — [#3458 comment](https://github.com/ramensoftware/windhawk-mods/issues/3458), [Troubleshooting wiki](https://github.com/ramensoftware/windhawk/wiki/Troubleshooting).
- Under DRR the system "speeds up" only for certain latency-sensitive operations. Boosting is a "light-weight configuration change", so animation smoothness under "Dynamic" depends on which code requests boosts — [Compositor clock](https://learn.microsoft.com/en-us/windows/win32/directcomp/compositor-clock/compositor-clock).
- Known trigger and fix pairs to test directly:
  - fade off → #7135 gone — [#7135](https://github.com/ramensoftware/windhawk-mods/issues/7135)
  - a solid-color wallpaper or no Taskbar Styler → #2493 lag gone — [#2493](https://github.com/ramensoftware/windhawk-mods/issues/2493)
  - ViVeTool reset of feature id 41356296 restored styler hover with auto-hide — [#3256](https://github.com/ramensoftware/windhawk-mods/issues/3256)
- The official DLLs remain on disk next to the edited ones (`windows-animations_1.3.7_436459.dll`, `taskbar-autohide-instant-show_2.2_378168.dll`) — local listing of `Engine\Mods\64`.

### Inferences
**Ordered plan** (stop at the first step that removes the glitch; test each step for a few minutes with the same actions: minimize/restore, open/close Explorer, Win+Tab, window fling, taskbar hover, autohide show/hide, Explorer scroll):

0. **Pin the variable that isn't a mod.** Test once at fixed 120 Hz (DRR off) and once at fixed 60 Hz on AC power. If the glitch only appears in "Dynamic" mode, the cause is boost/virtualization behaviour (sections 1 and 3: mods pacing on `EnumDisplaySettings`) or the AMD driver, not a single mod.
1. **No-mods baseline.** Enable Windhawk Safe Mode, or exit Windhawk from the tray, then restart explorer. If the glitch persists, the cause is outside Windhawk (driver, DRR, OS build).
2. **Window-movement cluster.**
   - First set slick-window-arrangement `SlidingAnimation=0`, keeping snapping, and test flings. Its 10 ms `SetTimer` slide is the most structurally non-vsync animation on the system.
   - Then disable Slick entirely.
3. **Translucency and Styler cluster.**
   - Switch Taskbar Styler to no theme (or disable it), then Start and Notification Center Stylers, then Explorer Styler (LiquidGlass + acrylic).
   - Watch Win+Tab, min/max and Explorer launch. Reports: #2493, #1504, #6256, #7319.
4. **Taskbar interaction cluster.**
   - Disable taskbar-dock-animation, or try `LerpSpeed=60`; issues #3632 and #3593.
   - Then disable taskbar-icon-size (height 72 changes taskbar geometry for dock and autohide), then clock, tray-icon-tweaks and notification-icon-spacing.
5. **Autohide cluster** (keep instant-show `_timing`):
   - Disable taskbar-auto-hide-when-maximized first; it is the second hand on the same `TrayUI` state machine.
   - Then try instant-show with `animationType` set to a fade-only mode vs `slideFade`.
   - Never enable taskbar-auto-hide-speed together with instant-show: both hook `TrayUI::SlideWindow`.
6. **Explorer cluster.**
   - file-explorer-content-animation `fade=0`, then disable it.
   - gpu-accelerated-explorer-view: `smoothScrolling=0`, then disable it; it is the newest mod with the most open issues.
   - smooth-scroll-win32: `smoothOnly`/disable. Check for double smoothing with GPU view.
   - change-more-fonts last; it uses global GDI/DirectWrite hooks.
7. **Only after 2-6: A/B the edited builds against the official DLLs** to confirm the edits are a net win.
   - Preferred, without hand-editing the registry: fork the edited source into a `local@` mod (section 6) so official and fork can be toggled independently.
   - For windows-animations, also A/B `gpu_acceleration=0` vs 1 (W1), and a lighter effect vs `ink_splash`/`perlin`.

**Recommended settings while testing**
- Slick: `SlidingAnimation=0`.
- Dock: `LerpSpeed=60`.
- Explorer content animation: `fade=0`.
- GPU explorer view: enable smooth scrolling in only one mod.
- Instant-show: keep `frameRate=120`, but prefer a fade mode until T1/T2 are patched.
- Windows animations: try `gpu_acceleration=0` for minimize/restore. The `_drr` CPU path is the one that is clock-paced.

### Gaps
- The exact semantics of Windhawk 1.7.3 Safe Mode (whether it unloads all mods or only blocks new loads) were not verified in docs this session. Behaviour should be confirmed in the UI.

## 6. Keeping the customised setup safe across Windhawk app updates and mod updates

### Takeaway
- **The current setup is fragile.** The edited mods keep their official IDs (`windows-animations`, `taskbar-autohide-instant-show`), so Windhawk treats them as unmodified repository mods.
- **What an update does.** As soon as upstream publishes a different `@version`, the UI offers "Update". Taking it replaces ModsSource and points `LibraryFileName` at a new official DLL, which is downloaded pre-compiled because `AlwaysCompileModsLocally=0`. The edits are lost. dynamic-island already shows this pattern: the source equals upstream and an orphaned `_weatherfix.dll` remains.
- **Updates are not automatic in 1.7.3.** There is only a global "Check for updates" switch and no per-mod pin. Per-mod update suppression and built-in backup/restore exist only in the Windhawk 2.0 alphas.
- **The robust approach is a `local@` fork.** Use Fork or a changed `@id`: local mods are excluded from update checks. Then back up `HKLM\SOFTWARE\Windhawk` plus `%ProgramData%\Windhawk` (ModsSource, Engine\Mods, Engine\ModsWritable, EditorWorkspace).

### Cited Findings
**How 1.7.3 decides on updates (installed UI code, local)**
- `updateAvailable = checkForUpdates && latestVersion && latestVersion !== installedVersion` — a pure version-string comparison against `latestVersion` in `userprofile.json`.
- Mods whose ID starts with `local@` are skipped (`!s.startsWith("local@") && e.updateModDetails(...)`) and are not written to the user profile on enable or delete.
- Update installs the repository source: `updateMod: (e,t)=>L({modId, modSource:e, disabled:t},{updating:!0})`.

See [extension.js](file:///C:/Program%20Files/Windhawk/UI/resources/app/extensions/windhawk/dist/extension.js) and the [webview bundle](file:///C:/Program%20Files/Windhawk/UI/resources/app/extensions/windhawk/webview).

**Settings and UI strings in 1.7.3**
- App settings in 1.7.3: `disableUpdateCheck` (storage `DisableUpdateCheck`; toggling it also enables or disables the scheduled task `WindhawkUpdateTask`), `alwaysCompileModsLocally`, `safeMode`, `hideTrayIcon` and others — [extension.js](file:///C:/Program%20Files/Windhawk/UI/resources/app/extensions/windhawk/dist/extension.js).
- UI strings in 1.7.3:
  - "Check for updates"
  - "Always compile mods locally" — "By default, Windhawk downloads pre-compiled mod binaries from the Windhawk server when available"
  - "Mod was edited locally" (tooltip shown only for `local@` mods)
  - "Fork"

  See [en translation.json](file:///C:/Program%20Files/Windhawk/UI/resources/app/extensions/windhawk/webview/locales/en/translation.json).
- No export/import code exists in the 1.7.3 bundle (0 matches for `exportUserData`/`importUserData`); no mod auto-update setting was found.

**Fork and local mods**
- Fork creates `local@<id>-fork` (then `-fork2`, ...) and appends " - Fork" to the name.
- The editor compiles edited mods as `local@<id>` and refuses a source `@id` that already exists as a local mod ("Mod id specified in the source code already exists").
- The 2.0 source confirms the prefix: `const LOCAL_MOD_PREFIX = 'local@'` — [localModId.ts](https://github.com/ramensoftware/windhawk/blob/main/src/windhawk-frontend/apps/windhawk-frontend/src/app/utils/localModId.ts).

**Windhawk 2.0 alphas (pre-release; the latest is 2.0.0-alpha.8, 2026-10-25)**
- alpha.2: "Backup & restore … You can now easily back up your Windhawk mods and settings, and restore them later", plus CLI `data export`, `data inspect`, `data import`.
- alpha.4: "Per-mod update suppression. An available update for a mod can be dismissed … either for a specific mod version or for all versions until it's re-enabled manually."
- alpha.8: engine settings live in `HKLM\SOFTWARE\Windhawk\Engine\Settings`, or `AppData\Engine\settings.ini` in portable mode.

See [releases](https://github.com/ramensoftware/windhawk/releases). Update offers in 2.0 still compare repository vs installed version, with a stored suppression — [updateOffer.ts](https://github.com/ramensoftware/windhawk/blob/main/src/windhawk-frontend/apps/windhawk-frontend/src/app/panel/shared/updateOffer.ts). The latest stable is v1.7.3 (2025-12-08) — [releases](https://github.com/ramensoftware/windhawk/releases).

**Storage layout on this machine (local)**
- `C:\Program Files\Windhawk\windhawk.ini`: `Portable=0`, `CompilerPath=Compiler`, `EnginePath=Engine\1.7.3`, `UIPath=UI`, `AppDataPath=%ProgramData%\Windhawk`, `RegistryKey=HKLM\SOFTWARE\Windhawk`.
- `%ProgramData%\Windhawk` contains:
  - `ModsSource\<id>.wh.cpp`
  - `Engine\Mods\32|64\<id>_<version>_<suffix>.dll` — official builds use a random numeric suffix; the user's builds use `_drr`, `_timing`, `_zorder`, `_weatherfix`
  - `Engine\ModsWritable` — mod-written data
  - `Engine\Symbols` — symbol cache, re-downloadable
  - `EditorWorkspace` — editor drafts and local mods
  - `UIData` — UI profile
  - `userprofile.json` — installed and latest versions plus an install ID, used for update checks
- Registry:
  - `HKLM\SOFTWARE\Windhawk\Settings`: `Language`, `LoggingVerbosity`, `HideTrayIcon`, `AlwaysCompileModsLocally`, `DontAutoShowToolkit`, `DisableToolkitHotkey`, `ModTasksDialogDelay`, `SafeMode`. `DisableUpdateCheck` is absent, so update checks run.
  - `HKLM\SOFTWARE\Windhawk\Engine\Settings`: `LoggingVerbosity`, `Include`, `Exclude`, `ThreadAttachExempt`, `InjectIntoCriticalProcesses`, `InjectIntoIncompatiblePrograms`, `InjectIntoGames`.
  - `HKLM\SOFTWARE\Windhawk\Engine\Mods\<id>` (example `windows-animations`):
    - `LibraryFileName` REG_SZ (`windows-animations_1.3.7_drr.dll`)
    - `Disabled` REG_DWORD
    - `Include`/`Exclude` REG_SZ, `|`-separated
    - `Architecture` REG_SZ
    - `Version` REG_SZ
    - `SettingsChangeTime` REG_DWORD
  - `...\<id>\Settings`: one value per setting (`section.key`, arrays as `key[0]`), integers and booleans as REG_DWORD, strings as REG_SZ.
  - `HKLM\SOFTWARE\Windhawk\Engine\ModsWritable` also exists.

**Manual backup and restore (community-documented for 1.x)**
- Copy `%ProgramData%\Windhawk\Engine\Mods` and `ModsSource`, and `reg export HKLM\SOFTWARE\Windhawk`. To restore, copy the folders back and import the .reg — [Discussion #155](https://github.com/ramensoftware/windhawk/discussions/155).
- A restore after reinstall worked as: exit Windhawk → import .reg → copy the folder contents back → all mods back with the same settings. The uninstaller's "Remove the program's settings" checkbox is unchecked by default, so a reinstall keeps mods — [techonramen](https://techonramen.com/uninstall-windhawk/).
- Community tools:
  - a script that stops the Windhawk service first and skips the registry for portable installs — [Windhawk-Services-Backup-Utility](https://github.com/scorpion421/Windhawk-Services-Backup-Utility)
  - [boredwz gist](https://gist.github.com/boredwz/5c8099ed46eda614257188c6efcbd6db)
  - [Windhawk-Backup-Manager](https://github.com/osmanonurkoc/Windhawk-Backup-Manager)
  - a proposed backup mod — [PR #7606](https://github.com/ramensoftware/windhawk-mods/pull/7606)

### Inferences
**(1) Locally edited, official-ID mods on update**
- Windhawk 1.7.3 has no concept of "official ID but locally modified".
  - No warning appears while upstream stays at 1.3.7 / 2.2.
  - Once upstream ships 1.3.8 / 2.3, the mod shows "Update available".
  - Clicking Update overwrites `ModsSource\<id>.wh.cpp` with the repository source and installs the official binary under a new numeric `LibraryFileName`.
  - The `_drr`/`_timing` DLL files may stay on disk unused. Whether Windhawk deletes them was not verified.
- Updates are user-initiated per mod in 1.7.3; no auto-update setting was found. The only global switch is "Check for updates" (`DisableUpdateCheck=1`). It hides all update offers and disables `WindhawkUpdateTask`, which also silences app-update notices.
- Clicking "Compile" on these mods inside Windhawk would compile the current ModsSource. That is fine today because it contains the edits, but the result gets a new random-suffix DLL name.

**(2) Recommended personal-fork workflow**
1. Open the edited source in the Windhawk editor, or use **Fork** on the installed mod. Set a distinct `@id` (e.g. `windows-animations-drr`) and name. `@version` can stay as the upstream base for traceability (e.g. `1.3.7-drr`).
2. Compile. It is stored as `local@windows-animations-drr`, shown with the "edited locally" tooltip, and never offered updates.
3. Copy the settings from the official mod (the settings key is per ID; a fork starts with defaults). Then disable the official mod, but keep it installed so update notices still tell you when upstream changes.
4. Keep the edits as patch files against the exact upstream commit (b54d0b4 / 8346ae1) in a personal git repo. When upstream updates, re-apply the patch to the new source and re-fork.
5. On 2.0, per-mod update suppression is an extra safety net for official-ID mods.

**(3) What to back up for a full restore**
- Registry: the whole of `HKLM\SOFTWARE\Windhawk` (app settings, engine settings, per-mod state and settings, ModsWritable).
- `%ProgramData%\Windhawk\ModsSource` and `Engine\Mods\32` + `\64` (the DLLs that `LibraryFileName` points at).
- `Engine\ModsWritable`.
- `EditorWorkspace` (local mods and drafts).
- Optionally `windhawk.ini`.
- `Engine\Symbols` and `userprofile.json` are regenerable.
- Built-in export/import exists only in 2.0 (UI and CLI `data export`/`import`). 1.7.3 has none. Portable mode keeps everything under one folder (`Portable=1` in `windhawk.ini`).

**(4) Restore gotchas**
- Exit Windhawk first (tray → Exit) so the engine unloads and DLLs are not locked.
- Import the .reg elevated (HKLM).
- Restore the DLLs exactly. Each mod's `LibraryFileName` must match a file in `Engine\Mods\64` (and `\32` if `Architecture` includes x86). Otherwise the mod won't load and the UI may offer a recompile, which would produce a fresh random suffix.
- Restoring onto a different Windhawk version can make Windhawk prefer re-downloading or recompiling mods. For edited official-ID mods that means re-compiling from the edited ModsSource (OK if the source is backed up), or picking up the official binary.
- Forks avoid these pitfalls because their source lives in ModsSource and EditorWorkspace and is never replaced from the repository.

### Gaps
- Not verified:
  - whether a 1.7.3 mod update deletes the old DLL files;
  - whether Windhawk recompiles or re-downloads mods automatically after an app (engine) upgrade, e.g. 1.7.3 → 2.0;
  - whether 2.0's backup includes compiled DLLs of locally modified official-ID mods, or only sources and settings. Only release notes and part of the UI source were read.
- Not documented in the sources read: how Windhawk treats a hand-edited `LibraryFileName` pointing at a non-numeric DLL name. It works today (the engine loads `_drr`/`_timing`), but it is unsupported.
