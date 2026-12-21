param(
    [string]$Terminal,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config\env.ps1')

$name = if ($Terminal) { $Terminal } else { $ActiveTerminal }
$terminalPath = Resolve-TerminalPath -Name $name
$dataPath = Get-TerminalDataPath -Name $name

$pairs = @(
    @{ Src = (Join-Path $Workspace 'src\Experts\EA2027');   Dst = (Join-Path $dataPath 'MQL5\Experts\EA2027') },
    @{ Src = (Join-Path $Workspace 'src\Include\EA2027');   Dst = (Join-Path $dataPath 'MQL5\Include\EA2027') },
    @{ Src = (Join-Path $Workspace 'src\Indicators\EA2027'); Dst = (Join-Path $dataPath 'MQL5\Indicators\EA2027') },
    @{ Src = (Join-Path $Workspace 'src\Scripts\EA2027');   Dst = (Join-Path $dataPath 'MQL5\Scripts\EA2027') }
)

$copied = 0
foreach ($pair in $pairs) {
    if (-not (Test-Path -LiteralPath $pair.Src -PathType Container)) { continue }
    New-Item -ItemType Directory -Path $pair.Dst -Force | Out-Null
    $flags = @('/E', '/NFL', '/NDL', '/NJH', '/NJS', '/NP', '/R:1', '/W:1')
    if ($Force) { $flags += '/IS' }
    $null = robocopy $pair.Src $pair.Dst $flags
    if ($LASTEXITCODE -gt 7) { throw "robocopy failed ($LASTEXITCODE): $($pair.Src) -> $($pair.Dst)" }
    $copied += (Get-ChildItem -LiteralPath $pair.Src -File -Recurse | Measure-Object).Count
}

# Sync all CUDA/GPU parameter CSVs (g08, g15, ...) into every location the
# tester sandbox may read from: terminal data Files, common Files, and each agent.
foreach ($gpuName in @('g08_params.csv', 'g15_params.csv', 'g16_params.csv', 'g17_params.csv', 'i03_params.csv', 'i04_params.csv', 'i06_params.csv', 'i08_params.csv', 'i09_params.csv', 'i10_params.csv', 'i11_params.csv', 'i12_params.csv')) {
    $gpuConfig = Join-Path $Workspace ('config\' + $gpuName)
    if (-not (Test-Path -LiteralPath $gpuConfig -PathType Leaf)) { continue }
    $filesDir = Join-Path $dataPath 'MQL5\Files'
    New-Item -ItemType Directory -Path $filesDir -Force | Out-Null
    Copy-Item -LiteralPath $gpuConfig -Destination (Join-Path $filesDir $gpuName) -Force
    $commonDir = Join-Path $env:APPDATA 'MetaQuotes\Terminal\Common\Files'
    if (Test-Path -LiteralPath $commonDir -PathType Container) {
        Copy-Item -LiteralPath $gpuConfig -Destination (Join-Path $commonDir $gpuName) -Force
    }
    $testerRoot = Join-Path $env:APPDATA 'MetaQuotes\Tester'
    if (Test-Path -LiteralPath $testerRoot -PathType Container) {
        Get-ChildItem -LiteralPath $testerRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            Get-ChildItem -LiteralPath $_.FullName -Directory -Filter 'Agent-*' -ErrorAction SilentlyContinue | ForEach-Object {
                $agentFiles = Join-Path $_.FullName 'MQL5\Files'
                if (Test-Path -LiteralPath $agentFiles -PathType Container) {
                    Copy-Item -LiteralPath $gpuConfig -Destination (Join-Path $agentFiles $gpuName) -Force
                }
            }
        }
    }
}

# Sync native ONNX models into every location the sandbox may read from.
# MQL5 OnnxCreate(filename) resolves relative to MQL5\Files, and in strategy
# tester runs each agent has its own MQL5\Files tree, so copy to all of them.
$onnxDir = Join-Path $Workspace 'models'
if (Test-Path -LiteralPath $onnxDir -PathType Container) {
    $onnxFiles = @(Get-ChildItem -LiteralPath $onnxDir -Filter '*.onnx' -File -ErrorAction SilentlyContinue)
    $filesDir = Join-Path $dataPath 'MQL5\Files'
    New-Item -ItemType Directory -Path $filesDir -Force | Out-Null
    $commonDir = Join-Path $env:APPDATA 'MetaQuotes\Terminal\Common\Files'
    $testerRoot = Join-Path $env:APPDATA 'MetaQuotes\Tester'
    foreach ($m in $onnxFiles) {
        Copy-Item -LiteralPath $m.FullName -Destination (Join-Path $filesDir $m.Name) -Force
        if (Test-Path -LiteralPath $commonDir -PathType Container) {
            Copy-Item -LiteralPath $m.FullName -Destination (Join-Path $commonDir $m.Name) -Force
        }
        if (Test-Path -LiteralPath $testerRoot -PathType Container) {
            Get-ChildItem -LiteralPath $testerRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                Get-ChildItem -LiteralPath $_.FullName -Directory -Filter 'Agent-*' -ErrorAction SilentlyContinue | ForEach-Object {
                    # Create the Files dir if a brand-new agent has not made it yet;
                    # the tester may assign the run to any agent (including a new one).
                    $agentFiles = Join-Path $_.FullName 'MQL5\Files'
                    New-Item -ItemType Directory -Path $agentFiles -Force | Out-Null
                    Copy-Item -LiteralPath $m.FullName -Destination (Join-Path $agentFiles $m.Name) -Force
                }
            }
        }
    }
    if ($onnxFiles.Count -gt 0) { Write-Host ("Synced {0} ONNX model(s) to sandbox Files." -f $onnxFiles.Count) }
}

Write-Host ("Sync to {0} ({1}): {2} source files." -f $name, $dataPath, $copied)
