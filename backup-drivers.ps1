<#
  Backs up THIS PC's drivers to the Bugout Disk, minus the huge graphics packages.

  Why: after a fresh Windows install you may have no network, and you can't download a
  network driver without a network. These drivers fix that. Graphics drivers are skipped
  by default because they are 95% of the size (often 3-4 GB) and Windows always has a
  basic display driver, so you can download the real one once you're online.
  See docs/drivers.md for the numbers.

  Run in an ADMIN PowerShell, once per PC you own:
    powershell -ExecutionPolicy Bypass -File .\backup-drivers.ps1 -Drive E
#>
param(
  [Parameter(Mandatory = $true)][string]$Drive,
  [switch]$IncludeGraphics,
  [int]$MaxPackageMB = 150
)
$ErrorActionPreference = 'Stop'
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Host 'Please run this from an administrator PowerShell (right-click Start -> Terminal (Admin)).' -ForegroundColor Red; exit 1 }
$letter = $Drive.TrimEnd(':', '\').ToUpper()
if (-not (Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue)) { Write-Host "Drive $letter`: not found." -ForegroundColor Red; exit 1 }

$board = (Get-CimInstance Win32_BaseBoard).Product -replace '[^\w\-]', '-'
$model = (Get-CimInstance Win32_ComputerSystem).Model -replace '[^\w\-]', '-'
$id = if ($board -and $board -notmatch 'To-be-filled|Default') { $board } else { $model }
$dest = "$letter`:\Drivers\$env:COMPUTERNAME`_$id"
$tmp = Join-Path $env:TEMP 'bugout-driver-export'
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $tmp | Out-Null

Write-Host 'Exporting this PC''s third-party drivers (a minute or two)...'
Export-WindowsDriver -Online -Destination $tmp | Out-Null

$kept = @(); $skipped = @()
foreach ($pkg in Get-ChildItem $tmp -Directory) {
  $inf = Get-ChildItem $pkg.FullName -Filter *.inf | Select-Object -First 1
  $class = ''; if ($inf) { $class = ((Get-Content $inf.FullName -TotalCount 120 -ErrorAction SilentlyContinue) -match '^\s*Class\s*=' | Select-Object -First 1) -replace '.*=\s*', '' -replace '[";\s].*', '' }
  $mb = [math]::Round((Get-ChildItem $pkg.FullName -Recurse -File | Measure-Object Length -Sum).Sum / 1MB, 1)
  $why = $null
  if (-not $IncludeGraphics -and $class -eq 'Display') { $why = 'graphics driver (download it once online)' }
  elseif (-not $IncludeGraphics -and $mb -gt $MaxPackageMB) { $why = "larger than $MaxPackageMB MB" }
  if ($why) { $skipped += [pscustomobject]@{ Package = $pkg.Name; Class = $class; MB = $mb; Why = $why } }
  else { Copy-Item $pkg.FullName (Join-Path $dest $pkg.Name) -Recurse -Force; $kept += [pscustomobject]@{ Package = $pkg.Name; Class = $class; MB = $mb } }
}
Remove-Item $tmp -Recurse -Force

$note = @"
Drivers backed up from $env:COMPUTERNAME ($model, board $board) on $(Get-Date -Format 'yyyy-MM-dd').
$($kept.Count) packages kept ($([math]::Round(($kept | Measure-Object MB -Sum).Sum)) MB), $($skipped.Count) skipped ($([math]::Round(($skipped | Measure-Object MB -Sum).Sum)) MB).

INSTALL AFTER A FRESH WINDOWS INSTALL (no internet needed):
  Device Manager -> right-click a device with a yellow "!" -> Update driver -> Browse my computer
  -> pick this folder -> tick "Include subfolders". Do the NETWORK adapter first.
  Or, from an admin Command Prompt (E = this drive's letter):
    pnputil /add-driver "E:\Drivers\$(Split-Path $dest -Leaf)\*.inf" /subdirs /install

SKIPPED (get these online later):
$(($skipped | ForEach-Object { "  - $($_.Class) $($_.MB) MB: $($_.Why)" }) -join "`r`n")

Kept, by type:
$(($kept | Group-Object Class | Sort-Object Count -Descending | ForEach-Object { '  {0,-24} {1,3} packages {2,7:N1} MB' -f $_.Name, $_.Count, ($_.Group | Measure-Object MB -Sum).Sum }) -join "`r`n")
"@
New-Item -ItemType Directory -Force $dest | Out-Null
Set-Content -Path "$dest\READ ME - how to install.txt" -Value $note -Encoding UTF8
Write-Host $note
Write-Host "Saved to $dest" -ForegroundColor Green
