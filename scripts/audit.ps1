param([string]$OutputCsv)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config\env.ps1')

$src = Join-Path $Workspace 'src'
$checks = New-Object System.Collections.Generic.List[object]

function Add-Check {
    param([string]$Layer, [string]$Name, [bool]$Ok, [string]$Detail = '')
    $checks.Add([pscustomobject]@{ Layer = $Layer; Name = $Name; Status = $(if ($Ok) { 'PASS' } else { 'FAIL' }); Detail = $Detail })
}

$eaDir    = Join-Path $src 'Experts\EA2027'
$indDir   = Join-Path $src 'Indicators\EA2027'
$scrDir   = Join-Path $src 'Scripts\EA2027'
$libDir   = Join-Path $src 'Include\EA2027'

$eas  = @(Get-ChildItem -LiteralPath $eaDir  -Filter '*.mq5' -File -ErrorAction SilentlyContinue)
$inds = @(Get-ChildItem -LiteralPath $indDir -Filter '*.mq5' -File -ErrorAction SilentlyContinue)
$scrs = @(Get-ChildItem -LiteralPath $scrDir -Filter '*.mq5' -File -ErrorAction SilentlyContinue)
$libs = @(Get-ChildItem -LiteralPath $libDir -Filter '*.mqh' -File -ErrorAction SilentlyContinue)

Add-Check 'Layout' 'EA sources'  ($eas.Count -gt 0)  ("count={0}" -f $eas.Count)
Add-Check 'Layout' 'Indicators'  ($inds.Count -gt 0) ("count={0}" -f $inds.Count)
Add-Check 'Layout' 'Scripts'     ($scrs.Count -gt 0) ("count={0}" -f $scrs.Count)
Add-Check 'Layout' 'Libraries'   ($libs.Count -gt 0) ("count={0}" -f $libs.Count)

# Brand, license and version discovery
Add-Check 'Brand'  'Logo SVG'   (Test-Path -LiteralPath (Join-Path $Workspace 'assets\brand\tulip-fintech-logo.svg'))
Add-Check 'Brand'  'LICENSE'    (Test-Path -LiteralPath (Join-Path $Workspace 'LICENSE'))
Add-Check 'Brand'  'NOTICE'     (Test-Path -LiteralPath (Join-Path $Workspace 'NOTICE'))
Add-Check 'Brand'  'VERSION'    (Test-Path -LiteralPath (Join-Path $Workspace 'VERSION'))

# Guard library presence and version macro consistency
$guardLibs = @('EAFramework.mqh', 'MathGuard.mqh', 'IndicatorGuard.mqh', 'RiskGuard.mqh', 'OnnxModel.mqh')
foreach ($g in $guardLibs) {
    Add-Check 'Guard' $g (Test-Path -LiteralPath (Join-Path $libDir $g))
}
$verFile = Join-Path $Workspace 'VERSION'
$verText = if (Test-Path -LiteralPath $verFile) { Get-Content -LiteralPath $verFile -Raw } else { '' }
$fwText  = if (Test-Path -LiteralPath (Join-Path $libDir 'EAFramework.mqh')) { Get-Content -LiteralPath (Join-Path $libDir 'EAFramework.mqh') -Raw } else { '' }
$vm = [regex]::Match($fwText, '#define\s+EA2027_LIB_VERSION\s+"([^"]+)"')
Add-Check 'Version' 'EA2027_LIB_VERSION' $vm.Success $vm.Groups[1].Value
Add-Check 'Version' 'VERSION matches macro' ($vm.Success -and $verText.Contains($vm.Groups[1].Value))

# Library include-guard & forbidden API check
$badGuard = @()
$badApi = @()
foreach ($l in $libs) {
    $t = Get-Content -LiteralPath $l.FullName -Raw
    $code = (($t -split "`r?`n") | Where-Object { $_ -notmatch '^\s*//' }) -join "`n"
    if ($t -notmatch '#ifndef\s+(\w+)\s*\r?\n\s*#define\s+\1\b' -or $t -notmatch '#endif') { $badGuard += $l.Name }
    if ($code -match '\bMathIsNaN\s*\(|\bColorSet\s*\(|\bMathTanH\s*\(|\bOnnxGetOutputInfo\s*\(') { $badApi += $l.Name }
}
Add-Check 'Library' 'include guards' ($badGuard.Count -eq 0) ($badGuard -join ', ')
Add-Check 'Library' 'no unavailable MQL5 API' ($badApi.Count -eq 0) ($badApi -join ', ')

# Unique magic numbers
$magics = @{}
$dups = @()
foreach ($e in $eas) {
    if ($e.Name -in @('TemplateEA.mq5', 'SmokeEA.mq5')) { continue }
    $t = Get-Content -LiteralPath $e.FullName -Raw
    $m = [regex]::Match($t, 'InpMagic\s*=\s*(\d+)')
    if ($m.Success) {
        $k = $m.Groups[1].Value
        if ($magics.ContainsKey($k)) { $dups += "$k ($($magics[$k]) / $($e.Name))" }
        else { $magics[$k] = $e.Name }
    }
}
Add-Check 'EA' 'unique magic numbers' ($dups.Count -eq 0) ("unique={0}; dup={1}" -f $magics.Count, ($dups -join '; '))

# ONNX registry consistency
$onnxReg = Join-Path $root 'config\onnx.ps1'
if (Test-Path -LiteralPath $onnxReg) {
    $regText = Get-Content -LiteralPath $onnxReg -Raw
    $missing = @()
    foreach ($m in [regex]::Matches($regText, "Model\s*=\s*'([^']+)'")) {
        if (-not (Test-Path -LiteralPath (Join-Path $Workspace ('models\' + $m.Groups[1].Value)))) {
            $missing += $m.Groups[1].Value
        }
    }
    Add-Check 'ONNX' 'registry model files' ($missing.Count -eq 0) ("missing={0}" -f ($missing -join ', '))
} else {
    Add-Check 'ONNX' 'registry exists' $false
}

# Toolchain checks
foreach ($tool in @('env-check.ps1','sync.ps1','compile.ps1','backtest.ps1','lint.ps1','run.ps1','audit.ps1')) {
    Add-Check 'Toolchain' $tool (Test-Path -LiteralPath (Join-Path $PSScriptRoot $tool))
}

$rows = $checks | ForEach-Object { $_ }
$rows | Format-Table -AutoSize | Out-String | Write-Host
if ($OutputCsv) {
    $rows | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation -Encoding UTF8
    Write-Host ("Audit CSV written: {0}" -f $OutputCsv)
}
$fails = @($rows | Where-Object { $_.Status -eq 'FAIL' })
Write-Host ("Architecture audit: {0} check(s), {1} failure(s)." -f $rows.Count, $fails.Count)
if ($fails.Count -gt 0) { exit 1 }
