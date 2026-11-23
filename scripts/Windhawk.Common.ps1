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

function Get-ModDllFolders {
    # Engine\Mods subfolders a mod needs, from its Architecture value.
    # Empty means all architectures: on x64 Windows both 32-bit and 64-bit processes.
    param([string]$Architecture)
    if (-not $Architecture) { return @('64', '32') }
    $tokens = @($Architecture -split '[\s,|;]+' | Where-Object { $_ })
    $folders = @()
    if ($tokens -contains 'x86-64' -or $tokens -contains 'amd64') { $folders += '64' }
    if ($tokens -contains 'x86') { $folders += '32' }
    if ($folders.Count -eq 0) { $folders += '64' }
    return $folders
}

function Test-ModDlls {
    # Returns the ids of mods (from a reg export) whose LibraryFileName DLL is missing under ModsDir\32|64.
    param([Parameter(Mandatory)][string]$RegFile, [Parameter(Mandatory)][string]$ModsDir)

    $missing = @()
    foreach ($e in Get-ModRegistryEntries -RegFile $RegFile) {
        if (-not $e.LibraryFileName) { continue }
        foreach ($f in Get-ModDllFolders -Architecture $e.Architecture) {
            if (-not (Test-Path -LiteralPath (Join-Path $ModsDir "$f\$($e.LibraryFileName)"))) {
                $missing += $e.ModId
                break
            }
        }
    }
    return $missing
}

function Test-WindhawkBackup {
    # Returns the ids of mods whose LibraryFileName DLL is missing from the backup (empty = complete).
    param([Parameter(Mandatory)][string]$BackupPath)
    return Test-ModDlls -RegFile (Join-Path $BackupPath 'windhawk.reg') -ModsDir (Join-Path $BackupPath 'Engine\Mods')
}

function Test-IsAdministrator {
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-NativeCommand {
    # Runs a native program and captures stdout+stderr as text. Windows PowerShell 5.1 turns redirected
    # stderr lines into terminating errors under ErrorActionPreference=Stop (reg.exe prints success there).
    param([Parameter(Mandatory)][string]$FilePath, [string[]]$Arguments = @())
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $output = & $FilePath @Arguments 2>&1 | ForEach-Object { "$_" } }
    finally { $ErrorActionPreference = $previous }
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($output -join "`n") }
}

function ConvertTo-CommandLineArg {
    # Quotes one argument for a Windows command line (CommandLineToArgvW rules), incl. trailing backslashes.
    param([string]$Value)
    if ($Value -and $Value -notmatch '[\s"]') { return $Value }
    return '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

function Resolve-FullPath {
    # Full path relative to the current PowerShell location, without a trailing backslash (except drive roots).
    param([Parameter(Mandatory)][string]$Path)
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $full = $full.TrimEnd('\')
    if ($full -match '^[A-Za-z]:$') { $full += '\' }
    return $full
}

function Get-ForkOrigins {
    # Fork id (folder under mods\) -> id of the original mod it replaces.
    return @{
        'windows-animations-drr'               = 'windows-animations'
        'taskbar-autohide-instant-show-timing' = 'taskbar-autohide-instant-show'
        'slick-window-arrangement-vsync'       = 'slick-window-arrangement'
        'taskbar-dock-animation-precise'       = 'taskbar-dock-animation'
        'taskbar-auto-hide-when-maximized-fg'  = 'taskbar-auto-hide-when-maximized'
    }
}

function Get-ModHeader {
    # Metadata from the // ==WindhawkMod== block only (not from the readme or code).
    param([Parameter(Mandatory)][string]$Path)
    $text = [IO.File]::ReadAllText($Path)
    $block = [regex]::Match($text, '(?s)//\s*==WindhawkMod==(.*?)//\s*==/WindhawkMod==').Groups[1].Value
    $values = @{}
    foreach ($m in [regex]::Matches($block, '(?m)^//\s+@([A-Za-z]+)\s+(.+?)\s*$')) {
        $key = $m.Groups[1].Value
        if (-not $values.ContainsKey($key)) { $values[$key] = @() }
        $values[$key] += $m.Groups[2].Value
    }
    $first = { param($k) if ($values.ContainsKey($k)) { $values[$k][0] } else { '' } }
    $list = { param($k) if ($values.ContainsKey($k)) { @($values[$k] | ForEach-Object { $_ -split '\s+' } | Where-Object { $_ }) } else { @() } }
    [pscustomobject]@{
        Id           = & $first 'id'
        Version      = & $first 'version'
        Include      = @(if ($values.ContainsKey('include')) { $values['include'] } else { @() })
        Exclude      = @(if ($values.ContainsKey('exclude')) { $values['exclude'] } else { @() })
        Architecture = & $list 'architecture'
    }
}

function Test-ForkInstalled {
    # A fork counts as installed only when it has a DLL and its own Settings key. A key left behind by
    # a failed first install has neither, so the next run copies the original's settings again.
    param(
        [string]$ModsKey = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods',
        [Parameter(Mandatory)][string]$ModId
    )
    $key = "$ModsKey\$ModId"
    if (-not (Test-Path -LiteralPath $key)) { return $false }
    $library = (Get-ItemProperty -LiteralPath $key -Name LibraryFileName -ErrorAction SilentlyContinue).LibraryFileName
    return [bool]$library -and (Test-Path -LiteralPath "$key\Settings")
}
