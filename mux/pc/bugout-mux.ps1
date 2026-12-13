# Bugout Mux for Windows: one window for everything on the Bugout Disk.
# Starts the offline library and the most accurate AI this PC can run, then opens the Mux screen.
# Everything stays on this computer (localhost only) unless you turn on "Share with nearby devices".
# Close this window to stop.
param([string]$Force, [switch]$NoAI)
$ErrorActionPreference = 'SilentlyContinue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path      # <drive>\Mux
$root = Split-Path -Parent $here                              # <drive>\
$web  = Join-Path $here 'web'
$mesh = Join-Path $here 'mesh'                                # Meshtastic web client (offline copy)
$data = Join-Path $here 'data'                                # family info, checklist, test results
$ai   = Join-Path $root 'AI'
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

Write-Host ''
Write-Host '  ============================================================' -ForegroundColor DarkYellow
Write-Host '   BUGOUT MUX' -ForegroundColor Yellow
Write-Host '  ============================================================' -ForegroundColor DarkYellow

# --- 1. offline library ---
$kiwix = $null
$zims = Get-ChildItem (Join-Path $root 'Knowledge\*.zim') | ForEach-Object { $_.FullName }
$kiwixExe = Join-Path $ai 'kiwix-tools-win\kiwix-serve.exe'
if (Test-Port $kiwixPort) { Write-Host '   Library : already running' }
elseif ($zims) {
  $kiwix = Start-Process $kiwixExe -ArgumentList (@('--address=127.0.0.1', "--port=$kiwixPort") + ($zims | ForEach-Object { "`"$_`"" })) -WindowStyle Hidden -PassThru
  Write-Host ("   Library : {0} books" -f $zims.Count)
} else { Write-Host '   Library : none found in Knowledge\' }

# --- 2. AI: let the drive's picker choose the most accurate model that fits ---
$script:llama = $null; $rt = $null; $script:lowpower = $false
function Start-AI {
  if (-not $rt.file) { return }
  $script:llama = Start-Process (Join-Path $ai 'llamafile.exe') -WorkingDirectory $ai -WindowStyle Hidden -PassThru `
    -ArgumentList @('-m', "models\$($rt.file)", '--server', '--host', '127.0.0.1', '--port', "$llamaPort", '-c', "$($rt.ctx)")
}
function Stop-AI {
  if ($script:llama -and -not $script:llama.HasExited) { Stop-Process -Id $script:llama.Id -Force }
  Get-NetTCPConnection -LocalPort $llamaPort -State Listen | ForEach-Object { Stop-Process -Id $_.OwningProcess -Force }
  $script:llama = $null; $script:aiReady = $false
}
if (-not $NoAI -and (Test-Path (Join-Path $ai 'llamafile.exe'))) {
  if (Test-Port $llamaPort) { Write-Host '   AI      : already running' }
  else {
    & (Join-Path $ai 'pick.ps1') -Force $Force -PickOnly
    $rt = Get-Content (Join-Path $ai 'webui\runtime.json') -Raw | ConvertFrom-Json
    Start-AI
  }
}
if (-not $rt) { $rt = Get-Content (Join-Path $ai 'webui\runtime.json') -Raw | ConvertFrom-Json }

# --- 3. what the buttons can do on this PC ---
$find = { param($pat) Get-ChildItem (Join-Path $root $pat) | Select-Object -First 1 -ExpandProperty FullName }
$guide = & $find '*Guide.pdf'; $cheat = & $find '*Cheat Sheet.pdf'
$keepass = Get-ChildItem (Join-Path $root 'Tools\Windows\KeePassXC') -Recurse -Filter 'KeePassXC.exe' | Select-Object -First 1 -ExpandProperty FullName
$vaultDb = Get-ChildItem (Join-Path $root 'Vault') -Filter *.kdbx | Select-Object -First 1 -ExpandProperty FullName
$maps = Get-ChildItem (Join-Path $root 'Maps') -File | Where-Object Name -notmatch 'READ ME' | Select-Object -First 1
$phone = Join-Path $root 'Tools\Android\Prepare my phone.cmd'
$docDirs = @('Documents', 'Knowledge\Books') | ForEach-Object { Join-Path $root $_ } | Where-Object { Test-Path $_ }
$edge = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe').'(default)'
$actions = @('files', 'boot', 'vault', 'fixpc', 'share', 'openfile')
if ($guide) { $actions += 'guide' }; if ($cheat) { $actions += 'cheatsheet' }; if ($maps) { $actions += 'maps' }; if (Test-Path $phone) { $actions += 'phone' }
if (Test-Path (Join-Path $mesh 'index.html.gz')) { $actions += 'mesh' }
if (Test-Path (Join-Path $here 'verify-drive.ps1')) { $actions += 'verify' }
if ($rt.file) { $actions += 'lowpower' }

function Open-AppWindow($u, $size) { if ($edge) { Start-Process $edge "--app=$u --window-size=$size" } else { Start-Process $u } }

# A document path from the page must stay inside Documents\ or Knowledge\Books\.
function Resolve-Doc($rel) {
  if (-not $rel) { return $null }
  $full = [IO.Path]::GetFullPath((Join-Path $root $rel))
  foreach ($d in $docDirs) { if ($full.StartsWith($d + '\', 'OrdinalIgnoreCase') -and (Test-Path $full -PathType Leaf)) { return $full } }
  $null
}
function Get-DocList {
  $out = foreach ($d in $docDirs) {
    Get-ChildItem $d -Recurse -File -Include *.pdf, *.txt, *.md, *.html, *.htm |
      ForEach-Object { [ordered]@{ name = $_.Name; path = $_.FullName.Substring($root.TrimEnd('\').Length + 1); size = $_.Length } }
  }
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
  $kw = $null
  if ($zims) { $kw = Start-Process $kiwixExe -ArgumentList (@('--address=0.0.0.0', "--port=$shareKiwixPort") + ($zims | ForEach-Object { "`"$_`"" })) -WindowStyle Hidden -PassThru }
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
    'guide'      { Start-Process $guide }
    'cheatsheet' { Start-Process $cheat }
    'files'      { Start-Process explorer.exe $root }
    'maps'       { Start-Process explorer.exe (Join-Path $root 'Maps') }
    'vault'      { if ($keepass -and $vaultDb) { Start-Process $keepass "`"$vaultDb`"" } elseif ($keepass) { Start-Process $keepass } else { Start-Process explorer.exe (Join-Path $root 'Vault') } }
    'phone'      { Start-Process $phone -WorkingDirectory (Split-Path $phone) }
    'fixpc'      { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $here 'fix-this-pc.ps1')`"" }
    'verify'     { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $here 'verify-drive.ps1')`"" }
    'mesh'       { Open-AppWindow "http://localhost:$meshPort/" '1200,860' }
    'openfile'   { $f = Resolve-Doc $arg; if ($f) { Start-Process $f } }
    'lowpower'   { if ($arg -eq '1') { Stop-AI; $script:lowpower = $true; Write-Host '   AI      : off (low power)' } else { $script:lowpower = $false; if (-not (Test-Port $llamaPort)) { Start-AI }; Write-Host '   AI      : starting again' } }
    'share'      { if ($arg -eq '1') { Start-Share } else { Stop-Share } }
  }
}

$script:aiReady = $false
function Get-MuxConfig {
  $up = Test-Port $llamaPort
  $ready = $false
  if ($up) {
    if ($script:aiReady) { $ready = $true }   # once ready, it stays ready until we stop it
    else { try { $w = [Net.WebRequest]::Create("http://127.0.0.1:$llamaPort/health"); $w.Timeout = 1500; $r = $w.GetResponse(); $ready = $r.StatusCode -eq 200; $r.Close() } catch {} }
  }
  $script:aiReady = $ready
  $starting = $script:llama -and -not $script:llama.HasExited -and -not $ready
  [ordered]@{ platform = 'pc'; title = $cfg.title; emergency = $cfg.emergency; country = $cfg.country; lang = $cfg.lang; drive = $true; token = $token
    llama = $(if ($ready) { "http://127.0.0.1:$llamaPort" } else { $null }); llamaLoading = [bool](($up -and -not $ready) -or $starting); lowpower = $script:lowpower
    kiwix = $(if (Test-Port $kiwixPort) { "http://127.0.0.1:$kiwixPort" } else { $null }); docs = [bool]$docDirs
    share = @{ on = [bool]$script:share; url = $(if ($script:share) { $script:share.url } else { $null }) }
    model = $rt.model; speed = $rt.speed; ctx = $rt.ctx; excerpts = $rt.excerpts; actions = $actions } | ConvertTo-Json -Compress
}

# If this window is closed, stop the servers we started.
$kids = @($kiwix, $script:llama) | Where-Object { $_ } | ForEach-Object { $_.Id }
$watch = "Wait-Process -Id $PID; " + $(if ($kids) { "Stop-Process -Id $($kids -join ',') -Force; " } else { '' }) +
  "Get-NetTCPConnection -LocalPort $llamaPort,$shareKiwixPort -State Listen -EA 0 | % { Stop-Process -Id `$_.OwningProcess -Force -EA 0 }"
Start-Process powershell -WindowStyle Hidden -ArgumentList "-NoProfile -Command `"$watch`""

# --- 4. serve the Mux screen (and the mesh radio client on its own port) ---
$types = @{ '.html' = 'text/html; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.md' = 'text/plain; charset=utf-8'; '.js' = 'text/javascript'; '.mjs' = 'text/javascript'; '.css' = 'text/css'
  '.png' = 'image/png'; '.svg' = 'image/svg+xml'; '.ico' = 'image/x-icon'; '.webmanifest' = 'application/manifest+json'; '.wasm' = 'application/wasm'; '.pdf' = 'application/pdf'; '.txt' = 'text/plain; charset=utf-8'; '.htm' = 'text/html; charset=utf-8'; '.woff2' = 'font/woff2'; '.json.gz' = 'application/json' }
$listener = New-Object Net.HttpListener
while ($true) { $listener.Prefixes.Clear(); $listener.Prefixes.Add("http://localhost:$port/"); try { $listener.Start(); break } catch { $port++; if ($port -gt 8089 + 9) { Write-Host 'No free port.' -ForegroundColor Red; exit 1 } } }
if ($actions -contains 'mesh') { try { $listener.Stop(); $listener.Prefixes.Add("http://localhost:$meshPort/"); $listener.Start() } catch { $listener = New-Object Net.HttpListener; $listener.Prefixes.Add("http://localhost:$port/"); $listener.Start(); $actions = $actions | Where-Object { $_ -ne 'mesh' } } }
$url = "http://localhost:$port/"
Write-Host ("   AI      : {0}" -f $(if ($rt.model) { "$($rt.model) - $($rt.speed)" } else { 'off' }))
Write-Host ("   Screen  : {0}" -f $url)
if ($actions -contains 'mesh') { Write-Host ("   Mesh    : http://localhost:{0}/  (plug a Meshtastic radio in by USB, or pair by Bluetooth)" -f $meshPort) }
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
      if ($authed -and $actions -contains $q['name']) { Invoke-MuxAction $q['name'] $q['arg']; Send-Bytes $res $utf8.GetBytes('ok') 'text/plain' }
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
    elseif ($path -eq 'docs/list') { Send-Bytes $res $utf8.GetBytes((Get-DocList)) $types['.json'] }
    elseif ($path -eq 'docs/file') {
      $f = Resolve-Doc $q['p']
      if ($f) { $t = $types[[IO.Path]::GetExtension($f).ToLower()]; if (-not $t) { $t = 'application/octet-stream' }; Send-Bytes $res ([IO.File]::ReadAllBytes($f)) $t }
      else { $res.StatusCode = 404; Send-Bytes $res $utf8.GetBytes('not found') 'text/plain' }
    }
    elseif ($path -eq 'kb.md' -and (Test-Path (Join-Path $ai 'webui\kb.md'))) { Send-Bytes $res ([IO.File]::ReadAllBytes((Join-Path $ai 'webui\kb.md'))) $types['.md'] }
    else {
      $file = [IO.Path]::GetFullPath((Join-Path $web $path))
      if ($file.StartsWith($web + '\', 'OrdinalIgnoreCase') -and (Test-Path $file -PathType Leaf)) { $t = $types[[IO.Path]::GetExtension($file)]; if (-not $t) { $t = 'application/octet-stream' }; Send-Bytes $res ([IO.File]::ReadAllBytes($file)) $t }
      else { $res.StatusCode = 404; Send-Bytes $res $utf8.GetBytes('not found') 'text/plain' }
    }
  } catch {} finally { $res.Close() }
}
