<#
.SYNOPSIS
    Reads global variables of a Windhawk mod loaded in explorer.exe (no admin, nothing is changed).
.DESCRIPTION
    Mods are linked with --export-all-symbols, so their globals are DLL exports.
    Without -NameList prints the exported g_* names; with it prints raw bytes (default 8 per name):
      peek-mod-state.ps1 -Match auto-hide-when-maximized-fg -NameList "g_taskbarsKeptShown:40,g_multitaskingViewHwnd"
    libc++ unordered_map: element count at +24; std::map / std::set: at +16.
#>
param([string]$Match, [string]$NameList)
$Names = if ($NameList) { $NameList -split "," } else { $null }
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type @"
using System; using System.IO; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public class Peek {
 [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint a, bool i, int pid);
 [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr h, IntPtr a, byte[] b, IntPtr n, out IntPtr r);
 public static Dictionary<string,uint> Exports(string path){
  var d=new Dictionary<string,uint>(); byte[] f=File.ReadAllBytes(path);
  int pe=BitConverter.ToInt32(f,0x3c); int nsec=BitConverter.ToUInt16(f,pe+6); int optsz=BitConverter.ToUInt16(f,pe+20); int opt=pe+24;
  uint expRva=BitConverter.ToUInt32(f,opt+112); int sec=opt+optsz;
  Func<uint,int> off=rva=>{ for(int i=0;i<nsec;i++){int s=sec+i*40; uint va=BitConverter.ToUInt32(f,s+12), vs=BitConverter.ToUInt32(f,s+8), raw=BitConverter.ToUInt32(f,s+20), rs=BitConverter.ToUInt32(f,s+16); if(rva>=va&&rva<va+Math.Max(vs,rs)) return (int)(rva-va+raw);} return -1; };
  int e=off(expRva); uint nNames=BitConverter.ToUInt32(f,e+24); int funcs=off(BitConverter.ToUInt32(f,e+28)), names=off(BitConverter.ToUInt32(f,e+32)), ords=off(BitConverter.ToUInt32(f,e+36));
  for(int i=0;i<nNames;i++){ int no=off(BitConverter.ToUInt32(f,names+i*4)); int end=no; while(f[end]!=0) end++; string n=Encoding.ASCII.GetString(f,no,end-no); int o=BitConverter.ToUInt16(f,ords+i*2); d[n]=BitConverter.ToUInt32(f,funcs+o*4); }
  return d; }
 public static byte[] Read(int pid, long addr, int n){ IntPtr h=OpenProcess(0x410,false,pid); byte[] b=new byte[n]; IntPtr r; if(!ReadProcessMemory(h,(IntPtr)addr,b,(IntPtr)n,out r)) return null; return b; }
}
"@
foreach ($p in Get-Process explorer) {
  $m = $p.Modules | Where-Object { $_.ModuleName -like "*$Match*" } | Select-Object -First 1
  if (-not $m) { continue }
  "pid $($p.Id) $($m.ModuleName) base=$('{0:X}' -f [long]$m.BaseAddress)"
  $ex = [Peek]::Exports($m.FileName)
  if (-not $Names) { ($ex.Keys | Where-Object { $_ -match '^g_|^_Z.*g_' } | Sort-Object) -join ' '; continue }
  foreach ($n in $Names) {
    $parts = $n -split ":"; $nm = $parts[0]; $len = if ($parts.Count -gt 1) { [int]$parts[1] } else { 8 }
    if (-not $ex.ContainsKey($nm)) { "$nm : no export"; continue }
    $b = [Peek]::Read($p.Id, [long]$m.BaseAddress + $ex[$nm], [int]$len)
    if (-not $b) { "$nm : read failed"; continue }
    "$nm = " + (($b | ForEach-Object { $_.ToString('X2') }) -join ' ')
  }
}
