# Shared helpers for windhawk-config scripts. Dot-source this file.
# Keep this file ASCII-only: Windows PowerShell 5.1 reads BOM-less scripts as ANSI.

function Get-WindhawkPaths {
    param([string]$InstallDir = (Join-Path $env:ProgramFiles 'Windhawk'))

    $ini = Join-Path $InstallDir 'windhawk.ini'
    $values = @{}
    if (Test-Path $ini) {
        foreach ($line in Get-Content -LiteralPath $ini) {
            if ($line -match '^\s*([^=;\[]+?)\s*=\s*(.*?)\s*$') { $values[$Matches[1]] = $Matches[2] }
        }
    }
    $appData = if ($values['AppDataPath']) { $values['AppDataPath'] } else { '%ProgramData%\Windhawk' }
    $regKey = if ($values['RegistryKey']) { $values['RegistryKey'] } else { 'HKLM\SOFTWARE\Windhawk' }

    [pscustomobject]@{
        AppData     = [Environment]::ExpandEnvironmentVariables($appData)
        RegistryKey = $regKey
        InstallDir  = $InstallDir
    }
}

function Get-PersonalDataPatterns {
    $patterns = @('S-1-5-21-\d+-\d+-\d+')
    foreach ($name in @($env:USERNAME, $env:COMPUTERNAME)) {
        if ($name) { $patterns += '(?<![A-Za-z0-9])' + [regex]::Escape($name) + '(?![A-Za-z0-9])' }
    }
    return $patterns
}

$script:BinaryExtensions = @('.dll', '.exe', '.whl', '.png', '.jpg', '.jpeg', '.gif', '.ico', '.bmp', '.webp', '.pdb', '.lib', '.a', '.o', '.zip', '.7z')

function Find-PersonalData {
    param([Parameter(Mandatory)][string[]]$Path)

    $patterns = Get-PersonalDataPatterns
    $files = foreach ($p in $Path) {
        if (Test-Path -LiteralPath $p -PathType Container) {
            Get-ChildItem -LiteralPath $p -Recurse -File -Force |
                Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' -and $_.FullName -notmatch '[\\/]\.superpowers[\\/]' }
        }
        elseif (Test-Path -LiteralPath $p) { Get-Item -LiteralPath $p }
    }

    foreach ($f in $files) {
        if ($script:BinaryExtensions -contains $f.Extension.ToLowerInvariant()) { continue }
        $encoding = if ($f.Extension -ieq '.reg') { [Text.Encoding]::Unicode } else { [Text.Encoding]::UTF8 }
        $lineNo = 0
        foreach ($line in [IO.File]::ReadAllLines($f.FullName, $encoding)) {
            $lineNo++
            foreach ($pat in $patterns) {
                $m = [regex]::Match($line, $pat, 'IgnoreCase')
                if ($m.Success) {
                    [pscustomobject]@{ File = $f.FullName; Line = $lineNo; Match = $m.Value }
                    break
                }
            }
        }
    }
}

function Get-ModRegistryEntries {
    # Parses a 'reg export' of HKLM\SOFTWARE\Windhawk and returns one object per mod key
    # (HKLM\SOFTWARE\Windhawk\Engine\Mods\<id>) with its direct values.
    param([Parameter(Mandatory)][string]$RegFile)

    $lines = [IO.File]::ReadAllLines($RegFile, [Text.Encoding]::Unicode)
    $entries = [ordered]@{}
    $current = $null
    foreach ($line in $lines) {
        if ($line -match '^\[HKEY_LOCAL_MACHINE\\SOFTWARE\\Windhawk\\Engine\\Mods\\([^\\\]]+)\]$') {
            $current = $Matches[1]
            $entries[$current] = @{}
            continue
        }
        if ($line -match '^\[') { $current = $null; continue }
        if ($current -and $line -match '^"([^"]+)"="(.*)"$') {
            $entries[$current][$Matches[1]] = $Matches[2] -replace '\\\\', '\'
        }
    }
    foreach ($id in $entries.Keys) {
        [pscustomobject]@{
            ModId           = $id
            LibraryFileName = $entries[$id]['LibraryFileName']
            Architecture    = $entries[$id]['Architecture']
        }
    }
}

function Get-ModLibraryMap {
    param([Parameter(Mandatory)][string]$RegFile)

    $map = @{}
    foreach ($e in Get-ModRegistryEntries -RegFile $RegFile) {
        if ($e.LibraryFileName) { $map[$e.ModId] = $e.LibraryFileName }
    }
    return $map
}

function Test-ModNeeds32Bit {
    # Empty Architecture means "all architectures"; on x64 Windows that includes 32-bit (x86) processes.
    param([string]$Architecture)
    if (-not $Architecture) { return $true }
    return @($Architecture -split '[\s,|;]+' | Where-Object { $_ -ieq 'x86' }).Count -gt 0
}

function Test-WindhawkBackup {
    # Returns the ids of mods whose LibraryFileName DLL is missing from the backup (empty = complete).
    param([Parameter(Mandatory)][string]$BackupPath)

    $missing = @()
    foreach ($e in Get-ModRegistryEntries -RegFile (Join-Path $BackupPath 'windhawk.reg')) {
        if (-not $e.LibraryFileName) { continue }
        $folders = @('64')
        if (Test-ModNeeds32Bit -Architecture $e.Architecture) { $folders += '32' }
        foreach ($f in $folders) {
            if (-not (Test-Path -LiteralPath (Join-Path $BackupPath "Engine\Mods\$f\$($e.LibraryFileName)"))) {
                $missing += $e.ModId
                break
            }
        }
    }
    return $missing
}

function Test-IsAdministrator {
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
