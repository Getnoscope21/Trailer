param(
    # Which design goes into install-locator\trailer.ico
    [ValidateSet('Wagon', 'SdCard')]
    [string]$Style = 'Wagon'
)

# Draws the Trailer icon as 32x32 pixel art and writes install-locator\trailer.ico
# plus preview PNGs in installer\dist. Uses only System.Drawing (nothing to install).
#   Wagon  - a covered wagon whose cover is a folder, rolling along a dotted trail
#   SdCard - an SD card whose label is a trail map
Add-Type -AssemblyName System.Drawing

$outIco = Join-Path $PSScriptRoot '..\install-locator\trailer.ico'
$dist = Join-Path $PSScriptRoot 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null

function C([string]$hex) { [System.Drawing.ColorTranslator]::FromHtml($hex) }
$navy = C '#1B2559'; $ground = C '#C9A24B'; $ground2 = C '#A8803A'
$amber = C '#FBBF24'; $amberD = C '#E8960C'; $brown = C '#8B5A2B'; $brownD = C '#4A2E14'
$cream = C '#F5E9C8'; $sun = C '#FDE68A'
$slate = C '#334155'; $card = C '#CBD5E1'; $green = C '#86B36B'; $water = C '#7DB4E6'
$trail = C '#7C2D12'; $red = C '#DC2626'

$N = 32
$none = [System.Drawing.Color]::Transparent

function Reset-Grid {
    $script:px = New-Object 'System.Drawing.Color[,]' $N, $N
    Fill-Rect 0 0 31 31 $navy
    # rounded corners: leave these pixels transparent
    $cut = @(3, 2, 1)
    for ($row = 0; $row -lt 3; $row++) {
        for ($x = 0; $x -lt $cut[$row]; $x++) {
            foreach ($y in $row, (31 - $row)) { $script:px[$x, $y] = $none; $script:px[(31 - $x), $y] = $none }
        }
    }
}
function Set-Px($x, $y, $col) {
    if ($x -ge 0 -and $x -lt $N -and $y -ge 0 -and $y -lt $N -and $script:px[$x, $y] -ne $none) { $script:px[$x, $y] = $col }
}
function Fill-Rect($x0, $y0, $x1, $y1, $col) {
    for ($y = $y0; $y -le $y1; $y++) { for ($x = $x0; $x -le $x1; $x++) { Set-Px $x $y $col } }
}

function Draw-Wagon {
    foreach ($p in @(@(5,4), @(4,5), @(5,5), @(6,5), @(5,6))) { Set-Px $p[0] $p[1] $sun }          # sun
    foreach ($p in @(@(14,4), @(21,6), @(27,3), @(11,9))) { Set-Px $p[0] $p[1] $cream }             # stars
    Fill-Rect 0 25 31 25 $ground
    Fill-Rect 0 26 31 31 $ground2
    Fill-Rect 9 17 25 21 $brown                                                                      # body
    Fill-Rect 9 17 25 17 $brownD
    Fill-Rect 9 21 25 21 $brownD
    Fill-Rect 26 20 29 20 $brownD                                                                    # hitch pole
    Fill-Rect 9 8 14 9 $amberD                                                                       # folder tab
    Fill-Rect 9 10 25 16 $amber                                                                      # folder cover
    Fill-Rect 9 16 25 16 $amberD
    Set-Px 25 10 $navy
    $wheel = '..XXX..', '.XcXcX.', 'XcXXXcX', 'XXXXXXX', 'XcXXXcX', '.XcXcX.', '..XXX..'
    foreach ($wx in 9, 19) {
        for ($r = 0; $r -lt 7; $r++) { for ($c = 0; $c -lt 7; $c++) {
            $ch = $wheel[$r][$c]
            if ($ch -eq 'X') { Set-Px ($wx + $c) (20 + $r) $brownD } elseif ($ch -eq 'c') { Set-Px ($wx + $c) (20 + $r) $cream }
        } }
    }
    foreach ($x in 2, 4, 6) { Set-Px $x 27 $cream }                                                  # trail dots
}

function Draw-SdCard {
    foreach ($p in @(@(3,5), @(27,8), @(4,24), @(28,22), @(26,4))) { Set-Px $p[0] $p[1] $cream }    # stars
    # card with a cut top-right corner
    for ($y = 3; $y -le 28; $y++) { for ($x = 7; $x -le 24; $x++) {
        if (($x - 21) -gt ($y - 3) -and $y -le 5) { continue }                                        # chamfer
        $edge = ($x -eq 7 -or $x -eq 24 -or $y -eq 3 -or $y -eq 28 -or (($x - 21) -eq ($y - 3) -and $y -le 6))
        Set-Px $x $y $(if ($edge) { $slate } else { $card })
    } }
    foreach ($x in 9, 11, 13, 15, 17, 19) { Fill-Rect $x 4 $x 7 $amber }                            # gold contacts
    Fill-Rect 9 11 22 26 $cream                                                                      # map
    Fill-Rect 10 12 13 15 $green; Fill-Rect 18 21 21 25 $green
    foreach ($p in @(@(15,12), @(16,13), @(17,14), @(17,15), @(18,16), @(19,17), @(20,18), @(21,19))) { Set-Px $p[0] $p[1] $water }  # river
    foreach ($p in @(@(11,24), @(12,22), @(14,21), @(15,19), @(17,18))) { Set-Px $p[0] $p[1] $trail }                                 # dotted trail
    foreach ($p in @(@(19,14), @(18,15), @(19,15), @(20,15), @(19,16))) { Set-Px $p[0] $p[1] $red }                                   # X marks the spot
}

function Get-Bitmap([int]$size) {
    $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    if ($size % $N -eq 0) {
        $k = $size / $N
        for ($y = 0; $y -lt $N; $y++) { for ($x = 0; $x -lt $N; $x++) {
            $col = $script:px[$x, $y]
            if ($col.IsEmpty -or $col.A -eq 0) { continue }
            for ($dy = 0; $dy -lt $k; $dy++) { for ($dx = 0; $dx -lt $k; $dx++) { $bmp.SetPixel($x * $k + $dx, $y * $k + $dy, $col) } }
        } }
    } else {
        $big = Get-Bitmap 256
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'; $g.SmoothingMode = 'HighQuality'
        $g.DrawImage($big, 0, 0, $size, $size)
        $g.Dispose(); $big.Dispose()
    }
    return $bmp
}

function Save-Preview([string]$name) {
    $b = Get-Bitmap 256; $b.Save((Join-Path $dist "trailer-$name.png"), [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    $b = Get-Bitmap 16;  $b.Save((Join-Path $dist "trailer-$name-16.png"), [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
}

# Preview both designs, then build the .ico from the chosen one
Reset-Grid; Draw-Wagon;  Save-Preview 'wagon'
Reset-Grid; Draw-SdCard; Save-Preview 'sdcard'
Reset-Grid; if ($Style -eq 'Wagon') { Draw-Wagon } else { Draw-SdCard }

$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = @()
foreach ($s in $sizes) {
    $bmp = Get-Bitmap $s
    $ms = New-Object System.IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $pngs += , $ms.ToArray()
    $bmp.Dispose(); $ms.Dispose()
}

$fs = [System.IO.File]::Create($outIco)
$bw = New-Object System.IO.BinaryWriter($fs)
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $dim = if ($s -ge 256) { 0 } else { $s }
    $bw.Write([byte]$dim); $bw.Write([byte]$dim); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]$pngs[$i].Length); $bw.Write([uint32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $bw.Write($p) }
$bw.Close(); $fs.Close()
Write-Host "Wrote $outIco ($Style) and previews in $dist"
