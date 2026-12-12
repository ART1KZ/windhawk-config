// ==WindhawkMod==
// @id              taskbar-autohide-instant-show-timing
// @name            Taskbar Auto-Hide Instant Show (fork)
// @description     Removes the delay before the taskbar appears with custom animation types (none, slide, elastic, bounce, fade, slide+fade, overshoot)
// @version         2.2-fork.5
// @author          Bo0ii
// @github          https://github.com/Bo0ii
// @homepage        https://github.com/Bo0ii/windhawk-mods
// @include         explorer.exe
// @architecture    x86-64
// @compilerOptions -lversion -ldwmapi -lcomctl32
// ==/WindhawkMod==

// ==WindhawkModReadme==
/*
# Taskbar Auto-Hide Instant Show

Removes the built-in delay before the auto-hidden taskbar starts appearing.
The animation triggers instantly when your mouse touches the screen edge.

## Animation Types

### No animation
Taskbar snaps to final position instantly — no slide, no fade.

### Slide (default)
Default Windows slide, but sped up. Control speed with the speedup settings.

### Elastic (spring overshoot)
The taskbar overshoots its target and oscillates like a spring.

![Elastic](https://raw.githubusercontent.com/Bo0ii/windhawk-mods/main/taskbar-autohide-instant-show/elastic.gif)

### Bounce
The taskbar bounces at its final position.

### Fade (opacity)
The taskbar fades in/out in place.

![Fade](https://raw.githubusercontent.com/Bo0ii/windhawk-mods/main/taskbar-autohide-instant-show/Fade.gif)

### Slide + Fade (silky smooth)
Combines sliding with a fade effect using a quintic ease — the silkiest feel.

![Slide + Fade](https://raw.githubusercontent.com/Bo0ii/windhawk-mods/main/taskbar-autohide-instant-show/fade-slide.gif)

### Overshoot
Subtle spring past the target, then settles back.

## Settings

For **Slide** mode, use *Show/Hide speedup (%)* to control speed.
For all other modes, use *Show/Hide duration (ms)* to control timing.
*Frame rate* applies to all animation types.
*/
// ==/WindhawkModReadme==

// ==WindhawkModSettings==
/*
- animationType: slide
  $name: Animation type
  $description: How the taskbar appears and disappears
  $options:
    - none: No animation (instant)
    - slide: Slide (default with speedup)
    - elastic: Elastic (spring overshoot)
    - bounce: Bounce
    - fade: Fade (opacity)
    - slideFade: Slide + Fade (silky smooth)
    - overshoot: Overshoot (subtle spring)
- showSpeedup: 400
  $name: Show speedup % (Slide mode only)
  $description: >-
    How fast the show slide animation plays. 100 = normal Windows speed,
    200 = 2x faster, 400 = 4x faster. Only used for Slide animation type.
- hideSpeedup: 400
  $name: Hide speedup % (Slide mode only)
  $description: >-
    How fast the hide slide animation plays. 100 = normal Windows speed,
    200 = 2x faster, 400 = 4x faster. Only used for Slide animation type.
- showDuration: 200
  $name: Show duration in ms (Elastic/Bounce/Fade modes)
  $description: >-
    Duration of the show animation in milliseconds for non-Slide animation
    types. Lower = faster. Try 150-300.
- hideDuration: 200
  $name: Hide duration in ms (Elastic/Bounce/Fade modes)
  $description: >-
    Duration of the hide animation in milliseconds for non-Slide animation
    types. Lower = faster. Try 150-300.
- frameRate: 60
  $name: Animation frame rate
  $description: >-
    Target frame rate for all animations. Higher = smoother.
    60 is good for most displays, 120 for high refresh rate monitors.
- unhideDelay: 1
  $name: Unhide delay in ms
  $description: >-
    Delay before the taskbar starts appearing when you move the mouse to
    the screen edge. Default Windows value is 50. Set to 1 for instant.
- hideDelay: 1
  $name: Hide delay in ms
  $description: >-
    Delay before the taskbar starts hiding after the mouse leaves.
    Default Windows value is 500. Set to 1 for instant.
- oldTaskbarOnWin11: false
  $name: Use old taskbar on Windows 11
  $description: >-
    Enable this if you use ExplorerPatcher or similar to use the old
    Windows 10 taskbar on Windows 11.
- edgeDetection: false
  $name: Edge detection for empty monitors
  $description: >-
    Enable this if the taskbar does not appear when hovering the screen
    edge on a monitor with no visible windows, or when a fullscreen app
    swallows the mouse-edge event. Creates a background thread that polls
    the cursor position.
*/
// ==/WindhawkModSettings==

#include <windhawk_utils.h>

#include <dwmapi.h>
#include <math.h>
#include <psapi.h>
#include <shellapi.h>

#include <algorithm>
#include <atomic>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <vector>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

struct {
    int animationType;
    int showSpeedup;
    int hideSpeedup;
    int showDuration;
    int hideDuration;
    int frameRate;
    int unhideDelay;
    int hideDelay;
    bool oldTaskbarOnWin11;
    bool edgeDetection;
} g_settings;

enum class WinVersion {
    Unsupported,
    Win10,
    Win11,
    Win11_24H2,
};

WinVersion g_winVersion;

std::atomic<bool> g_initialized;
std::atomic<bool> g_explorerPatcherInitialized;

double g_recipCyclesPerSecond;

std::atomic<DWORD> g_slideWindowThreadId;
int g_slideWindowSpeedup;
double g_slideWindowStartTime;
double g_slideWindowLastFrameStartTime;
std::atomic<int> g_animationGeneration{0};

void TimerInitialize() {
    LARGE_INTEGER freq;
    QueryPerformanceFrequency(&freq);
    double cyclesPerSecond = static_cast<double>(freq.QuadPart);
    g_recipCyclesPerSecond = 1.0 / cyclesPerSecond;
}

double TimerGetCycles() {
    LARGE_INTEGER T1;
    QueryPerformanceCounter(&T1);
    return static_cast<double>(T1.QuadPart);
}

double TimerGetSeconds() {
    return TimerGetCycles() * g_recipCyclesPerSecond;
}

double EaseOutElastic(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    double p = 0.3;
    double s = p / 4.0;
    return pow(2.0, -10.0 * t) * sin((t - s) * (2.0 * M_PI) / p) + 1.0;
}

double EaseOutBounce(double t) {
    if (t < 1.0 / 2.75) {
        return 7.5625 * t * t;
    } else if (t < 2.0 / 2.75) {
        t -= 1.5 / 2.75;
        return 7.5625 * t * t + 0.75;
    } else if (t < 2.5 / 2.75) {
        t -= 2.25 / 2.75;
        return 7.5625 * t * t + 0.9375;
    } else {
        t -= 2.625 / 2.75;
        return 7.5625 * t * t + 0.984375;
    }
}

double EaseOutCubic(double t) {
    double t1 = t - 1.0;
    return t1 * t1 * t1 + 1.0;
}

double EaseInCubic(double t) {
    return t * t * t;
}

double EaseOutQuint(double t) {
    double t1 = 1.0 - t;
    return 1.0 - t1 * t1 * t1 * t1 * t1;
}

double EaseInQuint(double t) {
    return t * t * t * t * t;
}

double EaseOutBack(double t) {
    const double c1 = 1.70158;
    const double c3 = c1 + 1.0;
    double t1 = t - 1.0;
    return 1.0 + c3 * t1 * t1 * t1 + c1 * t1 * t1;
}

double EaseInBack(double t) {
    const double c1 = 1.70158;
    const double c3 = c1 + 1.0;
    return c3 * t * t * t - c1 * t * t;
}

using GetTickCount_t = decltype(&GetTickCount);
GetTickCount_t GetTickCount_Original;
DWORD WINAPI GetTickCount_Hook() {
    if (g_slideWindowThreadId != GetCurrentThreadId()) {
        return GetTickCount_Original();
    }

    DWORD ms = (DWORD)((g_slideWindowLastFrameStartTime -
                         g_slideWindowStartTime) *
                            1000.0 * (g_slideWindowSpeedup / 100.0) +
                        0.5);

    Wh_Log(L"> %u", ms);

    return ms;
}

using Sleep_t = decltype(&Sleep);
Sleep_t Sleep_Original;
void WINAPI Sleep_Hook(DWORD dwMilliseconds) {
    if (g_slideWindowThreadId != GetCurrentThreadId()) {
        Sleep_Original(dwMilliseconds);
        return;
    }

    double frameTotalTime = 1000.0 / g_settings.frameRate;

    double frameElapsedTime =
        (TimerGetSeconds() - g_slideWindowLastFrameStartTime) * 1000.0;

    int sleepTime = (int)(frameTotalTime - frameElapsedTime + 0.5);

    Wh_Log(L"> %f - %f = %d", frameTotalTime, frameElapsedTime, sleepTime);

    if (sleepTime > 0) {
        Sleep_Original(sleepTime);
    }

    g_slideWindowLastFrameStartTime = TimerGetSeconds();
}

static int Lerp(int a, int b, double t) {
    return a + (int)((b - a) * t);
}

class ScopedTaskbarRefreshBoost {
public:
    explicit ScopedTaskbarRefreshBoost(bool enabled) {
        if (!enabled) return;
        const HMODULE composition = GetModuleHandleW(L"dcomp.dll");
        if (!composition) return;
        const auto boost = reinterpret_cast<BoostFunction>(
            GetProcAddress(composition, "DCompositionBoostCompositorClock"));
        if (boost && SUCCEEDED(boost(TRUE))) {
            release_ = boost;
        }
    }

    ~ScopedTaskbarRefreshBoost() {
        if (release_) release_(FALSE);
    }

    ScopedTaskbarRefreshBoost(const ScopedTaskbarRefreshBoost&) = delete;
    ScopedTaskbarRefreshBoost& operator=(const ScopedTaskbarRefreshBoost&) = delete;

private:
    using BoostFunction = HRESULT(WINAPI*)(BOOL);
    BoostFunction release_ = nullptr;
};

// Current composition refresh period in seconds (0 if unknown). Follows Fn+R
// 60<->120 switches and the Dynamic Refresh Rate boost.
double GetRefreshPeriodSeconds() {
    DWM_TIMING_INFO info{};
    info.cbSize = sizeof(info);
    LARGE_INTEGER frequency{};
    if (FAILED(DwmGetCompositionTimingInfo(nullptr, &info)) ||
        !info.qpcRefreshPeriod || !QueryPerformanceFrequency(&frequency) ||
        !frequency.QuadPart) {
        return 0.0;
    }
    return static_cast<double>(info.qpcRefreshPeriod) /
           static_cast<double>(frequency.QuadPart);
}

// While Windows reconfigures the display (a monitor plugged in or out, a
// resolution or refresh rate change), DwmFlush blocks for 0.4-2 s per call,
// and the taskbar thread with it. A flush that long means no frame of the
// animation would be visible anyway, so the taskbar snaps to its end position.
constexpr double kCompositionStallSeconds = 0.1;
// A display change repositions the taskbar several times in a row, so slides
// right after a stall snap too, without waiting on DWM again.
constexpr double kCompositionStallCooldownSeconds = 2.0;
std::atomic<double> g_compositionStalledUntil{0.0};

bool IsCompositionStalled() {
    return TimerGetSeconds() < g_compositionStalledUntil.load();
}

// Every monitor with its position, resolution and refresh rate.
std::wstring GetDisplaySignature() {
    std::wstring signature;
    EnumDisplayMonitors(
        nullptr, nullptr,
        [](HMONITOR monitor, HDC, LPRECT, LPARAM param) -> BOOL {
            MONITORINFOEXW monitorInfo{};
            monitorInfo.cbSize = sizeof(monitorInfo);
            if (!GetMonitorInfoW(monitor, &monitorInfo)) {
                return TRUE;
            }
            DEVMODEW mode{};
            mode.dmSize = sizeof(mode);
            EnumDisplaySettingsW(monitorInfo.szDevice, ENUM_CURRENT_SETTINGS,
                                 &mode);
            const RECT& rc = monitorInfo.rcMonitor;
            auto& out = *reinterpret_cast<std::wstring*>(param);
            out += monitorInfo.szDevice;
            for (long value : {static_cast<long>(rc.left), static_cast<long>(rc.top),
                               static_cast<long>(rc.right), static_cast<long>(rc.bottom),
                               static_cast<long>(mode.dmPelsWidth),
                               static_cast<long>(mode.dmPelsHeight),
                               static_cast<long>(mode.dmDisplayFrequency)}) {
                out += L',';
                out += std::to_wstring(value);
            }
            out += L';';
            return TRUE;
        },
        reinterpret_cast<LPARAM>(&signature));
    return signature;
}

std::mutex g_displaySignatureMutex;
std::wstring g_lastDisplaySignature;

// True when the displays changed since the previous slide: Explorer is
// re-laying out the taskbar for a display change (and slides with
// animate=true too), while DWM is still reconfiguring. Starts the same
// cooldown as a stalled flush, so the change is caught before any DwmFlush.
bool DisplayChangedSinceLastSlide() {
    std::wstring signature = GetDisplaySignature();
    std::lock_guard<std::mutex> lock(g_displaySignatureMutex);
    const bool changed = !g_lastDisplaySignature.empty() &&
                         signature != g_lastDisplaySignature;
    g_lastDisplaySignature = std::move(signature);
    if (changed) {
        g_compositionStalledUntil =
            TimerGetSeconds() + kCompositionStallCooldownSeconds;
        Wh_Log(L"Displays changed, the taskbar snaps instead of animating");
    }
    return changed;
}

// DwmFlush that reports a stalled composition: returns false (without
// flushing during the cooldown) so callers stop animating.
bool FlushComposition() {
    if (IsCompositionStalled()) {
        return false;
    }
    const double start = TimerGetSeconds();
    DwmFlush();
    const double now = TimerGetSeconds();
    if (now - start < kCompositionStallSeconds) {
        return true;
    }
    g_compositionStalledUntil = now + kCompositionStallCooldownSeconds;
    Wh_Log(L"Composition stalled for %d ms, the taskbar snaps instead of animating",
           static_cast<int>((now - start) * 1000.0));
    return false;
}

bool AnimationUsesPosition(int animType) {
    return animType == 1 || animType == 2 || animType == 4 || animType == 5;
}

bool AnimationUsesFade(int animType) {
    return animType == 3 || animType == 4;
}

// Prepares the window for a custom animation. Returns the extended style to
// hand to EndCustomAnimation.
// preparedExStyle: the caller has already made the window layered at alpha 0
// and passes the style it had before; the style is not touched again.
// waitForComposition false: the asynchronous animation, whose pump thread
// waits for a composition before the first frame, so this thread does not.
LONG_PTR BeginCustomAnimation(HWND hWnd,
                              const RECT* endRect,
                              bool show,
                              int animType,
                              const LONG_PTR* preparedExStyle = nullptr,
                              bool waitForComposition = true) {
    const bool usePosition = AnimationUsesPosition(animType);
    const bool useFade = AnimationUsesFade(animType);

    LONG_PTR originalExStyle = 0;
    if (useFade && preparedExStyle) {
        originalExStyle = *preparedExStyle;
    } else if (useFade) {
        originalExStyle = GetWindowLongPtr(hWnd, GWL_EXSTYLE);
        if (!(originalExStyle & WS_EX_LAYERED)) {
            SetWindowLongPtr(hWnd, GWL_EXSTYLE,
                             originalExStyle | WS_EX_LAYERED);
        }
        SetLayeredWindowAttributes(hWnd, 0, show ? 0 : 255, LWA_ALPHA);
        if (waitForComposition) FlushComposition();
    }

    if (useFade && !usePosition && show) {
        SetWindowPos(hWnd, NULL, endRect->left, endRect->top,
                     endRect->right - endRect->left,
                     endRect->bottom - endRect->top,
                     SWP_NOZORDER | SWP_NOACTIVATE);
    }

    return originalExStyle;
}

// One frame of a custom animation at progress t (0..1). Pacing is up to the
// caller: nothing here waits.
void ApplySlideFrame(HWND hWnd,
                     const RECT* startRect,
                     const RECT* endRect,
                     bool show,
                     int animType,
                     double t) {
    double posT = t;
    double alphaT = t;

    if (show) {
        switch (animType) {
            case 1:
                posT = EaseOutElastic(t);
                break;
            case 2:
                posT = EaseOutBounce(t);
                break;
            case 3:
                alphaT = EaseOutCubic(t);
                break;
            case 4:
                posT = EaseOutQuint(t);
                alphaT = EaseOutQuint(t);
                break;
            case 5:
                posT = EaseOutBack(t);
                break;
        }
    } else {
        switch (animType) {
            case 1:
                posT = EaseInCubic(t);
                break;
            case 2:
                posT = EaseInCubic(t);
                break;
            case 3:
                alphaT = EaseInCubic(t);
                break;
            case 4:
                posT = EaseInQuint(t);
                alphaT = EaseInQuint(t);
                break;
            case 5:
                posT = EaseInBack(t);
                break;
        }
    }

    // Alpha before the move: SetWindowPos can re-enter the hook, and a slide
    // that replaces this one restores the style; no stale alpha may follow.
    if (AnimationUsesFade(animType)) {
        BYTE alpha;
        if (show) {
            alpha = (BYTE)(255.0 * alphaT);
        } else {
            alpha = (BYTE)(255.0 * (1.0 - alphaT));
        }
        if (alpha < 1) alpha = 1;
        SetLayeredWindowAttributes(hWnd, 0, alpha, LWA_ALPHA);
    }

    if (AnimationUsesPosition(animType)) {
        int x = Lerp(startRect->left, endRect->left, posT);
        int y = Lerp(startRect->top, endRect->top, posT);
        int w = Lerp(startRect->right - startRect->left,
                     endRect->right - endRect->left, posT);
        int h = Lerp(startRect->bottom - startRect->top,
                     endRect->bottom - endRect->top, posT);
        SetWindowPos(hWnd, NULL, x, y, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
    }
}

// Puts the window into its end state after the last frame.
// waitForComposition false: the asynchronous animation, which calls this one
// frame after the end frame, once the pump saw it composed; nothing waits on
// the taskbar thread then.
void EndCustomAnimation(HWND hWnd,
                        const RECT* endRect,
                        bool show,
                        int animType,
                        LONG_PTR originalExStyle,
                        bool waitForComposition = true) {
    if (AnimationUsesPosition(animType)) {
        SetWindowPos(hWnd, NULL, endRect->left, endRect->top,
                     endRect->right - endRect->left,
                     endRect->bottom - endRect->top,
                     SWP_NOZORDER | SWP_NOACTIVATE);
    }

    if (AnimationUsesFade(animType)) {
        if (!show) {
            SetLayeredWindowAttributes(hWnd, 0, 0, LWA_ALPHA);
            if (waitForComposition) FlushComposition();
            // Off-screen at alpha 0 before WS_EX_LAYERED comes off below,
            // otherwise a fade-only hide shows the opaque taskbar for a frame.
            SetWindowPos(hWnd, NULL, endRect->left, endRect->top,
                         endRect->right - endRect->left,
                         endRect->bottom - endRect->top,
                         SWP_NOZORDER | SWP_NOACTIVATE);
            if (waitForComposition) FlushComposition();
        }

        // Remove WS_EX_LAYERED while window is either:
        //   - off-screen (hide) — no flash possible
        //   - at full alpha (show) — seamless transition
        if (!(originalExStyle & WS_EX_LAYERED)) {
            SetWindowLongPtr(hWnd, GWL_EXSTYLE, originalExStyle);
            if (waitForComposition) FlushComposition();
        }

        // Only restore full alpha if window was already layered
        if (show && (originalExStyle & WS_EX_LAYERED)) {
            SetLayeredWindowAttributes(hWnd, 0, 255, LWA_ALPHA);
        }
    }
}

// Synchronous custom animation: holds the calling (taskbar) thread until the
// animation ends. Only the fallback for when the asynchronous one below cannot
// start.
void DoCustomAnimation(HWND hWnd,
                       const RECT* startRect,
                       const RECT* endRect,
                       bool show,
                       int myAnimGen) {
    int animType = g_settings.animationType;
    int duration = show ? g_settings.showDuration : g_settings.hideDuration;

    if (duration <= 0) {
        SetWindowPos(hWnd, NULL, endRect->left, endRect->top,
                     endRect->right - endRect->left,
                     endRect->bottom - endRect->top,
                     SWP_NOZORDER | SWP_NOACTIVATE);
        return;
    }

    const int frameRate = (std::max)(1, g_settings.frameRate);
    const double frameSeconds = 1.0 / frameRate;

    // The DRR boost is taken by TrayUI_SlideWindow_Hook before its setup
    // flushes, so the panel is already at the boosted rate here.
    // Caps the frame rate below the display rate. A high-resolution timer
    // instead of Sleep: explorer.exe runs at the default ~15.6 ms timer tick,
    // so Sleep(1..15) can swallow one or two 120 Hz vblanks.
    HANDLE frameTimer = CreateWaitableTimerExW(
        nullptr, nullptr, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,
        TIMER_MODIFY_STATE | SYNCHRONIZE);
    if (!frameTimer) {
        Wh_Log(L"High-resolution frame timer unavailable (%u); frames are not capped",
               GetLastError());
    }
    bool firstFrame = true;

    const LONG_PTR originalExStyle =
        BeginCustomAnimation(hWnd, endRect, show, animType);

    const double startTime = TimerGetSeconds();
    const double durationSeconds = duration / 1000.0;
    const double endTime = startTime + durationSeconds;
    double nextFrameTime = startTime;

    for (;;) {
        if (g_animationGeneration.load() != myAnimGen) {
            break;
        }

        // DwmFlush can span different numbers of milliseconds under DRR.
        const double t = (std::min)(1.0, (TimerGetSeconds() - startTime) / durationSeconds);

        ApplySlideFrame(hWnd, startRect, endRect, show, animType, t);

        // One frame per composition in every mode: the update above becomes
        // visible on the next vblank, at whatever rate DWM is running. A
        // stalled composition ends the animation: the code below snaps.
        if (!FlushComposition()) break;

        if (t >= 1.0) break;

        // Cap only when the user asked for fewer fps than DWM delivers; at
        // frameRate >= refresh rate DwmFlush alone paces the loop, and any
        // extra wait could push a frame past its vblank. The frame grid
        // starts at the first composition, not at the animation start.
        const double now = TimerGetSeconds();
        const double refreshPeriod = GetRefreshPeriodSeconds();
        const bool capFrames =
            frameTimer && refreshPeriod > 0.0 && frameSeconds > refreshPeriod * 1.05;
        if (!capFrames || firstFrame) {
            nextFrameTime = now;
            firstFrame = false;
            continue;
        }
        nextFrameTime = (std::max)(now, nextFrameTime + frameSeconds);
        const double waitSeconds = (std::min)(endTime, nextFrameTime) - now;
        if (waitSeconds > 0.001) {
            LARGE_INTEGER due{};
            due.QuadPart = -static_cast<LONGLONG>(waitSeconds * 1e7);
            if (SetWaitableTimer(frameTimer, &due, 0, nullptr, nullptr, FALSE)) {
                WaitForSingleObject(frameTimer, 100);
            }
        }
    }
    if (frameTimer) CloseHandle(frameTimer);

    EndCustomAnimation(hWnd, endRect, show, animType, originalExStyle);
}

using TrayUI_SlideWindow_t = void(WINAPI*)(void* pThis,
                                           HWND hWnd,
                                           const RECT* rect,
                                           HMONITOR monitor,
                                           bool show,
                                           bool animate);
TrayUI_SlideWindow_t TrayUI_SlideWindow_Original;

using SetTimer_t = decltype(&SetTimer);
extern SetTimer_t SetTimer_Original;

// --- Asynchronous custom animation ---
//
// TrayUI::SlideWindow is synchronous in Windows, and the custom animation used
// to be too: the taskbar thread sat in a DwmFlush loop for the whole duration
// and answered no message for ~250 ms on every show and hide (measured
// 9 Dec 2026), so a click or the Start menu had to wait for the slide.
//
// Now the hook only registers the animation and returns. A pump thread waits
// for each composition and posts a frame message to a message-only window that
// lives on the taskbar thread; the handler moves the taskbar one step. Between
// frames the taskbar thread works as usual.

struct SlideAnimation {
    int id = 0;
    void* trayUI = nullptr;
    HMONITOR monitor = nullptr;
    RECT startRect{};
    RECT endRect{};
    bool show = false;
    int animType = 0;
    double startTime = 0.0;
    double durationSeconds = 0.0;
    LONG_PTR originalExStyle = 0;
    // Explorer armed its unhide timer while the hide was still on screen.
    bool rearmUnhideTimer = false;
    // The end frame of a fade is applied; the next frame finishes it.
    bool endFrameApplied = false;
    // Keeps Dynamic Refresh Rate boosted until the animation ends.
    std::unique_ptr<ScopedTaskbarRefreshBoost> boost;
};

constexpr UINT kSlideFrameMessage = WM_APP + 0x51;
constexpr UINT kSlideShutdownMessage = WM_APP + 0x52;

// A posted frame that was not handled for this long is posted again: a lost
// frame message would otherwise stop every running animation for good.
constexpr double kSlideFrameWatchdogSeconds = 0.25;
// A slide this far past its end never got its last frame: a new request for
// the same slide replaces it instead of waiting for it.
constexpr double kSlideOverdueSeconds = 0.5;

// Running animations by taskbar window. Touched on the taskbar thread only.
std::map<HWND, SlideAnimation> g_slides;

// Copy of g_slides for the unloading thread, which may not read g_slides.
struct SlideSnapshot {
    HWND hWnd;
    RECT endRect;
    int animType;
};
std::mutex g_slideSnapshotMutex;
std::vector<SlideSnapshot> g_slideSnapshot;

// Call on the taskbar thread after g_slides changed.
void PublishSlideSnapshot() {
    std::vector<SlideSnapshot> snapshot;
    for (const auto& [hWnd, anim] : g_slides) {
        snapshot.push_back({hWnd, anim.endRect, anim.animType});
    }
    std::lock_guard<std::mutex> lock(g_slideSnapshotMutex);
    g_slideSnapshot.swap(snapshot);
}

// Takes WS_EX_LAYERED off again, or full alpha if the window had it before.
void RestoreLayeredStyle(HWND hWnd, LONG_PTR originalExStyle) {
    if (!(originalExStyle & WS_EX_LAYERED)) {
        SetWindowLongPtr(hWnd, GWL_EXSTYLE, originalExStyle);
    } else {
        SetLayeredWindowAttributes(hWnd, 0, 255, LWA_ALPHA);
    }
}

int g_slideLastId = 0;
// Every TrayUI_SlideWindow_Hook call; lets a finishing hide see that a newer
// slide started while it was restoring the window.
int g_slideHookCalls = 0;
// The same per taskbar window: a slide whose setup re-entered the hook for
// its own window was superseded by that newer request.
std::mutex g_slideRequestsMutex;
std::map<HWND, int> g_slideRequests;

int NextSlideRequest(HWND hWnd) {
    std::lock_guard<std::mutex> lock(g_slideRequestsMutex);
    return ++g_slideRequests[hWnd];
}

bool IsSlideSuperseded(HWND hWnd, int request) {
    std::lock_guard<std::mutex> lock(g_slideRequestsMutex);
    auto it = g_slideRequests.find(hWnd);
    return it != g_slideRequests.end() && it->second != request;
}

std::atomic<HWND> g_slideHost{nullptr};
std::atomic<DWORD> g_slideHostThreadId{0};
std::atomic<int> g_activeSlides{0};
std::atomic<bool> g_slideFramePending{false};
std::atomic<bool> g_slidePumpStop{false};
std::atomic<bool> g_slideAsyncDisabled{false};
HANDLE g_slidePumpThread = nullptr;
HANDLE g_slideWakeEvent = nullptr;
wchar_t g_slideHostClassName[64];

// The taskbar window an animation frame is moving right now.
HWND g_slideSelfMove = nullptr;
// Taskbar windows with SlideTaskbarSubclassProc installed.
std::mutex g_slideSubclassedMutex;
std::set<HWND> g_slideSubclassed;

class ScopedSlideSelfMove {
public:
    explicit ScopedSlideSelfMove(HWND hWnd) : previous_(g_slideSelfMove) {
        g_slideSelfMove = hWnd;
    }
    ~ScopedSlideSelfMove() { g_slideSelfMove = previous_; }
    ScopedSlideSelfMove(const ScopedSlideSelfMove&) = delete;
    ScopedSlideSelfMove& operator=(const ScopedSlideSelfMove&) = delete;

private:
    HWND previous_;
};

// Explorer lets the taskbar move freely only inside its own SlideWindow call;
// at any other time its WM_WINDOWPOSCHANGING handler puts the taskbar back to
// where it belongs. The frames of an asynchronous animation arrive after that
// call has returned, so without this the taskbar only faded in place (seen
// 9 Dec 2026). For the moves the animation makes itself, the requested
// position is restored after Explorer and other subclasses had their turn.
LRESULT CALLBACK SlideTaskbarSubclassProc(HWND hWnd,
                                          UINT uMsg,
                                          WPARAM wParam,
                                          LPARAM lParam,
                                          DWORD_PTR dwRefData) {
    if (uMsg == WM_WINDOWPOSCHANGING && g_slideSelfMove == hWnd && lParam) {
        auto* windowPos = reinterpret_cast<WINDOWPOS*>(lParam);
        const WINDOWPOS requested = *windowPos;
        const LRESULT result = DefSubclassProc(hWnd, uMsg, wParam, lParam);
        windowPos->x = requested.x;
        windowPos->y = requested.y;
        windowPos->cx = requested.cx;
        windowPos->cy = requested.cy;
        windowPos->flags = requested.flags;
        return result;
    }
    if (uMsg == WM_NCDESTROY) {
        {
            std::lock_guard<std::mutex> lock(g_slideSubclassedMutex);
            g_slideSubclassed.erase(hWnd);
        }
        std::lock_guard<std::mutex> lock(g_slideRequestsMutex);
        g_slideRequests.erase(hWnd);
    }
    return DefSubclassProc(hWnd, uMsg, wParam, lParam);
}

bool EnsureSlideSubclass(HWND hWnd) {
    {
        std::lock_guard<std::mutex> lock(g_slideSubclassedMutex);
        if (g_slideSubclassed.count(hWnd)) return true;
    }
    if (!WindhawkUtils::SetWindowSubclassFromAnyThread(
            hWnd, SlideTaskbarSubclassProc, 0)) {
        Wh_Log(L"Could not subclass the taskbar; its animation stays synchronous");
        return false;
    }
    std::lock_guard<std::mutex> lock(g_slideSubclassedMutex);
    g_slideSubclassed.insert(hWnd);
    return true;
}

void RemoveSlideSubclasses() {
    std::set<HWND> windows;
    {
        std::lock_guard<std::mutex> lock(g_slideSubclassedMutex);
        windows.swap(g_slideSubclassed);
    }
    for (HWND hWnd : windows) {
        WindhawkUtils::RemoveWindowSubclassFromAnyThread(
            hWnd, SlideTaskbarSubclassProc);
    }
}

bool IsSlideHostThread() {
    return g_slideHost.load() &&
           g_slideHostThreadId.load() == GetCurrentThreadId();
}

// Ends an animation at its end position and, for a hide, lets Windows record
// the hidden state the way the synchronous path did after its loop.
void FinishSlide(HWND hWnd, SlideAnimation anim) {
    const int hookCalls = g_slideHookCalls;

    // The taskbar of an unplugged monitor is destroyed with its animation
    // still registered.
    if (!IsWindow(hWnd)) return;

    {
        ScopedSlideSelfMove selfMove(hWnd);
        EndCustomAnimation(hWnd, &anim.endRect, anim.show, anim.animType,
                           anim.originalExStyle, false);
    }
    anim.boost.reset();

    // SetWindowPos above can re-enter the hook with a newer slide; that slide
    // owns the taskbar now.
    if (anim.show || g_slideHookCalls != hookCalls || !IsWindow(hWnd)) {
        return;
    }

    TrayUI_SlideWindow_Original(anim.trayUI, hWnd, &anim.endRect, anim.monitor,
                                false, false);
    if (anim.rearmUnhideTimer && SetTimer_Original) {
        SetTimer_Original(hWnd, 3, g_settings.unhideDelay, nullptr);
    }
}

// Drops a running animation because a newer slide replaces it. The window
// stays where it is: the new slide starts from there.
void CancelSlide(HWND hWnd) {
    if (!IsSlideHostThread()) return;
    auto it = g_slides.find(hWnd);
    if (it == g_slides.end()) return;

    SlideAnimation anim = std::move(it->second);
    g_slides.erase(it);
    --g_activeSlides;
    PublishSlideSnapshot();

    if (AnimationUsesFade(anim.animType)) {
        RestoreLayeredStyle(hWnd, anim.originalExStyle);
    }
}

bool HasSlide(HWND hWnd) {
    return IsSlideHostThread() && g_slides.count(hWnd);
}

// Explorer can ask for the same slide again while it is still on screen;
// restarting would stretch the animation.
bool IsSameSlideRunning(HWND hWnd, const RECT* rect, bool show) {
    if (!IsSlideHostThread()) return false;
    auto it = g_slides.find(hWnd);
    if (it == g_slides.end() || it->second.show != show ||
        !EqualRect(&it->second.endRect, rect)) {
        return false;
    }
    // Long past its end, the slide never got its last frame: replace it, or
    // every later request for it would be swallowed.
    if (TimerGetSeconds() > it->second.startTime +
                                it->second.durationSeconds +
                                kSlideOverdueSeconds) {
        Wh_Log(L"A slide is overdue, starting it again");
        return false;
    }
    return true;
}

// Explorer arms its unhide timer right after SlideWindow returns, and the
// check behind it looks at the taskbar rectangle: with the cursor still over a
// taskbar that is sliding away it would bring the taskbar straight back. The
// first check waits for the end of the hide; FinishSlide restores the period.
UINT DeferUnhideTimerForRunningHide(HWND hWnd, UINT elapse) {
    if (!IsSlideHostThread()) return elapse;
    auto it = g_slides.find(hWnd);
    if (it == g_slides.end() || it->second.show) return elapse;

    SlideAnimation& anim = it->second;
    const double remainingSeconds =
        anim.startTime + anim.durationSeconds - TimerGetSeconds();
    const UINT remainingMs =
        remainingSeconds > 0.0 ? static_cast<UINT>(remainingSeconds * 1000.0) + 16
                               : 0;
    if (remainingMs <= elapse) return elapse;

    anim.rearmUnhideTimer = true;
    return remainingMs;
}

// One step of every running animation. snap ends them all at once.
void OnSlideFrame(bool snap) {
    g_slideFramePending = false;

    std::vector<std::pair<HWND, int>> running;
    for (const auto& [hWnd, anim] : g_slides) {
        running.emplace_back(hWnd, anim.id);
    }

    const double now = TimerGetSeconds();
    bool changed = false;
    for (const auto& [hWnd, id] : running) {
        auto it = g_slides.find(hWnd);
        if (it == g_slides.end() || it->second.id != id) continue;

        if (!IsWindow(hWnd)) {
            g_slides.erase(it);
            --g_activeSlides;
            changed = true;
            continue;
        }

        const RECT startRect = it->second.startRect;
        const RECT endRect = it->second.endRect;
        const double t =
            snap ? 1.0
                 : (std::min)(1.0, (now - it->second.startTime) /
                                       it->second.durationSeconds);

        // SetWindowPos can re-enter the hook, which may replace or cancel
        // this animation: look it up again afterwards.
        if (!it->second.endFrameApplied) {
            ScopedSlideSelfMove selfMove(hWnd);
            ApplySlideFrame(hWnd, &startRect, &endRect, it->second.show,
                            it->second.animType, t);
        }
        if (t < 1.0) continue;

        it = g_slides.find(hWnd);
        if (it == g_slides.end() || it->second.id != id) continue;

        // A fade ends one frame later: the pump waits for a composition in
        // between, so the end frame is on screen before WS_EX_LAYERED goes
        // and EndCustomAnimation has nothing to wait for on this thread.
        if (!snap && !it->second.endFrameApplied &&
            AnimationUsesFade(it->second.animType)) {
            it->second.endFrameApplied = true;
            continue;
        }

        SlideAnimation finished = std::move(it->second);
        g_slides.erase(it);
        --g_activeSlides;
        changed = true;
        FinishSlide(hWnd, std::move(finished));
    }
    if (changed) PublishSlideSnapshot();
}

LRESULT CALLBACK SlideHostWndProc(HWND hWnd,
                                  UINT message,
                                  WPARAM wParam,
                                  LPARAM lParam) {
    if (message == kSlideFrameMessage) {
        OnSlideFrame(wParam != 0);
        return 0;
    }
    if (message == kSlideShutdownMessage) {
        OnSlideFrame(true);
        g_slideHost = nullptr;
        DestroyWindow(hWnd);
        return 0;
    }
    return DefWindowProcW(hWnd, message, wParam, lParam);
}

// Waits for each composition and asks the taskbar thread for a frame. It
// never touches the taskbar window itself.
DWORD WINAPI SlidePumpThreadProc(LPVOID) {
    HANDLE frameTimer = CreateWaitableTimerExW(
        nullptr, nullptr, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,
        TIMER_MODIFY_STATE | SYNCHRONIZE);

    double lastPostTime = 0.0;
    while (!g_slidePumpStop) {
        WaitForSingleObject(g_slideWakeEvent, INFINITE);

        double nextFrameTime = 0.0;
        while (!g_slidePumpStop && g_activeSlides.load() > 0) {
            const HWND host = g_slideHost.load();
            if (!host) break;

            if (!FlushComposition()) {
                // Composition stalled (display change): end every animation
                // now. During the cooldown FlushComposition returns at once,
                // so give the taskbar thread time to take the message.
                PostMessageW(host, kSlideFrameMessage, 1, 0);
                WaitForSingleObject(g_slideWakeEvent, 5);
                continue;
            }

            // Watchdog: only OnSlideFrame clears the pending flag, so a frame
            // message that never reached it would stop every animation.
            const double postTime = TimerGetSeconds();
            if (g_slideFramePending &&
                postTime - lastPostTime > kSlideFrameWatchdogSeconds) {
                Wh_Log(L"No frame handled for %d ms, posting again",
                       static_cast<int>((postTime - lastPostTime) * 1000.0));
                g_slideFramePending = false;
            }
            if (!g_slideFramePending.exchange(true)) {
                if (PostMessageW(host, kSlideFrameMessage, 0, 0)) {
                    lastPostTime = postTime;
                } else {
                    g_slideFramePending = false;
                }
            }

            // Same cap as the synchronous loop: only when frameRate is really
            // below the display rate.
            const double frameSeconds =
                1.0 / (std::max)(1, g_settings.frameRate);
            const double refreshPeriod = GetRefreshPeriodSeconds();
            if (!frameTimer || refreshPeriod <= 0.0 ||
                frameSeconds <= refreshPeriod * 1.05) {
                continue;
            }
            const double now = TimerGetSeconds();
            nextFrameTime = (std::max)(now, nextFrameTime + frameSeconds);
            const double waitSeconds = nextFrameTime - now;
            if (waitSeconds > 0.001) {
                LARGE_INTEGER due{};
                due.QuadPart = -static_cast<LONGLONG>(waitSeconds * 1e7);
                if (SetWaitableTimer(frameTimer, &due, 0, nullptr, nullptr,
                                     FALSE)) {
                    WaitForSingleObject(frameTimer, 100);
                }
            }
        }
    }

    if (frameTimer) CloseHandle(frameTimer);
    return 0;
}

HMODULE GetModModule() {
    HMODULE module = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                           GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCWSTR>(&SlideHostWndProc), &module);
    return module;
}

// Creates the frame window on the calling (taskbar) thread and the pump
// thread, once. False when the caller is on another thread or setup failed:
// the caller then animates synchronously.
bool EnsureSlideHost() {
    if (g_slideAsyncDisabled) return false;
    if (g_slideHost.load()) return IsSlideHostThread();

    const HMODULE module = GetModModule();
    if (!g_slideHostClassName[0]) {
        swprintf_s(g_slideHostClassName, L"WhTaskbarSlideHost_%08X_%08X",
                   GetCurrentProcessId(), GetTickCount());
        WNDCLASSW windowClass{};
        windowClass.lpfnWndProc = SlideHostWndProc;
        windowClass.hInstance = module;
        windowClass.lpszClassName = g_slideHostClassName;
        if (!RegisterClassW(&windowClass)) {
            Wh_Log(L"RegisterClass failed (%u); animations stay synchronous",
                   GetLastError());
            g_slideHostClassName[0] = L'\0';
            g_slideAsyncDisabled = true;
            return false;
        }
    }

    if (!g_slideWakeEvent) {
        g_slideWakeEvent = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    }
    if (g_slideWakeEvent && !g_slidePumpThread) {
        g_slidePumpThread =
            CreateThread(nullptr, 0, SlidePumpThreadProc, nullptr, 0, nullptr);
    }
    const HWND host =
        g_slidePumpThread
            ? CreateWindowExW(0, g_slideHostClassName, nullptr, 0, 0, 0, 0, 0,
                              HWND_MESSAGE, nullptr, module, nullptr)
            : nullptr;
    if (!host) {
        Wh_Log(L"Frame window or pump thread unavailable (%u); animations stay synchronous",
               GetLastError());
        g_slideAsyncDisabled = true;
        return false;
    }

    g_slideHostThreadId = GetCurrentThreadId();
    g_slideHost = host;
    return true;
}

// Starts the custom animation without waiting for it. Takes the boost only
// when it returns true. request: NextSlideRequest of the calling hook.
// preparedExStyle: see BeginCustomAnimation.
bool StartSlideAsync(void* pThis,
                     HWND hWnd,
                     const RECT* startRect,
                     const RECT* endRect,
                     HMONITOR monitor,
                     bool show,
                     std::unique_ptr<ScopedTaskbarRefreshBoost>& boost,
                     int request,
                     const LONG_PTR* preparedExStyle) {
    const int duration =
        show ? g_settings.showDuration : g_settings.hideDuration;
    if (duration <= 0 || !EnsureSlideHost() || !EnsureSlideSubclass(hWnd)) {
        return false;
    }

    SlideAnimation anim;
    anim.id = ++g_slideLastId;
    anim.trayUI = pThis;
    anim.monitor = monitor;
    anim.startRect = *startRect;
    anim.endRect = *endRect;
    anim.show = show;
    anim.animType = g_settings.animationType;
    anim.durationSeconds = duration / 1000.0;
    {
        ScopedSlideSelfMove selfMove(hWnd);
        anim.originalExStyle = BeginCustomAnimation(
            hWnd, endRect, show, anim.animType, preparedExStyle, false);
    }

    // BeginCustomAnimation can re-enter the hook. That newer slide is
    // Explorer's latest request and owns the taskbar; overwriting it with this
    // older one could leave the taskbar shown while Explorer thinks it hidden.
    if (IsSlideSuperseded(hWnd, request)) {
        if (AnimationUsesFade(anim.animType)) {
            if (!g_slides.count(hWnd)) {
                RestoreLayeredStyle(hWnd, anim.originalExStyle);
            } else {
                // The newer slide recorded the style with this setup's
                // WS_EX_LAYERED and would never take it off.
                g_slides[hWnd].originalExStyle = anim.originalExStyle;
            }
        }
        Wh_Log(L"A newer slide started during the setup, this one is dropped");
        return true;
    }

    anim.startTime = TimerGetSeconds();
    anim.boost = std::move(boost);

    if (g_slides.erase(hWnd)) --g_activeSlides;
    g_slides[hWnd] = std::move(anim);
    ++g_activeSlides;
    PublishSlideSnapshot();
    SetEvent(g_slideWakeEvent);
    return true;
}

// On unload: ends running animations on the taskbar thread, removes the frame
// window and stops the pump thread. Runs in Wh_ModBeforeUninit, while the
// hooks and their trampolines (the *_Original pointers) are still in place.
void StopSlideAnimations() {
    g_slideAsyncDisabled = true;
    bool subclassesLeft = false;

    if (const HWND host = g_slideHost.load()) {
        DWORD_PTR result = 0;
        if (!SendMessageTimeoutW(host, kSlideShutdownMessage, 0, 0,
                                 SMTO_NORMAL, 3000, &result)) {
            // A timed-out message is still delivered later, and the window
            // would outlive this DLL: take its window procedure out of the
            // mod and let the window close on its own thread.
            Wh_Log(L"The taskbar thread did not end the animations (%u)",
                   GetLastError());
            SetWindowLongPtrW(host, GWLP_WNDPROC,
                              reinterpret_cast<LONG_PTR>(DefWindowProcW));
            PostMessageW(host, WM_CLOSE, 0, 0);
            g_slideHost = nullptr;

            // Their last frame will never come: put the taskbars at their
            // end positions at full alpha from here, so a hide in flight does
            // not stay half-visible. Only calls that do not wait for the busy
            // thread: an asynchronous move and the layered alpha (a style
            // change would send it messages).
            std::vector<SlideSnapshot> abandoned;
            {
                std::lock_guard<std::mutex> lock(g_slideSnapshotMutex);
                abandoned.swap(g_slideSnapshot);
            }
            for (const SlideSnapshot& slide : abandoned) {
                if (!IsWindow(slide.hWnd)) continue;
                SetWindowPos(slide.hWnd, nullptr, slide.endRect.left,
                             slide.endRect.top,
                             slide.endRect.right - slide.endRect.left,
                             slide.endRect.bottom - slide.endRect.top,
                             SWP_NOZORDER | SWP_NOACTIVATE |
                                 SWP_ASYNCWINDOWPOS);
                if (AnimationUsesFade(slide.animType)) {
                    SetLayeredWindowAttributes(slide.hWnd, 0, 255, LWA_ALPHA);
                }
            }
            if (!abandoned.empty()) {
                Wh_Log(L"%d animations abandoned, their taskbars were put at the end position",
                       static_cast<int>(abandoned.size()));
            }

            // Removing the subclasses waits for the same busy thread with no
            // time limit. Leave them and keep this DLL loaded instead: their
            // procedure lives here.
            HMODULE self = nullptr;
            GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                                   GET_MODULE_HANDLE_EX_FLAG_PIN,
                               reinterpret_cast<LPCWSTR>(&StopSlideAnimations),
                               &self);
            subclassesLeft = true;
        }
    }

    if (!subclassesLeft) RemoveSlideSubclasses();

    g_slidePumpStop = true;
    if (g_slideWakeEvent) SetEvent(g_slideWakeEvent);
    if (g_slidePumpThread) {
        // One DwmFlush can take up to 2 s during a display change.
        WaitForSingleObject(g_slidePumpThread, 5000);
        CloseHandle(g_slidePumpThread);
        g_slidePumpThread = nullptr;
    }
    if (g_slideWakeEvent) {
        CloseHandle(g_slideWakeEvent);
        g_slideWakeEvent = nullptr;
    }
    if (g_slideHostClassName[0] && !g_slideHost.load()) {
        UnregisterClassW(g_slideHostClassName, GetModModule());
    }
}
void WINAPI TrayUI_SlideWindow_Hook(void* pThis,
                                    HWND hWnd,
                                    const RECT* rect,
                                    HMONITOR monitor,
                                    bool show,
                                    bool animate) {
    Wh_Log(L"> show=%d animate=%d animType=%d", show, animate,
           g_settings.animationType);

    ++g_slideHookCalls;
    const int request = NextSlideRequest(hWnd);

    // Called on every slide so the signature stays current.
    const bool displayChanged = DisplayChangedSinceLastSlide();

    if (animate && !displayChanged && g_settings.animationType > 0 &&
        !IsCompositionStalled() && IsSameSlideRunning(hWnd, rect, show)) {
        return;
    }
    // A running asynchronous animation ends here: this slide replaces it and
    // starts from wherever the taskbar is now.
    CancelSlide(hWnd);

    if (!animate || displayChanged || IsCompositionStalled()) {
        // Explorer repositions the taskbar without animation when the display
        // changes (a monitor plugged in, resolution or refresh rate); right
        // after a composition stall the display is still being reconfigured.
        // Snap like Windows does and cancel an animation that may be running
        // further up this thread's stack (SetWindowPos can re-enter here).
        ++g_animationGeneration;
        TrayUI_SlideWindow_Original(pThis, hWnd, rect, monitor, show, false);
        return;
    }

    if (g_settings.animationType == -1) {
        // No animation — snap to final position instantly.
        TrayUI_SlideWindow_Original(pThis, hWnd, rect, monitor, show, false);
    } else if (g_settings.animationType == 0) {
        g_slideWindowSpeedup =
            show ? g_settings.showSpeedup : g_settings.hideSpeedup;
        g_slideWindowStartTime = TimerGetSeconds();
        g_slideWindowLastFrameStartTime = g_slideWindowStartTime;
        g_slideWindowThreadId = GetCurrentThreadId();

        TrayUI_SlideWindow_Original(pThis, hWnd, rect, monitor, show, animate);

        g_slideWindowThreadId = 0;
    } else {
        int animGen = ++g_animationGeneration;
        // Ask Dynamic Refresh Rate for the boosted rate before the setup
        // flushes below: the switch takes a few compositions, which would
        // otherwise delay the show and run its first frames at the base rate.
        // A no-op with a fixed refresh rate.
        auto refreshBoost = std::make_unique<ScopedTaskbarRefreshBoost>(
            g_settings.frameRate > 60);

        RECT startRect;
        GetWindowRect(hWnd, &startRect);

        if (show) {
            // Suppress pre-animation flash: hide window, let the
            // original update internal TrayUI state invisibly, then
            // restore the start position for our custom animation.
            LONG_PTR exStyle = GetWindowLongPtr(hWnd, GWL_EXSTYLE);
            bool addedLayered = !(exStyle & WS_EX_LAYERED);
            if (addedLayered)
                SetWindowLongPtr(hWnd, GWL_EXSTYLE,
                                 exStyle | WS_EX_LAYERED);
            SetLayeredWindowAttributes(hWnd, 0, 0, LWA_ALPHA);
            FlushComposition();

            TrayUI_SlideWindow_Original(pThis, hWnd, rect, monitor, show,
                                        false);

            // The original can re-enter this hook: that newer slide is
            // Explorer's latest request and owns the taskbar, so don't move
            // it back. Its recorded style already has this setup's
            // WS_EX_LAYERED: give it the style from before the setup.
            auto dropSuperseded = [&]() {
                if (!HasSlide(hWnd)) {
                    RestoreLayeredStyle(hWnd, exStyle);
                } else if (AnimationUsesFade(g_slides[hWnd].animType)) {
                    g_slides[hWnd].originalExStyle = exStyle;
                }
                Wh_Log(L"A newer slide started during the setup, this one is dropped");
            };
            if (IsSlideSuperseded(hWnd, request)) {
                dropSuperseded();
                return;
            }

            // Move back to hidden start position
            SetWindowPos(hWnd, NULL, startRect.left, startRect.top,
                         startRect.right - startRect.left,
                         startRect.bottom - startRect.top,
                         SWP_NOZORDER | SWP_NOACTIVATE);

            // The move can re-enter this hook as well.
            if (IsSlideSuperseded(hWnd, request)) {
                dropSuperseded();
                return;
            }

            // A fade starts right here: the taskbar is already layered at
            // alpha 0 at its start position. Taking WS_EX_LAYERED off, waiting
            // for a composition, putting it back and waiting again (as before
            // fork.5) only held the taskbar thread for two more compositions.
            const bool prepared = AnimationUsesFade(g_settings.animationType);
            if (!prepared) {
                // Restore window style before custom animation
                if (addedLayered) {
                    SetWindowLongPtr(hWnd, GWL_EXSTYLE, exStyle);
                } else {
                    SetLayeredWindowAttributes(hWnd, 0, 0, LWA_ALPHA);
                }
                FlushComposition();
            }

            if (!StartSlideAsync(pThis, hWnd, &startRect, rect, monitor, show,
                                 refreshBoost, request,
                                 prepared ? &exStyle : nullptr)) {
                // DoCustomAnimation prepares the window itself and reads the
                // style it restores at the end.
                if (prepared && addedLayered) {
                    SetWindowLongPtr(hWnd, GWL_EXSTYLE, exStyle);
                }
                DoCustomAnimation(hWnd, &startRect, rect, show, animGen);
            }
        } else if (!StartSlideAsync(pThis, hWnd, &startRect, rect, monitor,
                                    show, refreshBoost, request, nullptr)) {
            DoCustomAnimation(hWnd, &startRect, rect, show, animGen);

            TrayUI_SlideWindow_Original(pThis, hWnd, rect, monitor, show,
                                        false);
        }
        // An asynchronous hide calls the original from FinishSlide, after
        // its last frame.
    }
}

using SetTimer_t = decltype(&SetTimer);
SetTimer_t SetTimer_Original;
UINT_PTR WINAPI SetTimer_Hook(HWND hWnd,
                              UINT_PTR nIDEvent,
                              UINT uElapse,
                              TIMERPROC lpTimerFunc) {
    if (hWnd && (nIDEvent == 2 || nIDEvent == 3)) {
        wchar_t className[64];
        if (GetClassName(hWnd, className, ARRAYSIZE(className)) > 0) {
            if (wcscmp(className, L"Shell_TrayWnd") == 0 ||
                wcscmp(className, L"Shell_SecondaryTrayWnd") == 0) {
                uElapse = (nIDEvent == 3) ? g_settings.unhideDelay
                                          : g_settings.hideDelay;
                if (nIDEvent == 3) {
                    uElapse = DeferUnhideTimerForRunningHide(hWnd, uElapse);
                }
            }
        }
    }
    return SetTimer_Original(hWnd, nIDEvent, uElapse, lpTimerFunc);
}

// --- Edge detection for empty monitors ---

HANDLE g_edgeCheckThread = NULL;
std::atomic<bool> g_edgeCheckRunning{false};

HWND FindTaskbarForMonitor(HMONITOR hMon) {
    HWND hTaskbar = FindWindow(L"Shell_TrayWnd", NULL);
    if (hTaskbar) {
        HMONITOR tbMon =
            MonitorFromWindow(hTaskbar, MONITOR_DEFAULTTONEAREST);
        if (tbMon == hMon)
            return hTaskbar;
    }

    HWND hSecondary = NULL;
    while ((hSecondary = FindWindowEx(NULL, hSecondary,
                                      L"Shell_SecondaryTrayWnd", NULL))) {
        HMONITOR tbMon =
            MonitorFromWindow(hSecondary, MONITOR_DEFAULTTONEAREST);
        if (tbMon == hMon)
            return hSecondary;
    }
    return NULL;
}

bool IsTaskbarEffectivelyHidden(HWND hTaskbar, HMONITOR hMon) {
    RECT tr;
    GetWindowRect(hTaskbar, &tr);

    MONITORINFO mi = {sizeof(mi)};
    if (!GetMonitorInfo(hMon, &mi))
        return false;

    RECT overlap;
    if (!IntersectRect(&overlap, &tr, &mi.rcMonitor))
        return true;

    int visH = overlap.bottom - overlap.top;
    int visW = overlap.right - overlap.left;
    int tbH = tr.bottom - tr.top;
    int tbW = tr.right - tr.left;

    // Hidden if less than half visible in either dimension
    return (tbH > 0 && visH < tbH / 2) || (tbW > 0 && visW < tbW / 2);
}

bool IsCursorAtMonitorEdge(POINT pt, HMONITOR hMon) {
    MONITORINFO mi = {sizeof(mi)};
    if (!GetMonitorInfo(hMon, &mi))
        return false;

    return pt.y >= mi.rcMonitor.bottom - 1 ||
           pt.y <= mi.rcMonitor.top ||
           pt.x >= mi.rcMonitor.right - 1 ||
           pt.x <= mi.rcMonitor.left;
}

// Exclusive (D3D) fullscreen games and presentation mode: raising the taskbar
// there would cover the game or the slides. QUNS_BUSY is deliberately not
// included: Explorer reports it for frameless maximized apps too, which is
// exactly the case the TOPMOST promotion below exists for.
bool IsExclusiveFullscreenOrPresentation() {
    QUERY_USER_NOTIFICATION_STATE state{};
    if (FAILED(SHQueryUserNotificationState(&state))) return false;
    return state == QUNS_RUNNING_D3D_FULL_SCREEN ||
           state == QUNS_PRESENTATION_MODE;
}

DWORD WINAPI EdgeCheckThreadProc(LPVOID) {
    // Fast poll so we notice the cursor hitting the edge immediately.
    const DWORD pollInterval = 20;
    // Re-post the unhide trigger while the cursor sits at the edge and
    // the taskbar is still hidden. No one-shot latch — a single
    // PostMessage can be swallowed by foreground apps (fullscreen Chrome,
    // terminals, games), so we keep retrying until it takes or the cursor
    // leaves.
    const DWORD retryInterval = 150;

    DWORD lastRetryTime = 0;

    while (g_edgeCheckRunning) {
        POINT pt;
        if (GetCursorPos(&pt)) {
            HMONITOR hMon =
                MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);

            if (IsCursorAtMonitorEdge(pt, hMon)) {
                DWORD now = GetTickCount();
                if (lastRetryTime == 0 ||
                    now - lastRetryTime >= retryInterval) {
                    HWND hTaskbar = FindTaskbarForMonitor(hMon);
                    if (hTaskbar && IsTaskbarEffectivelyHidden(hTaskbar, hMon)) {
                        PostMessage(hTaskbar, WM_TIMER, 3, 0);
                    } else if (hTaskbar &&
                               !(GetWindowLongPtr(hTaskbar, GWL_EXSTYLE) & WS_EX_TOPMOST)) {
                        // Explorer can unhide the taskbar behind a maximized app.
                        // Promote it only when the pointer is at its visible edge.
                        RECT taskbarRect{};
                        if (GetWindowRect(hTaskbar, &taskbarRect) && PtInRect(&taskbarRect, pt)) {
                            if (IsExclusiveFullscreenOrPresentation()) {
                                Wh_Log(L"Not raising the taskbar over a fullscreen game or presentation");
                            } else {
                                SetWindowPos(hTaskbar, HWND_TOPMOST, 0, 0, 0, 0,
                                             SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE |
                                                 SWP_NOOWNERZORDER | SWP_ASYNCWINDOWPOS);
                            }
                        }
                    }
                    lastRetryTime = now ? now : 1;
                }
            } else {
                lastRetryTime = 0;
            }
        }

        Sleep_Original ? Sleep_Original(pollInterval)
                       : Sleep(pollInterval);
    }

    return 0;
}

void StartEdgeCheckThread() {
    if (g_edgeCheckThread)
        return;

    g_edgeCheckRunning = true;
    g_edgeCheckThread =
        CreateThread(NULL, 0, EdgeCheckThreadProc, NULL, 0, NULL);
}

void StopEdgeCheckThread() {
    if (!g_edgeCheckThread)
        return;

    g_edgeCheckRunning = false;
    WaitForSingleObject(g_edgeCheckThread, 2000);
    CloseHandle(g_edgeCheckThread);
    g_edgeCheckThread = NULL;
}

bool HookTaskbarSymbols() {
    HMODULE module;
    if (g_winVersion <= WinVersion::Win10) {
        module = GetModuleHandle(nullptr);
    } else {
        module = LoadLibrary(L"taskbar.dll");
        if (!module) {
            Wh_Log(L"Couldn't load taskbar.dll");
            return false;
        }
    }

    // explorer.exe, taskbar.dll
    WindhawkUtils::SYMBOL_HOOK symbolHooks[] = {
        {
            {LR"(public: virtual void __cdecl TrayUI::SlideWindow(struct HWND__ *,struct tagRECT const *,struct HMONITOR__ *,bool,bool))"},
            &TrayUI_SlideWindow_Original,
            TrayUI_SlideWindow_Hook,
        },
    };

    if (!HookSymbols(module, symbolHooks, ARRAYSIZE(symbolHooks))) {
        Wh_Log(L"HookSymbols failed");
        return false;
    }

    return true;
}

VS_FIXEDFILEINFO* GetModuleVersionInfo(HMODULE hModule, UINT* puPtrLen) {
    void* pFixedFileInfo = nullptr;
    UINT uPtrLen = 0;

    HRSRC hResource =
        FindResource(hModule, MAKEINTRESOURCE(VS_VERSION_INFO), RT_VERSION);
    if (hResource) {
        HGLOBAL hGlobal = LoadResource(hModule, hResource);
        if (hGlobal) {
            void* pData = LockResource(hGlobal);
            if (pData) {
                if (!VerQueryValue(pData, L"\\", &pFixedFileInfo, &uPtrLen) ||
                    uPtrLen == 0) {
                    pFixedFileInfo = nullptr;
                    uPtrLen = 0;
                }
            }
        }
    }

    if (puPtrLen) {
        *puPtrLen = uPtrLen;
    }

    return (VS_FIXEDFILEINFO*)pFixedFileInfo;
}

WinVersion GetExplorerVersion() {
    VS_FIXEDFILEINFO* fixedFileInfo = GetModuleVersionInfo(nullptr, nullptr);
    if (!fixedFileInfo) {
        return WinVersion::Unsupported;
    }

    WORD major = HIWORD(fixedFileInfo->dwFileVersionMS);
    WORD minor = LOWORD(fixedFileInfo->dwFileVersionMS);
    WORD build = HIWORD(fixedFileInfo->dwFileVersionLS);
    WORD qfe = LOWORD(fixedFileInfo->dwFileVersionLS);

    Wh_Log(L"Version: %u.%u.%u.%u", major, minor, build, qfe);

    switch (major) {
        case 10:
            if (build < 22000) {
                return WinVersion::Win10;
            } else if (build < 26100) {
                return WinVersion::Win11;
            } else {
                return WinVersion::Win11_24H2;
            }
            break;
    }

    return WinVersion::Unsupported;
}

struct EXPLORER_PATCHER_HOOK {
    PCSTR symbol;
    void** pOriginalFunction;
    void* hookFunction = nullptr;
    bool optional = false;

    template <typename Prototype>
    EXPLORER_PATCHER_HOOK(
        PCSTR symbol,
        Prototype** originalFunction,
        std::type_identity_t<Prototype*> hookFunction = nullptr,
        bool optional = false)
        : symbol(symbol),
          pOriginalFunction(reinterpret_cast<void**>(originalFunction)),
          hookFunction(reinterpret_cast<void*>(hookFunction)),
          optional(optional) {}
};

bool HookExplorerPatcherSymbols(HMODULE explorerPatcherModule) {
    if (g_explorerPatcherInitialized.exchange(true)) {
        return true;
    }

    if (g_winVersion >= WinVersion::Win11) {
        g_winVersion = WinVersion::Win10;
    }

    EXPLORER_PATCHER_HOOK hooks[] = {
        {R"(?SlideWindow@TrayUI@@UEAAXPEAUHWND__@@PEBUtagRECT@@PEAUHMONITOR__@@_N3@Z)",
         &TrayUI_SlideWindow_Original, TrayUI_SlideWindow_Hook},
    };

    bool succeeded = true;

    for (const auto& hook : hooks) {
        void* ptr = (void*)GetProcAddress(explorerPatcherModule, hook.symbol);
        if (!ptr) {
            Wh_Log(L"ExplorerPatcher symbol%s doesn't exist: %S",
                   hook.optional ? L" (optional)" : L"", hook.symbol);
            if (!hook.optional) {
                succeeded = false;
            }
            continue;
        }

        if (hook.hookFunction) {
            Wh_SetFunctionHook(ptr, hook.hookFunction, hook.pOriginalFunction);
        } else {
            *hook.pOriginalFunction = ptr;
        }
    }

    if (!succeeded) {
        Wh_Log(L"HookExplorerPatcherSymbols failed");
    } else if (g_initialized) {
        Wh_ApplyHookOperations();
    }

    return succeeded;
}

bool IsExplorerPatcherModule(HMODULE module) {
    WCHAR moduleFilePath[MAX_PATH];
    switch (
        GetModuleFileName(module, moduleFilePath, ARRAYSIZE(moduleFilePath))) {
        case 0:
        case ARRAYSIZE(moduleFilePath):
            return false;
    }

    PCWSTR moduleFileName = wcsrchr(moduleFilePath, L'\\');
    if (!moduleFileName) {
        return false;
    }

    moduleFileName++;

    if (_wcsnicmp(L"ep_taskbar.", moduleFileName, sizeof("ep_taskbar.") - 1) ==
        0) {
        Wh_Log(L"ExplorerPatcher taskbar module: %s", moduleFileName);
        return true;
    }

    return false;
}

bool HandleLoadedExplorerPatcher() {
    HMODULE hMods[1024];
    DWORD cbNeeded;
    if (EnumProcessModules(GetCurrentProcess(), hMods, sizeof(hMods),
                           &cbNeeded)) {
        for (size_t i = 0; i < cbNeeded / sizeof(HMODULE); i++) {
            if (IsExplorerPatcherModule(hMods[i])) {
                return HookExplorerPatcherSymbols(hMods[i]);
            }
        }
    }

    return true;
}

using LoadLibraryExW_t = decltype(&LoadLibraryExW);
LoadLibraryExW_t LoadLibraryExW_Original;
HMODULE WINAPI LoadLibraryExW_Hook(LPCWSTR lpLibFileName,
                                   HANDLE hFile,
                                   DWORD dwFlags) {
    HMODULE module = LoadLibraryExW_Original(lpLibFileName, hFile, dwFlags);
    if (module && !((ULONG_PTR)module & 3) && !g_explorerPatcherInitialized) {
        if (IsExplorerPatcherModule(module)) {
            HookExplorerPatcherSymbols(module);
        }
    }

    return module;
}

void LoadSettings() {
    LPCWSTR animType = Wh_GetStringSetting(L"animationType");
    if (wcscmp(animType, L"none") == 0) {
        g_settings.animationType = -1;
    } else if (wcscmp(animType, L"elastic") == 0) {
        g_settings.animationType = 1;
    } else if (wcscmp(animType, L"bounce") == 0) {
        g_settings.animationType = 2;
    } else if (wcscmp(animType, L"fade") == 0) {
        g_settings.animationType = 3;
    } else if (wcscmp(animType, L"slideFade") == 0) {
        g_settings.animationType = 4;
    } else if (wcscmp(animType, L"overshoot") == 0) {
        g_settings.animationType = 5;
    } else {
        g_settings.animationType = 0;
    }
    Wh_FreeStringSetting(animType);

    g_settings.showSpeedup = Wh_GetIntSetting(L"showSpeedup");
    g_settings.hideSpeedup = Wh_GetIntSetting(L"hideSpeedup");
    g_settings.showDuration = Wh_GetIntSetting(L"showDuration");
    g_settings.hideDuration = Wh_GetIntSetting(L"hideDuration");
    g_settings.frameRate = Wh_GetIntSetting(L"frameRate");
    g_settings.unhideDelay = Wh_GetIntSetting(L"unhideDelay");
    g_settings.hideDelay = Wh_GetIntSetting(L"hideDelay");
    g_settings.oldTaskbarOnWin11 = Wh_GetIntSetting(L"oldTaskbarOnWin11");
    g_settings.edgeDetection = Wh_GetIntSetting(L"edgeDetection");
}

BOOL Wh_ModInit() {
    Wh_Log(L">");

    LoadSettings();

    // Baseline for DisplayChangedSinceLastSlide, so the first slide after a
    // display change is caught too.
    g_lastDisplaySignature = GetDisplaySignature();

    g_winVersion = GetExplorerVersion();
    if (g_winVersion == WinVersion::Unsupported) {
        Wh_Log(L"Unsupported Windows version");
        return FALSE;
    }

    if (g_settings.oldTaskbarOnWin11) {
        bool hasWin10Taskbar = g_winVersion < WinVersion::Win11_24H2;

        if (g_winVersion >= WinVersion::Win11) {
            g_winVersion = WinVersion::Win10;
        }

        if (hasWin10Taskbar && !HookTaskbarSymbols()) {
            return FALSE;
        }
    } else if (!HookTaskbarSymbols()) {
        return FALSE;
    }

    if (!HandleLoadedExplorerPatcher()) {
        Wh_Log(L"HandleLoadedExplorerPatcher failed");
        return FALSE;
    }

    HMODULE kernelBaseModule = GetModuleHandle(L"kernelbase.dll");

    auto pKernelBaseLoadLibraryExW = (decltype(&LoadLibraryExW))GetProcAddress(
        kernelBaseModule, "LoadLibraryExW");
    WindhawkUtils::Wh_SetFunctionHookT(pKernelBaseLoadLibraryExW,
                                       LoadLibraryExW_Hook,
                                       &LoadLibraryExW_Original);

    auto pKernelBaseGetTickCount = (decltype(&GetTickCount))GetProcAddress(
        kernelBaseModule, "GetTickCount");
    WindhawkUtils::Wh_SetFunctionHookT(
        pKernelBaseGetTickCount, GetTickCount_Hook, &GetTickCount_Original);

    auto pKernelBaseSleep =
        (decltype(&Sleep))GetProcAddress(kernelBaseModule, "Sleep");
    WindhawkUtils::Wh_SetFunctionHookT(pKernelBaseSleep, Sleep_Hook,
                                       &Sleep_Original);

    HMODULE user32Module = GetModuleHandle(L"user32.dll");
    auto pSetTimer =
        (decltype(&SetTimer))GetProcAddress(user32Module, "SetTimer");
    WindhawkUtils::Wh_SetFunctionHookT(pSetTimer, SetTimer_Hook,
                                       &SetTimer_Original);

    TimerInitialize();

    g_initialized = true;

    if (g_settings.edgeDetection) {
        StartEdgeCheckThread();
    }

    return TRUE;
}

void Wh_ModAfterInit() {
    Wh_Log(L">");

    if (!g_explorerPatcherInitialized) {
        HandleLoadedExplorerPatcher();
    }
}

void Wh_ModBeforeUninit() {
    Wh_Log(L">");
    StopSlideAnimations();
}

void Wh_ModUninit() {
    Wh_Log(L">");
    StopEdgeCheckThread();
}

BOOL Wh_ModSettingsChanged(BOOL* bReload) {
    Wh_Log(L">");

    bool prevOldTaskbarOnWin11 = g_settings.oldTaskbarOnWin11;

    LoadSettings();

    if (g_settings.edgeDetection) {
        StartEdgeCheckThread();
    } else {
        StopEdgeCheckThread();
    }

    *bReload = g_settings.oldTaskbarOnWin11 != prevOldTaskbarOnWin11;

    return TRUE;
}
