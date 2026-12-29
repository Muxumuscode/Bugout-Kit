<#
  PREPARE YOUR PHONE for the Bugout Disk (run from the drive on a Windows PC).

  Installs ONE app, Bugout Kit, that does everything: emergency cards, Ask Bugout (offline AI),
  the offline library, and buttons for the vault, maps and guide. Pick how much lives on the phone:

    Pocket (default)  Bugout Kit + a pocket pack that works with NO drive and NO signal:
                      a small offline AI (the 4B, on phones with 7 GB of RAM or more), the medical and
                      water field guides, and the guide PDFs. About 2.8 GB.
    Drive             Bugout Kit only (~25 MB). Without the drive you still get the
                      emergency cards; plug the drive in for the AI and library.

  Either way, plugging the Bugout Disk in by USB-C switches Bugout Kit to full mode:
  the strongest AI your phone can run, the whole library, the vault.

  Also installed: Meshtastic (text family over LoRa mesh radios, paired by Bluetooth) and
  Briar (messages phone-to-phone over Bluetooth/Wi-Fi when there is no signal).

  On the phone first: Settings -> About phone -> tap "Build number" 7 times -> Developer options
  -> USB debugging ON. Plug it into the PC and tap "Allow". Then run "Prepare my phone.cmd"
  (or "Prepare my phone.cmd Drive" for the smallest setup). Turn USB debugging off afterwards.
#>
param([ValidateSet('Pocket', 'Drive')][string]$Mode = 'Pocket', [switch]$Games)
$ErrorActionPreference = 'Continue'
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
$adb = Get-ChildItem "$PSScriptRoot\platform-tools-windows" -Recurse -Filter adb.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
if (-not $adb) { Write-Host 'adb.exe not found in Tools\Android\platform-tools-windows' -ForegroundColor Red; exit 1 }
$pkg = 'io.github.muxumuscode.bugoutmux'
function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }
function Sh($cmd) { (& $adb shell $cmd 2>$null) -join "`n" }
function FreeGB { $l = (Sh 'df -k /sdcard') -split "`n" | Select-Object -Last 1; [math]::Round([double](($l -split '\s+')[3]) / 1MB, 1) }

Say "`n  PREPARE MY PHONE - Bugout Kit  (mode: $Mode)`n" Yellow
& $adb start-server 2>$null | Out-Null
Say '  Waiting for the phone (USB debugging on, tap Allow on the phone)...'
& $adb wait-for-device
if (((& $adb get-state 2>&1) -join '') -notmatch 'device') { Say "  Phone not ready. Tap 'Allow USB debugging' on the phone and run this again." Red; exit 1 }
$model = (Sh 'getprop ro.product.model').Trim(); $brand = (Sh 'getprop ro.product.manufacturer').Trim()
$abi = (Sh 'getprop ro.product.cpu.abi').Trim(); $sdk = [int](Sh 'getprop ro.build.version.sdk').Trim()
$ramGB = [math]::Round([double]([regex]::Match((Sh 'cat /proc/meminfo'), 'MemTotal:\s+(\d+)').Groups[1].Value) / 1MB, 1)
$free0 = FreeGB
Say ("  Phone : {0} {1}  |  Android API {2}  |  RAM {3} GB  |  free storage {4} GB" -f $brand, $model, $sdk, $ramGB, $free0) Green
if ($abi -ne 'arm64-v8a') { Say "  This phone's processor ($abi) is not supported by Bugout Kit (needs 64-bit ARM)." Red; exit 1 }
if ($sdk -lt 30) { Say '  Bugout Kit needs Android 11 or newer.' Red; exit 1 }

# ---- 1. apps ----
Say "`n  1/3 Installing apps" Cyan
$apps = 'BugoutMux', 'KeePassDX', 'OrganicMaps', 'MaterialFiles', 'Meshtastic', 'Briar'; if ($Games) { $apps += 'RetroArch-aarch64' }
foreach ($a in $apps) {
  $apk = "$PSScriptRoot\APKs\$a.apk"; if (-not (Test-Path $apk)) { Say "      missing $a.apk" Yellow; continue }
  $r = (& $adb install -r -g $apk 2>&1) -join ' '
  if ($r -match 'Success') { Say "      $a installed" } else { Say "      $a : $r" Yellow }
}
& $adb shell appops set --uid $pkg MANAGE_EXTERNAL_STORAGE allow 2>$null
& $adb shell appops set --uid me.zhanghai.android.files MANAGE_EXTERNAL_STORAGE allow 2>$null
Say '      Bugout Kit allowed to read the drive when it is plugged in'

# ---- 2. pocket pack ----
Say "`n  2/3 What lives on the phone" Cyan
$dst = '/sdcard/Bugout/pocket'
if ($Mode -eq 'Drive') { Say '      Just the app. Emergency cards work without the drive; plug it in for everything else.' }
else {
  $ai = if ($ramGB -ge 7) { 'Qwen3.5-4B-Q4_K_M.gguf' } else { $null }
  $files = @()
  if ($ai -and (Test-Path "$root\AI\models\$ai")) { $files += Get-Item "$root\AI\models\$ai" } elseif (-not $ai) { Say '      This phone has under 7 GB of RAM: no pocket AI is copied (cards and books still work). With 4 GB or more it can download its own small AI, 1 GB: Tools, This phone.' Yellow }
  # Its safety-test result goes with the AI, and the medicine book comes in your library languages (as in the app's Set up a phone).
  if ($files -and (Test-Path "$($files[0].FullName).safety-phone.json")) { $files += Get-Item "$($files[0].FullName).safety-phone.json" }
  $langs = @('es'); try { $langs = @(Get-Content "$root\Mux\data\langs.json" -Raw -ErrorAction Stop | ConvertFrom-Json | ForEach-Object { $_ }) } catch {}
  foreach ($o in @('zimgit-medicine', 'zimgit-water', 'zimgit-knots') + @($langs | ForEach-Object { "wikipedia_${_}_medicine_nopic" })) { $files += Get-ChildItem "$root\Knowledge\$o*.zim" -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1 }
  $files += Get-ChildItem $root -Filter '*.pdf'
  $files = $files | Where-Object { $_ }
  $needGB = ($files | Measure-Object Length -Sum).Sum / 1GB
  if ($needGB + 2 -gt $free0) { Say ("      Not enough space: the pocket pack needs {0:N1} GB plus 2 GB free. Free up space or use: Prepare my phone.cmd Drive" -f $needGB) Red; exit 1 }
  & $adb shell mkdir -p $dst 2>$null
  # Swap out an older pocket AI if the phone's best one changed.
  if ($ai) { (Sh "ls $dst") -split "`n" | Where-Object { $_ -match '\.gguf$' -and $_.Trim() -ne $ai } | ForEach-Object { & $adb shell rm "$dst/$($_.Trim())" } }
  foreach ($f in $files) {
    $have = (Sh "stat -c %s '$dst/$($f.Name)' 2>/dev/null").Trim()
    if ($have -eq "$($f.Length)") { Say "      $($f.Name) (already there)"; continue }
    Say ("      {0} ({1:N0} MB)..." -f $f.Name, ($f.Length / 1MB)); & $adb push $f.FullName "$dst/" | Out-Null
  }
}

# ---- 3. done ----
$used = [math]::Round($free0 - (FreeGB), 2)
Say "`n  3/3 Done. Space used on the phone: about $used GB" Green
Say '  On the phone:'
Say '   1. Open Bugout Kit once. If it asks for "All files access", allow it (it only reads the drive).'
Say '   2. Test it: Emergency cards, then Ask Bugout ("how do I make water safe to drink?").'
Say '   3. Plug in the Bugout Disk with USB-C: the top-right badge changes to "Full Bugout".'
Say '   4. While you still have internet: Organic Maps -> Download maps -> your country.'
Say '   5. Turn USB debugging off again (Developer options).'
