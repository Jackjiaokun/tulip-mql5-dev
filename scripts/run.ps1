param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('check', 'compile', 'backtest', 'all', 'report', 'lint', 'gpu', 'onnx-train', 'onnx-embed', 'new-indicator', 'compile-indicator', 'lint-indicator')]
    [string]$Command,
    [string]$Name,
    [string]$Title,
    [string]$Report,
    [string]$OutputCsv,
    [switch]$Existing,
    [switch]$Compile
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config\env.ps1')

switch ($Command) {
    'check' {
        & (Join-Path $PSScriptRoot 'env-check.ps1')
    }
    'compile' {
        if ($Name) {
            & (Join-Path $PSScriptRoot 'compile.ps1') -File ("$Name.mq5")
        } else {
            & (Join-Path $PSScriptRoot 'compile.ps1') -All
        }
    }
    'backtest' {
        if (-not $Name) { throw "-Name is required for backtest (e.g. G08)" }
        . (Join-Path $root 'config\strategies.ps1')
        $s = $Strategies | Where-Object { $_.Name -eq $Name } | Select-Object -First 1
        if (-not $s) { throw "Unknown strategy '$Name'" }
        & (Join-Path $PSScriptRoot 'backtest.ps1') `
            -Expert $s.Expert -Symbol 'XAUUSD' -Period $s.Timeframe `
            -From $s.From -To $s.To -Inputs $s.Inputs
    }
    'all' {
        $params = @{}
        if ($Existing) { $params['Existing'] = $true }
        if ($Compile) { $params['Compile'] = $true }
        if ($OutputCsv) { $params['OutputCsv'] = $OutputCsv }
        if ($Name) { $params['Only'] = @($Name) }
        & (Join-Path $PSScriptRoot 'backtest_all.ps1') @params
    }
    'report' {
        if (-not $Report) { throw "-Report <path> is required" }
        & (Join-Path $PSScriptRoot 'parse_report.ps1') -Path $Report -OutputCsv $OutputCsv
    }
    'lint' {
        & (Join-Path $PSScriptRoot 'lint.ps1')
    }
    'new-indicator' {
        if (-not $Name) { throw "-Name is required for new-indicator (e.g. RsiDivergence)" }
        $params = @{ Name = $Name }
        if ($Title) { $params['Title'] = $Title }
        & (Join-Path $PSScriptRoot 'new-indicator.ps1') @params
    }
    'compile-indicator' {
        if ($Name) {
            & (Join-Path $PSScriptRoot 'compile.ps1') -File ("$Name.mq5")
        } else {
            & (Join-Path $PSScriptRoot 'compile.ps1') -Indicators
        }
    }
    'lint-indicator' {
        & (Join-Path $PSScriptRoot 'lint.ps1') -Indicators
    }
    'gpu' {
        python (Join-Path $root 'scripts\gpu_optimize_g08.py')
    }
    'onnx-train' {
        python (Join-Path $root 'scripts\onnx_train.py')
    }
    'onnx-embed' {
        python (Join-Path $root 'scripts\onnx_to_mqh.py')
    }
}
