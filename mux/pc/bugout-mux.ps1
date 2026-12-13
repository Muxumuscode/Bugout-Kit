# Bugout Mux for Windows: one window for everything on the Bugout Disk.
# Starts the offline library and the most accurate AI this PC can run, then opens the Mux screen.
# Everything stays on this computer (127.0.0.1 / localhost only). Close this window to stop.
param([string]$Force, [switch]$NoAI)
$ErrorActionPreference = 'SilentlyContinue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path      # <drive>\Mux
$root = Split-Path -Parent $here                              # <drive>\
$web  = Join-Path $here 'web'
$ai   = Join-Path $root 'AI'
$port = 8090; $llamaPort = 8080; $kiwixPort = 8081
$host.UI.RawUI.WindowTitle = 'Bugout Mux - keep this window open'

function Test-Port($p) { try { $c = New-Object Net.Sockets.TcpClient; $c.Connect('127.0.0.1', $p); $c.Close(); $true } catch { $false } }

# --- settings (title, emergency number) ---
$cfg = @{ title = 'Bugout Disk'; emergency = '911' }
$cf = Join-Path $here 'mux.config.json'
if (Test-Path $cf) { (Get-Content $cf -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $cfg[$_.Name] = $_.Value } }
$token = [guid]::NewGuid().ToString('N')

Write-Host ''
Write-Host '  ============================================================' -ForegroundColor DarkYellow
Write-Host '   BUGOUT MUX' -ForegroundColor Yellow
Write-Host '  ============================================================' -ForegroundColor DarkYellow

# --- 1. offline library ---
$kiwix = $null
$zims = Get-ChildItem (Join-Path $root 'Knowledge\*.zim') | ForEach-Object { $_.FullName }
if (Test-Port $kiwixPort) { Write-Host '   Library : already running' }
elseif ($zims) {
  $kiwix = Start-Process (Join-Path $ai 'kiwix-tools-win\kiwix-serve.exe') -ArgumentList (@('--address=127.0.0.1', "--port=$kiwixPort") + ($zims | ForEach-Object { "`"$_`"" })) -WindowStyle Hidden -PassThru
  Write-Host ("   Library : {0} books" -f $zims.Count)
} else { Write-Host '   Library : none found in Knowledge\' }

# --- 2. AI: let the drive's picker choose the most accurate model that fits ---
$llama = $null; $rt = $null
if (-not $NoAI -and (Test-Path (Join-Path $ai 'llamafile.exe'))) {
  if (Test-Port $llamaPort) { Write-Host '   AI      : already running' }
  else {
    & (Join-Path $ai 'pick.ps1') -Force $Force -PickOnly
    $rt = Get-Content (Join-Path $ai 'webui\runtime.json') -Raw | ConvertFrom-Json
    if ($rt.file) {
      $llama = Start-Process (Join-Path $ai 'llamafile.exe') -WorkingDirectory $ai -WindowStyle Hidden -PassThru `
        -ArgumentList @('-m', "models\$($rt.file)", '--server', '--host', '127.0.0.1', '--port', "$llamaPort", '-c', "$($rt.ctx)")
    }
  }
}
if (-not $rt) { $rt = Get-Content (Join-Path $ai 'webui\runtime.json') -Raw | ConvertFrom-Json }

# If this window is closed, stop the servers we started.
$kids = @($kiwix, $llama) | Where-Object { $_ } | ForEach-Object { $_.Id }
if ($kids) { Start-Process powershell -WindowStyle Hidden -ArgumentList "-NoProfile -Command `"Wait-Process -Id $PID; Stop-Process -Id $($kids -join ',') -Force`"" }

# --- 3. what the buttons can do on this PC ---
$find = { param($pat) Get-ChildItem (Join-Path $root $pat) | Select-Object -First 1 -ExpandProperty FullName }
$guide = & $find '*Guide.pdf'; $cheat = & $find '*Cheat Sheet.pdf'
$keepass = Get-ChildItem (Join-Path $root 'Tools\Windows\KeePassXC') -Recurse -Filter 'KeePassXC.exe' | Select-Object -First 1 -ExpandProperty FullName
$vaultDb = Get-ChildItem (Join-Path $root 'Vault') -Filter *.kdbx | Select-Object -First 1 -ExpandProperty FullName
$maps = Get-ChildItem (Join-Path $root 'Maps') -File | Where-Object Name -notmatch 'READ ME' | Select-Object -First 1
$phone = Join-Path $root 'Tools\Android\Prepare my phone.cmd'
$actions = @('files', 'boot', 'vault', 'fixpc')
if ($guide) { $actions += 'guide' }; if ($cheat) { $actions += 'cheatsheet' }; if ($maps) { $actions += 'maps' }; if (Test-Path $phone) { $actions += 'phone' }

function Invoke-MuxAction($name) {
  switch ($name) {
    'guide'      { Start-Process $guide }
    'cheatsheet' { Start-Process $cheat }
    'files'      { Start-Process explorer.exe $root }
    'maps'       { Start-Process explorer.exe (Join-Path $root 'Maps') }
    'vault'      { if ($keepass -and $vaultDb) { Start-Process $keepass "`"$vaultDb`"" } elseif ($keepass) { Start-Process $keepass } else { Start-Process explorer.exe (Join-Path $root 'Vault') } }
    'phone'      { Start-Process $phone -WorkingDirectory (Split-Path $phone) }
    'fixpc'      { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $here 'fix-this-pc.ps1')`"" }
  }
}

function Get-MuxConfig {
  $up = Test-Port $llamaPort
  $ready = $false; if ($up) { try { $ready = (Invoke-RestMethod "http://127.0.0.1:$llamaPort/health" -TimeoutSec 2).status -eq 'ok' } catch {} }
  [ordered]@{ platform = 'pc'; title = $cfg.title; emergency = $cfg.emergency; drive = $true; token = $token
    llama = $(if ($ready) { "http://127.0.0.1:$llamaPort" } else { $null }); llamaLoading = ($up -and -not $ready) -or ($llama -and -not $llama.HasExited -and -not $ready)
    kiwix = $(if (Test-Port $kiwixPort) { "http://127.0.0.1:$kiwixPort" } else { $null })
    model = $rt.model; speed = $rt.speed; ctx = $rt.ctx; excerpts = $rt.excerpts; actions = $actions } | ConvertTo-Json -Compress
}

# --- 4. serve the Mux screen ---
$types = @{ '.html' = 'text/html; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.md' = 'text/plain; charset=utf-8'; '.js' = 'text/javascript'; '.css' = 'text/css'; '.png' = 'image/png'; '.svg' = 'image/svg+xml' }
$listener = New-Object Net.HttpListener
while ($true) { $listener.Prefixes.Clear(); $listener.Prefixes.Add("http://localhost:$port/"); try { $listener.Start(); break } catch { $port++; if ($port -gt 8099) { Write-Host 'No free port.' -ForegroundColor Red; exit 1 } } }
$url = "http://localhost:$port/"
Write-Host ("   AI      : {0}" -f $(if ($rt.model) { "$($rt.model) - $($rt.speed)" } else { 'off' }))
Write-Host ("   Screen  : {0}" -f $url)
Write-Host '   Keep this window open while you use Bugout Mux. Close it to stop.' -ForegroundColor Gray
Write-Host '  ============================================================' -ForegroundColor DarkYellow
$edge = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe').'(default)'
if ($edge) { Start-Process $edge "--app=$url --window-size=1100,860" } else { Start-Process $url }

while ($listener.IsListening) {
  $ctx = $listener.GetContext(); $req = $ctx.Request; $res = $ctx.Response
  try {
    $path = [Uri]::UnescapeDataString($req.Url.AbsolutePath).TrimStart('/'); if (-not $path) { $path = 'index.html' }
    $body = $null; $type = 'text/plain; charset=utf-8'; $res.StatusCode = 200
    if ($path -eq 'mux.json') { $body = [Text.Encoding]::UTF8.GetBytes((Get-MuxConfig)); $type = $types['.json'] }
    elseif ($path -eq 'act') {
      if ($req.QueryString['token'] -eq $token -and $actions -contains $req.QueryString['name']) { Invoke-MuxAction $req.QueryString['name']; $body = [Text.Encoding]::UTF8.GetBytes('ok') }
      else { $res.StatusCode = 403; $body = [Text.Encoding]::UTF8.GetBytes('no') }
    }
    elseif ($path -eq 'kb.md' -and (Test-Path (Join-Path $ai 'webui\kb.md'))) { $body = [IO.File]::ReadAllBytes((Join-Path $ai 'webui\kb.md')); $type = $types['.md'] }
    else {
      $file = [IO.Path]::GetFullPath((Join-Path $web $path))
      if ($file.StartsWith($web, 'OrdinalIgnoreCase') -and (Test-Path $file -PathType Leaf)) { $body = [IO.File]::ReadAllBytes($file); $t = $types[[IO.Path]::GetExtension($file)]; if ($t) { $type = $t } }
      else { $res.StatusCode = 404; $body = [Text.Encoding]::UTF8.GetBytes('not found') }
    }
    $res.ContentType = $type; $res.Headers.Add('Cache-Control', 'no-store'); $res.ContentLength64 = $body.Length; $res.OutputStream.Write($body, 0, $body.Length)
  } catch {} finally { $res.Close() }
}
