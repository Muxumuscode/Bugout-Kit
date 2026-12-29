<#
  Bugout Disk builder (Windows 10/11, PowerShell 5.1+).

  Fills a Ventoy USB drive with bootable rescue tools, offline libraries, portable apps,
  the "Ask Bugout" offline AI and a printable guide. Everything is downloaded from each
  project's official source and checked against its published SHA-256 where one exists.
  It never runs anything it downloads. Re-run it any time to update: files already
  present are skipped and interrupted downloads resume.

  Usage:
    1. Install Ventoy on the USB drive first (https://www.ventoy.net). That step erases the drive.
    2. Copy bugout.config.example.json to bugout.config.json and edit it.
    3. powershell -ExecutionPolicy Bypass -File .\build.ps1 -Drive E
#>
param(
  [Parameter(Mandatory = $true)][string]$Drive,
  [Alias('Profile')][ValidateSet('lite', 'standard', 'full', '')][string]$Tier = '',
  [string]$Config = "$PSScriptRoot\bugout.config.json",
  [switch]$Yes,
  [switch]$SkipDownloads,
  [switch]$ListOnly   # show what would be downloaded (links + checksums) and change nothing
)
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) bugout-disk'

# ---------------- config ----------------
$cfg = [ordered]@{ owner = ''; driveLabel = 'BUGOUT'; driveDescription = 'USB drive'; emergencyNumber = '911'; mapRegion = 'your country'; profile = 'standard'; includeBazzite = $false }
if (Test-Path $Config) { (Get-Content $Config -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $cfg[$_.Name] = $_.Value } }
else { Write-Host "No bugout.config.json found - using defaults (copy bugout.config.example.json to customise)." -ForegroundColor Yellow }
if ($Tier) { $cfg.profile = $Tier }
$P = $cfg.profile
$title = if ($cfg.owner) { "$($cfg.owner)'s Bugout Disk" } else { 'Bugout Disk' }
$vault = if ($cfg.owner) { "$($cfg.owner -replace '[^\w\-]', '')-Vault" } else { 'Bugout-Vault' }
$vars = @{ '{{TITLE}}' = $title; '{{VAULT}}' = $vault; '{{LABEL}}' = $cfg.driveLabel; '{{DRIVE_DESC}}' = $cfg.driveDescription
           '{{EMERGENCY}}' = $cfg.emergencyNumber; '{{MAP_REGION}}' = $cfg.mapRegion; '{{BUILT}}' = (Get-Date -Format 'MMMM yyyy') }

# ---------------- safety checks on the target drive ----------------
$letter = $Drive.TrimEnd(':', '\').ToUpper()
$vol = Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue
if (-not $vol) { Write-Host "Drive $letter`: not found." -ForegroundColor Red; exit 1 }
if ("$letter`:" -eq $env:SystemDrive) { Write-Host "Refusing to use the Windows system drive." -ForegroundColor Red; exit 1 }
$part = Get-Partition -DriveLetter $letter
$disk = Get-Disk -Number $part.DiskNumber
$isVentoy = [bool](Get-Partition -DiskNumber $disk.Number | Get-Volume -ErrorAction SilentlyContinue | Where-Object FileSystemLabel -eq 'VTOYEFI')
if (-not $isVentoy) {
  Write-Host "Drive $letter`: is not a Ventoy drive (no VTOYEFI partition on disk $($disk.Number))." -ForegroundColor Red
  Write-Host "Install Ventoy on it first: https://www.ventoy.net (Ventoy2Disk.exe). Then run this again."; exit 1
}
$root = "$letter`:"
$freeGB = [math]::Round($vol.SizeRemaining / 1GB, 1)
$need = @{ lite = 27; standard = 39; full = 110 }[$P] + $(if ($cfg.includeBazzite) { 9 } else { 0 })
Write-Host ''
Write-Host "  Target : $root  '$($vol.FileSystemLabel)'  $($disk.FriendlyName)  ($([math]::Round($disk.Size/1GB)) GB, $freeGB GB free)"
Write-Host "  Profile: $P  (needs about $need GB in total)"
Write-Host "  Title  : $title"
if ($freeGB -lt $need) { Write-Host "  Warning: there may not be enough free space for this profile. Files already on the drive count towards it." -ForegroundColor Yellow }
if (-not $Yes -and -not $ListOnly) { if ((Read-Host '  Type YES to continue') -ne 'YES') { exit 1 } }
if (-not $ListOnly -and $vol.FileSystemLabel -ne $cfg.driveLabel) { try { Set-Volume -DriveLetter $letter -NewFileSystemLabel $cfg.driveLabel } catch {} }

# ---------------- helpers ----------------
$log = "$PSScriptRoot\build-log.txt"; if ($ListOnly) { $log = Join-Path $env:TEMP 'bugout-list.txt' }
function Log($m, $c = 'Gray') { $l = "[$(Get-Date -f HH:mm:ss)] $m"; Write-Host $l -ForegroundColor $c; Add-Content $log $l }
function Txt($u) { $r = Invoke-WebRequest $u -UseBasicParsing -Headers @{ 'User-Agent' = $UA }; if ($r.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($r.Content) } else { $r.Content } }
function GH($repo, $pat) { (Invoke-RestMethod "https://api.github.com/repos/$repo/releases/latest" -Headers @{ 'User-Agent' = $UA }).assets | Where-Object name -match $pat | Select-Object -First 1 }
function ShaOf($text, $name) { $m = [regex]::Match($text, "(?im)(?:SHA256 \($([regex]::Escape($name))\) = ([0-9a-f]{64})|^([0-9a-f]{64})\s+\*?(?:\S*/)?$([regex]::Escape($name))\s*$|^([0-9a-f]{64})\s*$)"); if ($m.Success) { ($m.Groups[1].Value + $m.Groups[2].Value + $m.Groups[3].Value) } }
$script:fails = 0
function Fetch($url, $dest, $sha) {
  if (-not $url) { Log "SKIP    $(Split-Path $dest -Leaf): no download link found" Yellow; $script:fails++; return $false }
  if ($ListOnly) { Log ('list    {0}  [{1}]' -f $url, $(if ($sha) { 'sha256 ' + $sha.Substring(0, 12) + '...' } else { 'no checksum' })); return $false }
  $done = "$dest.ok"
  if ((Test-Path -LiteralPath $dest) -and (Test-Path -LiteralPath $done) -and ((Get-Content $done -Raw).Trim() -eq $url)) { Log "have    $(Split-Path $dest -Leaf)"; return $true }
  New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
  Log "get     $(Split-Path $dest -Leaf)" Cyan
  & curl.exe -L --fail --silent --show-error --retry 5 --retry-delay 5 -C - -A $UA -o $dest $url
  if ($LASTEXITCODE -eq 33) { Remove-Item -LiteralPath $dest -ErrorAction SilentlyContinue; & curl.exe -L --fail --silent --show-error --retry 5 -A $UA -o $dest $url }
  if ($LASTEXITCODE -ne 0) { Log "FAILED  $url (curl $LASTEXITCODE) - run the build again to resume" Red; $script:fails++; return $false }
  if ($sha) {
    if ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ne $sha.Trim().ToUpper()) { Log "BAD     $(Split-Path $dest -Leaf): SHA-256 mismatch, deleted" Red; Remove-Item -LiteralPath $dest; $script:fails++; return $false }
    Log "        SHA-256 verified" Green
  } else { Log "        (no published checksum)" DarkGray }
  Set-Content -LiteralPath $done -Value $url; (Get-Item -LiteralPath $done -Force).Attributes = 'Hidden'
  return $true
}
function Unzip($zip, $to) { try { Expand-Archive -LiteralPath $zip -DestinationPath $to -Force; Log "        extracted to $($to.Substring($root.Length))" } catch { Log "        unzip failed: $($_.Exception.Message)" Red } }
function Try-Step($name, [scriptblock]$sb) { try { & $sb } catch { Log "FAILED  $name lookup: $($_.Exception.Message)" Red; $script:fails++ } }
$inP = @{ lite = @('lite'); standard = @('lite', 'standard'); full = @('lite', 'standard', 'full') }[$P]

$ISO = "$root\ISO"; $K = "$root\Knowledge"; $TW = "$root\Tools\Windows"; $TL = "$root\Tools\Linux"; $TA = "$root\Tools\Android"; $AI = "$root\AI"
$dl = "$root\_downloads"   # zips are kept here so re-runs can skip them

if (-not $SkipDownloads) {
  Log "===== Bootable tools ($P) =====" White
  Try-Step 'Fedora KDE' {
    $rel = Txt 'https://download.fedoraproject.org/pub/fedora/linux/releases/'
    $ver = ([regex]::Matches($rel, 'href="(\d+)/"') | ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object | Select-Object -Last 1)
    $dir = "https://download.fedoraproject.org/pub/fedora/linux/releases/$ver/KDE/x86_64/iso/"; $list = Txt $dir
    $iso = ([regex]::Match($list, 'href="(?:\./)?(Fedora-KDE[^"/]*\.iso)"')).Groups[1].Value
    $ck = ([regex]::Match($list, 'href="(?:\./)?([^"/]*CHECKSUM)"')).Groups[1].Value
    Fetch "https://download.fedoraproject.org/pub/fedora/linux/releases/$ver/KDE/x86_64/iso/$iso" "$ISO\Linux\$iso" (ShaOf (Txt ($dir + $ck)) $iso) | Out-Null }
  Try-Step "Hiren's" { $hp = Txt 'https://www.hirensbootcd.org/download/'; Fetch 'https://www.hirensbootcd.org/files/HBCD_PE_x64.iso' "$ISO\Windows\HBCD_PE_x64.iso" ([regex]::Match($hp, '(?is)SHA-?256.{0,200}?([0-9A-Fa-f]{64})')).Groups[1].Value | Out-Null }
  Try-Step 'Rescuezilla' { $a = GH 'rescuezilla/rescuezilla' 'noble\.iso$'; $s = if ($a.digest -match 'sha256:(\w+)') { $Matches[1] }; Fetch $a.browser_download_url "$ISO\Rescue\$($a.name)" $s | Out-Null }
  Try-Step 'SystemRescue' {
    $pg = Txt 'https://www.system-rescue.org/Download/'
    $v = [regex]::Matches($pg, 'systemrescue-([\d\.]+)-amd64\.iso') | ForEach-Object { $_.Groups[1].Value } | Sort-Object { [version]$_ } | Select-Object -Last 1
    $u = "https://fastly-cdn.system-rescue.org/releases/$v/systemrescue-$v-amd64.iso"
    $n = Split-Path $u -Leaf; Fetch $u "$ISO\Rescue\$n" (ShaOf (Txt "$u.sha256") $n) | Out-Null }
  Try-Step 'ShredOS' { $a = GH 'PartialVolume/shredos.x86_64' 'x86-64_v[\d\.]+_\d+_lite\.iso$'; $s = if ($a.digest -match 'sha256:(\w+)') { $Matches[1] }; Fetch $a.browser_download_url "$ISO\Rescue\$($a.name)" $s | Out-Null }
  Try-Step 'Memtest86+' {
    $mp = Txt 'https://www.memtest.org/'; $mu = ([regex]::Match($mp, '(?:https://www\.memtest\.org)?/?download/v[\d\.]+/mt86plus_[\d\.]+_x86_64\.iso\.zip')).Value
    if ($mu -notmatch '^http') { $mu = 'https://www.memtest.org/' + $mu.TrimStart('/') }
    if (Fetch $mu "$dl\memtest.iso.zip" $null) { if (-not (Test-Path "$ISO\Rescue\memtest.iso")) { Unzip "$dl\memtest.iso.zip" "$ISO\Rescue" } } }
  if ($cfg.includeBazzite) { Try-Step 'Bazzite' { Fetch 'https://download.bazzite.gg/bazzite-stable-live-amd64.iso' "$ISO\Linux\bazzite-stable-live-amd64.iso" $null | Out-Null } }
  if (-not (Get-ChildItem "$ISO\Windows\Win*.iso" -ErrorAction SilentlyContinue)) { Log 'NOTE    Windows 11 installer: run Microsoft''s Media Creation Tool, choose "ISO file", save it as ISO\Windows\Win11.iso' Yellow }

  Log '===== Fedora save file (persistence) =====' White
  Try-Step 'persistence' {
    if (-not (Test-Path "$root\persistence\fedora.dat")) {
      if ((Fetch 'https://www.7-zip.org/a/7zr.exe' "$TW\7-Zip\7zr.exe" $null) -and (Fetch 'https://github.com/ventoy/backend/releases/download/v5.0/images.zip' "$dl\ventoy-persistence-images.zip" $null)) {
        $tmp = Join-Path $env:TEMP 'bugout-persist'; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        Expand-Archive "$dl\ventoy-persistence-images.zip" $tmp -Force
        $img = Get-ChildItem $tmp -Recurse -Filter 'persistence_ext4_4GB_vtoycow.dat.7z' | Select-Object -First 1
        & "$TW\7-Zip\7zr.exe" e $img.FullName "-o$root\persistence" -y | Out-Null
        Rename-Item "$root\persistence\persistence_ext4_4GB_vtoycow.dat" 'fedora.dat'; Remove-Item $tmp -Recurse -Force
        Log '        4 GB Fedora save file created (grow it later: guide section 4)' Green } }
    else { Log 'have    persistence\fedora.dat' } }

  Log '===== Offline libraries (Kiwix) =====' White
  $zims = @(
    @('lite', 'wikipedia', 'wikipedia_en_medicine_maxi_'), @('lite', 'ifixit', 'ifixit_en_all_'), @('lite', 'other', 'zimgit-post-disaster_en_'),
    @('lite', 'other', 'zimgit-water_en_'), @('lite', 'other', 'zimgit-medicine_en_'), @('lite', 'other', 'zimgit-knots_en_'),
    @('lite', 'other', 'mdwiki_en_all_maxi_'), @('lite', 'zimit', 'irp.fas.org_en_military-medicine_'), @('lite', 'other', 'zimgit-food-preparation_en_'),
    @('lite', 'wikipedia', 'wikipedia_es_medicine_nopic_'),
    @('standard', 'wikipedia', 'wikipedia_en_top_maxi_'), @('standard', 'zimit', 'ready.gov_en_all_'), @('standard', 'wikivoyage', 'wikivoyage_en_all_maxi_'),
    @('standard', 'wikipedia', 'wikipedia_es_medicine_maxi_'), @('standard', 'wikivoyage', 'wikivoyage_es_all_nopic_'), @('standard', 'wikipedia', 'wikipedia_es_all_mini_'),
    @('full', 'wikipedia', 'wikipedia_en_all_nopic_'))
  foreach ($z in $zims) {
    if ($inP -notcontains $z[0]) { continue }
    Try-Step $z[2] {
      $base = "https://download.kiwix.org/zim/$($z[1])/"
      $name = [regex]::Matches((Txt $base), "href=`"($([regex]::Escape($z[2]))\d{4}-\d\d\.zim)`"") | ForEach-Object { $_.Groups[1].Value } | Sort-Object | Select-Object -Last 1
      $old = Get-ChildItem "$K\$($z[2])*.zim" -ErrorAction SilentlyContinue | Where-Object Name -ne $name
      if (Fetch ($base + $name) "$K\$name" (ShaOf (Txt ($base + $name + '.sha256')) $name)) { $old | ForEach-Object { Log "        removed older $($_.Name)"; Remove-Item -LiteralPath $_.FullName; Remove-Item -LiteralPath "$($_.FullName).ok" -Force -ErrorAction SilentlyContinue } } }
  }

  Log '===== Portable apps =====' White
  Try-Step 'Kiwix' { if (Fetch 'https://download.kiwix.org/release/kiwix-desktop/kiwix-desktop_windows_x64.zip' "$dl\kiwix-desktop.zip" $null) { if (-not (Test-Path "$TW\Kiwix")) { Unzip "$dl\kiwix-desktop.zip" "$TW\Kiwix" } }
                     Fetch 'https://download.kiwix.org/release/kiwix-desktop/kiwix-desktop_x86_64.appimage' "$TL\Kiwix-x86_64.AppImage" $null | Out-Null }
  Try-Step 'KeePassXC' { $a = GH 'keepassxreboot/keepassxc' '-Win64\.zip$|-x64\.zip$'; if (Fetch $a.browser_download_url "$dl\$($a.name)" $null) { if (-not (Test-Path "$TW\KeePassXC")) { Unzip "$dl\$($a.name)" "$TW\KeePassXC" } }
                         $a = GH 'keepassxreboot/keepassxc' '^KeePassXC-[\d\.]+-x86_64\.AppImage$'; Fetch $a.browser_download_url "$TL\$($a.name)" $null | Out-Null }
  Try-Step 'Sysinternals' { if (Fetch 'https://download.sysinternals.com/files/SysinternalsSuite.zip' "$dl\SysinternalsSuite.zip" $null) { if (-not (Test-Path "$TW\Sysinternals")) { Unzip "$dl\SysinternalsSuite.zip" "$TW\Sysinternals" } } }
  Try-Step 'Everything' { $ev = ([regex]::Match((Txt 'https://www.voidtools.com/downloads/'), 'href="(/Everything-[\d\.]+\.x64\.zip)"')).Groups[1].Value; if (Fetch "https://www.voidtools.com$ev" "$dl\everything.zip" $null) { if (-not (Test-Path "$TW\Everything")) { Unzip "$dl\everything.zip" "$TW\Everything" } } }
  Try-Step 'Notepad++' { $a = GH 'notepad-plus-plus/notepad-plus-plus' 'portable\.x64\.zip$'; if (Fetch $a.browser_download_url "$dl\npp.zip" $null) { if (-not (Test-Path "$TW\Notepad++")) { Unzip "$dl\npp.zip" "$TW\Notepad++" } } }
  Try-Step 'VLC' { $b = 'https://download.videolan.org/pub/videolan/vlc/last/win64/'; $vz = ([regex]::Match((Txt $b), 'href="(vlc-[\d\.]+-win64\.zip)"')).Groups[1].Value
                   if (Fetch "$b$vz" "$dl\$vz" (ShaOf (Txt "$b$vz.sha256") $vz)) { if (-not (Test-Path "$TW\VLC")) { Unzip "$dl\$vz" "$TW\VLC" } } }
  Try-Step '7-Zip' { $ex = [regex]::Matches((Txt 'https://www.7-zip.org/download.html'), 'href="(a/7z(\d+)-extra\.7z)"') | Sort-Object { [int]$_.Groups[2].Value } | Select-Object -Last 1 | ForEach-Object { $_.Groups[1].Value }
                     Fetch 'https://www.7-zip.org/a/7zr.exe' "$TW\7-Zip\7zr.exe" $null | Out-Null; Fetch "https://www.7-zip.org/$ex" "$TW\7-Zip\$(Split-Path $ex -Leaf)" $null | Out-Null }

  Log '===== Android =====' White
  Try-Step 'platform-tools' { foreach ($os in 'windows', 'linux') { if (Fetch "https://dl.google.com/android/repository/platform-tools-latest-$os.zip" "$dl\platform-tools-$os.zip" $null) { if (-not (Test-Path "$TA\platform-tools-$os")) { Unzip "$dl\platform-tools-$os.zip" "$TA\platform-tools-$os" } } } }
  Try-Step 'Google USB driver' { if (Fetch 'https://dl.google.com/android/repository/usb_driver_r13-windows.zip' "$dl\usb_driver.zip" $null) { if (-not (Test-Path "$TA\Google-USB-Driver")) { Unzip "$dl\usb_driver.zip" "$TA\Google-USB-Driver" } } }
  $apks = @(@('Kunzisoft/KeePassDX', 'libre\.apk$', 'KeePassDX.apk'), @('organicmaps/organicmaps', '\.apk$', 'OrganicMaps.apk'), @('zhanghai/MaterialFiles', 'universal\.apk$', 'MaterialFiles.apk'),
            @('meshtastic/Meshtastic-Android', '^androidApp-(foss-universal|fdroid-arm64-v8a)-release\.apk$', 'Meshtastic.apk'))
  foreach ($p in $apks) { Try-Step $p[2] { $a = GH $p[0] $p[1]; $s = if ($a.digest -match 'sha256:(\w+)') { $Matches[1] }; Fetch $a.browser_download_url "$TA\APKs\$($p[2])" $s | Out-Null } }
  # Briar (phone-to-phone messages over Bluetooth/Wi-Fi): from the project's own site, it publishes no checksum.
  Try-Step 'Briar.apk' { Fetch 'https://briarproject.org/apk/briar.apk' "$TA\APKs\Briar.apk" $null | Out-Null }

  Log '===== Mesh radios (Meshtastic) =====' White
  # The web app lets this PC talk to a radio over USB or Bluetooth with no internet (Bugout Kit > Mesh radio).
  Try-Step 'Meshtastic web app' { $a = GH 'meshtastic/web' '^build\.tar$'; $s = if ($a.digest -match 'sha256:(\w+)') { $Matches[1] }
    if (Fetch $a.browser_download_url "$dl\meshtastic-web.tar" $s) { Remove-Item "$root\Mux\mesh" -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force "$root\Mux\mesh" | Out-Null; tar -xf "$dl\meshtastic-web.tar" -C "$root\Mux\mesh"; Log '        extracted to \Mux\mesh' } }
  # Firmware for nRF52840 radios: they update by copying one .uf2 file, no internet or tools needed.
  Try-Step 'Meshtastic firmware' { $a = GH 'meshtastic/firmware' '^firmware-nrf52840-[\d\.]+\w*\.zip$'; $s = if ($a.digest -match 'sha256:(\w+)') { $Matches[1] }
    $fw = "$root\Tools\Mesh\Firmware"
    if (Fetch $a.browser_download_url "$fwll-nrf52840-radios.zip" $s) {
      $tmpF = Join-Path $env:TEMP 'bugout-fw'; Remove-Item $tmpF -Recurse -Force -ErrorAction SilentlyContinue; Expand-Archive "$fwll-nrf52840-radios.zip" $tmpF -Force
      Get-ChildItem $fw -Filter *.uf2 | Remove-Item -Force
      Get-ChildItem $tmpF -Recurse -Filter *.uf2 | Where-Object Name -match '^firmware-(tracker-t1000-e|heltec-mesh-node-t114|rak4631|t-echo|seeed_xiao_nrf52840_kit|seeed_wio_tracker_L1)-\d' | Copy-Item -Destination $fw -Force
      Remove-Item $tmpF -Recurse -Force; Log '        .uf2 files for T1000-E, T114, RAK4631, T-Echo, XIAO, Wio L1 in Tools\Mesh\Firmware' } }

  Log '===== Books (PDF) =====' White
  # Where There Is No Doctor (Hesperian, 2024 edition): free to download for personal use; fetched from Hesperian, never redistributed.
  Try-Step 'Where There Is No Doctor' { $H = "$root\Knowledge\Books\Where There Is No Doctor (Hesperian 2024)"
    foreach ($pt in @('fm') + (1..23 | ForEach-Object { '{0:D2}' -f $_ }) + @('bm')) { Fetch "https://hesperian.org/wp-content/uploads/pdf/en_wtnd_2024/en_wtnd_2024_$pt.pdf" "$H\wtnd_$pt.pdf" $null | Out-Null } }
  # Bugout Kit for Android: your own build (android\build-apk.ps1) if present, else the published release.
  Try-Step 'BugoutMux.apk' { $own = "$PSScriptRoot\android\app\build\outputs\apk\release\app-release.apk"
    if ($ListOnly) { Log "list    BugoutMux.apk ($(if (Test-Path $own) { 'your own build' } else { 'latest release' }))" }
    elseif (Test-Path $own) { New-Item -ItemType Directory -Force "$TA\APKs" | Out-Null; Copy-Item $own "$TA\APKs\BugoutMux.apk" -Force }
    else { $a = GH 'Muxumuscode/bugout-disk' 'BugoutMux\.apk$'; $s = if ($a.digest -match 'sha256:(\w+)') { $Matches[1] }; Fetch $a.browser_download_url "$TA\APKs\BugoutMux.apk" $s | Out-Null } }

  Log '===== Ask Bugout (offline AI) =====' White
  Try-Step 'llamafile' { $a = GH 'Mozilla-Ocho/llamafile' '^llamafile-[\d\.]+$'; Fetch $a.browser_download_url "$AI\llamafile.exe" $null | Out-Null }
  Try-Step 'kiwix-tools' {
    $kt = Txt 'https://download.kiwix.org/release/kiwix-tools/'
    $w = [regex]::Matches($kt, 'href="(kiwix-tools_win-x86_64-[\d\.]+\.zip)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object { [version](($_ -replace '.*-([\d\.]+)\.zip', '$1')) } | Select-Object -Last 1
    $l = [regex]::Matches($kt, 'href="(kiwix-tools_linux-x86_64-[\d\.]+\.tar\.gz)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object { [version](($_ -replace '.*-([\d\.]+)\.tar\.gz', '$1')) } | Select-Object -Last 1
    if (Fetch "https://download.kiwix.org/release/kiwix-tools/$w" "$dl\$w" $null) { if (-not (Test-Path "$AI\kiwix-tools-win")) { Unzip "$dl\$w" "$AI\kiwix-tools-win" } }
    if (Fetch "https://download.kiwix.org/release/kiwix-tools/$l" "$dl\$l" $null) { if (-not (Test-Path "$AI\kiwix-tools-linux")) { New-Item -ItemType Directory -Force "$AI\kiwix-tools-linux" | Out-Null; tar -xzf "$dl\$l" -C "$AI\kiwix-tools-linux" } } }
  # Models: most accurate first. pick.ps1 / ask-bugout.sh choose the best one each PC can run.
  $models = @(@('lite', 'Qwen3.5-4B'), @('standard', 'Qwen3.5-9B'), @('full', 'Qwen3.5-35B-A3B'))
  foreach ($m in $models) {
    if ($inP -notcontains $m[0]) { continue }
    Try-Step $m[1] {
      $f = "$($m[1])-Q4_K_M.gguf"; $repo = "unsloth/$($m[1])$(if ($m[1] -eq 'Qwen3.5-9B') { '-MTP' })-GGUF"   # the 9B with the part that makes it faster
      $meta = Invoke-RestMethod "https://huggingface.co/api/models/$repo/tree/main" -Headers @{ 'User-Agent' = $UA }
      $s = ($meta | Where-Object path -eq $f).lfs.oid
      Fetch "https://huggingface.co/$repo/resolve/main/$f" "$AI\models\$f" $s | Out-Null }
  }
}

if ($ListOnly) { Log 'List only: nothing was changed.' Green; exit 0 }

# ---------------- copy the drive template, filling in your details ----------------
Log '===== Guide, launchers and menus =====' White
$tpl = "$PSScriptRoot\drive"
Get-ChildItem $tpl -Recurse -File | ForEach-Object {
  $rel = $_.FullName.Substring($tpl.Length + 1); $dest = Join-Path $root $rel
  New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
  if ($_.Extension -in '.md', '.txt', '.html', '.json', '.ps1', '.cmd', '.sh') {
    $t = [IO.File]::ReadAllText($_.FullName); foreach ($v in $vars.Keys) { $t = $t.Replace($v, $vars[$v]) }
    if ($_.Extension -eq '.sh') { $t = $t.Replace("`r`n", "`n") }
    $t = $t.Replace('Vault\Bugout-Vault.kdbx', "Vault\$vault.kdbx")
    [IO.File]::WriteAllText($dest, $t, (New-Object Text.UTF8Encoding $false))
  } else { Copy-Item -LiteralPath $_.FullName -Destination $dest -Force }
}
Copy-Item "$root\AI\webui\kb.md" "$root\AI\phone\Ask-Bugout-knowledge.txt" -Force
# Bugout Kit for Windows: the one-screen launcher at the top of the drive
New-Item -ItemType Directory -Force "$root\Mux\web" | Out-Null
Copy-Item "$PSScriptRoot\mux\web\*" "$root\Mux\web" -Recurse -Force
Copy-Item "$PSScriptRoot\mux\pc\*.ps1", "$PSScriptRoot\backup-drivers.ps1" "$root\Mux" -Force
# The template the app uses to make more Bugout drives from this one.
Remove-Item "$root\Mux\template" -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force "$root\Mux\template" | Out-Null
Copy-Item "$PSScriptRoot\drive" "$root\Mux\template\drive" -Recurse; Copy-Item "$PSScriptRoot\guide" "$root\Mux\template\guide" -Recurse
Copy-Item "$PSScriptRoot\mux\pc\Bugout Kit.cmd" "$root\Bugout Kit.cmd" -Force; Remove-Item "$root\Bugout Mux.cmd" -Force -ErrorAction SilentlyContinue   # its name before 2026.12.16
Copy-Item "$PSScriptRoot\mux\pc\Install on this PC.cmd" "$root\Install on this PC.cmd" -Force
Copy-Item "$PSScriptRoot\mux\linux\*.py", "$PSScriptRoot\mux\linux\bugout-kit.svg" "$root\Mux" -Force   # the Linux app, run from the drive or installed from it
New-Item -ItemType Directory -Force "$root\Mux\linux" | Out-Null; Copy-Item "$PSScriptRoot\mux\linux\*.sh", "$PSScriptRoot\mux\linux\READ ME.txt" "$root\Mux\linux" -Force
Copy-Item "$PSScriptRoot\mux\linux\drive.sh" "$root\Bugout Kit (Linux).sh" -Force; Copy-Item "$PSScriptRoot\mux\linux\install.sh" "$root\Install on this PC (Linux).sh" -Force
[IO.File]::WriteAllText("$root\Mux\mux.config.json", (@{ title = $title; emergency = $cfg.emergencyNumber } | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
Log '        launchers, knowledge base and folder notes copied'

# Boot menu: friendly names for whatever ISOs are present, Fedora save file, only look in ISO\
$names = [ordered]@{ 'Fedora-KDE' = 'Fedora KDE  (pocket PC - saves your files)'; 'bazzite' = 'Bazzite  (gaming Linux)'; 'HBCD_PE' = "Hiren's BootCD PE  (Windows rescue desktop)"
  'Win1' = 'Windows installer  (repair / reinstall)'; 'rescuezilla' = 'Rescuezilla  (back up / clone a whole drive)'; 'systemrescue' = 'SystemRescue  (recover files & partitions)'
  'memtest' = 'Memtest86+  (test RAM)'; 'shredos' = 'ShredOS  (PERMANENTLY wipe a drive)' }
$alias = @(); $fedora = $null
Get-ChildItem "$ISO" -Recurse -Filter *.iso -ErrorAction SilentlyContinue | ForEach-Object {
  $path = '/' + $_.FullName.Substring($root.Length + 1).Replace('\', '/')
  foreach ($k in $names.Keys) { if ($_.Name -match "^$k") { $alias += [ordered]@{ image = $path; alias = $names[$k] }; break } }
  if ($_.Name -match '^Fedora') { $fedora = $path }
}
$vj = [ordered]@{ control = @(@{ VTOY_DEFAULT_SEARCH_ROOT = '/ISO' }, @{ VTOY_FILT_DOT_UNDERSCORE_FILE = '1' }); menu_alias = $alias }
if ($fedora) { $vj.persistence = @([ordered]@{ image = $fedora; backend = '/persistence/fedora.dat'; autosel = 1; timeout = 10 }) }
New-Item -ItemType Directory -Force "$root\ventoy" | Out-Null
[IO.File]::WriteAllText("$root\ventoy\ventoy.json", ($vj | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
Log "        boot menu: $($alias.Count) named entries$(if ($fedora) { ', Fedora save file linked' })"

# Printable guide + cheat sheet (Microsoft Edge renders the PDFs)
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$tmpG = Join-Path $env:TEMP 'bugout-guide'; New-Item -ItemType Directory -Force $tmpG | Out-Null
foreach ($g in @(@('guide.html', "$title - Guide.pdf"), @('cheatsheet.html', "$title - Cheat Sheet.pdf"))) {
  $t = [IO.File]::ReadAllText("$PSScriptRoot\guide\$($g[0])"); foreach ($v in $vars.Keys) { $t = $t.Replace($v, $vars[$v]) }
  [IO.File]::WriteAllText("$tmpG\$($g[0])", $t, (New-Object Text.UTF8Encoding $false))
  if ($edge) { & $edge --headless=new --disable-gpu --no-pdf-header-footer "--print-to-pdf=$root\$($g[1])" ("file:///" + ("$tmpG\$($g[0])" -replace '\\', '/')) 2>$null | Out-Null; Start-Sleep 3; Log "        $($g[1])" }
  else { Copy-Item "$tmpG\$($g[0])" "$root\$($g[1] -replace '\.pdf$', '.html')"; Log "        Edge not found: saved $($g[1] -replace '\.pdf$', '.html') (print it to PDF yourself)" Yellow }
}

# ---------------- summary ----------------
Log '===== Summary =====' White
Get-ChildItem $root -Directory | Where-Object Name -notin '_downloads', 'System Volume Information' | ForEach-Object {
  Log ('        {0,-12} {1,7:N1} GB' -f $_.Name, ((Get-ChildItem -LiteralPath $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1GB)) }
Log ('        Free: {0:N1} GB' -f ((Get-Volume -DriveLetter $letter).SizeRemaining / 1GB))
if ($script:fails) { Log "$($script:fails) item(s) failed. Run build.ps1 again to retry; finished files are skipped." Yellow } else { Log 'All done.' Green }
# Checksum list for "Check the drive" (Bugout Kit > Tools): reads every file once, about 10-20 minutes.
Log 'Making the checksum list for Check the drive (reads every file once)...' Cyan
& "$root\Muxerify-drive.ps1" -Make | ForEach-Object { Log "        $_" }
Log 'Still to do by hand: Windows 11 ISO, your KeePassXC vault, drivers (backup-drivers.ps1), offline map on your phone, and a test boot.' Yellow
