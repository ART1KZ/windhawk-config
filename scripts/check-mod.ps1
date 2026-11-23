<#
.SYNOPSIS
    Checks that a Windhawk mod source compiles, using Windhawk's own clang and compile flags.
.DESCRIPTION
    Reads @id, @version, @architecture and @compilerOptions from the mod header and runs
    clang++ -fsyntax-only once per target architecture (x86 -> i686, x86-64 -> x86_64;
    no @architecture means both). Nothing is installed or written. Exit 0 = compiles.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [string]$CompilerDir
)
$ErrorActionPreference = 'Stop'
if (-not $CompilerDir) { $CompilerDir = Join-Path $env:ProgramFiles 'Windhawk\Compiler' }
$clang = Join-Path $CompilerDir 'bin\clang++.exe'
if (-not (Test-Path -LiteralPath $clang)) { throw "Windhawk compiler not found: $clang" }

$Path = [IO.Path]::GetFullPath($Path)
$source = [IO.File]::ReadAllText($Path)

function Get-HeaderValues {
    param([string]$Key)
    foreach ($m in [regex]::Matches($source, "(?m)^//\s*@$Key\s+(.+?)\s*$")) { $m.Groups[1].Value }
}

$id = @(Get-HeaderValues 'id')[0]
$version = @(Get-HeaderValues 'version')[0]
if (-not $id -or -not $version) { Write-Host "Missing @id or @version in $Path"; exit 2 }

$targetByArch = @{ 'x86' = 'i686-w64-mingw32'; 'x86-64' = 'x86_64-w64-mingw32' }
$arches = @(Get-HeaderValues 'architecture' | ForEach-Object { $_ -split '\s+' } | Where-Object { $_ })
if ($arches.Count -eq 0) { $arches = @('x86', 'x86-64') }
$compilerOptions = (@(Get-HeaderValues 'compilerOptions') -join ' ')

function ConvertTo-Arg {
    # Quote one argument for the Windows command line (CommandLineToArgvW rules).
    param([string]$Value)
    if ($Value -notmatch '[\s"]') { return $Value }
    return '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

$failed = $false
foreach ($arch in $arches) {
    $target = $targetByArch[$arch]
    if (-not $target) { Write-Host "Skipping unsupported architecture '$arch'"; continue }
    $args = @(
        '-std=c++23', '-O2', '-DUNICODE', '-D_UNICODE', '-DWINVER=0x0A00', '-D_WIN32_WINNT=0x0A00',
        '-D_WIN32_IE=0x0A00', '-DNTDDI_VERSION=0x0A000008', '-D__USE_MINGW_ANSI_STDIO=0', '-DWH_MOD',
        "-DWH_MOD_ID=L`"$id`"", "-DWH_MOD_VERSION=L`"$version`"",
        '-x', 'c++', $Path, '-include', 'windhawk_api.h', '-target', $target,
        '-fsyntax-only', '-Wno-unused-command-line-argument'
    )
    $argLine = (($args | ForEach-Object { ConvertTo-Arg $_ }) -join ' ') + ' ' + $compilerOptions

    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $clang
    $psi.Arguments = $argLine
    $psi.WorkingDirectory = $CompilerDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardOutput = $true
    $proc = [Diagnostics.Process]::Start($psi)
    $stderr = $proc.StandardError.ReadToEndAsync()
    $stdout = $proc.StandardOutput.ReadToEnd()
    $proc.WaitForExit()
    $errText = $stderr.Result

    if ($proc.ExitCode -ne 0) {
        $failed = $true
        Write-Host "FAIL $id ($arch):"
        Write-Host (($errText -split "`n" | Where-Object { $_ -match 'error' } | Select-Object -First 20) -join "`n")
    }
    else {
        $warnings = @($errText -split "`n" | Where-Object { $_ -match 'warning:' }).Count
        Write-Host "OK   $id ($arch), warnings: $warnings"
    }
    if ($stdout) { Write-Verbose $stdout }
}
if ($failed) { exit 1 }
exit 0
