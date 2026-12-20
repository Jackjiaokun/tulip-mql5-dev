# EA development environment config. Switch terminal by editing $ActiveTerminal.
$Workspace = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

$Terminals = @{
    exness   = 'D:\MetaTrader 5 EXNESS'
    buddy    = 'D:\MetaTrader 5 EXNESS buddy'
    opencode = 'D:\MetaTrader 5 EXNESSopencode'
    rose     = 'D:\MT5_RoseVerify'
    prism    = 'D:\PRISM7_MT5'
}

$ActiveTerminal = 'exness'

function Resolve-TerminalPath {
    param([string]$Name = $ActiveTerminal)
    if (-not $Terminals.ContainsKey($Name)) {
        throw "Unknown terminal '$Name'. Available: $($Terminals.Keys -join ', ')"
    }
    return $Terminals[$Name]
}

function Get-ActiveTerminalPath {
    return Resolve-TerminalPath -Name $ActiveTerminal
}

function Get-TerminalDataPath {
    param([string]$Name = $ActiveTerminal)
    $install = Resolve-TerminalPath -Name $Name
    $roaming = Join-Path $env:APPDATA 'MetaQuotes\Terminal'
    if (Test-Path -LiteralPath $roaming -PathType Container) {
        foreach ($dir in Get-ChildItem -LiteralPath $roaming -Directory) {
            $origin = Join-Path $dir.FullName 'origin.txt'
            if (Test-Path -LiteralPath $origin -PathType Leaf) {
                $p = (Get-Content -LiteralPath $origin -Raw).Trim()
                if ($p -ieq $install) { return $dir.FullName }
            }
        }
    }
    return $install
}
