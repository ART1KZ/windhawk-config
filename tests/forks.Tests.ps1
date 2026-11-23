. "$PSScriptRoot\_helpers.ps1"

$forks = 'windows-animations-drr', 'taskbar-autohide-instant-show-timing', 'slick-window-arrangement-vsync', 'taskbar-dock-animation-precise'

function Get-ForkSource {
    param([string]$Fork)
    Join-Path $RepoRoot "mods\$Fork\$Fork.wh.cpp"
}

function Get-HeaderValue {
    param([string]$Source, [string]$Key)
    $m = [regex]::Match($Source, "(?m)^//\s*@$Key\s+(.+?)\s*$")
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

foreach ($fork in $forks) {
    $path = Get-ForkSource $fork
    Assert-True (Test-Path $path) "$fork source exists"
    $src = [IO.File]::ReadAllText($path)
    Assert-True ((Get-HeaderValue $src 'id') -eq $fork) "$fork @id equals folder name"
    Assert-True ((Get-HeaderValue $src 'version') -match '-fork\.\d+$') "$fork @version ends with -fork.N"
    Assert-True (Test-Path (Join-Path $RepoRoot "mods\$fork\upstream.wh.cpp")) "$fork upstream.wh.cpp exists"
    Assert-True (Test-Path (Join-Path $RepoRoot "mods\$fork\$fork.patch")) "$fork patch exists"

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RepoRoot\scripts\check-mod.ps1" -Path $path | Out-Host
    Assert-True ($LASTEXITCODE -eq 0) "$fork compiles with the Windhawk compiler (check-mod.ps1 exit 0, got $LASTEXITCODE)"
}

# check-mod.ps1 must really compile: a syntax error is rejected
$bad = New-TempDir -Prefix 'wh-bad'
try {
    $badFile = Join-Path $bad 'bad.wh.cpp'
    Set-Content -LiteralPath $badFile -Value "// ==WindhawkMod==`n// @id bad-mod`n// @version 1.0`n// ==/WindhawkMod==`nint main( { return 0 }"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RepoRoot\scripts\check-mod.ps1" -Path $badFile 2>&1 | Out-Null
    Assert-True ($LASTEXITCODE -ne 0) 'check-mod.ps1 rejects a source with a syntax error'
}
finally { Remove-Item -Recurse -Force $bad -ErrorAction SilentlyContinue }
