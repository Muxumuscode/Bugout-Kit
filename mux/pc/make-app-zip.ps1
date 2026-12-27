# Build the downloadable Bugout Kit app for Windows: a small zip (no AI or books inside).
# Someone unzips it and runs Setup.cmd: it installs the app on their PC (no admin rights) and opens it.
# The app's first screen explains what it is for and downloads the AI and library, onto the PC
# and/or a Bugout drive it can make from any USB drive.
#   mux\pc\make-app-zip.ps1                       -> dist\BugoutMux-Windows.zip
# The offline mesh-radio app goes in too (releases need it): from Bugout Kit installed on this PC, or -MeshFrom E:\Mux\mesh.
param([string]$Out, [string]$MeshFrom = "$env:LOCALAPPDATA\BugoutMux\Mux\mesh")
$ErrorActionPreference = 'Stop'
$repo = Split-Path (Split-Path $PSScriptRoot)
if (-not $Out) { $Out = Join-Path $repo 'dist\BugoutMux-Windows.zip' }
# The card pack must match the card files, or readers would refuse this release's cards.
. "$PSScriptRoot\reader-cards.ps1"; "Card pack $((Get-CardPack "$repo\mux\web").version)"
$tmp = Join-Path $env:TEMP "bugoutmux-zip-$PID"; $app = Join-Path $tmp 'Bugout Kit'
New-Item -ItemType Directory -Force "$app\Mux", "$app\AI\webui" | Out-Null

Copy-Item "$repo\mux\pc\*.ps1" "$app\Mux" -Exclude 'make-app-zip.ps1'
Copy-Item "$repo\backup-drivers.ps1" "$app\Mux" -ErrorAction SilentlyContinue
Copy-Item "$repo\mux\web" "$app\Mux\web" -Recurse
# The Linux part as well: a Bugout drive made on Windows must also work on Linux. (Same files as tools/make-linux-app.py.)
Copy-Item "$repo\mux\linux\*.py", "$repo\mux\linux\bugout-kit.svg" "$app\Mux"
New-Item -ItemType Directory -Force "$app\Mux\linux" | Out-Null; Copy-Item "$repo\mux\linux\*.sh", "$repo\mux\linux\READ ME.txt" "$app\Mux\linux"
# What the app puts on a Bugout drive it makes: folder notes, Ask Bugout launchers, phone setup, the guide.
New-Item -ItemType Directory -Force "$app\Mux\template" | Out-Null
Copy-Item "$repo\drive" "$app\Mux\template\drive" -Recurse; Copy-Item "$repo\guide" "$app\Mux\template\guide" -Recurse
if ($MeshFrom -and (Test-Path "$MeshFrom\index.html.gz")) { Copy-Item $MeshFrom "$app\Mux\mesh" -Recurse; "Mesh radio app from $MeshFrom" }
else { Write-Host "NO MESH RADIO APP in this zip: do not release it. Give -MeshFrom a folder with index.html.gz." -ForegroundColor Red }
Copy-Item "$repo\drive\AI\pick.ps1" "$app\AI"
Copy-Item "$repo\drive\AI\webui\kb.md" "$app\AI\webui"

Set-Content "$app\Setup.cmd" -Encoding ASCII -Value "@echo off`r`nrem Install Bugout Kit on this PC and open it. No admin rights needed. The first screen sets up the AI and library.`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0Mux\install-bugout.ps1`" -Mode Companion -Yes -Launch %*`r`nif errorlevel 1 pause"
Set-Content "$app\READ ME.txt" -Encoding UTF8 -Value @'
BUGOUT KIT - help in an emergency when there is no internet

1. Double-click Setup.cmd. It installs Bugout Kit for you (no admin rights) and opens it.
   Windows may warn that the file is from the internet: choose "More info", then "Run anyway".
2. The first screen explains what it does and asks where to keep the AI and the library:
   on this PC, on a Bugout drive (any USB drive; nothing on it is erased), or both.
3. Let the downloads finish while you still have internet. After that, everything works offline.

Got a Bugout drive? Run "Install on this PC.cmd" on the drive instead: no internet needed.
  Companion  about 10 MB, plus the phone kit (about 220 MB) if you want it
  Pocket     the smallest install that does everything with no drive (4-9 GB):
             AI, vault, first-aid books, and setting up a phone
  Full copy  everything on the drive, so this PC can make new Bugout drives

Remove it any time: Settings > Apps > Bugout Kit > Uninstall.
'@

New-Item -ItemType Directory -Force (Split-Path $Out) | Out-Null
Remove-Item $Out -Force -ErrorAction SilentlyContinue
Compress-Archive -Path $app -DestinationPath $Out
Remove-Item $tmp -Recurse -Force
"{0}  ({1:N1} MB)" -f $Out, ((Get-Item $Out).Length / 1MB)
