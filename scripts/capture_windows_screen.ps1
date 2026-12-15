# Launches a Windows desktop build, maximizes its window and saves the client
# area as a PNG: the frame a Microsoft Store desktop screenshot shows.
# Used by CI only. Usage: capture_windows_screen.ps1 -Exe path -Out file.png -Wait 15
param(
  [Parameter(Mandatory)] [string] $Exe,
  [Parameter(Mandatory)] [string] $Out,
  [int] $Wait = 15
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
if (-not ('WinCap' -as [type])) {
  Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class WinCap {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
"@
}
[void][WinCap]::SetProcessDPIAware()
$p = Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $Exe) -PassThru
for ($i = 0; $i -lt 90 -and $p.MainWindowHandle -eq 0; $i++) { Start-Sleep 1; $p.Refresh() }
if ($p.MainWindowHandle -eq 0) { throw "no window for $Exe" }
$h = $p.MainWindowHandle
[void][WinCap]::ShowWindow($h, 3)
[void][WinCap]::SetForegroundWindow($h)
Start-Sleep $Wait
$r = New-Object WinCap+RECT
[void][WinCap]::GetClientRect($h, [ref]$r)
$pt = New-Object WinCap+POINT
[void][WinCap]::ClientToScreen($h, [ref]$pt)
$bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($pt.X, $pt.Y, 0, 0, $bmp.Size)
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
Write-Host "Captured $Out ($($r.R - $r.L)x$($r.B - $r.T))"
