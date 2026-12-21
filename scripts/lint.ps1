param([switch]$Indicators, [switch]$Libraries, [switch]$All)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config\env.ps1')

$files = @()
if (-not $Indicators -or $All) {
    $dir = Join-Path $Workspace 'src\Experts\EA2027'
    Get-ChildItem -LiteralPath $dir -Filter '*.mq5' -File | Sort-Object Name | ForEach-Object {
        $files += [pscustomobject]@{ File = $_; Kind = 'EA'; Text = (Get-Content -LiteralPath $_.FullName -Raw) }
    }
}
if ($Indicators -or $All) {
    $dir = Join-Path $Workspace 'src\Indicators\EA2027'
    Get-ChildItem -LiteralPath $dir -Filter '*.mq5' -File | Sort-Object Name | ForEach-Object {
        $files += [pscustomobject]@{ File = $_; Kind = 'Indicator'; Text = (Get-Content -LiteralPath $_.FullName -Raw) }
    }
}
if ($Libraries -or $All) {
    $dir = Join-Path $Workspace 'src\Include\EA2027'
    Get-ChildItem -LiteralPath $dir -Filter '*.mqh' -File | Sort-Object Name | ForEach-Object {
        $files += [pscustomobject]@{ File = $_; Kind = 'Library'; Text = (Get-Content -LiteralPath $_.FullName -Raw) }
    }
}

$failures = 0
$warnings = 0
$magics = @{}
$serials = @{}

foreach ($item in $files) {
    $f = $item.File
    $text = $item.Text
    $code = (($text -split "`r?`n") | Where-Object { $_ -notmatch '^\s*//' }) -join "`n"
    $issues = @()
    $warns = @()

    if ($item.Kind -ne 'Library') {
        if ($text -notmatch '#property\s+strict') { $issues += 'missing #property strict' }
        if ($text -match '[A-Za-z]:\\') { $issues += 'hardcoded absolute path' }
        if ($text -notmatch 'int\s+OnInit\s*\(') { $issues += 'missing OnInit' }
        if ($code -match '\bMathIsNaN\s*\(|\bColorSet\s*\(|\bMathTanH\s*\(|\bOnnxGetOutputInfo\s*\(') {
            $issues += 'uses unavailable MQL5 API (MathIsNaN/ColorSet/MathTanH/OnnxGetOutputInfo)'
        }
    } else {
        $guard = [regex]::Match($text, '#ifndef\s+(\w+)\s*\r?\n\s*#define\s+\1\b')
        if (-not $guard.Success) { $issues += 'missing or mismatched include guard' }
        if ($text -notmatch '#endif') { $issues += 'missing #endif' }
        if ($code -match '\bMathIsNaN\s*\(|\bColorSet\s*\(|\bMathTanH\s*\(|\bOnnxGetOutputInfo\s*\(') {
            $issues += 'uses unavailable MQL5 API'
        }
    }

    if ($item.Kind -eq 'EA') {
        if ($f.Name -match '^EA2027_[GN]\d\d_') {
            if ($text -notmatch 'Serial:\s*EA2027-[GN]\d\d') { $issues += 'missing Serial header' }
        }
        if ($f.Name -match '^EA2027_G\d\d_') {
            $m = [regex]::Match($text, 'InpMagic\s*=\s*(\d+)')
            if ($m.Success) {
                $magic = $m.Groups[1].Value
                if ($magics.ContainsKey($magic)) { $issues += "duplicate magic $magic (also $($magics[$magic]))" }
                else { $magics[$magic] = $f.Name }
            } else { $issues += 'missing InpMagic' }
        }
        if ($text -notmatch '#include\s*<EA2027/EAFramework\.mqh>') { $issues += 'missing framework include' }
        if ($text -notmatch 'void\s+OnTick\s*\(') { $issues += 'missing OnTick' }
        if ($text -notmatch 'void\s+OnDeinit\s*\(') { $warns += 'missing OnDeinit cleanup' }
        if ($code -match 'OnnxCreate\s*\(') { $warns += 'direct OnnxCreate (sandbox unsafe; prefer COnnxModel::LoadFromBuffer)' }
        if ($code -match '\bFileOpen\s*\(') { $warns += 'FileOpen in EA (tester sandbox often returns empty)' }
    } elseif ($item.Kind -eq 'Indicator') {
        if ($text -notmatch '#property\s+indicator_(chart|separate)_window') { $issues += 'missing indicator window property' }
        if ($text -notmatch 'int\s+OnCalculate\s*\(') { $issues += 'missing OnCalculate' }
        if ($text -match 'void\s+OnTick\s*\(') { $issues += 'indicator must not define OnTick' }
        if ($text -notmatch 'void\s+OnDeinit\s*\(') { $warns += 'missing OnDeinit cleanup (recommended when indicator uses handles)' }
        if ($f.Name -match '^EA2027_I(\d\d)_') {
            $serial = 'EA2027-I' + $matches[1]
            if ($text -notmatch [regex]::Escape("Serial: $serial")) { $issues += "missing or wrong Serial header ($serial)" }
            if ($serials.ContainsKey($serial)) { $issues += "duplicate serial $serial (also $($serials[$serial]))" }
            else { $serials[$serial] = $f.Name }
        }
        $bm = [regex]::Match($text, '#property\s+indicator_buffers\s+(\d+)')
        $pm = [regex]::Match($text, '#property\s+indicator_plots\s+(\d+)')
        if ($bm.Success -and $pm.Success -and [int]$bm.Groups[1].Value -lt [int]$pm.Groups[1].Value) {
            $issues += 'indicator_buffers less than indicator_plots'
        }
    }

    if ($issues.Count -gt 0) {
        $failures++
        Write-Host ("FAIL {0}: {1}" -f $f.Name, ($issues -join '; '))
    } else {
        Write-Host ("PASS {0}" -f $f.Name)
    }
    if ($warns.Count -gt 0) {
        $warnings += $warns.Count
        Write-Host ("WARN {0}: {1}" -f $f.Name, ($warns -join '; '))
    }
}

$eaCount = @($files | Where-Object { $_.Kind -eq 'EA' }).Count
$indCount = @($files | Where-Object { $_.Kind -eq 'Indicator' }).Count
$libCount = @($files | Where-Object { $_.Kind -eq 'Library' }).Count
Write-Host ("Checked {0} EA, {1} indicator, {2} library file(s): {3} failure(s), {4} warning(s), {5} unique magic number(s), {6} unique indicator serial(s)." -f `
    $eaCount, $indCount, $libCount, $failures, $warnings, $magics.Count, $serials.Count)

if ($failures -gt 0) { exit 1 }
