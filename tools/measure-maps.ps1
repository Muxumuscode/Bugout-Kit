# Measure the real download size of each map region (tools/make-map-list.py regions), with the PC app's own map
# cutter in measure-only mode: it reads only the planet's index, no map tiles. Results go to map-sizes.json; a stopped
# run continues where it stopped. Whole countries first; states only where the country is too big for one map.
#   powershell -File tools\measure-maps.ps1 [-Regions <map-regions.json>] [-Sizes <map-sizes.json>]
#   -Part 0 -Of 6   one of 6 runs side by side (each takes every 6th country and writes <Sizes>.0 ... .5; merge with -Merge)
param([string]$Regions = (Join-Path $env:TEMP 'map-regions.json'), [string]$Sizes = (Join-Path $env:TEMP 'map-sizes.json'), [double]$MaxWhole = 2.5e9, [int]$Part = 0, [int]$Of = 1, [switch]$Merge)
$ErrorActionPreference = 'Stop'
$app = [IO.File]::ReadAllText((Join-Path (Split-Path $PSScriptRoot) 'mux\pc\bugout-mux.ps1'))
$m = [regex]::Match($app, "(?s)\`$script:pk\.mapCode = @'\r?\n(.*?)\r?\n'@")
if (-not $m.Success) { throw 'Map cutter not found in bugout-mux.ps1' }
# Keep the planet's index pieces between regions of the same country (they are read once, not per region).
$code = $m.Groups[1].Value.Replace('Dictionary<ulong, List<E>> leafCache = new', 'public static void ClearCache() { leafCache.Clear(); }' + "`n  static Dictionary<ulong, List<E>> leafCache = new")
Add-Type -TypeDefinition $code
$builds = Invoke-RestMethod 'https://build-metadata.protomaps.dev/builds.json' -Headers @{ 'User-Agent' = 'BugoutMux-map-list' }
$key = (@($builds) | Where-Object { $_.key -match '^\d{8}\.pmtiles$' } | Sort-Object key | Select-Object -Last 1).key
$url = "https://build.protomaps.com/$key"; Write-Host "Planet: $url"
$rs = Get-Content $Regions -Raw -Encoding UTF8 | ConvertFrom-Json
$out = if ($Of -gt 1) { "$Sizes.$Part" } else { $Sizes }
$done = @{}; foreach ($f in @($Sizes) + @(0..([math]::Max(0, $Of - 1)) | ForEach-Object { "$Sizes.$_" })) { if (Test-Path $f) { (Get-Content $f -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $done[$_.Name] = $_.Value } } }
if ($Merge) { [IO.File]::WriteAllText($Sizes, ($done | ConvertTo-Json -Compress)); Write-Host "Merged $($done.Count) sizes -> $Sizes"; exit 0 }
function Save-Sizes { [IO.File]::WriteAllText($out, ($done | ConvertTo-Json -Compress)) }
function Measure-Region($r) {
  if ($done.ContainsKey($r.id)) { return $done[$r.id] }
  $x = New-Object PmExtract; $x.Url = $url; $x.MeasureOnly = $true; $x.MaxZoom = 15; $x.UA = 'BugoutMux-map-list'
  $x.MinLon = $r.bbox[0]; $x.MinLat = $r.bbox[1]; $x.MaxLon = $r.bbox[2]; $x.MaxLat = $r.bbox[3]
  $sw = [Diagnostics.Stopwatch]::StartNew()
  try { $x.Run(); $s = [double]$x.FileSize } catch { $s = 0; Write-Host ("  {0}: {1}" -f $r.id, $_.Exception.Message) -ForegroundColor DarkGray }
  $done[$r.id] = $s; Save-Sizes
  Write-Host ("{0,-22} {1,9:N0} MB  {2,5:N1} s  {3}" -f $r.id, ($s / 1MB), $sw.Elapsed.TotalSeconds, $(if ($r.area) { "$($r.country): $($r.area)" } else { $r.country }))
  $s
}
$byCountry = @($rs | Group-Object cc)
for ($gi = $Part; $gi -lt $byCountry.Count; $gi += $Of) {
  $g = $byCountry[$gi]
  [PmExtract]::ClearCache()
  $whole = @($g.Group | Where-Object { -not $_.area })
  $ws = if ($whole) { Measure-Region $whole[0] } else { $null }
  $needStates = -not $whole -or ($ws -gt $MaxWhole)
  if ($needStates) { foreach ($r in @($g.Group | Where-Object { $_.area })) { [void](Measure-Region $r) } }
}
Write-Host ("Measured {0} regions -> {1}" -f $done.Count, $Sizes)
