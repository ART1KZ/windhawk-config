. "$PSScriptRoot\_helpers.ps1"
. "$RepoRoot\scripts\Windhawk.Common.ps1"

$restore = "$RepoRoot\scripts\restore.ps1"
function Invoke-Restore {
    param([string[]]$Arguments)
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $restore @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

function New-SyntheticBackup {
    # Minimal backup: one x86-only mod (32-bit DLL only) and one all-architectures mod.
    $dir = New-TempDir -Prefix 'wh-synth'
    New-Item -ItemType Directory -Force -Path (Join-Path $dir 'Engine\Mods\32'), (Join-Path $dir 'Engine\Mods\64') | Out-Null
    $reg = "Windows Registry Editor Version 5.00`r`n`r`n" +
        "[HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods\only-x86]`r`n`"LibraryFileName`"=`"only-x86_1.0_1.dll`"`r`n`"Architecture`"=`"x86`"`r`n`r`n" +
        "[HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods\all-arch]`r`n`"LibraryFileName`"=`"all-arch_1.0_1.dll`"`r`n`"Architecture`"=`"`"`r`n"
    [IO.File]::WriteAllText((Join-Path $dir 'windhawk.reg'), $reg, [Text.Encoding]::Unicode)
    foreach ($f in 'Engine\Mods\32\only-x86_1.0_1.dll', 'Engine\Mods\32\all-arch_1.0_1.dll', 'Engine\Mods\64\all-arch_1.0_1.dll') {
        Set-Content -LiteralPath (Join-Path $dir $f) -Value 'x'
    }
    return $dir
}

# 1. Native commands that print to stderr (reg.exe success message) don't throw under ErrorActionPreference=Stop
$tmp = New-TempDir -Prefix 'wh-native'
try {
    $headerOnly = Join-Path $tmp 'empty.reg'
    [IO.File]::WriteAllText($headerOnly, "Windows Registry Editor Version 5.00`r`n`r`n", [Text.Encoding]::Unicode)
    $ErrorActionPreference = 'Stop'
    $r = Invoke-NativeCommand -FilePath 'reg.exe' -Arguments @('import', $headerOnly)
    Assert-True ($r.ExitCode -eq 0) "reg import of a header-only file exits 0 without throwing, got $($r.ExitCode)"
}
finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }

# 2. DLL check follows Architecture: x86-only needs only \32, empty needs \32 and \64
$synth = New-SyntheticBackup
try {
    $missing = @(Test-WindhawkBackup -BackupPath $synth)
    Assert-True ($missing.Count -eq 0) "x86-only mod with only a 32-bit DLL is complete, got: $($missing -join ', ')"
    Remove-Item -LiteralPath (Join-Path $synth 'Engine\Mods\64\all-arch_1.0_1.dll')
    $missing = @(Test-WindhawkBackup -BackupPath $synth)
    Assert-True (($missing.Count -eq 1) -and ($missing[0] -eq 'all-arch')) "all-arch mod without 64-bit DLL reported, got: $($missing -join ', ')"

    # 3. Dry run on an incomplete backup: exit 4 and names the mod, before any elevation
    $r = Invoke-Restore @('-BackupPath', $synth, '-DryRun')
    Assert-True ($r.ExitCode -eq 4) "dry run on incomplete backup exits 4, got $($r.ExitCode)"
    Assert-True ($r.Output -match 'all-arch') 'dry run names the mod with a missing DLL'
}
finally { Remove-Item -Recurse -Force $synth -ErrorAction SilentlyContinue }

# 4. Real backup: complete, and the dry run prints the exact commands a real run executes
$tmp = New-TempDir -Prefix 'wh-restore'
try {
    & "$RepoRoot\scripts\backup.ps1" -Destination $tmp | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "backup for restore tests exit 0, got $LASTEXITCODE"
    $missing = @(Test-WindhawkBackup -BackupPath $tmp)
    Assert-True ($missing.Count -eq 0) "real backup complete, missing: $($missing -join ', ')"

    # Trailing backslash must not break path handling
    $r = Invoke-Restore @('-BackupPath', ($tmp + '\'), '-DryRun')
    Assert-True ($r.ExitCode -eq 0) "dry run exit 0, got $($r.ExitCode): $($r.Output)"
    Assert-True ($r.Output -match 'windhawk\.exe"? -exit -wait') 'dry run shows windhawk.exe -exit -wait'
    foreach ($cmd in 'Stop-Service Windhawk', 'reg delete', '\Settings /f', 'reg import', 'robocopy', ' /E ', 'Start-Service Windhawk') {
        Assert-True ($r.Output -match [regex]::Escape($cmd)) "dry run shows '$cmd'"
    }
    Assert-True ($r.Output -notmatch '/MIR') 'restore never mirrors (would delete mods installed after the backup)'
    Assert-True ($r.Output -match 'mod-status mod-task') 'runtime folders excluded on restore too'
}
finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }

# 5. Relative -BackupPath resolves against the PowerShell location
$synth = New-SyntheticBackup
try {
    Push-Location (Split-Path $synth -Parent)
    try {
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Set-Location '$(Split-Path $synth -Parent)'; & '$restore' -BackupPath '.\$(Split-Path $synth -Leaf)' -DryRun; exit `$LASTEXITCODE" 2>&1 | Out-String
        Assert-True ($LASTEXITCODE -eq 0) "relative -BackupPath dry run exit 0, got $LASTEXITCODE`: $out"
    }
    finally { Pop-Location }
}
finally { Remove-Item -Recurse -Force $synth -ErrorAction SilentlyContinue }

# 6. Windhawk not installed: refuse with exit 6
$synth = New-SyntheticBackup
$fakeInstall = New-TempDir -Prefix 'wh-noinstall'
try {
    $r = Invoke-Restore @('-BackupPath', $synth, '-DryRun', '-WindhawkInstallDir', $fakeInstall)
    Assert-True ($r.ExitCode -eq 6) "restore without Windhawk installed exits 6, got $($r.ExitCode)"
}
finally { Remove-Item -Recurse -Force $synth, $fakeInstall -ErrorAction SilentlyContinue }
