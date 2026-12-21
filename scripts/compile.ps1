param(
    [string]$File,
    [string]$Terminal,
    [switch]$NoSync,
    [switch]$All,
    [switch]$Indicators,
    [switch]$Scripts,
    [switch]$Everything
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config\env.ps1')

$name = if ($Terminal) { $Terminal } else { $ActiveTerminal }
$terminalPath = Resolve-TerminalPath -Name $name
$dataPath = Get-TerminalDataPath -Name $name
$editor = Join-Path $terminalPath 'MetaEditor64.exe'
if (-not (Test-Path -LiteralPath $editor -PathType Leaf)) {
    $editor = Join-Path $terminalPath 'metaeditor64.exe'
}
if (-not (Test-Path -LiteralPath $editor -PathType Leaf)) { throw "MetaEditor not found in $terminalPath" }

if (-not $NoSync) {
    & (Join-Path $PSScriptRoot 'sync.ps1') -Terminal $name | Out-Null
}

$srcRoot = Join-Path $Workspace 'src'
$srcFiles = @()
if ($File) {
    if ([System.IO.Path]::IsPathRooted($File)) {
        $srcFiles = @($File)
    } else {
        $candidates = @(
            (Join-Path $srcRoot "Experts\EA2027\$File"),
            (Join-Path $srcRoot "Indicators\EA2027\$File"),
            (Join-Path $srcRoot "Scripts\EA2027\$File")
        )
        $srcFiles = @($candidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
        if ($srcFiles.Count -eq 0) { throw "Source file not found: $File" }
        if ($srcFiles.Count -gt 1) { throw "Ambiguous source file: $File" }
    }
} else {
    $kinds = @()
    if ($Everything -or $All -or (-not $Indicators -and -not $Scripts)) { $kinds += 'Experts' }
    if ($Everything -or $Indicators) { $kinds += 'Indicators' }
    if ($Everything -or $Scripts)    { $kinds += 'Scripts' }
    foreach ($kind in $kinds) {
        $dir = Join-Path $srcRoot ($kind + '\EA2027')
        if (Test-Path -LiteralPath $dir -PathType Container) {
            $srcFiles += @(Get-ChildItem -LiteralPath $dir -Filter '*.mq5' -File -Recurse | Select-Object -ExpandProperty FullName)
        }
    }
    if (-not $All -and -not $Everything -and -not $Indicators -and -not $Scripts -and $srcFiles.Count -gt 1) {
        throw "Multiple EAs found. Use -File <name> or -All."
    }
}

$include = Join-Path $dataPath 'MQL5\Include'
$logDir = Join-Path $Workspace 'logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$failed = 0
$warningCount = 0

foreach ($src in $srcFiles) {
    $relative = $src.Substring($srcRoot.Length + 1)
    $dest = Join-Path $dataPath ("MQL5\" + $relative)
    New-Item -ItemType Directory -Path (Split-Path -Parent $dest) -Force | Out-Null
    Copy-Item -LiteralPath $src -Destination $dest -Force

    $log = Join-Path $logDir ("compile_" + [System.IO.Path]::GetFileNameWithoutExtension($src) + ".log")
    if (Test-Path -LiteralPath $log) { Remove-Item -LiteralPath $log -Force }
    $ex5 = [System.IO.Path]::ChangeExtension($dest, '.ex5')
    if (Test-Path -LiteralPath $ex5) { Remove-Item -LiteralPath $ex5 -Force }
    $argList = @("/compile:`"$dest`"", "/log:`"$log`"")
    $proc = Start-Process -FilePath $editor -ArgumentList $argList -Wait -PassThru -WorkingDirectory $terminalPath
    $logText = if (Test-Path -LiteralPath $log) { (Get-Content -LiteralPath $log -Raw) -split "`r?`n" } else { @() }
    $errors = @($logText | Where-Object { $_ -match '\berror\b' })
    $warns = @($logText | Where-Object { $_ -match '\bwarning\b' })
    $clean = @($logText | Where-Object { $_ -match 'result\s*:?\s*0 errors' }).Count -gt 0
    if (-not $clean -or $errors.Count -gt 0 -or -not (Test-Path -LiteralPath $ex5)) {
        $failed++
        Write-Host ("COMPILE FAILED: {0} (exit {1})" -f $relative, $proc.ExitCode)
        $logText | Select-Object -Last 20 | ForEach-Object { Write-Host "  $_" }
    } else {
        $warningCount += $warns.Count
        Write-Host ("COMPILE OK: {0} (warnings={1})" -f $relative, $warns.Count)
    }
}

Write-Host ("Compiled {0} file(s): {1} failed, {2} warning(s)." -f $srcFiles.Count, $failed, $warningCount)
if ($failed -gt 0) { throw "$failed file(s) failed to compile." }
