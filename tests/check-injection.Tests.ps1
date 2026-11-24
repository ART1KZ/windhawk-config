. "$PSScriptRoot\_helpers.ps1"
. "$RepoRoot\scripts\Windhawk.Common.ps1"

# Test-WindhawkPathMatch follows Windhawk's DoesPathMatchPattern
$cases = @(
    @('C:\Program Files (x86)\Steam\steam.exe', '?:\Program Files (x86)\Steam\*', $true),
    @('C:\Program Files (x86)\Steam\bin\cef\cef.win64\steamwebhelper.exe', '?:\Program Files (x86)\Steam\*', $true),
    @('D:\Library\steamapps\common\Game\game.exe', '*\steamapps\common\*', $true),
    @('C:\tools\node.exe', 'node.exe', $true),
    @('C:\TOOLS\NODE.EXE', 'node.exe', $true),
    @('C:\node.exe\app.exe', 'node.exe', $false),
    @('C:\Program Files\Git\usr\bin\bash.exe', 'C:\Program Files\Git\*', $true),
    @('C:\Program Files\Gitter\app.exe', 'C:\Program Files\Git\*', $false),
    @('C:\Program Files\WindowsApps\Claude_1.0_x64__abc\app\Claude.exe', '*\claude-code\*\claude.exe', $false),
    @('C:\Users\u\.local\share\claude-code\2.1\claude.exe', '*\claude-code\*\claude.exe', $true),
    @("$env:ProgramFiles\Oracle\VirtualBox\VirtualBox.exe", '%ProgramFiles%\Oracle\VirtualBox\*', $true),
    @('C:\a\b.exe', 'x.exe||b.exe', $true),
    @('C:\a\b.exe', '', $false)
)
foreach ($c in $cases) {
    $got = Test-WindhawkPathMatch -Path $c[0] -Pattern $c[1]
    Assert-True ($got -eq $c[2]) "match '$($c[0])' against '$($c[1])': expected $($c[2]), got $got"
}

# Get-WindhawkExclusionReason: user list, built-in lists, and the inclusion list winning over both
$settings = @{ Include = ''; Exclude = 'node.exe|Happ.exe'; InjectIntoCriticalProcesses = 0; InjectIntoIncompatiblePrograms = 0; InjectIntoGames = 0 }
$steam = 'C:\Program Files (x86)\Steam\bin\cef\cef.win64\steamwebhelper.exe'
$edge = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
Assert-True ((Get-WindhawkExclusionReason -Path 'C:\Program Files\FlyFrogLLC\Happ\Happ.exe' -Settings $settings) -eq 'Windhawk process exclusion list') 'Happ is excluded by the user list'
Assert-True ((Get-WindhawkExclusionReason -Path $steam -Settings $settings) -eq 'Windhawk built-in list: games') 'Steam is excluded as a game'
Assert-True ((Get-WindhawkExclusionReason -Path "$env:SystemRoot\System32\dwm.exe" -Settings $settings) -eq 'Windhawk built-in list: critical system processes') 'dwm.exe is a critical process'
Assert-True ($null -eq (Get-WindhawkExclusionReason -Path $edge -Settings $settings)) 'Edge is not excluded'
$games = $settings.Clone(); $games.InjectIntoGames = 1
Assert-True ($null -eq (Get-WindhawkExclusionReason -Path $steam -Settings $games)) 'InjectIntoGames=1 lifts the games list'
$included = $settings.Clone(); $included.Include = 'steamwebhelper.exe'
Assert-True ($null -eq (Get-WindhawkExclusionReason -Path $steam -Settings $included)) 'the inclusion list wins over the games list'

# Test-Low4GBAvailable: this PowerShell process has free memory below 4 GB; a missing process gives $null
Assert-True ((Test-Low4GBAvailable -ProcessId $PID) -eq $true) 'current process has a free 64 KB block below 4 GB'
Assert-True ($null -eq (Test-Low4GBAvailable -ProcessId 0x7FFFFFF0)) 'unknown process -> $null'

# The script runs read-only and exits 0 (nothing to relaunch) or 1 (something to relaunch)
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RepoRoot\scripts\check-injection.ps1" 2>&1 | Out-String
Assert-True ($LASTEXITCODE -in 0, 1) "check-injection.ps1 exit code 0 or 1, got $LASTEXITCODE`n$out"
Assert-True ($out -match 'Windhawk injection check, mod: local@windows-animations-drr') "check-injection.ps1 prints its header`n$out"
Assert-True ($out -match 'Nothing to relaunch|Relaunch from Start or the taskbar') "check-injection.ps1 prints a verdict`n$out"
