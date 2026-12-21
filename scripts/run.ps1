param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('check', 'audit', 'compile', 'compile-all', 'compile-script', 'backtest', 'all', 'report', 'lint', 'lint-all', 'gpu', 'onnx-train', 'onnx-embed', 'onnx-list', 'new-indicator', 'compile-indicator', 'lint-indicator')]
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

function Resolve-Python {
    $candidates = @(
        (Join-Path $env:USERPROFILE '.workbuddy\binaries\python\versions\3.13.12\python.exe')
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c -PathType Leaf) { return $c }
    }
    $cmd = Get-Command python -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source -notlike '*WindowsApps*') { return $cmd.Source }
    throw 'Python not found. Install Python or check PATH.'
}

switch ($Command) {
    'check' {
        & (Join-Path $PSScriptRoot 'env-check.ps1')
    }
    'audit' {
        $params = @{}
        if ($OutputCsv) { $params['OutputCsv'] = $OutputCsv }
        & (Join-Path $PSScriptRoot 'audit.ps1') @params
    }
    'compile' {
        if ($Name) {
            & (Join-Path $PSScriptRoot 'compile.ps1') -File ("$Name.mq5")
        } else {
            & (Join-Path $PSScriptRoot 'compile.ps1') -All
        }
    }
    'compile-all' {
        & (Join-Path $PSScriptRoot 'compile.ps1') -Everything
    }
    'compile-script' {
        if ($Name) {
            & (Join-Path $PSScriptRoot 'compile.ps1') -Scripts -File ("$Name.mq5")
        } else {
            & (Join-Path $PSScriptRoot 'compile.ps1') -Scripts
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
    'lint-all' {
        & (Join-Path $PSScriptRoot 'lint.ps1') -All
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
        . (Join-Path $root 'config\onnx.ps1')
        $m = if ($Name) { Get-OnnxModel -Code $Name } else { Get-OnnxModel -Slot 1 }
        if (-not $m) { throw "Unknown ONNX slot '$Name'. Use onnx-list to see slots." }
        Write-Host ("ONNX slot {0} ({1}): {2}" -f $m.Slot, $m.Code, $m.Title)
        & (Resolve-Python) (Join-Path $root $m.TrainScript)
    }
    'onnx-embed' {
        . (Join-Path $root 'config\onnx.ps1')
        $m = if ($Name) { Get-OnnxModel -Code $Name } else { Get-OnnxModel -Slot 1 }
        if (-not $m) { throw "Unknown ONNX slot '$Name'. Use onnx-list to see slots." }
        $modelPath = Join-Path $root ('models\' + $m.Model)
        $outPath = Join-Path $root ('src\Include\EA2027\' + $m.DataHeader)
        & (Resolve-Python) (Join-Path $root 'scripts\onnx_to_mqh.py') --model $modelPath --out $outPath --symbol $m.DataSymbol --guard $m.Guard
    }
    'onnx-list' {
        . (Join-Path $root 'config\onnx.ps1')
        $rows = @($OnnxModels | Sort-Object Slot | ForEach-Object {
            [pscustomobject]@{
                Slot = $_.Slot; Code = $_.Code; Serial = $_.Serial
                Title = $_.Title; Kind = $_.Kind; Model = $_.Model
            }
        })
        $rows | Format-Table -AutoSize
    }
}
