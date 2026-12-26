# Make scanned PDFs readable for Ask Bugout (Library > Your documents > "Make scanned PDFs readable").
# A scanned PDF is photos of pages: no text to search. This renders each page and reads it with the text
# recognition built into Windows 10/11 (nothing to download, works offline), and saves the text next to the PDF as
# "<name>.pdf.ocr.txt", one page per form feed. Bugout Kit then searches that text and cites the PDF's pages.
#   ocr-docs.ps1 -List <file with one PDF path per line>
param([string]$List)
$ErrorActionPreference = 'Stop'
$Host.UI.RawUI.WindowTitle = 'Bugout Kit: making scanned PDFs readable'

Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
$ext = [System.WindowsRuntimeSystemExtensions].GetMethods()
$opTask = $ext | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' }
$actTask = $ext | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' }
function Wait-Op($op, [Type]$t) { $k = $opTask.MakeGenericMethod($t).Invoke($null, @($op)); $k.Wait(-1) | Out-Null; $k.Result }
function Wait-Act($op) { $actTask.Invoke($null, @($op)).Wait(-1) | Out-Null }

function Exit-Window($msg) { Write-Host ''; Write-Host $msg; Write-Host ''; Read-Host 'Press Enter to close this window' | Out-Null; exit }

$files = @(if ($List -and (Test-Path $List)) { Get-Content -LiteralPath $List -Encoding UTF8 | Where-Object { $_ -and (Test-Path -LiteralPath $_) } })
if (-not $files) { Exit-Window 'No PDFs to read.' }
$langs = @([Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages | ForEach-Object { $_.LanguageTag })
$eng = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if (-not $eng) { Exit-Window ('Windows has no text recognition language installed. Add one in Settings > Time & language > Language & region (for example English or Spanish), then try again.') }
Write-Host "Text recognition languages on this PC: $($langs -join ', ') (using $($eng.RecognizerLanguage.LanguageTag))."
Write-Host 'A page takes about a second. You can keep using Bugout Kit.'
Write-Host ''

$done = 0; $n = 0
foreach ($f in $files) {
  $n++; $name = Split-Path $f -Leaf
  try {
    $sf = Wait-Op ([Windows.Storage.StorageFile]::GetFileFromPathAsync($f)) ([Windows.Storage.StorageFile])
    $doc = Wait-Op ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($sf)) ([Windows.Data.Pdf.PdfDocument])
    $pages = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $doc.PageCount; $i++) {
      Write-Progress -Activity "File $n of $($files.Count): $name" -Status "Page $($i + 1) of $($doc.PageCount)" -PercentComplete ([int](100 * $i / [Math]::Max(1, $doc.PageCount)))
      $pg = $doc.GetPage($i)
      $opt = New-Object Windows.Data.Pdf.PdfPageRenderOptions
      $opt.DestinationWidth = [uint32][Math]::Min([Math]::Min(2400, $pg.Size.Width * 2.5), [Windows.Media.Ocr.OcrEngine]::MaxImageDimension)
      $ms = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
      Wait-Act ($pg.RenderToStreamAsync($ms, $opt))
      $dec = Wait-Op ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($ms)) ([Windows.Graphics.Imaging.BitmapDecoder])
      $bmp = Wait-Op ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
      $res = Wait-Op ($eng.RecognizeAsync($bmp)) ([Windows.Media.Ocr.OcrResult])
      $pages.Add((($res.Lines | ForEach-Object { $_.Text }) -join "`n"))
      $bmp.Dispose(); $ms.Dispose(); $pg.Dispose()
    }
    Write-Progress -Activity "File $n of $($files.Count): $name" -Completed
    [IO.File]::WriteAllText("$f.ocr.txt", ($pages -join "`f"), (New-Object Text.UTF8Encoding $false))
    $chars = ($pages | Measure-Object -Property Length -Sum).Sum
    Write-Host "Done: $name ($($doc.PageCount) pages, $chars characters of text)"
    if ($chars -lt 50 * $doc.PageCount) { Write-Host '  Little text found: the pages may be handwriting, pictures, or a language Windows cannot read.' }
    $done++
  } catch { Write-Host "Could not read $name : $($_.Exception.Message)" }
}
Remove-Item $List -ErrorAction SilentlyContinue
Exit-Window "Finished: $done of $($files.Count) PDFs made readable. In Bugout Kit, open Library and press 'Read documents now'."
