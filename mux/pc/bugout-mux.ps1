# Bugout Mux for Windows: one window for everything on the Bugout Disk.
# Runs from the drive, or from a copy installed on this PC (Install on this PC.cmd: Companion or Pocket).
# It uses everything it can find: the installed copy AND a plugged-in Bugout Disk, picking the most
# accurate AI and the newest copy of each book. Plug the drive in or out while it runs: it notices.
# Everything stays on this computer (localhost only) unless you turn on "Share with nearby devices".
# Close this window to stop.
param([string]$Force, [switch]$NoAI, [switch]$NoWindow)   # -NoWindow: serve only, open no app window
$ErrorActionPreference = 'SilentlyContinue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path      # <root>\Mux
$self = Split-Path -Parent $here                              # the drive, or the install folder
$web  = Join-Path $here 'web'
$mesh = Join-Path $here 'mesh'                                # Meshtastic web client (offline copy)
$data = Join-Path $here 'data'                                # family info, checklist, test results
$installed = Test-Path (Join-Path $here 'install.json')       # running from a PC install, not the drive
$port = 8090; $llamaPort = 8080; $kiwixPort = 8081; $meshPort = 8092; $shareKiwixPort = 8082; $sharePort = 8085
$host.UI.RawUI.WindowTitle = 'Bugout Mux - keep this window open'

# Short timeout: while the AI loads its model it stops accepting connections, and a plain Connect() would block the screen for ~20 s.
function Test-Port($p) { $c = New-Object Net.Sockets.TcpClient; try { $ok = $c.BeginConnect('127.0.0.1', $p, $null, $null).AsyncWaitHandle.WaitOne(400) -and $c.Connected; $ok } catch { $false } finally { $c.Close() } }

# --- settings (title, emergency number, country, language) ---
$cfg = @{ title = 'Bugout Disk'; emergency = '911' }
$cf = Join-Path $here 'mux.config.json'
if (Test-Path $cf) { (Get-Content $cf -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $cfg[$_.Name] = $_.Value } }
$token = [guid]::NewGuid().ToString('N')
New-Item -ItemType Directory -Force $data | Out-Null
$pidFile = Join-Path $data 'servers.pid'

# --- where things are: this copy, the PC install, and a plugged-in Bugout Disk ---
$localInstall = Join-Path $env:LOCALAPPDATA 'BugoutMux'
function Find-Drive {
  foreach ($d in [IO.DriveInfo]::GetDrives()) {
    if (-not $d.IsReady -or $d.DriveType -notin 'Removable', 'Fixed') { continue }
    $r = $d.RootDirectory.FullName.TrimEnd('\')
    if ((Test-Path "$r\Mux\bugout-mux.ps1") -and ((Test-Path "$r\Knowledge") -or (Test-Path "$r\AI\models"))) { return $r }
  }
  $null
}
function Get-Roots {
  # Installed copies first (faster disk), the drive last.
  $r = @(); if ($installed) { $r += $self } elseif (Test-Path "$localInstall\Mux\install.json") { $r += $localInstall }
  if ($script:drive) { $r += $script:drive } elseif (-not $installed) { $r += $self }
  $r | Select-Object -Unique
}
function Find-First($rel) { foreach ($r in Get-Roots) { $f = Get-ChildItem (Join-Path $r $rel) | Select-Object -First 1 -ExpandProperty FullName; if ($f) { return $f } }; $null }
# The newest copy of each book (name minus its date); on a tie, the installed copy (faster).
function Get-Zims {
  $all = foreach ($r in Get-Roots) { Get-ChildItem (Join-Path $r 'Knowledge\*.zim') }
  # Group keeps the roots' order (installed copy first), so the first file with the newest name is the fastest copy.
  $all | Group-Object { $_.Name -replace '_\d{4}-\d\d\.zim$', '' } | ForEach-Object { $n = ($_.Group | Sort-Object Name -Descending)[0].Name; ($_.Group | Where-Object Name -eq $n)[0].FullName }
}
function Save-Pids { @($script:kiwix, $script:llama) | Where-Object { $_ -and -not $_.HasExited } | ForEach-Object { $_.Id } | Set-Content $pidFile }

$script:drive = Find-Drive
# Running from a folder that holds the content (a drive, or a copy of one) counts as the drive. A freshly unzipped app does not.
$selfIsDrive = -not $installed -and ((Test-Path "$self\Knowledge") -or (Test-Path "$self\AI\models"))
if (-not $script:drive -and $selfIsDrive) { $script:drive = $self }

Write-Host ''
Write-Host '  ============================================================' -ForegroundColor DarkYellow
Write-Host '   BUGOUT MUX' -ForegroundColor Yellow
Write-Host '  ============================================================' -ForegroundColor DarkYellow
Write-Host ("   Running : {0}" -f $(if ($installed) { "installed on this PC ($((Get-Content (Join-Path $here 'install.json') -Raw | ConvertFrom-Json).mode))" } else { 'from the Bugout Disk' }))
Write-Host ("   Drive   : {0}" -f $(if ($script:drive) { $script:drive } else { 'not plugged in (plug it in any time)' }))

# --- 1. offline library ---
$script:kiwix = $null; $script:zims = @()
function Start-Library {
  if ($script:kiwix -and -not $script:kiwix.HasExited) { Stop-Process -Id $script:kiwix.Id -Force; Start-Sleep -Milliseconds 300 }
  $script:kiwix = $null; $script:zims = @(Get-Zims)
  $exe = Find-First 'AI\kiwix-tools-win\kiwix-serve.exe'
  if (Test-Port $kiwixPort) { Write-Host '   Library : already running (started elsewhere)'; return }
  if ($script:zims -and $exe) {
    $script:kiwix = Start-Process $exe -ArgumentList (@('--address=127.0.0.1', "--port=$kiwixPort") + ($script:zims | ForEach-Object { "`"$_`"" })) -WindowStyle Hidden -PassThru
    Write-Host ("   Library : {0} books" -f $script:zims.Count)
  } else { Write-Host '   Library : none (plug in the Bugout Disk, or install Pocket)' }
  Save-Pids
}
Start-Library

# --- 2. AI: ask each copy's picker, keep the most accurate model (installed copy wins a tie: faster disk) ---
$script:llama = $null; $script:rt = $null; $script:aiRoot = $null; $script:lowpower = $false; $script:aiReady = $false
function Select-AI {
  $best = $null
  foreach ($r in Get-Roots) {
    $p = Join-Path $r 'AI\pick.ps1'
    if (-not (Test-Path $p) -or -not (Test-Path (Join-Path $r 'AI\llamafile.exe')) -or -not (Get-ChildItem (Join-Path $r 'AI\models\*.gguf'))) { continue }
    & $p -Force $Force -PickOnly -Quiet
    $rt = Get-Content (Join-Path $r 'AI\webui\runtime.json') -Raw | ConvertFrom-Json
    if ($Force -and $rt.file -notmatch [regex]::Escape($Force)) { continue }   # this copy doesn't have the model asked for
    if ($rt.file -and (-not $best -or [double]$rt.need -gt [double]$best.rt.need)) { $best = @{ rt = $rt; root = $r } }
  }
  $best
}
function Start-AI {
  if ($NoAI -or $script:lowpower) { return }
  $b = Select-AI; if (-not $b) { return }
  $script:rt = $b.rt; $script:aiRoot = $b.root; $ai = Join-Path $b.root 'AI'
  $script:llama = Start-Process (Join-Path $ai 'llamafile.exe') -WorkingDirectory $ai -WindowStyle Hidden -PassThru `
    -ArgumentList @('-m', "models\$($script:rt.file)", '--server', '--host', '127.0.0.1', '--port', "$llamaPort", '-c', "$($script:rt.ctx)", '-np', '1')   # one slot: questions queue instead of splitting the memory
  Write-Host ("   AI      : {0} - {1}{2}" -f $script:rt.model, $script:rt.speed, $(if ($b.root -eq $script:drive) { ' (from the drive)' } else { ' (from this PC)' }))
  Save-Pids
}
function Stop-AI {
  if ($script:llama -and -not $script:llama.HasExited) { Stop-Process -Id $script:llama.Id -Force }
  $script:llama = $null; $script:aiReady = $false
}
if (Test-Port $llamaPort) { Write-Host '   AI      : already running (started elsewhere)' } else { Start-AI }
if (-not $script:rt) { Write-Host '   AI      : off (none installed here; plug in the Bugout Disk, or install Pocket)' }

# --- the drive came or went: re-pick the library and, if it helps, the AI ---
$script:lastCheck = Get-Date
function Update-Drive {
  if (((Get-Date) - $script:lastCheck).TotalSeconds -lt 4) { return }
  $script:lastCheck = Get-Date
  $now = Find-Drive; if (-not $now -and $selfIsDrive) { $now = $self }
  if ($now -eq $script:drive) { return }
  $old = $script:drive; $script:drive = $now
  Write-Host ("   Drive   : {0}" -f $(if ($now) { "$now plugged in" } else { 'removed' })) -ForegroundColor Cyan
  Update-Actions
  Start-Library
  if ($NoAI -or $script:lowpower) { return }
  $aiGone = $old -and $script:aiRoot -eq $old                          # its model file was on the drive
  $better = $false
  if ($now) { $b = Select-AI; $better = $b -and (-not $script:rt -or [double]$b.rt.need -gt [double]$script:rt.need) }
  if ($aiGone -or $better -or -not $script:llama) { Stop-AI; $script:rt = $null; Start-AI }
}

# --- 3. what the buttons can do on this PC ---
$edge = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe').'(default)'
function Update-Actions {
  $d = $script:drive
  $script:guide = Find-First '*Guide.pdf'; $script:cheat = Find-First '*Cheat Sheet.pdf'
  $script:keepass = if ($d) { Get-ChildItem "$d\Tools\Windows\KeePassXC" -Recurse -Filter 'KeePassXC.exe' | Select-Object -First 1 -ExpandProperty FullName }
  $script:vaultDb = if ($d) { Get-ChildItem "$d\Vault" -Filter *.kdbx | Select-Object -First 1 -ExpandProperty FullName }
  $script:maps = Find-First 'Maps\*.mwm'; if (-not $script:maps -and $d) { $script:maps = Get-ChildItem "$d\Maps" -File | Where-Object Name -notmatch 'READ ME' | Select-Object -First 1 -ExpandProperty FullName }
  $script:phone = if ($d) { "$d\Tools\Android\Prepare my phone.cmd" }
  $script:docDirs = @(foreach ($r in Get-Roots) { foreach ($s in 'Documents', 'Knowledge\Books') { $p = Join-Path $r $s; if (Test-Path $p) { $p } } })
  $a = @('boot', 'fixpc', 'share', 'openfile')
  if ($d) { $a += 'files', 'vault' }
  if ($script:guide) { $a += 'guide' }; if ($script:cheat) { $a += 'cheatsheet' }; if ($script:maps) { $a += 'maps' }
  if ($script:phone -and (Test-Path $script:phone)) { $a += 'phone' }
  if (Test-Path (Join-Path $mesh 'index.html.gz')) { $a += 'mesh' }
  if ($d -and (Test-Path "$d\Mux\verify-drive.ps1")) { $a += 'verify' }
  if ($script:rt -or $script:lowpower) { $a += 'lowpower' }
  $script:actions = $a
}
Update-Actions

function Open-AppWindow($u, $size) { if ($edge) { Start-Process $edge "--app=$u --window-size=$size" } else { Start-Process $u } }

# A document path from the page must stay inside a Documents\ or Knowledge\Books\ folder we listed.
function Resolve-Doc($rel) {
  if (-not $rel) { return $null }
  foreach ($r in Get-Roots) {
    $full = [IO.Path]::GetFullPath((Join-Path $r $rel))
    foreach ($d in $script:docDirs) { if ($full.StartsWith($d + '\', 'OrdinalIgnoreCase') -and (Test-Path $full -PathType Leaf)) { return $full } }
  }
  $null
}
function Get-DocList {
  $seen = @{}
  $out = foreach ($r in Get-Roots) { foreach ($s in 'Documents', 'Knowledge\Books') {
    $d = Join-Path $r $s; if (-not (Test-Path $d)) { continue }
    Get-ChildItem $d -Recurse -File -Include *.pdf, *.txt, *.md, *.html, *.htm | ForEach-Object {
      $rel = $_.FullName.Substring($r.TrimEnd('\').Length + 1)
      if (-not $seen[$rel]) { $seen[$rel] = 1; [ordered]@{ name = $_.Name; path = $rel; size = $_.Length } } } } }
  ConvertTo-Json @($out) -Compress
}

# --- sharing: read-only copy of the cards + library for phones on the same Wi-Fi ---
$script:share = $null
function Get-LanIP {
  $c = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1
  if ($c) { return $c.IPv4Address[0].IPAddress }
  (Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' } | Select-Object -First 1).IPAddress
}
function Start-Share {
  if ($script:share) { return }
  $kw = $null; $exe = Find-First 'AI\kiwix-tools-win\kiwix-serve.exe'
  if ($script:zims -and $exe) { $kw = Start-Process $exe -ArgumentList (@('--address=0.0.0.0', "--port=$shareKiwixPort") + ($script:zims | ForEach-Object { "`"$_`"" })) -WindowStyle Hidden -PassThru }
  $sync = [hashtable]::Synchronized(@{})
  $guest = @{ platform = 'guest'; guest = $true; title = $cfg.title; emergency = $cfg.emergency; country = $cfg.country; lang = $cfg.lang; drive = $false; llama = $null; actions = @(); kiwixPort = $(if ($kw) { $shareKiwixPort } else { 0 }) }
  $ps = [PowerShell]::Create()
  [void]$ps.AddScript({
    param($web, $port, $guest, $sync)
    $types = @{ '.html' = 'text/html; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.js' = 'text/javascript' }
    $ok = '^(index\.html|cards\.json|cards-es\.json|emergency\.json|vendor/qrcode\.js)$'
    $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Any, $port); $l.Start(); $sync.l = $l
    while ($true) {
      try { $c = $l.AcceptTcpClient() } catch { break }
      try {
        $s = $c.GetStream(); $s.ReadTimeout = 5000; $r = [IO.StreamReader]::new($s)
        $line = $r.ReadLine(); $hostHdr = ''
        while ($h = $r.ReadLine()) { if ($h -match '^Host:\s*([^:\s]+)') { $hostHdr = $Matches[1] } }
        $p = [Uri]::UnescapeDataString((($line -split ' ')[1] -split '\?')[0]).TrimStart('/'); if (-not $p) { $p = 'index.html' }
        $code = '200 OK'; $type = 'text/plain'
        if ($p -eq 'mux.json') {
          $g = $guest.Clone(); $g.kiwix = $(if ($guest.kiwixPort) { "http://${hostHdr}:$($guest.kiwixPort)" } else { $null })
          $body = [Text.Encoding]::UTF8.GetBytes(($g | ConvertTo-Json -Compress)); $type = $types['.json']
        } elseif ($p -match $ok) { $body = [IO.File]::ReadAllBytes((Join-Path $web $p)); $type = $types[[IO.Path]::GetExtension($p)] }
        else { $code = '404 Not Found'; $body = [Text.Encoding]::UTF8.GetBytes('not shared') }
        $hd = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $code`r`nContent-Type: $type`r`nContent-Length: $($body.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n")
        $s.Write($hd, 0, $hd.Length); $s.Write($body, 0, $body.Length); $s.Flush()
      } catch {} finally { $c.Close() }
    }
  }).AddArgument($web).AddArgument($sharePort).AddArgument($guest).AddArgument($sync)
  $h = $ps.BeginInvoke()
  $script:share = @{ ps = $ps; sync = $sync; kiwix = $kw; url = "http://$(Get-LanIP):$sharePort/" }
  Write-Host ("   Sharing : ON at {0}  (Windows may ask to allow access: choose Private networks)" -f $script:share.url) -ForegroundColor Green
}
function Stop-Share {
  if (-not $script:share) { return }
  try { $script:share.sync.l.Stop() } catch {}
  if ($script:share.kiwix) { Stop-Process -Id $script:share.kiwix.Id -Force }
  $script:share.ps.Dispose(); $script:share = $null
  Write-Host '   Sharing : off'
}

# --- packs: download or copy the AI and library onto this PC and/or the Bugout drive (Storage screen) ---
# Web\catalog.json lists every pack. A background worker does the slow part (download, checksum, copy) so the
# screen keeps working; removing files and restarting the library/AI happen here, in the main loop.
$script:catalog = (Get-Content (Join-Path $web 'catalog.json') -Raw | ConvertFrom-Json).packs
$script:pk = [hashtable]::Synchronized(@{ jobs = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); cancel = $false; changed = $false; drop = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); n = 0 })
$script:hw = $null
function Get-PcRoot { if ($installed) { $self } else { $localInstall } }
function Test-PcReady { $installed -or (Test-Path "$localInstall\Mux\install.json") }
function Get-PackMatches($p, $root) {
  # For each file entry of the pack: the files of it that are in this root (a program folder counts once its main file is there).
  foreach ($f in $p.files) {
    $m = @(Get-ChildItem -Path (Join-Path $root $f.match) -File | Where-Object Name -notmatch '\.part$')
    if ($f.unzip -and $m) { $m = @(Get-ChildItem (Join-Path $root $f.path) -Recurse -File) }
    , $m
  }
}
function Get-PackState($p, $root) {
  if (-not $root -or -not (Test-Path $root)) { return @{ have = 'no'; bytes = 0; names = @() } }
  $m = @(Get-PackMatches $p $root); $n = 0; $bytes = 0; $names = @()
  for ($i = 0; $i -lt $p.files.Count; $i++) {
    $want = if ($p.files[$i].src.type -eq 'parts') { $p.files[$i].src.parts.Count } else { 1 }
    if ($m[$i].Count -ge $want) { $n++ }
    $m[$i] | ForEach-Object { $bytes += $_.Length; $names += $_.Name }
  }
  @{ have = $(if ($n -eq $p.files.Count) { 'yes' } elseif ($names.Count) { 'partial' } else { 'no' }); bytes = $bytes; names = $names }
}
function Get-Hardware {
  if ($script:hw) { return $script:hw }
  $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1); $budget = [math]::Round($ram - 2.5, 1)
  foreach ($r in Get-Roots) { $p = Join-Path $r 'AI\pick.ps1'; if (Test-Path $p) { & $p -PickOnly -Quiet; $j = Get-Content (Join-Path $r 'AI\webui\runtime.json') -Raw | ConvertFrom-Json; if ($j.budget) { $budget = [double]$j.budget; $gpu = $j.gpu }; break } }
  $script:hw = @{ ram = $ram; budget = $budget; gpu = $gpu }; $script:hw
}
function Get-Free($root) { try { $d = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($root)); @{ free = $d.AvailableFreeSpace; total = $d.TotalSize } } catch { @{ free = 0; total = 0 } } }
function Get-SpareDrives {
  # USB/other drives that could become a Bugout drive (not Windows' own drive).
  $sys = [IO.Path]::GetPathRoot($env:SystemRoot)
  foreach ($d in [IO.DriveInfo]::GetDrives()) {
    if (-not $d.IsReady -or $d.DriveType -notin 'Removable', 'Fixed' -or $d.RootDirectory.FullName -eq $sys) { continue }
    $r = $d.RootDirectory.FullName.TrimEnd('\')
    [ordered]@{ root = $r; label = $d.VolumeLabel; free = $d.AvailableFreeSpace; total = $d.TotalSize; usb = $d.DriveType -eq 'Removable'; bugout = [bool](Test-Path "$r\Mux\bugout-mux.ps1") }
  }
}
function Get-JobsJson { @(foreach ($j in @($script:pk.jobs.ToArray())) { [ordered]@{ id = $j.id; pack = $j.pack; target = $j.target; kind = $j.kind; state = $j.state; done = $j.done; total = $j.total; file = $j.file; msg = $j.msg } }) }
function Get-PacksJson {
  Update-Drive; Sync-Packs
  $pc = Get-PcRoot; $dr = if ($script:drive -and $script:drive -ne $pc) { $script:drive }
  $st = foreach ($p in $script:catalog) { [ordered]@{ id = $p.id; pc = (Get-PackState $p $pc); drive = (Get-PackState $p $dr) } }
  $fpc = Get-Free $pc; $fdr = if ($dr) { Get-Free $dr }
  [ordered]@{ pc = [ordered]@{ root = $pc; ready = (Test-PcReady); free = $fpc.free; total = $fpc.total }
    drive = $(if ($dr) { [ordered]@{ root = $dr; free = $fdr.free; total = $fdr.total } } else { $null })
    hw = (Get-Hardware); state = @($st); jobs = @(Get-JobsJson); spare = @(Get-SpareDrives); running = $script:rt.file } | ConvertTo-Json -Depth 6 -Compress
}
function Add-PackJob($kind, $p, $target, $root, $from) {
  # Skip if the same thing is already waiting or running.
  foreach ($j in @($script:pk.jobs.ToArray())) { if ($j.pack -eq $p.id -and $j.target -eq $target -and $j.state -in 'queued', 'running', 'checking') { return } }
  $script:pk.n++
  $j = [hashtable]::Synchronized(@{ id = $script:pk.n; pack = $p.id; target = $target; kind = $kind; root = $root; from = $from; state = 'queued'; done = 0; total = [double]$p.size; file = ''; msg = ''
    spec = ($p | ConvertTo-Json -Depth 8 -Compress) })
  [void]$script:pk.jobs.Add($j)
}
function Remove-PackFiles($p, $root) {
  # Stop whatever has the files open first (the library server, or the AI if it runs this model).
  $files = @(Get-PackMatches $p $root | ForEach-Object { $_ })
  if ($files | Where-Object { $script:zims -contains $_.FullName }) { if ($script:kiwix -and -not $script:kiwix.HasExited) { Stop-Process -Id $script:kiwix.Id -Force; Start-Sleep -Milliseconds 400 } }
  if ($script:rt.file -and $script:aiRoot -eq $root -and ($files | Where-Object Name -eq $script:rt.file)) { Stop-AI; $script:rt = $null }
  foreach ($f in $files) { Remove-Item -LiteralPath $f.FullName -Force; Remove-Item -LiteralPath "$($f.FullName).safety.json" -Force }
  foreach ($e in $p.files) { if ($e.unzip) { Remove-Item (Join-Path $root $e.path) -Recurse -Force } }
  $script:pk.changed = $true
}
function Invoke-PackPlan($want) {
  # $want: { packId: { pc: true/false, drive: true/false } }. Removes what is no longer wanted, queues the rest.
  $pc = Get-PcRoot; $dr = if ($script:drive -and $script:drive -ne $pc) { $script:drive }
  $roots = @{ pc = $pc; drive = $dr }; $removed = @(); $queued = 0
  # Finished jobs drop off the list when a new plan starts.
  foreach ($j in @($script:pk.jobs.ToArray())) { if ($j.state -notin 'queued', 'running', 'checking') { $script:pk.jobs.Remove($j) } }
  foreach ($p in $script:catalog) {
    $w = $want.($p.id); if (-not $w) { continue }
    foreach ($t in 'pc', 'drive') {
      $root = $roots[$t]; if (-not $root -or $null -eq $w.$t) { continue }
      $s = Get-PackState $p $root
      if (-not $w.$t -and $s.have -ne 'no') { Remove-PackFiles $p $root; $removed += "$($p.id)@$t" }
    }
  }
  foreach ($t in 'pc', 'drive') {
    $root = $roots[$t]; if (-not $root) { continue }; $other = if ($t -eq 'pc') { $dr } else { $pc }
    $todo = @($script:catalog | Where-Object { $w = $want.($_.id); $w -and $w.$t -and (Get-PackState $_ $root).have -ne 'yes' })
    # The programs that run the AI and library come first: needed by anything wanted here (new, or already here and kept).
    $kept = @($script:catalog | Where-Object { $w = $want.($_.id); if ($w -and $null -ne $w.$t) { $w.$t } else { (Get-PackState $_ $root).have -ne 'no' } })
    $need = @($kept | ForEach-Object { $_.requires } | Where-Object { $_ } | Select-Object -Unique)
    $eng = @($script:catalog | Where-Object { $need -contains $_.id -and (Get-PackState $_ $root).have -ne 'yes' })
    if (-not $todo -and -not $eng) { continue }
    if ($t -eq 'pc' -and -not (Test-PcReady)) { Add-PackJob 'install' @{ id = 'app'; size = 20MB } 'pc' $pc $null; $queued++ }
    foreach ($p in @($eng) + @($todo)) {
      # Copy from the other place when it already has it (faster, and works with no internet).
      if ($other -and (Get-PackState $p $other).have -eq 'yes') { Add-PackJob 'copy' $p $t $root $other } else { Add-PackJob 'download' $p $t $root $null }
      $queued++
    }
  }
  @{ removed = $removed; queued = $queued }
}
function Sync-Packs {
  # A job finished (or files were removed): restart the library with the new books and pick the AI again.
  if (-not $script:pk.changed) { return }
  $script:pk.changed = $false
  if ($script:pk.drop.Count) {
    if ($script:kiwix -and -not $script:kiwix.HasExited) { Stop-Process -Id $script:kiwix.Id -Force; Start-Sleep -Milliseconds 400 }
    foreach ($f in @($script:pk.drop.ToArray())) { Remove-Item -LiteralPath $f -Force; if (-not (Test-Path -LiteralPath $f)) { $script:pk.drop.Remove($f) } }
  }
  Update-Actions; Start-Library
  if ($NoAI -or $script:lowpower -or (-not $script:llama -and (Test-Port $llamaPort))) { return }   # off, or run by another window
  $b = Select-AI
  if ($b -and (-not $script:llama -or $script:llama.HasExited -or -not $script:rt -or [double]$b.rt.need -gt [double]$script:rt.need)) { Stop-AI; $script:rt = $null; Start-AI }
}
$script:pkWorker = [PowerShell]::Create()
[void]$script:pkWorker.AddScript({
  param($pk, $muxDir)
  $ErrorActionPreference = 'Stop'
  $UA = 'BugoutMux/1.0 (offline emergency kit)'
  function Txt($u) { $r = Invoke-WebRequest $u -UseBasicParsing -Headers @{ 'User-Agent' = $UA }; if ($r.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($r.Content) } else { $r.Content } }
  function ShaOf($text, $name) { $m = [regex]::Match($text, "(?im)(?:^([0-9a-f]{64})\s+\*?(?:\S*/)?$([regex]::Escape($name))\s*$|^([0-9a-f]{64})\s*$)"); if ($m.Success) { $m.Groups[1].Value + $m.Groups[2].Value } }
  function SizeOf($u) { try { $q = [Net.HttpWebRequest]::Create($u); $q.Method = 'HEAD'; $q.UserAgent = $UA; $q.Timeout = 15000; $r = $q.GetResponse(); $n = $r.ContentLength; $r.Close(); [double]$n } catch { 0 } }
  function Latest($list, $re) { [regex]::Matches($list, 'href="([^"]+)"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -match $re } | Sort-Object { $_ -replace '\D', '' } | Select-Object -Last 1 }
  # What to download for one file entry of a pack: newest file, its checksum (when published) and size.
  function Resolve-Src($e) {
    $s = $e.src
    switch ($s.type) {
      'hf' { $meta = Invoke-RestMethod "https://huggingface.co/api/models/$($s.repo)/tree/main" -Headers @{ 'User-Agent' = $UA }; $x = $meta | Where-Object path -eq $s.file
             , @(@{ url = "https://huggingface.co/$($s.repo)/resolve/main/$($s.file)"; name = $s.file; sha = $x.lfs.oid; size = [double]$x.size }) }
      'kiwix' { $base = "https://download.kiwix.org/zim/$($s.dir)/"; $n = Latest (Txt $base) ('^' + [regex]::Escape($s.prefix) + '\d{4}-\d\d\.zim$')
                if (-not $n) { throw "No $($s.prefix) file found on download.kiwix.org" }
                , @(@{ url = $base + $n; name = $n; sha = (ShaOf (Txt ($base + $n + '.sha256')) $n); size = (SizeOf ($base + $n)) }) }
      'kiwix-tools' { $base = 'https://download.kiwix.org/release/kiwix-tools/'; $l = Txt $base
                      $n = [regex]::Matches($l, 'href="([^"]+)"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -match $s.file } | Sort-Object { [version]([regex]::Match($_, $s.file).Groups[1].Value) } | Select-Object -Last 1
                      $sha = try { ShaOf (Txt ($base + $n + '.sha256')) $n } catch { $null }
                      , @(@{ url = $base + $n; name = $n; sha = $sha; size = (SizeOf ($base + $n)) }) }
      'github' { $a = (Invoke-RestMethod "https://api.github.com/repos/$($s.repo)/releases/latest" -Headers @{ 'User-Agent' = $UA }).assets | Where-Object name -match $s.asset | Select-Object -First 1
                 if (-not $a) { throw "No download found in $($s.repo)" }
                 , @(@{ url = $a.browser_download_url; name = $a.name; sha = $(if ($a.digest -match 'sha256:(\w+)') { $Matches[1] }); size = [double]$a.size }) }
      'parts' { , @(foreach ($p in $s.parts) { @{ url = $s.url.Replace('{p}', $p); name = (Split-Path $e.path.Replace('{p}', $p) -Leaf); part = $p; sha = $null; size = 0 } }) }
      default { , @(@{ url = $s.url; name = (Split-Path $s.url -Leaf); sha = $s.sha256; size = [double]$s.size }) }
    }
  }
  function Get-Dest($root, $e, $item) {
    if ($e.path.EndsWith('/')) { Join-Path $root ($e.path + $item.name) } else { Join-Path $root ($(if ($item.part) { $e.path.Replace('{p}', $item.part) } else { $e.path })) }
  }
  function Assert-Space($dest, $bytes) {
    $d = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($dest))
    if ($bytes -gt 0 -and $d.AvailableFreeSpace -lt $bytes + 512MB) { throw ("Not enough space on {0}: needs {1:N1} GB more" -f $d.Name, (($bytes + 512MB - $d.AvailableFreeSpace) / 1GB)) }
  }
  function Get-Url($j, $url, $dest, $sha, $base) {
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    $part = "$dest.part"
    for ($try = 0; $try -lt 2; $try++) {
      $psi = New-Object Diagnostics.ProcessStartInfo 'curl.exe'
      $psi.Arguments = "-L --fail --silent --show-error --retry 5 --retry-delay 5 --connect-timeout 20 -C - -A `"$UA`" -o `"$part`" `"$url`""
      $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardError = $true
      $pr = [Diagnostics.Process]::Start($psi)
      while (-not $pr.WaitForExit(400)) {
        if ($pk.cancel) { $pr.Kill(); throw 'cancelled' }
        if (Test-Path -LiteralPath $part) { $j.done = $base + (Get-Item -LiteralPath $part).Length }
      }
      $err = $pr.StandardError.ReadToEnd()
      if ($pr.ExitCode -eq 33) { Remove-Item -LiteralPath $part -Force; continue }   # server can't resume: start over
      if ($pr.ExitCode -ne 0) { throw "Download failed (curl $($pr.ExitCode)): $($err.Trim()) Check the internet connection, then press Apply again: it resumes where it stopped." }
      break
    }
    if ($sha) {
      $j.state = 'checking'
      $h = (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash
      if ($h -ne $sha.ToUpper()) { Remove-Item -LiteralPath $part -Force; throw "Checksum did not match for $(Split-Path $dest -Leaf): the download was damaged and was deleted. Press Apply to try again." }
      $j.state = 'running'
    }
    Move-Item -LiteralPath $part $dest -Force
  }
  function Copy-Big($j, $from, $dest, $base) {
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    $part = "$dest.part"; $in = [IO.File]::OpenRead($from); $out = [IO.File]::Create($part); $buf = New-Object byte[] (4MB); $n = 0
    try { while (($r = $in.Read($buf, 0, $buf.Length)) -gt 0) { if ($pk.cancel) { throw 'cancelled' }; $out.Write($buf, 0, $r); $n += $r; $j.done = $base + $n } }
    finally { $in.Close(); $out.Close() }
    if ((Get-Item -LiteralPath $part).Length -ne (Get-Item -LiteralPath $from).Length) { Remove-Item -LiteralPath $part -Force; throw "Copy of $(Split-Path $from -Leaf) came out the wrong size: the drive may be failing." }
    Move-Item -LiteralPath $part $dest -Force
  }
  function Expand-Into($zip, $dir) {
    $tmp = "$dir.unzip"; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
    $top = @(Get-ChildItem $tmp); if ($top.Count -eq 1 -and $top[0].PSIsContainer) { $tmp2 = $top[0].FullName } else { $tmp2 = $tmp }   # zip with one folder inside: use its contents
    Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force (Split-Path $dir) | Out-Null
    Move-Item $tmp2 $dir; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath $zip -Force
  }
  # An older copy of the same book (different date) is removed once the new one is in place.
  function Drop-Older($root, $e, $keep) {
    if ($e.unzip -or -not $e.path.EndsWith('/')) { return }
    Get-ChildItem -Path (Join-Path $root $e.match) -File | Where-Object { $_.Name -ne $keep -and $_.Name -notmatch '\.part$' } | ForEach-Object { [void]$pk.drop.Add($_.FullName) }
  }

  while ($true) {
    $j = $null
    for ($i = 0; $i -lt $pk.jobs.Count; $i++) { if ($pk.jobs[$i].state -eq 'queued') { $j = $pk.jobs[$i]; break } }
    if (-not $j) { $pk.cancel = $false; Start-Sleep -Milliseconds 500; continue }
    $j.state = 'running'
    try {
      $p = $j.spec | ConvertFrom-Json
      if ($j.kind -eq 'install') {
        # This PC has no copy of the app yet: install the small app first (same as "Install on this PC", Companion).
        $j.file = 'Bugout Mux'
        $pr = Start-Process powershell -WindowStyle Hidden -PassThru -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$muxDir\install-bugout.ps1`" -Mode Companion -Yes -Path `"$($j.root)`""
        if (-not (Test-Path "$($j.root)\Mux\install.json")) { throw 'Could not install the app on this PC.' }
      } elseif ($j.kind -eq 'prepare') {
        # Turn a USB drive into a Bugout drive: add the app and the empty folders. Nothing on the drive is erased.
        $r = $j.root; $j.file = $r
        robocopy $muxDir "$r\Mux" /E /R:1 /W:1 /NJH /NJS /NDL /NFL /XD data /XF install.json manifest.sha256 | Out-Null
        $src = Split-Path $muxDir
        New-Item -ItemType Directory -Force "$r\AI\models", "$r\AI\webui", "$r\Knowledge", "$r\Documents" | Out-Null
        foreach ($f in 'AI\pick.ps1', 'AI\webui\kb.md') { $s2 = Join-Path $src $f; if (Test-Path $s2) { Copy-Item $s2 (Join-Path $r $f) -Force } }
        Remove-Item "$r\Mux\Bugout Mux.cmd", "$r\Mux\Install on this PC.cmd" -Force -ErrorAction SilentlyContinue
        # The two launchers at the top of the drive.
        Set-Content "$r\Bugout Mux.cmd" -Encoding ASCII -Value "@echo off`r`ntitle Bugout Mux - keep this window open`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0Mux\bugout-mux.ps1`" %*`r`nif errorlevel 1 pause"
        Set-Content "$r\Install on this PC.cmd" -Encoding ASCII -Value "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0Mux\install-bugout.ps1`" %*"
        if (-not (Test-Path "$r\Mux\bugout-mux.ps1")) { throw "Could not write to $r (is it read-only or full?)" }
      } elseif ($j.kind -eq 'copy') {
        $items = foreach ($e in $p.files) {
          $g = if ($e.unzip) { Get-ChildItem (Join-Path $j.from $e.path) -Recurse -File } else { Get-ChildItem -Path (Join-Path $j.from $e.match) -File }   # a program folder: all of it
          foreach ($f in @($g | Where-Object Name -notmatch '\.part$')) { @{ e = $e; f = $f } } }
        $j.total = [double](($items | ForEach-Object { $_.f.Length } | Measure-Object -Sum).Sum)
        Assert-Space $j.root $j.total
        $base = 0
        foreach ($it in $items) {
          $rel = $it.f.FullName.Substring($j.from.TrimEnd('\').Length + 1); $dest = Join-Path $j.root $rel; $j.file = $it.f.Name
          if (-not ((Test-Path -LiteralPath $dest) -and (Get-Item -LiteralPath $dest).Length -eq $it.f.Length)) { Copy-Big $j $it.f.FullName $dest $base }
          if (Test-Path -LiteralPath "$($it.f.FullName).safety.json") { Copy-Item -LiteralPath "$($it.f.FullName).safety.json" "$dest.safety.json" -Force }   # its safety-test result travels with it
          Drop-Older $j.root $it.e $it.f.Name
          $base += $it.f.Length; $j.done = $base
        }
      } else {
        $plan = foreach ($e in $p.files) { foreach ($it in (Resolve-Src $e)) { @{ e = $e; it = $it } } }
        $known = [double](($plan | ForEach-Object { $_.it.size } | Measure-Object -Sum).Sum); if ($known -gt 0) { $j.total = $known }
        Assert-Space $j.root $j.total
        $base = 0
        foreach ($x in $plan) {
          $e = $x.e; $it = $x.it; $j.file = $it.name; $dest = $null
          if ($e.unzip) {
            $zip = Join-Path $j.root "Mux\data\dl\$($it.name)"
            Get-Url $j $it.url $zip $it.sha $base
            Expand-Into $zip (Join-Path $j.root $e.path.TrimEnd('/'))
          } else {
            $dest = Get-Dest $j.root $e $it
            if (-not (Test-Path -LiteralPath $dest)) { Get-Url $j $it.url $dest $it.sha $base }
            Drop-Older $j.root $e $it.name
          }
          $base += $(if ($it.size -gt 0) { $it.size } elseif ($dest -and (Test-Path -LiteralPath $dest)) { (Get-Item -LiteralPath $dest).Length } else { 0 })
          $j.done = $base
        }
        if ($j.done -gt 0) { $j.total = [math]::Max($j.total, $j.done) }
      }
      $j.state = 'done'; $j.done = $j.total; $j.file = ''
    } catch {
      $m = $_.Exception.Message
      if ($m -eq 'cancelled' -or $pk.cancel) {
        $j.state = 'cancelled'; $j.msg = ''
        for ($i = 0; $i -lt $pk.jobs.Count; $i++) { if ($pk.jobs[$i].state -eq 'queued') { $pk.jobs[$i].state = 'cancelled' } }
        $pk.cancel = $false
      } else { $j.state = 'error'; $j.msg = $m }
    }
    $pk.changed = $true
  }
}).AddArgument($script:pk).AddArgument($here)
[void]$script:pkWorker.BeginInvoke()

function Invoke-MuxAction($name, $arg) {
  switch ($name) {
    'guide'      { Start-Process $script:guide }
    'cheatsheet' { Start-Process $script:cheat }
    'files'      { Start-Process explorer.exe $script:drive }
    'maps'       { Start-Process explorer.exe (Split-Path $script:maps) }
    'vault'      { if ($script:keepass -and $script:vaultDb) { Start-Process $script:keepass "`"$($script:vaultDb)`"" } elseif ($script:keepass) { Start-Process $script:keepass } else { Start-Process explorer.exe "$($script:drive)\Vault" } }
    'phone'      { Start-Process $script:phone -WorkingDirectory (Split-Path $script:phone) }
    'fixpc'      { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $here 'fix-this-pc.ps1')`"" }
    'verify'     { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$($script:drive)\Mux\verify-drive.ps1`"" }
    'mesh'       { Open-AppWindow "http://localhost:$meshPort/" '1200,860' }
    'openfile'   { $f = Resolve-Doc $arg; if ($f) { Start-Process $f } }
    'lowpower'   { if ($arg -eq '1') { Stop-AI; $script:lowpower = $true; Write-Host '   AI      : off (low power)' } else { $script:lowpower = $false; if (-not (Test-Port $llamaPort)) { Start-AI } } }
    'share'      { if ($arg -eq '1') { Start-Share } else { Stop-Share } }
  }
}

function Get-MuxConfig {
  Update-Drive; Sync-Packs
  $up = Test-Port $llamaPort
  $ready = $false
  if ($up) {
    if ($script:aiReady) { $ready = $true }   # once ready, it stays ready until we stop it
    else { try { $w = [Net.WebRequest]::Create("http://127.0.0.1:$llamaPort/health"); $w.Timeout = 1500; $r = $w.GetResponse(); $ready = $r.StatusCode -eq 200; $r.Close() } catch {} }
  }
  $script:aiReady = $ready
  $starting = $script:llama -and -not $script:llama.HasExited -and -not $ready
  $rt = $script:rt
  [ordered]@{ platform = 'pc'; title = $cfg.title; emergency = $cfg.emergency; country = $cfg.country; lang = $cfg.lang; drive = [bool]$script:drive; installed = $installed; token = $token; packs = $true
    llama = $(if ($ready) { "http://127.0.0.1:$llamaPort" } else { $null }); llamaLoading = [bool](($up -and -not $ready) -or $starting); lowpower = $script:lowpower
    kiwix = $(if (Test-Port $kiwixPort) { "http://127.0.0.1:$kiwixPort" } else { $null }); docs = [bool]$script:docDirs
    share = @{ on = [bool]$script:share; url = $(if ($script:share) { $script:share.url } else { $null }) }
    model = $rt.model; modelId = $(if ($rt.file -and $script:aiRoot) { $m = Get-Item (Join-Path $script:aiRoot "AI\models\$($rt.file)"); "$($m.Name):$($m.Length)" }); speed = $rt.speed; ctx = $rt.ctx; excerpts = $rt.excerpts; actions = $script:actions } | ConvertTo-Json -Compress
}

# If this window is closed, stop the servers we started (their ids are kept up to date in data\servers.pid).
$watch = "Wait-Process -Id $PID; Get-Content '$pidFile' -EA 0 | % { Stop-Process -Id `$_ -Force -EA 0 }; " +
  "Get-NetTCPConnection -LocalPort $shareKiwixPort -State Listen -EA 0 | % { Stop-Process -Id `$_.OwningProcess -Force -EA 0 }"
Start-Process powershell -WindowStyle Hidden -ArgumentList "-NoProfile -Command `"$watch`""

# --- 4. serve the Mux screen (and the mesh radio client on its own port) ---
$types = @{ '.html' = 'text/html; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.md' = 'text/plain; charset=utf-8'; '.js' = 'text/javascript'; '.mjs' = 'text/javascript'; '.css' = 'text/css'
  '.png' = 'image/png'; '.svg' = 'image/svg+xml'; '.ico' = 'image/x-icon'; '.webmanifest' = 'application/manifest+json'; '.wasm' = 'application/wasm'; '.pdf' = 'application/pdf'; '.txt' = 'text/plain; charset=utf-8'; '.htm' = 'text/html; charset=utf-8'; '.woff2' = 'font/woff2'; '.json.gz' = 'application/json' }
# A listener that failed to start can't be reused: make a new one for each port tried (8090, then 8091... if another copy runs).
while ($true) { $listener = New-Object Net.HttpListener; $listener.Prefixes.Add("http://localhost:$port/"); try { $listener.Start(); break } catch { $listener.Close(); $port++; if ($port -gt 8089 + 9) { Write-Host 'No free port.' -ForegroundColor Red; exit 1 } } }
if ($script:actions -contains 'mesh') { try { $listener.Stop(); $listener.Prefixes.Add("http://localhost:$meshPort/"); $listener.Start() } catch { $listener = New-Object Net.HttpListener; $listener.Prefixes.Add("http://localhost:$port/"); $listener.Start(); $script:actions = $script:actions | Where-Object { $_ -ne 'mesh' } } }
$url = "http://localhost:$port/"
Write-Host ("   Screen  : {0}" -f $url)
if ($script:actions -contains 'mesh') { Write-Host ("   Mesh    : http://localhost:{0}/  (plug a Meshtastic radio in by USB, or pair by Bluetooth)" -f $meshPort) }
Write-Host '   Keep this window open while you use Bugout Mux. Close it to stop.' -ForegroundColor Gray
Write-Host '  ============================================================' -ForegroundColor DarkYellow
if (-not $NoWindow) { Open-AppWindow $url '1100,860' }

function Send-Bytes($res, $bytes, $type) { $res.ContentType = $type; $res.ContentLength64 = $bytes.Length; $res.OutputStream.Write($bytes, 0, $bytes.Length) }
$utf8 = [Text.Encoding]::UTF8
while ($listener.IsListening) {
  $ctx = $listener.GetContext(); $req = $ctx.Request; $res = $ctx.Response
  try {
    $res.Headers.Add('Cache-Control', 'no-store'); $res.StatusCode = 200
    $path = [Uri]::UnescapeDataString($req.Url.AbsolutePath).TrimStart('/'); if (-not $path) { $path = 'index.html' }
    $q = $req.QueryString; $authed = $q['token'] -eq $token
    if ($req.Url.Port -eq $meshPort) {
      # Meshtastic web client: files are stored gzipped; single-page app, so unknown paths get index.html.
      $f = [IO.Path]::GetFullPath((Join-Path $mesh ($path + '.gz')))
      if (-not ($f.StartsWith($mesh + '\', 'OrdinalIgnoreCase') -and (Test-Path $f -PathType Leaf))) { $f = Join-Path $mesh 'index.html.gz'; $path = 'index.html' }
      $res.Headers.Add('Content-Encoding', 'gzip'); $ext = [IO.Path]::GetExtension($path); $t = $types[$ext]; if (-not $t) { $t = 'application/octet-stream' }
      Send-Bytes $res ([IO.File]::ReadAllBytes($f)) $t
    }
    elseif ($path -eq 'mux.json') { Send-Bytes $res $utf8.GetBytes((Get-MuxConfig)) $types['.json'] }
    elseif ($path -eq 'act') {
      if ($authed -and $script:actions -contains $q['name']) { Invoke-MuxAction $q['name'] $q['arg']; Send-Bytes $res $utf8.GetBytes('ok') 'text/plain' }
      else { $res.StatusCode = 403; Send-Bytes $res $utf8.GetBytes('no') 'text/plain' }
    }
    elseif ($path -eq 'store') {
      # Small JSON settings (family info, checklist, test results) kept on the drive in Mux\data.
      $key = $q['key']
      if (-not $authed -or $key -notmatch '^[a-z]{1,16}$') { $res.StatusCode = 403; Send-Bytes $res $utf8.GetBytes('no') 'text/plain' }
      elseif ($req.HttpMethod -eq 'POST') {
        $sr = New-Object IO.StreamReader($req.InputStream, $utf8); $txt = $sr.ReadToEnd()
        if ($txt.Length -lt 1MB) { [IO.File]::WriteAllText((Join-Path $data "$key.json"), $txt, $utf8) }
        Send-Bytes $res $utf8.GetBytes('ok') 'text/plain'
      } else { $f = Join-Path $data "$key.json"; Send-Bytes $res $(if (Test-Path $f) { [IO.File]::ReadAllBytes($f) } else { [byte[]]@() }) $types['.json'] }
    }
    elseif ($path -eq 'safety') {
      # The safety-test result for the running AI model, kept beside the model file so it travels with it (drive <-> PC install).
      $sf = if ($script:rt.file -and $script:aiRoot) { Join-Path $script:aiRoot "AI\models\$($script:rt.file).safety.json" }
      if ($req.HttpMethod -eq 'POST') {
        if ($authed -and $sf) { $sr = New-Object IO.StreamReader($req.InputStream, $utf8); $txt = $sr.ReadToEnd(); if ($txt.Length -lt 1MB) { [IO.File]::WriteAllText($sf, $txt, $utf8) } }
        Send-Bytes $res $utf8.GetBytes('ok') 'text/plain'
      } else { Send-Bytes $res $(if ($sf -and (Test-Path $sf)) { [IO.File]::ReadAllBytes($sf) } else { $utf8.GetBytes('{}') }) $types['.json'] }
    }
    elseif ($path -eq 'packs') { Send-Bytes $res $utf8.GetBytes((Get-PacksJson)) $types['.json'] }
    elseif ($path -eq 'packs/jobs') { Sync-Packs; Send-Bytes $res $utf8.GetBytes((ConvertTo-Json @(Get-JobsJson) -Compress)) $types['.json'] }
    elseif ($path -like 'packs/*') {
      if (-not $authed -or $req.HttpMethod -ne 'POST') { $res.StatusCode = 403; Send-Bytes $res $utf8.GetBytes('no') 'text/plain' }
      else {
        $sr = New-Object IO.StreamReader($req.InputStream, $utf8); $txt = $sr.ReadToEnd(); $out = 'ok'
        switch ($path) {
          'packs/apply'   { $out = Invoke-PackPlan ($txt | ConvertFrom-Json) | ConvertTo-Json -Compress }
          'packs/cancel'  { if (@($script:pk.jobs.ToArray() | Where-Object { $_.state -in 'running', 'checking' })) { $script:pk.cancel = $true } else { foreach ($j in @($script:pk.jobs.ToArray())) { if ($j.state -eq 'queued') { $j.state = 'cancelled' } } } }
          'packs/prepare' { $r = $q['root']; if (Get-SpareDrives | Where-Object { $_.root -eq $r }) { Add-PackJob 'prepare' @{ id = 'drive'; size = 60MB } 'drive' $r $null } else { $res.StatusCode = 400; $out = 'not a usable drive' } }
        }
        Send-Bytes $res $utf8.GetBytes($out) 'text/plain'
      }
    }
    elseif ($path -eq 'docs/list') { Send-Bytes $res $utf8.GetBytes((Get-DocList)) $types['.json'] }
    elseif ($path -eq 'docs/file') {
      $f = Resolve-Doc $q['p']
      if ($f) { $t = $types[[IO.Path]::GetExtension($f).ToLower()]; if (-not $t) { $t = 'application/octet-stream' }; Send-Bytes $res ([IO.File]::ReadAllBytes($f)) $t }
      else { $res.StatusCode = 404; Send-Bytes $res $utf8.GetBytes('not found') 'text/plain' }
    }
    elseif ($path -eq 'kb.md' -and ($kb = Find-First 'AI\webui\kb.md')) { Send-Bytes $res ([IO.File]::ReadAllBytes($kb)) $types['.md'] }
    else {
      $file = [IO.Path]::GetFullPath((Join-Path $web $path))
      if ($file.StartsWith($web + '\', 'OrdinalIgnoreCase') -and (Test-Path $file -PathType Leaf)) { $t = $types[[IO.Path]::GetExtension($file)]; if (-not $t) { $t = 'application/octet-stream' }; Send-Bytes $res ([IO.File]::ReadAllBytes($file)) $t }
      else { $res.StatusCode = 404; Send-Bytes $res $utf8.GetBytes('not found') 'text/plain' }
    }
  } catch {} finally { $res.Close() }
}
