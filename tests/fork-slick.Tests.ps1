. "$PSScriptRoot\_helpers.ps1"

# --- slick-window-arrangement-vsync fork.3 (review 2026-12) ---
$slickPath = Join-Path $RepoRoot 'mods\slick-window-arrangement-vsync\slick-window-arrangement-vsync.wh.cpp'
$slick = [IO.File]::ReadAllText($slickPath)

Assert-True ($slick -match '@version\s+1\.0\.2-fork\.3') 'slick: version bumped to fork.3'

# Pump watchdog: a stalled window thread no longer ends the pump (orphaned slide).
$pump = [regex]::Match($slick, '(?s)static void RunSlideFramePump\(.*?\n\}').Value
Assert-True ($pump -ne '') 'slick: RunSlideFramePump found'
Assert-True ($pump -notmatch '(?s)now - lastProgress > 1000\)\s*\{\s*//[^\n]*\n\s*break;') 'slick: the 1 s stall watchdog does not break out of the pump loop'
Assert-True ($pump -match 'const bool stalled = now - lastProgress > 1000;') 'slick: pump detects a stalled window thread'
Assert-True ($pump -match '(?s)if \(stalled && boosted\) \{\s*boost\(FALSE\);\s*boosted = false;') 'slick: stalled pump releases the DRR boost but keeps waiting'
Assert-True ($pump -match '(?s)if \(stalled\) \{\s*Sleep\(100\);') 'slick: stalled pump wakes up rarely'
Assert-True ($pump -match 'boosted = SUCCEEDED\(boost\(TRUE\)\)') 'slick: boost is taken again when the window thread recovers'
Assert-True ($pump -match 'repostsSinceProgress < 16') 'slick: re-posts to a stalled thread are capped'
Assert-True ($pump -match '(?s)if \(boosted\) \{\s*boost\(FALSE\);') 'slick: boost released on pump exit'
Assert-True ($pump -match 'state->exited = true;') 'slick: pump marks itself exited'
Assert-True ($slick -match 'std::atomic<bool> exited\{false\};') 'slick: pump state has an exited flag'

# OnSlideFrame ends a slide whose pump is gone or that was killed during the frame.
$onFrame = [regex]::Match($slick, '(?s)\nvoid OnSlideFrame\(HWND hWnd\)\s*\{.*?\n\}').Value
Assert-True ($onFrame -ne '') 'slick: OnSlideFrame found'
Assert-True ($onFrame -match '!keepSliding \|\| it->second\.killed \|\| it->second\.FramePumpExited\(\)') 'slick: frame ends the slide when killed meanwhile or when the pump exited'
Assert-True ($onFrame -match '(?s)if \(timer\.killed\) \{\s*return;') 'slick: nested frame of a killed slide is ignored'

# Use-after-free: a kill during SetWindowPos inside SlideNextFrame is deferred.
$kill = [regex]::Match($slick, '(?s)bool KillWindowSlideTimer\(HWND hWnd\)\s*\{.*?\n\}').Value
Assert-True ($kill -match '(?s)if \(it->second\.inFrame\) \{.*?it->second\.Kill\(\);\s*return true;') 'slick: kill while a frame runs is deferred, not erased under SlideNextFrame'
Assert-True ($slick -match '(?s)void Kill\(\) \{\s*killed = true;.*?framePump->stop = true;.*?KillTimer') 'slick: deferred kill stops the pump and the timer at once'
$timerProc = [regex]::Match($slick, '(?s)void CALLBACK WindowSlideTimerProc\(.*?\n\}').Value
Assert-True ($timerProc -match 'OnSlideFrame\(it->first\);') 'slick: timer fallback shares the guarded frame path'
Assert-True ($timerProc -notmatch 'g_winSlideTimers\.erase\(it\)') 'slick: timer fallback does not erase a possibly stale iterator'

# Wh_ModUninit: no unbounded SendMessage / wait on a hung window thread.
$uninit = [regex]::Match($slick, '(?s)void Wh_ModUninit\(\)\s*\{.*?\n\}').Value
Assert-True ($uninit -ne '') 'slick: Wh_ModUninit found'
Assert-True ($uninit -notmatch '\bSendMessage\(') 'slick: uninit does not use an unbounded SendMessage'
Assert-True ($uninit -match 'SendMessageTimeout\(hWnd, g_unsubclassRegisteredMessage, 0, 0,\s*SMTO_ABORTIFHUNG \| SMTO_BLOCK, 500') 'slick: uninit unsubclasses with SendMessageTimeout + SMTO_ABORTIFHUNG'
Assert-True ($uninit -match 'PostMessage\(hWnd, g_unsubclassRegisteredMessage') 'slick: unresponsive window removes its subclass later'
Assert-True ($uninit -match 'GET_MODULE_HANDLE_EX_FLAG_PIN \| GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS') 'slick: DLL pinned while a subclass or hook may still run'
Assert-True ($uninit -match 'for \(int i = 0; i < 10 && g_hookRefCount > 0; i\+\+\)') 'slick: hook ref-count wait is bounded'
Assert-True ($uninit -match '(?s)if \(g_hookRefCount > 0\) \{\s*pinModule = true;') 'slick: a thread still in a hook pins the DLL instead of hanging'
Assert-True ($uninit -match 'g_slideFramePumpThreads') 'slick: uninit still waits for frame pump threads'
Assert-True ($slick -match '(?s)g_uninitializing = true;.*?SendMessageTimeout') 'slick: g_uninitializing set before the unsubclass sends'

Write-Host 'fork-slick tests passed'
