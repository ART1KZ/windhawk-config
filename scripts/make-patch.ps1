<#
.SYNOPSIS
    Writes mods/<fork>/<fork>.patch: the fork's changes against the upstream source it is based on.
.DESCRIPTION
    git diff --no-index upstream.wh.cpp <fork>.wh.cpp. Apply to a newer upstream with
    `git apply --3way` (or `patch -p1`) to carry the fork's fixes forward.
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Fork)
$ErrorActionPreference = 'Stop'

$dir = Join-Path (Split-Path $PSScriptRoot -Parent) "mods\$Fork"
$upstream = Join-Path $dir 'upstream.wh.cpp'
$forkSource = Join-Path $dir "$Fork.wh.cpp"
foreach ($f in $upstream, $forkSource) {
    if (-not (Test-Path -LiteralPath $f)) { throw "Not found: $f" }
}
$patch = Join-Path $dir "$Fork.patch"

Push-Location $dir
try {
    # --output avoids PowerShell 5.1 redirection (UTF-16); autocrlf=false keeps CRLF sources byte-exact.
    & git -c core.autocrlf=false diff --no-index --no-color --output="$Fork.patch" -- upstream.wh.cpp "$Fork.wh.cpp"
    if ($LASTEXITCODE -gt 1) { throw "git diff failed with exit code $LASTEXITCODE" }
}
finally { Pop-Location }
Write-Host "Wrote $patch"
exit 0
