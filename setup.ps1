<#
.SYNOPSIS
    Puts this Windhawk setup (mods, forks, settings) on another PC in one go.
.DESCRIPTION
    For a PC where Windhawk is already installed (https://windhawk.net). No GitHub account needed:

      irm https://raw.githubusercontent.com/ART1KZ/windhawk-config/main/setup.ps1 -OutFile $env:TEMP\wh-setup.ps1; powershell -NoProfile -ExecutionPolicy Bypass -File $env:TEMP\wh-setup.ps1

    1. Checks that Windhawk is installed (exit 6 if not).
    2. Downloads this repository as a ZIP (unless -Source points to a local copy).
    3. Installs the Inter font for the current user if it is missing: the Change More Fonts mod
       uses it. Inter 4.1 from github.com/rsms/inter, checked by SHA-256.
    4. Runs scripts\restore.ps1 on backup\: asks for UAC once, replaces the settings of the mods
       in the backup, keeps other mods. Exit code is restore's (see restore.ps1).
    -DryRun changes nothing and prints what restore would do.
    Keep this file ASCII-only: Windows PowerShell 5.1 reads BOM-less scripts as ANSI.
#>
[CmdletBinding()]
param(
    [string]$Source,
    [switch]$DryRun,
    [switch]$SkipFont,
    [string]$WindhawkInstallDir,
    # For tests: install the font even if present, into this folder and registry key, then stop.
    [switch]$ForceFont,
    [switch]$FontOnly,
    [string]$FontDir,
    [string]$FontRegKey
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem

$RepoZipUrl = 'https://github.com/ART1KZ/windhawk-config/archive/refs/heads/main.zip'
$InterZipUrl = 'https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip'
$InterZipSha256 = '9883FDD4A49D4FB66BD8177BA6625EF9A64AA45899767DDE3D36AA425756B11E'
$InterFonts = [ordered]@{
    'Inter.ttc'                = 'Inter & Inter Display (TrueType)'
    'InterVariable.ttf'        = 'Inter Variable (TrueType)'
    'InterVariable-Italic.ttf' = 'Inter Variable Italic (TrueType)'
}
$SystemFontKeys = @(
    'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts',
    'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
)

function Test-InterInstalled {
    param([string[]]$Keys)
    foreach ($key in $Keys) {
        $props = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
        if ($props -and ($props.PSObject.Properties.Name -match '^Inter\b')) { return $true }
    }
    return $false
}

function Install-Inter {
    param([string]$Dir, [string]$Key, [bool]$Announce)
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('inter-{0}.zip' -f [guid]::NewGuid().ToString('N'))
    try {
        Write-Host "Downloading the Inter font from $InterZipUrl ..."
        Invoke-WebRequest -Uri $InterZipUrl -OutFile $tmp -UseBasicParsing
        $hash = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash
        if ($hash -ne $InterZipSha256) { throw "Inter ZIP checksum mismatch: $hash" }
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
        $zip = [IO.Compression.ZipFile]::OpenRead($tmp)
        try {
            foreach ($file in $InterFonts.Keys) {
                $entry = $zip.Entries | Where-Object { $_.FullName -eq $file }
                if (-not $entry) { throw "$file not found in the Inter ZIP" }
                $dest = Join-Path $Dir $file
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dest, $true)
                New-ItemProperty -LiteralPath $Key -Name $InterFonts[$file] -Value $dest -PropertyType String -Force | Out-Null
            }
        }
        finally { $zip.Dispose() }
        if ($Announce) {
            # Make the fonts usable now, without signing out.
            Add-Type -Namespace WhSetup -Name Font -MemberDefinition @'
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)] public static extern int AddFontResourceW(string file);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeoutW(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);
'@
            foreach ($file in $InterFonts.Keys) { [void][WhSetup.Font]::AddFontResourceW((Join-Path $Dir $file)) }
            $res = [IntPtr]::Zero
            [void][WhSetup.Font]::SendMessageTimeoutW([IntPtr]0xffff, 0x001D, [IntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$res)
        }
        Write-Host "Inter installed into $Dir"
    }
    finally { Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue }
}

# ---- 1. Windhawk must be installed ----
$installDir = if ($WindhawkInstallDir) { $WindhawkInstallDir } else { Join-Path $env:ProgramFiles 'Windhawk' }
if (-not $FontOnly -and -not (Test-Path -LiteralPath (Join-Path $installDir 'windhawk.exe'))) {
    Write-Host "Windhawk is not installed ($installDir\windhawk.exe not found)."
    Write-Host 'Install it from https://windhawk.net, then run this script again.'
    exit 6
}

# ---- 2. Get the repository ----
$downloaded = $null
if ($Source) {
    $Source = (Resolve-Path -LiteralPath $Source).Path
}
else {
    $downloaded = Join-Path ([IO.Path]::GetTempPath()) ('windhawk-config-{0}' -f [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $downloaded | Out-Null
    $zipPath = Join-Path $downloaded 'repo.zip'
    Write-Host "Downloading $RepoZipUrl ..."
    Invoke-WebRequest -Uri $RepoZipUrl -OutFile $zipPath -UseBasicParsing
    [IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $downloaded)
    $Source = Join-Path $downloaded 'windhawk-config-main'
}

try {
    # ---- 3. Inter font ----
    if (-not $SkipFont) {
        $keys = if ($FontRegKey) { @($FontRegKey) } else { $SystemFontKeys }
        if (-not $ForceFont -and (Test-InterInstalled -Keys $keys)) {
            Write-Host 'Inter is already installed.'
        }
        elseif ($DryRun) {
            Write-Host '[dry-run] Would install the Inter font for the current user.'
        }
        else {
            $dir = if ($FontDir) { $FontDir } else { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' }
            $key = if ($FontRegKey) { $FontRegKey } else { $SystemFontKeys[1] }
            Install-Inter -Dir $dir -Key $key -Announce (-not $FontDir)
        }
    }
    if ($FontOnly) { exit 0 }

    # ---- 4. Restore the backup ----
    $restoreArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Source 'scripts\restore.ps1'),
        '-BackupPath', (Join-Path $Source 'backup'))
    if ($DryRun) { $restoreArgs += '-DryRun' }
    if ($WindhawkInstallDir) { $restoreArgs += @('-WindhawkInstallDir', $WindhawkInstallDir) }
    & powershell.exe @restoreArgs
    $code = $LASTEXITCODE
    if ($code -eq 0 -and -not $DryRun) {
        Write-Host ''
        Write-Host 'Done. Sign out and back in (or restart) so every app picks up the mods and the font.'
    }
    exit $code
}
finally {
    if ($downloaded) { Remove-Item -Recurse -Force -LiteralPath $downloaded -ErrorAction SilentlyContinue }
}
