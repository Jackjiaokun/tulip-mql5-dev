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

Write-Host ("Sync to {0} ({1}): {2} source files." -f $name, $dataPath, $copied)
