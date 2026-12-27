# Update my reader: puts this app's emergency cards on an e-paper reader with InkMux, with no internet.
# Loaded by bugout-mux.ps1. Two ways in: the reader on its USB cable, or its SD card in this PC.
# The files go to a waiting folder (bugout-new), pack.json last. The reader takes them the next time Bugout is opened there:
# it checks every file against pack.json and changes all of them together, or keeps the cards it has.
$script:readerFiles = 'cards.json', 'cards-es.json', 'emergency.json'

function Get-CardPack($web) {
  # The pack in this app. Stops if any file is not exactly what pack.json says: damaged cards never leave this PC.
  $f = Join-Path $web 'pack.json'
  if (-not (Test-Path -LiteralPath $f)) { throw 'This copy of Bugout Kit has no card pack. Update Bugout Kit first.' }
  $p = [IO.File]::ReadAllText($f) | ConvertFrom-Json
  if ($p.format -ne 1 -or "$($p.version)" -notmatch '^\d{4}-\d\d-\d\d[a-z]?$' -or (@($p.files).name -join ' ') -ne ($script:readerFiles -join ' ')) { throw 'The card pack in this app cannot be read. Update Bugout Kit.' }
  foreach ($x in $p.files) {
    $c = Join-Path $web $x.name
    if (-not (Test-Path -LiteralPath $c) -or (Get-Item -LiteralPath $c).Length -ne $x.bytes -or (Get-FileHash -LiteralPath $c -Algorithm SHA256).Hash -ne $x.sha256) { throw "$($x.name) in this app is damaged. Update or reinstall Bugout Kit." }
  }
  $p
}
function Get-PackVersion($text) { try { $v = "$(($text | ConvertFrom-Json).version)"; if ($v -match '^\d{4}-\d\d-\d\d[a-z]?$') { $v } } catch {} }

# ---- the reader's SD card in this PC ----
function Find-ReaderCards {
  # A card is a reader's when it has the reader's own settings folder. Windows' drive and Bugout drives never count.
  $sys = [IO.Path]::GetPathRoot($env:SystemRoot)
  foreach ($d in [IO.DriveInfo]::GetDrives()) {
    if ($d.DriveType -notin 'Removable', 'Fixed' -or $d.Name -eq $sys -or -not $d.IsReady) { continue }
    $r = $d.Name.TrimEnd('\')
    if ((Test-Path "$r\Mux\bugout-mux.ps1") -or -not ((Test-Path "$r\.crossmux") -or (Test-Path "$r\.crosspoint"))) { continue }
    $v = $null; foreach ($n in 'pack.json', 'cards.json') { if (-not $v -and (Test-Path "$r\bugout\$n")) { $v = Get-PackVersion ([IO.File]::ReadAllText("$r\bugout\$n")) } }
    [ordered]@{ to = $r; label = $d.VolumeLabel; has = $v }
  }
}
function Send-CardsToFolder($web, $root, $pack, $tick) {
  $dir = "$root\bugout-new"; New-Item -ItemType Directory -Force $dir | Out-Null
  Remove-Item -LiteralPath "$dir\pack.json" -Force -ErrorAction SilentlyContinue   # an unfinished copy is never taken
  $done = 0
  foreach ($x in $pack.files) {
    if ($tick) { & $tick $done $x.name }
    Copy-Item -LiteralPath (Join-Path $web $x.name) "$dir\$($x.name)" -Force
    if ((Get-FileHash -LiteralPath "$dir\$($x.name)" -Algorithm SHA256).Hash -ne $x.sha256) { throw "$($x.name) did not copy correctly. Is the card full or write-protected? The reader keeps the cards it has." }
    $done += $x.bytes
  }
  Copy-Item -LiteralPath (Join-Path $web 'pack.json') "$dir\pack.json" -Force
}

# ---- the reader on its USB cable (InkMux's own file protocol; works only while the reader shows Home) ----
function Find-ReaderPorts {
  # COM ports of ESP32-S3 devices (USB 303A:1001). Other gadgets use the same number, so the reader is confirmed when asked.
  $on = @([IO.Ports.SerialPort]::GetPortNames())
  @(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Enum\USB' -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -like 'VID_303A&PID_1001*' } | ForEach-Object {
    Get-ChildItem $_.PSPath -ErrorAction SilentlyContinue | ForEach-Object { (Get-ItemProperty "$($_.PSPath)\Device Parameters" -ErrorAction SilentlyContinue).PortName } } |
    Where-Object { $_ -and $on -contains $_ } | Select-Object -Unique)
}
$script:crcTable = $null
function Get-Crc32([byte[]]$data) {
  if (-not $script:crcTable) { $script:crcTable = [long[]]@(foreach ($n in 0..255) { [long]$c = $n; foreach ($k in 1..8) { $c = if ($c -band 1) { 0xEDB88320L -bxor ($c -shr 1) } else { $c -shr 1 } }; $c }) }
  $t = $script:crcTable; [long]$c = 4294967295L
  foreach ($b in $data) { $c = $t[($c -bxor $b) -band 255] -bxor ($c -shr 8) }
  [BitConverter]::GetBytes([uint32]($c -bxor 4294967295L))
}
function Read-ReaderByte($s, $until) {
  while ($true) {
    $b = -2
    try { $b = $s.ReadByte() } catch [TimeoutException] {} catch [IO.IOException] { if ($_.Exception.InnerException -isnot [Net.Sockets.SocketException] -or $_.Exception.InnerException.SocketErrorCode -ne 'TimedOut') { throw 'The reader was unplugged or restarted.' } }
    if ($b -ge 0) { return $b }
    if ($b -eq -1) { throw 'The reader was unplugged or restarted.' }
    if ((Get-Date) -gt $until) { throw 'The reader did not answer. Keep it on and on its Home screen, then try again.' }
  }
}
function Assert-ReaderLine($l) {
  if ($l -notmatch 'ERR:(\S+)') { return }
  if ($Matches[1] -like 'not_on_home*') { throw 'Go to the Home screen on the reader, then try again.' }
  throw "The reader answered: $($Matches[1])"
}
function Read-ReaderLine($s, $want, $sec) {
  # The next line that starts with one of the wanted words. The reader's log lines share the cable: they are skipped.
  $until = (Get-Date).AddSeconds($sec); $sb = New-Object Text.StringBuilder
  while ($true) {
    $b = Read-ReaderByte $s $until
    if ($b -ne 10) { if ($sb.Length -lt 4096) { [void]$sb.Append([char]$b) }; continue }
    $l = $sb.ToString().TrimEnd("`r"); [void]$sb.Clear()
    if ($l.StartsWith('ERR:')) { Assert-ReaderLine $l }
    foreach ($w in $want) { if ($l.StartsWith($w)) { return $l } }
  }
}
function Send-ReaderCommand($s, $letter, $path) {
  $p = [Text.Encoding]::UTF8.GetBytes($path)
  $b = [Text.Encoding]::ASCII.GetBytes("CMND$letter") + [BitConverter]::GetBytes([uint16]$p.Length) + $p
  $s.Write($b, 0, $b.Length); $s.Flush()
}
function Get-ReaderList($s, $path) {
  Send-ReaderCommand $s 'A' $path; [void](Read-ReaderLine $s @('DIR:') 6)
  while ($true) { $l = Read-ReaderLine $s @('d|', 'f|', 'END') 10; if ($l -eq 'END') { return }; ($l -split '\|')[1] }
}
function Read-ReaderFile($s, $path) {
  Send-ReaderCommand $s 'T' $path; [void](Read-ReaderLine $s @('READY') 10); $until = (Get-Date).AddSeconds(20)
  $n = [byte[]]@(1..4 | ForEach-Object { Read-ReaderByte $s $until }); $size = [BitConverter]::ToUInt32($n, 0)
  if ($size -gt 4096) { throw 'pack.json on the reader is too big.' }
  $d = New-Object byte[] $size; for ($i = 0; $i -lt $size; $i++) { $d[$i] = Read-ReaderByte $s $until }
  $c = [byte[]]@(1..4 | ForEach-Object { Read-ReaderByte $s $until })
  if ([BitConverter]::ToUInt32($c, 0) -ne [BitConverter]::ToUInt32((Get-Crc32 $d), 0)) { throw 'The cable garbled an answer. Try again.' }
  [Text.Encoding]::UTF8.GetString($d)
}
function Write-ReaderFile($s, $path, [byte[]]$data, $tick, $base, $name) {
  Send-ReaderCommand $s 'W' $path
  $n = [BitConverter]::GetBytes([uint32]$data.Length); $s.Write($n, 0, 4); $s.Flush(); [void](Read-ReaderLine $s @('READY') 10)
  for ($o = 0; $o -lt $data.Length; $o += 256) {
    if ($tick -and $o % 4096 -eq 0) { & $tick ($base + $o) $name }
    $s.Write($data, $o, [math]::Min(256, $data.Length - $o)); $s.Flush()
    # The reader answers each piece with one byte (6); its log text may come first.
    $until = (Get-Date).AddSeconds(45); $sb = New-Object Text.StringBuilder
    while (($b = Read-ReaderByte $s $until) -ne 6) { if ($b -eq 10) { Assert-ReaderLine $sb.ToString(); [void]$sb.Clear() } else { [void]$sb.Append([char]$b) } }
  }
  $c = Get-Crc32 $data; $s.Write($c, 0, 4); $s.Flush(); [void](Read-ReaderLine $s @('OK') 60)
}
function Send-CardsToStream($web, $s, $pack, $tick) {
  # Returns the version the reader had ('' when none).
  $root = @(Get-ReaderList $s '/')
  # A reader that hides hidden folders (the normal setting) leaves its own out of the list, but refuses by name when asked for it.
  $ours = $root -contains '.crossmux' -or $root -contains '.crosspoint'
  if (-not $ours) { try { [void]@(Get-ReaderList $s '/.crossmux') } catch { $ours = "$($_.Exception.Message)" -like '*protected_path*' } }
  if (-not $ours) { throw 'What is plugged in is not an InkMux reader.' }
  $had = ''
  if ($root -contains 'bugout' -and @(Get-ReaderList $s '/bugout') -contains 'pack.json') { $had = "$(Get-PackVersion (Read-ReaderFile $s '/bugout/pack.json'))" }
  # An unfinished copy is never taken: its pack.json goes first, and the new one is written last.
  if ($root -contains 'bugout-new' -and @(Get-ReaderList $s '/bugout-new') -contains 'pack.json') { Send-ReaderCommand $s 'R' '/bugout-new/pack.json'; [void](Read-ReaderLine $s @('OK') 30) }
  $base = 0
  foreach ($x in $pack.files) { Write-ReaderFile $s "/bugout-new/$($x.name)" ([IO.File]::ReadAllBytes((Join-Path $web $x.name))) $tick $base $x.name; $base += $x.bytes }
  Write-ReaderFile $s '/bugout-new/pack.json' ([IO.File]::ReadAllBytes((Join-Path $web 'pack.json'))) $null 0 'pack.json'
  $had
}
function Send-CardsToPort($web, $port, $pack, $tick) {
  $sp = New-Object IO.Ports.SerialPort $port, 115200; $sp.ReadTimeout = 500; $sp.WriteTimeout = 10000
  # DTR and RTS stay off: on this chip, switching them can restart the reader.
  $sp.DtrEnable = $false; $sp.RtsEnable = $false
  try { $sp.Open() } catch { throw "Could not open $port. Close any other program that is using the reader, then plug it in again." }
  try { Start-Sleep -Milliseconds 300; $sp.DiscardInBuffer(); Send-CardsToStream $web $sp.BaseStream $pack $tick } finally { try { $sp.Close() } catch {} }
}
