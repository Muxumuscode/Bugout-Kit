# Install Bugout Kit on this PC, from the Bugout Disk. No admin rights and no internet needed.
#
#   Companion  (~10 MB)    The Bugout Kit app, emergency cards (English/Spanish), family info, SOS light, Nearby chat and
#                          the mesh-radio app. It asks whether to add the phone kit (~0.2 GB: adb and the phone apps),
#                          so this PC can set up a phone without the drive. Plug the drive in for the AI and library.
#   Pocket     (~4-9 GB)   The smallest install that does everything with no drive: Companion + the phone kit + the
#                          phone pocket pack (4B AI with its phone safety result, first-aid books) + the most accurate
#                          AI this PC can run (up to the 9B) + KeePassXC for the vault + the first-aid, water, knots,
#                          disaster and Spanish medicine books + the PDF books.
#   Full copy  (the drive) Everything on the drive except the owner's personal files (Vault, Documents, Games, Drivers,
#                          the Fedora save file). Then this PC can make a new Bugout drive with no internet:
#                          Tools > Make a Bugout drive, and Storage copies the packs from this PC.
#
#   install-bugout.ps1                           menu (in Spanish when Windows is in Spanish; -Lang en or es to choose)
#   install-bugout.ps1 -Mode Pocket -Yes         no questions
#   install-bugout.ps1 -Mode Companion -NoPhoneKit
#   install-bugout.ps1 -Uninstall                remove it (asks before deleting your saved family info)
#   -Path <folder> -NoShortcuts                  install somewhere else (tests) without touching the Start menu, the
#                                                desktop or Settings > Apps
# Run it again any time to update the installed copy from the drive (only changed files are copied).
param([ValidateSet('', 'Companion', 'Pocket', 'Full')][string]$Mode = '', [switch]$NoPhoneKit, [switch]$Uninstall,
  [string]$Path = (Join-Path $env:LOCALAPPDATA 'BugoutMux'), [switch]$Yes, [switch]$Launch, [switch]$NoShortcuts, [ValidateSet('', 'en', 'es')][string]$Lang = '')
$ErrorActionPreference = 'Stop'
$script:es = if ($Lang) { $Lang -eq 'es' } else { (Get-UICulture).TwoLetterISOLanguageName -eq 'es' }
function T($en, $sp) { if ($script:es) { $sp } else { $en } }
function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }
function Wait-Close { if (-not $Yes) { Read-Host ("`n  " + (T 'Press Enter to close' 'Presione Enter para cerrar')) | Out-Null } }
# Anything that stops the install says so plainly: what stopped, that nothing was deleted, and how to finish.
trap {
  Write-Host ''
  Write-Host ("  {0}: {1}" -f (T 'INSTALL STOPPED' 'INSTALACIÓN DETENIDA'), $_.Exception.Message) -ForegroundColor Red
  Write-Host (T '  Nothing on this PC was deleted, and your saved info is safe. Fix the reason above (usually: not enough' '  No se borró nada en esta PC y sus datos guardados están a salvo. Corrija la causa de arriba (casi siempre: falta') -ForegroundColor Yellow
  Write-Host (T '  space, or the drive was unplugged), then run Install on this PC again: it continues where it stopped.' '  espacio, o se desconectó el disco) y abra Install on this PC otra vez: sigue donde se detuvo.') -ForegroundColor Yellow
  try { $_ | Out-String | Set-Content (Join-Path $env:TEMP 'bugout-install-error.txt'); Write-Host "  $(T 'Details' 'Detalles'): $env:TEMP\bugout-install-error.txt" } catch { }
  Wait-Close
  exit 1
}
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$src = Split-Path -Parent $here
$srcPrefix = $src.TrimEnd('\') + '\'
$Path = [IO.Path]::GetFullPath($Path).TrimEnd('\')
$regKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\BugoutMux'
$host.UI.RawUI.WindowTitle = T 'Install Bugout Kit on this PC' 'Instalar Bugout Kit en esta PC'
$shortcuts = @((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Bugout Kit.lnk'), (Join-Path ([Environment]::GetFolderPath('Programs')) 'Bugout Kit.lnk'))
# The app was called Bugout Mux before 2026.12.16: its old shortcuts are removed (only if they point here).
$oldShortcuts = @((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Bugout Mux.lnk'), (Join-Path ([Environment]::GetFolderPath('Programs')) 'Bugout Mux.lnk'))
function Size($b) { if ($b -le 0) { '0 MB' } elseif ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } else { '{0:N0} MB' -f [math]::Max(1.0, [math]::Ceiling($b / 1MB)) } }
# Bugout Kit left open from this folder is closed too: it would keep running the old version, and the new one would open beside it.
function Stop-Installed {
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match ('(-File |& )["'']?' + [regex]::Escape("$Path\Mux\bugout-mux.ps1")) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Get-Process llamafile, llama-server, kiwix-serve, adb -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$Path\*" } | Stop-Process -Force
}
# Only shortcuts and the Settings > Apps entry that point at THIS install are changed (tests in another folder leave the real ones alone).
function Test-OurShortcut($l) { if (-not (Test-Path -LiteralPath $l)) { return $true }; $a = (New-Object -ComObject WScript.Shell).CreateShortcut($l).Arguments; $a -like "*`"$Path\Mux\*" }
function Test-OurRegKey { if (-not (Test-Path $regKey)) { return $true }; (Get-ItemProperty $regKey -ErrorAction SilentlyContinue).InstallLocation -eq $Path }

# ---------------- uninstall ----------------
if ($Uninstall) {
  Say ("`n  {0} {1}`n" -f (T 'UNINSTALL BUGOUT KIT from' 'DESINSTALAR BUGOUT KIT de'), $Path) Yellow
  if (-not (Test-Path "$Path\Mux\install.json")) { Say ('  ' + (T 'Not installed here.' 'No está instalado aquí.')) Red; Wait-Close; exit 1 }
  Stop-Installed
  $keep = $false
  if ((Test-Path "$Path\Mux\data") -and (Get-ChildItem "$Path\Mux\data" -Filter *.json)) {
    $keep = if ($Yes) { $true } else { (Read-Host ('  ' + (T 'Keep your saved family info, checklist and test results? (Y/n)' '¿Guardar su información de familia, lista y resultados de pruebas? (S/n)'))) -notmatch '^[nN]' }
  }
  if ($keep) {
    $bak = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Bugout Kit saved data'
    New-Item -ItemType Directory -Force $bak | Out-Null; Copy-Item "$Path\Mux\data\*.json" $bak -Force; Say ("  {0} {1}" -f (T 'Saved to' 'Guardado en'), $bak) Green
  }
  if (-not $NoShortcuts) {
    @($shortcuts) + @($oldShortcuts) | Where-Object { (Test-Path -LiteralPath $_) -and (Test-OurShortcut $_) } | ForEach-Object { Remove-Item -LiteralPath $_ -Force -ErrorAction SilentlyContinue }
    if ((Test-Path $regKey) -and (Test-OurRegKey)) { Remove-Item $regKey -Recurse -Force -ErrorAction SilentlyContinue }
  }
  # The script is running from inside the folder: delete it after this window closes.
  Start-Process cmd -WindowStyle Hidden -ArgumentList "/c timeout /t 2 >nul & rmdir /s /q `"$Path`""
  Say ('  ' + (T 'Bugout Kit removed.' 'Bugout Kit eliminado.')) Green; Start-Sleep 2; exit 0
}

# ---------------- what each choice copies (measured on this drive) ----------------
if (-not (Test-Path "$src\Mux\web\index.html")) { Say ('  ' + (T 'Run this from the Bugout Disk (Install on this PC.cmd at the top of the drive).' 'Abra esto desde el disco Bugout (Install on this PC.cmd arriba en el disco).')) Red; Wait-Close; exit 1 }
if ($Path -ieq $src.TrimEnd('\') -or $Path.StartsWith($srcPrefix, 'OrdinalIgnoreCase') -or $srcPrefix.StartsWith("$Path\", 'OrdinalIgnoreCase')) {
  Say ('  ' + (T "Install into a folder outside the drive (this runs from $src)." "Instale en una carpeta fuera del disco (esto se abrió desde $src).")) Red; Wait-Close; exit 1 }
$prev = if (Test-Path "$Path\Mux\install.json") { Get-Content "$Path\Mux\install.json" -Raw | ConvertFrom-Json }
Say ('  ' + (T 'Looking at the drive...' 'Revisando el disco...'))

function Get-Rel($full) { $full.Substring($srcPrefix.Length) }
function Get-Tree($rel, [string[]]$skipDirs = @(), [string[]]$skipFiles = @()) {
  $d = Join-Path $src $rel
  if (-not (Test-Path -LiteralPath $d)) { return @() }
  $it = Get-Item -LiteralPath $d -Force
  if (-not $it.PSIsContainer) { return @($it) }
  @(Get-ChildItem -LiteralPath $d -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object {
      $r = Get-Rel $_.FullName
      $_.Name -notmatch '\.part$' -and $skipFiles -notcontains $_.Name -and -not @($skipDirs | Where-Object { $r -like "$_\*" }).Count })
}
function Get-Latest($prefix) { @(Get-ChildItem (Join-Path $src "Knowledge\$prefix*.zim") -File -ErrorAction SilentlyContinue | Where-Object Name -notmatch '\.part$' | Sort-Object Name | Select-Object -Last 1) }
function Get-WithSidecars($rel) { $f = @(Get-Tree $rel); if ($f) { $f + @(Get-ChildItem (Join-Path $src "$rel.safety*.json") -File -ErrorAction SilentlyContinue) } else { @() } }
function Get-Bytes($files) { [double](@($files) | Measure-Object Length -Sum).Sum }

# The app: the Bugout Kit app and cards, the guide PDFs, Ask Bugout's knowledge and model picker.
$muxSkip = @('manifest.sha256', 'install.json', 'installed-files.txt', 'servers.pid')
$gApp = @(Get-Tree 'Mux' @('Mux\data') $muxSkip) + @(Get-ChildItem -LiteralPath $src -Filter *.pdf -File) + @(Get-Tree 'AI\webui\kb.md') + @(Get-Tree 'AI\pick.ps1')
# The phone kit: what Tools > Set up a phone needs to install the apps over USB (adb, the USB driver, the APKs).
$gPhoneKit = @(Get-Tree 'Tools\Android\platform-tools-windows') + @(Get-Tree 'Tools\Android\Google-USB-Driver') + @(Get-Tree 'Tools\Android\Prepare my phone.cmd') + @(Get-Tree 'Tools\Android\prepare-phone.ps1')
foreach ($n in 'BugoutMux', 'KeePassDX', 'OrganicMaps', 'MaterialFiles', 'Meshtastic', 'Briar') { $gPhoneKit += @(Get-Tree "Tools\Android\APKs\$n.apk") }
# The phone pocket pack: the phone AI with its safety results, and the phone's first-aid books (same list as the app).
$phoneAi = 'Qwen3.5-4B-Q4_K_M.gguf'
$gPhonePack = @(Get-WithSidecars "AI\models\$phoneAi")
foreach ($z in 'zimgit-medicine_', 'zimgit-water_', 'zimgit-knots_', 'wikipedia_es_medicine_nopic_') { $gPhonePack += Get-Latest $z }
# The AI for this PC: the most accurate model up to the 9B that this PC can run, the AI engine and the library server.
$rt = $null; $model = @()
if (Test-Path "$src\AI\pick.ps1") {
  & "$src\AI\pick.ps1" -PickOnly -Quiet -MaxNeedGB 8
  if (Test-Path "$src\AI\webui\runtime.json") { $rt = Get-Content "$src\AI\webui\runtime.json" -Raw | ConvertFrom-Json }
  if ($rt.file) { $model = @(Get-WithSidecars "AI\models\$($rt.file)") }
}
$gPcAi = @(Get-Tree 'AI\llamafile.exe') + @(Get-Tree 'AI\kiwix-tools-win') + $model
$gVault = @(Get-Tree 'Tools\Windows\KeePassXC')
$gLibrary = @(); foreach ($z in 'zimgit-medicine_', 'zimgit-water_', 'zimgit-knots_', 'zimgit-post-disaster_', 'wikipedia_es_medicine_nopic_') { $gLibrary += Get-Latest $z }
$gLibrary += Get-Tree 'Knowledge\Books'
# Full copy: everything, except the owner's personal files and what belongs to the drive itself.
$personal = 'Vault', 'Documents', 'Games', 'Drivers', 'persistence'
$driveOnly = 'ventoy', 'System Volume Information', '$RECYCLE.BIN'
$gFull = [ordered]@{}
foreach ($i in Get-ChildItem -LiteralPath $src -Force -ErrorAction SilentlyContinue) {
  if ($i.PSIsContainer) {
    if ($personal -contains $i.Name -or $driveOnly -contains $i.Name) { continue }
    $f = if ($i.Name -eq 'Mux') { Get-Tree 'Mux' @('Mux\data') $muxSkip } else { Get-Tree $i.Name }
    if ($f) { $gFull[$i.Name] = $f }
  } elseif ($i.Name -notmatch '\.part$' -and -not ($i.Attributes -band [IO.FileAttributes]::System)) { $gFull['.'] = @($gFull['.']) + @($i) | Where-Object { $_ } }
}
$personalBytes = Get-Bytes @(foreach ($p in $personal) { Get-Tree $p })

function Get-Unique($files) { $h = [ordered]@{}; foreach ($f in $files) { if ($f -and -not $h.Contains($f.FullName.ToLower())) { $h[$f.FullName.ToLower()] = $f } }; @($h.Values) }
$aiName = if ($model) { $rt.model } else { T '(none found on the drive)' '(no hay en el disco)' }
$companionBytes = Get-Bytes $gApp
$phoneKitBytes = Get-Bytes (Get-Unique $gPhoneKit)
$pocketBytes = Get-Bytes (Get-Unique ($gApp + $gPhoneKit + $gPcAi + $gPhonePack + $gLibrary + $gVault))
$fullBytes = Get-Bytes @($gFull.Values | ForEach-Object { $_ })
$free = [double](Get-PSDrive ($Path.Substring(0, 1))).Free

# ---------------- the menu ----------------
$asked = $false
while (-not $Mode) {
  Say ("`n  " + (T 'INSTALL BUGOUT KIT ON THIS PC' 'INSTALAR BUGOUT KIT EN ESTA PC')) Yellow
  Say ("  {0}: {1}   ({2}: {3})" -f (T 'Into' 'En'), $Path, (T 'free space' 'espacio libre'), (Size $free))
  if ($prev) { Say ("  {0}: {1}" -f (T 'Installed now' 'Instalado ahora'), $prev.mode) }
  Say ''
  Say ("   1  Companion   {0,8}   {1}" -f (Size $companionBytes), (T 'Cards, family info, SOS, chat. Plug the drive in for AI and library.' 'Tarjetas, familia, SOS, chat. Conecte el disco para la IA y la biblioteca.'))
  if ($gPhoneKit) { Say ("                             {0}" -f ((T '(+ {0} if you add the phone kit: asked next)' '(+ {0} si agrega el kit del teléfono: se pregunta luego)') -f (Size $phoneKitBytes))) DarkGray }
  Say ("   2  Pocket      {0,8}   {1}" -f (Size $pocketBytes), ((T 'Everything works with no drive: AI ' 'Todo funciona sin el disco: IA ') + $aiName + ',')) White
  Say ('                             ' + (T 'vault, first-aid books, and setting up a phone (apps + phone AI).' 'bóveda, libros de primeros auxilios, y preparar un teléfono (apps + IA).')) White
  Say ("   3  Full copy   {0,8}   {1}" -f (Size $fullBytes), (T 'Everything on the drive: this PC can make new Bugout drives' 'Todo el disco: esta PC puede crear discos Bugout nuevos'))
  Say ('                             ' + (T 'to give away, with no internet. Your personal files are not copied.' 'para regalar, sin internet. Sus archivos personales no se copian.'))
  if ($prev) { Say ("   4  {0}" -f (T 'Uninstall' 'Desinstalar')) }
  Say ("   {0}  {1}" -f $(if ($script:es) { 'E' } else { 'S' }), $(if ($script:es) { 'English' } else { 'Español' })) DarkGray
  $c = (Read-Host ("`n  " + (T 'Choose 1, 2 or 3' 'Elija 1, 2 o 3') + $(if ($prev) { T ' (or 4)' ' (o 4)' }))).Trim()
  if ($c -match '^[sSeE]$') { $script:es = $c -match '^[sS]$'; continue }
  if ($c -eq '4' -and $prev) { & $MyInvocation.MyCommand.Path -Uninstall -Path $Path -NoShortcuts:$NoShortcuts -Lang $(if ($script:es) { 'es' } else { 'en' }); exit }
  $Mode = switch ($c) { '1' { 'Companion' } '2' { 'Pocket' } '3' { 'Full' } default { Say ('  ' + (T 'Nothing done.' 'No se hizo nada.')); exit 0 } }
  $asked = $true
}

# The steps, in the language chosen in the menu.
$aiName = if ($model) { $rt.model } else { T '(none found on the drive)' '(no hay en el disco)' }
$pocketPlan = @(
  @{ t = (T 'The Bugout Kit app and cards' 'La app Bugout Kit y las tarjetas'); f = $gApp },
  @{ t = (T 'The phone kit: adb and the phone apps' 'El kit del teléfono: adb y las apps'); f = $gPhoneKit },
  @{ t = ((T 'The AI for this PC: {0}' 'La IA para esta PC: {0}') -f $aiName); f = $gPcAi },
  @{ t = (T 'The phone pocket pack: Qwen3.5-4B and its books' 'El paquete de bolsillo del teléfono: Qwen3.5-4B y sus libros'); f = $gPhonePack },
  @{ t = (T 'The first-aid library and PDF books' 'La biblioteca de primeros auxilios y los libros PDF'); f = $gLibrary },
  @{ t = (T 'KeePassXC, to open the vault' 'KeePassXC, para abrir la bóveda'); f = $gVault })
$fullOrder = @('Mux', 'AI', 'Knowledge', 'Tools', 'Maps', 'ISO') + @($gFull.Keys | Where-Object { $_ -notin 'Mux', 'AI', 'Knowledge', 'Tools', 'Maps', 'ISO', '.' }) + @('.')
$fullPlan = @(foreach ($k in $fullOrder) { if ($gFull.Contains($k)) { @{ t = $(if ($k -eq '.') { T 'The files at the top of the drive' 'Los archivos de arriba del disco' } else { (T 'The {0} folder' 'La carpeta {0}') -f $k }); f = $gFull[$k] } } })
$addKit = $false
if ($Mode -eq 'Companion' -and $gPhoneKit -and -not $NoPhoneKit) {
  $addKit = $Yes -or ((Read-Host ("  " + ((T 'Add the phone kit ({0}), so this PC can set up a phone with no drive? (Y/n)' '¿Agregar el kit del teléfono ({0}), para preparar un teléfono sin el disco? (S/n)') -f (Size $phoneKitBytes)))) -notmatch '^[nN]')
}
$plan = switch ($Mode) {
  'Companion' { @($pocketPlan[0]) + $(if ($addKit) { @($pocketPlan[1]) } else { @() }) }
  'Pocket' { $pocketPlan }
  'Full' { $fullPlan }
}
# Each file is copied once, in the first step that lists it (the 4B can be both the PC's and the phone's AI).
$seen = @{}
$plan = @(foreach ($s in $plan) { $f = @(foreach ($x in $s.f) { if ($x -and -not $seen.ContainsKey($x.FullName.ToLower())) { $seen[$x.FullName.ToLower()] = 1; $x } }); if ($f) { @{ t = $s.t; f = $f } } })
$want = @($plan | ForEach-Object { $_.f })
$wantRel = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($f in $want) { [void]$wantRel.Add((Get-Rel $f.FullName)) }

function Test-Same($f) {
  $d = Join-Path $Path (Get-Rel $f.FullName)
  if (-not (Test-Path -LiteralPath $d)) { return $false }
  $g = Get-Item -LiteralPath $d -Force
  $g.Length -eq $f.Length -and [math]::Abs(($g.LastWriteTimeUtc - $f.LastWriteTimeUtc).TotalSeconds) -lt 3
}
$need = Get-Bytes @($want | Where-Object { -not (Test-Same $_) })

# What an earlier install put here that this choice does not use (a smaller choice, or a newer AI or book).
$gone = @()
$listFile = "$Path\Mux\installed-files.txt"
if (Test-Path $listFile) {
  $gone = @(Get-Content $listFile -Encoding UTF8 | Where-Object { $_ -and $_ -notlike 'Mux\*' -and -not $wantRel.Contains($_) } | ForEach-Object { Join-Path $Path $_ } | Where-Object { Test-Path -LiteralPath $_ })
} elseif ($prev.mode -eq 'Pocket') {
  $gone = @(Get-ChildItem "$Path\AI\models\*.gguf", "$Path\AI\models\*.json" -File -ErrorAction SilentlyContinue | Where-Object { -not $wantRel.Contains("AI\models\$($_.Name)") } | ForEach-Object { $_.FullName })
  if ($Mode -eq 'Companion') { $gone += @("$Path\Knowledge", "$Path\AI\kiwix-tools-win", "$Path\AI\llamafile.exe" | Where-Object { Test-Path -LiteralPath $_ }) }
}
$goneBytes = Get-Bytes @(foreach ($g in $gone) { if ((Get-Item -LiteralPath $g -Force).PSIsContainer) { Get-ChildItem -LiteralPath $g -Recurse -File -Force } else { Get-Item -LiteralPath $g -Force } })

$modeName = switch ($Mode) { 'Companion' { 'Companion' } 'Pocket' { 'Pocket' } 'Full' { T 'Full copy' 'Copia completa' } }
Say ("`n  {0} {1} -> {2}" -f (T 'Install' 'Instalar'), $modeName, $Path) Yellow
Say ("  {0}: {1}   {2}: {3}" -f (T 'To copy' 'Por copiar'), (Size $need), (T 'free' 'libre'), (Size $free))
if ($Mode -eq 'Full' -and $personalBytes) { Say ("  {0} ({1})" -f (T 'Not copied, personal to this drive: Vault, Documents, Games, Drivers, Fedora save file' 'No se copia, es personal de este disco: Vault, Documents, Games, Drivers, archivo de Fedora'), (Size $personalBytes)) DarkGray }
if ($need + 2GB -gt $free + $goneBytes) {
  Say ('  ' + ((T 'Not enough space: needs {0} plus 2 GB free on that disk.' 'No hay espacio: necesita {0} más 2 GB libres en ese disco.') -f (Size $need))) Red
  if ($Mode -eq 'Full') { Say ('  ' + (T 'Choose Pocket instead, or free some space.' 'Elija Pocket, o libere espacio.')) }
  Wait-Close; exit 1
}
if ($need -gt 1GB) { Say ('  ' + ((T 'About {0} minutes from a USB 3 drive.' 'Unos {0} minutos desde un disco USB 3.') -f [math]::Max(1.0, [math]::Round($need / 100MB / 60)))) }
if (-not $Yes -and (-not $asked -or $Mode -eq 'Full') -and (Read-Host ('  ' + (T 'Continue? (Y/n)' '¿Continuar? (S/n)'))) -match '^[nN]') { exit 0 }
if ($gone) {
  Say ('  ' + ((T '{0} installed before is not part of this choice.' '{0} instalado antes no es parte de esta opción.') -f (Size $goneBytes))) Yellow
  if ($Yes -or (Read-Host ('  ' + (T 'Remove it to free the space? (Y/n)' '¿Quitarlo para liberar espacio? (S/n)'))) -notmatch '^[nN]') {
    Stop-Installed
    foreach ($g in $gone) { Remove-Item -LiteralPath $g -Recurse -Force -ErrorAction SilentlyContinue }
  }
}

# ---------------- copy, step by step ----------------
Stop-Installed
New-Item -ItemType Directory -Force "$Path\Mux" | Out-Null
$script:stepN = 0; $stepT = $plan.Count + 1
function Step($m) { $script:stepN++; Say ("`n  [{0}/{1}] {2}" -f $script:stepN, $stepT, $m) Cyan }
$buf = New-Object byte[] (4MB)
function Show-Line($pct, $done, $total, $mbs, $name) {
  if ($name.Length -gt 34) { $name = $name.Substring(0, 31) + '...' }
  Write-Host -NoNewline ("`r      {0,3}%  {1} / {2}  {3,4:N0} MB/s  {4,-34}" -f $pct, (Size $done), (Size $total), $mbs, $name)
}
# Copies into <file>.part first and renames at the end, so a stopped copy is never taken for a whole file.
function Copy-Files($files) {
  $todo = @($files | Where-Object { -not (Test-Same $_) })
  if (-not $todo) { Say ('      ' + (T 'already up to date' 'ya está al día')) DarkGray; return }
  $total = [math]::Max(1.0, (Get-Bytes $todo)); $done = 0.0; $sw = [Diagnostics.Stopwatch]::StartNew(); $last = -1000
  foreach ($f in $todo) {
    $dest = Join-Path $Path (Get-Rel $f.FullName); $dd = Split-Path $dest
    if (-not (Test-Path -LiteralPath $dd)) { New-Item -ItemType Directory -Force $dd | Out-Null }
    $part = "$dest.part"
    $in = [IO.File]::OpenRead($f.FullName)
    try {
      $out = [IO.File]::Create($part)
      try {
        while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
          $out.Write($buf, 0, $n); $done += $n
          if ($sw.ElapsedMilliseconds - $last -ge 500) { $last = $sw.ElapsedMilliseconds; Show-Line ([int](100 * $done / $total)) $done $total ($done / 1MB / [math]::Max(0.5, $sw.Elapsed.TotalSeconds)) $f.Name }
        }
      } finally { $out.Dispose() }
    } finally { $in.Dispose() }
    if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Force }
    Move-Item -LiteralPath $part $dest
    (Get-Item -LiteralPath $dest -Force).LastWriteTimeUtc = $f.LastWriteTimeUtc
  }
  Show-Line 100 $done $total ($done / 1MB / [math]::Max(0.5, $sw.Elapsed.TotalSeconds)) (T 'done' 'listo'); Write-Host ''
}
foreach ($s in $plan) {
  Step ("{0} ({1})" -f $s.t, (Size (Get-Bytes $s.f)))
  Copy-Files $s.f
  # An older copy of the same book (another date) is removed once the new one is in place.
  foreach ($z in @($s.f | Where-Object { $_.Extension -eq '.zim' -and (Get-Rel $_.FullName) -like 'Knowledge\*' })) {
    $base = $z.Name -replace '_\d{4}-\d\d\.zim$', ''
    Get-ChildItem "$Path\Knowledge\*.zim" -File -ErrorAction SilentlyContinue | Where-Object { ($_.Name -replace '_\d{4}-\d\d\.zim$', '') -eq $base -and -not $wantRel.Contains("Knowledge\$($_.Name)") } | Remove-Item -Force
  }
}

# ---------------- finish ----------------
Step $(if ($NoShortcuts) { T 'Finishing (no shortcuts: -NoShortcuts)' 'Terminando (sin accesos directos: -NoShortcuts)' } else { T 'Adding the Start menu and desktop shortcuts...' 'Agregando los accesos en Inicio y el escritorio...' })
# Remember what was installed (the launcher looks for install.json to know it runs from the PC) and which files, so a later
# smaller choice can remove what it no longer uses.
$ver = (Get-Content "$src\Mux\web\cards.json" -Raw | ConvertFrom-Json).version
[ordered]@{ mode = $Mode; installed = (Get-Date -Format 'yyyy-MM-dd HH:mm'); version = $ver; model = $(if ($Mode -ne 'Companion' -and $model) { $rt.model } else { $null })
  phoneKit = [bool]($Mode -ne 'Companion' -or $addKit); lang = $(if ($script:es) { 'es' } else { 'en' }) } | ConvertTo-Json | Set-Content "$Path\Mux\install.json" -Encoding UTF8
[IO.File]::WriteAllLines($listFile, [string[]]@($wantRel), (New-Object Text.UTF8Encoding $false))
$size = [int]((Get-ChildItem $Path -Recurse -File -Force | Measure-Object Length -Sum).Sum / 1KB)
if (-not $NoShortcuts) {
  # Start menu + desktop shortcuts, and an entry in Settings > Apps so it can be removed like any app.
  $ws = New-Object -ComObject WScript.Shell
  $oldShortcuts | Where-Object { (Test-Path -LiteralPath $_) -and (Test-OurShortcut $_) } | ForEach-Object { Remove-Item -LiteralPath $_ -Force -ErrorAction SilentlyContinue }
  foreach ($l in $shortcuts) {
    $s = $ws.CreateShortcut($l); $s.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Minimized -File `"$Path\Mux\bugout-mux.ps1`""
    $s.WorkingDirectory = "$Path\Mux"; $s.IconLocation = "$env:SystemRoot\System32\shell32.dll,43"; $s.Description = 'Bugout Kit: emergency cards, offline AI and library'; $s.Save()
  }
  New-Item $regKey -Force | Out-Null
  @{ DisplayName = 'Bugout Kit'; DisplayVersion = "$ver"; Publisher = 'Bugout Disk'; InstallLocation = $Path; EstimatedSize = $size; NoModify = 1; NoRepair = 1
    UninstallString = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$Path\Mux\install-bugout.ps1`" -Uninstall -Path `"$Path`"" }.GetEnumerator() |
    ForEach-Object { New-ItemProperty $regKey -Name $_.Key -Value $_.Value -PropertyType $(if ($_.Value -is [int]) { 'DWord' } else { 'String' }) -Force | Out-Null }
}

$openIt = if ($NoShortcuts) { "$Path\Mux\bugout-mux.ps1" } else { T "the desktop or Start menu: 'Bugout Kit'" "el escritorio o el menú Inicio: 'Bugout Kit'" }
Say ("`n  {0}" -f ((T 'Done: Bugout Kit {0} installed ({1}). Open it from {2}.' 'Listo: Bugout Kit {0} instalado ({1}). Ábralo desde {2}.') -f $modeName, (Size ($size * 1KB)), $openIt)) Green
switch ($Mode) {
  'Companion' {
    Say ('  ' + (T 'Plug in the Bugout Disk any time: the AI and full library switch on by themselves.' 'Conecte el disco Bugout cuando quiera: la IA y la biblioteca se encienden solas.'))
    if ($addKit) { Say ('  ' + (T 'Tools > Set up a phone installs the apps on a phone with no drive. The phone gets its AI and books from the drive, or downloads them (Tools > This phone).' 'Herramientas > Preparar un teléfono instala las apps sin el disco. El teléfono toma su IA y libros del disco, o los descarga (Herramientas > Este teléfono).')) }
  }
  'Pocket' { Say ('  ' + (T 'It works with no drive, including Tools > Set up a phone. Plugging the drive in adds the full library (and a bigger AI if this PC can run one).' 'Funciona sin el disco, también Herramientas > Preparar un teléfono. Con el disco conectado se agrega toda la biblioteca (y una IA mayor si esta PC puede).')) }
  'Full' {
    Say ('  ' + (T 'This PC now has everything that was on the drive. To make a Bugout drive for someone, with no internet:' 'Esta PC ahora tiene todo lo del disco. Para crear un disco Bugout para alguien, sin internet:'))
    Say ('    1. ' + (T 'Plug in a USB drive (as big as this copy, or pick less in step 3).' 'Conecte un disco USB (tan grande como esta copia, o elija menos en el paso 3).'))
    Say ('    2. ' + (T "Open Bugout Kit > Tools > Make a Bugout drive > Add Bugout to a drive." "Abra Bugout Kit > Herramientas > Crear un disco Bugout > Agregar Bugout a un disco."))
    Say ('    3. ' + (T 'In Storage, tick what to put on it: it is copied from this PC.' 'En Espacio, marque qué poner: se copia desde esta PC.'))
    Say ('  ' + (T 'A bootable drive (boot menu) needs internet once, to download Ventoy.' 'Un disco arrancable (menú de arranque) necesita internet una vez, para bajar Ventoy.')) DarkGray
  }
}
Say ('  ' + (T 'Run this again after updating the drive to update the PC copy.' 'Ábralo otra vez después de actualizar el disco para actualizar la copia de la PC.'))
# -Launch (Setup.cmd in the downloaded app): open it now; its first screen sets up the AI and library.
if ($Launch) { Start-Process powershell -WindowStyle Minimized -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$Path\Mux\bugout-mux.ps1`""; exit 0 }
Wait-Close
