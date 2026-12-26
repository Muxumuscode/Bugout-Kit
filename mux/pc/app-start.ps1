# Bugout Kit: starting again after an update, and noticing that it is already open.
# Loaded by bugout-mux.ps1, which starts this file's functions before anything else runs.

# The ports on this PC that something listens on (no connection attempts, so it takes no time).
function Get-ListeningPorts { @([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | ForEach-Object { $_.Port }) }

# What the copy on this port says about itself, or nothing.
function Get-CopyInfo([int]$p, [int]$ms = 5000) {
  try {
    $w = [Net.WebRequest]::Create("http://localhost:$p/mux.json"); $w.Timeout = $ms; $w.ReadWriteTimeout = $ms; $w.Proxy = $null
    $r = $w.GetResponse()
    try { $i = (New-Object IO.StreamReader($r.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json } finally { $r.Close() }
    if ($i.platform -eq 'pc' -and $i.version) { $i }
  } catch {}
}

# Copies of the app that this Windows user has open and that started before this one.
# "Before" matters: of two copies started together, only the later one gives way.
function Get-OlderCopies {
  $me = Get-CimInstance Win32_Process -Filter "ProcessId=$PID"
  @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object {
    $_.ProcessId -ne $PID -and $_.SessionId -eq $me.SessionId -and $_.CommandLine -match '(-File |& )["'']?[^"'']*\\bugout-mux\.ps1' -and
    ($_.CreationDate -lt $me.CreationDate -or ($_.CreationDate -eq $me.CreationDate -and $_.ProcessId -lt $me.ProcessId)) })
}

# The address of the copy that is already open, or nothing. One that is still starting gets some seconds to answer;
# one that never answers does not stop this copy from opening.
function Find-OpenCopy([int]$first, [int]$seconds = 20) {
  $end = (Get-Date).AddSeconds($seconds)
  while ($true) {
    $ids = @(Get-OlderCopies | ForEach-Object { [int]$_.ProcessId }); if (-not $ids) { return }
    $open = Get-ListeningPorts
    foreach ($p in $first..($first + 8)) {
      if ($open -notcontains $p) { continue }
      $i = Get-CopyInfo $p
      if ($i -and (-not $i.pid -or $ids -contains [int]$i.pid)) { return "http://localhost:$p/" }   # versions before 2026.12.30 send no pid
    }
    if ((Get-Date) -ge $end) { return }
    Start-Sleep -Milliseconds 500
  }
}

# Starts the new copy and stays until it answers on $p. True when it does; false when it closed or never answered.
function Start-NewCopy([string]$script, [string[]]$more, [int]$p, [int]$seconds = 60) {
  $new = $null
  try { $new = Start-Process powershell -PassThru -ErrorAction Stop -ArgumentList (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script`"", '-NoWindow') + @($more | Where-Object { $_ })) } catch { return $false }
  $end = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $end) {
    if ($new.HasExited) { return $false }
    if ((Get-ListeningPorts) -contains $p -and (Get-CopyInfo $p)) { return $true }
    Start-Sleep -Milliseconds 400
  }
  Stop-Process -Id $new.Id -Force -ErrorAction SilentlyContinue
  Start-Sleep 2   # its helper stops the library and AI it had started
  $false
}
