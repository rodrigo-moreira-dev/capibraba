param(
  [Parameter(Mandatory=$true)][string]$FramesDir,
  [Parameter(Mandatory=$true)][string]$OutFile,
  [int]$Zoom = 6,
  [int]$DelayMs = 180,
  [string]$Filter = "*.png"
)

# make_gif.ps1 - Monta um GIF animado a partir de uma sequencia de PNGs.
#
# Uso:
#   pwsh -File tools/art/make_gif.ps1 -FramesDir <dir> -OutFile <gif> [-Zoom 6] [-DelayMs 180]
#
# Por que existe: a folha de contato e estatica. Um GIF deixa ver CAMINHADA,
# CORRENTEZA e PULSO, que e o que prova que a animacao existe. Zoom por fator
# inteiro com NearestNeighbor (pixel art nao pode ser interpolada).

Add-Type -AssemblyName System.Drawing

$ErrorActionPreference = "Stop"
$files = Get-ChildItem -Path $FramesDir -Filter $Filter | Sort-Object Name
if ($files.Count -eq 0) { throw "Nenhum PNG em $FramesDir (filtro $Filter)" }

# Descobre o tamanho maximo entre os frames.
$maxW = 0; $maxH = 0
$bitmaps = @()
foreach ($f in $files) {
  $b = [System.Drawing.Bitmap]::FromFile($f.FullName)
  $bitmaps += $b
  if ($b.Width  -gt $maxW) { $maxW = $b.Width }
  if ($b.Height -gt $maxH) { $maxH = $b.Height }
}

$outW = $maxW * $Zoom
$outH = $maxH * $Zoom

# Monta a sequencia de frames ampliada e achatada sobre um fundo escuro
# (transparencia vira PRETO no GIF; achatamos para o pitch da arena).
$bg = [System.Drawing.Color]::FromArgb(255, 18, 18, 24)
$rendered = @()
foreach ($b in $bitmaps) {
  $canvas = New-Object System.Drawing.Bitmap($outW, $outH)
  $g = [System.Drawing.Graphics]::FromImage($canvas)
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
  $g.PixelOffsetMode   = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
  $g.Clear($bg)
  $g.DrawImage($b, 0, 0, $outW, $outH)
  $g.Dispose()
  $rendered += $canvas
}

# Encoder de GIF: frame 1 cria o arquivo, os demais anexam.
$codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() |
  Where-Object { $_.MimeType -eq "image/gif" }
if (-not $codec) { throw "Encoder GIF indisponivel" }

$outDir = Split-Path -Parent $OutFile
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }

for ($i = 0; $i -lt $rendered.Count; $i++) {
  $frame = $rendered[$i]
  # O GIF exige paleta indexada, mas Graphics.FromImage NAO aceita imagem
  # indexada. Entao compomos num canvas 32bpp e so depois convertemos para 8bpp.
  $target = New-Object System.Drawing.Bitmap($frame.Width, $frame.Height, [System.Drawing.Imaging.PixelFormat]::Format8bppIndexed)
  $flat = New-Object System.Drawing.Bitmap($frame.Width, $frame.Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $gf = [System.Drawing.Graphics]::FromImage($flat)
  $gf.Clear($bg)
  $gf.DrawImage($frame, 0, 0, $frame.Width, $frame.Height)
  $gf.Dispose()

  # Copia 32bpp -> 8bpp indexado pixel a pixel (evita FromImage no indexado).
  $rect = New-Object System.Drawing.Rectangle(0, 0, $frame.Width, $frame.Height)
  $srcData = $flat.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $dstData = $target.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, [System.Drawing.Imaging.PixelFormat]::Format8bppIndexed)
  $stride = $srcData.Stride
  $srcBytes = New-Object byte[] ($stride * $frame.Height)
  [System.Runtime.InteropServices.Marshal]::Copy($srcData.Scan0, $srcBytes, 0, $srcBytes.Length)
  $dstBytes = New-Object byte[] ($dstData.Stride * $frame.Height)
  for ($y = 0; $y -lt $frame.Height; $y++) {
    for ($x = 0; $x -lt $frame.Width; $x++) {
      $o = $y * $stride + $x * 4
      # 32bppArgb em memoria e BGRA. Quantiza para RGB332 (3 bits R, 3 G, 2 B)
      # e usa o indice como posicao na paleta do GIF, que preenchemos logo abaixo.
      $b = [int]($srcBytes[$o]   -shr 6)   # 2 bits
      $g = [int]($srcBytes[$o+1] -shr 5)   # 3 bits
      $r = [int]($srcBytes[$o+2] -shr 5)   # 3 bits
      $idx = (($r -shl 5) -bor ($g -shl 2) -bor $b)
      $dstBytes[$y * $dstData.Stride + $x] = [byte]($idx -band 0xFF)
    }
  }
  [System.Runtime.InteropServices.Marshal]::Copy($dstBytes, 0, $dstData.Scan0, $dstBytes.Length)
  $flat.UnlockBits($srcData)
  $target.UnlockBits($dstData)
  $flat.Dispose()

  # Preenche a paleta do destino com a MESMA regra RGB332 usada acima, senao as
  # cores saem trocadas (a paleta padrao do GIF nao corresponde aos indices).
  $pal = $target.Palette
  for ($e = 0; $e -lt 256; $e++) {
    $r3 = ($e -shr 5) -band 0x07
    $g3 = ($e -shr 2) -band 0x07
    $b2 = $e -band 0x03
    $pal.Entries[$e] = [System.Drawing.Color]::FromArgb(
      255,
      [int]($r3 * 255 / 7),
      [int]($g3 * 255 / 7),
      [int]($b2 * 255 / 3))
  }
  $target.Palette = $pal

  $enc = [System.Drawing.Imaging.Encoder]::SaveFlag
  $ep = New-Object System.Drawing.Imaging.EncoderParameters(3)
  $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::SaveFlag, [int]0)
  $ep.Param[1] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::ColorDepth, [int]8)
  $ep.Param[2] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Compression, [int]0)

  if ($i -eq 0) {
    $target.Save($OutFile, $codec, $ep)
  } else {
    # Anexar frames exige o flag MultiFrame (64).
    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::SaveFlag, [int]64)
    $target.SaveAdd($ep)
  }
  $ep.Dispose(); $target.Dispose()
}

# Ajusta o delay do loop no bloco de controle grafico (GCE) do GIF.
# System.Drawing grava delay 0; reescrevemos os GCEs com o delay desejado.
$delayCs = [int]([math]::Round($DelayMs / 10))
$bytes = [System.IO.File]::ReadAllBytes($OutFile)
for ($i = 0; $i -lt $bytes.Length - 6; $i++) {
  if ($bytes[$i] -eq 0x21 -and $bytes[$i+1] -eq 0xF9 -and $bytes[$i+2] -eq 0x04) {
    $bytes[$i+4] = [byte]($delayCs -band 0xFF)
    $bytes[$i+5] = [byte](($delayCs -shr 8) -band 0xFF)
  }
}
[System.IO.File]::WriteAllBytes($OutFile, $bytes)

foreach ($b in $bitmaps) { $b.Dispose() }
foreach ($r in $rendered) { $r.Dispose() }

$fi = Get-Item $OutFile
Write-Host ("GIF: {0} frames, {1}x{2} px, {3} ms -> {4} ({5} bytes)" -f `
  $files.Count, $outW, $outH, $DelayMs, $OutFile, $fi.Length)
