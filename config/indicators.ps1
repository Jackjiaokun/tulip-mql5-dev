# EA2027 custom indicator registry.
# One entry per indicator. new-indicator.ps1 uses this to allocate the next serial.
$Indicators = @(
    @{
        Serial  = 'EA2027-I01'
        Name    = 'EA2027_I01_MTF_TrendCompass'
        Title   = 'MTF Trend Compass'
        ChartTF = 'H1'
        Buffers = 9
        Plots   = 6
        Notes   = 'H4 trend + H1 signal + M15 trigger; score in buffer 8 (DRAW_NONE)'
    }
    @{ Serial = 'EA2027-I02'; Name = 'EA2027-I02_-Name'; Title = 'SmokeProbe'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
)

function Get-IndicatorSerialNumber {
    param([string]$Serial)
    $m = [regex]::Match($Serial, '^EA2027-I(\d\d)$')
    if (-not $m.Success) { return -1 }
    return [int]$m.Groups[1].Value
}
