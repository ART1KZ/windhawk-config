. "$PSScriptRoot\_helpers.ps1"

function Get-ForkSource { param([string]$Fork) Join-Path $RepoRoot "mods\$Fork\$Fork.wh.cpp" }

# --- windows-animations-drr: frame pacing on the compositor clock (Task 4) ---
$wa = [IO.File]::ReadAllText((Get-ForkSource 'windows-animations-drr'))
$waitForClock = [regex]::Match($wa, 'const bool waitForClock\s*=([^;]+);').Groups[1].Value
Assert-True ($waitForClock -ne '') 'windows-animations: waitForClock statement found'
Assert-True ($waitForClock -notmatch 'usingGpuBackend') 'windows-animations: layered GPU frames are clock-paced too (no usingGpuBackend exclusion)'
Assert-True ($waitForClock -match 'reserveGpuFrameSlot') 'windows-animations: composition swap chains keep their DXGI frame-latency pacing'
Assert-True ($wa -match 'static DWORD GetAnimationRefreshHz\(') 'windows-animations: refresh lookup with fixed-rate fallback'
Assert-True ($wa -match 'kRefreshCacheTtlMs') 'windows-animations: refresh rate cached with a TTL'
Assert-True ($wa -match 'CreateThreadpoolTimer' -and $wa -match 'WaitForThreadpoolTimerCallbacks') 'windows-animations: boost released after a linger, timer drained on uninit'
Assert-True ($wa -match 'RefreshBoost::Shutdown\(\)') 'windows-animations: Wh_ModUninit drains pending boost releases'
Assert-True ($wa -notmatch 'wait_\(1, &clockEvent_, 34\)') 'windows-animations: clock wait timeout derived from the refresh rate, not 34 ms'
Assert-True ($wa -match 'if \(!boost_ \|\| !wait_\) return;') 'windows-animations: missing dcomp exports fall back silently'
Assert-True ($wa -notmatch 'DXGIDisableVBlankVirtualization') 'windows-animations: never disables vblank virtualization (process-wide, irreversible)'
