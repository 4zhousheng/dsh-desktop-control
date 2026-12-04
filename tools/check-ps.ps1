param(
  [string]$Root = (Split-Path -Parent $PSScriptRoot)
)

# Syntax-check every PowerShell script in the repository.
# Keep this file ASCII-only: it runs under Windows PowerShell 5.1 without a BOM.

$ErrorActionPreference = 'Stop'
$failed = 0
$checked = 0

$scripts = Get-ChildItem -LiteralPath $Root -Recurse -Filter *.ps1 -File |
  Where-Object { $_.FullName -notlike '*node_modules*' }

foreach ($file in $scripts) {
  $checked++
  $errors = $null
  $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$errors)
  if ($errors -and $errors.Count -gt 0) {
    $failed++
    Write-Output ("FAIL " + $file.FullName)
    foreach ($e in $errors) {
      Write-Output ("  line " + $e.Extent.StartLineNumber + ": " + $e.Message)
    }
  } else {
    Write-Output ("ok   " + (Split-Path -Leaf $file.FullName))
  }

  # BOM-less UTF-8 containing non-ASCII bytes is misread as ANSI by PowerShell 5.1
  $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
  $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
  $nonAscii = $false
  foreach ($b in $bytes) { if ($b -gt 127) { $nonAscii = $true; break } }
  if ($nonAscii -and -not $hasBom) {
    $failed++
    Write-Output ("FAIL " + $file.FullName + " : non-ASCII bytes without a BOM (PowerShell 5.1 will misread it)")
  }
}

Write-Output ""
Write-Output ("checked " + $checked + " file(s), failures: " + $failed)
if ($failed -gt 0) { exit 1 }
