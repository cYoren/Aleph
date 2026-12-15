# Launches a Windows desktop build, maximizes its window and saves the client
# area as a PNG: the frame a Microsoft Store desktop screenshot shows.
# Used by CI only. Usage: capture_windows_screen.ps1 -Exe path -Out file.png -Wait 15
# A Flutter runner window stays hidden until its first frame, so the window is
# found by process id (hidden ones included) rather than MainWindowHandle, and
# the process is always stopped so the next build can overwrite the exe.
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
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class WinCap {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  public static IntPtr Find(uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p != pid) return true;
      var sb = new StringBuilder(256); GetClassName(h, sb, 256);
      if (sb.ToString() == "FLUTTER_RUNNER_WIN32_WINDOW") { found = h; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
}
"@
}
[void][WinCap]::SetProcessDPIAware()
$p = Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $Exe) -PassThru
try {
  $h = [IntPtr]::Zero
  for ($i = 0; $i -lt 90 -and $h -eq [IntPtr]::Zero; $i++) {
    Start-Sleep 1
    if ($p.HasExited) { throw "app exited with code $($p.ExitCode)" }
    $h = [WinCap]::Find([uint32]$p.Id)
  }
  if ($h -eq [IntPtr]::Zero) { throw "no Flutter window for $Exe" }
  # Flutter shows its window after the first frame (SW_SHOWNORMAL), which would
  # undo an earlier maximize, so wait for it to become visible first.
  for ($j = 0; $j -lt 60 -and -not [WinCap]::IsWindowVisible($h); $j++) { Start-Sleep 1 }
  Write-Host "window found after ${i}s, visible=$([WinCap]::IsWindowVisible($h)) after ${j}s more"
  if (-not [WinCap]::IsWindowVisible($h)) { throw "Flutter never drew a first frame" }
  [void][WinCap]::ShowWindow($h, 3)
  [void][WinCap]::SetForegroundWindow($h)
  Start-Sleep $Wait
  if ($p.HasExited) { throw "app exited with code $($p.ExitCode)" }
  $r = New-Object WinCap+RECT
  [void][WinCap]::GetClientRect($h, [ref]$r)
  $w = $r.R - $r.L; $ht = $r.B - $r.T
  if ($w -le 0 -or $ht -le 0) { throw "empty client area" }
  $bmp = New-Object System.Drawing.Bitmap $w, $ht
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $pt = New-Object WinCap+POINT
  [void][WinCap]::ClientToScreen($h, [ref]$pt)
  $g.CopyFromScreen($pt.X, $pt.Y, 0, 0, $bmp.Size)
  # Fall back to PrintWindow (client area, full content) when the screen copy is blank.
  $c = $bmp.GetPixel([int]($w / 2), [int]($ht / 2))
  $c2 = $bmp.GetPixel([int]($w / 4), [int]($ht / 4))
  if ($c.ToArgb() -eq $c2.ToArgb() -and ($c.R + $c.G + $c.B) -eq 0) {
    Write-Host 'screen copy looks blank, using PrintWindow'
    $hdc = $g.GetHdc(); [void][WinCap]::PrintWindow($h, $hdc, 3); $g.ReleaseHdc($hdc)
  }
  $bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Write-Host "Captured $Out (${w}x${ht})"
} finally {
  Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
  Start-Sleep 2
}
