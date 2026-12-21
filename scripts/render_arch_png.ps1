param(
    [Parameter(Mandatory=$true)][string]$JsonPath,
    [Parameter(Mandatory=$true)][string]$OutPath
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$data = [System.IO.File]::ReadAllText($JsonPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$W = [int]$data.width
$H = [int]$data.height

function Get-Color([string]$hex) {
    $v = $hex.TrimStart('#')
    $r = [Convert]::ToInt32($v.Substring(0,2),16)
    $g = [Convert]::ToInt32($v.Substring(2,2),16)
    $b = [Convert]::ToInt32($v.Substring(4,2),16)
    return [System.Drawing.Color]::FromArgb($r,$g,$b)
}

function Add-RoundedPath([System.Drawing.Drawing2D.GraphicsPath]$path, [int]$x, [int]$y, [int]$w, [int]$h, [int]$r) {
    $d = $r * 2
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
}

$bmp = New-Object System.Drawing.Bitmap($W, $H)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear((Get-Color '#101318'))
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
$g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit

$fontTitle = New-Object System.Drawing.Font('Microsoft YaHei', 34, [System.Drawing.FontStyle]::Bold)
$fontSub   = New-Object System.Drawing.Font('Microsoft YaHei', 20, [System.Drawing.FontStyle]::Regular)
$fontSec   = New-Object System.Drawing.Font('Microsoft YaHei', 24, [System.Drawing.FontStyle]::Bold)

$g.DrawString($data.title, $fontTitle, (New-Object System.Drawing.SolidBrush (Get-Color '#e6eaf0')), 60, 34)
$g.DrawString($data.subtitle, $fontSub, (New-Object System.Drawing.SolidBrush (Get-Color '#a8b0bd')), 62, 88)

foreach ($sec in $data.sections) {
    $first = $sec.cards[0]
    $ty = [int]$first.y - 52
    $g.DrawString($sec.title, $fontSec, (New-Object System.Drawing.SolidBrush (Get-Color '#e6eaf0')), 60, $ty)
    foreach ($card in $sec.cards) {
        $cx = [int]$card.x; $cy = [int]$card.y; $cw = [int]$card.w; $ch = [int]$card.h
        $path = New-Object System.Drawing.Drawing2D.GraphicsPath
        Add-RoundedPath $path $cx $cy $cw $ch 12
        $fillBrush = New-Object System.Drawing.SolidBrush (Get-Color '#171c24')
        $borderPen = New-Object System.Drawing.Pen ((Get-Color $card.color), 2)
        $g.FillPath($fillBrush, $path)
        $g.DrawPath($borderPen, $path)
        $accent = New-Object System.Drawing.SolidBrush (Get-Color $card.color)
        $g.FillRectangle($accent, $cx + 2, $cy + 2, 6, $ch - 4)
        $ly = $cy + 22
        foreach ($line in $card.lines) {
            $size = [int]$line.size
            $style = [System.Drawing.FontStyle]::Regular
            if ($line.bold) { $style = [System.Drawing.FontStyle]::Bold }
            $f = New-Object System.Drawing.Font('Microsoft YaHei', $size, $style)
            $brush = New-Object System.Drawing.SolidBrush (Get-Color $line.color)
            $g.DrawString($line.text, $f, $brush, $cx + 28, $ly)
            $ly += [Math]::Max(38, $size + 20)
            $f.Dispose()
            $brush.Dispose()
        }
        $path.Dispose(); $fillBrush.Dispose(); $borderPen.Dispose(); $accent.Dispose()
    }
}

$arrowPen = New-Object System.Drawing.Pen ((Get-Color '#a8b0bd'), 3)
foreach ($a in $data.arrows) {
    $x1 = [int]$a.x1
    $y1 = [int]$a.y1
    $x2 = [int]$a.x2
    $y2 = [int]$a.y2
    $xe = [int]($x2 - 10)
    $xa = [int]($x2 - 14)
    $ya1 = [int]($y2 - 8)
    $ya2 = [int]($y2 + 8)
    $g.DrawLine($arrowPen, $x1, $y1, $xe, $y2)
    $pts = [System.Drawing.Point[]]@(
        (New-Object System.Drawing.Point($x2, $y2)),
        (New-Object System.Drawing.Point($xa, $ya1)),
        (New-Object System.Drawing.Point($xa, $ya2))
    )
    $g.FillPolygon((New-Object System.Drawing.SolidBrush (Get-Color '#a8b0bd')), $pts)
}

$bmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
$fontTitle.Dispose(); $fontSub.Dispose(); $fontSec.Dispose(); $arrowPen.Dispose()
Write-Output "PNG written: $OutPath"
