param(
    [string[]]$Only,
    [switch]$Existing,
    [switch]$Compile,
    [string]$Symbol = 'XAUUSD',
    [string]$OutputCsv
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config\env.ps1')
. (Join-Path $root 'config\strategies.ps1')

if ($Compile) {
    & (Join-Path $PSScriptRoot 'compile.ps1') -All | Out-Null
}

$rows = @()
foreach ($s in $Strategies) {
    if ($Only -and ($Only -notcontains $s.Name)) { continue }

    if ($Existing) {
        if ($s.NoReport) { continue }   # strategy intentionally has no HTML report
        $reportPath = Join-Path $Workspace ("reports\" + $s.Report)
        if (-not (Test-Path -LiteralPath $reportPath -PathType Leaf)) {
            Write-Host ("MISSING REPORT: {0}" -f $s.Name)
            continue
        }
    } else {
        if ($s.NoReport) {
            Write-Host ("SKIP (NoReport): {0} - run backtest.ps1 -NoReport directly for console metrics" -f $s.Name)
            continue
        }
        $out = & (Join-Path $PSScriptRoot 'backtest.ps1') `
            -Expert $s.Expert -Symbol $Symbol -Period $s.Timeframe `
            -From $s.From -To $s.To -Inputs $s.Inputs
        $line = @($out | Where-Object { $_ -match '^Report:\s*' } | Select-Object -Last 1)
        if ($line.Count -eq 0) {
            Write-Host ("NO REPORT: {0}" -f $s.Name)
            continue
        }
        $reportPath = ($line[0] -replace '^Report:\s*', '').Trim()
    }

    $row = & (Join-Path $PSScriptRoot 'parse_report.ps1') -Path $reportPath
    $rows += $row
    Write-Host ("{0}: net={1} pf={2} dd={3} trades={4}" -f `
        $s.Name, $row.NetProfit, $row.ProfitFactor, $row.MaxEquityDD, $row.Trades)
}

if ($rows.Count -eq 0) {
    Write-Host "No results."
    return
}

if ($OutputCsv) {
    $rows | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation -Encoding UTF8 -Force
    Write-Host ("Summary: {0}" -f $OutputCsv)
} else {
    $rows | Select-Object Report, Timeframe, NetProfit, ReturnPct, ProfitFactor, MaxEquityDD, Trades, WinRate |
        Format-Table -AutoSize
}
