. "$PSScriptRoot\_helpers.ps1"

# taskbar-auto-hide-when-maximized-fg: in foreground-only mode, shell UI that is not a work window
# (Alt+Tab switcher, the taskbar itself, Start/Search/notification center) is judged by the last work
# window the user was in (if it is still on screen), never by itself.
$src = [IO.File]::ReadAllText((Join-Path $RepoRoot 'mods\taskbar-auto-hide-when-maximized-fg\taskbar-auto-hide-when-maximized-fg.wh.cpp'))
$transient = [regex]::Match($src, '(?s)bool IsShellTransientWindow\(HWND hWnd\) \{.*?\n\}').Value
Assert-True ($transient -ne '') 'autohide: IsShellTransientWindow defined'
Assert-True ($transient -match 'g_altTabViewHwnd' -and $transient -match 'XamlExplorerHostIslandWindow') 'autohide: Alt+Tab switcher is shell UI'
Assert-True ($transient -match 'IsTaskbarWindow\(') 'autohide: the taskbar itself (click, Win+T) is shell UI'
Assert-True ($transient -match 'Windows\.UI\.Core\.CoreWindow') 'autohide: Start/Search/notification center are shell UI'
Assert-True ($transient -notmatch 'GetMultitaskingViewType') 'autohide: no redundant thread-description lookup per evaluation'

$keep = [regex]::Match($src, '(?s)bool ShouldKeepTaskbarShown\(HWND hTaskbarWnd, HMONITOR monitor\) \{.*?\n\}').Value
$fgBranch = [regex]::Match($keep, '(?s)if \(g_settings\.foregroundWindowOnly\) \{.*?\n    \}').Value
Assert-True ($fgBranch -match 'IsShellTransientWindow\(' -and $fgBranch -match 'g_lastWorkForegroundWnd') 'autohide: shell UI judged by the last work window, inside the foreground-only branch'
Assert-True ($fgBranch -match 'IsIconic\(' -and $fgBranch -match 'IsWindowVisible\(') 'autohide: a minimized or vanished last window means "show the taskbar"'
$multitaskingAt = $keep.IndexOf('g_multitaskingViewHwnd')
$fgAt = $keep.IndexOf('if (g_settings.foregroundWindowOnly)')
Assert-True ($multitaskingAt -ge 0 -and $multitaskingAt -lt $fgAt) 'autohide: the Win+Tab "always show" rule is checked before the foreground-only branch'
Assert-True ($src -notmatch 'keepShown = keptShown;') 'autohide: no call-site override of upstream decisions (Win+Tab, mode=never)'

# fork.2: a foreground that is not a work window (NULL, invisible, WS_EX_NOACTIVATE, shell-cloaked,
# ForegroundStaging, shell UI) never decides "keep shown" by itself: the last work window decides.
Assert-True ($transient -match 'ForegroundStaging') 'autohide: the invisible Alt+Tab staging window is shell UI'
$work = [regex]::Match($src, '(?s)bool IsWorkForegroundWindow\(HWND hWnd\) \{.*?\n\}').Value
Assert-True ($work -ne '') 'autohide: IsWorkForegroundWindow defined'
Assert-True ($work -match 'return hWnd &&') 'autohide: a NULL foreground is not a work window'
Assert-True ($work -match '!IsShellTransientWindow\(hWnd\)') 'autohide: shell UI is not a work window'
Assert-True ($work -match 'IsWindowVisible\(hWnd\)') 'autohide: an invisible foreground (tray menu owner, helper) is not a work window'
Assert-True ($work -match 'WS_EX_NOACTIVATE') 'autohide: a no-activate foreground is not a work window'
Assert-True ($work -match 'GetWindowCloakedValue\(hWnd\) & ~DWM_CLOAKED_APP\) == 0') 'autohide: only an app cloak (switch animation) keeps a window a work window'
Assert-True ($fgBranch -match 'if \(!IsWorkForegroundWindow\(hForegroundWnd\)\) \{') 'autohide: every non-work foreground goes to the last-work-window fallback'
Assert-True ($fgBranch -match '(?s)\} else \{\s*g_lastWorkForegroundWnd = hForegroundWnd;\s*\}') 'autohide: only a work window is remembered as the last work window'
Assert-True (([regex]::Matches($fgBranch, 'g_lastWorkForegroundWnd = ')).Count -eq 1) 'autohide: no other path overwrites the last work window'
Assert-True ($fgBranch -match 'IsWindowThreadInMenuMode\(hForegroundWnd\)') 'autohide: an open tray-icon menu keeps the taskbar under it'
Assert-True ($fgBranch -match '/\*ignoreAppCloak=\*/true') 'autohide: the foreground window is judged by geometry while app-cloaked'
$canHide = [regex]::Match($src, '(?s)bool CanHideTaskbarForWindow\(.*?\n\}').Value
Assert-True ($canHide -match 'bool ignoreAppCloak = false' -and $canHide -match 'IsWindowCloaked\(hWnd\)') 'autohide: CanHideTaskbarForWindow keeps the full cloak check by default'
Assert-True ($keep -match 'CanHideTaskbarForWindow\(hWnd, monitor, &monitorInfo, &taskbarRect\);') 'autohide: non-foreground mode keeps the full cloak check (other virtual desktops)'

# fork.2: a kept-shown taskbar is re-checked periodically in foreground-only mode.
$recheck = [regex]::Match($src, '(?s)void UpdateKeptShownRecheckTimer\(HWND hWnd, bool keptShown\) \{.*?\n\}').Value
Assert-True ($recheck -match 'g_settings\.foregroundWindowOnly' -and $recheck -match 'SetTimer\(hWnd, kForkRecheckKeptShownTimer' -and $recheck -match 'KillTimer\(hWnd, kForkRecheckKeptShownTimer\)') 'autohide: re-check timer armed only while kept shown in foreground-only mode'
Assert-True (([regex]::Matches($src, 'UpdateKeptShownRecheckTimer\(hWnd, keepShown\);')).Count -eq 2) 'autohide: both the primary and secondary taskbars arm/stop the re-check timer'
Assert-True (([regex]::Matches($src, '(?s)Msg == WM_TIMER && wParam == kForkRecheckKeptShownTimer\) \{\s*//[^\n]*\n\s*KillTimer\(hWnd, kForkRecheckKeptShownTimer\);\s*PostMessage\(hWnd, g_updateTaskbarStateRegisteredMsg, FALSE, 0\);')).Count -eq 2) 'autohide: the re-check timer re-evaluates both taskbar kinds'

# fork.2: restarting the WinEvent thread (settings change) does not leave a stale coalescing timer id.
$hookThread = [regex]::Match($src, '(?s)DWORD WINAPI WinEventHookThread\(LPVOID lpThreadParameter\) \{.*?\n\}').Value
$loopEnd = $hookThread.IndexOf('DispatchMessage(&msg);')
$resetAt = $hookThread.LastIndexOf('g_pendingEventsTimer = 0;')
Assert-True ($hookThread -match '(?s)^[^\n]*\{\s*//[^\n]*\n\s*//[^\n]*\n\s*g_pendingEventsTimer = 0;') 'autohide: the hook thread starts without a stale pending timer'
Assert-True ($loopEnd -ge 0 -and $resetAt -gt $loopEnd -and $hookThread -match 'KillTimer\(nullptr, g_pendingEventsTimer\);') 'autohide: the hook thread clears its pending timer on exit'

# fork.2: unloading releases taskbars kept shown while the hooks still work.
$beforeUninit = [regex]::Match($src, '(?s)void Wh_ModBeforeUninit\(\) \{.*?\n\}').Value
Assert-True ($beforeUninit -match 'g_unloading = true;' -and $beforeUninit -match 'SendMessageTimeout\(hTaskbarWnd, g_updateTaskbarStateRegisteredMsg' -and $beforeUninit -match 'SMTO_ABORTIFHUNG') 'autohide: Wh_ModBeforeUninit re-evaluates every taskbar in unloading mode'
Assert-True (([regex]::Matches($src, 'bool keepShown = !g_unloading && ShouldKeepTaskbarShown\(hWnd, monitor\);')).Count -eq 2) 'autohide: in unloading mode both taskbar kinds are released'

. "$RepoRoot\scripts\Windhawk.Common.ps1"
Assert-True ((Get-ForkOrigins)['taskbar-auto-hide-when-maximized-fg'] -eq 'taskbar-auto-hide-when-maximized') 'autohide: fork registered with install-fork.ps1'
# Review fix: tray menus that are not standard Windows menus (Qt, WPF) keep the taskbar shown too
Assert-True ($src -match '(?s)bool IsWindowThreadInMenuMode\(.*?EnumThreadWindows\(.*?WS_POPUP') 'auto-hide-fg: a visible popup of the invisible foreground''s thread counts as an open menu'
Assert-True ($src -match '(?s)else if \(IsPopupMenuWindow\(hForegroundWnd\)\) \{.*?return IsTaskbarOnScreen\(') 'auto-hide-fg: a popup menu in front leaves the taskbar as it is (hidden under an app context menu, shown under a tray menu)'

# fork.3: a flashing taskbar button (FlashWindowEx) doesn't make Explorer keep the taskbar shown.
$permit = [regex]::Match($src, '(?s)BOOL WINAPI CTaskListWnd_PermitAutoHide_Hook\(void\* pThis\) \{.*?\n\}').Value
$flashing = [regex]::Match($src, '(?s)BOOL WINAPI CTaskBtnGroup_IsFlashing_Hook\(void\* pThis\) \{.*?\n\}').Value
Assert-True ($permit -match 'g_permitAutoHideThreadId\.exchange\(threadId\)' -and $permit -match 'g_permitAutoHideThreadId = prevThreadId;') 'autohide: the "not flashing" answer is scoped to the PermitAutoHide call'
Assert-True ($flashing -match 'g_permitAutoHideThreadId == GetCurrentThreadId\(\)' -and $flashing -match 'return FALSE;' -and $flashing -match 'CTaskBtnGroup_IsFlashing_Original\(pThis\)') 'autohide: outside PermitAutoHide the buttons still report flashing (highlight kept)'
Assert-True ($flashing -match '!g_unloading') 'autohide: unloading restores the native flashing behaviour'
Assert-True ($src -match '(?s)CTaskListWnd::PermitAutoHide\(void\)\)"\},\s*&CTaskListWnd_PermitAutoHide_Original,\s*CTaskListWnd_PermitAutoHide_Hook,\s*true,') 'autohide: the PermitAutoHide hook is optional'
Assert-True ($src -match '(?s)CTaskBtnGroup::IsFlashing\(void\)\)"\},\s*&CTaskBtnGroup_IsFlashing_Original,\s*CTaskBtnGroup_IsFlashing_Hook,\s*true,') 'autohide: the IsFlashing hook is optional'
