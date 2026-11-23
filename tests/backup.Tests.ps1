. "$PSScriptRoot\_helpers.ps1"
. "$RepoRoot\scripts\Windhawk.Common.ps1"

function New-RepoCopy {
    # Throwaway git repo containing a copy of scripts/, so tests never touch the real repo.
    $dir = New-TempDir -Prefix 'wh-repo'
    Copy-Item -Recurse -LiteralPath (Join-Path $RepoRoot 'scripts') -Destination $dir
    & git -C $dir init -q -b main
    & git -C $dir add -A
    & git -C $dir commit -q -m init
    return $dir
}

# 1. Real Windhawk: UTF-16LE registry export, every referenced DLL copied, no personal data (exit 0)
$tmp = New-TempDir -Prefix 'wh-backup'
try {
    & "$RepoRoot\scripts\backup.ps1" -Destination $tmp
    Assert-True ($LASTEXITCODE -eq 0) "backup.ps1 exit code 0 (2 means personal data found), got $LASTEXITCODE"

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
finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }

# 2. Runtime folders mod-status and mod-task are never copied (fake Windhawk install)
$fake = New-TempDir -Prefix 'wh-fake'
$tmp = New-TempDir -Prefix 'wh-backup'
try {
    $appData = Join-Path $fake 'data'
    foreach ($d in 'ModsSource', 'Engine\Mods\64', 'Engine\ModsWritable\mod-status', 'Engine\ModsWritable\mod-task', 'Engine\ModsWritable\mod-storage') {
        New-Item -ItemType Directory -Force -Path (Join-Path $appData $d) | Out-Null
    }
    Set-Content -LiteralPath (Join-Path $appData 'Engine\ModsWritable\warning.txt') -Value 'keep'
    Set-Content -LiteralPath (Join-Path $appData 'Engine\ModsWritable\mod-status\1_2_3_m') -Value 'x'
    Set-Content -LiteralPath (Join-Path $appData 'Engine\ModsWritable\mod-task\1_2_3_m') -Value 'x'
    Set-Content -LiteralPath (Join-Path $appData 'ModsSource\m.wh.cpp') -Value '// m'
    # %TEMP% stays unexpanded in the file, so the ini (copied into the backup) holds no user name.
    $iniAppData = '%TEMP%\' + (Split-Path $fake -Leaf) + '\data'
    Assert-True ([Environment]::ExpandEnvironmentVariables($iniAppData) -eq $appData) 'fake AppDataPath expands to the fake data dir'
    Set-Content -LiteralPath (Join-Path $fake 'windhawk.ini') -Value "[Storage]`r`nPortable=0`r`nAppDataPath=$iniAppData`r`nRegistryKey=HKLM\SOFTWARE\Windhawk"

    & "$RepoRoot\scripts\backup.ps1" -Destination $tmp -WindhawkInstallDir $fake
    Assert-True ($LASTEXITCODE -eq 0) "backup of fake install exit 0, got $LASTEXITCODE"
    Assert-True (Test-Path (Join-Path $tmp 'Engine\ModsWritable\warning.txt')) 'ModsWritable\warning.txt copied'
    Assert-True (-not (Test-Path (Join-Path $tmp 'Engine\ModsWritable\mod-status'))) 'mod-status not copied'
    Assert-True (-not (Test-Path (Join-Path $tmp 'Engine\ModsWritable\mod-task'))) 'mod-task not copied'
    Assert-True (Test-Path (Join-Path $tmp 'ModsSource\m.wh.cpp')) 'ModsSource from fake install copied'
}
finally {
    Remove-Item -Recurse -Force $tmp, $fake -ErrorAction SilentlyContinue
}

# 3. Default destination (<repo>\backup) works under Windows PowerShell 5.1 and -Commit commits only the backup
$repo = New-RepoCopy
try {
    Set-Content -LiteralPath (Join-Path $repo 'other.txt') -Value 'staged but unrelated'
    & git -C $repo add other.txt
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'scripts\backup.ps1') -Commit | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "backup.ps1 -Commit with default destination exit 0, got $LASTEXITCODE"
    Assert-True (Test-Path (Join-Path $repo 'backup\windhawk.reg')) 'default destination <repo>\backup used'
    $files = @(& git -C $repo show --name-only --format= HEAD)
    Assert-True ($files -contains 'backup/windhawk.reg') 'backup committed'
    Assert-True (-not ($files -contains 'other.txt')) 'unrelated staged file not committed'
}
finally { Remove-Item -Recurse -Force $repo -ErrorAction SilentlyContinue }

# 4. -Commit with a destination outside the repo is refused instead of silently not committing
$repo = New-RepoCopy
$outside = New-TempDir -Prefix 'wh-outside'
try {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'scripts\backup.ps1') -Destination $outside -Commit | Out-Null
    Assert-True ($LASTEXITCODE -eq 3) "-Commit with outside destination exits 3, got $LASTEXITCODE"
    Assert-True (-not (Test-Path (Join-Path $outside 'windhawk.reg'))) 'nothing written when refused'
}
finally { Remove-Item -Recurse -Force $repo, $outside -ErrorAction SilentlyContinue }

# 5. Find-PersonalData reads UTF-16LE .reg files and ignores the name inside longer words
$tmp2 = New-TempDir -Prefix 'wh-pd'
try {
    $file = Join-Path $tmp2 'sample.reg'
    [IO.File]::WriteAllText($file, "Windows Registry Editor Version 5.00`r`n`"path`"=`"C:\\Users\\$($env:USERNAME)\\x`"`r`n", [Text.Encoding]::Unicode)
    $hits = @(Find-PersonalData -Path $tmp2)
    Assert-True ($hits.Count -eq 1) "exactly 1 personal-data hit in UTF-16 file, got $($hits.Count)"

    $file2 = Join-Path $tmp2 'code.txt'
    [IO.File]::WriteAllText($file2, "x" + $env:USERNAME + "y`n", [Text.UTF8Encoding]::new($false))
    $hits = @(Find-PersonalData -Path $tmp2)
    Assert-True ($hits.Count -eq 1) "substring inside a word is not a hit, got $($hits.Count)"
}
finally { Remove-Item -Recurse -Force $tmp2 -ErrorAction SilentlyContinue }
