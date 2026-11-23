. "$PSScriptRoot\_helpers.ps1"
. "$RepoRoot\scripts\Windhawk.Common.ps1"

# Fresh backup in a temp dir (never touches <repo>\backup)
$tmp = New-TempDir -Prefix 'wh-restore'
try {
    & "$RepoRoot\scripts\backup.ps1" -Destination $tmp | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "backup for restore tests exit 0, got $LASTEXITCODE"

    # 1. A complete backup has no missing DLLs
    $missing = @(Test-WindhawkBackup -BackupPath $tmp)
    Assert-True ($missing.Count -eq 0) "complete backup: no missing DLLs, got: $($missing -join ', ')"

    $entries = @(Get-ModRegistryEntries -RegFile (Join-Path $tmp 'windhawk.reg') | Where-Object LibraryFileName)

    # 2. Removing a 64-bit DLL is reported with its mod id
    $e64 = $entries | Where-Object { $_.Architecture -eq 'x86-64' } | Select-Object -First 1
    Assert-True ($null -ne $e64) 'backup has an x86-64-only mod'
    Remove-Item -LiteralPath (Join-Path $tmp ("Engine\Mods\64\" + $e64.LibraryFileName))
    $missing = @(Test-WindhawkBackup -BackupPath $tmp)
    Assert-True (($missing.Count -eq 1) -and ($missing[0] -eq $e64.ModId)) "missing 64-bit DLL reported as $($e64.ModId), got: $($missing -join ', ')"

    # 3. A mod with empty Architecture (all architectures) also needs its 32-bit DLL
    $eAll = $entries | Where-Object { -not $_.Architecture } | Select-Object -First 1
    Assert-True ($null -ne $eAll) 'backup has an all-architectures mod'
    Remove-Item -LiteralPath (Join-Path $tmp ("Engine\Mods\32\" + $eAll.LibraryFileName))
    $missing = @(Test-WindhawkBackup -BackupPath $tmp)
    Assert-True ($missing -contains $eAll.ModId) "missing 32-bit DLL of $($eAll.ModId) reported"

    # 4. -DryRun on a broken backup refuses (exit 4) without elevating
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RepoRoot\scripts\restore.ps1" -BackupPath $tmp -DryRun 2>&1 | Out-String
    Assert-True ($LASTEXITCODE -eq 4) "dry run on broken backup exits 4, got $LASTEXITCODE"
    Assert-True ($out -match [regex]::Escape($e64.ModId)) 'dry run names the mod with a missing DLL'
}
finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }

# 5. -DryRun on a complete backup prints every step and changes nothing (runs unelevated, so HKLM is untouchable)
$tmp = New-TempDir -Prefix 'wh-restore'
try {
    & "$RepoRoot\scripts\backup.ps1" -Destination $tmp | Out-Null
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RepoRoot\scripts\restore.ps1" -BackupPath $tmp -DryRun 2>&1 | Out-String
    Assert-True ($LASTEXITCODE -eq 0) "dry run exit 0, got $LASTEXITCODE"
    foreach ($step in 'Stop-Service Windhawk', 'reg import', 'robocopy', 'Start-Service Windhawk') {
        Assert-True ($out -match [regex]::Escape($step)) "dry run output mentions '$step'"
    }
    Assert-True ($out -notmatch '/MIR') 'restore never mirrors (would delete mods installed after the backup)'
    Assert-True ((Get-Service Windhawk).Status -eq 'Running') 'Windhawk service still running after dry run'
}
finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
