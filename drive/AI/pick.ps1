# Ask Bugout - accuracy-first model picker (Windows).
# Picks the MOST ACCURATE model that fits this PC's memory. Speed is never the criterion.
# -Quiet: no banner (Bugout Kit prints its own). -MaxNeedGB: only consider models up to this size (the PC installer's Pocket mode).
param([string]$Force, [switch]$PickOnly, [switch]$Quiet, [double]$MaxNeedGB = 0)
$ErrorActionPreference = 'SilentlyContinue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $here

# Tiers, most accurate first. NeedGB = weights + context cache + overhead. Smaller models are left out on purpose: the 2B failed the safety
# questions (132 of 150; it once made up a dose for a child). A PC that cannot run the 4B shows the cards and the library, with no AI.
$tiers = @(
  @{ Name = 'Qwen3.5-35B-A3B (best accuracy)'; File = 'Qwen3.5-35B-A3B-Q4_K_M.gguf'; NeedGB = 24.0; Ctx = 16384; Excerpts = 3 },
  @{ Name = 'Qwen3.5-9B (strong)';              File = 'Qwen3.5-9B-Q4_K_M.gguf';      NeedGB = 7.5;  Ctx = 16384; Excerpts = 3 },
  @{ Name = 'Qwen3.5-4B (good)';                File = 'Qwen3.5-4B-Q4_K_M.gguf';      NeedGB = 4.2;  Ctx = 12288; Excerpts = 2 }
)

# --- Hardware detection ---
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
$gpus = @(); $nv = @()
$smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
if (-not $smi) { $p = "$env:SystemRoot\System32\nvidia-smi.exe"; if (Test-Path $p) { $smi = $p } }
if ($smi) {
  & $smi --query-gpu=name,memory.total --format=csv,noheader,nounits 2>$null | ForEach-Object {
    $a = $_ -split ','; if ($a.Count -ge 2) { $gpus += [pscustomobject]@{ Name = $a[0].Trim(); VramGB = [math]::Round([double]$a[1] / 1024, 1); Usable = $true }; $nv += [double]$a[1] / 1024 } }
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

# The 9B file with the MTP part writes about 50% faster: the AI guesses two words ahead and checks them, so the answers stay as good.
# On only where it was tested: that exact file, an NVIDIA card with 8 GB or more, and an AI engine that knows it.
$extra = @()
$nvGB = ($nv | Measure-Object -Maximum).Maximum
if ($choice -and $choice.File -eq 'Qwen3.5-9B-Q4_K_M.gguf' -and $nvGB -ge 7.5 -and (Get-Item "models\$($choice.File)").Length -eq 5868826976) {
  $v = [regex]::Match("$(& .\llamafile.exe --version 2>$null)", 'v(\d+\.\d+\.\d+)').Groups[1].Value
  if ($v -and [version]$v -ge [version]'0.10.7') { $extra = '--spec-type', 'draft-mtp', '--spec-draft-n-max', '2' }
}

$speed = if (-not $choice) { '' }
         elseif ($vramGB -ge $choice.NeedGB) { 'fast (fits entirely on the graphics card)' }
         elseif ($vramGB -ge 4) { 'moderate (split between graphics card and RAM) - answers may take 30 s to 2 min' }
         else { 'slow (CPU only) - answers may take 1 to 5 min' }

$gpuText = if ($gpus) { ($gpus | ForEach-Object { "$($_.Name) $($_.VramGB) GB" }) -join ', ' } else { 'none usable (CPU mode)' }
if (-not $Quiet -and $choice) {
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
@{ model = $choice.Name; file = $choice.File; need = $choice.NeedGB; speed = $speed; ram = $ramGB; gpu = $gpuText; budget = $budget; excerpts = $choice.Excerpts; ctx = $choice.Ctx; extra = @($extra) } |
  ConvertTo-Json | Set-Content -Path 'webui\runtime.json' -Encoding UTF8

if ($PickOnly) { return }
if (-not $choice) {
  Write-Host ''
  Write-Host ("   No AI here: this PC has room for about {0} GB, and the smallest AI that passed our safety questions needs {1} GB (or its file is missing)." -f $budget, $tiers[-1].NeedGB) -ForegroundColor Yellow
  Write-Host '   The emergency cards and the library work without it: open Bugout Kit.cmd at the top of the drive.'
  Read-Host '   Press Enter to close'; return
}

# Start the offline library server
$zims = Get-ChildItem '..\Knowledge\*.zim' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }
if ($zims) { Start-Process -FilePath 'kiwix-tools-win\kiwix-serve.exe' -ArgumentList (@('--address=127.0.0.1', '--port=8081') + ($zims | ForEach-Object { "`"$_`"" })) -WindowStyle Minimized }
else { Write-Host '   (No library files in Knowledge\ - guide-only mode)' }

# Open the browser once the model is loaded
Start-Job -ScriptBlock { for ($i = 0; $i -lt 200; $i++) { Start-Sleep 3; try { if ((Invoke-RestMethod 'http://127.0.0.1:8080/health' -TimeoutSec 2).status -eq 'ok') { Start-Process 'http://127.0.0.1:8080/'; break } } catch {} } } | Out-Null
Write-Host '   Loading the model (big models can take a minute or two)...'

# The AI engine keeps copies of earlier questions, up to 8 GB, about 300 MB each: a 16 GB PC was full after some 10 to 20 questions.
# None are kept now, only a few marks inside the current one, so the knowledge base is not read again. (Variables: an older engine just ignores them.)
$env:LLAMA_ARG_CACHE_RAM = '0'; $env:LLAMA_ARG_CTX_CHECKPOINTS = '4'
& .\llamafile.exe -m "models\$($choice.File)" --server --host 127.0.0.1 --port 8080 --path webui -c $choice.Ctx -np 1 @extra
Get-Process kiwix-serve -ErrorAction SilentlyContinue | Stop-Process -Force
