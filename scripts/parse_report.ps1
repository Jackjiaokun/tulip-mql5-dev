param(
    [Parameter(Mandatory = $true)][string]$Path,
    [string]$OutputCsv
)

$ErrorActionPreference = 'Stop'
$Path = (Resolve-Path -LiteralPath $Path).Path

# Report is UTF-16 LE; strip tags and normalize whitespace.
$text = Get-Content -LiteralPath $Path -Encoding Unicode -Raw
$text = $text -replace '<[^>]+>', ' ' -replace '&nbsp;', ' '

function Get-LabelValue([string]$labelPattern) {
    $m = [regex]::Match($text, $labelPattern + '\s*:\s*([^\r\n]+)')
    if (-not $m.Success) { return '' }
    return $m.Groups[1].Value.Trim()
}

function Parse-Number([string]$s) {
    $v = $s -replace '[\s,]', ''
    $m = [regex]::Match($v, '-?\d+(?:\.\d+)?')
    if (-not $m.Success) { return 0.0 }
    $d = 0.0
    if ([double]::TryParse($m.Value, [Globalization.NumberStyles]::Float,
                           [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) {
        return $d
    }
    return 0.0
}

$netProfit = Parse-Number (Get-LabelValue '\u603B\u51C0\u76C8\u5229')
$pf        = Parse-Number (Get-LabelValue '\u76C8\u5229\u56E0\u5B50')
$ddRaw     = Get-LabelValue '\u6700\u5927\u51C0\u503C\u4E8F\u635F'
$dd        = Parse-Number $ddRaw
# MT5 formats max equity drawdown as "1420.96 (12.69%)" -- extract the
# percentage inside parentheses (relative to initial deposit) as the primary
# drawdown figure; keep the raw money amount in MaxEquityDDAmount.
$ddPct     = 0.0
$ddPctMatch = [regex]::Match($ddRaw, '\(([0-9]+(?:\.[0-9]+)?)\s*%\)')
if ($ddPctMatch.Success) { $ddPct = Parse-Number $ddPctMatch.Groups[1].Value }
$trades    = [int](Parse-Number (Get-LabelValue '\u4EA4\u6613\u603B\u8BA1'))
$wins      = Parse-Number (Get-LabelValue '\u76C8\u5229\u4EA4\u6613[^\r\n]*')
$deposit   = Parse-Number (Get-LabelValue '\u521D\u59CB\u5165\u91D1')
$quality   = Parse-Number (Get-LabelValue '\u8D28\u91CF\u5386\u53F2')
$sharpe    = Parse-Number (Get-LabelValue '\u590F\u666E\u6BD4\u7387')
$expert    = Get-LabelValue '\u4E13\u5BB6'
$symbol    = Get-LabelValue '\u4EA4\u6613\u54C1\u79CD'
$period    = Get-LabelValue '\u671F\u95F4'

$dates = [regex]::Matches($period, '\d{4}\.\d{2}\.\d{2}')
$from = if ($dates.Count -gt 0) { $dates[0].Value } else { '' }
$to   = if ($dates.Count -gt 1) { $dates[1].Value } else { '' }
$timeframe = ($period -split '\s|\(')[0]

$row = [pscustomobject]@{
    Report     = [IO.Path]::GetFileName($Path)
    Expert     = $expert
    Symbol     = $symbol
    Timeframe  = $timeframe
    From       = $from
    To         = $to
    Deposit    = $deposit
    NetProfit  = $netProfit
    ReturnPct  = if ($deposit -gt 0) { [math]::Round($netProfit / $deposit * 100.0, 2) } else { 0.0 }
    ProfitFactor = $pf
    MaxEquityDD = $ddPct
    MaxEquityDDAmount = $dd
    Trades     = $trades
    WinRate    = if ($trades -gt 0) { [math]::Round($wins / $trades * 100.0, 2) } else { 0.0 }
    Sharpe     = $sharpe
    Quality    = $quality
}

if ($OutputCsv) {
    $exists = Test-Path -LiteralPath $OutputCsv -PathType Leaf
    $row | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation -Encoding UTF8 -Append:$exists
}

$row
