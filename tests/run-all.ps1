$ErrorActionPreference = 'Stop'

$tests = Get-ChildItem -Path $PSScriptRoot -Filter '*.Tests.ps1' | Sort-Object Name
foreach ($t in $tests) {
    Write-Host "== $($t.Name)"
    try {
        & $t.FullName
        Write-Host "PASS $($t.Name)"
    }
    catch {
        Write-Host "FAIL $($t.Name): $($_.Exception.Message)"
        exit 1
    }
}
Write-Host "ALL PASS ($($tests.Count) files)"
exit 0
