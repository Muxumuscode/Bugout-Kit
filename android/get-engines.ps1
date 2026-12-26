# Fetches the two offline engines for the Android app, checks them, strips them, and puts them in engines\jniLibs.
#   llama.cpp (official Android arm64 release)  -> the AI
#   kiwix-tools (official static aarch64 build) -> the offline library
# Needs the Android NDK (for llvm-strip): sdkmanager "ndk;27.2.12479018"
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$dl = Join-Path $here 'engines\_downloads'; $out = Join-Path $here 'engines\jniLibs\arm64-v8a'
New-Item -ItemType Directory -Force $dl, $out | Out-Null
$ndk = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\ndk" -Directory | Sort-Object Name -Descending | Select-Object -First 1
$strip = Join-Path $ndk.FullName 'toolchains\llvm\prebuilt\windows-x86_64\bin\llvm-strip.exe'
if (-not (Test-Path $strip)) { throw 'Android NDK not found. Install it: sdkmanager "ndk;27.2.12479018"' }

# kiwix stays at 3.6.0: newer ones ask Android for the network interfaces, which apps may not do, and stop.
$pkgs = @(
  @{ Name = 'llama'; Url = 'https://github.com/ggml-org/llama.cpp/releases/download/b13171/llama-b13171-bin-android-arm64.tar.gz'; Sha = '805DBF9A1C6AD31F5BD074EC964F35FA180EABF68AB08B625819317829CEB1A7' },
  @{ Name = 'kiwix'; Url = 'https://download.kiwix.org/release/kiwix-tools/kiwix-tools_linux-aarch64-musl-3.6.0.tar.gz'; Sha = '782C3A15287A0F7E38E7FD30404702FF17633BD3F838100C6C736C7662459A47' }
)
foreach ($p in $pkgs) {
  $f = Join-Path $dl ($p.Name + '.tar.gz')
  if (-not (Test-Path $f) -or (Get-FileHash $f).Hash -ne $p.Sha) { Write-Host "Downloading $($p.Name)..."; curl.exe -L --fail -o $f $p.Url }
  if ((Get-FileHash $f).Hash -ne $p.Sha) { throw "$($p.Name): checksum mismatch, refusing to use it" }
  $x = Join-Path $dl $p.Name; Remove-Item $x -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $x | Out-Null
  tar -xzf $f -C $x
}

# Android only runs programs from the app's library folder, and only files named lib*.so are unpacked there.
$llama = Get-ChildItem (Join-Path $dl 'llama') -Directory | Select-Object -First 1
$kiwix = Get-ChildItem (Join-Path $dl 'kiwix') -Directory | Select-Object -First 1
Remove-Item "$out\*" -Force -ErrorAction SilentlyContinue
Copy-Item (Join-Path $llama.FullName 'llama-server') (Join-Path $out 'libllamaserver.so')
Copy-Item (Join-Path $kiwix.FullName 'kiwix-serve') (Join-Path $out 'libkiwixserve.so')
foreach ($lib in 'libllama-server-impl.so', 'libllama-common.so', 'libllama.so', 'libmtmd.so', 'libggml.so', 'libggml-base.so') { Copy-Item (Join-Path $llama.FullName $lib) $out }
Get-ChildItem $llama.FullName -Filter 'libggml-cpu-android_*.so' | Copy-Item -Destination $out   # one per CPU generation; the fastest one is picked at run time
Get-ChildItem $out | ForEach-Object { & $strip --strip-unneeded $_.FullName }
Copy-Item (Join-Path $llama.FullName 'LICENSE') (Join-Path $here 'engines\LICENSE-llama.cpp.txt') -ErrorAction SilentlyContinue
$mb = [math]::Round((Get-ChildItem $out | Measure-Object Length -Sum).Sum / 1MB, 1)
Write-Host "Engines ready: $((Get-ChildItem $out).Count) files, $mb MB in $out" -ForegroundColor Green
