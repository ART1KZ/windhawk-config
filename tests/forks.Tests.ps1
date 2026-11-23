. "$PSScriptRoot\_helpers.ps1"

$forks = 'windows-animations-drr', 'taskbar-autohide-instant-show-timing', 'slick-window-arrangement-vsync', 'taskbar-dock-animation-precise', 'taskbar-auto-hide-when-maximized-fg'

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

# check-mod.ps1 links like Windhawk: an undefined external function is a failure, not "OK"
$bad = New-TempDir -Prefix 'wh-bad'
try {
    $badFile = Join-Path $bad 'unlinked.wh.cpp'
    Set-Content -LiteralPath $badFile -Value "// ==WindhawkMod==`n// @id unlinked-mod`n// @version 1.0`n// @architecture x86-64`n// ==/WindhawkMod==`nextern `"C`" int NotDefinedAnywhere(int);`nBOOL Wh_ModInit() { return NotDefinedAnywhere(1) != 0; }"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RepoRoot\scripts\check-mod.ps1" -Path $badFile 2>&1 | Out-Null
    Assert-True ($LASTEXITCODE -ne 0) 'check-mod.ps1 rejects a mod with an undefined external symbol (link step)'

    $archFile = Join-Path $bad 'badarch.wh.cpp'
    Set-Content -LiteralPath $archFile -Value "// ==WindhawkMod==`n// @id badarch-mod`n// @version 1.0`n// @architecture x64`n// ==/WindhawkMod==`nint main( {"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RepoRoot\scripts\check-mod.ps1" -Path $archFile 2>&1 | Out-Null
    Assert-True ($LASTEXITCODE -ne 0) 'check-mod.ps1 rejects an unknown @architecture instead of skipping it'
}
finally { Remove-Item -Recurse -Force $bad -ErrorAction SilentlyContinue }

# Each patch reproduces its fork from upstream with git apply on a default git setup (autocrlf=false)
foreach ($fork in $forks) {
    $dir = Join-Path $RepoRoot "mods\$fork"
    $work = New-TempDir -Prefix 'wh-patch'
    try {
        Copy-Item -LiteralPath (Join-Path $dir 'upstream.wh.cpp') -Destination $work
        Push-Location $work
        try { & git -c core.autocrlf=false apply (Join-Path $dir "$fork.patch") 2>&1 | Out-Null } finally { Pop-Location }
        Assert-True ($LASTEXITCODE -eq 0) "$fork.patch applies to upstream.wh.cpp with core.autocrlf=false"
        $result = if (Test-Path (Join-Path $work "$fork.wh.cpp")) { Join-Path $work "$fork.wh.cpp" } else { Join-Path $work 'upstream.wh.cpp' }
        $same = (Get-FileHash -LiteralPath $result).Hash -eq (Get-FileHash -LiteralPath (Join-Path $dir "$fork.wh.cpp")).Hash
        Assert-True $same "$fork.patch reproduces the fork byte for byte"
    }
    finally { Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue }

    $readme = Join-Path $dir 'README.md'
    Assert-True (Test-Path $readme) "$fork has a README.md"
    Assert-True ([IO.File]::ReadAllText($readme) -match '[0-9a-f]{40}') "$fork README records the full upstream base commit"
}

