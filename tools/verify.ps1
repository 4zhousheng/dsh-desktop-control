param(
  [string]$Overlay = (Join-Path (Split-Path -Parent $PSScriptRoot) 'overlay.ps1')
)

# Manual acceptance test for the parts that no unit test can cover:
#   1. the overlay's embedded C# compiles
#   2. the shard pointer renders
#   3. both system cursor ids are swapped and then restored
#
# Screen captures do not contain the mouse pointer, so the check reads the
# cursor handle straight from the system and paints it into a bitmap.
# Keep this file ASCII-only: it runs under Windows PowerShell 5.1 without a BOM.

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

if (-not (Test-Path -LiteralPath $Overlay)) { Write-Output 'FAIL overlay.ps1 not found'; exit 1 }

Add-Type -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public static class CursorAcceptance {
  [DllImport("user32.dll")] public static extern IntPtr LoadCursor(IntPtr h, IntPtr name);
  [DllImport("user32.dll")] public static extern bool DrawIconEx(IntPtr hdc, int x, int y, IntPtr hIcon, int cx, int cy, int istep, IntPtr flick, int flags);
  [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint b, IntPtr c, uint d);

  public static int Blue(int id, out int ink) {
    ink = 0;
    IntPtr h = LoadCursor(IntPtr.Zero, (IntPtr)id);
    if (h == IntPtr.Zero) return -1;
    Bitmap bmp = new Bitmap(220, 220, PixelFormat.Format32bppArgb);
    using (Graphics g = Graphics.FromImage(bmp)) {
      g.Clear(Color.FromArgb(255, 0, 0, 0));
      IntPtr hdc = g.GetHdc();
      DrawIconEx(hdc, 60, 60, h, 0, 0, 0, IntPtr.Zero, 3);
      g.ReleaseHdc(hdc);
    }
    int blue = 0;
    for (int y = 0; y < 220; y++) for (int x = 0; x < 220; x++) {
      Color c = bmp.GetPixel(x, y);
      if (c.R == 0 && c.G == 0 && c.B == 0) continue;
      ink++;
      if (c.B > c.R + 35 && c.B > 110) blue++;
    }
    bmp.Dispose();
    return blue;
  }
  public static void Restore() { SystemParametersInfo(0x0057, 0, IntPtr.Zero, 0x0001 | 0x0002); }
}
"@ -ReferencedAssemblies 'System.Drawing'

$fails = 0
function Check([string]$label, [bool]$ok) {
  if ($ok) { Write-Output ("ok   " + $label) } else { Write-Output ("FAIL " + $label); $script:fails++ }
}

# --- 1. compile the overlay's C# ---
$lines = [System.IO.File]::ReadAllLines($Overlay)
$start = -1; $end = -1
for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -like '*Add-Type*-TypeDefinition*') { $start = $i + 1; break } }
for ($i = $start; $i -lt $lines.Count; $i++) { if ($lines[$i] -eq '"@') { $end = $i; break } }
Check 'overlay.ps1 advertises a C# block' ($start -gt 0 -and $end -gt $start)
$cs = ($lines[$start..($end - 1)]) -join "`r`n"
try {
  Add-Type -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -TypeDefinition $cs -ErrorAction Stop
  Check 'overlay C# compiles' $true
} catch {
  Check ('overlay C# compiles: ' + $_.Exception.Message) $false
  exit 1
}

# --- 2. render ---
$hot = 0
try {
  $bmp = [GemCursor]::Render([single]1.0, [ref]$hot)
  Check ('shard renders ' + $bmp.Width + 'px, hotspot ' + $hot) ($bmp.Width -ge 40 -and $hot -eq [int]($bmp.Width / 2))
  $icon = [OverlayNative]::BuildIcon($bmp, $hot, $hot)
  Check 'icon builds' ($icon -ne [IntPtr]::Zero)
  $bmp.Dispose()
} catch {
  Check ('shard render: ' + $_.Exception.Message) $false
  exit 1
}

# --- 3. swap, inspect, restore ---
[void][CursorAcceptance]::Restore()
Start-Sleep -Milliseconds 300
$inkA = 0; $baseArrow = [CursorAcceptance]::Blue(32512, [ref]$inkA)
$inkH = 0; $baseHand = [CursorAcceptance]::Blue(32649, [ref]$inkH)

$result = [OverlayNative]::ApplySystemCursor($icon)
Check ('both cursor ids swapped (' + $result.Trim() + ')') ($result -like '*32512=ok*' -and $result -like '*32649=ok*')
Start-Sleep -Milliseconds 300

$inkA2 = 0; $onArrow = [CursorAcceptance]::Blue(32512, [ref]$inkA2)
$inkH2 = 0; $onHand = [CursorAcceptance]::Blue(32649, [ref]$inkH2)
$inkI2 = 0; $onIbeam = [CursorAcceptance]::Blue(32513, [ref]$inkI2)

Check ('arrow is blue after swap (blue=' + $onArrow + ')') ($onArrow -gt 50 -and $onArrow -gt $baseArrow)
Check ('hand is blue after swap (blue=' + $onHand + ')') ($onHand -gt 50 -and $onHand -gt $baseHand)
Check ('arrow and hand are the same icon') ($inkA2 -eq $inkH2 -and $onArrow -eq $onHand)
Check ('I-beam left untouched') ($onIbeam -eq 0)

[CursorAcceptance]::Restore()
Start-Sleep -Milliseconds 400
$inkR = 0; $restored = [CursorAcceptance]::Blue(32512, [ref]$inkR)
Check ('arrow restored (blue=' + $restored + ')') ($restored -eq 0)

Write-Output ""
if ($fails -gt 0) { Write-Output ("failures: " + $fails); exit 1 }
Write-Output 'all checks passed'
