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
    @{ Serial = 'EA2027-I02'; Name = 'EA2027_I02_MarketStructure'; Title = 'Market Structure'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I03'; Name = 'EA2027_I03_GpuZScoreBands'; Title = 'GPU Z-Score Bands'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I04'; Name = 'EA2027_I04_GpuMultiFactor'; Title = 'GPU MultiFactor Confluence'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I05'; Name = 'EA2027_I05_VolumeProfile'; Title = 'Volume Profile Navigator'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I06'; Name = 'EA2027_I06_GpuNeuralSignal'; Title = 'GPU Neural Signal'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I07'; Name = 'EA2027_I07_OnnxSignalBoard'; Title = 'ONNX Signal Board'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I08'; Name = 'EA2027_I08_KalmanHMMRegime'; Title = 'Kalman HMM Regime Compass'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I09'; Name = 'EA2027_I09_RegimeAdaptiveEnsemble'; Title = 'Regime Adaptive Ensemble'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I10'; Name = 'EA2027_I10_EntropyCompass'; Title = 'Entropy Compass'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I11'; Name = 'EA2027_I11_WaveletMRA'; Title = 'Wavelet MRA Compass'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
    @{ Serial = 'EA2027-I12'; Name = 'EA2027_I12_TechFusionConfluence'; Title = 'Tech Fusion Confluence'; ChartTF = 'H1'; Buffers = 3; Plots = 2; Notes = 'created from TemplateIndicator' }
)

function Get-IndicatorSerialNumber {
    param([string]$Serial)
    $m = [regex]::Match($Serial, '^EA2027-I(\d\d)$')
    if (-not $m.Success) { return -1 }
    return [int]$m.Groups[1].Value
}
