param(
    [string]$Expert = 'EA2027\TemplateEA',
    [string]$Symbol = 'XAUUSD',
    [string]$Period = 'H1',
    [string]$From = '2025.01.01',
    [string]$To = '2025.12.31',
    [hashtable]$Inputs = @{},
    [string]$Terminal,
    [string]$Login,
    [string]$Server,
    [int]$Model = 1,
    [double]$Deposit = 10000,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config\env.ps1')

$name = if ($Terminal) { $Terminal } else { $ActiveTerminal }
$terminalPath = Resolve-TerminalPath -Name $name
$dataPath = Get-TerminalDataPath -Name $name
$terminalExe = Join-Path $terminalPath 'terminal64.exe'
if (-not (Test-Path -LiteralPath $terminalExe -PathType Leaf)) { throw "terminal64.exe not found in $terminalPath" }

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$safeExpert = ($Expert -replace '[\\/:*?"<>|]', '_')
$report = ("{0}_{1}_{2}_{3}" -f $safeExpert, $Symbol, $Period, $stamp)
$iniPath = Join-Path $Workspace ("work\bt_" + $stamp + ".ini")
$template = Get-Content -LiteralPath (Join-Path $root 'config\backtest.ini.template') -Raw

$inputLines = ($Inputs.GetEnumerator() | ForEach-Object { "{0}={1}" -f $_.Key, $_.Value }) -join "`r`n"
if (-not $inputLines) { $inputLines = 'InpPlaceholder=0' }

$content = $template
$content = $content -replace '__EXPERT__', $Expert
$content = $content -replace '__SYMBOL__', $Symbol
$content = $content -replace '__PERIOD__', $Period
$content = $content -replace '__FROM__', $From
$content = $content -replace '__TO__', $To
$content = $content -replace '__REPORT__', $report
$content = $content -replace '__INPUTS__', $inputLines
$content = $content -replace 'Deposit=10000', ("Deposit={0}" -f $Deposit)
$content = $content -replace 'Model=1', ("Model={0}" -f $Model)

if ($Login) {
    $content = $content -replace '; Login=12345678', ("Login={0}" -f $Login)
}
if ($Server) {
    $content = $content -replace '; Server=Exness-MT5Trial5', ("Server={0}" -f $Server)
}

New-Item -ItemType Directory -Path (Join-Path $Workspace 'work') -Force | Out-Null
[System.IO.File]::WriteAllText($iniPath, $content, [System.Text.Encoding]::ASCII)

Write-Host ("Backtest: {0} {1} {2} {3}->{4}" -f $Expert, $Symbol, $Period, $From, $To)
if ($DryRun) {
    Write-Host ("Config generated: {0}" -f $iniPath)
    return
}
$proc = Start-Process -FilePath $terminalExe -ArgumentList @("/config:`"$iniPath`"") -Wait -PassThru -WorkingDirectory $terminalPath
Write-Host ("Terminal exit code: {0}" -f $proc.ExitCode)

$reportFile = Get-ChildItem -LiteralPath $dataPath -Filter "$report.htm" -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $reportFile) {
    $reportFile = Get-ChildItem -LiteralPath $terminalPath -Filter "$report.htm" -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
}
if ($reportFile) {
    $destDir = Join-Path $Workspace 'reports'
    Copy-Item -LiteralPath $reportFile.FullName -Destination (Join-Path $destDir ($report + '.htm')) -Force
    Write-Host ("Report: {0}" -f (Join-Path $destDir ($report + '.htm')))
} else {
    Write-Host "Report file not found automatically; check terminal directory."
}
Write-Host ("Config: {0}" -f $iniPath)
