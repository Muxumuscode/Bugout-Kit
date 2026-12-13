# Fix this PC: friendly menu for the Bugout Disk's Windows repair helpers.
param([string]$Choice)
$ErrorActionPreference = 'SilentlyContinue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path; $root = Split-Path -Parent $here
$host.UI.RawUI.WindowTitle = 'Bugout Mux - Fix this PC'
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$board = (Get-CimInstance Win32_BaseBoard).Product; $pcName = $env:COMPUTERNAME

function Show-Menu {
  Clear-Host
  Write-Host ''; Write-Host '  FIX THIS PC' -ForegroundColor Yellow
  Write-Host "  This PC: $pcName  |  motherboard: $board"; Write-Host ''
  Write-Host '   1  Check drive health (is a disk failing?)'
  Write-Host '   2  Install drivers backed up on the Bugout Disk (after a Windows reinstall)'
  Write-Host '   3  Back up THIS PC''s drivers to the Bugout Disk'
  Write-Host '   4  Repair Windows system files (SFC + DISM, 15-30 min)'
  Write-Host '   5  Show what is slowing startup'
  Write-Host '   Q  Quit'; Write-Host ''
}
function Wait-Key { Write-Host ''; Read-Host '  Press Enter to go back' | Out-Null }
function Use-Admin($n) {
  if ($isAdmin) { return $true }
  Write-Host '  This step needs administrator rights. Click Yes on the Windows prompt; it opens in a new window.' -ForegroundColor Yellow
  try { Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Choice $n" -ErrorAction Stop } catch { Write-Host '  Cancelled.' }
  return $false
}

function Step-Health {
  Write-Host '  Drives in this PC:' -ForegroundColor Cyan
  Get-PhysicalDisk | Sort-Object DeviceId | Format-Table @{n='Disk';e={$_.DeviceId}}, FriendlyName, MediaType, @{n='Size GB';e={[math]::Round($_.Size/1GB)}}, HealthStatus, OperationalStatus -AutoSize | Out-Host
  $smart = Get-ChildItem (Join-Path $root 'Tools\Windows\smartmontools') -Recurse -Filter smartctl.exe | Select-Object -First 1 -ExpandProperty FullName
  if ($smart -and $isAdmin) {
    & $smart --scan | ForEach-Object { $d = ($_ -split ' ')[0]; Write-Host "  --- $d ---" -ForegroundColor Cyan
      & $smart -H -A $d | Select-String 'overall-health|result|Reallocated_Sector|Current_Pending|Offline_Uncorrectable|Percentage Used|Media and Data Integrity|Power_On_Hours' | ForEach-Object { '   ' + $_.Line.Trim() } }
  } elseif ($smart) { Write-Host '  (Run Bugout Mux as administrator for the detailed SMART report.)' -ForegroundColor Gray }
  Write-Host ''; Write-Host '  Healthy = keep using it. Warning/Unhealthy, or any Reallocated/Pending sectors above 0 = copy your files off NOW.' -ForegroundColor Yellow
}
function Step-Drivers {
  $sets = Get-ChildItem (Join-Path $root 'Drivers') -Directory
  if (-not $sets) { Write-Host '  No driver backups on the drive yet. Use option 3 on a working PC first.' -ForegroundColor Yellow; return }
  $match = $sets | Where-Object { $board -and $_.Name -match [regex]::Escape($board) } | Select-Object -First 1
  Write-Host '  Driver backups on the drive:'; $i = 0; $sets | ForEach-Object { $i++; Write-Host ("   {0}  {1}{2}" -f $i, $_.Name, $(if ($_ -eq $match) { '   <- matches this PC' } else { '' })) }
  $pick = Read-Host '  Number to install (Enter = the match)'; $set = if ($pick) { $sets[[int]$pick - 1] } else { $match }
  if (-not $set) { Write-Host '  Nothing selected.'; return }
  if (-not (Use-Admin 2)) { return }
  Write-Host "  Installing drivers from $($set.Name)... (graphics drivers are not included: get them from NVIDIA/AMD/Intel later)" -ForegroundColor Cyan
  pnputil /add-driver (Join-Path $set.FullName '*.inf') /subdirs /install | Select-String 'Added|Total|Failed|install' | ForEach-Object { '   ' + $_.Line.Trim() }
  Write-Host '  Done. Restart the PC when convenient.' -ForegroundColor Green
}
function Step-Backup {
  $s = Join-Path $here 'backup-drivers.ps1'
  if (-not (Test-Path $s)) { Write-Host '  backup-drivers.ps1 is missing from the Mux folder.'; return }
  if (-not (Use-Admin 3)) { return }
  & $s -Drive ($root.TrimEnd('\'))
}
function Step-Repair {
  if (-not (Use-Admin 4)) { return }
  Write-Host '  Running DISM (repairs the Windows image; needs internet for best results)...' -ForegroundColor Cyan; DISM /Online /Cleanup-Image /RestoreHealth
  Write-Host '  Running SFC (repairs system files)...' -ForegroundColor Cyan; sfc /scannow
}
function Step-Startup {
  Get-CimInstance Win32_StartupCommand | Sort-Object Name | Format-Table Name, Location, Command -AutoSize -Wrap | Out-Host
  Write-Host '  Turn items off in Task Manager > Startup apps. Nothing is changed here.' -ForegroundColor Gray
}

$steps = @{ '1' = { Step-Health }; '2' = { Step-Drivers }; '3' = { Step-Backup }; '4' = { Step-Repair }; '5' = { Step-Startup } }
if ($Choice -and $steps[$Choice]) { & $steps[$Choice]; Wait-Key }
while ($true) {
  Show-Menu
  $c = (Read-Host '  Choose').Trim().ToUpper()
  if ($c -eq 'Q' -or $c -eq '') { break }
  if ($steps[$c]) { & $steps[$c]; Wait-Key }
}