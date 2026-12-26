# Runs the PC app for real (a scratch copy, other ports) and checks starting again and opening it twice.
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\app-start.test.ps1
# Takes about a minute. Needs no internet and does not touch a Bugout Kit that is open.
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
$t = Join-Path $env:TEMP "bugout-start-test-$PID"; $mux = Join-Path $t 'Mux'
New-Item -ItemType Directory -Force $mux, "$t\local" | Out-Null
Copy-Item "$repo\mux\pc\*.ps1" $mux; Copy-Item "$repo\mux\web" "$mux\web" -Recurse
$app = Join-Path $mux 'bugout-mux.ps1'; $first = 18190
$text = [IO.File]::ReadAllText($app)
$ports = '$port = 8090; $llamaPort = 8080; $kiwixPort = 8081; $meshPort = 8092; $meshcorePort = 8093; $shareKiwixPort = 8082; $sharePort = 8085'
if (-not $text.Contains($ports)) { throw 'The ports line changed: update this test.' }
$text = $text.Replace($ports, "`$port = $first; `$llamaPort = 18180; `$kiwixPort = 18181; `$meshPort = 18200; `$meshcorePort = 18201; `$shareKiwixPort = 18182; `$sharePort = 18185")
# Instead of a browser window, a line in a file. Only this scratch copy counts as "open".
$text = $text -replace '(?m)^function Open-AppWindow.*$', "function Open-AppWindow(`$u, `$size) { Add-Content '$t\opened.txt' `$u }"
[IO.File]::WriteAllText($app, $text)
$startFile = Join-Path $mux 'app-start.ps1'
$good = [IO.File]::ReadAllText($startFile).Replace('[^"'']*\\bugout-mux\.ps1', '[^"'']*bugout-start-test-' + $PID + '\\Mux\\bugout-mux\.ps1')
[IO.File]::WriteAllText($startFile, $good)
$env:LOCALAPPDATA = "$t\local"
. $startFile
$bad = 0
function Check($ok, $what) { if ($ok) { "  ok    $what" } else { "  FAIL  $what"; $script:bad++ } }
function Copies { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match "bugout-start-test-$PID\\Mux\\bugout-mux\.ps1" }) }
function Wait-Copy($not) { foreach ($i in 1..240) { $c = Get-CopyInfo $first 2000; if ($c -and $c.token -ne $not) { return $c }; Start-Sleep -Milliseconds 250 } }
function Launch($more) { Start-Process powershell -PassThru -WindowStyle Hidden -ArgumentList (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$app`"", '-NoAI') + $more) }
function Restart($c) { $w = [Net.WebRequest]::Create("http://localhost:$first/packs/restart?token=$($c.token)"); $w.Method = 'POST'; $w.ContentLength = 0; $w.Proxy = $null; $w.GetResponse().Close() }
try {
  $p1 = Launch @(); $c = Wait-Copy ''
  Check ($c.pid -eq $p1.Id) 'opens'
  Check (@(Get-Content "$t\opened.txt").Count -eq 1) 'shows its window'

  $p2 = Launch @(); $null = $p2.WaitForExit(30000)
  Check $p2.HasExited 'a second start closes itself'
  Check (@(Get-Content "$t\opened.txt")[-1] -eq "http://localhost:$first/") 'after showing the open one'
  Check (@(Copies).Count -eq 1) 'one copy stays'

  foreach ($n in 1..4) {
    $old = $c; Restart $c; $c = Wait-Copy $old.token
    Check ($c -and $c.pid -ne $old.pid) "restart $n comes back as a new copy"
    $gone = Get-Process -Id $old.pid -ErrorAction SilentlyContinue; if ($gone) { $null = $gone.WaitForExit(8000) }
    Check (@(Copies).Count -eq 1) 'and the old one closes'
  }

  # A new copy that closes at once, both times: the old window has to carry on with the new version itself.
  [IO.File]::WriteAllText($startFile, $good + "`nif (`$NoWindow -and `$PID -ne $($c.pid)) { [Environment]::Exit(3) }`n")
  $old = $c; Restart $c; $c = Wait-Copy $old.token
  Check ($c -and $c.pid -eq $old.pid) 'when Windows cannot start the new copy, the open window runs it'
  # From there, a normal restart still works.
  [IO.File]::WriteAllText($startFile, $good)
  $old = $c; Restart $c; $c = Wait-Copy $old.token
  Check ($c -and $c.pid -ne $old.pid) 'and the next restart is a normal one'
} finally {
  Copies | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep 3; Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue
}
if ($bad) { "$bad failed"; exit 1 } else { 'All start checks passed' }
