# Install Bugout Mux on this PC, from the Bugout Disk. No admin rights and no internet needed.
#
#   Companion  (~10 MB)  The Mux screen, all emergency cards (English/Spanish), family info, SOS light and the
#                        mesh-radio app. Plug the drive in and it becomes the full Bugout automatically.
#   Pocket     (~3-9 GB) Companion + the most accurate AI this PC can run (up to the 9B), the first-aid, water
#                        and knots books (English + Spanish medicine) and the PDF books. Works with no drive.
#
#   install-bugout.ps1                 menu
#   install-bugout.ps1 -Mode Pocket    no questions (add -Yes to skip the confirmation)
#   install-bugout.ps1 -Uninstall      remove it (asks before deleting your saved family info)
# Run it again any time to update the installed copy from the drive (only changed files are copied).
param([ValidateSet('', 'Companion', 'Pocket')][string]$Mode = '', [switch]$Uninstall, [string]$Path = (Join-Path $env:LOCALAPPDATA 'BugoutMux'), [switch]$Yes, [switch]$Launch)
$ErrorActionPreference = 'Stop'
# Anything that stops the install says so plainly: what stopped, that nothing was deleted, and how to finish.
trap {
  Write-Host "`n  INSTALL STOPPED: $($_.Exception.Message)" -ForegroundColor Red
  Write-Host '  Nothing on this PC was deleted, and your saved info is safe. Fix the reason above (usually: not enough' -ForegroundColor Yellow
  Write-Host '  space, or the drive was unplugged), then run Install on this PC again: it continues where it stopped.' -ForegroundColor Yellow
  try { $_ | Out-String | Set-Content (Join-Path $env:TEMP 'bugout-install-error.txt'); Write-Host "  Details: $env:TEMP\bugout-install-error.txt" } catch { }
  if (-not $Yes) { Read-Host '  Press Enter to close' | Out-Null }
  exit 1
}
$here = Split-Path -Parent $MyInvocation.MyCommand.Path      # <drive>\Mux (or <install>\Mux when uninstalling)
$src = Split-Path -Parent $here
$Path = $Path.TrimEnd('\')
$regKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\BugoutMux'
$host.UI.RawUI.WindowTitle = 'Install Bugout Mux on this PC'
function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }
$shortcuts = @((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Bugout Mux.lnk'), (Join-Path ([Environment]::GetFolderPath('Programs')) 'Bugout Mux.lnk'))

# ---------------- uninstall ----------------
if ($Uninstall) {
  Say "`n  UNINSTALL BUGOUT MUX from $Path`n" Yellow
  if (-not (Test-Path "$Path\Mux\install.json")) { Say '  Not installed here.' Red; Read-Host '  Press Enter to close'; exit 1 }
  Get-Process llamafile, kiwix-serve -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$Path\*" } | Stop-Process -Force
  $keep = $false
  if ((Test-Path "$Path\Mux\data") -and (Get-ChildItem "$Path\Mux\data" -Filter *.json)) {
    $keep = (Read-Host '  Keep your saved family info, checklist and test results? (Y/n)') -notmatch '^[nN]'
  }
  if ($keep) {
    $bak = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Bugout Mux saved data'
    New-Item -ItemType Directory -Force $bak | Out-Null; Copy-Item "$Path\Mux\data\*.json" $bak -Force; Say "  Saved to $bak" Green
  }
  $shortcuts | ForEach-Object { Remove-Item $_ -Force -ErrorAction SilentlyContinue }
  Remove-Item $regKey -Recurse -Force -ErrorAction SilentlyContinue
  # The script is running from inside the folder: delete it after this window closes.
  Start-Process cmd -WindowStyle Hidden -ArgumentList "/c timeout /t 2 >nul & rmdir /s /q `"$Path`""
  Say '  Bugout Mux removed.' Green; Start-Sleep 2; exit 0
}

# ---------------- install ----------------
if (-not (Test-Path "$src\Mux\web\index.html")) { Say '  Run this from the Bugout Disk (Install on this PC.cmd at the top of the drive).' Red; Read-Host '  Press Enter to close'; exit 1 }
$prev = if (Test-Path "$Path\Mux\install.json") { Get-Content "$Path\Mux\install.json" -Raw | ConvertFrom-Json }

# What Pocket would copy: the best AI up to the 9B for THIS PC, and the small first-aid library.
$pocketBooks = 'zimgit-medicine_', 'zimgit-water_', 'zimgit-knots_', 'zimgit-post-disaster_', 'wikipedia_es_medicine_nopic_'
& "$src\AI\pick.ps1" -PickOnly -Quiet -MaxNeedGB 8
$rt = Get-Content "$src\AI\webui\runtime.json" -Raw | ConvertFrom-Json
$model = if ($rt.file -and (Test-Path "$src\AI\models\$($rt.file)")) { Get-Item "$src\AI\models\$($rt.file)" }
$zims = foreach ($b in $pocketBooks) { Get-ChildItem "$src\Knowledge\$b*.zim" -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1 }
$books = Get-ChildItem "$src\Knowledge\Books" -Recurse -File -ErrorAction SilentlyContinue
$engine = @(Get-Item "$src\AI\llamafile.exe" -ErrorAction SilentlyContinue) + @(Get-ChildItem "$src\AI\kiwix-tools-win" -Recurse -File -ErrorAction SilentlyContinue)   # none in the downloaded app
$pocketBytes = (@($model) + $zims + $books + $engine | Where-Object { $_ } | Measure-Object Length -Sum).Sum
$free = (Get-PSDrive ($Path.Substring(0, 1))).Free

if (-not $Mode) {
  Say "`n  INSTALL BUGOUT MUX ON THIS PC" Yellow
  Say "  Into: $Path   (free space on that disk: $([math]::Round($free / 1GB, 1)) GB)$(if ($prev) { "   Installed now: $($prev.mode)" })`n"
  Say '   1  Companion  (about 10 MB)'
  Say '      Emergency cards, family info, SOS light, mesh radio. Plug the drive in for the AI and library.'
  Say ("   2  Pocket     (about {0:N1} GB)" -f ($pocketBytes / 1GB))
  Say ("      Companion + AI {0} + first-aid, water and knots books + PDF books. Works with no drive." -f $(if ($model) { $rt.model } else { '(none found on the drive)' }))
  if ($prev) { Say '   3  Uninstall' }
  $c = Read-Host "`n  Choose 1 or 2$(if ($prev) { ' (or 3)' })"
  if ($c -eq '3' -and $prev) { & $MyInvocation.MyCommand.Path -Uninstall -Path $Path; exit }
  $Mode = if ($c -eq '2') { 'Pocket' } elseif ($c -eq '1') { 'Companion' } else { Say '  Nothing done.'; exit 0 }
}
$need = 20MB + $(if ($Mode -eq 'Pocket') { $pocketBytes } else { 0 })
if ($need + 2GB -gt $free) { Say ("  Not enough space: needs {0:N1} GB plus 2 GB free on that disk." -f ($need / 1GB)) Red; Read-Host '  Press Enter to close'; exit 1 }
if (-not $Yes -and $PSBoundParameters.ContainsKey('Mode')) { if ((Read-Host "  Install $Mode into $Path ? (Y/n)") -match '^[nN]') { exit 0 } }

# Stop a running installed copy so its files can be replaced.
Get-Process llamafile, kiwix-serve -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$Path\*" } | Stop-Process -Force
New-Item -ItemType Directory -Force "$Path\Mux" | Out-Null

# robocopy: only copies what changed, shows progress for big files. /XD data keeps your saved info.
function Copy-Dir($from, $to, [string[]]$extra = @()) { if (Test-Path $from) { robocopy $from $to /E /R:1 /W:1 /NJH /NJS /NDL /NFL @extra | Out-Null } }
function Copy-One($file, $toDir) { New-Item -ItemType Directory -Force $toDir | Out-Null; robocopy (Split-Path $file) $toDir (Split-Path $file -Leaf) /J /R:1 /W:1 /NJH /NJS /NDL /NC /NS | Where-Object { $_ -match '%' } | Select-Object -Last 1 | Out-Null }

$script:stepN = 0; $stepT = if ($Mode -eq 'Pocket') { 5 } else { 2 }
function Step($m) { $script:stepN++; Say ("`n  [{0}/{1}] {2}" -f $script:stepN, $stepT, $m) Cyan }
Step 'Copying the Mux screen and cards...'
Copy-Dir "$src\Mux" "$Path\Mux" @('/XD', 'data', '/XF', 'manifest.sha256', 'install.json', 'mux.config.json')
if (Test-Path "$src\Mux\mux.config.json") { Copy-Item "$src\Mux\mux.config.json" "$Path\Mux" -Force }   # title, emergency number
Get-ChildItem $src -Filter *.pdf | ForEach-Object { Copy-Item $_.FullName $Path -Force }                    # guide + cheat sheet
New-Item -ItemType Directory -Force "$Path\AI\webui" | Out-Null
Copy-Item "$src\AI\webui\kb.md" "$Path\AI\webui" -Force -ErrorAction SilentlyContinue                     # Ask Bugout's knowledge
Copy-Item "$src\AI\pick.ps1" "$Path\AI" -Force -ErrorAction SilentlyContinue                              # picks the AI (for models added later from Storage)

if ($Mode -eq 'Pocket') {
  Step 'Copying the AI engine and library server...'
  Copy-Item "$src\AI\llamafile.exe", "$src\AI\pick.ps1" "$Path\AI" -Force
  Copy-Dir "$src\AI\kiwix-tools-win" "$Path\AI\kiwix-tools-win"
  if ($model) {
    Step ("Copying the AI model {0} ({1:N1} GB): a few minutes from USB 3. The percentage below shows progress." -f $rt.model, ($model.Length / 1GB))
    Get-ChildItem "$Path\AI\models\*.gguf" -ErrorAction SilentlyContinue | Where-Object Name -ne $model.Name | ForEach-Object { Remove-Item $_.FullName, "$($_.FullName).safety.json" -Force -ErrorAction SilentlyContinue }   # older/other model
    Copy-One $model.FullName "$Path\AI\models"
    if (Test-Path "$($model.FullName).safety.json") { Copy-Item "$($model.FullName).safety.json" "$Path\AI\models" -Force }   # its safety-test result

  }
  if (-not $model) { $script:stepN++ }
  Step 'Copying the first-aid library and books...'
  New-Item -ItemType Directory -Force "$Path\Knowledge" | Out-Null
  foreach ($z in $zims) {
    Get-ChildItem "$Path\Knowledge\*.zim" | Where-Object { ($_.Name -replace '_\d{4}-\d\d\.zim$', '') -eq ($z.Name -replace '_\d{4}-\d\d\.zim$', '') -and $_.Name -ne $z.Name } | Remove-Item -Force
    Copy-One $z.FullName "$Path\Knowledge"
  }
  Copy-Dir "$src\Knowledge\Books" "$Path\Knowledge\Books"
} elseif ($prev.mode -eq 'Pocket') {
  Say '  Switching to Companion: removing the installed AI and library to free space.' Yellow
  Remove-Item "$Path\AI\models", "$Path\Knowledge", "$Path\AI\kiwix-tools-win", "$Path\AI\llamafile.exe" -Recurse -Force -ErrorAction SilentlyContinue
}

# Remember what was installed (the launcher looks for this file to know it runs from the PC).
$ver = (Get-Content "$src\Mux\web\cards.json" -Raw | ConvertFrom-Json).version
@{ mode = $Mode; installed = (Get-Date -Format 'yyyy-MM-dd HH:mm'); version = $ver; model = $(if ($Mode -eq 'Pocket' -and $model) { $rt.model } else { $null }) } | ConvertTo-Json | Set-Content "$Path\Mux\install.json" -Encoding UTF8

Step 'Adding the Start menu and desktop shortcuts...'
# Start menu + desktop shortcuts, and an entry in Settings > Apps so it can be removed like any app.
$ws = New-Object -ComObject WScript.Shell
foreach ($l in $shortcuts) {
  $s = $ws.CreateShortcut($l); $s.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Minimized -File `"$Path\Mux\bugout-mux.ps1`""
  $s.WorkingDirectory = "$Path\Mux"; $s.IconLocation = "$env:SystemRoot\System32\shell32.dll,43"; $s.Description = 'Bugout Mux: emergency cards, offline AI and library'; $s.Save()
}
$size = [int]((Get-ChildItem $Path -Recurse -File | Measure-Object Length -Sum).Sum / 1KB)
New-Item $regKey -Force | Out-Null
@{ DisplayName = 'Bugout Mux'; DisplayVersion = "$ver"; Publisher = 'Bugout Disk'; InstallLocation = $Path; EstimatedSize = $size; NoModify = 1; NoRepair = 1
   UninstallString = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$Path\Mux\install-bugout.ps1`" -Uninstall -Path `"$Path`"" }.GetEnumerator() |
  ForEach-Object { New-ItemProperty $regKey -Name $_.Key -Value $_.Value -PropertyType $(if ($_.Value -is [int]) { 'DWord' } else { 'String' }) -Force | Out-Null }

Say ("`n  Done: Bugout Mux {0} installed ({1}). Open it from the desktop or Start menu: 'Bugout Mux'." -f $Mode, $(if ($size -gt 1MB) { '{0:N1} GB' -f ($size / 1MB) } else { '{0:N0} MB' -f ($size / 1KB) })) Green
if ($Mode -eq 'Companion') { Say '  Plug in the Bugout Disk any time: the AI and full library switch on by themselves.' }
else { Say '  It works with no drive. Plugging the drive in adds the full library (and a bigger AI if this PC can run one).' }
Say '  Run this again after updating the drive to update the PC copy.'
# -Launch (Setup.cmd in the downloaded app): open it now; its first screen sets up the AI and library.
if ($Launch) { Start-Process powershell -WindowStyle Minimized -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$Path\Mux\bugout-mux.ps1`""; exit 0 }
if (-not $Yes) { Read-Host "`n  Press Enter to close" }
