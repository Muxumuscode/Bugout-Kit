<#
  PREPARE YOUR PHONE to use the Bugout Disk (run from the drive on a Windows PC).

  The drive stays the kit; the phone just gets ready to use it. Pick a mode:

    Drive (default)  ~200 MB of apps + a few KB of notes. Everything else is read off the drive:
                     plug it into the phone with USB-C and open the apps.
    Tiny             Drive mode + a ~100 MB emergency pocket that works with NO drive:
                     the medical and water field guides and the guide PDF.
    Full             Copies the AI model and as much library as fits onto the phone
                     (only for phones with lots of free space).

  On the phone first: Settings -> About phone -> tap "Build number" 7 times -> Developer options
  -> USB debugging ON. Plug it into the PC and tap "Allow". Then run "Prepare my phone.cmd"
  (add Tiny or Full after it to change mode, for example: Prepare my phone.cmd Tiny).
  Turn USB debugging off again afterwards.
#>
param([ValidateSet('Drive', 'Tiny', 'Full')][string]$Mode = 'Drive', [double]$KeepFreeGB = 6, [switch]$Games)
$ErrorActionPreference = 'Continue'
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
$adb = Get-ChildItem "$PSScriptRoot\platform-tools-windows" -Recurse -Filter adb.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
if (-not $adb) { Write-Host 'adb.exe not found in Tools\Android\platform-tools-windows' -ForegroundColor Red; exit 1 }
function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }
function Sh($cmd) { (& $adb shell $cmd 2>$null) -join "`n" }
function FreeGB { $l = (Sh 'df -k /sdcard') -split "`n" | Select-Object -Last 1; [math]::Round([double](($l -split '\s+')[3]) / 1MB, 1) }

Say "`n  PREPARE MY PHONE - Bugout Disk  (mode: $Mode)`n" Yellow
& $adb start-server 2>$null | Out-Null
Say '  Waiting for the phone (USB debugging on, tap Allow on the phone)...'
& $adb wait-for-device
if (((& $adb get-state 2>&1) -join '') -notmatch 'device') { Say "  Phone not ready. Tap 'Allow USB debugging' on the phone and run this again." Red; exit 1 }
$model = (Sh 'getprop ro.product.model').Trim(); $brand = (Sh 'getprop ro.product.manufacturer').Trim()
$ramGB = [math]::Round([double]([regex]::Match((Sh 'cat /proc/meminfo'), 'MemTotal:\s+(\d+)').Groups[1].Value) / 1MB, 1)
$free0 = FreeGB
Say ("  Phone : {0} {1}  |  RAM {2} GB  |  free storage {3} GB" -f $brand, $model, $ramGB, $free0) Green

# Most accurate model this phone's RAM can run (phone needs ~model size + 3 GB for Android)
$tiers = @(@{ f = 'Qwen3.5-9B-Q4_K_M.gguf'; ram = 11; n = '9B (strong)' }, @{ f = 'Qwen3.5-4B-Q4_K_M.gguf'; ram = 7; n = '4B (good)' }, @{ f = 'Qwen3.5-2B-Q4_K_M.gguf'; ram = 0; n = '2B (basic)' })
$best = $tiers | Where-Object { $ramGB -ge $_.ram -and (Test-Path "$root\AI\models\$($_.f)") } | Select-Object -First 1

# ---- 1. apps (the only real space used in Drive mode) ----
Say "`n  1/4 Installing the offline apps" Cyan
$apps = 'Kiwix-arm64', 'OrganicMaps', 'KeePassDX', 'MaterialFiles', 'ChatterUI'; if ($Games) { $apps += 'RetroArch-aarch64' }
foreach ($a in $apps) {
  $apk = "$PSScriptRoot\APKs\$a.apk"; if (-not (Test-Path $apk)) { Say "      missing $a.apk" Yellow; continue }
  $r = (& $adb install -r -g $apk 2>&1) -join ' '
  if ($r -match 'Success') { Say "      $a installed" } else { Say "      $a : $r" Yellow }
}
# Let the library and AI apps read the drive when it's plugged in
foreach ($k in 'kiwix', 'chatterui', 'materialfiles') {
  $pkg = ((Sh "pm list packages $k") -split "`n" | Select-Object -First 1) -replace 'package:', ''
  if ($pkg) { & $adb shell appops set --uid $pkg.Trim() MANAGE_EXTERNAL_STORAGE allow 2>$null }
}
Say '      Kiwix, ChatterUI and Material Files allowed to read the drive'

# ---- 2. tiny notes (always: a few KB) ----
Say "`n  2/4 Shortcuts and notes (a few KB)" Cyan
$dst = '/sdcard/Bugout'; & $adb shell mkdir -p $dst 2>$null
$tmp = Join-Path $env:TEMP 'bugout-phone'; New-Item -ItemType Directory -Force $tmp | Out-Null
$kb = ''; if (Test-Path "$root\AI\webui\kb.md") { $kb = [IO.File]::ReadAllText("$root\AI\webui\kb.md") }
$kb += "`n`nYou are running on a phone. Keep answers short, in numbered steps. The full library is on the Bugout Disk: plug it in with USB-C and open it in the Kiwix app (Knowledge folder)."
$card = [ordered]@{ spec = 'chara_card_v2'; spec_version = '2.0'; data = [ordered]@{
    name = 'Ask Bugout'; description = $kb; personality = ''; scenario = ''
    first_mes = 'Offline help, no internet needed. Describe the problem (what you see, what you tried). Medical emergency: call for help first if you have any signal.'
    mes_example = ''; creator_notes = 'Made by Bugout Disk'; system_prompt = ''; post_history_instructions = ''
    alternate_greetings = @(); tags = @('bugout'); creator = 'Bugout Disk'; character_version = '1'; extensions = @{} } }
[IO.File]::WriteAllText("$tmp\Ask-Bugout.json", ($card | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
$modelLine = if ($best) { "AI/models/$($best.f)  (Qwen3.5-$($best.n): the most accurate one this phone's memory can run)" } else { 'AI/models (pick the smallest model)' }
@"
BUGOUT DISK ON THIS PHONE  (prepared $(Get-Date -Format 'yyyy-MM-dd'), mode: $Mode)

THE DRIVE IS THE KIT. Plug it into this phone with a USB-C cable or OTG adapter, then:

  LIBRARY   Kiwix -> it finds the books in the drive's Knowledge folder.
            (If not: Kiwix -> folder icon -> the USB drive -> Knowledge -> pick a .zim.)
  ASK AI    ChatterUI -> Models -> + -> "use external model" / don't copy ->
            USB drive -> $modelLine
            -> load it (about a minute from the drive) -> chat with "Ask Bugout".
  PASSWORDS KeePassDX -> open the USB drive -> Vault -> your .kdbx file (it remembers it).
  GUIDE     Material Files -> USB drive -> the Guide PDF at the top of the drive.
  MAPS      Organic Maps works with NO drive and NO signal, once your map is downloaded.

Unplug safely: Settings -> Storage -> USB drive -> Eject.
"@ | Set-Content "$tmp\START HERE.txt" -Encoding UTF8
& $adb push "$tmp\START HERE.txt" "$tmp\Ask-Bugout.json" "$dst/" | Out-Null
Say '      Bugout/START HERE.txt and the Ask Bugout character card'

# ---- 3. optional pockets ----
Say "`n  3/4 What lives on the phone itself" Cyan
if ($Mode -eq 'Drive') { Say '      Nothing else. The drive holds the library, AI and vault.' }
if ($Mode -in 'Tiny', 'Full') {
  & $adb shell mkdir -p "$dst/Knowledge" 2>$null
  foreach ($o in 'zimgit-medicine', 'zimgit-water') {
    $z = Get-ChildItem "$root\Knowledge\$o*.zim" -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    if ($z) { & $adb push $z.FullName "$dst/Knowledge/" | Out-Null; Say ("      {0} ({1:N0} MB) - works with no drive" -f $z.Name, ($z.Length / 1MB)) }
  }
  Get-ChildItem $root -Filter '*Guide.pdf' | Select-Object -First 1 | ForEach-Object { & $adb push $_.FullName "$dst/Guide.pdf" | Out-Null; Say '      Guide.pdf' }
  Get-ChildItem $root -Filter '*Cheat Sheet.pdf' | Select-Object -First 1 | ForEach-Object { & $adb push $_.FullName "$dst/Cheat Sheet.pdf" | Out-Null }
}
if ($Mode -eq 'Full') {
  $budget = (FreeGB) - $KeepFreeGB
  if ($best -and ((Get-Item "$root\AI\models\$($best.f)").Length / 1GB) -lt $budget) {
    & $adb shell mkdir -p "$dst/models" 2>$null; Say "      copying the $($best.n) model..."; & $adb push "$root\AI\models\$($best.f)" "$dst/models/" | Out-Null; $budget = (FreeGB) - $KeepFreeGB }
  foreach ($o in 'zimgit-post-disaster', 'wikipedia_en_medicine', 'ifixit', 'wikipedia_en_top') {
    $z = Get-ChildItem "$root\Knowledge\$o*.zim" -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    if ($z -and ($z.Length / 1GB) -lt $budget) { & $adb push $z.FullName "$dst/Knowledge/" | Out-Null; $budget -= $z.Length / 1GB; Say "      $($z.Name)" }
  }
}

# ---- 4. done ----
$used = [math]::Round($free0 - (FreeGB), 2)
Say "`n  4/4 Done. Space used on the phone: about $used GB" Green
Say '  One-time finish on the phone, with the drive plugged in by USB-C:'
Say '   1. Open Kiwix once and let it find the books on the drive.'
Say '   2. ChatterUI -> Characters -> import -> Bugout/Ask-Bugout.json'
Say "   3. ChatterUI -> Models -> + -> use the model from the drive (don't copy): $modelLine"
Say '   4. While you still have internet: Organic Maps -> Download maps -> your country (tens of MB).'
Say '   5. Turn USB debugging off again (Developer options).'
