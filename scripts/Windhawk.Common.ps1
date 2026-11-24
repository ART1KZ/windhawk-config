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

# Built-in process lists of Windhawk 1.7.3 (copied from Engine\1.7.3\64\windhawk.dll). Each one is added to
# the exclusion list while its "InjectInto..." engine setting is 0.
$script:WindhawkCriticalProcesses = '%systemroot%\system32\autochk.exe|%systemroot%\syswow64\autochk.exe|%systemroot%\system32\chkdsk.exe|%systemroot%\syswow64\chkdsk.exe|%systemroot%\system32\consent.exe|%systemroot%\system32\csrss.exe|%systemroot%\system32\doskey.exe|%systemroot%\syswow64\doskey.exe|%systemroot%\system32\dwm.exe|%systemroot%\system32\fontdrvhost.exe|%systemroot%\system32\logonui.exe|%systemroot%\system32\lsaiso.exe|%systemroot%\system32\lsass.exe|%systemroot%\system32\searchindexer.exe|%systemroot%\syswow64\searchindexer.exe|%systemroot%\system32\searchprotocolhost.exe|%systemroot%\syswow64\searchprotocolhost.exe|%systemroot%\system32\services.exe|%systemroot%\system32\setupcl.exe|%systemroot%\system32\smss.exe|%systemroot%\system32\spoolsv.exe|%systemroot%\system32\taskhostw.exe|%systemroot%\system32\werfaultsecure.exe|%systemroot%\syswow64\werfaultsecure.exe|%systemroot%\system32\wermgr.exe|%systemroot%\syswow64\wermgr.exe|%systemroot%\system32\wininit.exe|%systemroot%\system32\winrshost.exe|%systemroot%\syswow64\winrshost.exe|%systemroot%\system32\wbem\wmiprvse.exe|%systemroot%\syswow64\wbem\wmiprvse.exe|%systemroot%\system32\wsmprovhost.exe|%systemroot%\syswow64\wsmprovhost.exe'
$script:WindhawkIncompatiblePrograms = '%ProgramFiles%\Oracle\VirtualBox\*|%ProgramFiles(X86)%\Oracle\VirtualBox\*'
$script:WindhawkGames = '?:\Program Files\2K Games\*|?:\Program Files (x86)\2K Games\*|?:\Program Files\Activision\*|?:\Program Files (x86)\Activision\*|?:\Program Files\Battle.net\*|?:\Program Files (x86)\Battle.net\*|?:\Program Files\Bethesda Softworks\*|?:\Program Files (x86)\Bethesda Softworks\*|?:\Program Files\Bethesda.net Launcher\*|?:\Program Files (x86)\Bethesda.net Launcher\*|?:\Program Files\Blizzard Entertainment\*|?:\Program Files (x86)\Blizzard Entertainment\*|?:\Program Files\EA Games\*|?:\Program Files (x86)\EA Games\*|?:\Program Files\EA\*|?:\Program Files (x86)\EA\*|?:\Program Files\EasyAntiCheat_EOS\*|?:\Program Files (x86)\EasyAntiCheat_EOS\*|?:\Program Files\Electronic Arts\*|?:\Program Files (x86)\Electronic Arts\*|?:\Program Files\Epic Games\*|?:\Program Files (x86)\Epic Games\*|?:\Program Files\GOG Galaxy\*|?:\Program Files (x86)\GOG Galaxy\*|?:\Program Files\Google\Play Games\*|?:\Program Files (x86)\Google\Play Games\*|?:\Program Files\Google\Play Games Services\*|?:\Program Files (x86)\Google\Play Games Services\*|?:\Program Files\Grinding Gear Games\*|?:\Program Files (x86)\Grinding Gear Games\*|?:\Program Files\Microsoft Games\*|?:\Program Files (x86)\Microsoft Games\*|?:\Program Files\Origin Games\*|?:\Program Files (x86)\Origin Games\*|?:\Program Files\Paradox Interactive\*|?:\Program Files (x86)\Paradox Interactive\*|?:\Program Files\Riot Games\*|?:\Program Files (x86)\Riot Games\*|?:\Program Files\Rockstar Games\*|?:\Program Files (x86)\Rockstar Games\*|?:\Program Files\Square Enix\*|?:\Program Files (x86)\Square Enix\*|?:\Program Files\Steam\*|?:\Program Files (x86)\Steam\*|?:\Program Files\Ubisoft\*|?:\Program Files (x86)\Ubisoft\*|?:\Program Files\Valve\*|?:\Program Files (x86)\Valve\*|?:\Program Files\Wargaming.net\*|?:\Program Files (x86)\Wargaming.net\*|?:\Epic Games\*|?:\Games\*|?:\Riot Games\*|?:\WindowsApps\Microsoft.MinecraftUWP_*\*|?:\WindowsApps\Microsoft.SunriseBaseGame_*\*|*\steamapps\common\*'

function Test-WindhawkPathMatch {
    # Windhawk's DoesPathMatchPattern: '|'-separated parts, %VAR% expanded, case-insensitive, '*' and '?'
    # wildcards; a part without a backslash is matched against the file name only.
    param([string]$Path, [string]$Pattern)
    if (-not $Path -or -not $Pattern) { return $false }
    $fileName = Split-Path -Path $Path -Leaf
    foreach ($part in $Pattern -split '\|') {
        if (-not $part) { continue }
        $expanded = [Environment]::ExpandEnvironmentVariables($part)
        $target = if ($expanded.Contains('\')) { $Path } else { $fileName }
        $regex = '^' + ([regex]::Escape($expanded) -replace '\\\*', '.*' -replace '\\\?', '.') + '$'
        if ($target -match $regex) { return $true }
    }
    return $false
}

function Get-WindhawkEngineSettings {
    param([string]$RegistryKey = 'HKLM\SOFTWARE\Windhawk')
    $p = Get-ItemProperty -LiteralPath "Registry::$RegistryKey\Engine\Settings" -ErrorAction SilentlyContinue
    @{
        Include                        = "$($p.Include)"
        Exclude                        = "$($p.Exclude)"
        InjectIntoCriticalProcesses    = [int]$p.InjectIntoCriticalProcesses
        InjectIntoIncompatiblePrograms = [int]$p.InjectIntoIncompatiblePrograms
        InjectIntoGames                = [int]$p.InjectIntoGames
    }
}

function Get-WindhawkExclusionReason {
    # Why Windhawk never injects into this executable, or $null when it should inject.
    # Same order as the engine: the inclusion list wins over every exclusion.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][hashtable]$Settings)
    if (Test-WindhawkPathMatch $Path $Settings.Include) { return $null }
    if (Test-WindhawkPathMatch $Path $Settings.Exclude) { return 'Windhawk process exclusion list' }
    if (-not $Settings.InjectIntoCriticalProcesses -and (Test-WindhawkPathMatch $Path $script:WindhawkCriticalProcesses)) { return 'Windhawk built-in list: critical system processes' }
    if (-not $Settings.InjectIntoIncompatiblePrograms -and (Test-WindhawkPathMatch $Path $script:WindhawkIncompatiblePrograms)) { return 'Windhawk built-in list: incompatible programs' }
    if (-not $Settings.InjectIntoGames -and (Test-WindhawkPathMatch $Path $script:WindhawkGames)) { return 'Windhawk built-in list: games' }
    return $null
}

function Test-Low4GBAvailable {
    # Windhawk 1.7.3 injects running processes from a 32-bit process. From WOW64, VirtualAllocEx in a
    # 64-bit target only gets memory below 4 GB. Chromium and Electron processes reserve all of it, so
    # the allocation fails with ERROR_NOT_ENOUGH_MEMORY. $true = a free 64 KB block exists below 4 GB.
    param([Parameter(Mandatory)][int]$ProcessId)
    if (-not ('WhLow4GB' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WhLow4GB {
    [StructLayout(LayoutKind.Sequential)]
    struct MBI { public ulong Base; public ulong AllocBase; public uint AllocProtect; public uint Pad1; public ulong Size; public uint State; public uint Protect; public uint Type; public uint Pad2; }
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern UIntPtr VirtualQueryEx(IntPtr h, UIntPtr address, out MBI info, UIntPtr length);
    // 1 = free block found, 0 = none, -1 = cannot open the process
    public static int Check(int pid) {
        IntPtr h = OpenProcess(0x0400, false, pid);
        if (h == IntPtr.Zero) return -1;
        try {
            const ulong Limit = 0x100000000UL, Granularity = 0x10000UL;
            ulong address = Granularity;
            MBI m;
            while (address < Limit) {
                if (VirtualQueryEx(h, (UIntPtr)address, out m, (UIntPtr)Marshal.SizeOf(typeof(MBI))) == UIntPtr.Zero) return 0;
                ulong end = m.Base + m.Size;
                if (m.State == 0x10000) {
                    ulong aligned = (Math.Max(m.Base, address) + Granularity - 1) & ~(Granularity - 1);
                    if (aligned + Granularity <= Math.Min(end, Limit)) return 1;
                }
                if (end <= address) return 0;
                address = end;
            }
            return 0;
        } finally { CloseHandle(h); }
    }
}
'@
    }
    switch ([WhLow4GB]::Check($ProcessId)) {
        1 { return $true }
        0 { return $false }
        default { return $null }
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
