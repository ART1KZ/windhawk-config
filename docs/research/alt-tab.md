# Alt+Tab responsiveness and smoothness on this machine

Complaint: "задержка от Alt+Tab, хочу более реактивно и плавно" (Alt+Tab feels delayed; the user wants it more responsive and smoother).
Scope: read-only inspection of the local fork source, the installed Windhawk mod sources and registry settings, plus web and GitHub research. Nothing on the machine was changed. Date: 2026-11-24.

Machine state read on 2026-11-24:
- Windows 11 Pro 26H2, build 26300.9974. AMD Radeon 880M; WMI `CurrentRefreshRate` = 60, so Dynamic Refresh Rate (DRR) or 60 Hz was active at that moment.
- `local@windows-animations-drr` is enabled. Upstream `windows-animations` is disabled.
- `window_switch.switch_animation=1` and `window_switch.duration_ms=167` (0xA7). `diagnostics.performance_telemetry=0`.
- Windows "Animation effects" is on (`SPI_GETCLIENTAREAANIMATION=1`), and so are UI effects and MinAnimate. Transparency is on.
- `MultiTaskingAltTabFilter` is not set, so Windows uses its default of 3 recent Edge tabs. `AltTabSettings` is not set.
- `windows-11-taskbar-styler` uses theme `WindowGlass_variant_FullLength` with 2 custom styles, neither aimed at Alt+Tab.
- The start-menu and notification-center stylers use `WindowGlass`. Translucent Windows is disabled.

## Ranked recommendation

1. **A/B test first: turn off "Animate window switching" in the fork** (`window_switch.switch_animation=0`).
   - Effect: the chosen window shows on the first composed frame after Alt is released. This removes roughly 100–120 ms of perceived delay (estimated below).
   - If the delay disappears, the cause is (c), the mod's switch animation.
   - If it doesn't, the cause is (a) the switcher being slow to appear or (b) the switcher's own animation; continue with steps 3–4.
   - Revert: check the box again.
2. **If you like the effect, keep it but make it shorter: `duration_ms` 100–120** (the allowed range is 50–1000).
   - Effect: the window reaches 90 % opacity after about 54–64 ms instead of about 90 ms.
   - Revert: set 167 again.
3. **Use fixed 120 Hz instead of Dynamic while on AC power.**
   - Under DRR the compositor runs at the base 60 Hz unless an app asks for a boost (Microsoft documents boosts only for inking and touch panning).
   - So the native XAML switcher and its fade most likely run at 60 Hz. The fork boosts only its own animation, and only after the ghost window is already on screen.
   - Revert: turn Dynamic back on. Cost: battery life.
4. **Check the taskbar styler's effect on the switcher.**
   - `WindowGlass_variant_FullLength` restyles the Alt+Tab list with a live `WindhawkBlur` backdrop.
   - The styler also attaches XAML diagnostics to every `XamlExplorerHostIslandWindow`, and the Alt+Tab host is one of them.
   - A/B: disable the styler for a moment and restart Explorer. If the switcher then appears faster or smoother, override the `SwitchItemList` background in a custom style (details in Q5).
5. **Optional: set "Show tabs from apps" to "Don't show tabs"** (`MultiTaskingAltTabFilter=3`) if Edge is used. It gives the switcher fewer items to build. No benchmark proves a speedup. Revert: delete the value, or choose "3 most recent tabs" in Settings.
6. **Cheap code changes to the fork, if the animation is kept** (details in Q1):
   - start the fade at about 45 % opacity with a 0.97 start scale;
   - request the DRR boost and the refresh query before the ghost window is set up;
   - shorten or skip the animation for quick taps;
   - optionally boost the compositor clock for the whole Alt+Tab session in Explorer.
7. **Not recommended**:
   - `AltTabSettings=1`: ignored since 24H2, and a leftover value is reported to break Alt+Tab.
   - Turning off Animation effects globally: useful only as a diagnostic.
   - Replacement switchers: see Q3 and Q4.

## Q1. What windows-animations(-drr) does on Alt+Tab

### Takeaway
Polling and the session window add **no** latency. They only help decide whether a foreground change came from Alt+Tab. The delay comes from the animation design: the target is cloaked as soon as it becomes foreground, and it only reappears as a fade from **opacity 0** and scale 0.94, over 167 ms with a cubic ease-out. Before that, a ghost window is set up and the code waits for one DWM frame. The DRR fork adds a compositor-clock setup step, which can include `QueryDisplayConfig`.

### Flow, with code (fork file `mods/windows-animations-drr/windows-animations-drr.wh.cpp`)

**1. The Explorer tracker** (`ExplorerForegroundProc`, lines 5030–5076) uses an out-of-context `EVENT_SYSTEM_FOREGROUND` hook. When the foreground changes while Alt is down, it starts a session:
```cpp
const bool altDown = (GetAsyncKeyState(VK_MENU) & 0x8000) != 0;   // 5041
...
BeginAltTabSession(source);  StartAltTabSessionPoll();             // 5071-5072
```

**2. The poll thread** (lines 5019–5029) only keeps the session timestamp fresh while Alt is held:
```cpp
TouchAltTabSession();
if (!(GetAsyncKeyState(VK_MENU) & 0x8000)) break;
Sleep(AnimConstants::AltTabPollMs);   // 16 ms
```
Nothing waits on this thread. The constants `AltTabPollMs = 16` and `AltTabSessionMs = 500` (lines 531–532) only bound validity:
```cpp
if (!stamp || (LONG)(GetTickCount() - (DWORD)stamp) > AnimConstants::AltTabSessionMs) return false; // 1536
```
The 500 ms is an acceptance window, not a delay.

**3. In the target's own process**, `ForegroundEventProc` (lines 5273–5324, hooked out-of-context per process at 5410–5412) accepts the switch. It then cloaks the target immediately and starts a worker thread:
```cpp
SetPropW(hWnd, kPropSwitchAnimationActive, reinterpret_cast<HANDLE>(1));
SetWindowCloak(hWnd, TRUE);                                        // 5302-5303
... StartWorkerThread(SwitchingAnimThread, data)                    // 5314
```

**4. `SwitchingAnimThread`** (lines 5138–5272) does the following in order:
- Computes `needsFullExplorerRepair` (Explorer windows only: child-window lookups and backdrop queries).
- Calls `CreateWindowExW` for a topmost layered ghost window.
- Calls `DwmRegisterThumbnail` to the cloaked target and sets thumbnail opacity 0.
- Calls `ShowWindow` and then `FlushDwmOrYield()`, which waits for the next composition (`DwmFlush`).
- Only then constructs `ScopedAnimationCompositorClock` (line 5221). On a cache miss this calls `GetDynamicRefreshCeiling` → `QueryDisplayConfig`, and it can also call `DCompositionBoostCompositorClock(TRUE)`. The refresh-rate cache is per process with a 2 s TTL (`kRefreshCacheTtlMs = 2000`, line 1278). The animation runs in the *target* process, so most switches miss the cache.
- Starts the clock (`qpcStart`) and runs the loop:
  ```cpp
  float ease = 1.0f - powf(1.0f - progress, 3.0f);            // 5241
  float currentScale = startScale + (1.0f - startScale) * ease; // SwitchStartScale = 0.94f (510)
  props.opacity = (BYTE)(255.0f * ease);                        // 5252
  ```
  The first loop iteration has elapsed ≈ 0, so opacity is about 0. The first visibly non-zero frame comes one compositor tick later.
- Uncloaks the target, calls `DwmFlush`, unregisters the thumbnail and destroys the ghost (lines 5263–5270).

**5.** The settings are read at lines 2812–2813. The duration is clamped to 50–1000 ms.

### Estimated timeline after Alt release
These figures are reasoning, not measurement.
- From acceptance to the first non-zero frame:
  - out-of-context event delivery: below a millisecond to a few ms;
  - thread and ghost setup: about 1 ms;
  - `DwmFlush`: up to one frame (8.3 ms at 120 Hz, 16.7 ms at 60 Hz);
  - compositor-clock setup: `QueryDisplayConfig` on a cache miss, a few ms, not measured;
  - one more tick.
  - Total: roughly 15–45 ms during which the old window is still visible, because the target is cloaked.
- Cubic ease-out over T = 167 ms reaches 50 % opacity at about 34 ms and 90 % at about 90 ms. T = 120 reaches 90 % at about 64 ms, and T = 100 at about 54 ms.
- So with the current settings the new window looks "there" about 105–135 ms after release. With the animation off it appears on the next frame.
- The out-of-context hook also leaves a small chance of a one-frame flash of the target before it is cloaked: the window is raised, then cloaked, then fades in. That would read as a stutter.

### What `switch_animation=0` changes
`g_switchAnimation` gates everything:
- `ForegroundEventProc` returns at once (line 5277);
- the Explorer tracker returns early (lines 5036–5039);
- `StartAltTabSessionPoll` does nothing (line 4996).

Result: no cloak, no ghost window, no poll thread. Windows activates the target natively. The minimize, restore, launch and close effects are not affected.

### Other settings
The window switch exposes only `switch_animation` and `duration_ms` (lines 272–282). The easing, the start scale of 0.94 and the start opacity of 0 are hard-coded.

To measure, set `diagnostics.performance_telemetry=1` for a while:
- `Switch animation start ... event_delay_ms` measures from the foreground event to the cloak;
- `Switch first frame ready ... startup_ms` measures from the cloak to the ghost being on screen. It does not include the compositor-clock setup that follows.

### Cheap code-level improvements for the fork, in order of value per effort
1. **Start visible.** Add `SwitchStartOpacity ≈ 0.4–0.5` and use `SwitchStartScale = 0.97f`. Then:
   - the opacity becomes `255 * (start + (1 - start) * ease)`;
   - `initialProps.opacity` uses the same start value.

   The first composed frame already shows the target, so it feels immediate, and the remaining motion stays smooth. This is the single biggest perceived-latency win if the effect is kept.
2. **Move `ScopedAnimationCompositorClock compositorClock(hWnd);` to the top of `SwitchingAnimThread`**, before `CreateWindowExW`. The DRR boost then ramps up, and the `QueryDisplayConfig` cache miss happens, *while* the ghost is set up and during the `DwmFlush` wait, instead of afterwards. The destructor timing does not change. A longer per-process refresh cache, invalidated on `WM_DISPLAYCHANGE`, would remove most of that query cost too.
3. **Shorten the animation for quick taps.** `ConsumeAltTabIntent` already reads `altTabStartTick`; return it. In `ForegroundEventProc`, if `dwmsEventTime - startTick` is under about 200 ms (the switcher was barely shown), skip the animation or cap it at about 80 ms. Fast toggling between two windows then becomes instant, while deliberate selections still animate.
4. **Compute `needsFullExplorerRepair` after the loop**, just before `RestoreSwitchTargetAfterUncloak`, instead of before ghost creation. This applies to Explorer windows only. The cost moves to a point where the thumbnail is already fully opaque.
5. **(DRR only) Boost the compositor clock for the whole Alt+Tab session in Explorer.**
   - Call `DCompositionBoostCompositorClock(TRUE)` in `BeginAltTabSession`, on the Explorer tracker path.
   - Release it with `RefreshBoost::ReleaseLater` when `AltTabSessionPollThread` exits.
   - The native switcher's appearance and selection animations, and the following switch animation, then run at 120 Hz with no ramp-up. This takes more care with boost pairing. It is expected to work because boosts are system-wide compositor requests, but that is not verified.

## Q2. Windows 11's own Alt+Tab

- **Show delay.** The native Windows 11 switcher has no deliberate show delay and no registry value for one was found.
  - The "Alt+Tab window delayer" mod exists because the native switcher "flickers" during fast switching. It hooks `XamlAltTabViewHost::ViewLoaded/DisplayAltTab` and `CAltTabViewHost::Show` in `twinui.pcshell.dll` and adds a 150 ms delay — [mod source](https://github.com/ramensoftware/windhawk-mods/blob/main/mods/alt-tab-delayer.wh.cpp).
  - The PowerToys request #493 describes the overview "flickering a short moment" however fast you switch — [PowerToys #493](https://github.com/microsoft/PowerToys/issues/493).
  - So any delay before the switcher shows is XAML view creation and render time in Explorer, not a timer.
- **The switcher's own animation.** The switcher is XAML in Explorer (`XamlExplorerHostIslandWindow`). Its fades are composition animations, so they follow the compositor rate: 60 Hz under DRR unless something boosts it — [Compositor clock, Microsoft Learn](https://learn.microsoft.com/en-us/windows/win32/directcomp/compositor-clock/compositor-clock). Microsoft does not document whether the switcher itself boosts.
- **"Show tabs from apps".**
  - Values of `MultiTaskingAltTabFilter`: 0 = 20 recent tabs, 1 = 5, 2 = 3 (default), 3 = don't show tabs — [ElevenForum tutorial](https://www.elevenforum.com/t/change-number-of-tabs-from-apps-to-show-when-snapping-or-alt-tab-in-windows-11.3836/), [Winaero](https://winaero.com/how-to-disable-microsoft-edge-tabs-in-alttab-on-windows-11/).
  - Fewer items means fewer thumbnails to build. No measurements were found; one guide only asserts "predictable, instant switching" without data.
  - In 2022 Microsoft fixed "an issue that was impacting the performance when using ALT + Tab" in the same build that added Edge tabs — [Build 22563 notes](https://blogs.windows.com/windows-insider/2022/02/24/announcing-windows-11-insider-preview-build-22563/).
- **Animation effects** (Settings → Accessibility → Visual effects). This is a global switch for shell and XAML animations, so it would make the switcher pop in without fades. windows-animations does **not** check `SPI_GETCLIENTAREAANIMATION`/`SPI_GETANIMATION`: no references in the source, so its effects would keep playing. Use it only as a diagnostic.
- **Classic switcher (`AltTabSettings=1`).**
  - Ignored since 24H2. Microsoft Q&A says the legacy keys "are no longer honored", and a leftover value is linked to the switcher not appearing at all — [MS Q&A](https://learn.microsoft.com/en-ca/answers/questions/5768886/windows-11-24h2-has-destroyed-alt-tab-and-alt-esc), [MS Q&A 2](https://learn.microsoft.com/en-us/answers/questions/2191233/alt-tab-loses-window-focus-but-the-window-switcher), [WindowsForum test](https://windowsforum.com/news/say-goodbye-to-classic-alt-tab-in-windows-11-24h2-no-more-registry-hacks.348668/).
  - Nothing says it works on 26H2.
  - The Windhawk "Legacy Alt+Tab dialog" mod confirms: "On Windows 11 version 24H2 and later ... the windows are switched instantly on Alt+Tab pressing, without any dialog appearing" — [mod source](https://github.com/ramensoftware/windhawk-mods/blob/main/mods/legacy-alt-tab.wh.cpp).
- **24H2+ reports.** Generic Alt+Tab lag and black-screen reports exist for 24H2, mostly with games or ExplorerPatcher, and were partly fixed by later cumulative updates — [TechRadar](https://www.techradar.com/computing/windows/alt-tab-trouble-windows-11s-24h2-update-turns-time-saving-shortcut-into-ten-second-headache), [EP #3765](https://github.com/valinet/ExplorerPatcher/issues/3765). None is specific to build 26300.

## Q3. Windhawk Alt+Tab mods

The list comes from the `mods/` tree of ramensoftware/windhawk-mods on 2026-11-24.

| Mod (id, version, last change) | What it does | Helps latency or smoothness? |
| --- | --- | --- |
| `alt-tab-delayer` 1.2.0 (2025-05) | Delays showing the native switcher (default 150 ms) | Hides the flash on quick taps; adds delay when Alt is held |
| `alt-tab-per-monitor` 1.2.1 | Shows only windows on the cursor's monitor | No |
| `alt-tab-hide-ghost-windows` 1.0 | Hides tiny or untitled windows | Marginal (fewer items) |
| `alt-tab-mouse-focus` 1.1 | Moves the cursor to the focused window | No |
| `simple-window-switcher` 2.1 (2026-08) | Lightweight Win32 replacement with DWM thumbnails; `showDelay` default 0 | Possibly faster to appear (plain Win32, no XAML), but **does not** contain the `WindhawkSWS.SelectionProtocolV1` protocol |
| SWS → **WindowSwitcher++ 3.0** (PR [#5396](https://github.com/ramensoftware/windhawk-mods/pull/5396), open, updated 2026-11-23) | Adds animations, touchpad, Mica | **Has** the selection protocol that windows-animations listens for (readme lines 80–85); not yet published |
| `overhaulded-alt-tab` 1.3.2 (2026-11-16) | Direct2D replacement | Unknown; open issues about duplicated windows |
| `alt-tab-flip-3d` 1.8.0 (2026-11-20) | Flip 3D / Cover Flow switchers | A heavier visual style, not faster |
| `radial-window-switcher` 1.0.0, `win-7-8-alt-tab-recreation` 1.1.0, `win7-alttab-loader`, `classic-window-switcher` 1.3, `legacy-alt-tab` 1.0.2, `windows-10-alt-tab-restorer` 1.0.0 | Restyles or restores older switchers | Not aimed at latency |

Notes on the table:
- `windows-10-alt-tab-restorer` uses ExplorerPatcher's approach and conflicts with `legacy-alt-tab`.
- Only one Alt+Tab replacement may be active at a time; the Flip 3D readme says so explicitly.
- Interaction with windows-animations: the Explorer tracker only detects "foreground changed while Alt is held". A replacement switcher that takes foreground would probably still trigger it. The exact selection signal exists only for SWS builds that carry the protocol.
- None of the published mods targets switch latency itself, and no installed mod other than the fork and the taskbar styler touches Alt+Tab.
- `taskbar-auto-hide-when-maximized` only ignores the Alt+Tab window, at lines 506–507.

## Q4. Third-party switchers
- **Alt-Tab Terminator 6.8** (NTWind). The basic version is free, a 2–3 MB installer, Windows 7–11, with search and previews; PRO costs $19.95 — [NTWind](https://www.ntwind.com/software/alttabter.html), [BitsDuJour](https://www.bitsdujour.com/software/alt-tab-terminator).
  - It is a different UX, a list with a preview pane.
  - It does not fix the windows-animations delay.
  - It adds another always-running process with a keyboard hook.
  - Worth it only if the native switcher itself turns out to be slow to appear.
- Switcheroo and similar launchers are search-first tools and not better for plain Alt+Tab.
- Not recommended as a first step.

## Q5. Stylers and DRR as stutter sources
- **Taskbar styler and Alt+Tab.**
  - The current theme `WindowGlass_variant_FullLength` styles the switcher (styler source lines 3999–4007):
    ```
    ...Switcher.AltTab > Grid#ModalRootGrid > Border#BackgroundElement            -> Background=Transparent, CornerRadius
    ...Switcher.AltTab > ... > Border#BackgroundElement > ...Switcher.SwitchItemList -> Background:=$Background
    ```
  - `$Background` resolves to `$Glass`, which is `<WindhawkBlur BlurAmount="5" ... TintOpacity="0.7"/>` (lines 4080 and 4083).
  - `WindhawkBlur` is a live `CreateBackdropBrush` + Gaussian blur effect (lines 14648, 14756). It replaces the native acrylic: the cost is probably similar, but it is a custom effect chain that is re-evaluated every frame.
  - The styler also hooks `CreateWindowExW` and initializes XAML diagnostics for every `XamlExplorerHostIslandWindow` (lines 21968–21975). Every element the switcher creates goes through the styler's visual-tree watcher.
  - No public issue reports Alt+Tab lag from WindowGlass specifically. Related reports:
    - [#2493 "Win + tab = sluggish animation"](https://github.com/ramensoftware/windhawk-mods/issues/2493): removing the styler fixed it, and m417z pointed to improvements in v1.9.
    - [#1504](https://github.com/ramensoftware/windhawk-mods/issues/1504): Task View memory leak, delay grows over time.
    - Alt+Tab hit-test offsets with `WindhawkBlur`: [#5443](https://github.com/ramensoftware/windhawk-mods/issues/5443), [#3921](https://github.com/ramensoftware/windhawk-mods/issues/3921).
  - Fix path if the A/B test implicates it: add a custom `controlStyles` entry for the `SwitchItemList` target with a plain brush. Theme rules are added first and custom ones after (lines 21633–21661); that the later rule wins for the same property is not verified.
- **Start-menu and notification-center stylers** run in other processes (StartMenuExperienceHost/SearchHost and ShellExperienceHost/ShellHost) and do not touch the Alt+Tab host.
- **DRR**:
  - The switcher's composition animations most likely run at 60 Hz under DRR.
  - The fork's switch animation boosts to 120 Hz, but only after the ghost window is set up, so its first frames can still be at 60 Hz.
  - Fixed 120 Hz on AC removes both problems. Option 5 in Q1 would remove them under DRR too.
  - No public report ties DRR to Alt+Tab stutter. This is inferred from Microsoft's compositor-clock documentation.

## Open points, not verified on this machine
- Which phase the user actually perceives as the delay: (a), (b) or (c). Step 1 of the ranking separates (c) from the others.
- Real `event_delay_ms`/`startup_ms` values. Enable telemetry for about 20 switches to get them.
- Whether `DCompositionBoostCompositorClock` from Explorer speeds up the native switcher's XAML animations.
- Whether a custom styler rule overrides the theme's `SwitchItemList` background.
