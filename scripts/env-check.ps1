param([string]$Terminal)

$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'config\env.ps1')

function Test-Item {
    param([string]$Path, [switch]$File)
    if ($File) { return (Test-Path -LiteralPath $Path -PathType Leaf) }
    return (Test-Path -LiteralPath $Path -PathType Container)
}

Write-Host "EA DEV ENV CHECK"
Write-Host "Workspace: $Workspace"
Write-Host "Git: $((Get-Command git -ErrorAction SilentlyContinue).Source)"

$names = if ($Terminal) { @($Terminal) } else { @($Terminals.Keys) }
foreach ($name in $names) {
    $path = Resolve-TerminalPath -Name $name
    $okTerminal = Test-Item -Path (Join-Path $path 'terminal64.exe') -File
    $okEditor   = Test-Item -Path (Join-Path $path 'MetaEditor64.exe') -File
    $okTester   = Test-Item -Path (Join-Path $path 'metatester64.exe') -File
    $okMql5     = Test-Item -Path (Join-Path $path 'MQL5')
    $okExperts  = Test-Item -Path (Join-Path $path 'MQL5\Experts')
    $okInclude  = Test-Item -Path (Join-Path $path 'MQL5\Include')
    $okBases    = Test-Item -Path (Join-Path $path 'bases')
    $status = if ($okTerminal -and $okEditor -and $okTester -and $okMql5 -and $okExperts -and $okInclude) { 'OK' } else { 'INCOMPLETE' }
    $active = if ($name -eq $ActiveTerminal) { ' <ACTIVE>' } else { '' }
    Write-Host ("[{0}] {1,-9} {2}{3}" -f $status, $name, $path, $active)
    Write-Host ("    terminal64={0} editor={1} tester={2} MQL5={3} Experts={4} Include={5} bases={6}" -f $okTerminal, $okEditor, $okTester, $okMql5, $okExperts, $okInclude, $okBases)
}

Write-Host "Active terminal: $(Get-ActiveTerminalPath)"
Write-Host "Source tree: $(Test-Item (Join-Path $Workspace 'src\Experts\EA2027'))"
