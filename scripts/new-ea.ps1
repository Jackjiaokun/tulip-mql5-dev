param([Parameter(Mandatory = $true)][string]$Name)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$template = Join-Path $root 'src\Experts\EA2027\TemplateEA.mq5'
$target = Join-Path $root ("src\Experts\EA2027\$Name.mq5")

if (-not (Test-Path -LiteralPath $template -PathType Leaf)) { throw "Template not found: $template" }
if (Test-Path -LiteralPath $target) { throw "EA already exists: $target" }

$text = Get-Content -LiteralPath $template -Raw
$text = $text -replace 'TemplateEA', $Name
[System.IO.File]::WriteAllText($target, $text, [System.Text.UTF8Encoding]::new($true))
Write-Host ("Created: {0}" -f $target)
