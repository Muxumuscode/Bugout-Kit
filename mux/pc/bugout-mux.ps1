# Bugout Kit for Windows: one window for everything on the Bugout Disk.
# Runs from the drive, or from a copy installed on this PC (Install on this PC.cmd: Companion, Pocket or Full copy).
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
# MeshCore Open web client (offline copy, plain files): MeshCore radios, the other LoRa mesh network
$meshcore = Join-Path $here 'meshcore'
$data = Join-Path $here 'data'                                # family info, checklist, test results
$installed = Test-Path (Join-Path $here 'install.json')       # running from a PC install, not the drive
$port = 8090; $llamaPort = 8080; $kiwixPort = 8081; $meshPort = 8092; $meshcorePort = 8093; $shareKiwixPort = 8082; $sharePort = 8085
$host.UI.RawUI.WindowTitle = 'Bugout Kit - keep this window open'
$appVersion = '2027.1.4'   # Updates compares this with other copies (PC, drive) and the newest release

# Short timeout: while the AI loads its model it stops accepting connections, and a plain Connect() would block the screen for ~20 s.
function Test-Port($p) { $c = New-Object Net.Sockets.TcpClient; try { $ok = $c.BeginConnect('127.0.0.1', $p, $null, $null).AsyncWaitHandle.WaitOne(400) -and $c.Connected; $ok } catch { $false } finally { $c.Close() } }

function Open-AppWindow($u, $size) { if ($edge) { Start-Process $edge "--app=$u --window-size=$size" } else { Start-Process $u } }
# Already open? Show that one: a second copy would sit on another port with its own AI and library.
# Not on a restart (-NoWindow): there the page is waiting for this copy.
. (Join-Path $here 'app-start.ps1')
if (-not $NoWindow) {
  $openUrl = Find-OpenCopy $port
  if ($openUrl) {
    Write-Host "`n   Bugout Kit is already open: showing it.`n   Bugout Kit ya esta abierto: se muestra.`n" -ForegroundColor Yellow
    $edge = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe').'(default)'
    Open-AppWindow $openUrl '1100,860'; Start-Sleep 3; exit 0
  }
}

# --- settings (title, emergency number, country, language) ---
$cfg = @{ title = 'Bugout Disk'; emergency = '911' }
$cf = Join-Path $here 'mux.config.json'
if (Test-Path $cf) { (Get-Content $cf -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $cfg[$_.Name] = $_.Value } }
$token = [guid]::NewGuid().ToString('N')
New-Item -ItemType Directory -Force $data | Out-Null
$pidFile = Join-Path $data 'servers.pid'

# --- where things are: this copy, the PC install, and a plugged-in Bugout Disk ---
$localInstall = Join-Path $env:LOCALAPPDATA 'BugoutMux'
function Update-InstallName {
  # The app was called Bugout Mux before 2026.12.16. An update copies only the app, so this renames the
  # Start menu and desktop shortcuts that point at this install, and refreshes its Settings > Apps entry.
  try {
    $ws = New-Object -ComObject WScript.Shell
    foreach ($dir in [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs')) {
      $old = Join-Path $dir 'Bugout Mux.lnk'; $new = Join-Path $dir 'Bugout Kit.lnk'
      if (-not (Test-Path -LiteralPath $old)) { continue }
      $l = $ws.CreateShortcut($old)
      if ($l.Arguments -notlike "*`"$self\Mux\*") { continue }
      if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $old -Force } else { $l.Description = 'Bugout Kit: emergency cards, offline AI and library'; $l.Save(); Rename-Item -LiteralPath $old 'Bugout Kit.lnk' }
    }
    $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\BugoutMux'
    $e = Get-ItemProperty $k -ErrorAction SilentlyContinue
    if ($e -and $e.InstallLocation -eq $self) { Set-ItemProperty $k DisplayName 'Bugout Kit'; Set-ItemProperty $k DisplayVersion $appVersion }
  } catch {}
}
if ($installed) { Update-InstallName }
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
Write-Host '   BUGOUT KIT' -ForegroundColor Yellow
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
# The AI engine keeps copies of earlier questions, up to 8 GB, about 300 MB each: a 16 GB PC was full after some 10 to 20 questions.
# None are kept now, only a few marks inside the current one, so the knowledge base is not read again. (Variables: an older engine just ignores them.)
$env:LLAMA_ARG_CACHE_RAM = '0'; $env:LLAMA_ARG_CTX_CHECKPOINTS = '4'
function Start-AI {
  if ($NoAI -or $script:lowpower) { return }
  $b = Select-AI; if (-not $b) { return }
  $script:rt = $b.rt; $script:aiRoot = $b.root; $ai = Join-Path $b.root 'AI'
  $extra = @(if (-not $script:plainAi) { $script:rt.extra | Where-Object { $_ } }); $script:aiExtra = $extra.Count -gt 0   # extra speed settings, when this PC can use them (see pick.ps1)
  $script:llama = Start-Process (Join-Path $ai 'llamafile.exe') -WorkingDirectory $ai -WindowStyle Hidden -PassThru `
    -ArgumentList (@('-m', "models\$($script:rt.file)", '--server', '--host', '127.0.0.1', '--port', "$llamaPort", '-c', "$($script:rt.ctx)", '-np', '1') + $extra)   # one slot: questions queue instead of splitting the memory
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
# The vault: the Bugout Disk's copy first (it travels), then the one on this PC.
function Get-VaultDb {
  $dirs = @(if ($script:drive) { "$($script:drive)\Vault" }) + @(foreach ($r in Get-Roots) { Join-Path $r 'Vault' })
  foreach ($v in $dirs | Select-Object -Unique) { $f = Get-ChildItem $v -Filter *.kdbx -File -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName; if ($f) { return $f } }
  $null
}
# Create a new vault in its own window: the master password is typed into KeePassXC's command-line tool there,
# so it never passes through Bugout Kit. Never overwrites a vault that exists.
function New-Vault {
  if (-not $script:keepass) { return 'no keepassxc' }
  $db = Get-VaultDb; if ($db) { Start-Process $script:keepass "`"$db`""; return 'exists' }
  $dir = if ($script:drive) { "$($script:drive)\Vault" } else { Join-Path $self 'Vault' }
  New-Item -ItemType Directory -Force $dir | Out-Null
  $vn = (("$($cfg.title)" -replace "'s Bugout Disk$", '' -replace '[^\w\-]', '') + '-Vault').TrimStart('-')   # same name the drive's Vault note uses
  if ($vn -eq 'Vault' -or $vn -eq 'BugoutDisk-Vault' -or -not $cfg.title) { $vn = 'Bugout-Vault' }
  $target = Join-Path $dir "$vn.kdbx"; $cli = Join-Path (Split-Path $script:keepass) 'keepassxc-cli.exe'
  $es = $cfg.lang -eq 'es'
  $t = if ($es) { @('Crear su boveda Bugout', 'Elija una contrasena maestra: una frase larga que recuerde (por ejemplo cuatro palabras al azar).', 'Escribala dos veces abajo. No se ve nada mientras escribe: es normal.', 'Escribala tambien en un papel y guardelo en casa: si la pierde, la boveda NO se puede abrir.', 'Boveda creada. KeePassXC se abre ahora: abrala con la misma contrasena y agregue sus datos.', 'No se creo. Cierre esta ventana e intente otra vez.', 'Presione Enter para cerrar', 'Contrasena maestra', 'Otra vez', 'No coinciden. Intente otra vez.', 'Muy corta: use al menos 8 caracteres (mejor una frase).') }
       else { @('Create your Bugout vault', 'Choose a master password: a long phrase you will remember (for example four random words).', 'Type it twice below. Nothing shows while you type: that is normal.', 'Also write it on paper and keep it at home: if it is lost, the vault can NOT be opened.', 'Vault created. KeePassXC opens now: unlock it with the same password and add your things.', 'Not created. Close this window and try again.', 'Press Enter to close', 'Master password', 'Again', 'They do not match. Try again.', 'Too short: use at least 8 characters (a phrase is best).') }
  $ps = @"
`$Host.UI.RawUI.WindowTitle = '$($t[0])'
Write-Host ''; Write-Host '  $($t[0])' -ForegroundColor Yellow; Write-Host ''
Write-Host '  $($t[1])'; Write-Host '  $($t[2])'; Write-Host '  $($t[3])' -ForegroundColor Yellow; Write-Host ''
`$B = { param(`$x) [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR(`$x)) }
while (`$true) {
  `$a = & `$B (Read-Host '  $($t[7])' -AsSecureString); `$b = & `$B (Read-Host '  $($t[8])' -AsSecureString)
  if (`$a -cne `$b) { Write-Host '  $($t[9])' -ForegroundColor Red; continue }
  if (`$a.Length -lt 8) { Write-Host '  $($t[10])' -ForegroundColor Red; continue }
  break
}
"`$a``n`$a``n" | & '$cli' db-create --set-password '$target' 2>&1 | Out-Null
`$a = `$null; `$b = `$null
if ((Test-Path -LiteralPath '$target') -and (Get-Item -LiteralPath '$target').Length -gt 0) { Write-Host ''; Write-Host '  $($t[4])' -ForegroundColor Green; Start-Process '$($script:keepass)' '"$target"'; Start-Sleep 5 }
else { Write-Host ''; Write-Host '  $($t[5])' -ForegroundColor Red; Read-Host '  $($t[6])' }
"@
  $f = Join-Path $data 'make-vault.ps1'; [IO.File]::WriteAllText($f, $ps, (New-Object Text.UTF8Encoding($true)))
  Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$f`""
  'started'
}
$edge = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe').'(default)'
function Update-Actions {
  $d = $script:drive
  $script:guide = Find-First '*Guide.pdf'; $script:cheat = Find-First '*Cheat Sheet.pdf'
  $script:keepass = $null; foreach ($r in Get-Roots) { $k = Get-ChildItem "$r\Tools\Windows\KeePassXC" -Recurse -Filter 'KeePassXC.exe' -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName; if ($k) { $script:keepass = $k; break } }
  $script:vaultDb = Get-VaultDb
  $script:maps = Find-First 'Maps\*.mwm'   # only real offline map files count
  $script:mapview = Find-First 'Maps\*.pmtiles'
  $script:phone = if ($d) { "$d\Tools\Android\Prepare my phone.cmd" }
  $script:docDirs = @(foreach ($r in Get-Roots) { foreach ($s in 'Documents', 'Knowledge\Books') { $p = Join-Path $r $s; if (Test-Path $p) { $p } } })
  $a = @('boot', 'fixpc', 'share', 'openfile', 'opendocs', 'ocrdocs')
  if ($d) { $a += 'files' }
  if ($script:keepass -or $script:vaultDb) { $a += 'vault' }; if ($script:keepass) { $a += 'vaultcreate' }
  if ($script:guide) { $a += 'guide' }; if ($script:cheat) { $a += 'cheatsheet' }; if ($script:maps) { $a += 'maps' }; if ($script:mapview) { $a += 'mapview' }
  if ($script:phone -and (Test-Path $script:phone)) { $a += 'phone' }
  if ($d -and -not $selfIsDrive) { $a += 'eject' }
  if (Test-Path (Join-Path $mesh 'index.html.gz')) { $a += 'mesh' }
  if (Test-Path (Join-Path $meshcore 'index.html')) { $a += 'meshcore' }
  if ($d -and (Test-Path "$d\Mux\verify-drive.ps1")) { $a += 'verify' }
  if ($script:rt -or $script:lowpower) { $a += 'lowpower' }
  $script:actions = $a
}
Update-Actions

# A document path from the page must stay inside a Documents\ or Knowledge\Books\ folder we listed.
function Resolve-Doc($rel) {
  if (-not $rel) { return $null }
  foreach ($r in Get-Roots) {
    $full = [IO.Path]::GetFullPath((Join-Path $r $rel))
    foreach ($d in $script:docDirs) { if ($full.StartsWith($d + '\', 'OrdinalIgnoreCase') -and (Test-Path -LiteralPath $full -PathType Leaf)) { return $full } }
  }
  $null
}
function Get-DocList {
  $seen = @{}
  $out = foreach ($r in Get-Roots) { foreach ($s in 'Documents', 'Knowledge\Books') {
    $d = Join-Path $r $s; if (-not (Test-Path $d)) { continue }
    Get-ChildItem $d -Recurse -File -Include *.pdf, *.epub, *.txt, *.md, *.html, *.htm | ForEach-Object {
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
# --- Nearby chat: short text messages for everyone on this PC's Wi-Fi while sharing is on ---
# Kept in memory and in data\chat.json (last 300). Bodies arrive as ASCII-only JSON (the page escapes the rest),
# so the share server can read exactly Content-Length characters.
$chatCode = @'
function Invoke-Chat($store, $method, $since, $bodyText, $who) {
  if ($method -eq 'POST') {
    try { $m = $bodyText | ConvertFrom-Json } catch { return '{"ok":false}' }
    $text = ("$($m.text)" -replace "`r", '').Trim(); if (-not $text) { return '{"ok":false}' }
    if ($text.Length -gt 500) { $text = $text.Substring(0, 500) }
    $name = ("$($m.name)" -replace "[`r`n`t]", ' ').Trim(); if (-not $name) { $name = '?' }; if ($name.Length -gt 24) { $name = $name.Substring(0, 24) }
    [Threading.Monitor]::Enter($store)
    try {
      $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
      if ($store.last.ContainsKey($who) -and $now - $store.last[$who] -lt 800) { return '{"ok":false,"slow":true}' }
      $store.last[$who] = $now
      [void]$store.msgs.Add([ordered]@{ id = $store.next; name = $name; text = $text; t = $now }); $store.next++
      while ($store.msgs.Count -gt 300) { $store.msgs.RemoveAt(0) }
      try { [IO.File]::WriteAllText($store.file, (ConvertTo-Json @($store.msgs) -Compress), [Text.Encoding]::UTF8) } catch {}
    } finally { [Threading.Monitor]::Exit($store) }
    return '{"ok":true}'
  }
  $n = 0; [void][int]::TryParse("$since", [ref]$n)
  [Threading.Monitor]::Enter($store); try { $list = @($store.msgs | Where-Object { $_.id -gt $n }); $nx = $store.next } finally { [Threading.Monitor]::Exit($store) }
  '{"msgs":' + $(if ($list.Count) { ConvertTo-Json @($list) -Compress } else { '[]' }) + ',"next":' + $nx + '}'
}
'@
. ([ScriptBlock]::Create($chatCode))
$script:chat = @{ msgs = [Collections.ArrayList]::new(); next = 1; last = @{}; file = (Join-Path $data 'chat.json') }
try { foreach ($m in @(Get-Content $script:chat.file -Raw -ErrorAction Stop | ConvertFrom-Json)) { [void]$script:chat.msgs.Add([ordered]@{ id = [int]$m.id; name = "$($m.name)"; text = "$($m.text)"; t = [long]$m.t }) }
  if ($script:chat.msgs.Count) { $script:chat.next = [int]$script:chat.msgs[-1].id + 1 } } catch {}

# The Wi-Fi this PC is on, for the nearby chat's join code (the password is typed by the user in the page).
function Get-Ssid { try { $m = netsh wlan show interfaces | Select-String '^\s*SSID\s*:\s*(.+)$' | Select-Object -First 1; if ($m) { return $m.Matches[0].Groups[1].Value.Trim() } } catch { }; $null }
# Eject the drive: stop what this app runs from it (library, AI, sharing), let Windows eject it, and carry on with this PC's copy.
# Other programs are never closed: if Windows still finds the drive in use, it stays and the library and AI come back.
function Eject-Drive {
  $d = $script:drive; if (-not $d -or $selfIsDrive) { return }
  $letter = $d.Substring(0, 2)
  Stop-Share
  if ($script:kiwix -and -not $script:kiwix.HasExited) { Stop-Process -Id $script:kiwix.Id -Force -ErrorAction SilentlyContinue }; $script:kiwix = $null
  if ($script:aiRoot -eq $d) { Stop-AI; $script:rt = $null }
  Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and $_.Name -match '^(kiwix-serve|llamafile|llama-server|adb)\.exe$' -and ($_.ExecutablePath -like "$letter\*" -or ($_.CommandLine -and $_.CommandLine -like "*$letter\*")) } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Set-Location $env:TEMP; [Environment]::CurrentDirectory = $env:TEMP
  Start-Sleep -Milliseconds 800
  try { (New-Object -ComObject Shell.Application).Namespace(17).ParseName($letter).InvokeVerb('Eject') } catch { }
  for ($i = 0; $i -lt 10 -and (Test-Path "$letter\"); $i++) { Start-Sleep -Milliseconds 500 }
  $script:lastCheck = [datetime]0; Update-Drive
  Write-Host ("   Drive   : {0}" -f $(if (Test-Path "$letter\") { "$letter still in use, not ejected" } else { "$letter ejected, safe to unplug" })) -ForegroundColor Cyan
  if (-not $script:kiwix) { Start-Library }
  if (-not $script:llama -and -not $NoAI -and -not $script:lowpower) { Start-AI }
}
function Start-Share {
  if ($script:share) { return }
  $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Any, $sharePort)
  try { $l.Start() } catch { Write-Host "   Sharing : could not start (port $sharePort is in use)" -ForegroundColor Red; return }
  $kw = $null; $exe = Find-First 'AI\kiwix-tools-win\kiwix-serve.exe'
  if ($script:zims -and $exe) { $kw = Start-Process $exe -ArgumentList (@("--port=$shareKiwixPort") + ($script:zims | ForEach-Object { "`"$_`"" })) -WindowStyle Hidden -PassThru }
  $sync = [hashtable]::Synchronized(@{ l = $l; stop = $false; lock = (New-Object object) })
  $guest = @{ platform = 'guest'; guest = $true; title = $cfg.title; emergency = $cfg.emergency; country = $cfg.country; lang = $cfg.lang; drive = $false; llama = $null; actions = @(); kiwixPort = $(if ($kw) { $shareKiwixPort } else { 0 }) }
  # Four workers. Browsers open spare connections that send nothing: each worker keeps those aside until something arrives,
  # so one phone never makes the others wait.
  $work = {
    param($web, $l, $guest, $sync, $chat, $chatCode)
    . ([ScriptBlock]::Create($chatCode))
    $types = @{ '.html' = 'text/html; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.js' = 'text/javascript' }
    $ok = '^(index\.html|cards\.json|cards-es\.json|emergency\.json|vendor/qrcode\.js)$'
    $wait = New-Object Collections.ArrayList
    while (-not $sync.stop) {
      try { [Threading.Monitor]::Enter($sync.lock); try { if ($l.Pending()) { [void]$wait.Add(@{ c = $l.AcceptTcpClient(); t = [DateTime]::UtcNow }) } } finally { [Threading.Monitor]::Exit($sync.lock) } } catch { break }
      $c = $null
      foreach ($w in @($wait)) {
        $has = $false; try { $has = $w.c.Available -gt 0 } catch {}
        if ($has -and -not $c) { $c = $w.c; $wait.Remove($w) } elseif (-not $has -and ([DateTime]::UtcNow - $w.t).TotalSeconds -gt 20) { $w.c.Close(); $wait.Remove($w) }
      }
      if (-not $c) { Start-Sleep -Milliseconds 20; continue }
      try {
        $s = $c.GetStream(); $s.ReadTimeout = 5000; $s.WriteTimeout = 20000; $r = [IO.StreamReader]::new($s)
        $line = $r.ReadLine(); $hostHdr = ''
        $len = 0; while ($h = $r.ReadLine()) { if ($h -match '^Host:\s*([^:\s]+)') { $hostHdr = $Matches[1] }; if ($h -match '^Content-Length:\s*(\d+)') { $len = [Math]::Min([int]$Matches[1], 4096) } }
        $p = [Uri]::UnescapeDataString((($line -split ' ')[1] -split '\?')[0]).TrimStart('/'); if (-not $p) { $p = 'index.html' }
        $code = '200 OK'; $type = 'text/plain'
        $meth = ($line -split ' ')[0]
        if ($p -eq 'chat') {
          $bt = ''; if ($meth -eq 'POST' -and $len) { $buf = New-Object char[] $len; $got = 0; while ($got -lt $len) { $k = $r.Read($buf, $got, $len - $got); if ($k -le 0) { break }; $got += $k }; $bt = -join $buf[0..($got - 1)] }
          $sq = ''; if ($line -match '[?&]since=(\d+)') { $sq = $Matches[1] }
          $body = [Text.Encoding]::UTF8.GetBytes((Invoke-Chat $chat $meth $sq $bt "$($c.Client.RemoteEndPoint.Address)")); $type = $types['.json']
        } elseif ($p -eq 'mux.json') {
          $g = $guest.Clone(); $g.kiwix = $(if ($guest.kiwixPort) { "http://${hostHdr}:$($guest.kiwixPort)" } else { $null })
          $body = [Text.Encoding]::UTF8.GetBytes(($g | ConvertTo-Json -Compress)); $type = $types['.json']
        } elseif ($p -match $ok) { $body = [IO.File]::ReadAllBytes((Join-Path $web $p)); $type = $types[[IO.Path]::GetExtension($p)] }
        else { $code = '404 Not Found'; $body = [Text.Encoding]::UTF8.GetBytes('not shared') }
        $hd = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $code`r`nContent-Type: $type`r`nContent-Length: $($body.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n")
        $s.Write($hd, 0, $hd.Length); $s.Write($body, 0, $body.Length); $s.Flush()
      } catch {} finally { $c.Close() }
    }
    foreach ($w in @($wait)) { $w.c.Close() }
  }
  $pss = @(1..4 | ForEach-Object { $ps = [PowerShell]::Create(); [void]$ps.AddScript($work).AddArgument($web).AddArgument($l).AddArgument($guest).AddArgument($sync).AddArgument($script:chat).AddArgument($chatCode); [void]$ps.BeginInvoke(); $ps })
  $script:share = @{ ps = $pss; sync = $sync; kiwix = $kw; url = "http://$(Get-LanIP):$sharePort/"; ssid = (Get-Ssid) }
  Write-Host ("   Sharing : ON at {0}  (Windows may ask to allow access: choose Private networks)" -f $script:share.url) -ForegroundColor Green
}
function Stop-Share {
  if (-not $script:share) { return }
  $script:share.sync.stop = $true; try { $script:share.sync.l.Stop() } catch {}
  if ($script:share.kiwix) { Stop-Process -Id $script:share.kiwix.Id -Force }
  foreach ($p in $script:share.ps) { $p.Dispose() }; $script:share = $null
  Write-Host '   Sharing : off'
}

# --- packs: download or copy the AI and library onto this PC and/or the Bugout drive (Storage screen) ---
# Web\catalog.json lists every pack. A background worker does the slow part (download, checksum, copy) so the
# screen keeps working; removing files and restarting the library/AI happen here, in the main loop.
function Read-Catalog {
  # The app's own pack list, or a newer one that Updates saved in Mux\data (only if this app is new enough for it).
  $a = Get-Content (Join-Path $web 'catalog.json') -Raw | ConvertFrom-Json; $f = Join-Path $data 'catalog.json'; $script:catalogFile = Join-Path $web 'catalog.json'
  if (Test-Path $f) { try { $b = Get-Content $f -Raw | ConvertFrom-Json; if ($b.packs -and "$($b.version)" -gt "$($a.version)" -and (-not $b.app -or [version]$b.app -le [version]$appVersion)) { $script:catalogFile = $f; return $b } } catch {} }
  $a
}
$script:catalogDoc = Read-Catalog; $script:catalog = $script:catalogDoc.packs
$script:pk = [hashtable]::Synchronized(@{ mfLock = (New-Object object); jobs = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); cancel = $false; changed = $false; drop = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); n = 0
  updates = [hashtable]::Synchronized(@{}); catText = $null; app = $appVersion; catVer = "$($script:catalogDoc.version)" })
function Get-AppVersion($root) {
  # The app version of the copy in that root (older copies have none: 0).
  $f = Join-Path $root 'Mux\bugout-mux.ps1'
  if ($root -and (Test-Path $f)) { $m = Select-String -Path $f -Pattern "^\`$appVersion = '([\d\.]+)'" | Select-Object -First 1; if ($m) { return $m.Matches[0].Groups[1].Value } ; return '0.0' }
  $null
}
# Which drive the last check looked at (results for another drive are not shown).
function Get-DriveId($root) { if ($root) { try { $d = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($root)); "$($d.VolumeLabel)|$($d.TotalSize)" } catch { '' } } else { '' } }
function Get-Updates {
  # What the last check found, as a copy (the worker may be adding to it). Without the drive it looked at, its rows are left out.
  $u = $script:pk.updates.Clone(); $dr = if ($script:drive -and $script:drive -ne (Get-PcRoot)) { $script:drive }; $o = @{}
  $same = $dr -and "$($u['_drive'])" -eq (Get-DriveId $dr)
  foreach ($k in @($u.Keys)) { if ($k -ne '_drive' -and ($k -notlike '*@drive' -or $same)) { $o[$k] = $u[$k] } }
  $o
}
function Read-Updates {
  # The results are kept in Mux\data, so a restart (for example after updating the app) does not lose them.
  try {
    $s = Get-Content (Join-Path $data 'updates.json') -Raw -ErrorAction Stop | ConvertFrom-Json; if (-not $s.items) { return }
    foreach ($x in $s.items.PSObject.Properties) { $script:pk.updates[$x.Name] = $x.Value }
    $a = $script:pk.updates['_app']; if ($a.state -eq 'new' -and [version]$a.to -le [version]$appVersion) { $script:pk.updates['_app'] = @{ state = 'current'; to = $a.to } }
    $c = $script:pk.updates['_catalog']
    if ($c -and $c.state -in 'new', 'needsapp') {
      $script:pk.updates.Remove('_catalog'); $f = Join-Path $data 'catalog.next.json'
      if ("$($c.to)" -gt $script:pk.catVer -and (Test-Path $f)) {
        $ok = -not $c.app -or [version]$c.app -le [version]$appVersion
        $script:pk.updates['_catalog'] = @{ state = $(if ($ok) { 'new' } else { 'needsapp' }); from = $script:pk.catVer; to = "$($c.to)"; app = "$($c.app)" }
        if ($ok) { $script:pk.catText = [IO.File]::ReadAllText($f) }
      }
    }
  } catch {}
}
Read-Updates
$script:hw = $null
function Get-PcRoot { if ($installed) { $self } else { $localInstall } }
function Test-PcReady { $installed -or (Test-Path "$localInstall\Mux\install.json") }
function Get-Matched($root, $match) {
  # match may list layouts separated by | (an app unzipped flat, or inside its own folder): the first that exists counts.
  foreach ($alt in ($match -split '\|')) { $m = @(Get-ChildItem -Path (Join-Path $root $alt) -File | Where-Object Name -notmatch '\.part$'); if ($m) { return , $m } }
  , @()
}
function Test-WholeDir($f) { ($f.unzip -or $f.untar) -and -not $f.keep }   # the pack owns that whole folder (a program)
function Get-PackMatches($p, $root) {
  # For each file entry of the pack: the files of it that are in this root (a program folder counts once its main file is there).
  foreach ($f in $p.files) {
    $m = Get-Matched $root $f.match
    if ((Test-WholeDir $f) -and $m.Count) { $m = @(Get-ChildItem (Join-Path $root $f.path) -Recurse -File) }
    , $m
  }
}
$script:vtoy = @{}
function Test-Ventoy($root) {
  # A bootable Bugout drive: Ventoy put a small VTOYEFI partition on the same disk.
  if (-not $root) { return $false }
  if ($null -eq $script:vtoy[$root]) {
    $n = (Get-Partition -DriveLetter $root.Substring(0, 1)).DiskNumber
    $script:vtoy[$root] = [bool]($null -ne $n -and (Get-Partition -DiskNumber $n | Get-Volume | Where-Object FileSystemLabel -eq 'VTOYEFI'))
  }
  $script:vtoy[$root]
}
function Test-PackAllowed($p, $t, $root) {
  $places = if ($p.places) { @($p.places) } else { @('pc', 'drive') }
  ($places -contains $t) -and (-not $p.needs -or ($t -eq 'drive' -and (Test-Ventoy $root)))
}
function Get-PackState($p, $root) {
  if (-not $root -or -not (Test-Path $root)) { return @{ have = 'no'; bytes = 0; names = @() } }
  if ($p.cat -eq 'maps' -and -not (Test-Path -LiteralPath (Join-Path $root (([string]$p.files[0].path) -replace '/', '\')))) { return @{ have = 'no'; bytes = 0; names = @() } }
  $m = @(Get-PackMatches $p $root); $n = 0; $bytes = 0; $names = @()
  for ($i = 0; $i -lt $p.files.Count; $i++) {
    $want = if ($p.files[$i].src.type -eq 'parts') { $p.files[$i].src.parts.Count } else { 1 }
    if ($m[$i].Count -ge $want -or $p.files[$i].optional) { $n++ }   # optional: not published yet, or not for every drive
    $m[$i] | ForEach-Object { $bytes += $_.Length; $names += $_.Name }
  }
  @{ have = $(if ($n -eq $p.files.Count -and $names.Count) { 'yes' } elseif ($names.Count) { 'partial' } else { 'no' }); bytes = $bytes; names = $names }
}
# Map packs: a region is here only if its own map file is. The place list (Maps\places\XX.txt) is shared by a country's
# states, so it never makes a state look half-downloaded. Map files are listed once per root, not per pack (hundreds).
function Get-MapFiles($root) {
  $h = @{}; if ($root -and (Test-Path (Join-Path $root 'Maps'))) { foreach ($f in [IO.Directory]::GetFiles((Join-Path $root 'Maps'), '*.pmtiles')) { $h[[IO.Path]::GetFileName($f).ToLower()] = 1 } }; $h
}
function Get-AnyPackState($p, $root, $maps) {
  if ($p.cat -eq 'maps' -and -not $maps.ContainsKey(([string]$p.files[0].path).Split('/')[-1].ToLower())) { return @{ have = 'no'; bytes = 0; names = @() } }
  Get-PackState $p $root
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
    $part = Get-Partition -DriveLetter $r.Substring(0, 1); $disk = if ($part) { Get-Disk -Number $part.DiskNumber }
    [ordered]@{ root = $r; label = $d.VolumeLabel; free = $d.AvailableFreeSpace; total = $d.TotalSize; fs = $d.DriveFormat; usb = ($d.DriveType -eq 'Removable' -or "$($disk.BusType)" -eq 'USB')
      bugout = [bool](Test-Path "$r\Mux\bugout-mux.ps1"); ventoy = (Test-Ventoy $r); disk = $part.DiskNumber; model = $disk.FriendlyName; diskSize = $disk.Size
      system = [bool]($disk.IsSystem -or $disk.IsBoot); others = @($(if ($part) { Get-Partition -DiskNumber $part.DiskNumber }) | Where-Object DriveLetter | ForEach-Object { "$($_.DriveLetter):" } | Where-Object { $_ -ne $r }) }
  }
}
function Get-JobsJson { @(foreach ($j in @($script:pk.jobs.ToArray())) { [ordered]@{ id = $j.id; pack = $j.pack; target = $j.target; kind = $j.kind; state = $j.state; done = $j.done; total = $j.total; file = $j.file; msg = $j.msg; ver = $j.ver; how = $j.how } }) }
function Get-PacksJson {
  Update-Drive; Sync-Packs
  $pc = Get-PcRoot; $dr = if ($script:drive -and $script:drive -ne $pc) { $script:drive }
  $mpc = Get-MapFiles $pc; $mdr = Get-MapFiles $dr
  $st = foreach ($p in $script:catalog) { [ordered]@{ id = $p.id; pc = (Get-AnyPackState $p $pc $mpc); drive = (Get-AnyPackState $p $dr $mdr) } }
  $fpc = Get-Free $pc; $fdr = if ($dr) { Get-Free $dr }
  [ordered]@{ pc = [ordered]@{ root = $pc; ready = (Test-PcReady); free = $fpc.free; total = $fpc.total }
    drive = $(if ($dr) { [ordered]@{ root = $dr; free = $fdr.free; total = $fdr.total; ventoy = (Test-Ventoy $dr) } } else { $null })
    hw = (Get-Hardware); state = @($st); jobs = @(Get-JobsJson); spare = @(Get-SpareDrives); running = $script:rt.file
    app = [ordered]@{ running = $appVersion; self = (Get-AppVersion $self); pc = $(if (Test-PcReady) { Get-AppVersion $pc } else { $null }); drive = $(if ($dr) { Get-AppVersion $dr } else { $null }); installed = $installed }
    catalog = "$($script:catalogDoc.version)"; updates = (Get-Updates); checked = $(try { (Get-Content (Join-Path $data 'updates.json') -Raw | ConvertFrom-Json).checked } catch { $null }) } | ConvertTo-Json -Depth 6 -Compress
}
function Add-PackJob($kind, $p, $target, $root, $from, $extra = @{}) {
  # Skip if the same thing is already waiting or running. Finishing the drive always moves to the end of the queue.
  foreach ($j in @($script:pk.jobs.ToArray())) {
    if ($j.pack -eq $p.id -and $j.target -eq $target -and $j.state -in 'queued', 'running', 'checking') { if ($kind -eq 'extras' -and $j.state -eq 'queued') { $script:pk.jobs.Remove($j) } else { return } } }
  $script:pk.n++
  $j = [hashtable]::Synchronized(@{ id = $script:pk.n; pack = $p.id; target = $target; kind = $kind; root = $root; from = $from; state = 'queued'; done = 0; total = [double]$p.size; file = ''; msg = ''
    spec = ($p | ConvertTo-Json -Depth 8 -Compress); title = $cfg.title; emergency = $cfg.emergency; country = $cfg.country })
  foreach ($k in $extra.Keys) { $j[$k] = $extra[$k] }
  [void]$script:pk.jobs.Add($j)
}
function Remove-PackFiles($p, $root) {
  # Stop whatever has the files open first (the library server, or the AI if it runs this model).
  $files = @(Get-PackMatches $p $root | ForEach-Object { $_ })
  if ($p.cat -eq 'maps') {
    # Keep the country's place list while another map of that country (another state) is still here.
    $cc = ([string]$p.files[0].path).Split('/')[-1].Substring(0, 2); $mine = ([string]$p.files[0].path).Split('/')[-1]
    if (@(Get-ChildItem (Join-Path $root 'Maps') -Filter "$cc*.pmtiles" -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne $mine -and $_.Name -match "^$cc(-|\.)" }).Count) { $files = @($files | Where-Object { $_.FullName -notlike '*\places\*' }) }
  }
  if ($files | Where-Object { $script:zims -contains $_.FullName }) { if ($script:kiwix -and -not $script:kiwix.HasExited) { Stop-Process -Id $script:kiwix.Id -Force; Start-Sleep -Milliseconds 400 } }
  if ($script:rt.file -and $script:aiRoot -eq $root -and ($files | Where-Object Name -eq $script:rt.file)) { Stop-AI; $script:rt = $null }
  foreach ($f in $files) { Remove-Item -LiteralPath $f.FullName -Force; Remove-Item -LiteralPath "$($f.FullName).safety.json", "$($f.FullName).safety-phone.json" -Force -ErrorAction SilentlyContinue }
  foreach ($e in $p.files) { if (Test-WholeDir $e) { Remove-Item (Join-Path $root $e.path) -Recurse -Force } }
  # What you removed is not "missing": it leaves the checksum list of Check the drive.
  $mf = Join-Path $root 'Mux\manifest.sha256'
  if (Test-Path -LiteralPath $mf) {
    $rel = @{}; foreach ($f in $files) { $rel[$f.FullName.Substring($root.TrimEnd('\').Length + 1)] = 1 }; $pre = @(foreach ($e in $p.files) { if (Test-WholeDir $e) { ($e.path.TrimEnd('/') -replace '/', '\') + '\' } })
    [Threading.Monitor]::Enter($script:pk.mfLock)
    try {
      $keep = @(foreach ($l in [IO.File]::ReadAllLines($mf)) { $n = ($l -split ' ', 3)[2]; $x = $rel[$n]; foreach ($d in $pre) { if ("$n".StartsWith($d, 'OrdinalIgnoreCase')) { $x = 1 } }; if (-not $x -or (Test-Path -LiteralPath (Join-Path $root $n))) { $l } })
      [IO.File]::WriteAllText("$mf.tmp", (($keep -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false)); Move-Item -LiteralPath "$mf.tmp" $mf -Force
    } catch {} finally { [Threading.Monitor]::Exit($script:pk.mfLock) }
  }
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
      if (-not $w.$t -and $s.have -ne 'no') { Remove-PackFiles $p $root; $removed += "$($p.id)@$t"; $script:pk.updates.Remove("$($p.id)@$t") }   # (and Updates stops offering it)
    }
  }
  foreach ($t in 'pc', 'drive') {
    $root = $roots[$t]; if (-not $root) { continue }; $other = if ($t -eq 'pc') { $dr } else { $pc }
    $todo = @($script:catalog | Where-Object { $w = $want.($_.id); $w -and $w.$t -and (Test-PackAllowed $_ $t $root) -and (Get-PackState $_ $root).have -ne 'yes' })
    # The programs that run the AI and library come first: needed by anything wanted here (new, or already here and kept).
    $kept = @($script:catalog | Where-Object { $w = $want.($_.id); if ($w -and $null -ne $w.$t) { $w.$t } else { (Get-PackState $_ $root).have -ne 'no' } })
    $need = @($kept | ForEach-Object { $_.requires } | Where-Object { $_ } | Select-Object -Unique)
    $eng = @($script:catalog | Where-Object { $need -contains $_.id -and (Test-PackAllowed $_ $t $root) -and (Get-PackState $_ $root).have -ne 'yes' })
    if (-not $todo -and -not $eng) { continue }
    if ($t -eq 'pc' -and -not (Test-PcReady)) { Add-PackJob 'install' @{ id = 'app'; size = 20MB } 'pc' $pc $null; $queued++ }
    foreach ($p in @($eng) + @($todo)) {
      # Copy from the other place when it already has it (faster, and works with no internet).
      if ($other -and (Get-PackState $p $other).have -eq 'yes') { Add-PackJob 'copy' $p $t $root $other } else { Add-PackJob 'download' $p $t $root $null }
      $queued++
    }
    if ($t -eq 'drive') { Add-PackJob 'extras' @{ id = 'finish'; size = 1MB } 'drive' $root $null }
  }
  @{ removed = $removed; queued = $queued }
}
function Add-UpdateCheck {
  # One background job looks up the newest edition of everything installed here and on the drive (needs internet).
  $pc = Get-PcRoot; $dr = if ($script:drive -and $script:drive -ne $pc) { $script:drive }
  $list = @(foreach ($t in 'pc', 'drive') { $root = if ($t -eq 'pc') { if (Test-PcReady) { $pc } } else { $dr }; if (-not $root) { continue }
    foreach ($p in $script:catalog) { if ((Get-PackState $p $root).have -ne 'no') { @{ t = $t; root = $root; p = $p } } } })
  Add-PackJob 'check' @{ id = 'updates'; size = 0 } 'all' $null $null @{ list = (ConvertTo-Json $list -Depth 10 -Compress); total = [double]$list.Count
    catalogUrl = $script:catalogDoc.catalogUrl; appRepo = $script:catalogDoc.appRepo; pcRoot = $(if (Test-PcReady) { $pc }); driveRoot = $dr; driveId = (Get-DriveId $dr) }
}
function Add-Updates($ids, $force) {
  # Update the packs the last check found newer (force: also the ones whose version was not recorded).
  $pc = Get-PcRoot; $dr = if ($script:drive -and $script:drive -ne $pc) { $script:drive }; $n = 0
  foreach ($j in @($script:pk.jobs.ToArray())) { if ($j.state -notin 'queued', 'running', 'checking') { $script:pk.jobs.Remove($j) } }
  $all = Get-Updates
  foreach ($k in @($all.Keys)) {
    if ($k -like '_*') { continue }; $u = $all[$k]; $id, $t = $k -split '@'
    if ($ids -and $ids -notcontains $k) { continue }
    if ($u.state -ne 'new' -and -not ($force -and $u.state -eq 'unknown')) { continue }
    $p = $script:catalog | Where-Object id -eq $id; $root = if ($t -eq 'pc') { $pc } else { $dr }
    if ($p -and $root) { Add-PackJob 'update' $p $t $root $null @{ force = [bool]$force }; $n++ }
  }
  if ($n -and $dr -and ($script:pk.jobs | Where-Object { $_.target -eq 'drive' -and $_.state -eq 'queued' })) { Add-PackJob 'extras' @{ id = 'finish'; size = 1MB } 'drive' $dr $null }
  $n
}
# --- phone: set up an Android phone over USB from this PC (the Set up a phone screen) ---
# Everything comes from this PC or the drive (the phone tools, the apps, the pocket AI and books); Storage downloads what is missing.
$script:phoneApps = [ordered]@{ BugoutMux = 'io.github.muxumuscode.bugoutmux'; KeePassDX = 'com.kunzisoft.keepass.libre|com.kunzisoft.keepass.free'; OrganicMaps = 'app.organicmaps|app.organicmaps.web'
  MaterialFiles = 'me.zhanghai.android.files'; Meshtastic = 'com.geeksville.mesh'; Briar = 'org.briarproject.briar.android'
  MeshCoreOpen = 'com.meshcore.meshcore_open|com.liamcottle.meshcore.android' }
# Optional phone apps: a missing APK does not count as an incomplete phone-apps pack (MeshCore Open is its own, large pack).
$script:phoneAppsOptional = @('MeshCoreOpen')
$script:pocketZims = 'zimgit-medicine', 'zimgit-water', 'zimgit-knots', 'wikipedia_es_medicine_nopic'   # same list as the phone app
# The pocket books follow the library languages the page saved (Mux\data\langs.json): survival books always (English only),
# medicine in each chosen language. Without the file: the old list (survival books and Spanish medicine).
function Get-PocketZims {
  $l = @('es'); $f = Join-Path $data 'langs.json'
  if (Test-Path $f) { try { $l = @((Get-Content $f -Raw | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { $l = @('es') } }
  $z = @('zimgit-medicine', 'zimgit-water', 'zimgit-knots')
  if ($l -contains 'es') { $z += 'wikipedia_es_medicine_nopic' }
  if ($l -contains 'en') { $z += 'wikipedia_en_medicine_nopic' }
  $z
}
$script:pocketDst = '/sdcard/Bugout/pocket'
function Get-PhoneRoots { $pc = Get-PcRoot; @($(if (Test-PcReady) { $pc }), $(if ($script:drive -and $script:drive -ne $pc) { $script:drive })) | Where-Object { $_ } }
function Find-PhoneFile($pattern) { foreach ($r in Get-PhoneRoots) { $f = Get-ChildItem (Join-Path $r $pattern) -File -ErrorAction SilentlyContinue | Where-Object Name -notmatch '\.part$' | Sort-Object Name | Select-Object -Last 1; if ($f) { return $f } }; $null }
function Find-Adb { $f = Find-PhoneFile 'Tools\Android\platform-tools-windows\*\adb.exe'; if (-not $f) { $f = Find-PhoneFile 'Tools\Android\platform-tools-windows\adb.exe' }; if ($f) { $f.FullName } }
function Invoke-Adb($adb, [string[]]$a) { $o = & $adb @a 2>&1; ($o | ForEach-Object { "$_" }) -join "`n" }
# --- Test for phones: run a phone AI model here with the phone's settings (the page runs the questions) ---
# The result is saved beside the model as <model>.safety-phone.json and goes to the phone with the model.
$script:phoneModels = [ordered]@{ 'Qwen3.5-4B-Q4_K_M.gguf' = 'Qwen3.5-4B (good)' }
$script:phoneTest = $null; $phoneTestPort = 8079
function Get-PhoneTests {
  @(foreach ($k in $script:phoneModels.Keys) {
    $f = Find-PhoneFile "AI\models\$k"; if (-not $f) { continue }
    $sc = "$($f.FullName).safety-phone.json"; $r0 = $null
    if (Test-Path -LiteralPath $sc) { try { $r0 = Get-Content -LiteralPath $sc -Raw | ConvertFrom-Json } catch {} }
    [ordered]@{ file = $k; model = $script:phoneModels[$k]; modelId = "$($f.Name):$($f.Length)"; result = $r0 }
  })
}
function Stop-PhoneTest { if ($script:phoneTest -and -not $script:phoneTest.HasExited) { Stop-Process -Id $script:phoneTest.Id -Force -ErrorAction SilentlyContinue }; $script:phoneTest = $null }
function Start-PhoneTest($file) {
  Stop-PhoneTest
  if (-not $script:phoneModels.Contains("$file")) { return @{ msg = 'not a phone model' } }
  $f = Find-PhoneFile "AI\models\$file"; $lf = Find-PhoneFile 'AI\llamafile.exe'
  if (-not $f -or -not $lf) { return @{ msg = 'The model or the AI program is not on this PC or the drive.' } }
  # Same settings as the phone app: context 6144 for the 4B, one slot.
  $ctx = 6144
  $script:phoneTest = Start-Process $lf.FullName -WorkingDirectory $lf.DirectoryName -WindowStyle Hidden -PassThru `
    -ArgumentList @('-m', "`"$($f.FullName)`"", '--server', '--host', '127.0.0.1', '--port', "$phoneTestPort", '-c', "$ctx", '-np', '1')
  @{ url = "http://127.0.0.1:$phoneTestPort"; modelId = "$($f.Name):$($f.Length)"; model = $script:phoneModels[$file] }
}
function Get-PhoneInfo {
  # What is plugged in, what it can hold, what is already on it, and what this PC/drive can give it.
  $adb = Find-Adb
  $out = [ordered]@{ adb = [bool]$adb; state = 'none'; phone = $null; apps = @(); pocket = @(); ai = $null; missing = @() }
  $apkSrc = [ordered]@{}; foreach ($n in $script:phoneApps.Keys) { $apkSrc[$n] = Find-PhoneFile "Tools\Android\APKs\$n.apk" }
  if ($adb) {
    [void](Invoke-Adb $adb @('start-server'))
    $devs = @((Invoke-Adb $adb @('devices')) -split "`n" | Select-Object -Skip 1 | Where-Object { $_ -match '\t' } | ForEach-Object { $x = $_ -split '\t'; @{ serial = $x[0].Trim(); state = $x[1].Trim() } })
    if ($devs.Count -gt 1) { $out.state = 'several' }
    elseif ($devs.Count -eq 1) { $out.state = $devs[0].state; $out.serial = $devs[0].serial }
  }
  $ram = $null
  if ($out.state -eq 'device') {
    $s = $out.serial; $sh = { param($c) (Invoke-Adb $adb @('-s', $s, 'shell', $c)).Trim() }
    $ram = [math]::Round([double]([regex]::Match((& $sh 'cat /proc/meminfo'), 'MemTotal:\s+(\d+)').Groups[1].Value) / 1MB, 1)
    $df = ((& $sh 'df -k /sdcard') -split "`n" | Select-Object -Last 1) -split '\s+'
    $pkgs = (& $sh 'pm list packages') -split "`n" | ForEach-Object { $_.Trim() -replace '^package:', '' }
    $on = @{}; (& $sh "stat -c '%s|%n' $($script:pocketDst)/* 2>/dev/null") -split "`n" | Where-Object { $_ -match '^\d+\|' } | ForEach-Object { $x = $_ -split '\|', 2; $on[(Split-Path $x[1] -Leaf)] = [double]$x[0] }
    $out.phone = [ordered]@{ model = (& $sh 'getprop ro.product.model'); brand = (& $sh 'getprop ro.product.manufacturer'); abi = (& $sh 'getprop ro.product.cpu.abi')
      sdk = [int](& $sh 'getprop ro.build.version.sdk'); ram = $ram; free = [double]$df[3] * 1KB }
    $out.phone.ok = $out.phone.abi -eq 'arm64-v8a' -and $out.phone.sdk -ge 30
    # Which Bugout Kit the phone has, so the screen can say whether setting it up will update it.
    $mv = [regex]::Match((& $sh 'dumpsys package io.github.muxumuscode.bugoutmux | grep versionName'), 'versionName=(\S+)').Groups[1].Value
    $out.phone.mux = $(if ($mv) { $mv } else { $null }); $out.pcVer = $appVersion
  }
  foreach ($n in $script:phoneApps.Keys) {
    $have = if ($pkgs) { [bool]($pkgs | Where-Object { $_ -match "^($($script:phoneApps[$n]))$" }) } else { $null }
    $out.apps += [ordered]@{ name = $n; onPhone = $have; src = $(if ($apkSrc[$n]) { $apkSrc[$n].FullName }); size = $(if ($apkSrc[$n]) { $apkSrc[$n].Length } else { 0 }) }
  }
  # The pocket pack: the most accurate small AI this phone can run (the 4B, from 7 GB of RAM; smaller phones get none: the 2B failed the safety questions), the first-aid books, the guide PDFs.
  $aiFile = if ($null -eq $ram -or $ram -ge 7) { 'Qwen3.5-4B-Q4_K_M.gguf' }
  $out.ai = $aiFile
  $want = @(); if ($aiFile) { $want += @{ pat = "AI\models\$aiFile"; pack = 'ai-4b' } }
  foreach ($z in (Get-PocketZims)) { $want += @{ pat = "Knowledge\$z*.zim"; pack = $(if ($z -match 'wikipedia_es') { 'lib-es-med' } elseif ($z -match 'wikipedia_en') { 'lib-en-med' } else { 'lib-basics' }) } }
  foreach ($w in $want) {
    $f = Find-PhoneFile $w.pat
    if ($f) { $out.pocket += [ordered]@{ name = $f.Name; size = $f.Length; src = $f.FullName; onPhone = $(if ($on) { $on[$f.Name] -eq $f.Length } else { $null }) } } else { $out.missing += $w.pack }
    $sc = if ($f) { Get-Item -LiteralPath "$($f.FullName).safety-phone.json" -ErrorAction SilentlyContinue }   # the AI's phone safety-test result goes with it
    if ($sc) { $out.pocket += [ordered]@{ name = $sc.Name; size = $sc.Length; src = $sc.FullName; onPhone = $(if ($on) { $on[$sc.Name] -eq $sc.Length } else { $null }) } }
  }
  $vdb = Get-VaultDb; $out.vault = $(if ($vdb) { Split-Path $vdb -Leaf })
  if ($vdb -and (Test-Path (Join-Path $data 'vaultphone.json')) -and ((Get-Content (Join-Path $data 'vaultphone.json') -Raw) -match 'true')) {
    $vf = Get-Item -LiteralPath $vdb; $out.pocket += [ordered]@{ name = $vf.Name; size = $vf.Length; src = $vf.FullName; onPhone = $(if ($on) { $on[$vf.Name] -eq $vf.Length } else { $null }) } }
  foreach ($r in Get-PhoneRoots) { Get-ChildItem $r -Filter '*.pdf' -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match ' - (Guide|Cheat Sheet)\.pdf$' -and -not ($out.pocket.name -contains $_.Name) } | ForEach-Object { $out.pocket += [ordered]@{ name = $_.Name; size = $_.Length; src = $_.FullName; onPhone = $(if ($on) { $on[$_.Name] -eq $_.Length } else { $null }) } } }
  if (-not $adb) { $out.missing += 'phone-tools' }
  if (-not $apkSrc['BugoutMux'] -or @($apkSrc.Keys | Where-Object { -not $apkSrc[$_] -and $script:phoneAppsOptional -notcontains $_ }).Count -gt 1) { $out.missing += 'phone-apps' }
  $out.missing = @($out.missing | Select-Object -Unique)
  $out
}
# Update my reader (reader-cards.ps1): this app's emergency cards onto an e-paper reader, by its USB cable or its SD card.
. (Join-Path $here 'reader-cards.ps1')
function Get-ReaderInfo {
  $o = [ordered]@{ version = $null; msg = ''; ports = @(Find-ReaderPorts); cards = @(Find-ReaderCards) }
  try { $o.version = (Get-CardPack $web).version } catch { $o.msg = $_.Exception.Message }
  $o
}
function Add-ReaderUpdate($to) {
  # Only a place the search itself finds: never a path the page made up.
  $i = Get-ReaderInfo; if (-not $i.version) { return $i.msg }
  $how = if ($i.ports -contains $to) { 'usb' } elseif (@($i.cards | ForEach-Object { $_.to }) -contains $to) { 'card' } else { return 'The reader is no longer there. Plug it in again.' }
  Add-PackJob 'reader' @{ id = 'reader'; size = 1 } 'reader' $null $null @{ to = $to; how = $how; web = $web }
  'ok'
}
function Add-PhoneSetup($mode) {
  $i = Get-PhoneInfo
  if ($i.state -ne 'device' -or -not $i.phone.ok) { return 'phone not ready' }
  $apks = @($i.apps | Where-Object { $_.src } | ForEach-Object { $_.src })
  $files = @(if ($mode -eq 'pocket') { $i.pocket | Where-Object { -not $_.onPhone } | ForEach-Object { @{ src = $_.src; size = $_.size } } })
  $need = ($files | ForEach-Object { $_.size } | Measure-Object -Sum).Sum
  if ($need + 2GB -gt $i.phone.free) { return ('not enough space on the phone: needs {0:N1} GB plus 2 GB free' -f ($need / 1GB)) }
  Add-PackJob 'phone' @{ id = 'phone'; size = [double]$need + 1 } 'phone' $null $null @{ adb = (Find-Adb); serial = $i.serial; apks = (ConvertTo-Json @($apks) -Compress); files = (ConvertTo-Json @($files) -Compress)
    dst = $script:pocketDst; ai = $i.ai; model = "$($i.phone.brand) $($i.phone.model)" }
  'ok'
}
function Sync-Packs {
  # A job finished (or files were removed): restart the library with the new books and pick the AI again.
  if (-not $script:pk.changed) { return }
  $script:pk.changed = $false
  if ($script:pk.reload) { $script:pk.reload = $false; $script:catalogDoc = Read-Catalog; $script:catalog = $script:catalogDoc.packs; $script:pk.catVer = "$($script:catalogDoc.version)" }
  if ($script:pk.drop.Count) {
    if ($script:kiwix -and -not $script:kiwix.HasExited) { Stop-Process -Id $script:kiwix.Id -Force; Start-Sleep -Milliseconds 400 }
    foreach ($f in @($script:pk.drop.ToArray())) { Remove-Item -LiteralPath $f -Force; if (-not (Test-Path -LiteralPath $f)) { $script:pk.drop.Remove($f) } }
  }
  Update-Actions; Start-Library
  if ($NoAI -or $script:lowpower -or (-not $script:llama -and (Test-Port $llamaPort))) { return }   # off, or run by another window
  $b = Select-AI
  if ($b -and (-not $script:llama -or $script:llama.HasExited -or -not $script:rt -or [double]$b.rt.need -gt [double]$script:rt.need)) { Stop-AI; $script:rt = $null; Start-AI }
}
# Offline maps: cut a region out of the Protomaps daily planet (OpenStreetMap) by reading only its byte ranges,
# and find places by name in GeoNames country files. Compiled only when first needed.
$script:pk.mapCode = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Threading;

// Cuts one region out of a PMTiles v3 archive on the web (the Protomaps daily planet) by reading only the byte ranges it needs.
public class PmExtract {
  public string Url, OutPath, UA = "BugoutMux/1.0 (offline emergency kit)";
  public double MinLon, MinLat, MaxLon, MaxLat;
  public int MaxZoom = 15, Threads = 6;
  public bool MeasureOnly;
  public long Done, Total, FileSize, Tiles, Requests;
  public volatile bool Cancel, Finished;
  public string Error = "", Phase = "";
  Thread th;

  class E { public ulong Id; public ulong Off; public uint Len; public uint Run; }
  class Grp { public ulong Start; public ulong End; public int First; public int Last; }

  public void Start() {
    th = new Thread(delegate () { try { Run(); } catch (Exception e) { Error = e.Message; try { if (OutPath != null && File.Exists(OutPath + ".part")) File.Delete(OutPath + ".part"); } catch (Exception) { } } finally { Finished = true; } });
    th.IsBackground = true; th.Start();
  }

  byte[] Get(long off, long len, bool count) {
    for (int t = 0; ; t++) {
      if (Cancel) throw new Exception("cancelled");
      long n = 0;
      try {
        HttpWebRequest q = (HttpWebRequest)WebRequest.Create(Url);
        q.UserAgent = UA; q.Timeout = 60000; q.ReadWriteTimeout = 60000; q.AddRange(off, off + len - 1);
        using (HttpWebResponse r = (HttpWebResponse)q.GetResponse()) {
          if (r.StatusCode != HttpStatusCode.PartialContent) throw new Exception("The map server sent the whole file instead of a part");
          byte[] buf = new byte[len];
          using (Stream s = r.GetResponseStream()) {
            while (n < len) {
              if (Cancel) throw new Exception("cancelled");
              int k = s.Read(buf, (int)n, (int)Math.Min(len - n, 1 << 20));
              if (k <= 0) break;
              n += k; if (count) Interlocked.Add(ref Done, k);
            }
          }
          if (n != len) throw new IOException("The connection closed early");
          Interlocked.Increment(ref Requests);
          return buf;
        }
      } catch (Exception) {
        if (count) Interlocked.Add(ref Done, -n);
        if (Cancel || t >= 6) throw;
        Thread.Sleep(2000 * (t + 1));
      }
    }
  }

  static byte[] Unz(byte[] b, int comp) {
    if (comp == 1 || comp == 0) return b;
    if (comp != 2) throw new Exception("Unsupported map compression " + comp);
    using (GZipStream i = new GZipStream(new MemoryStream(b), CompressionMode.Decompress))
    using (MemoryStream o = new MemoryStream()) { i.CopyTo(o); return o.ToArray(); }
  }
  static byte[] Gz(byte[] b) {
    MemoryStream o = new MemoryStream();
    using (GZipStream g = new GZipStream(o, CompressionMode.Compress)) { g.Write(b, 0, b.Length); }
    return o.ToArray();
  }
  static ulong Rv(byte[] b, ref int p) {
    ulong v = 0; int sh = 0;
    while (true) { byte x = b[p++]; v |= (ulong)(x & 0x7f) << sh; if (x < 0x80) return v; sh += 7; if (sh > 63) throw new Exception("Bad map directory"); }
  }
  static void Wv(MemoryStream m, ulong v) {
    while (v >= 0x80) { m.WriteByte((byte)(v | 0x80)); v >>= 7; }
    m.WriteByte((byte)v);
  }
  static List<E> Parse(byte[] b) {
    int p = 0; int n = (int)Rv(b, ref p); List<E> d = new List<E>(n); ulong last = 0;
    for (int i = 0; i < n; i++) { last += Rv(b, ref p); E e = new E(); e.Id = last; d.Add(e); }
    for (int i = 0; i < n; i++) d[i].Run = (uint)Rv(b, ref p);
    for (int i = 0; i < n; i++) d[i].Len = (uint)Rv(b, ref p);
    for (int i = 0; i < n; i++) { ulong v = Rv(b, ref p); d[i].Off = (v == 0 && i > 0) ? d[i - 1].Off + d[i - 1].Len : v - 1; }
    return d;
  }
  static byte[] Ser(List<E> d, int a, int c) {
    MemoryStream m = new MemoryStream(); Wv(m, (ulong)c); ulong last = 0;
    for (int i = a; i < a + c; i++) { Wv(m, d[i].Id - last); last = d[i].Id; }
    for (int i = a; i < a + c; i++) Wv(m, d[i].Run);
    for (int i = a; i < a + c; i++) Wv(m, d[i].Len);
    for (int i = a; i < a + c; i++) { if (i > a && d[i].Off == d[i - 1].Off + d[i - 1].Len) Wv(m, 0); else Wv(m, d[i].Off + 1); }
    return m.ToArray();
  }
  public static ulong TileId(int z, long x, long y) {
    ulong acc = (((ulong)1 << (2 * z)) - 1) / 3;
    long tx = x, ty = y; int a = z - 1;
    for (long s = z == 0 ? 0 : 1L << a; s > 0; s >>= 1) {
      long rx = tx & s, ry = ty & s;
      acc += (ulong)((3 * rx) ^ ry) * ((ulong)1 << a);
      if (ry == 0) { if (rx != 0) { long t = s - 1 - ty; ty = s - 1 - tx; tx = t; } else { long t = tx; tx = ty; ty = t; } }
      a--;
    }
    return acc;
  }
  static long LonX(double lon, int z) { long n = 1L << z; long x = (long)Math.Floor((lon + 180.0) / 360.0 * n); return Math.Max(0, Math.Min(n - 1, x)); }
  static long LatY(double lat, int z) {
    long n = 1L << z; lat = Math.Max(-85.0511, Math.Min(85.0511, lat)); double r = lat * Math.PI / 180.0;
    long y = (long)Math.Floor((1.0 - Math.Log(Math.Tan(r) + 1.0 / Math.Cos(r)) / Math.PI) / 2.0 * n); return Math.Max(0, Math.Min(n - 1, y));
  }

  int icomp; long leafBase;
  Dictionary<ulong, List<E>> leafCache = new Dictionary<ulong, List<E>>();
  E Find(List<E> d, ulong id, int depth) {
    int lo = 0, hi = d.Count - 1, k = -1;
    while (lo <= hi) { int m = (lo + hi) / 2; if (d[m].Id <= id) { k = m; lo = m + 1; } else hi = m - 1; }
    if (k < 0) return null;
    E e = d[k];
    if (e.Run > 0) return id < e.Id + e.Run ? e : null;
    if (depth > 3) throw new Exception("Map directory too deep");
    List<E> leaf;
    if (!leafCache.TryGetValue(e.Off, out leaf)) { leaf = Parse(Unz(Get(leafBase + (long)e.Off, e.Len, false), icomp)); leafCache[e.Off] = leaf; }
    return Find(leaf, id, depth + 1);
  }

  public void Run() {
    ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
    ServicePointManager.DefaultConnectionLimit = Math.Max(ServicePointManager.DefaultConnectionLimit, Threads * 2);
    Phase = "reading the map index";
    byte[] h = Get(0, 16384, false);
    if (h[0] != 'P' || h[1] != 'M' || h[7] != 3) throw new Exception("Not a PMTiles v3 map");
    long rootOff = (long)BitConverter.ToUInt64(h, 8), rootLen = (long)BitConverter.ToUInt64(h, 16);
    long metaOff = (long)BitConverter.ToUInt64(h, 24), metaLen = (long)BitConverter.ToUInt64(h, 32);
    leafBase = (long)BitConverter.ToUInt64(h, 40);
    long dataBase = (long)BitConverter.ToUInt64(h, 56);
    byte clustered = h[96]; icomp = h[97]; byte tcomp = h[98], ttype = h[99], minZ = h[100], maxZ = h[101];
    int zmax = Math.Min(MaxZoom, (int)maxZ);
    byte[] rootRaw = rootOff + rootLen <= h.Length ? Sub(h, rootOff, rootLen) : Get(rootOff, rootLen, false);
    List<E> root = Parse(Unz(rootRaw, icomp));
    byte[] meta = Gz(Unz(Get(metaOff, metaLen, false), icomp));

    Phase = "finding the tiles of this region";
    List<E> hits = new List<E>();
    for (int z = minZ; z <= zmax; z++) {
      long x0 = LonX(MinLon, z), x1 = LonX(MaxLon, z), y0 = LatY(MaxLat, z), y1 = LatY(MinLat, z);
      List<ulong> ids = new List<ulong>();
      for (long x = x0; x <= x1; x++) for (long y = y0; y <= y1; y++) ids.Add(TileId(z, x, y));
      ids.Sort();
      foreach (ulong id in ids) {
        if (Cancel) throw new Exception("cancelled");
        E e = Find(root, id, 0);
        if (e != null) { E o = new E(); o.Id = id; o.Off = e.Off; o.Len = e.Len; o.Run = 1; hits.Add(o); }
      }
    }
    hits.Sort(delegate (E a, E b) { return a.Id.CompareTo(b.Id); });
    Tiles = hits.Count;
    if (hits.Count == 0) throw new Exception("No map tiles found for this area");

    // Each distinct tile once, in the order it sits in the planet (clustered, so close tiles are next to each other).
    List<E> uniq = new List<E>(); Dictionary<ulong, ulong> newOff = new Dictionary<ulong, ulong>();
    List<E> bySrc = new List<E>(hits); bySrc.Sort(delegate (E a, E b) { return a.Off.CompareTo(b.Off); });
    ulong pos = 0;
    foreach (E e in bySrc) { if (newOff.ContainsKey(e.Off)) continue; newOff[e.Off] = pos; E u = new E(); u.Off = e.Off; u.Len = e.Len; u.Id = pos; uniq.Add(u); pos += e.Len; }
    ulong dataLen = pos;

    List<E> ents = new List<E>(); ulong addressed = 0;
    foreach (E e in hits) {
      ulong no = newOff[e.Off]; addressed++;
      E l = ents.Count > 0 ? ents[ents.Count - 1] : null;
      if (l != null && l.Id + l.Run == e.Id && l.Off == no) { l.Run++; continue; }
      E n = new E(); n.Id = e.Id; n.Off = no; n.Len = e.Len; n.Run = 1; ents.Add(n);
    }
    byte[] rootOut = Gz(Ser(ents, 0, ents.Count)); byte[] leaves = new byte[0];
    if (rootOut.Length > 16384 - 127) {
      int leafSize = 4096;
      while (true) {
        MemoryStream ms = new MemoryStream(); List<E> re = new List<E>();
        for (int i = 0; i < ents.Count; i += leafSize) {
          int c = Math.Min(leafSize, ents.Count - i); byte[] lf = Gz(Ser(ents, i, c));
          E r = new E(); r.Id = ents[i].Id; r.Off = (ulong)ms.Length; r.Len = (uint)lf.Length; r.Run = 0; re.Add(r); ms.Write(lf, 0, lf.Length);
        }
        rootOut = Gz(Ser(re, 0, re.Count));
        if (rootOut.Length <= 16384 - 127) { leaves = ms.ToArray(); break; }
        leafSize = (int)(leafSize * 1.2);
      }
    }

    // Byte ranges to fetch: neighbouring tiles are joined when the gap between them is small.
    List<Grp> grps = new List<Grp>();
    for (int i = 0; i < uniq.Count; i++) {
      E u = uniq[i]; Grp g = grps.Count > 0 ? grps[grps.Count - 1] : null;
      if (g != null && u.Off <= g.End + 32768 && u.Off + u.Len - g.Start <= 4 * 1048576) { g.End = Math.Max(g.End, u.Off + u.Len); g.Last = i; }
      else { g = new Grp(); g.Start = u.Off; g.End = u.Off + u.Len; g.First = i; g.Last = i; grps.Add(g); }
    }
    long span = 0; foreach (Grp g in grps) span += (long)(g.End - g.Start);
    Total = span;

    long hdrLen = 127, ro = hdrLen, mo = ro + rootOut.Length, lo2 = mo + meta.Length, dof = lo2 + leaves.Length;
    FileSize = dof + (long)dataLen;
    if (MeasureOnly) { Phase = "measured"; return; }

    double clon = (MinLon + MaxLon) / 2, clat = (MinLat + MaxLat) / 2;
    byte[] hd = new byte[127];
    byte[] mg = System.Text.Encoding.ASCII.GetBytes("PMTiles"); Array.Copy(mg, hd, 7); hd[7] = 3;
    W64(hd, 8, ro); W64(hd, 16, rootOut.Length); W64(hd, 24, mo); W64(hd, 32, meta.Length); W64(hd, 40, lo2); W64(hd, 48, leaves.Length);
    W64(hd, 56, dof); W64(hd, 64, (long)dataLen); W64(hd, 72, (long)addressed); W64(hd, 80, ents.Count); W64(hd, 88, uniq.Count);
    hd[96] = clustered; hd[97] = 2; hd[98] = tcomp; hd[99] = ttype; hd[100] = minZ; hd[101] = (byte)zmax;
    W32(hd, 102, E7(MinLon)); W32(hd, 106, E7(MinLat)); W32(hd, 110, E7(MaxLon)); W32(hd, 114, E7(MaxLat));
    hd[118] = (byte)Math.Min(zmax, 8); W32(hd, 119, E7(clon)); W32(hd, 123, E7(clat));

    Phase = "downloading";
    string part = OutPath + ".part";
    string dir = Path.GetDirectoryName(Path.GetFullPath(part)); if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
    object lk = new object();
    using (FileStream fs = new FileStream(part, FileMode.Create, FileAccess.Write, FileShare.Read)) {
      fs.SetLength(FileSize);
      fs.Write(hd, 0, hd.Length); fs.Write(rootOut, 0, rootOut.Length); fs.Write(meta, 0, meta.Length); fs.Write(leaves, 0, leaves.Length);
      int next = -1; Exception fail = null;
      ThreadStart work = delegate () {
        try {
          while (fail == null) {
            int gi = Interlocked.Increment(ref next); if (gi >= grps.Count) return;
            Grp g = grps[gi]; byte[] b = Get((long)(dataBase + (long)g.Start), (long)(g.End - g.Start), true);
            lock (lk) {
              for (int i = g.First; i <= g.Last; i++) { E u = uniq[i]; fs.Position = dof + (long)u.Id; fs.Write(b, (int)(u.Off - g.Start), (int)u.Len); }
            }
          }
        } catch (Exception e) { if (fail == null) fail = e; }
      };
      List<Thread> ts = new List<Thread>();
      for (int i = 0; i < Threads; i++) { Thread t = new Thread(work); t.IsBackground = true; t.Start(); ts.Add(t); }
      foreach (Thread t in ts) t.Join();
      if (fail != null) throw fail;
      if (Cancel) throw new Exception("cancelled");
    }
    if (File.Exists(OutPath)) File.Delete(OutPath);
    File.Move(part, OutPath);
    Phase = "done";
  }
  static byte[] Sub(byte[] b, long o, long n) { byte[] r = new byte[n]; Array.Copy(b, o, r, 0, n); return r; }
  static void W64(byte[] b, int o, long v) { Array.Copy(BitConverter.GetBytes((ulong)v), 0, b, o, 8); }
  static void W32(byte[] b, int o, int v) { Array.Copy(BitConverter.GetBytes(v), 0, b, o, 4); }
  static int E7(double d) { return (int)Math.Round(d * 10000000.0); }
}

// Finds places by name in a GeoNames country file (Maps\places\XX.txt), with no internet.
public static class PlaceFind {
  static string Fold(string s) {
    string d = s.Normalize(System.Text.NormalizationForm.FormD); System.Text.StringBuilder b = new System.Text.StringBuilder(d.Length);
    foreach (char c in d) if (System.Globalization.CharUnicodeInfo.GetUnicodeCategory(c) != System.Globalization.UnicodeCategory.NonSpacingMark) b.Append(c);
    return b.ToString().ToLowerInvariant();
  }
  public static List<string[]> Find(string file, string q, int max) {
    List<string[]> res = new List<string[]>(); q = Fold(q ?? "").Trim();
    if (q.Length < 2) return res;
    List<KeyValuePair<double, string[]>> top = new List<KeyValuePair<double, string[]>>();
    Comparison<KeyValuePair<double, string[]>> cmp = delegate (KeyValuePair<double, string[]> a, KeyValuePair<double, string[]> b) { return b.Key.CompareTo(a.Key); };
    foreach (string line in File.ReadLines(file)) {
      if (line.IndexOf(q, StringComparison.OrdinalIgnoreCase) < 0) continue;
      string[] f = line.Split('\t'); if (f.Length < 15) continue;
      string asc = f[2].ToLowerInvariant(); double s;
      if (asc == q) s = 100; else if (asc.StartsWith(q)) s = 60; else if (asc.Contains(" " + q)) s = 40; else if (asc.Contains(q)) s = 20; else if (Fold(f[3]).Contains(q)) s = 10; else continue;
      long pop = 0; long.TryParse(f[14], out pop);
      if (f[6] == "P") s += 15; else if (f[6] == "A") s += 6; else if (f[6] == "S") s += 4;
      if (f[7] == "PPLC" || f[7] == "PPLA" || f[7] == "ADM1") s += 10;
      s += Math.Log10(pop + 1) * 4;
      top.Add(new KeyValuePair<double, string[]>(s, new string[] { f[1], f[4], f[5], f[6], f[7], f[14] }));
      if (top.Count > 4000) { top.Sort(cmp); top.RemoveRange(max, top.Count - max); }
    }
    top.Sort(cmp);
    for (int i = 0; i < Math.Min(max, top.Count); i++) res.Add(top[i].Value);
    return res;
  }
}
'@
function Use-MapCode { if (-not ('PmExtract' -as [type])) { Add-Type -TypeDefinition $script:pk.mapCode } }
$script:pkWorker = [PowerShell]::Create()
[void]$script:pkWorker.AddScript({
  param($pk, $muxDir)
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'
  $UA = 'BugoutMux/1.0 (offline emergency kit)'
  $script:tc = @{}   # pages already fetched by this job (one listing serves many books); emptied when the next job starts
  $script:gh = @{}   # GitHub answers, kept 10 minutes: without an account it allows only 60 lookups an hour
  function Txt($u) { if (-not $script:tc.ContainsKey($u)) { $r = Invoke-WebRequest $u -UseBasicParsing -Headers @{ 'User-Agent' = $UA }; $script:tc[$u] = if ($r.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($r.Content) } else { $r.Content } }; $script:tc[$u] }
  function ShaOf($text, $name) { $m = [regex]::Match($text, "(?im)(?:SHA256 \($([regex]::Escape($name))\) = ([0-9a-f]{64})|^([0-9a-f]{64})\s+\*?(?:\S*/)?$([regex]::Escape($name))\s*$|^([0-9a-f]{64})\s*$)"); if ($m.Success) { $m.Groups[1].Value + $m.Groups[2].Value + $m.Groups[3].Value } }
  function SizeOf($u) { try { $q = [Net.HttpWebRequest]::Create($u); $q.Method = 'HEAD'; $q.UserAgent = $UA; $q.Timeout = 15000; $r = $q.GetResponse(); $n = $r.ContentLength; $r.Close(); [math]::Max(0, [double]$n) } catch { 0 } }
  function Hrefs($page) { [regex]::Matches((Txt $page), 'href="([^"]+)"') | ForEach-Object { $_.Groups[1].Value } }
  # Version order: every number counts as a number (3.0.21 is newer than 3.0.9).
  function VerKey($t) { [regex]::Replace("$t", '\d+', { param($m) $m.Value.PadLeft(14, '0') }) }
  function Latest($list, $re) { $list | Where-Object { $_ -match $re } | Sort-Object { VerKey $_ } | Select-Object -Last 1 }
  function GHLatest($repo, [switch]$Fresh) {
    $c = $script:gh[$repo]; if ($c -and -not $Fresh -and ((Get-Date) - $c.t).TotalMinutes -lt 10) { return $c.r }
    try { $r = Invoke-RestMethod "https://api.github.com/repos/$repo/releases/latest" -Headers @{ 'User-Agent' = $UA } }
    catch {
      $h = $_.Exception.Response
      if ($h -and [int]$h.StatusCode -in 403, 429 -and "$($h.Headers['X-RateLimit-Remaining'])" -eq '0') {
        $at = ([datetime]'1970-01-01').AddSeconds([double]$h.Headers['X-RateLimit-Reset']).ToLocalTime().AddMinutes(1).ToString('HH:mm')
        throw "GitHub allows 60 lookups an hour from one connection and they are used up. Try again after $at."
      }
      throw
    }
    $script:gh[$repo] = @{ t = (Get-Date); r = $r }; $r
  }
  function GH($repo, $re) { $a = (GHLatest $repo).assets | Where-Object name -match $re | Select-Object -First 1
                            if (-not $a) { throw "No download found in $repo" }; @{ url = $a.browser_download_url; name = $a.name; sha = $(if ($a.digest -match 'sha256:(\w+)') { $Matches[1] }); size = [double]$a.size } }
  # Write a small record whole or not at all (a drive pulled out mid-write must not empty it).
  function Write-Whole($f, $text) { New-Parent $f; [IO.File]::WriteAllText("$f.tmp", $text, (New-Object Text.UTF8Encoding $false)); Move-Item -LiteralPath "$f.tmp" $f -Force }
  function Save-Updates($checked) {
    $f = Join-Path $muxDir 'data\updates.json'
    if (-not $checked) { $checked = try { (Get-Content $f -Raw | ConvertFrom-Json).checked } catch { $null } }
    Write-Whole $f ([ordered]@{ checked = $checked; items = $pk.updates.Clone() } | ConvertTo-Json -Depth 5)
  }
  function Get-Matched($root, $match) { foreach ($alt in ($match -split '\|')) { $m = @(Get-ChildItem -Path (Join-Path $root $alt) -File -ErrorAction SilentlyContinue | Where-Object Name -notmatch '\.part$'); if ($m) { return , $m } }; , @() }
  function Test-WholeDir($f) { ($f.unzip -or $f.untar) -and -not $f.keep }
  function Get-AppVersionW($root) { $f = Join-Path $root 'Mux\bugout-mux.ps1'; if (Test-Path $f) { $m = Select-String -Path $f -Pattern "^\`$appVersion = '([\d\.]+)'" | Select-Object -First 1; if ($m) { return $m.Matches[0].Groups[1].Value } }; '0.0' }
  function New-Parent($path) { $d = Split-Path $path; if ($d -and -not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Force $d | Out-Null } }   # (fails on a drive root otherwise)
  # What to download for one file entry of a pack: the newest file, its checksum (when the publisher posts one) and size.
  function Resolve-Src($e) {
    $s = $e.src
    switch ($s.type) {
      'hf' { $meta = Invoke-RestMethod "https://huggingface.co/api/models/$($s.repo)/tree/main" -Headers @{ 'User-Agent' = $UA }; $x = $meta | Where-Object path -eq $s.file
             , @(@{ url = "https://huggingface.co/$($s.repo)/resolve/main/$($s.file)"; name = $s.file; sha = $x.lfs.oid; size = [double]$x.size }) }
      'kiwix' { $base = "https://download.kiwix.org/zim/$($s.dir)/"; $n = Latest (Hrefs $base) ('^' + [regex]::Escape($s.prefix) + '\d{4}-\d\d\.zim$')
                if (-not $n) { throw "No $($s.prefix) file found on download.kiwix.org" }
                , @(@{ url = $base + $n; name = $n; sha = (ShaOf (Txt ($base + $n + '.sha256')) $n); size = (SizeOf ($base + $n)) }) }
      'kiwix-tools' { $base = 'https://download.kiwix.org/release/kiwix-tools/'
                      $n = Hrefs $base | Where-Object { $_ -match $s.file } | Sort-Object { [version]([regex]::Match($_, $s.file).Groups[1].Value) } | Select-Object -Last 1
                      $sha = try { ShaOf (Txt ($base + $n + '.sha256')) $n } catch { $null }
                      , @(@{ url = $base + $n; name = $n; sha = $sha; size = (SizeOf ($base + $n)) }) }
      'github' { , @(GH $s.repo $s.asset) }
      'listing' { $h = Latest (Hrefs $s.page) $s.re; if (-not $h) { throw "No download link found on $($s.page)" }
                  $u = if ($h -match '^https?://') { $h } else { $s.base.TrimEnd('/') + '/' + $h.TrimStart('/') }; $n = Split-Path $u -Leaf
                  $sha = if ($s.sha) { try { ShaOf (Txt ($u + $s.sha)) $n } catch { $null } }
                  , @(@{ url = $u; name = $n; sha = $sha; size = (SizeOf $u) }) }
      'fedora' { $rel = 'https://download.fedoraproject.org/pub/fedora/linux/releases/'
                 $v = [regex]::Matches((Txt $rel), 'href="(\d+)/"') | ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object | Select-Object -Last 1
                 $dir = "$rel$v/KDE/x86_64/iso/"; $l = Txt $dir
                 $n = ([regex]::Match($l, 'href="(?:\./)?(Fedora-KDE[^"/]*\.iso)"')).Groups[1].Value; $ck = ([regex]::Match($l, 'href="(?:\./)?([^"/]*CHECKSUM)"')).Groups[1].Value
                 if (-not $n) { throw 'No Fedora KDE download found' }
                 , @(@{ url = $dir + $n; name = $n; sha = (ShaOf (Txt ($dir + $ck)) $n); size = (SizeOf ($dir + $n)) }) }
      'systemrescue' { $v = [regex]::Matches((Txt 'https://www.system-rescue.org/Download/'), 'systemrescue-([\d\.]+)-amd64\.iso') | ForEach-Object { $_.Groups[1].Value } | Sort-Object { [version]$_ } | Select-Object -Last 1
                       $u = "https://fastly-cdn.system-rescue.org/releases/$v/systemrescue-$v-amd64.iso"; $n = Split-Path $u -Leaf
                       , @(@{ url = $u; name = $n; sha = (ShaOf (Txt "$u.sha256") $n); size = (SizeOf $u) }) }
      'parts' { , @(foreach ($p in $s.parts) { @{ url = $s.url.Replace('{p}', $p); name = (Split-Path $e.path.Replace('{p}', $p) -Leaf); part = $p; sha = $null; size = 0 } }) }
      'ventoy-persistence' { , @(@{ special = 'persistence'; name = 'fedora.dat'; size = 4GB }) }
      'pmtiles' {
        # The newest daily OpenStreetMap build from Protomaps. Named by month: Updates offers a new map once a month.
        $all = Invoke-RestMethod 'https://build-metadata.protomaps.dev/builds.json' -Headers @{ 'User-Agent' = $UA }
        $b = @($all) | Where-Object { $_.key -match '^\d{8}\.pmtiles$' } | Sort-Object key | Select-Object -Last 1
        if (-not $b) { throw 'No map build found at Protomaps' }
        , @(@{ special = 'pmtiles'; url = "https://build.protomaps.com/$($b.key)"; name = "OpenStreetMap $($b.key.Substring(0, 4))-$($b.key.Substring(4, 2))"; sha = $null; size = [double]$s.size; bbox = @($s.bbox); maxzoom = [int]$s.maxzoom }) }
      default { $sha = $s.sha256; if (-not $sha -and $s.shaPage) { $sha = ([regex]::Match((Txt $s.shaPage), '(?is)SHA-?256.{0,200}?([0-9A-Fa-f]{64})')).Groups[1].Value }
                , @(@{ url = $s.url; name = (Split-Path $s.url -Leaf); sha = $sha; size = $(if ($s.size) { [double]$s.size } else { SizeOf $s.url }) }) }
    }
  }
  function Get-Dest($root, $e, $item) {
    if ($e.path.EndsWith('/')) { Join-Path $root ($e.path + $item.name) } else { Join-Path $root ($(if ($item.part) { $e.path.Replace('{p}', $item.part) } else { $e.path })) }
  }
  function Assert-Space($dest, $bytes) {
    $d = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($dest))
    if ($bytes -gt 0 -and $d.AvailableFreeSpace -lt $bytes + 512MB) { throw ("Not enough space on {0}: needs {1:N1} GB more" -f $d.Name, (($bytes + 512MB - $d.AvailableFreeSpace) / 1GB)) }
  }
  # What was downloaded into each root, by file entry (name, checksum, size): Updates compares it with the newest edition.
  function Get-Sources($root) { $f = "$root\Mux\data\sources.json"; $h = @{}; if (Test-Path $f) { try { (Get-Content $f -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value } } catch {} }; $h }
  function Save-Source($root, $key, $it) {
    $h = Get-Sources $root; $h[$key] = [ordered]@{ name = $it.name; sha = $it.sha; size = $it.size; date = (Get-Date -Format 'yyyy-MM-dd') }
    Write-Whole "$root\Mux\data\sources.json" ($h | ConvertTo-Json -Depth 4)
  }
  # SHA-256 of a local file, remembered by path, size and date (hashing a 20 GB model over USB takes minutes: only once).
  function Get-Sha($path) {
    $cf = Join-Path $muxDir 'data\hashes.json'; $h = @{}; if (Test-Path $cf) { try { (Get-Content $cf -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value } } catch {} }
    $i = Get-Item -LiteralPath $path; $k = "$($i.FullName)|$($i.Length)|$($i.LastWriteTimeUtc.Ticks)"
    if (-not $h[$k]) { $h[$k] = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash; New-Parent $cf; [IO.File]::WriteAllText($cf, ($h | ConvertTo-Json), (New-Object Text.UTF8Encoding $false)) }
    $h[$k]
  }
  # Programs that have a file or folder open (the library server, the AI) are stopped before it is replaced; the screen starts them again.
  function Close-Users($path, $dir) {
    $leaf = Split-Path $path -Leaf
    $ps = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and (($dir -and $_.ExecutablePath -like "$path\*") -or (-not $dir -and ($_.ExecutablePath -eq $path -or ($_.CommandLine -and $_.CommandLine.Contains($leaf))))) })
    # Only our own helpers are stopped. A program you have open (KeePassXC, VLC...) is never closed on you.
    $own = '^(kiwix-serve|llamafile|llama-server|adb)(\.exe)?$'
    $open = @($ps | Where-Object { $_.Name -notmatch $own -and ($dir -or $_.ExecutablePath -eq $path) } | ForEach-Object { $_.Name -replace '\.exe$', '' } | Select-Object -Unique)
    if ($open) { throw "$($open -join ', ') is open. Close it, then try again: nothing was changed." }
    $ps = @($ps | Where-Object { $_.Name -match $own })
    foreach ($x in $ps) { Stop-Process -Id $x.ProcessId -Force -ErrorAction SilentlyContinue }
    if ($ps) { Start-Sleep -Milliseconds 800; $pk.changed = $true }
  }
  # The version number in a name ("KeePassXC-2.8.0-x64" -> 2.8.0). Nothing when it has none.
  function VerIn($t) { $m = [regex]::Match(("$t" -replace '(?<=\d), ?(?=\d)', '.'), '\d+(\.\d+)+'); if ($m.Success -and $m.Value -match '[1-9]') { $m.Value } }
  function VerCmp($a, $b) {
    $x = @("$a".Split('.') | ForEach-Object { [double]$_ }); $y = @("$b".Split('.') | ForEach-Object { [double]$_ })
    for ($i = 0; $i -lt [math]::Max($x.Count, $y.Count); $i++) { $p = if ($i -lt $x.Count) { $x[$i] } else { 0 }; $q = if ($i -lt $y.Count) { $y[$i] } else { 0 }; if ($p -ne $q) { return $(if ($p -gt $q) { 1 } else { -1 }) } }
    0
  }
  # The version of an unpacked tool that was put here without a record (the drive builder): from its file or folder name, or the program itself.
  function Get-SeenVersion($f) {
    foreach ($c in $f.Name, $f.Directory.Name, $f.VersionInfo.FileVersion, $f.VersionInfo.ProductVersion) { $v = VerIn $c; if ($v) { return $v } }
    $j = Join-Path $f.DirectoryName 'version.json'; if (Test-Path -LiteralPath $j) { try { $v = VerIn (Get-Content -LiteralPath $j -Raw | ConvertFrom-Json).version; if ($v) { return $v } } catch {} }   # (a web app's own)
    if ($f.Name -eq 'kiwix-serve.exe') { try { return VerIn (@(& $f.FullName --version 2>$null)[0]) } catch {} }
  }
  # Is a newer edition of this file entry published? new / current / unknown (no record of what is here) / error.
  function Get-Stale($root, $e) {
    if ($e.src.type -in 'parts', 'ventoy-persistence') { return @{ state = 'current' } }   # a fixed book; your Fedora save file is never replaced
    try { $its = @(Resolve-Src $e) } catch { if ($e.optional) { return @{ state = 'current' } }; return @{ state = 'error'; msg = $_.Exception.Message } }
    $it = $its[0]; $rec = (Get-Sources $root)[$e.match]
    $have = Get-Matched $root $e.match   # (no @(): it would turn "none found" into one item)
    if ($e.unzip -or $e.untar) {
      if (-not $have.Count) { return @{ state = 'missing' } }   # not here at all: Storage adds it, Updates only refreshes
      if (-not $rec) {
        $pub = VerIn $it.name; $seen = if ($pub) { Get-SeenVersion $have[0] }
        if ($seen) { if ((VerCmp $pub $seen) -le 0) { return @{ state = 'current'; to = $it.name } }; return @{ state = 'new'; from = $seen; to = $it.name; items = $its; size = $it.size } }
        return @{ state = 'unknown'; from = ''; to = $it.name; items = $its; size = $it.size }
      }
      # Some tools are always published under the same name with no checksum: there, another size is another edition.
      if (-not $it.sha -and $rec.name -eq $it.name -and [double]$rec.size -gt 0 -and [double]$it.size -gt 0 -and [double]$rec.size -ne [double]$it.size) { return @{ state = 'new'; from = "$($rec.date)"; to = $it.name; items = $its; size = $it.size } }
      if ($rec.name -eq $it.name -and (-not $it.sha -or -not $rec.sha -or $rec.sha -eq $it.sha)) { return @{ state = 'current'; to = $it.name } }
      return @{ state = 'new'; from = $rec.name; to = $it.name; items = $its; size = $it.size }
    }
    if (-not $have.Count) { return @{ state = 'missing' } }
    if ($e.path.EndsWith('/')) {   # dated names (books, ISOs): newer = a name that is not here yet
      if ($have.Name -contains $it.name -or @($have | Where-Object { (VerKey $_.Name) -gt (VerKey $it.name) }).Count) { return @{ state = 'current'; to = $it.name } }   # never offer an older one
      return @{ state = 'new'; from = ($have.Name -join ', '); to = $it.name; items = $its; size = $it.size }
    }
    if ($e.src.type -eq 'pmtiles') {
      # A map cut from a monthly build: newer when the month changed.
      if ($rec.name -eq $it.name) { return @{ state = 'current'; to = $it.name } }
      return @{ state = $(if ($rec.name) { 'new' } else { 'unknown' }); from = "$($rec.name)"; to = $it.name; items = $its; size = $it.size }
    }
    $dest = Get-Dest $root $e $it
    if (-not (Test-Path -LiteralPath $dest)) { return @{ state = 'current'; to = $it.name } }   # you have another edition under another name (e.g. Bazzite deck): yours stays
    $len = (Get-Item -LiteralPath $dest).Length; $same = $null
    if ($it.sha) { $loc = if ($rec.sha -and [double]$rec.size -eq $len) { $rec.sha } else { Get-Sha $dest }; $same = $loc -eq $it.sha.ToUpper() -or $loc -eq $it.sha }
    elseif ($rec.name -and $rec.name -ne $it.name) { $same = $false }
    elseif ($it.size -gt 0) { $same = [double]$it.size -eq $len }
    elseif ($rec.name) { $same = $true }   # the publisher gives no checksum or size: the same name is the same edition
    if ($null -eq $same) { return @{ state = 'unknown'; from = ''; to = $it.name; items = $its; size = $it.size } }
    if ($same) { return @{ state = 'current'; to = $it.name } }
    @{ state = 'new'; from = $(if ($rec.name) { $rec.name } else { Split-Path $dest -Leaf }); to = $it.name; items = $its; size = $it.size }
  }
  function Test-PackUpdate($root, $p) {
    $r = @{ state = 'current'; from = @(); to = @(); size = 0; msg = '' }
    foreach ($e in $p.files) {
      $s = Get-Stale $root $e
      if ($s.state -eq 'error') { $r.msg = $s.msg; if ($r.state -eq 'current') { $r.state = 'error' } }
      elseif ($s.state -eq 'new') { $r.state = 'new'; if ($s.from) { $r.from += $s.from }; $r.to += $s.to; $r.size += [double]$s.size }
      elseif ($s.state -eq 'unknown' -and $r.state -in 'current', 'error') { $r.state = 'unknown'; $r.to += $s.to; $r.size += [double]$s.size }
    }
    $r.from = $r.from -join ', '; $r.to = $r.to -join ', '; $r
  }
  # Copy the app (not your data, settings or mesh app) from one copy to another: a newer PC install onto the drive, or back.
  function Copy-App($from, $to) {
    # (full paths: a bare "mesh" would also skip the Mesh folder note in the drive template)
    robocopy "$from\Mux" "$to\Mux" /E /R:1 /W:1 /NJH /NJS /NDL /NFL /XD "$from\Mux\data" "$from\Mux\mesh" /XF install.json manifest.sha256 mux.config.json servers.pid | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Could not copy the app to $to (is it full or read-only?)" }
    foreach ($f in 'AI\pick.ps1', 'AI\webui\kb.md') { if (Test-Path "$from\$f") { New-Parent "$to\$f"; Copy-Item "$from\$f" "$to\$f" -Force } }
  }
  # After the app on a drive was replaced: its launchers, folder notes and phone files too, and the checksum list of Check the drive.
  function Update-DriveFiles($j, $r) {
    Write-Launchers $r; Complete-Drive $j $r
    $mf = "$r\Mux\manifest.sha256"; if (-not (Test-Path $mf)) { return }
    $j.file = L 'updating the checksum list'
    $lines = foreach ($l in [IO.File]::ReadAllLines($mf)) {
      $h, $n, $p = $l -split ' ', 3; $f = Join-Path $r "$p"
      if ($p -match '^(Mux\\(?!mesh\\|meshcore\\|data\\)|AI\\(pick\.ps1|webui\\kb\.md|phone\\Ask-Bugout-knowledge\.txt)$|Bugout (Kit|Mux)\.cmd$|Install on this PC\.cmd$|(Bugout Kit|Install on this PC) \(Linux\)\.sh$)') {
        if (Test-Path -LiteralPath $f) { '{0} {1} {2}' -f (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash, (Get-Item -LiteralPath $f).Length, $p }
        elseif ($p -ne 'Bugout Mux.cmd') { $l }
      } else { $l }
    }
    Write-Whole $mf (($lines -join "`r`n") + "`r`n")
  }
  # The drive's checksum list (Check the drive) follows what an update or download changed, so a new edition is not reported as damage.
  # Only what this job wrote is listed again: every other line stays, so real damage still shows.
  function Sync-Manifest($r, $new, $gone, $dirs) {
    $mf = "$r\Mux\manifest.sha256"; if (-not (Test-Path -LiteralPath $mf)) { return }
    $cut = $r.TrimEnd('\').Length + 1; $rel = { param($p) [IO.Path]::GetFullPath($p).Substring($cut) }
    $out = @{}; foreach ($g in @($gone)) { if ($g) { $out[(& $rel $g)] = 1 } }
    $pre = @(foreach ($d in @($dirs)) { if ($d) { (& $rel $d).TrimEnd('\') + '\' } })
    $lines = @(foreach ($n in @($new)) { if ($n -and (Test-Path -LiteralPath $n.path)) { $p = & $rel $n.path; $out[$p] = 1
      $h = if ($n.sha) { "$($n.sha)".ToUpper() } else { (Get-FileHash -LiteralPath $n.path -Algorithm SHA256).Hash }; '{0} {1} {2}' -f $h, (Get-Item -LiteralPath $n.path -Force).Length, $p } })
    [Threading.Monitor]::Enter($pk.mfLock)
    try {
      $keep = @(foreach ($l in [IO.File]::ReadAllLines($mf)) { $p = ($l -split ' ', 3)[2]; if (-not $p -or $out[$p]) { continue }; $in = $false; foreach ($x in $pre) { if ($p.StartsWith($x, 'OrdinalIgnoreCase')) { $in = $true } }; if (-not $in) { $l } })
      Write-Whole $mf ((($keep + $lines) -join "`r`n") + "`r`n")
    } finally { [Threading.Monitor]::Exit($pk.mfLock) }
  }
  function Get-Url($j, $url, $dest, $sha, $base, $before = $null) {
    New-Parent $dest
    $part = "$dest.part"; $resumed = Test-Path -LiteralPath $part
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
      if ($pr.ExitCode -ne 0) { throw "Download failed (curl $($pr.ExitCode)): $($err.Trim()) Check the internet connection, then try again: it resumes where it stopped." }
      break
    }
    if ($sha) {
      $j.state = 'checking'
      $h = (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash
      $j.state = 'running'
      if ($h -ne $sha.ToUpper()) {
        Remove-Item -LiteralPath $part -Force
        if ($resumed) { Get-Url $j $url $dest $sha $base $before; return }   # half of it was an older edition: start over, once
        throw "Checksum did not match for $(Split-Path $dest -Leaf): the download was damaged and was deleted. Try again."
      }
    }
    if ($before) { & $before }
    Move-Item -LiteralPath $part $dest -Force
  }
  # Cut one region's map out of the planet. Progress counts the bytes fetched; a stop or a failure leaves nothing half-made.
  function Get-MapCut($j, $it, $dest, $base) {
    if (-not ('PmExtract' -as [type])) { Add-Type -TypeDefinition $pk.mapCode }
    $x = New-Object PmExtract
    $x.Url = $it.url; $x.OutPath = $dest; $x.UA = $UA; $x.MaxZoom = $(if ($it.maxzoom) { $it.maxzoom } else { 15 })
    $x.MinLon = $it.bbox[0]; $x.MinLat = $it.bbox[1]; $x.MaxLon = $it.bbox[2]; $x.MaxLat = $it.bbox[3]
    $est = [double]$it.size; $x.Start()
    while (-not $x.Finished) {
      Start-Sleep -Milliseconds 400
      if ($pk.cancel) { $x.Cancel = $true }
      if ($x.Total -gt 0 -and $est -ne $x.Total) { $j.total = [math]::Max(0, $j.total - $est) + $x.Total; $est = [double]$x.Total }
      $j.done = $base + $x.Done
      $j.file = $(if ($x.Phase -eq 'downloading') { "$($it.name) map" } else { "$($it.name) map: $($x.Phase)" })
    }
    if ($x.Error) { if ($x.Error -eq 'cancelled' -or $pk.cancel) { throw 'cancelled' }; throw "Map download failed: $($x.Error). Check the internet connection, then try again." }
    $it.size = $est
  }
  function Copy-Big($j, $from, $dest, $base) {
    New-Parent $dest
    $part = "$dest.part"; $in = [IO.File]::OpenRead($from); $out = [IO.File]::Create($part); $buf = New-Object byte[] (4MB); $n = 0
    try { while (($r = $in.Read($buf, 0, $buf.Length)) -gt 0) { if ($pk.cancel) { throw 'cancelled' }; $out.Write($buf, 0, $r); $n += $r; $j.done = $base + $n } }
    finally { $in.Close(); $out.Close() }
    if ((Get-Item -LiteralPath $part).Length -ne (Get-Item -LiteralPath $from).Length) { Remove-Item -LiteralPath $part -Force; throw "Copy of $(Split-Path $from -Leaf) came out the wrong size: the drive may be failing." }
    Move-Item -LiteralPath $part $dest -Force
  }
  # Unpack an archive. Whole folder: the folder is replaced by the archive's contents (one top folder is unwrapped only with flatten).
  # keep: only the files whose names match go into the folder, which keeps its other files (ISO\Rescue, the firmware folder).
  function Expand-Pack($arc, $dir, $e, $root) {
    $tmp = "$dir.unpack"; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $tmp | Out-Null
    try {
    if ($e.untar) { & tar.exe -xf $arc -C $tmp; if ($LASTEXITCODE) { throw "Could not unpack $(Split-Path $arc -Leaf)" } } else { Expand-Archive -LiteralPath $arc -DestinationPath $tmp -Force }
    if ($e.keep) {
      New-Item -ItemType Directory -Force $dir | Out-Null
      $new = @(Get-ChildItem $tmp -Recurse -File | Where-Object Name -match $e.keep)
      if (-not $new) { throw "Nothing usable inside $(Split-Path $arc -Leaf)" }
      $old = Get-Matched $root $e.match; $old | Where-Object { $new.Name -notcontains $_.Name } | Remove-Item -Force   # older versions
      $new | Copy-Item -Destination $dir -Force
      foreach ($o in $old) { [void]$mfGone.Add($o.FullName) }; foreach ($n in $new) { [void]$mfNew.Add(@{ path = (Join-Path $dir $n.Name) }) }
    } else {
      $top = @(Get-ChildItem $tmp); $src = if ($e.flatten -and $top.Count -eq 1 -and $top[0].PSIsContainer) { $top[0].FullName } else { $tmp }
      if (Test-Path $dir) { Close-Users $dir $true; Remove-Item $dir -Recurse -Force; if (Test-Path $dir) { throw "Could not replace $dir (a program from it is still open?)" } }
      New-Parent $dir
      Move-Item $src $dir
      [void]$mfDirs.Add($dir); Get-ChildItem $dir -Recurse -File -Force | ForEach-Object { [void]$mfNew.Add(@{ path = $_.FullName }) }
    }
    Remove-Item -LiteralPath $arc -Force
    } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
  }
  # An older copy of the same book (different date) is removed once the new one is in place.
  function Drop-Older($root, $e, $keep) {
    if ($e.unzip -or $e.untar -or -not $e.path.EndsWith('/')) { return }
    $old = Get-Matched $root $e.match; $old | Where-Object { $_.Name -ne $keep } | ForEach-Object { [void]$pk.drop.Add($_.FullName); [void]$mfGone.Add($_.FullName) }
  }
  # Fedora's save file (keeps your files between boots): Ventoy's 4 GB ext4 image, unpacked with 7-Zip.
  function Get-Persistence($j, $root, $dest) {
    $tmp = Join-Path $env:TEMP "bugout-persist-$PID"; New-Item -ItemType Directory -Force $tmp | Out-Null
    try {
      Get-Url $j 'https://www.7-zip.org/a/7zr.exe' "$tmp\7zr.exe" $null 0
      Get-Url $j 'https://github.com/ventoy/backend/releases/download/v5.0/images.zip' "$tmp\images.zip" $null 0
      Expand-Archive "$tmp\images.zip" "$tmp\img" -Force
      $img = Get-ChildItem "$tmp\img" -Recurse -Filter 'persistence_ext4_4GB_vtoycow.dat.7z' | Select-Object -First 1
      if (-not $img) { throw 'The Fedora save-file image was not in the Ventoy download.' }
      Assert-Space $dest 4GB
      & "$tmp\7zr.exe" e $img.FullName "-o$tmp\out" -y | Out-Null
      New-Parent $dest
      Move-Item "$tmp\out\persistence_ext4_4GB_vtoycow.dat" $dest -Force
    } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
  }

  # ---- finishing a drive: the launchers, folder notes, guide PDFs and the boot menu ----
  function Test-VentoyDisk($r) { $n = (Get-Partition -DriveLetter $r.Substring(0, 1) -ErrorAction SilentlyContinue).DiskNumber; [bool]($null -ne $n -and (Get-Partition -DiskNumber $n | Get-Volume -ErrorAction SilentlyContinue | Where-Object FileSystemLabel -eq 'VTOYEFI')) }
  function Write-IfChanged($path, $text) { if (-not (Test-Path -LiteralPath $path) -or [IO.File]::ReadAllText($path) -ne $text) { $dd = Split-Path $path; if (-not (Test-Path -LiteralPath $dd)) { New-Item -ItemType Directory -Force $dd | Out-Null }; [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding $false)) } }
  function Write-Launchers($r) {
    Remove-Item "$r\Mux\Bugout Kit.cmd", "$r\Mux\Bugout Mux.cmd", "$r\Bugout Mux.cmd", "$r\Mux\Install on this PC.cmd" -Force -ErrorAction SilentlyContinue   # Bugout Mux.cmd: the name before 2026.12.16
    Write-IfChanged "$r\Bugout Kit.cmd" "@echo off`r`ntitle Bugout Kit - keep this window open`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0Mux\bugout-mux.ps1`" %*`r`nif errorlevel 1 pause`r`n"
    # The same for Linux, when this copy has that part (Mux\linux).
    foreach ($x in @(@('drive.sh', 'Bugout Kit (Linux).sh'), @('install.sh', 'Install on this PC (Linux).sh'))) { $sh = "$r\Mux\linux\$($x[0])"; if (Test-Path -LiteralPath $sh) { Write-IfChanged "$r\$($x[1])" ([IO.File]::ReadAllText($sh)) } }
    Write-IfChanged "$r\Install on this PC.cmd" "@echo off`r`nrem Install Bugout Kit on this PC (Companion, Pocket or Full copy). No admin rights needed.`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0Mux\install-bugout.ps1`" %*`r`n"
  }
  function Set-DriveApp($r) {
    # The app itself, and the two launchers at the top of the drive. Nothing else on the drive is touched.
    robocopy $muxDir "$r\Mux" /E /R:1 /W:1 /NJH /NJS /NDL /NFL /XD data /XF install.json manifest.sha256 mux.config.json | Out-Null
    New-Item -ItemType Directory -Force "$r\AI\models", "$r\AI\webui", "$r\Knowledge", "$r\Documents" | Out-Null
    $src = Split-Path $muxDir
    foreach ($f in 'AI\pick.ps1', 'AI\webui\kb.md') { $s2 = Join-Path $src $f; if (Test-Path $s2) { Copy-Item $s2 (Join-Path $r $f) -Force } }
    Write-Launchers $r
    if (-not (Test-Path "$r\Mux\bugout-mux.ps1")) { throw "Could not write to $r (is it read-only or full?)" }
  }
  function Complete-Drive($j, $r) {
    $j.file = L 'finishing the drive'
    $mc = "$r\Mux\mux.config.json"
    $conf = if (Test-Path $mc) { Get-Content $mc -Raw | ConvertFrom-Json } else { $null }
    $title = if ($conf.title) { $conf.title } elseif ($j.title) { $j.title } else { 'Bugout Disk' }
    $emg = if ($conf.emergency) { $conf.emergency } elseif ($j.emergency) { $j.emergency } else { '911' }
    if (-not $conf) { Write-IfChanged $mc (@{ title = $title; emergency = $emg; country = $j.country } | ConvertTo-Json) }
    $d = [IO.DriveInfo]::new("$r\")
    $vars = @{ '{{TITLE}}' = $title; '{{VAULT}}' = (($title -replace "'s Bugout Disk$", '' -replace '[^\w\-]', '') + '-Vault').TrimStart('-'); '{{LABEL}}' = $d.VolumeLabel
               '{{DRIVE_DESC}}' = ('{0:N0} GB drive' -f ($d.TotalSize / 1GB)); '{{EMERGENCY}}' = $emg; '{{MAP_REGION}}' = 'your region'; '{{BUILT}}' = (Get-Date -Format 'MMMM yyyy') }
    if ($vars['{{VAULT}}'] -eq '-Vault' -or $title -eq 'Bugout Disk') { $vars['{{VAULT}}'] = 'Bugout-Vault' }
    # The app rewrites only files it wrote itself and nobody changed since (Mux\data\made-by-app.json).
    # Files from the developer builder, or ones you edited, are left alone; missing ones are added.
    $recF = "$r\Mux\data\made-by-app.json"; $rec = @{}
    if (Test-Path $recF) { (Get-Content $recF -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $rec[$_.Name] = $_.Value } }
    $hashOf = { param($f) (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash }
    $mayWrite = { param($rel) $f = Join-Path $r $rel; (-not (Test-Path -LiteralPath $f)) -or ($rec[$rel] -and (& $hashOf $f) -eq $rec[$rel]) -or ($rel -eq 'AI\webui\kb.md' -and [IO.File]::ReadAllText($f).Contains('{{LABEL}}')) }   # kb.md: Set-DriveApp just copied it with its blanks
    $tpl = Join-Path $muxDir 'template\drive'
    if (Test-Path $tpl) {
      # Folder notes, Ask Bugout launchers, phone setup: the same files the developer builder puts on a drive, with this drive's details.
      Get-ChildItem $tpl -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($tpl.Length + 1); $dest = Join-Path $r $rel
        if (-not (& $mayWrite $rel)) { return }
        if ($_.Extension -in '.md', '.txt', '.html', '.json', '.ps1', '.cmd', '.sh') {
          $t = [IO.File]::ReadAllText($_.FullName); foreach ($v in $vars.Keys) { $t = $t.Replace($v, $vars[$v]) }
          if ($_.Extension -eq '.sh') { $t = $t.Replace("`r`n", "`n") }
          Write-IfChanged $dest ($t.Replace('Vault\Bugout-Vault.kdbx', "Vault\$($vars['{{VAULT}}']).kdbx"))
        } else { New-Parent $dest; Copy-Item -LiteralPath $_.FullName $dest -Force }
        $rec[$rel] = & $hashOf $dest
      }
      if (Test-Path "$r\AI\webui\kb.md") { New-Item -ItemType Directory -Force "$r\AI\phone" | Out-Null; Copy-Item "$r\AI\webui\kb.md" "$r\AI\phone\Ask-Bugout-knowledge.txt" -Force }
    }
    # The printable guide and cheat sheet, made by Microsoft Edge (only when missing, or older than the app's guide).
    $gt = Join-Path $muxDir 'template\guide'
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ((Test-Path $gt) -and $edge) {
      $tmpG = Join-Path $env:TEMP "bugout-guide-$PID"; New-Item -ItemType Directory -Force $tmpG | Out-Null
      foreach ($g in @(@('guide.html', "$title - Guide.pdf"), @('cheatsheet.html', "$title - Cheat Sheet.pdf"))) {
        $out = Join-Path $r $g[1]; $srcG = Join-Path $gt $g[0]; $kind = ($g[1] -split ' - ')[-1]
        if (-not (Test-Path $srcG)) { continue }
        if (Test-Path -LiteralPath $out) { if (-not $rec[$g[1]] -or (Get-Item -LiteralPath $out).LastWriteTime -gt (Get-Item $srcG).LastWriteTime) { continue } }
        elseif (Get-ChildItem $r -Filter "* - $kind" -File -ErrorAction SilentlyContinue) { continue }   # the drive already has its own guide
        $t = [IO.File]::ReadAllText($srcG); foreach ($v in $vars.Keys) { $t = $t.Replace($v, $vars[$v]) }
        [IO.File]::WriteAllText("$tmpG\$($g[0])", $t, (New-Object Text.UTF8Encoding $false))
        $pr = Start-Process $edge -ArgumentList @('--headless=new', '--disable-gpu', '--no-pdf-header-footer', "`"--user-data-dir=$tmpG\edge`"", "`"--print-to-pdf=$out`"", ("file:///" + ("$tmpG\$($g[0])" -replace '\\', '/'))) -WindowStyle Hidden -PassThru
        [void]$pr.WaitForExit(60000)
        if (Test-Path -LiteralPath $out) { $rec[$g[1]] = & $hashOf $out }
      }
      Remove-Item $tmpG -Recurse -Force -ErrorAction SilentlyContinue
    }
    # Boot menu (bootable drives): friendly names for the ISOs, only look in ISO\, Fedora's save file. Your own entries are kept.
    if (Test-VentoyDisk $r) {
      $names = [ordered]@{ 'Fedora-KDE' = 'Fedora KDE  (pocket PC - saves your files)'; 'bazzite' = 'Bazzite  (gaming Linux)'; 'HBCD_PE' = "Hiren's BootCD PE  (Windows rescue desktop)"
        'Win1' = 'Windows installer  (repair / reinstall)'; 'rescuezilla' = 'Rescuezilla  (back up / clone a whole drive)'; 'systemrescue' = 'SystemRescue  (recover files & partitions)'
        'memtest' = 'Memtest86+  (test RAM)'; 'mt86plus' = 'Memtest86+  (test RAM)'; 'shredos' = 'ShredOS  (PERMANENTLY wipe a drive)' }
      $vf = "$r\ventoy\ventoy.json"
      $vj = if (Test-Path $vf) { Get-Content $vf -Raw | ConvertFrom-Json } else { $null }
      $out = [ordered]@{}; if ($vj) { $vj.PSObject.Properties | ForEach-Object { $out[$_.Name] = $_.Value } }   # your settings stay
      if (-not $out.Contains('control')) { $out.control = @(@{ VTOY_DEFAULT_SEARCH_ROOT = '/ISO' }, @{ VTOY_FILT_DOT_UNDERSCORE_FILE = '1' }) }
      $isos = @(Get-ChildItem "$r\ISO" -Recurse -Filter *.iso -ErrorAction SilentlyContinue | Where-Object FullName -notmatch '\.unpack\\' | ForEach-Object { '/' + $_.FullName.Substring($r.Length + 1).Replace('\', '/') })
      $alias = @($vj.menu_alias | Where-Object { $_ -and ((Test-Path -LiteralPath ($r + $_.image)) -or $_.image -match '/Win1[^/]*\.iso$') })   # yours stay (and the Windows entry for the ISO you add by hand)
      foreach ($i in $isos) { if ($alias.image -contains $i) { continue }; $leaf = Split-Path $i -Leaf; foreach ($k in $names.Keys) { if ($leaf -match "^$k") { $alias += [pscustomobject]@{ image = $i; alias = $names[$k] }; break } } }
      $fed = $isos | Where-Object { (Split-Path $_ -Leaf) -match '^Fedora' } | Select-Object -Last 1
      $out.menu_alias = $alias
      $pers = @($out['persistence'] | Where-Object { $_ -and (Test-Path -LiteralPath ($r + $_.image)) })
      if ($fed -and (Test-Path "$r\persistence\fedora.dat") -and -not ($pers.backend -contains '/persistence/fedora.dat')) { $pers += [pscustomobject][ordered]@{ image = $fed; backend = '/persistence/fedora.dat'; autosel = 1; timeout = 10 } }
      if ($pers) { $out.persistence = $pers } elseif ($out.Contains('persistence')) { $out.Remove('persistence') }
      $new = $out | ConvertTo-Json -Depth 8
      if (-not $vj -or (($vj | ConvertTo-Json -Depth 8) -ne $new)) { Write-IfChanged $vf $new }
    }
    if ($rec.Count) { Write-IfChanged $recF ($rec | ConvertTo-Json) }
  }
  function L($en) { $en }
  # Make a USB drive bootable: get Ventoy (here, as you), then Windows asks you to allow the one step that needs admin rights.
  function Set-Bootable($j) {
    $a = GH 'ventoy/Ventoy' '^ventoy-[\d\.]+-windows\.zip$'
    $tmp = Join-Path $env:TEMP 'bugout-ventoy'; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $tmp | Out-Null
    $j.file = $a.name; $j.total = $a.size
    Get-Url $j $a.url "$tmp\$($a.name)" $a.sha 0
    Expand-Archive "$tmp\$($a.name)" "$tmp\v" -Force
    $exe = Get-ChildItem "$tmp\v" -Recurse -Filter 'Ventoy2Disk.exe' | Where-Object { $_.DirectoryName -notmatch 'altexe' } | Select-Object -First 1
    if (-not $exe) { throw 'Ventoy2Disk.exe was not in the Ventoy download.' }
    $j.state = 'running'; $j.file = L 'waiting for you to allow it (Windows will ask)'
    $res = "$tmp\result.json"
    try { $pr = Start-Process powershell -Verb RunAs -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$muxDir\make-bootable.ps1`" -DiskNumber $($j.disk) -Letter $($j.root) -Ventoy `"$($exe.FullName)`" -Result `"$res`"" }
    catch { throw 'Windows asked for permission and it was not given: nothing was changed on the drive.' }
    $j.file = L 'installing the boot menu (the drive is being erased)'
    $pr.WaitForExit()
    $r = if (Test-Path $res) { Get-Content $res -Raw | ConvertFrom-Json } else { $null }
    if (-not $r.ok) { throw "Making the drive bootable failed: $(if ($r.msg) { $r.msg } else { 'no result (the window was closed?)' })" }
    $j.root = $r.letter
  }

  while ($true) {
    $j = $null
    for ($i = 0; $i -lt $pk.jobs.Count; $i++) { if ($pk.jobs[$i].state -eq 'queued') { $j = $pk.jobs[$i]; break } }
    if (-not $j) { $pk.cancel = $false; Start-Sleep -Milliseconds 500; continue }
    $mfNew = [Collections.ArrayList]@(); $mfGone = [Collections.ArrayList]@(); $mfDirs = [Collections.ArrayList]@()   # what this job changes, for the drive's checksum list
    $j.state = 'running'; $script:tc.Clear()   # look the pages up again: they may have changed since the last job
    try {
      $p = $j.spec | ConvertFrom-Json
      if ($j.kind -eq 'install') {
        # This PC has no copy of the app yet: install the small app first (same as "Install on this PC", Companion).
        $j.file = 'Bugout Kit'
        $pr = Start-Process powershell -WindowStyle Hidden -PassThru -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$muxDir\install-bugout.ps1`" -Mode Companion -Yes -Path `"$($j.root)`""
        if (-not (Test-Path "$($j.root)\Mux\install.json")) { throw 'Could not install the app on this PC.' }
      } elseif ($j.kind -in 'prepare', 'bootable') {
        # Turn a USB drive into a Bugout drive: the app, its launchers and empty folders (bootable: Ventoy first, which erases it).
        if ($j.kind -eq 'bootable') { Set-Bootable $j }
        $j.file = $j.root; Set-DriveApp $j.root; Complete-Drive $j $j.root
      } elseif ($j.kind -eq 'extras') {
        Complete-Drive $j $j.root
      } elseif ($j.kind -eq 'check') {
        # Look up the newest edition of each installed pack, the pack list and the app. Nothing is downloaded.
        # The old results stay until the new ones are complete (stopped or no internet: nothing is lost).
        $u = [hashtable]::Synchronized(@{ _drive = "$($j.driveId)" }); $catText = $null; $n = 0
        # The app first: it matters most, and GitHub may stop answering after many lookups.
        if ($j.appRepo) {
          try { $rel = GHLatest $j.appRepo -Fresh
                $a = $rel.assets | Where-Object name -eq 'BugoutMux-Windows.zip' | Select-Object -First 1; $v = $rel.tag_name -replace '^v', ''
                $mine = @($pk.app, $(if ($j.pcRoot) { Get-AppVersionW $j.pcRoot }), $(if ($j.driveRoot) { Get-AppVersionW $j.driveRoot })) | Where-Object { $_ } | Sort-Object { [version]$_ } | Select-Object -Last 1
                if (-not $a -or $v -notmatch '^\d+\.\d+(\.\d+)*$') { $u['_app'] = @{ state = 'none' } }
                else { $u['_app'] = @{ state = $(if ([version]$v -gt [version]$mine) { 'new' } else { 'current' }); to = $v; url = $a.browser_download_url; sha = $(if ($a.digest -match 'sha256:(\w+)') { $Matches[1] }); size = [double]$a.size } } }
          catch { $u['_app'] = @{ state = $(if ("$_" -match '404|Not Found') { 'none' } else { 'error' }); msg = $_.Exception.Message } }
        }
        $lst = $j.list | ConvertFrom-Json   # (assign first: Windows PowerShell hands a JSON list over as one item)
        foreach ($x in $lst) {
          if ($pk.cancel) { throw 'cancelled' }
          $j.file = "$($x.p.id) ($($x.t))"; $u["$($x.p.id)@$($x.t)"] = Test-PackUpdate $x.root $x.p; $j.done = ++$n
        }
        if ($j.catalogUrl) {
          $txt = $null
          try { $txt = Txt $j.catalogUrl; $c = $txt | ConvertFrom-Json
                $st = if ("$($c.version)" -gt $pk.catVer) { if ($c.app -and [version]$c.app -gt [version]$pk.app) { 'needsapp' } else { 'new' } } else { 'current' }
                if ($st -eq 'new') { $catText = $txt }
                $u['_catalog'] = @{ state = $st; from = $pk.catVer; to = "$($c.version)"; app = "$($c.app)" } }
          catch { $u['_catalog'] = @{ state = $(if ("$_" -match '404|Not Found') { 'none' } else { 'error' }); msg = $_.Exception.Message } }
        }
        $seen = @($u.Keys | Where-Object { $_ -ne '_drive' }); $failed = @($seen | Where-Object { $u[$_].state -eq 'error' })
        if ($seen.Count -and $failed.Count -eq $seen.Count) { throw "Nothing could be checked: $($u[$failed[0]].msg)" }
        $pk.catText = $catText; $pk.updates = $u
        $nf = Join-Path $muxDir 'data\catalog.next.json'; if ($txt -and $u['_catalog'].state -in 'new', 'needsapp') { Write-Whole $nf $txt } else { Remove-Item $nf -Force -ErrorAction SilentlyContinue }
        Save-Updates (Get-Date -Format 'yyyy-MM-ddTHH:mm')
      } elseif ($j.kind -eq 'phone') {
        # Set up the phone over USB: install the apps, let Bugout Kit read the drive, copy the pocket pack.
        $adb = $j.adb; $s = $j.serial; $warn = @()
        $apks = $j.apks | ConvertFrom-Json; $files = $j.files | ConvertFrom-Json   # (assign first: one JSON list = one item otherwise)
        foreach ($a in @($apks)) {
          if ($pk.cancel) { throw 'cancelled' }
          $j.file = "installing $(Split-Path $a -Leaf)"
          $r = (& $adb -s $s install -r -g $a 2>&1 | ForEach-Object { "$_" }) -join ' '
          if ($r -notmatch 'Success') { $warn += "$(Split-Path $a -Leaf): $($r.Trim())" }
        }
        & $adb -s $s shell appops set --uid io.github.muxumuscode.bugoutmux MANAGE_EXTERNAL_STORAGE allow 2>&1 | Out-Null
        & $adb -s $s shell appops set --uid me.zhanghai.android.files MANAGE_EXTERNAL_STORAGE allow 2>&1 | Out-Null
        if (@($files).Count) {
          & $adb -s $s shell mkdir -p $j.dst 2>&1 | Out-Null
          if ($j.ai) {   # the phone's best pocket AI changed: remove the other one (they are big)
            (& $adb -s $s shell "ls $($j.dst)" 2>&1 | ForEach-Object { "$_".Trim() }) | Where-Object { $_ -match '^[\w\.\-]+\.gguf$' -and $_ -ne $j.ai } | ForEach-Object { & $adb -s $s shell rm "$($j.dst)/$_" 2>&1 | Out-Null }
          }
          $base = 0
          foreach ($f in @($files)) {
            $leaf = Split-Path $f.src -Leaf; $j.file = $leaf
            $psi = New-Object Diagnostics.ProcessStartInfo $adb; $psi.Arguments = "-s $s push `"$($f.src)`" `"$($j.dst)/$leaf`""; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
            $pr = [Diagnostics.Process]::Start($psi); $t = 0
            while (-not $pr.WaitForExit(500)) {
              if ($pk.cancel) { $pr.Kill(); throw 'cancelled' }
              if ((++$t % 6 -eq 0) -and $leaf -match '^[\w\.\-]+$') { $n = "$(& $adb -s $s shell "stat -c %s $($j.dst)/$leaf" 2>&1)".Trim(); if ($n -match '^\d+$') { $j.done = $base + [double]$n } }   # (names with spaces: no progress, still copied)
            }
            $e = $pr.StandardError.ReadToEnd() + $pr.StandardOutput.ReadToEnd()
            if ($pr.ExitCode -ne 0) { throw "Copy of $leaf to the phone failed: $($e.Trim()) Check the cable and that the phone is unlocked, then try again." }
            $base += $f.size; $j.done = $base
          }
        }
        if ($warn) { $j.msg = "Not installed: $($warn -join '; ')" }
      } elseif ($j.kind -eq 'reader') {
        # Update my reader: the card pack to the reader's waiting folder. The reader checks it and changes its cards.
        . (Join-Path $muxDir 'reader-cards.ps1')
        $cp = Get-CardPack $j.web; $j.total = [double]($cp.files | Measure-Object bytes -Sum).Sum; $j.ver = $cp.version
        $tick = { param($n, $name) if ($pk.cancel) { throw 'cancelled' }; $j.done = [double]$n; $j.file = $name }
        if ($j.how -eq 'usb') { [void](Send-CardsToPort $j.web $j.to $cp $tick) } else { Send-CardsToFolder $j.web $j.to $cp $tick }
      } elseif ($j.kind -eq 'appcopy') {
        $j.file = "$($j.from) -> $($j.root)"; Copy-App $j.from $j.root; if ($j.target -eq 'drive') { Update-DriveFiles $j $j.root }
      } elseif ($j.kind -eq 'appupdate') {
        # The newest app from the project's GitHub release, checked against GitHub's SHA-256, then copied over this app (your data stays).
        $tmp = Join-Path $env:TEMP "bugout-app-$PID"; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $tmp | Out-Null
        try {
          if (-not $j.sha) { throw 'The release has no checksum: not installed.' }
          $j.file = 'BugoutMux-Windows.zip'; Get-Url $j $j.url "$tmp\app.zip" $j.sha 0
          Expand-Archive "$tmp\app.zip" "$tmp\x" -Force
          $src = Get-ChildItem "$tmp\x" -Recurse -Filter 'bugout-mux.ps1' | Where-Object { $_.Directory.Name -eq 'Mux' } | Select-Object -First 1
          if (-not $src) { throw 'The download does not contain the app.' }
          Copy-App (Split-Path $src.DirectoryName) $j.root; if ($j.target -eq 'drive') { Update-DriveFiles $j $j.root }
        } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
      } elseif ($j.kind -eq 'copy') {
        $items = foreach ($e in $p.files) {
          $g = if (Test-WholeDir $e) { if ((Get-Matched $j.from $e.match).Count) { Get-ChildItem (Join-Path $j.from $e.path) -Recurse -File } } else { Get-Matched $j.from $e.match }   # a program folder: all of it
          foreach ($f in @($g | Where-Object { $_ -and $_.Name -notmatch '\.part$' })) { @{ e = $e; f = $f } } }
        $j.total = [double](($items | ForEach-Object { $_.f.Length } | Measure-Object -Sum).Sum)
        Assert-Space $j.root $j.total
        $base = 0
        foreach ($it in $items) {
          $rel = $it.f.FullName.Substring($j.from.TrimEnd('\').Length + 1); $dest = Join-Path $j.root $rel; $j.file = $it.f.Name
          if (-not ((Test-Path -LiteralPath $dest) -and (Get-Item -LiteralPath $dest).Length -eq $it.f.Length)) { Copy-Big $j $it.f.FullName $dest $base; $cs = (Get-Sources $j.from)[$it.e.match]; [void]$mfNew.Add(@{ path = $dest; sha = $(if ($cs.name -eq $it.f.Name -and [double]$cs.size -eq $it.f.Length) { $cs.sha }) }) }
          foreach ($sx in '.safety.json', '.safety-phone.json') { if (Test-Path -LiteralPath "$($it.f.FullName)$sx") { Copy-Item -LiteralPath "$($it.f.FullName)$sx" "$dest$sx" -Force } }   # its safety-test results travel with it
          $src0 = (Get-Sources $j.from)[$it.e.match]; if ($src0) { Save-Source $j.root $it.e.match $src0 }   # and the record of which edition it is
          Drop-Older $j.root $it.e $it.f.Name
          $base += $it.f.Length; $j.done = $base
        }
      } else {
        $plan = @(); $skipped = @(); $upd = $j.kind -eq 'update'
        foreach ($e in $p.files) {
          if ($upd) {
            # Updating: only the files that have a newer edition (or, when asked, the ones with no record of their edition).
            $st = Get-Stale $j.root $e
            if ($st.state -eq 'new' -or ($j.force -and $st.state -eq 'unknown')) { foreach ($it in $st.items) { $plan += @{ e = $e; it = $it; replace = $true } } }
            elseif ($st.state -eq 'error') { $skipped += (Split-Path $e.path -Leaf) }
            continue
          }
          if ($e.src.type -ne 'parts' -and (Get-Matched $j.root $e.match).Count) { continue }   # this part is already here
          try { foreach ($it in (Resolve-Src $e)) { $plan += @{ e = $e; it = $it } } }
          catch { if ($e.optional) { $skipped += (Split-Path $e.path -Leaf) } else { throw } }
        }
        $known = [double](($plan | ForEach-Object { $_.it.size } | Measure-Object -Sum).Sum); if ($known -gt 0) { $j.total = $known }
        Assert-Space $j.root $j.total
        $base = 0
        foreach ($x in $plan) {
          $e = $x.e; $it = $x.it; $j.file = $it.name; $dest = $null
          if ($it.special -eq 'persistence') { $dest = Get-Dest $j.root $e $it; Get-Persistence $j $j.root $dest }
          elseif ($it.special -eq 'pmtiles') { $dest = Get-Dest $j.root $e $it; Get-MapCut $j $it $dest $base }
          elseif ($e.unzip -or $e.untar) {
            $arc = Join-Path $j.root "Mux\data\dl\$($it.name)"
            if (-not (Test-Path -LiteralPath $arc)) { Get-Url $j $it.url $arc $it.sha $base }   # (a finished download is only ever there after its checksum passed)
            Expand-Pack $arc (Join-Path $j.root $e.path.TrimEnd('/')) $e $j.root
          } else {
            $dest = Get-Dest $j.root $e $it
            if ($x.replace -and (Test-Path -LiteralPath $dest)) {
              # A newer edition under the same name (an AI model, a program): stop what uses it just before the swap.
              $d0 = $dest; Get-Url $j $it.url $dest $it.sha $base { Close-Users $d0 $false }; [void]$mfNew.Add(@{ path = $dest; sha = $it.sha })
              Remove-Item -LiteralPath "$dest.safety.json", "$dest.safety-phone.json" -Force -ErrorAction SilentlyContinue   # a new model takes the safety test again
            } elseif (-not (Test-Path -LiteralPath $dest)) { Get-Url $j $it.url $dest $it.sha $base; [void]$mfNew.Add(@{ path = $dest; sha = $it.sha }) }
            Drop-Older $j.root $e $it.name
          }
          if (-not $it.special -or $it.special -eq 'pmtiles') { Save-Source $j.root $e.match $it }
          $base += $(if ($it.size -gt 0) { $it.size } elseif ($dest -and (Test-Path -LiteralPath $dest)) { (Get-Item -LiteralPath $dest).Length } else { 0 })
          $j.done = $base
        }
        if ($j.done -gt 0) { $j.total = [math]::Max($j.total, $j.done) }
        if ($skipped) { $j.msg = $(if ($upd) { "Could not check, skipped: $($skipped -join ', ')" } else { "Not available yet, skipped: $($skipped -join ', ')" }) }
        if ($upd -and -not $skipped) { $pk.updates["$($p.id)@$($j.target)"] = @{ state = 'current' }; Save-Updates }
      }
      if ($j.target -eq 'drive' -and ($mfNew.Count -or $mfGone.Count)) { $j.file = L 'updating the checksum list'; Sync-Manifest $j.root $mfNew $mfGone $mfDirs }
      $j.state = 'done'; $j.done = $j.total; $j.file = ''
    } catch {
      $m = $_.Exception.Message; if ($j.target -eq 'drive' -and ($mfNew.Count -or $mfGone.Count)) { try { Sync-Manifest $j.root $mfNew $mfGone $mfDirs } catch {} }   # (what did finish)
      $script:gh.Clear()   # a failed download may mean the link changed: look it up again next time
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
    'vault'      { $script:vaultDb = Get-VaultDb; if ($script:keepass -and $script:vaultDb) { Start-Process $script:keepass "`"$($script:vaultDb)`"" } elseif ($script:keepass) { Start-Process $script:keepass } elseif ($script:vaultDb) { Start-Process explorer.exe "/select,`"$($script:vaultDb)`"" } }
    'vaultcreate' { Update-Actions; New-Vault | Out-Null }
    'vaultcheck' { Update-Actions }
    'phone'      { Start-Process $script:phone -WorkingDirectory (Split-Path $script:phone) }
    'fixpc'      { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $here 'fix-this-pc.ps1')`"" }
    'verify'     { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$($script:drive)\Mux\verify-drive.ps1`"" }
    'mesh'       { Open-AppWindow "http://localhost:$meshPort/" '1200,860' }
    'meshcore'   { Open-AppWindow "http://localhost:$meshcorePort/" '1200,860' }
    'openfile'   { $f = Resolve-Doc $arg; if ($f) { Start-Process $f } }
    # Your documents: the drive's Documents folder if it is plugged in (they travel with it), else this PC's.
    'opendocs'   { $dd = if ($script:drive) { Join-Path $script:drive 'Documents' } else { Join-Path (@(Get-Roots)[0]) 'Documents' }
                   New-Item -ItemType Directory -Force $dd | Out-Null; Update-Actions; Start-Process explorer.exe $dd }
    # Scanned PDFs the page found (photos of pages): Windows' own text recognition reads them, in a window that shows the progress.
    'ocrdocs'    { $list = @(("$arg" -split '\|') | ForEach-Object { Resolve-Doc $_ } | Where-Object { $_ -and $_ -match '\.pdf$' })
                   if ($list) { $lf = Join-Path $env:TEMP 'bugout-ocr-list.txt'; [IO.File]::WriteAllLines($lf, [string[]]$list)
                     Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $here 'ocr-docs.ps1')`" -List `"$lf`"" } }
    'lowpower'   { if ($arg -eq '1') { Stop-AI; $script:lowpower = $true; Write-Host '   AI      : off (low power)' } else { $script:lowpower = $false; if (-not (Test-Port $llamaPort)) { Start-AI } } }
    'share'      { if ($arg -eq '1') { Start-Share } else { Stop-Share } }
    'eject'      { Eject-Drive }
  }
}

function Get-MuxConfig {
  Update-Drive; Sync-Packs
  # The AI stopped by itself with the extra speed settings on (a game may hold the graphics memory): start it once more without them.
  if ($script:aiExtra -and -not $script:plainAi -and $script:llama -and $script:llama.HasExited) { $script:plainAi = $true; Write-Host '   AI      : stopped, starting it again without the extra speed'; Stop-AI; Start-AI }
  $up = Test-Port $llamaPort
  $ready = $false
  if ($up) {
    if ($script:aiReady) { $ready = $true }   # once ready, it stays ready until we stop it
    else { try { $w = [Net.WebRequest]::Create("http://127.0.0.1:$llamaPort/health"); $w.Timeout = 1500; $r = $w.GetResponse(); $ready = $r.StatusCode -eq 200; $r.Close() } catch {} }
  }
  $script:aiReady = $ready
  $starting = $script:llama -and -not $script:llama.HasExited -and -not $ready
  $rt = $script:rt
  [ordered]@{ platform = 'pc'; title = $cfg.title; emergency = $cfg.emergency; country = $cfg.country; lang = $cfg.lang; drive = [bool]$script:drive; installed = $installed; pid = $PID; token = $token; packs = $true
    version = $appVersion; checked = $(try { (Get-Content (Join-Path $data 'updates.json') -Raw | ConvertFrom-Json).checked } catch { $null })
    llama = $(if ($ready) { "http://127.0.0.1:$llamaPort" } else { $null }); llamaLoading = [bool](($up -and -not $ready) -or $starting); lowpower = $script:lowpower
    kiwix = $(if (Test-Port $kiwixPort) { "http://127.0.0.1:$kiwixPort" } else { $null }); docs = [bool]$script:docDirs
    vaultReady = [bool]($v = Get-VaultDb); vaultName = $(if ($v) { Split-Path $v -Leaf } else { $null }); vaultOnDrive = [bool]($v -and $script:drive -and $v.StartsWith("$($script:drive)")); keepass = [bool]$script:keepass
    share = @{ on = [bool]$script:share; url = $(if ($script:share) { $script:share.url } else { $null }); ssid = $(if ($script:share) { $script:share.ssid } else { $null }) }
    model = $rt.model; modelId = $(if ($rt.file -and $script:aiRoot) { $m = Get-Item (Join-Path $script:aiRoot "AI\models\$($rt.file)"); "$($m.Name):$($m.Length)" } else { $null }); speed = $rt.speed; ctx = $rt.ctx; excerpts = $rt.excerpts; weak = (-not $rt -and (Get-Hardware).budget -lt 4.2); oldAi = [bool](Get-Roots | Where-Object { Test-Path (Join-Path $_ 'AI\models\Qwen3.5-2B-Q4_K_M.gguf') }); actions = $script:actions } | ConvertTo-Json -Compress
}

# If this window is closed, stop the servers we started (their ids are kept up to date in data\servers.pid).
$watch = "Wait-Process -Id $PID; Get-Content '$pidFile' -EA 0 | % { Stop-Process -Id `$_ -Force -EA 0 }; " +
  "Get-NetTCPConnection -LocalPort $shareKiwixPort -State Listen -EA 0 | % { Stop-Process -Id `$_.OwningProcess -Force -EA 0 }"
$watcher = Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -Command `"$watch`""

# --- 4. serve the Mux screen (and the mesh radio client on its own port) ---
$types = @{ '.html' = 'text/html; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.md' = 'text/plain; charset=utf-8'; '.js' = 'text/javascript'; '.mjs' = 'text/javascript'; '.css' = 'text/css'; '.pbf' = 'application/x-protobuf'
  '.png' = 'image/png'; '.svg' = 'image/svg+xml'; '.ico' = 'image/x-icon'; '.webmanifest' = 'application/manifest+json'; '.wasm' = 'application/wasm'; '.pdf' = 'application/pdf'; '.txt' = 'text/plain; charset=utf-8'; '.htm' = 'text/html; charset=utf-8'; '.woff2' = 'font/woff2'; '.json.gz' = 'application/json'
  '.ttf' = 'font/ttf'; '.otf' = 'font/otf'; '.jxl' = 'image/jxl' }
# A listener that failed to start can't be reused: make a new one for each port tried (8090, then 8091... if another copy runs).
while ($true) { $listener = New-Object Net.HttpListener; $listener.Prefixes.Add("http://localhost:$port/"); try { $listener.Start(); break } catch { $listener.Close(); $port++; if ($port -gt 8089 + 9) { Write-Host 'No free port.' -ForegroundColor Red; exit 1 } } }
if ($script:actions -contains 'mesh') { try { $listener.Stop(); $listener.Prefixes.Add("http://localhost:$meshPort/"); $listener.Start() } catch { $listener = New-Object Net.HttpListener; $listener.Prefixes.Add("http://localhost:$port/"); $listener.Start(); $script:actions = $script:actions | Where-Object { $_ -ne 'mesh' } } }
if ($script:actions -contains 'meshcore') { try { $listener.Stop(); $listener.Prefixes.Add("http://localhost:$meshcorePort/"); $listener.Start() } catch { $listener = New-Object Net.HttpListener; $listener.Prefixes.Add("http://localhost:$port/"); if ($script:actions -contains 'mesh') { $listener.Prefixes.Add("http://localhost:$meshPort/") }; $listener.Start(); $script:actions = $script:actions | Where-Object { $_ -ne 'meshcore' } } }
$url = "http://localhost:$port/"
Write-Host ("   Screen  : {0}" -f $url)
if ($script:actions -contains 'mesh') { Write-Host ("   Mesh    : http://localhost:{0}/  (plug a Meshtastic radio in by USB, or pair by Bluetooth)" -f $meshPort) }
if ($script:actions -contains 'meshcore') { Write-Host ("   MeshCore: http://localhost:{0}/  (plug a MeshCore radio in by USB, or pair by Bluetooth)" -f $meshcorePort) }
Write-Host '   Keep this window open while you use Bugout Kit. Close it to stop.' -ForegroundColor Gray
Write-Host '  ============================================================' -ForegroundColor DarkYellow
if (-not $NoWindow) { Open-AppWindow $url '1100,860' }

# A file in parts (HTTP Range), as the map viewer reads it: only the tiles on screen are read from disk.
function Send-Range($req, $res, $file, $type) {
  $fs = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
  try {
    $len = $fs.Length; $a = [long]0; $b = $len - 1
    $res.Headers.Add('Accept-Ranges', 'bytes'); $res.ContentType = $type
    if ("$($req.Headers['Range'])" -match '^bytes=(\d*)-(\d*)$') {
      $m1 = $Matches[1]; $m2 = $Matches[2]
      if ($m1 -eq '') { $a = [math]::Max([long]0, $len - [long]$m2) } else { $a = [long]$m1; if ($m2 -ne '') { $b = [math]::Min([long]$m2, $len - 1) } }
      if ($a -gt $b) { $res.StatusCode = 416; $res.Headers.Add('Content-Range', "bytes */$len"); $res.ContentLength64 = 0; return }
      $res.StatusCode = 206; $res.Headers.Add('Content-Range', "bytes $a-$b/$len")
    }
    $n = $b - $a + 1; $res.ContentLength64 = $n; $fs.Position = $a
    $buf = New-Object byte[] ([int][math]::Min($n, 1MB))
    while ($n -gt 0) { $k = $fs.Read($buf, 0, [int][math]::Min($n, $buf.Length)); if ($k -le 0) { break }; $res.OutputStream.Write($buf, 0, $k); $n -= $k }
  } finally { $fs.Close() }
}
# Offline maps here: on this PC and on the drive, with the place-search files.
function Get-MapList {
  $pc = Get-PcRoot; $dr = if ($script:drive -and $script:drive -ne $pc) { $script:drive }
  $out = @()
  foreach ($w in @(@('pc', $(if (Test-PcReady) { $pc })), @('drive', $dr))) {
    if (-not $w[1]) { continue }
    foreach ($f in @(Get-ChildItem (Join-Path $w[1] 'Maps\*.pmtiles') -File)) { $out += [ordered]@{ file = $f.Name; size = $f.Length; where = $w[0] } }
  }
  $pl = @(foreach ($r in Get-Roots) { Get-ChildItem (Join-Path $r 'Maps\places\*.txt') -File | ForEach-Object { $_.BaseName } }) | Where-Object { $_ -match '^[A-Z]{2}$' } | Select-Object -Unique
  [ordered]@{ maps = @($out); places = @($pl) } | ConvertTo-Json -Depth 4 -Compress
}
function Send-Bytes($res, $bytes, $type) { if ($null -eq $bytes) { $bytes = [byte[]]@() }; $res.ContentType = $type; $res.ContentLength64 = $bytes.Length; $res.OutputStream.Write($bytes, 0, $bytes.Length) }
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
    elseif ($req.Url.Port -eq $meshcorePort) {
      # MeshCore Open web client: plain files; single-page app, so unknown paths get index.html.
      $f = [IO.Path]::GetFullPath((Join-Path $meshcore $path))
      if (-not ($f.StartsWith($meshcore + '\', 'OrdinalIgnoreCase') -and (Test-Path -LiteralPath $f -PathType Leaf))) { $f = Join-Path $meshcore 'index.html'; $path = 'index.html' }
      $t = $types[[IO.Path]::GetExtension($path).ToLower()]; if (-not $t) { $t = 'application/octet-stream' }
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
        $f = Join-Path $data "$key.json"   # (written beside it first: a pulled drive never leaves half a file)
        if ($txt.Length -lt 1MB) { [IO.File]::WriteAllText("$f.tmp", $txt, $utf8); Move-Item -LiteralPath "$f.tmp" $f -Force -ErrorAction Stop; Send-Bytes $res $utf8.GetBytes('ok') 'text/plain' }
        else { $res.StatusCode = 413; Send-Bytes $res $utf8.GetBytes('too big') 'text/plain' }
      } else { $f = Join-Path $data "$key.json"; Send-Bytes $res $(if (Test-Path $f) { [IO.File]::ReadAllBytes($f) } else { [byte[]]@() }) $types['.json'] }
    }
    elseif ($path -eq 'safety') {
      # The safety-test result for the running AI model, kept beside the model file so it travels with it (drive <-> PC install).
      $sf = if ($q['profile'] -eq 'phone') {   # a phone model tested here with the phone's settings (Test for phones)
        $pf = if ($script:phoneModels.Contains("$($q['file'])")) { Find-PhoneFile "AI\models\$($q['file'])" }; if ($pf) { "$($pf.FullName).safety-phone.json" }
      } elseif ($script:rt.file -and $script:aiRoot) { Join-Path $script:aiRoot "AI\models\$($script:rt.file).safety.json" }
      if ($req.HttpMethod -eq 'POST') {
        if ($authed -and $sf) { $sr = New-Object IO.StreamReader($req.InputStream, $utf8); $txt = $sr.ReadToEnd(); if ($txt.Length -lt 1MB) { [IO.File]::WriteAllText($sf, $txt, (New-Object Text.UTF8Encoding($false))) } }
        Send-Bytes $res $utf8.GetBytes('ok') 'text/plain'
      } else { Send-Bytes $res $(if ($sf -and (Test-Path $sf)) { [IO.File]::ReadAllBytes($sf) } else { $utf8.GetBytes('{}') }) $types['.json'] }
    }
    elseif ($path -eq 'chat') {
      $bt = if ($req.HttpMethod -eq 'POST') { (New-Object IO.StreamReader($req.InputStream, $utf8)).ReadToEnd() } else { '' }
      Send-Bytes $res $utf8.GetBytes((Invoke-Chat $script:chat $req.HttpMethod $q['since'] $bt 'this-pc')) $types['.json'] }
    elseif ($path -eq 'packs') { Send-Bytes $res $utf8.GetBytes((Get-PacksJson)) $types['.json'] }
    elseif ($path -eq 'reader') { Send-Bytes $res $utf8.GetBytes((Get-ReaderInfo | ConvertTo-Json -Depth 4 -Compress)) $types['.json'] }
    elseif ($path -eq 'phone') { Send-Bytes $res $utf8.GetBytes((Get-PhoneInfo | ConvertTo-Json -Depth 5 -Compress)) $types['.json'] }
    elseif ($path -eq 'phonetest') { Send-Bytes $res $utf8.GetBytes((ConvertTo-Json @(Get-PhoneTests) -Depth 4 -Compress)) $types['.json'] }
    elseif ($path -like 'phonetest/*') {
      if (-not $authed -or $req.HttpMethod -ne 'POST') { $res.StatusCode = 403; Send-Bytes $res $utf8.GetBytes('no') 'text/plain' }
      elseif ($path -eq 'phonetest/start') { Send-Bytes $res $utf8.GetBytes((Start-PhoneTest $q['file'] | ConvertTo-Json -Compress)) $types['.json'] }
      else { Stop-PhoneTest; Send-Bytes $res $utf8.GetBytes('ok') 'text/plain' }
    }
    elseif ($path -eq 'packs/jobs') { Sync-Packs; Send-Bytes $res $utf8.GetBytes((ConvertTo-Json @(Get-JobsJson) -Compress)) $types['.json'] }
    elseif ($path -like 'packs/*') {
      if (-not $authed -or $req.HttpMethod -ne 'POST') { $res.StatusCode = 403; Send-Bytes $res $utf8.GetBytes('no') 'text/plain' }
      else {
        $sr = New-Object IO.StreamReader($req.InputStream, $utf8); $txt = $sr.ReadToEnd(); $out = 'ok'
        switch ($path) {
          'packs/apply'   { $out = Invoke-PackPlan ($txt | ConvertFrom-Json) | ConvertTo-Json -Compress }
          'packs/cancel'  { if (@($script:pk.jobs.ToArray() | Where-Object { $_.state -in 'running', 'checking' })) { $script:pk.cancel = $true } else { foreach ($j in @($script:pk.jobs.ToArray())) { if ($j.state -eq 'queued') { $j.state = 'cancelled' } } } }
          'packs/prepare' { $r = $q['root']; $d = Get-SpareDrives | Where-Object { $_.root -eq $r -and -not $_.system }
                            $x = @{}; if ($q['title']) { $x.title = $q['title'] }
                            if ($d) { Add-PackJob 'prepare' @{ id = 'drive'; size = 60MB } 'drive' $r $null $x } else { $res.StatusCode = 400; $out = 'not a usable drive' } }
          'packs/check'   { Add-UpdateCheck }
          'packs/reader'  { $out = Add-ReaderUpdate $q['to']; if ($out -ne 'ok') { $res.StatusCode = 400 } }
          'packs/phone'   { $out = Add-PhoneSetup $q['mode']; if ($out -ne 'ok') { $res.StatusCode = 400 } }
          'packs/update'  { $out = "$(Add-Updates $(if ($q['id']) { @($q['id'] -split ',') }) ($q['force'] -eq '1'))" }
          'packs/catalog' {
            # Use the newer pack list the check found: saved in Mux\data, the app's own file stays as shipped.
            if ($script:pk.catText) { [IO.File]::WriteAllText((Join-Path $data 'catalog.json'), $script:pk.catText, (New-Object Text.UTF8Encoding $false)); $script:pk.reload = $true; $script:pk.changed = $true
              $script:pk.catText = $null; $script:pk.updates.Remove('_catalog'); Remove-Item (Join-Path $data 'catalog.next.json') -Force; Sync-Packs } else { $res.StatusCode = 400; $out = 'nothing to apply' } }
          'packs/app' {
            # from: release (download the newest app), pc or drive (copy the newer app across). to: pc or drive.
            $pc = Get-PcRoot; $dr = if ($script:drive -and $script:drive -ne $pc) { $script:drive }
            $roots = @{ pc = $(if (Test-PcReady) { $pc }); drive = $dr }; $to = $roots[$q['to']]; $from = $q['from']
            if (-not $to -or ($from -ne 'release' -and -not $roots[$from]) -or $from -eq $q['to']) { $res.StatusCode = 400; $out = 'not allowed' }
            elseif ($from -eq 'release') { $u = $script:pk.updates['_app']; if ($u.state -eq 'new') { Add-PackJob 'appupdate' @{ id = 'app'; size = [double]$u.size } $q['to'] $to $null @{ url = $u.url; sha = $u.sha; ver = $u.to } } else { $res.StatusCode = 400; $out = 'no newer app' } }
            else { Add-PackJob 'appcopy' @{ id = 'app'; size = 8MB } $q['to'] $to $roots[$from] }
          }
          'packs/restart' {
            # Start again (new app files are only read at start). The page reloads itself when it is back.
            # Not in the middle of a download or copy. The start itself happens below, once this copy has let go of its ports.
            if (@($script:pk.jobs.ToArray() | Where-Object { $_.state -in 'queued', 'running', 'checking' })) { $res.StatusCode = 409; $out = 'busy'; break }
            $script:quit = $true }
          'packs/bootable' {
            # Erases the drive. Only a USB drive that is not Windows' own disk, and only when the page sends back the drive letter the person typed.
            $r = $q['root']; $d = Get-SpareDrives | Where-Object { $_.root -eq $r -and $_.usb -and -not $_.system }
            $x = @{ disk = $d.disk }; if ($q['title']) { $x.title = $q['title'] }
            if ($d -and $q['confirm'] -eq $r -and $null -ne $d.disk) { Add-PackJob 'bootable' @{ id = 'boot'; size = 20MB } 'drive' $r $null $x } else { $res.StatusCode = 400; $out = 'not allowed' } }
        }
        Send-Bytes $res $utf8.GetBytes($out) 'text/plain'
      }
    }
    elseif ($path -eq 'maps/list') { Send-Bytes $res $utf8.GetBytes((Get-MapList)) $types['.json'] }
    elseif ($path -eq 'maps/find') {
      $cc = "$($q['cc'])"; $pf = if ($cc -cmatch '^[A-Z]{2}$') { Find-First "Maps\places\$cc.txt" }
      $r = @(); if ($pf) { Use-MapCode; $r = @([PlaceFind]::Find($pf, "$($q['q'])", 30) | ForEach-Object { [ordered]@{ name = $_[0]; lat = [double]$_[1]; lon = [double]$_[2]; cls = $_[3]; code = $_[4]; pop = [double]$_[5] } }) }
      Send-Bytes $res $utf8.GetBytes((ConvertTo-Json @($r) -Compress)) $types['.json']
    }
    elseif ($path -like 'maps/*') {
      $n = $path.Substring(5); $f = if ($n -match '^[\w\-]+\.pmtiles$') { Find-First "Maps\$n" }
      if ($f) { Send-Range $req $res $f 'application/octet-stream' } else { $res.StatusCode = 404; Send-Bytes $res $utf8.GetBytes('not found') 'text/plain' }
    }
    elseif ($path -eq 'catalog.json') { Send-Bytes $res ([IO.File]::ReadAllBytes($script:catalogFile)) $types['.json'] }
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
  } catch { try { $res.StatusCode = 500; Send-Bytes $res $utf8.GetBytes("error: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))") "text/plain" } catch {} } finally { $res.Close() }
  if ($script:quit) {
    Write-Host '   Restarting with the new version...' -ForegroundColor Cyan
    Stop-Share; Stop-AI; Stop-PhoneTest; if ($script:kiwix -and -not $script:kiwix.HasExited) { Stop-Process -Id $script:kiwix.Id -Force }
    Remove-Item $pidFile -Force   # all stopped here: the helper that stops them after a close must not touch the new copy's
    if ($watcher -and -not $watcher.HasExited) { Stop-Process -Id $watcher.Id -Force }
    $listener.Close(); break
  }
}

# Restart: this copy closes only once the new one answers. If Windows does not start it, try once more; after that,
# run the new version in this window, so the app never stays closed.
if ($script:quit) {
  $more = @($(if ($NoAI) { '-NoAI' }), $(if ($Force) { '-Force'; "`"$Force`"" }))
  foreach ($try in 1, 2) {
    if (Start-NewCopy $PSCommandPath $more $port) { exit 0 }
    Write-Host "   The new copy did not start (try $try)." -ForegroundColor Yellow
  }
  $again = @{ NoWindow = $true; NoAI = $NoAI }; if ($Force) { $again.Force = $Force }
  & $PSCommandPath @again
}
