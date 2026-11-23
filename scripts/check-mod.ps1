<#
.SYNOPSIS
    Checks that a Windhawk mod source builds, using Windhawk's own clang, flags and windhawk.lib.
.DESCRIPTION
    Reads @id, @version, @architecture and @compilerOptions from the mod header and compiles AND links
    a throwaway DLL per target architecture (x86 -> i686, x86-64/amd64 -> x86_64, arm64 -> aarch64;
    no @architecture means x86 + x86-64), exactly like Windhawk 1.7.3 does, then deletes it.
    Nothing is installed. Exit 0 = builds; 1 = compile/link error; 2 = bad header or unknown architecture.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [string]$InstallDir,
    # Keep the built DLLs here as <arch>.dll (used by install-fork.ps1) instead of deleting them.
    [string]$OutputDir
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Windhawk.Common.ps1"
if (-not $InstallDir) { $InstallDir = Join-Path $env:ProgramFiles 'Windhawk' }

$compilerDir = Join-Path $InstallDir 'Compiler'
$clang = Join-Path $compilerDir 'bin\clang++.exe'
if (-not (Test-Path -LiteralPath $clang)) { throw "Windhawk compiler not found: $clang" }
$enginePath = 'Engine\1.7.3'
foreach ($line in Get-Content -LiteralPath (Join-Path $InstallDir 'windhawk.ini')) {
    if ($line -match '^\s*EnginePath\s*=\s*(.+?)\s*$') { $enginePath = $Matches[1] }
}
$engineDir = Join-Path $InstallDir $enginePath

$Path = [IO.Path]::GetFullPath($Path)
$source = [IO.File]::ReadAllText($Path)

function Get-HeaderValues {
    param([string]$Key)
    foreach ($m in [regex]::Matches($source, "(?m)^//\s*@$Key\s+(.+?)\s*$")) { $m.Groups[1].Value }
}

$id = @(Get-HeaderValues 'id')[0]
$version = @(Get-HeaderValues 'version')[0]
if (-not $id -or -not $version) { Write-Host "Missing @id or @version in $Path"; exit 2 }

$targets = @{
    'x86'    = @{ Triple = 'i686-w64-mingw32'; Folder = '32' }
    'x86-64' = @{ Triple = 'x86_64-w64-mingw32'; Folder = '64' }
    'amd64'  = @{ Triple = 'x86_64-w64-mingw32'; Folder = '64' }
    'arm64'  = @{ Triple = 'aarch64-w64-mingw32'; Folder = 'arm64' }
}
$arches = @(Get-HeaderValues 'architecture' | ForEach-Object { $_ -split '\s+' } | Where-Object { $_ })
if ($arches.Count -eq 0) { $arches = @('x86', 'x86-64') }
$unknown = @($arches | Where-Object { -not $targets.ContainsKey($_) })
if ($unknown.Count -gt 0) { Write-Host "Unsupported @architecture value(s): $($unknown -join ', ')"; exit 2 }
$compilerOptions = (@(Get-HeaderValues 'compilerOptions') -join ' ')

$keepOutput = [bool]$OutputDir
$outDir = if ($keepOutput) { [IO.Path]::GetFullPath($OutputDir) } else { Join-Path ([IO.Path]::GetTempPath()) ('wh-check-' + [guid]::NewGuid().ToString('N')) }
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$failed = $false
$built = 0
try {
    foreach ($arch in $arches) {
        $t = $targets[$arch]
        $lib = Join-Path $engineDir "$($t.Folder)\windhawk.lib"
        if (-not (Test-Path -LiteralPath $lib)) { Write-Host "windhawk.lib not found for ${arch}: $lib"; $failed = $true; continue }
        $dll = Join-Path $outDir "$arch.dll"
        $clangArgs = @(
            '-std=c++23', '-O2', '-shared', '-DUNICODE', '-D_UNICODE', '-DWINVER=0x0A00', '-D_WIN32_WINNT=0x0A00',
            '-D_WIN32_IE=0x0A00', '-DNTDDI_VERSION=0x0A000008', '-D__USE_MINGW_ANSI_STDIO=0', '-DWH_MOD',
            "-DWH_MOD_ID=L`"$id`"", "-DWH_MOD_VERSION=L`"$version`"", $lib,
            '-x', 'c++', $Path, '-include', 'windhawk_api.h', '-target', $t.Triple,
            '-Wl,--export-all-symbols', '-o', $dll
        )
        $argLine = (($clangArgs | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' ') + ' ' + $compilerOptions

        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $clang
        $psi.Arguments = $argLine
        $psi.WorkingDirectory = $compilerDir
        $psi.UseShellExecute = $false
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardOutput = $true
        $proc = [Diagnostics.Process]::Start($psi)
        $stderr = $proc.StandardError.ReadToEndAsync()
        $null = $proc.StandardOutput.ReadToEnd()
        $proc.WaitForExit()
        $errText = $stderr.Result

        if ($proc.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $dll)) {
            $failed = $true
            Write-Host "FAIL $id ($arch): clang exit code $($proc.ExitCode)"
            Write-Host (($errText -split "`n" | Select-Object -Last 25) -join "`n")
        }
        else {
            $built++
            $warnings = @($errText -split "`n" | Where-Object { $_ -match 'warning:' }).Count
            Write-Host "OK   $id ($arch), warnings: $warnings"
        }
    }
}
finally { if (-not $keepOutput) { Remove-Item -Recurse -Force -LiteralPath $outDir -ErrorAction SilentlyContinue } }
if ($failed -or $built -eq 0) { exit 1 }
exit 0
