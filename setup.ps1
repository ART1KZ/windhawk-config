<#
.SYNOPSIS
    Puts this Windhawk setup (mods, forks, settings) on another PC in one go.
.DESCRIPTION
    For a PC where Windhawk is already installed (https://windhawk.net). No GitHub account needed:

      irm https://raw.githubusercontent.com/ART1KZ/windhawk-config/main/setup.ps1 -OutFile $env:TEMP\wh-setup.ps1; powershell -NoProfile -ExecutionPolicy Bypass -File $env:TEMP\wh-setup.ps1; Remove-Item $env:TEMP\wh-setup.ps1

    1. Checks that Windhawk is installed (exit 6 if not).
    2. Downloads this repository as a ZIP (unless -Source points to a local copy).
    3. Asks for UAC once (exit 5 if refused); the rest runs elevated, its log is shown here.
    4. Installs the Inter font for all users if the "Inter" family is missing: the Change More
       Fonts mod uses it. Inter 4.1 from github.com/rsms/inter, checked by SHA-256.
    5. Runs scripts\restore.ps1 on backup\: replaces the settings of the mods in the backup,
       keeps other mods. Exit code is restore's (see restore.ps1).
    -DryRun changes nothing: no UAC, prints what restore would do.
    Keep this file ASCII-only: Windows PowerShell 5.1 reads BOM-less scripts as ANSI.
#>
[CmdletBinding()]
param(
    [string]$Source,
    [switch]$DryRun,
    [switch]$SkipFont,
    [string]$WindhawkInstallDir,
    [string]$LogPath,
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
$SystemFontDir = Join-Path $env:windir 'Fonts'
$SystemFontKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'

function Test-InterInstalled {
    # The mod asks for the family "Inter" exactly ("Inter Variable" or "Inter Tight" do not count).
    Add-Type -AssemblyName System.Drawing
    $families = (New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }
    return ($families -contains 'Inter')
}

function Install-Inter {
    param([string]$Dir, [string]$Key)
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('inter-{0}.zip' -f [guid]::NewGuid().ToString('N'))
    try {
        Write-Host "Downloading the Inter font from $InterZipUrl ..."
        Invoke-WebRequest -Uri $InterZipUrl -OutFile $tmp -UseBasicParsing
        $hash = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash
        if ($hash -ne $InterZipSha256) { throw "Inter ZIP checksum mismatch: $hash" }
        New-Item -ItemType Directory -Force -Path $Dir | Out-Null
        $zip = [IO.Compression.ZipFile]::OpenRead($tmp)
        try {
            foreach ($file in $InterFonts.Keys) {
                $entry = $zip.Entries | Where-Object { $_.FullName -eq $file }
                if (-not $entry) { throw "$file not found in the Inter ZIP" }
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $Dir $file), $true)
            }
        }
        finally { $zip.Dispose() }
        # Register only after every file is in place, so a failed run is retried next time.
        if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
        $system = ($Dir -eq $SystemFontDir)
        foreach ($file in $InterFonts.Keys) {
            $value = if ($system) { $file } else { Join-Path $Dir $file }
            New-ItemProperty -LiteralPath $Key -Name $InterFonts[$file] -Value $value -PropertyType String -Force | Out-Null
        }
        if ($system) {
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

# ---- Test hook: font only, into a given folder and key ----
if ($FontOnly) {
    if ($ForceFont -or -not (Test-InterInstalled)) { Install-Inter -Dir $FontDir -Key $FontRegKey }
    exit 0
}

# ---- 1. Windhawk must be installed ----
$installDir = if ($WindhawkInstallDir) { $WindhawkInstallDir } else { Join-Path $env:ProgramFiles 'Windhawk' }
if (-not (Test-Path -LiteralPath (Join-Path $installDir 'windhawk.exe'))) {
    Write-Host "Windhawk is not installed ($installDir\windhawk.exe not found)."
    Write-Host 'Install it from https://windhawk.net, then run this script again.'
    Write-Host 'Installed in another folder? Add: -WindhawkInstallDir "<that folder>"'
    exit 6
}

$downloaded = $null
try {
    # ---- 2. Get the repository ----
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
    . (Join-Path $Source 'scripts\Windhawk.Common.ps1')
    $restore = Join-Path $Source 'scripts\restore.ps1'
    $restoreArgs = @{ BackupPath = (Join-Path $Source 'backup') }
    if ($WindhawkInstallDir) { $restoreArgs.WindhawkInstallDir = $WindhawkInstallDir }

    # ---- Dry run: no UAC, nothing changed ----
    if ($DryRun) {
        if (-not $SkipFont) {
            if (Test-InterInstalled) { Write-Host 'Inter is already installed.' }
            else { Write-Host '[dry-run] Would install the Inter font for all users.' }
        }
        & $restore @restoreArgs -DryRun
        exit $LASTEXITCODE
    }

    # ---- 3. Not elevated: re-run elevated once, then show its log and result here ----
    if (-not (Test-IsAdministrator)) {
        $log = Join-Path ([IO.Path]::GetTempPath()) ('windhawk-setup-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
        $childArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Source 'setup.ps1'), '-Source', $Source, '-LogPath', $log)
        if ($SkipFont) { $childArgs += '-SkipFont' }
        if ($WindhawkInstallDir) { $childArgs += @('-WindhawkInstallDir', $WindhawkInstallDir) }
        Write-Host 'Administrator rights are needed; asking via UAC...'
        try { $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList (($childArgs | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' ') }
        catch { Write-Host 'Administrator rights were refused; nothing was changed.'; exit 5 }
        if (Test-Path -LiteralPath $log) {
            Get-Content -LiteralPath $log | Write-Host
            Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
        }
        if ($p.ExitCode -eq 0) {
            Write-Host ''
            Write-Host 'Done. Sign out and back in (or restart) so every app picks up the mods and the font.'
        }
        exit $p.ExitCode
    }

    # ---- Elevated run ----
    if ($LogPath) { Start-Transcript -LiteralPath $LogPath -Force | Out-Null }
    $code = 7
    try {
        # ---- 4. Inter font ----
        if (-not $SkipFont) {
            if (Test-InterInstalled) { Write-Host 'Inter is already installed.' }
            else { Install-Inter -Dir $SystemFontDir -Key $SystemFontKey }
        }
        # ---- 5. Restore the backup (already elevated, so it runs here without another UAC) ----
        & $restore @restoreArgs
        $code = $LASTEXITCODE
    }
    catch { Write-Host "FAILED: $($_.Exception.Message)" }
    finally { if ($LogPath) { Stop-Transcript | Out-Null } }
    exit $code
}
finally {
    if ($downloaded) { Remove-Item -Recurse -Force -LiteralPath $downloaded -ErrorAction SilentlyContinue }
}
