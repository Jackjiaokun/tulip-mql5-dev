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

$gpuConfig = Join-Path $Workspace 'config\g08_params.csv'
if (Test-Path -LiteralPath $gpuConfig -PathType Leaf) {
    $filesDir = Join-Path $dataPath 'MQL5\Files'
    New-Item -ItemType Directory -Path $filesDir -Force | Out-Null
    Copy-Item -LiteralPath $gpuConfig -Destination (Join-Path $filesDir 'g08_params.csv') -Force
    $commonDir = Join-Path $env:APPDATA 'MetaQuotes\Terminal\Common\Files'
    if (Test-Path -LiteralPath $commonDir -PathType Container) {
        Copy-Item -LiteralPath $gpuConfig -Destination (Join-Path $commonDir 'g08_params.csv') -Force
    }
    $testerRoot = Join-Path $env:APPDATA 'MetaQuotes\Tester'
    if (Test-Path -LiteralPath $testerRoot -PathType Container) {
        Get-ChildItem -LiteralPath $testerRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            Get-ChildItem -LiteralPath $_.FullName -Directory -Filter 'Agent-*' -ErrorAction SilentlyContinue | ForEach-Object {
                $agentFiles = Join-Path $_.FullName 'MQL5\Files'
                if (Test-Path -LiteralPath $agentFiles -PathType Container) {
                    Copy-Item -LiteralPath $gpuConfig -Destination (Join-Path $agentFiles 'g08_params.csv') -Force
                }
            }
        }
    }
}

Write-Host ("Sync to {0} ({1}): {2} source files." -f $name, $dataPath, $copied)
