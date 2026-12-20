$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'config\env.ps1')

$dir = Join-Path $Workspace 'src\Experts\EA2027'
$files = Get-ChildItem -LiteralPath $dir -Filter '*.mq5' -File | Sort-Object Name
$failures = 0
$magics = @{}

foreach ($f in $files) {
    $text = Get-Content -LiteralPath $f.FullName -Raw
    $issues = @()

    if ($f.Name -match '^EA2027_G\d\d_') {
        if ($text -notmatch 'Serial:\s*EA2027-G\d\d') {
            $issues += 'missing Serial header'
        }
        $m = [regex]::Match($text, 'InpMagic\s*=\s*(\d+)')
        if ($m.Success) {
            $magic = $m.Groups[1].Value
            if ($magics.ContainsKey($magic)) {
                $issues += "duplicate magic $magic (also $($magics[$magic]))"
            } else {
                $magics[$magic] = $f.Name
            }
        } else {
            $issues += 'missing InpMagic'
        }
    }

    if ($text -notmatch '#include\s*<EA2027/EAFramework\.mqh>') {
        $issues += 'missing framework include'
    }
    if ($text -notmatch '#property\s+strict') {
        $issues += 'missing #property strict'
    }
    if ($text -notmatch 'int\s+OnInit\s*\(') {
        $issues += 'missing OnInit'
    }
    if ($text -notmatch 'void\s+OnTick\s*\(') {
        $issues += 'missing OnTick'
    }
    if ($text -match '[A-Za-z]:\\') {
        $issues += 'hardcoded absolute path'
    }

    if ($issues.Count -gt 0) {
        $failures++
        Write-Host ("FAIL {0}: {1}" -f $f.Name, ($issues -join '; '))
    } else {
        Write-Host ("PASS {0}" -f $f.Name)
    }
}

Write-Host ("Checked {0} EA files, {1} failure(s), {2} unique magic number(s)." -f `
    $files.Count, $failures, $magics.Count)

if ($failures -gt 0) { exit 1 }
