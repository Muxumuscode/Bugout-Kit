# Bugout Mux for Windows: one window for everything on the Bugout Disk.
# Runs from the drive, or from a copy installed on this PC (Install on this PC.cmd: Companion or Pocket).
# It uses everything it can find: the installed copy AND a plugged-in Bugout Disk, picking the most
# accurate AI and the newest copy of each book. Plug the drive in or out while it runs: it notices.
# Everything stays on this computer (localhost only) unless you turn on "Share with nearby devices".
# Close this window to stop.
param([string]$Force, [switch]$NoAI)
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
if (-not $script:drive -and -not $installed) { $script:drive = $self }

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
  $now = Find-Drive; if (-not $now -and -not $installed) { $now = $self }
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
  Update-Drive
  $up = Test-Port $llamaPort
  $ready = $false
  if ($up) {
    if ($script:aiReady) { $ready = $true }   # once ready, it stays ready until we stop it
    else { try { $w = [Net.WebRequest]::Create("http://127.0.0.1:$llamaPort/health"); $w.Timeout = 1500; $r = $w.GetResponse(); $ready = $r.StatusCode -eq 200; $r.Close() } catch {} }
  }
  $script:aiReady = $ready
  $starting = $script:llama -and -not $script:llama.HasExited -and -not $ready
  $rt = $script:rt
  [ordered]@{ platform = 'pc'; title = $cfg.title; emergency = $cfg.emergency; country = $cfg.country; lang = $cfg.lang; drive = [bool]$script:drive; installed = $installed; token = $token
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
$listener = New-Object Net.HttpListener
while ($true) { $listener.Prefixes.Clear(); $listener.Prefixes.Add("http://localhost:$port/"); try { $listener.Start(); break } catch { $port++; if ($port -gt 8089 + 9) { Write-Host 'No free port.' -ForegroundColor Red; exit 1 } } }
if ($script:actions -contains 'mesh') { try { $listener.Stop(); $listener.Prefixes.Add("http://localhost:$meshPort/"); $listener.Start() } catch { $listener = New-Object Net.HttpListener; $listener.Prefixes.Add("http://localhost:$port/"); $listener.Start(); $script:actions = $script:actions | Where-Object { $_ -ne 'mesh' } } }
$url = "http://localhost:$port/"
Write-Host ("   Screen  : {0}" -f $url)
if ($script:actions -contains 'mesh') { Write-Host ("   Mesh    : http://localhost:{0}/  (plug a Meshtastic radio in by USB, or pair by Bluetooth)" -f $meshPort) }
Write-Host '   Keep this window open while you use Bugout Mux. Close it to stop.' -ForegroundColor Gray
Write-Host '  ============================================================' -ForegroundColor DarkYellow
Open-AppWindow $url '1100,860'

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
