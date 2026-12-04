param(
  [Parameter(Mandatory = $true)][string]$In,
  [Parameter(Mandatory = $true)][string]$Out,
  [Parameter(Mandatory = $true)][int]$Width,
  [int]$Grid = 1
)

# Normalize a screenshot for the model: downscale to a declared width and draw
# an edge ruler only, so the coordinate space stays readable without covering
# the content with grid lines.
# Keep this file ASCII-only; it runs under Windows PowerShell 5.1.

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$img = [System.Drawing.Image]::FromFile($In)
try {
  $srcW = $img.Width
  $srcH = $img.Height
  $outW = $Width
  $outH = [int][Math]::Round($srcH * $outW / $srcW)

  $bmp = New-Object System.Drawing.Bitmap($outW, $outH)
  try {
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
      $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
      $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
      $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
      $g.DrawImage($img, 0, 0, $outW, $outH)

      if ($Grid -eq 1) {
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::None
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit

        $bar = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(150, 8, 12, 20))
        $g.FillRectangle($bar, 0, 0, $outW, 18)
        $g.FillRectangle($bar, 0, 0, 40, $outH)

        $tick = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(190, 125, 211, 252), 1)
        $edge = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(90, 56, 189, 248), 1)
        $g.DrawLine($edge, 0, 18, $outW, 18)
        $g.DrawLine($edge, 40, 0, 40, $outH)

        for ($x = 50; $x -lt $outW; $x += 50) {
          $len = if (($x % 100) -eq 0) { 7 } else { 4 }
          $g.DrawLine($tick, $x, 18 - $len, $x, 17)
        }
        for ($y = 50; $y -lt $outH; $y += 50) {
          $len = if (($y % 100) -eq 0) { 7 } else { 4 }
          $g.DrawLine($tick, 40 - $len, $y, 39, $y)
        }

        $font = New-Object System.Drawing.Font('Consolas', 8, [System.Drawing.FontStyle]::Bold)
        $brush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(240, 186, 230, 253))
        for ($x = 100; $x -lt $outW; $x += 100) {
          $g.DrawString([string]$x, $font, $brush, [single]($x + 2), [single]1)
        }
        for ($y = 100; $y -lt $outH; $y += 100) {
          $g.DrawString([string]$y, $font, $brush, [single]1, [single]($y + 1))
        }
      }
    } finally {
      $g.Dispose()
    }

    $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
    $ep = New-Object System.Drawing.Imaging.EncoderParameters(1)
    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]90)
    $bmp.Save($Out, $codec, $ep)
  } finally {
    $bmp.Dispose()
  }

  @{ srcW = $srcW; srcH = $srcH; outW = $outW; outH = $outH } | ConvertTo-Json -Compress
} finally {
  $img.Dispose()
}
