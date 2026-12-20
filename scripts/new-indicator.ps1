param(
    [Parameter(Mandatory = $true)][string]$Name,
    [string]$Title
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config\env.ps1')
. (Join-Path $root 'config\indicators.ps1')

$template = Join-Path $root 'src\Indicators\EA2027\TemplateIndicator.mq5'
$dir = Join-Path $root 'src\Indicators\EA2027'
$cfgPath = Join-Path $root 'config\indicators.ps1'
if (-not (Test-Path -LiteralPath $template -PathType Leaf)) { throw "Template not found: $template" }

$m = [regex]::Match($Name, '^(EA2027-I\d\d)_(.+)$')
if ($m.Success) {
    $serial = $m.Groups[1].Value
    $short = $m.Groups[2].Value
} else {
    $short = $Name
    $used = @($Indicators | ForEach-Object { Get-IndicatorSerialNumber $_.Serial })
    Get-ChildItem -LiteralPath $dir -Filter 'EA2027_I*.mq5' -File | ForEach-Object {
        $mm = [regex]::Match($_.BaseName, '^EA2027_I(\d\d)_')
        if ($mm.Success) { $used += [int]$mm.Groups[1].Value }
    }
    $next = 1
    while ($used -contains $next) { $next++ }
    $serial = 'EA2027-I{0:D2}' -f $next
}

if ($Indicators | Where-Object { $_.Serial -eq $serial }) { throw "Serial already registered: $serial" }
$fileSerial = $serial.Replace('-', '_')
$fileName = "${fileSerial}_${short}"
$target = Join-Path $dir "$fileName.mq5"
if (Test-Path -LiteralPath $target) { throw "Indicator already exists: $target" }

$displayTitle = if ($Title) { $Title } else { $short }
$text = Get-Content -LiteralPath $template -Raw
$text = $text.Replace('TemplateIndicator', $fileName)
$text = $text.Replace('EA2027-Ixx', $serial)
[System.IO.File]::WriteAllText($target, $text, [System.Text.UTF8Encoding]::new($false))

$entry = "    @{ Serial = '$serial'; Name = '$fileName'; Title = '$displayTitle'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }"
$cfg = Get-Content -LiteralPath $cfgPath -Raw
$newCfg = [regex]::Replace($cfg, '(?m)^\)', "$entry`n)")
if ($newCfg -eq $cfg) { throw "Could not update indicator registry: $cfgPath" }
[System.IO.File]::WriteAllText($cfgPath, $newCfg, [System.Text.UTF8Encoding]::new($false))

Write-Host ("Created indicator: {0}" -f $target)
Write-Host ("Registered serial: {0} ({1})" -f $serial, $displayTitle)
Write-Host ("Next: scripts\compile.ps1 -File {0}.mq5" -f $fileName)
