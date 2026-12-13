# Ask Bugout - accuracy-first model picker (Windows).
# Picks the MOST ACCURATE model that fits this PC's memory. Speed is never the criterion.
# -Quiet: no banner (Bugout Mux prints its own). -MaxNeedGB: only consider models up to this size (the PC installer's Pocket mode).
param([string]$Force, [switch]$PickOnly, [switch]$Quiet, [double]$MaxNeedGB = 0)
$ErrorActionPreference = 'SilentlyContinue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $here

# Tiers, most accurate first. NeedGB = weights + context cache + overhead.
$tiers = @(
  @{ Name = 'Qwen3.5-35B-A3B (best accuracy)'; File = 'Qwen3.5-35B-A3B-Q4_K_M.gguf'; NeedGB = 24.0; Ctx = 16384; Excerpts = 3 },
  @{ Name = 'Qwen3.5-9B (strong)';              File = 'Qwen3.5-9B-Q4_K_M.gguf';      NeedGB = 7.5;  Ctx = 16384; Excerpts = 3 },
  @{ Name = 'Qwen3.5-4B (good)';                File = 'Qwen3.5-4B-Q4_K_M.gguf';      NeedGB = 4.2;  Ctx = 12288; Excerpts = 2 },
  @{ Name = 'Qwen3.5-2B (basic fallback)';      File = 'Qwen3.5-2B-Q4_K_M.gguf';      NeedGB = 2.3;  Ctx = 8192;  Excerpts = 2 }
)

# --- Hardware detection ---
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
$gpus = @()
$smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
if (-not $smi) { $p = "$env:SystemRoot\System32\nvidia-smi.exe"; if (Test-Path $p) { $smi = $p } }
if ($smi) {
  & $smi --query-gpu=name,memory.total --format=csv,noheader,nounits 2>$null | ForEach-Object {
    $a = $_ -split ','; if ($a.Count -ge 2) { $gpus += [pscustomobject]@{ Name = $a[0].Trim(); VramGB = [math]::Round([double]$a[1] / 1024, 1); Usable = $true } } }
}
Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue | ForEach-Object {
  $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
  if ($p.DriverDesc -and $p.'HardwareInformation.qwMemorySize') {
    $gb = [math]::Round([double]$p.'HardwareInformation.qwMemorySize' / 1GB, 1)
    $isAmd = $p.DriverDesc -match 'Radeon RX|Radeon Pro|Radeon \d{3,4}M?\b' -and $gb -ge 2
    if ($isAmd -and -not ($gpus | Where-Object Name -eq $p.DriverDesc)) { $gpus += [pscustomobject]@{ Name = $p.DriverDesc; VramGB = $gb; Usable = $true } }
  }
}
$vramGB = ($gpus | Where-Object Usable | Measure-Object VramGB -Sum).Sum; if (-not $vramGB) { $vramGB = 0 }
$budget = [math]::Round(($ramGB - 2.5) + $vramGB * 0.95, 1)   # leave ~2.5 GB of RAM for Windows

# --- Choose ---
$choice = $null
foreach ($t in $tiers) {
  if (-not (Test-Path "models\$($t.File)")) { continue }
  if ($MaxNeedGB -gt 0 -and $t.NeedGB -gt $MaxNeedGB) { continue }
  if ($Force -and $t.File -notmatch [regex]::Escape($Force)) { continue }
  if ($Force -or $budget -ge $t.NeedGB) { $choice = $t; break }
}
if (-not $choice) { $choice = $tiers | Where-Object { (Test-Path "models\$($_.File)") -and ($MaxNeedGB -le 0 -or $_.NeedGB -le $MaxNeedGB) } | Select-Object -Last 1 }

$speed = if ($vramGB -ge $choice.NeedGB) { 'fast (fits entirely on the graphics card)' }
         elseif ($vramGB -ge 4) { 'moderate (split between graphics card and RAM) - answers may take 30 s to 2 min' }
         else { 'slow (CPU only) - answers may take 1 to 5 min' }

$gpuText = if ($gpus) { ($gpus | ForEach-Object { "$($_.Name) $($_.VramGB) GB" }) -join ', ' } else { 'none usable (CPU mode)' }
if (-not $Quiet) {
Write-Host ''
Write-Host '  ============================================================' -ForegroundColor DarkYellow
Write-Host '   ASK BUGOUT  -  accuracy first, speed second' -ForegroundColor Yellow
Write-Host '  ============================================================' -ForegroundColor DarkYellow
Write-Host ("   This PC : {0} GB RAM | GPU: {1}" -f $ramGB, $gpuText)
Write-Host ("   Memory budget for AI : {0} GB" -f $budget)
Write-Host ("   Chosen  : {0}" -f $choice.Name) -ForegroundColor Green
Write-Host ("   Speed   : {0}" -f $speed)
if ($budget -lt $choice.NeedGB) { Write-Host ('   WARNING: you forced a model that needs ~{0} GB but this PC has ~{1} GB.' -f $choice.NeedGB, $budget) -ForegroundColor Red; Write-Host '   It may be EXTREMELY slow or freeze. Close this window and run Ask Bugout.cmd without a model name.' -ForegroundColor Red }
Write-Host '   This is the MOST ACCURATE model this PC can run. In an emergency,'
Write-Host '   a careful slow answer beats a fast wrong one. Please be patient.'
Write-Host '   Keep this window open while you use Ask Bugout. Close it to stop.'
Write-Host '  ============================================================' -ForegroundColor DarkYellow
Write-Host ''
}

# Tell the web page what was picked
@{ model = $choice.Name; file = $choice.File; need = $choice.NeedGB; speed = $speed; ram = $ramGB; gpu = $gpuText; budget = $budget; excerpts = $choice.Excerpts; ctx = $choice.Ctx } |
  ConvertTo-Json | Set-Content -Path 'webui\runtime.json' -Encoding UTF8

if ($PickOnly) { return }

# Start the offline library server
$zims = Get-ChildItem '..\Knowledge\*.zim' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }
if ($zims) { Start-Process -FilePath 'kiwix-tools-win\kiwix-serve.exe' -ArgumentList (@('--address=127.0.0.1', '--port=8081') + ($zims | ForEach-Object { "`"$_`"" })) -WindowStyle Minimized }
else { Write-Host '   (No library files in Knowledge\ - guide-only mode)' }

# Open the browser once the model is loaded
Start-Job -ScriptBlock { for ($i = 0; $i -lt 200; $i++) { Start-Sleep 3; try { if ((Invoke-RestMethod 'http://127.0.0.1:8080/health' -TimeoutSec 2).status -eq 'ok') { Start-Process 'http://127.0.0.1:8080/'; break } } catch {} } } | Out-Null
Write-Host '   Loading the model (big models can take a minute or two)...'

& .\llamafile.exe -m "models\$($choice.File)" --server --host 127.0.0.1 --port 8080 --path webui -c $choice.Ctx -np 1
Get-Process kiwix-serve -ErrorAction SilentlyContinue | Stop-Process -Force
