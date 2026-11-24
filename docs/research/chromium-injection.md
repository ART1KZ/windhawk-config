# Why some apps had no Windhawk mods (Chromium and Electron)

Complaint: "в winhawk анимации у нас есть но почему то не на все приложения работает" (the animations work, but not in every app).
Date: 2026-11-24. Windhawk 1.7.3, Windows 11 build 26300.9974.

## What was missing

Open app windows, and whether `windhawk.dll` and `local@windows-animations-drr` were loaded in their process:

| App | Engine | Why |
| --- | --- | --- |
| Explorer, AyuGram (Qt), Everything, Notepad | yes | — |
| Edge, Discord, Claude, ChatGPT (all Chromium/Electron) | no | this note |
| Steam (`steamwebhelper.exe`) | no | Windhawk's built-in games list has `?:\Program Files (x86)\Steam\*` (by design, `InjectIntoGames=0`) |
| Happ | no | the user's own exclusion list (`Happ.exe`) |

## Root cause

Windhawk injects a process in one of two ways (`src/windhawk/engine` at tag `v1.7.3`):

1. **At launch.** Every process with the engine hooks `CreateProcessInternalW` (`new_process_injector.cpp`) and injects the child before it runs. Explorer's engine is 64-bit.
2. **Later, by scanning.** The service's 32-bit session manager walks all processes with `NtGetNextProcess` (`all_processes_injector.cpp`). This covers processes that were running when Windhawk started or restarted, and processes whose parent has no engine (for example the terminals in the exclusion list).

Way 2 always fails for Chromium and Electron. `DllInject` calls `VirtualAllocEx(hProcess, nullptr, ...)` for the shellcode (`dll_inject.cpp:759–762`). A 32-bit (WOW64) caller can only get memory below 4 GB in a 64-bit target. Chromium and Electron processes reserve that whole range:

| Process | Free below 4 GB | Reserved below 4 GB |
| --- | ---: | ---: |
| msedge, claude, Discord, ChatGPT | 0 MB (largest gap 44 KB) | 4095 MB |
| Notepad, AyuGram | 4095 MB | 0 MB |

The service log at `LoggingVerbosity=2` shows the result for each of these processes:

```
Error handling a new process 17780: engine\dll_inject.cpp(762) ... 80070008
```

`0x80070008` is `ERROR_NOT_ENOUGH_MEMORY`. The service enumerates each process only once, so it never retries.

So a Chromium or Electron app gets mods only if it was launched from a process that already had the engine. Every Windhawk service restart unloads the engine everywhere, and the scan cannot bring it back into these apps. On 2026-11-24 Edge, Discord, Claude and ChatGPT were started between 15:27 and 17:08; the service restarted at 18:31 (the `mod-status` folder keeps the start time of each session), and from then on none of them had mods.

## Checks that ruled other causes out

- Process and thread DACLs grant SYSTEM full access. Mitigation policies (`MicrosoftSignedOnly`, dynamic code, CET) do not explain the split: Claude and Discord have CET off and are still skipped.
- `LoadLibraryW(windhawk.dll)` from a 64-bit remote thread succeeds in a running Edge. The DLL itself is not blocked.
- Code Integrity blocks `windhawk.dll` only in Edge's sandboxed renderers (signature policy). Those processes have no top-level windows.
- MacType is loaded both in processes that have the engine and in those that don't.
- A test Edge with a separate profile, launched through Explorer, got `windhawk.dll` and the animation mod. The same Edge launched from PowerShell (excluded from Windhawk) did not.

## What to do

- After any Windhawk service restart (changing the process exclusion list, `restore.ps1`, a Windhawk update), relaunch Chromium and Electron apps from Start or the taskbar. Apps started from a terminal in the exclusion list never get mods.
- `scripts\check-injection.ps1` lists open windows without the engine or the mod and says which ones need a relaunch.
- Upstream fix (not in Windhawk `main` as of 2026-11-24, no issue filed yet): allocate and write the shellcode through the 64-bit syscalls that `dll_inject.cpp` already uses for `NtCreateThreadEx64` and `NtQueueApcThread64` (wow64pp), or inject from the bundled `windhawk-x64-helper.exe`, so the address is not limited to 4 GB.
