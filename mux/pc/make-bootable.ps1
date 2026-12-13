# Make a USB drive bootable with Ventoy, for Bugout Mux ("Make a Bugout drive", bootable). ERASES THE DRIVE.
# Bugout Mux downloads and checks Ventoy first, then starts this script with admin rights (Windows asks you).
# It checks everything again itself before it touches the disk, and writes what happened to -Result:
#   { ok, letter, msg }
# Refuses: Windows' own disk, the disk this PC starts from, a disk that is not USB, a letter that is not on that disk.
#   make-bootable.ps1 -DiskNumber 3 -Letter F: -Ventoy C:\...\Ventoy2Disk.exe -Result C:\...\result.json [-DryRun]
param([Parameter(Mandatory)][int]$DiskNumber, [Parameter(Mandatory)][string]$Letter, [Parameter(Mandatory)][string]$Ventoy, [Parameter(Mandatory)][string]$Result, [string]$Label = 'BUGOUT', [switch]$DryRun)
$ErrorActionPreference = 'Stop'
function Done($ok, $msg, $letter = $null) { @{ ok = $ok; msg = $msg; letter = $letter } | ConvertTo-Json | Set-Content $Result -Encoding UTF8; exit $(if ($ok) { 0 } else { 1 }) }
try {
  $Letter = $Letter.TrimEnd('\').TrimEnd(':').ToUpper()
  $disk = Get-Disk -Number $DiskNumber
  if ($disk.IsSystem -or $disk.IsBoot) { Done $false "Disk $DiskNumber is the one Windows runs from. Nothing was changed." }
  if ("$($disk.BusType)" -ne 'USB') { Done $false "Disk $DiskNumber is not a USB drive ($($disk.BusType)). Nothing was changed." }
  $sysDisk = (Get-Partition -DriveLetter $env:SystemDrive.Substring(0, 1)).DiskNumber
  if ($sysDisk -eq $DiskNumber) { Done $false 'That disk holds Windows. Nothing was changed.' }
  $onDisk = @(Get-Partition -DiskNumber $DiskNumber | Where-Object DriveLetter | ForEach-Object { "$($_.DriveLetter)" })
  if ($onDisk -notcontains $Letter) { Done $false "Drive $Letter`: is not on disk $DiskNumber any more (was it unplugged?). Nothing was changed." }
  if (-not (Test-Path $Ventoy)) { Done $false 'Ventoy2Disk.exe is missing.' }
  if ($DryRun) { Done $true "Dry run: would install Ventoy on disk $DiskNumber ($($disk.FriendlyName), $([math]::Round($disk.Size / 1GB)) GB, drives $($onDisk -join ', '))." "$Letter`:" }

  # MBR works on old and new PCs; GPT only for disks over 2 TB. Secure Boot support stays on (Ventoy's default).
  $vdir = Split-Path $Ventoy
  Remove-Item "$vdir\cli_done.txt", "$vdir\cli_log.txt", "$vdir\cli_percent.txt" -Force -ErrorAction SilentlyContinue
  $args2 = @('VTOYCLI', '/I', "/PhyDrive:$DiskNumber"); if ($disk.Size -gt 2TB) { $args2 += '/GPT' }
  $p = Start-Process $Ventoy -ArgumentList $args2 -WorkingDirectory $vdir -WindowStyle Hidden -PassThru
  $t0 = Get-Date
  while (-not (Test-Path "$vdir\cli_done.txt")) {
    if (((Get-Date) - $t0).TotalMinutes -gt 15) { Done $false 'Ventoy did not finish in 15 minutes.' }
    if ($p.HasExited -and -not (Test-Path "$vdir\cli_done.txt")) { Start-Sleep 2; if (-not (Test-Path "$vdir\cli_done.txt")) { break } }
    Start-Sleep 1
  }
  $code = if (Test-Path "$vdir\cli_done.txt") { (Get-Content "$vdir\cli_done.txt" -Raw).Trim() } else { 'none' }
  if ($code -ne '0') { $log = if (Test-Path "$vdir\cli_log.txt") { (Get-Content "$vdir\cli_log.txt" | Select-Object -Last 5) -join ' / ' } else { '' }; Done $false "Ventoy reported failure ($code). $log" }

  # The big partition Ventoy made (exFAT, label "Ventoy") gets the drive letter back and the BUGOUT label.
  Update-HostStorageCache
  $vol = $null
  for ($i = 0; $i -lt 20 -and -not $vol; $i++) { Start-Sleep 1; $vol = Get-Partition -DiskNumber $DiskNumber | Get-Volume | Where-Object { $_.FileSystemLabel -eq 'Ventoy' } | Select-Object -First 1 }
  if (-not $vol) { Done $false 'Ventoy finished but its data partition did not appear. Unplug the drive and plug it back in.' }
  $part = Get-Partition -DiskNumber $DiskNumber | Where-Object { ($_ | Get-Volume).FileSystemLabel -eq 'Ventoy' } | Select-Object -First 1
  if (-not $part.DriveLetter) { $free = [char[]](68..90) | Where-Object { -not (Test-Path "$($_):\") } | Select-Object -First 1; Set-Partition -InputObject $part -NewDriveLetter $free; $part = Get-Partition -DiskNumber $DiskNumber -PartitionNumber $part.PartitionNumber }
  try { Set-Volume -DriveLetter $part.DriveLetter -NewFileSystemLabel $Label } catch {}
  Done $true 'ok' "$($part.DriveLetter):"
} catch { Done $false $_.Exception.Message }
