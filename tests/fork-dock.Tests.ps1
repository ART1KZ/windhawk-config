. "$PSScriptRoot\_helpers.ps1"

# --- taskbar-dock-animation-precise fork.2 (review 2026-12) ---
$dock = [IO.File]::ReadAllText((Join-Path $RepoRoot 'mods\taskbar-dock-animation-precise\taskbar-dock-animation-precise.wh.cpp'))
$render = [regex]::Match($dock, '(?s)void OnCompositionTargetRendering\(winrt::Windows::Foundation::IInspectable const&,\s*winrt::Windows::Foundation::IInspectable const&\) \{.*?\r?\n\}\r?\n').Value
Assert-True ($render -ne '') 'dock: OnCompositionTargetRendering found'

# 1. One ApplyAnimation per frame (the dirty check no longer applies a second lerp step with the same dt)
Assert-True ([regex]::Matches($render, 'ApplyAnimation\(').Count -eq 1) 'dock: ApplyAnimation called exactly once per frame'

# 2. Render loop idles when nothing moves; pointer exit restarts it for the fade-out
Assert-True ($dock -match 'bool ApplyAnimation\(double mouseX, DockAnimationContext& ctx, double intensity, double dtSec\) \{') 'dock: ApplyAnimation reports whether anything still moves'
$apply = [regex]::Match($dock, '(?s)bool ApplyAnimation\(double mouseX, DockAnimationContext& ctx, double intensity, double dtSec\) \{.*?\r?\n\}\r?\n').Value
Assert-True ($apply -match 'return moving;' -and $apply -match 'std::abs\(targetScale - ctx\.icons\[i\]\.state\.waveScale\)') 'dock: convergence of every icon is checked'
Assert-True ($render -match 'bool moving = ApplyAnimation\(' -and $render -match '(?s)if \(!moving && !bouncePending && g_isMouseInside && currentIntensity >= 1\.0\).*?CompositionTarget::Rendering\(g_renderingToken\)') 'dock: idle exit unsubscribes Rendering once everything reached its target'
Assert-True ($render -match 'bool bouncePending = !g_settings\.disableBounce && !g_isBouncing;') 'dock: idle waits for a pending bounce'
$exited = [regex]::Match($dock, '(?s)void OnTaskbarPointerExited\(void\* pThis_key\) \{.*?\r?\n\}\r?\n').Value
Assert-True ($exited -match 'g_isRenderingHooked\.exchange\(true\)' -and $exited -match 'CompositionTarget::Rendering\(OnCompositionTargetRendering\)') 'dock: pointer exit restarts an idle loop so icons shrink back'
$moved = [regex]::Match($dock, '(?s)void OnTaskbarPointerMoved\(void\* pThis_key, Input::PointerRoutedEventArgs const& args\) \{.*?\r?\n\}\r?\n').Value
Assert-True ($moved -match 'g_isRenderingHooked\.exchange\(true\)') 'dock: pointer move restarts an idle loop'
Assert-True ($render -match '(?s)if \(ctx\.icons\.empty\(\)\) \{\s*//.*?g_isRenderingHooked\.exchange\(false\)') 'dock: no per-frame tree rescan when there are no icons'

# 3. Stale context after a recreated TaskbarFrame at the same address is rebuilt
Assert-True ($dock -match 'existing->second\.taskbarFrame\.get\(\) != element') 'dock: context rebuilt when its frame is dead or a different object'
Assert-True ($dock -notmatch 'if \(g_contexts\.find\(pThis\) == g_contexts\.end\(\)\) \{') 'dock: no find-only context check'

# 4. Geometry measured without the mod's own transforms
Assert-True ($dock -match 'static double MeasureLayoutX\(FrameworkElement const& e, FrameworkElement const& frame\)') 'dock: layout-position helper present'
Assert-True ($dock -notmatch 'TransformPoint\(\{0, 0\}\)') 'dock: no raw TransformPoint({0,0}) that includes the own RenderTransform'
Assert-True ([regex]::Matches($dock, 'MeasureLayoutX\(').Count -ge 4) 'dock: both rebase and setup measure via MeasureLayoutX'

# 5. Safe uninit on the taskbar XAML thread
Assert-True ($dock -match 'std::atomic<bool> g_unloading') 'dock: unloading flag'
$beforeUninit = [regex]::Match($dock, '(?s)void Wh_ModBeforeUninit\(\) \{.*?\r?\n\}\r?\n').Value
Assert-True ($beforeUninit -match '(?s)^void Wh_ModBeforeUninit\(\) \{\s*Wh_Log\([^\r\n]*\r?\n\s*(//[^\r\n]*\r?\n\s*)*g_unloading = true;') 'dock: unloading flag set first'
Assert-True ($beforeUninit -match '(?s)RunFromWindowThread\(.*?g_isRenderingHooked\.exchange\(false\).*?CompositionTarget::Rendering\(g_renderingToken\).*?g_contexts\.clear\(\)') 'dock: Rendering revoked on the taskbar thread before contexts are cleared'
Assert-True ($beforeUninit -notmatch '(?s)^.*?g_unloading = true;.*?if \(g_isRenderingHooked\.exchange\(false\)\) \{\s*Media::CompositionTarget::Rendering\(g_renderingToken\);.*?HWND hTaskbar') 'dock: no off-thread revoke before reaching the taskbar thread'
foreach ($hook in 'TaskbarFrame_OnPointerMoved_Hook', 'TaskbarFrame_OnPointerExited_Hook') {
    $body = [regex]::Match($dock, "(?s)int WINAPI $hook\(void\* pThis, void\* pArgs\) \{.*?\r?\n\}\r?\n").Value
    Assert-True ($body -match 'if \(g_unloading\)\s*return original\(\);') "dock: $hook passes through while unloading"
}
Assert-True ($render -match '(?s)if \(g_unloading\) \{.*?CompositionTarget::Rendering\(g_renderingToken\)') 'dock: render handler revokes itself while unloading'
Assert-True ($render -match '(?s)if \(it == g_contexts\.end\(\)\) \{.*?CompositionTarget::Rendering\(g_renderingToken\)') 'dock: orphaned key revokes the handler'

# Fork version
Assert-True ($dock -match '// @version\s+1\.9\.2-fork\.2') 'dock: version bumped to fork.2'
