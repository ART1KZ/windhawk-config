. "$PSScriptRoot\_helpers.ps1"
. "$RepoRoot\scripts\Windhawk.Common.ps1"

# backup.ps1 produces a UTF-16LE registry export and copies every DLL that the registry references
$tmp = New-TempDir -Prefix 'wh-backup'
try {
    & "$RepoRoot\scripts\backup.ps1" -Destination $tmp
    Assert-True ($LASTEXITCODE -in 0, 2) "backup.ps1 exit code 0 or 2, got $LASTEXITCODE"

    $reg = Join-Path $tmp 'windhawk.reg'
    Assert-True (Test-Path $reg) 'windhawk.reg exists'
    $bom = [IO.File]::ReadAllBytes($reg)[0..1]
    Assert-True ($bom[0] -eq 0xFF -and $bom[1] -eq 0xFE) 'windhawk.reg starts with UTF-16LE BOM FF FE'

    $map = Get-ModLibraryMap -RegFile $reg
    Assert-True ($map.Count -ge 1) 'at least one mod in LibraryFileName map'
    foreach ($modId in $map.Keys) {
        $dll = Join-Path $tmp ("Engine\Mods\64\" + $map[$modId])
        Assert-True (Test-Path $dll) "DLL for $modId copied: $($map[$modId])"
    }
    Assert-True (Test-Path (Join-Path $tmp 'ModsSource')) 'ModsSource copied'
    Assert-True (Test-Path (Join-Path $tmp 'windhawk.ini')) 'windhawk.ini copied'
}
finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}

# Without -Destination, backup.ps1 writes to <repo>\backup (PowerShell 5.1: $PSScriptRoot is empty in param defaults)
$defaultReg = Join-Path $RepoRoot 'backup\windhawk.reg'
$before = if (Test-Path $defaultReg) { (Get-Item $defaultReg).LastWriteTimeUtc } else { [datetime]::MinValue }
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RepoRoot\scripts\backup.ps1" | Out-Null
Assert-True ($LASTEXITCODE -in 0, 2) "backup.ps1 without -Destination exit code 0 or 2, got $LASTEXITCODE"
Assert-True ((Test-Path $defaultReg) -and (Get-Item $defaultReg).LastWriteTimeUtc -gt $before) 'default destination <repo>\backup\windhawk.reg refreshed'

# Find-PersonalData reads UTF-16LE .reg files and finds the current user name
$tmp2 = New-TempDir -Prefix 'wh-pd'
try {
    $file = Join-Path $tmp2 'sample.reg'
    [IO.File]::WriteAllText($file, "Windows Registry Editor Version 5.00`r`n`"path`"=`"C:\\Users\\$($env:USERNAME)\\x`"`r`n", [Text.Encoding]::Unicode)
    $hits = @(Find-PersonalData -Path $tmp2)
    Assert-True ($hits.Count -eq 1) "exactly 1 personal-data hit in UTF-16 file, got $($hits.Count)"

    # A word that merely contains the user name as a substring is not a hit
    $file2 = Join-Path $tmp2 'code.txt'
    [IO.File]::WriteAllText($file2, "x" + $env:USERNAME + "y`n", [Text.UTF8Encoding]::new($false))
    $hits = @(Find-PersonalData -Path $tmp2)
    Assert-True ($hits.Count -eq 1) "substring inside a word is not a hit, got $($hits.Count)"
}
finally {
    Remove-Item -Recurse -Force $tmp2 -ErrorAction SilentlyContinue
}
