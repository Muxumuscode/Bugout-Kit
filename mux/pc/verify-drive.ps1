# Check the Bugout Disk: every file the builder put on it is compared with the checksum it had when it was made.
# Finds files that are missing, damaged (bad sectors, a pulled cable mid-copy) or changed.
# Your own files (Vault, Documents, Mux\data, Fedora's save file) are not checked: they are meant to change.
#   verify-drive.ps1           ask quick or full
#   verify-drive.ps1 -Make     (builder) write Mux\manifest.sha256 for the drive as it is now
param([switch]$Make, [ValidateSet('', 'quick', 'full')][string]$Mode = '')
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = (Split-Path -Parent $here).TrimEnd('\')
$man = Join-Path $here 'manifest.sha256'
$skip = '^(Vault|Documents|persistence|Mux\\data|System Volume Information|\$RECYCLE\.BIN)\\|^Mux\\manifest\.sha256$|^AI\\webui\\runtime\.json$|\.safety(-phone)?\.json$|\.tmp$|\.part$'
function Get-Rel($f) { $f.FullName.Substring($root.Length + 1) }

if ($Make) {
  $files = Get-ChildItem $root -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { (Get-Rel $_) -notmatch $skip }
  $i = 0; $total = ($files | Measure-Object Length -Sum).Sum; $done = 0
  $lines = foreach ($f in $files) {
    $i++; $done += $f.Length
    Write-Progress -Activity 'Making the drive checksum list' -Status (Get-Rel $f) -PercentComplete ([int](100 * $done / [math]::Max($total, 1)))
    '{0} {1} {2}' -f (Get-FileHash $f.FullName -Algorithm SHA256).Hash, $f.Length, (Get-Rel $f)
  }
  [IO.File]::WriteAllLines($man, [string[]]$lines, (New-Object Text.UTF8Encoding $false))
  Write-Host ("Checksum list written: {0} files, {1:N1} GB" -f $i, ($total / 1GB)); return
}

$host.UI.RawUI.WindowTitle = 'Check the Bugout Disk'
Write-Host ''; Write-Host '  CHECK THE BUGOUT DISK' -ForegroundColor Yellow
if (-not (Test-Path $man)) { Write-Host '  No checksum list (Mux\manifest.sha256) on this drive. Rebuild the drive with the builder to create one.' -ForegroundColor Red; Read-Host '  Press Enter to close'; return }
$list = Get-Content $man -Encoding UTF8 | Where-Object { $_ } | ForEach-Object { $h, $s, $p = $_ -split ' ', 3; [pscustomobject]@{ Hash = $h; Size = [int64]$s; Path = $p } } | Where-Object { $_.Path -notmatch $skip }
$gb = ($list | Measure-Object Size -Sum).Sum / 1GB
if (-not $Mode) {
  Write-Host ("  {0} files, {1:N0} GB." -f $list.Count, $gb)
  Write-Host '   1  Quick check: every file is there with the right size (seconds)'
  Write-Host ("   2  Full check: read every byte and compare checksums (about {0:N0} minutes on USB 3)" -f [math]::Max(1, $gb * 1024 / 150 / 60))
  $Mode = if ((Read-Host '  Choose 1 or 2') -eq '2') { 'full' } else { 'quick' }
}
$bad = New-Object Collections.Generic.List[string]; $miss = New-Object Collections.Generic.List[string]
$done = 0; $total = ($list | Measure-Object Size -Sum).Sum; $t0 = Get-Date
foreach ($e in $list) {
  $f = Join-Path $root $e.Path
  if (-not (Test-Path -LiteralPath $f)) { $miss.Add($e.Path); continue }
  if ((Get-Item -LiteralPath $f -Force).Length -ne $e.Size) { $bad.Add("$($e.Path)  (size changed)"); continue }
  if ($Mode -eq 'full') {
    $done += $e.Size
    Write-Progress -Activity 'Reading every file' -Status $e.Path -PercentComplete ([int](100 * $done / [math]::Max($total, 1)))
    try { if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne $e.Hash) { $bad.Add("$($e.Path)  (contents damaged or changed)") } }
    catch { $bad.Add("$($e.Path)  (could not be read: $($_.Exception.Message))") }
  }
}
Write-Progress -Activity 'Reading every file' -Completed
Write-Host ''
if (-not $bad.Count -and -not $miss.Count) { Write-Host ("  ALL GOOD: {0} files checked ({1} check, {2:N0} min)." -f $list.Count, $Mode, ((Get-Date) - $t0).TotalMinutes) -ForegroundColor Green }
else {
  if ($miss.Count) { Write-Host ("  MISSING ({0}):" -f $miss.Count) -ForegroundColor Red; $miss | Select-Object -First 40 | ForEach-Object { Write-Host "    $_" } }
  if ($bad.Count) { Write-Host ("  DAMAGED OR CHANGED ({0}):" -f $bad.Count) -ForegroundColor Red; $bad | Select-Object -First 40 | ForEach-Object { Write-Host "    $_" } }
  Write-Host ''
  Write-Host '  What to do: copy those files again from the builder (or your backup drive). If many files are damaged,' -ForegroundColor Yellow
  Write-Host '  the drive or its cable may be failing: run Fix this PC -> 1 (drive health) and replace the drive if it shows errors.' -ForegroundColor Yellow
  $rep = Join-Path $env:TEMP 'bugout-check.txt'; ($miss | ForEach-Object { "MISSING  $_" }) + ($bad | ForEach-Object { "BAD      $_" }) | Set-Content $rep; Write-Host "  Full list: $rep"
}
Read-Host '  Press Enter to close'
