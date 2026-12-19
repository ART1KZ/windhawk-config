. "$PSScriptRoot\_helpers.ps1"

$setup = "$RepoRoot\setup.ps1"
function Invoke-Setup {
    param([string[]]$Arguments)
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 1. The script is downloaded and run by Windows PowerShell 5.1: it must stay ASCII-only
$bytes = [IO.File]::ReadAllBytes($setup)
Assert-True (-not ($bytes | Where-Object { $_ -gt 127 })) 'setup.ps1 is ASCII-only'

# 2. Dry run from this checkout: font check, then the restore dry run, nothing changed
$r = Invoke-Setup @('-Source', $RepoRoot, '-DryRun')
Assert-True ($r.ExitCode -eq 0) "setup dry run exit 0, got $($r.ExitCode): $($r.Output)"
Assert-True ($r.Output -match 'Inter is already installed') "Inter found on this PC: $($r.Output)"
Assert-True ($r.Output -match 'reg import') 'setup dry run shows the restore steps'
Assert-True ($r.Output -match 'Dry run finished') 'setup dry run ends with the restore dry run'

# 3. Windhawk not installed: stop before downloading anything, with exit 6
$fakeInstall = New-TempDir -Prefix 'wh-noinstall'
try {
    $r = Invoke-Setup @('-Source', $RepoRoot, '-DryRun', '-WindhawkInstallDir', $fakeInstall)
    Assert-True ($r.ExitCode -eq 6) "setup without Windhawk exits 6, got $($r.ExitCode)"
    Assert-True ($r.Output -match 'windhawk\.net') 'setup without Windhawk points to windhawk.net'
}
finally { Remove-Item -Recurse -Force $fakeInstall -ErrorAction SilentlyContinue }

# 4. Source without a backup: restore refuses with exit 4
$empty = New-TempDir -Prefix 'wh-nobackup'
try {
    New-Item -ItemType Directory -Path (Join-Path $empty 'scripts') | Out-Null
    Copy-Item "$RepoRoot\scripts\restore.ps1", "$RepoRoot\scripts\Windhawk.Common.ps1" (Join-Path $empty 'scripts')
    $r = Invoke-Setup @('-Source', $empty, '-DryRun', '-SkipFont')
    Assert-True ($r.ExitCode -eq 4) "setup with no backup exits 4, got $($r.ExitCode): $($r.Output)"
}
finally { Remove-Item -Recurse -Force $empty -ErrorAction SilentlyContinue }

# 5. Font install into a temp folder and a test registry key (the real per-user ones stay untouched)
$fontDir = New-TempDir -Prefix 'wh-font'
$fontKey = 'HKCU:\Software\windhawk-config-test\Fonts'
try {
    $r = Invoke-Setup @('-Source', $RepoRoot, '-FontOnly', '-ForceFont', '-FontDir', $fontDir, '-FontRegKey', $fontKey)
    Assert-True ($r.ExitCode -eq 0) "setup with font install exit 0, got $($r.ExitCode): $($r.Output)"
    foreach ($f in 'Inter.ttc', 'InterVariable.ttf', 'InterVariable-Italic.ttf') {
        Assert-True (Test-Path -LiteralPath (Join-Path $fontDir $f)) "font file $f installed"
    }
    $values = Get-ItemProperty -LiteralPath $fontKey
    Assert-True ($values.'Inter & Inter Display (TrueType)' -eq (Join-Path $fontDir 'Inter.ttc')) 'Inter.ttc registered with its full path'
    Assert-True ([bool]$values.'Inter Variable (TrueType)') 'Inter Variable registered'
}
finally {
    Remove-Item -Recurse -Force $fontDir -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force 'HKCU:\Software\windhawk-config-test' -ErrorAction SilentlyContinue
}
