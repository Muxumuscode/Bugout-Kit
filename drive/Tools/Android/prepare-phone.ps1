<#
  PREPARE YOUR PHONE before an emergency (run from the Bugout Disk on a Windows PC).

  Installs the offline apps, copies the most accurate AI model your phone can run, the Ask Bugout
  knowledge, an "Ask Bugout" character, and as much of the offline library as fits, into a
  "Bugout" folder on the phone. Afterwards the phone works with NO drive and NO internet;
  plug the drive in by USB-C (OTG) to reach the full library.

  On the phone first: Settings -> About phone -> tap "Build number" 7 times -> Developer options
  -> USB debugging ON. Plug it into the PC and tap "Allow" on the phone.
  Then double-click "Prepare my phone.cmd" (next to this file).

  Options: -KeepFreeGB 8 (space to leave free), -NoLibrary, -NoModel, -Games (adds RetroArch)
#>
param([double]$KeepFreeGB = 6, [switch]$NoLibrary, [switch]$NoModel, [switch]$Games)
$ErrorActionPreference = 'Continue'
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
$adb = Get-ChildItem "$PSScriptRoot\platform-tools-windows" -Recurse -Filter adb.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
if (-not $adb) { Write-Host 'adb.exe not found in Tools\Android\platform-tools-windows' -ForegroundColor Red; exit 1 }
function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }
function Sh($cmd) { (& $adb shell $cmd 2>$null) -join "`n" }

Say "`n  PREPARE MY PHONE - Bugout Disk`n" Yellow
& $adb start-server 2>$null | Out-Null
Say '  Waiting for the phone (USB debugging on, tap Allow on the phone)...'
& $adb wait-for-device
$state = (& $adb get-state 2>&1) -join ''
if ($state -notmatch 'device') { Say "  Phone not ready ($state). Tap 'Allow USB debugging' on the phone and run this again." Red; exit 1 }

$model = (Sh 'getprop ro.product.model').Trim(); $brand = (Sh 'getprop ro.product.manufacturer').Trim()
$ramGB = [math]::Round([double]([regex]::Match((Sh 'cat /proc/meminfo'), 'MemTotal:\s+(\d+)').Groups[1].Value) / 1MB, 1)
function FreeGB { $l = (Sh 'df -k /sdcard') -split "`n" | Select-Object -Last 1; [math]::Round([double](($l -split '\s+')[3]) / 1MB, 1) }
$free = FreeGB
Say ("  Phone : {0} {1}  |  RAM {2} GB  |  free storage {3} GB" -f $brand, $model, $ramGB, $free) Green
$budget = $free - $KeepFreeGB
if ($budget -lt 0.5) { Say "  Not enough free space (keeping $KeepFreeGB GB free). Free some space or use -KeepFreeGB." Red; exit 1 }

# ---- 1. apps ----
Say "`n  1/5 Installing offline apps" Cyan
$apps = 'Kiwix-arm64', 'OrganicMaps', 'KeePassDX', 'MaterialFiles', 'ChatterUI'; if ($Games) { $apps += 'RetroArch-aarch64' }
foreach ($a in $apps) {
  $apk = "$PSScriptRoot\APKs\$a.apk"; if (-not (Test-Path $apk)) { Say "      missing $a.apk" Yellow; continue }
  $r = (& $adb install -r -g $apk 2>&1) -join ' '
  if ($r -match 'Success') { Say "      $a installed" } else { Say "      $a : $r" Yellow }
}
$budget = (FreeGB) - $KeepFreeGB

# ---- 2. AI model: most accurate that fits RAM and storage ----
$dst = '/sdcard/Bugout'
& $adb shell mkdir -p "$dst/models" "$dst/Knowledge" "$dst/Vault" 2>$null
$chosen = $null
if (-not $NoModel) {
  Say "`n  2/5 Choosing the AI model (accuracy first)" Cyan
  # phone RAM needed ~= model size + 3 GB for Android + context
  $tiers = @(@{ f = 'Qwen3.5-9B-Q4_K_M.gguf'; ram = 11; n = '9B (strong)' }, @{ f = 'Qwen3.5-4B-Q4_K_M.gguf'; ram = 7; n = '4B (good)' }, @{ f = 'Qwen3.5-2B-Q4_K_M.gguf'; ram = 0; n = '2B (basic)' })
  foreach ($t in $tiers) {
    $src = "$root\AI\models\$($t.f)"; if (-not (Test-Path $src)) { continue }
    $gb = (Get-Item $src).Length / 1GB
    if ($ramGB -ge $t.ram -and $gb -lt $budget) { $chosen = $t; break }
    else { Say ("      {0}: skipped ({1})" -f $t.n, $(if ($ramGB -lt $t.ram) { "needs ~$($t.ram) GB RAM" } else { 'not enough storage' })) DarkGray }
  }
  if ($chosen) {
    Say "      Copying Qwen3.5-$($chosen.n) - the most accurate model this phone can run"
    & $adb push "$root\AI\models\$($chosen.f)" "$dst/models/" | Select-Object -Last 1
    $budget = (FreeGB) - $KeepFreeGB
  } else { Say '      No model fits; skipping the AI (the library and guide still work).' Yellow }
}

# ---- 3. Ask Bugout knowledge + character card ----
Say "`n  3/5 Ask Bugout knowledge and character" Cyan
$kbPath = "$root\AI\webui\kb.md"
if (Test-Path $kbPath) {
  $kb = [IO.File]::ReadAllText($kbPath)
  $kb += "`n`nYou are running on a phone with a small offline model. Keep answers short and in numbered steps. For details, point to the Kiwix app (library in the Bugout/Knowledge folder) and the guide PDF in the Bugout folder."
  $card = [ordered]@{ spec = 'chara_card_v2'; spec_version = '2.0'; data = [ordered]@{
      name = 'Ask Bugout'; description = $kb; personality = ''; scenario = ''
      first_mes = 'Offline help, no internet needed. Describe the problem (what you see, what you tried). Medical emergency: call for help first if you have any signal.'
      mes_example = ''; creator_notes = 'Made by Bugout Disk prepare-phone'; system_prompt = ''; post_history_instructions = ''
      alternate_greetings = @(); tags = @('bugout'); creator = 'Bugout Disk'; character_version = '1'; extensions = @{} } }
  $tmp = Join-Path $env:TEMP 'bugout-phone'; New-Item -ItemType Directory -Force $tmp | Out-Null
  [IO.File]::WriteAllText("$tmp\Ask-Bugout.json", ($card | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
  [IO.File]::WriteAllText("$tmp\Ask-Bugout-knowledge.txt", $kb, (New-Object Text.UTF8Encoding $false))
  & $adb push "$tmp\Ask-Bugout.json" "$tmp\Ask-Bugout-knowledge.txt" "$dst/" | Select-Object -Last 1
}
Get-ChildItem $root -Filter '*Guide.pdf' | Select-Object -First 1 | ForEach-Object { & $adb push $_.FullName "$dst/Guide.pdf" | Select-Object -Last 1 }
Get-ChildItem $root -Filter '*Cheat Sheet.pdf' | Select-Object -First 1 | ForEach-Object { & $adb push $_.FullName "$dst/Cheat Sheet.pdf" | Select-Object -Last 1 }

# ---- 4. library: most essential first, as much as fits ----
$copied = @()
if (-not $NoLibrary) {
  Say "`n  4/5 Offline library (most essential first, $([math]::Round($budget,1)) GB available)" Cyan
  $order = 'zimgit-medicine', 'zimgit-water', 'zimgit-post-disaster', 'wikipedia_en_medicine', 'ifixit', 'wikipedia_en_top'
  foreach ($o in $order) {
    $z = Get-ChildItem "$root\Knowledge\$o*.zim" -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1; if (-not $z) { continue }
    $gb = $z.Length / 1GB
    if ($gb -lt $budget) { Say ("      {0} ({1:N2} GB)" -f $z.Name, $gb); & $adb push $z.FullName "$dst/Knowledge/" | Select-Object -Last 1; $budget -= $gb; $copied += $z.Name }
    else { Say ("      {0} ({1:N1} GB): too big for the space left - open it from the drive over USB-C" -f $z.Name, $gb) DarkGray }
  }
}
$vaultFile = Get-ChildItem "$root\Vault\*.kdbx" -ErrorAction SilentlyContinue | Select-Object -First 1
if ($vaultFile) { & $adb push $vaultFile.FullName "$dst/Vault/" | Select-Object -Last 1; Say "      Vault copied (it stays encrypted; open it with KeePassDX)" }

# ---- 5. permissions + start-here note ----
Say "`n  5/5 Finishing" Cyan
$kiwixPkg = ((Sh 'pm list packages kiwix') -split "`n" | Select-Object -First 1) -replace 'package:', ''
if ($kiwixPkg) { & $adb shell appops set --uid $kiwixPkg.Trim() MANAGE_EXTERNAL_STORAGE allow 2>$null; Say "      Kiwix allowed to find the library files" }
$note = @"
BUGOUT ON THIS PHONE  (prepared $(Get-Date -Format 'yyyy-MM-dd'))
Works with no internet and no drive. Plug the Bugout Disk in with USB-C for the full library.

LIBRARY  : Kiwix app -> it lists the books in Bugout/Knowledge ($($copied.Count) copied).
           Bigger books: plug in the drive -> Kiwix -> folder icon -> the drive -> Knowledge.
ASK AI   : ChatterUI -> $(if ($chosen) { "model Qwen3.5-$($chosen.n) in Bugout/models" } else { 'no model copied' }); character "Ask Bugout".
MAPS     : Organic Maps (download your country's map while you still have internet!).
PASSWORDS: KeePassDX -> open Bugout/Vault/*.kdbx (your master password is never stored).
GUIDE    : Bugout/Guide.pdf and Cheat Sheet.pdf.
"@
$note | Set-Content "$env:TEMP\bugout-phone\START HERE.txt" -Encoding UTF8
& $adb push "$env:TEMP\bugout-phone\START HERE.txt" "$dst/" | Out-Null

Say "`n  DONE. Two one-time taps on the phone finish it:" Green
Say '   1. ChatterUI -> Models -> + (import) -> Bugout/models -> pick the .gguf -> load it.'
Say '   2. ChatterUI -> Characters -> import -> Bugout/Ask-Bugout.json  (if it refuses the file,'
Say '      create a character "Ask Bugout" and paste Bugout/Ask-Bugout-knowledge.txt as its description).'
Say '   3. While online: Organic Maps -> Download maps -> your country.'
Say ("   Free storage left on the phone: {0} GB" -f (FreeGB))
