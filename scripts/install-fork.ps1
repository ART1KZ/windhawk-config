<#
.SYNOPSIS
    Installs or updates forks from mods\ as Windhawk local mods (local@<id>), the way Windhawk's
    own editor does it, and switches the original mods off.
.DESCRIPTION
    Windhawk 1.7.3 installs a compiled local mod by (a) compiling the source with its clang into
    %ProgramData%\Windhawk\Engine\Mods\<32|64>\local@<id>_<version>_<number>.dll, (b) saving the
    source in ModsSource, and (c) writing HKLM\SOFTWARE\Windhawk\Engine\Mods\local@<id>
    (LibraryFileName, Disabled, Include, Exclude, Architecture, Version). This script does exactly that.

    Order per fork: original switched off -> fork key written switched off -> DLLs and source
    copied -> values written -> settings copied from the original (first install, or -CopySettings)
    -> fork switched on. On a failure the original gets its previous state back and the fork stays off.
    Re-running it updates an installed fork and keeps the fork's settings.

    Everything is built before the UAC prompt; a build error means nothing is changed.
    -DryRun prints what would be written and changes nothing (no build).
    Exit codes: 0 ok, 1 build failed, 2 unknown fork, 5 UAC refused, 6 Windhawk not installed,
                7 failed midway (original restored, fork left off).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string[]]$Fork,
    [switch]$DryRun,
    [switch]$CopySettings,
    [string]$PrebuiltDir,
    [string]$LogPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Windhawk.Common.ps1"

# powershell -File passes "-Fork a,b" as ONE string, not an array (also in the UAC re-launch).
$Fork = @($Fork | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

$repo = Split-Path $PSScriptRoot -Parent
$paths = Get-WindhawkPaths
if (-not (Test-Path -LiteralPath (Join-Path $paths.InstallDir 'windhawk.exe'))) {
    Write-Host 'Windhawk is not installed.'
    exit 6
}
$origins = Get-ForkOrigins
$modsReg = 'HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods'
$folderByArch = @{ 'x86' = '32'; 'x86-64' = '64'; 'amd64' = '64'; 'arm64' = 'arm64' }

# ---- Plan every fork first (validation, names, values) ----
$plans = @()
foreach ($name in $Fork) {
    if (-not $origins.ContainsKey($name)) { Write-Host "Unknown fork '$name'. Known: $($origins.Keys -join ', ')"; exit 2 }
    $source = Join-Path $repo "mods\$name\$name.wh.cpp"
    $header = Get-ModHeader -Path $source
    if ($header.Id -ne $name) { Write-Host "@id in $source is '$($header.Id)', expected '$name'"; exit 2 }
    $modId = "local@$name"
    $arches = if ($header.Architecture.Count -gt 0) { $header.Architecture } else { @('x86', 'x86-64') }
    $dllName = '{0}_{1}_{2}.dll' -f $modId, $header.Version, (Get-Random -Minimum 100000 -Maximum 999999)
    $forkKeyExists = Test-ForkInstalled -ModsKey "Registry::$modsReg" -ModId $modId
    $plans += [pscustomobject]@{
        Name         = $name
        ModId        = $modId
        Original     = $origins[$name]
        Source       = $source
        Header       = $header
        Arches       = $arches
        DllName      = $dllName
        CopySettings = $CopySettings -or -not $forkKeyExists
    }
}

function Show-Plan {
    param($p, [string]$Prefix)
    $h = $p.Header
    Write-Host "$Prefix== $($p.ModId) (replaces $($p.Original))"
    Write-Host "$Prefix  Disabled = 1 (original $($p.Original))"
    Write-Host "$Prefix  Disabled = 1 ($($p.ModId), while it is configured)"
    foreach ($a in $p.Arches) {
        Write-Host "$Prefix  copy DLL -> $(Join-Path $paths.AppData ('Engine\Mods\' + $folderByArch[$a] + '\' + $p.DllName))"
    }
    Write-Host "$Prefix  copy source -> $(Join-Path $paths.AppData ('ModsSource\' + $p.ModId + '.wh.cpp'))"
    Write-Host "$Prefix  LibraryFileName = $($p.DllName)"
    Write-Host "$Prefix  Version = $($h.Version)"
    Write-Host "$Prefix  Architecture = $($h.Architecture -join '|')"
    Write-Host "$Prefix  Include = $($h.Include -join '|')"
    Write-Host "$Prefix  Exclude = $($h.Exclude -join '|')"
    if ($p.CopySettings) {
        Write-Host "$Prefix  reg delete HKLM\SOFTWARE\Windhawk\Engine\Mods\$($p.ModId)\Settings /f (if present)"
        Write-Host "$Prefix  reg copy HKLM\SOFTWARE\Windhawk\Engine\Mods\$($p.Original)\Settings HKLM\SOFTWARE\Windhawk\Engine\Mods\$($p.ModId)\Settings /s /f"
    }
    else {
        Write-Host "$Prefix  settings: kept (fork already installed; -CopySettings copies the original's again)"
    }
    Write-Host "$Prefix  Disabled = 0 ($($p.ModId))"
}

if ($DryRun) {
    foreach ($p in $plans) { Show-Plan $p '[dry-run] ' }
    Write-Host 'Dry run finished; nothing was built or changed.'
    exit 0
}

# ---- Build (no admin needed) ----
if (-not $PrebuiltDir) {
    $PrebuiltDir = Join-Path ([IO.Path]::GetTempPath()) ('wh-install-' + [guid]::NewGuid().ToString('N'))
    foreach ($p in $plans) {
        Write-Host "Building $($p.Name)..."
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'check-mod.ps1') -Path $p.Source -OutputDir (Join-Path $PrebuiltDir $p.Name)
        if ($LASTEXITCODE -ne 0) {
            Remove-Item -Recurse -Force -LiteralPath $PrebuiltDir -ErrorAction SilentlyContinue
            Write-Host "Build of $($p.Name) failed; nothing was changed."
            exit 1
        }
    }
}

# ---- Not elevated: re-run elevated with the prebuilt DLLs and show the log here ----
if (-not (Test-IsAdministrator)) {
    $log = Join-Path ([IO.Path]::GetTempPath()) ('windhawk-install-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
    $childArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Fork', ($Fork -join ','), '-PrebuiltDir', $PrebuiltDir, '-LogPath', $log)
    if ($CopySettings) { $childArgs += '-CopySettings' }
    Write-Host 'Administrator rights are needed; asking via UAC...'
    try {
        $proc = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru `
            -ArgumentList (($childArgs | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' ')
    }
    catch {
        Remove-Item -Recurse -Force -LiteralPath $PrebuiltDir -ErrorAction SilentlyContinue
        Write-Host 'Administrator rights were refused; nothing was changed.'
        exit 5
    }
    if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log | Write-Host }
    Remove-Item -Recurse -Force -LiteralPath $PrebuiltDir -ErrorAction SilentlyContinue
    exit $proc.ExitCode
}

# ---- Elevated: install ----
if ($LogPath) { Start-Transcript -LiteralPath $LogPath -Force | Out-Null }

function Set-ModValue {
    param([string]$ModId, [string]$Name, $Value, [ValidateSet('String', 'DWord')][string]$Type)
    $key = "Registry::$modsReg\$ModId"
    if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key | Out-Null }
    New-ItemProperty -LiteralPath $key -Name $Name -PropertyType $Type -Value $Value -Force | Out-Null
}

$exitCode = 0
foreach ($p in $plans) {
    Show-Plan $p '> '
    $originalKey = "Registry::$modsReg\$($p.Original)"
    $originalWasDisabled = $null
    if (Test-Path -LiteralPath $originalKey) {
        $originalWasDisabled = [int](Get-ItemProperty -LiteralPath $originalKey -Name Disabled -ErrorAction SilentlyContinue).Disabled
    }
    # On an update, remember the working fork so a failure can put it back.
    $forkKey = "Registry::$modsReg\$($p.ModId)"
    $previousLibrary = $null
    $previousDisabled = $null
    if (Test-ForkInstalled -ModsKey "Registry::$modsReg" -ModId $p.ModId) {
        $previousFork = Get-ItemProperty -LiteralPath $forkKey
        $previousLibrary = $previousFork.LibraryFileName
        $previousDisabled = [int]$previousFork.Disabled
    }
    try {
        if ($null -ne $originalWasDisabled) { Set-ModValue $p.Original 'Disabled' 1 'DWord' }
        Set-ModValue $p.ModId 'Disabled' 1 'DWord'

        foreach ($a in $p.Arches) {
            $built = Join-Path $PrebuiltDir "$($p.Name)\$a.dll"
            if (-not (Test-Path -LiteralPath $built)) { throw "Built DLL missing: $built" }
            $targetDir = Join-Path $paths.AppData ('Engine\Mods\' + $folderByArch[$a])
            New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
            Copy-Item -LiteralPath $built -Destination (Join-Path $targetDir $p.DllName) -Force
        }
        Copy-Item -LiteralPath $p.Source -Destination (Join-Path $paths.AppData ('ModsSource\' + $p.ModId + '.wh.cpp')) -Force

        Set-ModValue $p.ModId 'LibraryFileName' $p.DllName 'String'
        Set-ModValue $p.ModId 'Version' $p.Header.Version 'String'
        Set-ModValue $p.ModId 'Architecture' ($p.Header.Architecture -join '|') 'String'
        Set-ModValue $p.ModId 'Include' ($p.Header.Include -join '|') 'String'
        Set-ModValue $p.ModId 'Exclude' ($p.Header.Exclude -join '|') 'String'

        if ($p.CopySettings -and (Test-Path -LiteralPath "$originalKey\Settings")) {
            $settingsKey = "HKLM\SOFTWARE\Windhawk\Engine\Mods\$($p.ModId)\Settings"
            if (Test-Path -LiteralPath "Registry::$modsReg\$($p.ModId)\Settings") {
                $r = Invoke-NativeCommand -FilePath 'reg.exe' -Arguments @('delete', $settingsKey, '/f')
                if ($r.ExitCode -ne 0) { throw "reg delete failed ($($r.ExitCode)): $($r.Output)" }
            }
            $r = Invoke-NativeCommand -FilePath 'reg.exe' -Arguments @('copy', "HKLM\SOFTWARE\Windhawk\Engine\Mods\$($p.Original)\Settings", $settingsKey, '/s', '/f')
            if ($r.ExitCode -ne 0) { throw "reg copy failed ($($r.ExitCode)): $($r.Output)" }
            # Same as Windhawk's UI on every settings save (Unix time, seconds): the engine reloads them.
            Set-ModValue $p.ModId 'SettingsChangeTime' ([int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) 'DWord'
        }

        Set-ModValue $p.ModId 'Disabled' 0 'DWord'
        Write-Host "Installed $($p.ModId)."
    }
    catch {
        Write-Host "FAILED on $($p.Name): $($_.Exception.Message)"
        if ($previousLibrary) {
            # Failed update: the previous fork build keeps working.
            try {
                Set-ModValue $p.ModId 'LibraryFileName' $previousLibrary 'String'
                Set-ModValue $p.ModId 'Disabled' $previousDisabled 'DWord'
                Write-Host "Previous build of $($p.ModId) restored ($previousLibrary)."
            } catch { }
        }
        else {
            try { Set-ModValue $p.ModId 'Disabled' 1 'DWord' } catch { }
        }
        if ($null -ne $originalWasDisabled -and -not $previousLibrary) {
            try { Set-ModValue $p.Original 'Disabled' $originalWasDisabled 'DWord'; Write-Host "Original $($p.Original) restored." } catch { }
        }
        $exitCode = 7
        break
    }
}

if ($LogPath) { Stop-Transcript | Out-Null }
exit $exitCode
