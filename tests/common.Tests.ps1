. "$PSScriptRoot\_helpers.ps1"
. "$RepoRoot\scripts\Windhawk.Common.ps1"

# ConvertTo-CommandLineArg: a child process must receive exactly the original strings
$work = New-TempDir -Prefix 'wh-args'
try {
    $echo = Join-Path $work 'echo.ps1'
    Set-Content -LiteralPath $echo -Value '$args | ForEach-Object { "<" + $_ + ">" }'
    $values = @('plain', 'with space', 'C:\dir with space\', 'C:\', '-DWH_MOD_ID=L"windows-animations-drr"', 'a\"b', '')
    $line = (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $echo) + $values | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' '

    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = $line
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $p = [Diagnostics.Process]::Start($psi)
    $out = @($p.StandardOutput.ReadToEnd() -split "`r?`n" | Where-Object { $_ -ne '' })
    $p.WaitForExit()

    Assert-True ($out.Count -eq $values.Count) "child received $($values.Count) arguments, got $($out.Count): $($out -join ' ')"
    for ($i = 0; $i -lt $values.Count; $i++) {
        Assert-True ($out[$i] -eq ('<' + $values[$i] + '>')) "argument $i round-trips: expected <$($values[$i])>, got $($out[$i])"
    }
}
finally { Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue }
