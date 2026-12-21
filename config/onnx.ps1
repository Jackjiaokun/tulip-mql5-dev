# ONNX model registry for EA2027. Dot-source this file.
# One slot = one self-contained native-ONNX setup (model + embedded bytes + EA).
# run.ps1 -Command onnx-train/onnx-embed -Name <Code> resolves entries here.

$Workspace = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

$OnnxModels = @(
    @{
        Slot        = 1
        Code        = 'N01'
        Serial      = 'EA2027-N01'
        Title       = 'Direction classifier (3-class)'
        Kind        = 'classification'
        Expert      = 'EA2027\EA2027_N01_OnnxSignal'
        Model       = 'EA2027_N01.onnx'
        DataHeader  = 'OnnxModelData.mqh'
        DataSymbol  = 'gOnnxModelBytes'
        Guard       = '__EA2027_ONNX_MODEL_DATA_MQH__'
        TrainScript = 'scripts\onnx_train.py'
        Meta        = 'config\onnx.json'
        Outputs     = 3
    },
    @{
        Slot        = 2
        Code        = 'N02'
        Serial      = 'EA2027-N02'
        Title       = 'Return regressor + H4 trend filter'
        Kind        = 'regression'
        Expert      = 'EA2027\EA2027_N02_OnnxRegression'
        Model       = 'EA2027_N02.onnx'
        DataHeader  = 'OnnxModelDataN02.mqh'
        DataSymbol  = 'gOnnxModelBytesN02'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N02_MQH__'
        TrainScript = 'scripts\onnx_train_n02.py'
        Meta        = 'config\onnx_n02.json'
        Outputs     = 1
    },
    @{
        Slot        = 3
        Code        = 'N03'
        Serial      = 'EA2027-N03'
        Title       = 'Sequence 1D-CNN binary classifier + H4 gate'
        Kind        = 'sequence-cnn'
        Expert      = 'EA2027\EA2027_N03_OnnxSequenceCNN'
        Model       = 'EA2027_N03.onnx'
        DataHeader  = 'OnnxModelDataN03.mqh'
        DataSymbol  = 'gOnnxModelBytesN03'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N03_MQH__'
        TrainScript = 'scripts\onnx_train_n03.py'
        Meta        = 'config\onnx_n03.json'
        Outputs     = 1
    },
    @{
        Slot        = 4
        Code        = 'N04'
        Serial      = 'EA2027-N04'
        Title       = 'LSTM sequence regressor + H4 trend gate'
        Kind        = 'sequence-lstm'
        Expert      = 'EA2027\EA2027_N04_OnnxLSTM'
        Model       = 'EA2027_N04.onnx'
        DataHeader  = 'OnnxModelDataN04.mqh'
        DataSymbol  = 'gOnnxModelBytesN04'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N04_MQH__'
        TrainScript = 'scripts\onnx_train_n04.py'
        Meta        = 'config\onnx_n04.json'
        Outputs     = 1
    },
    @{
        Slot        = 5
        Code        = 'N05'
        Serial      = 'EA2027-N05'
        Title       = 'Transformer self-attention regressor + H4 gate'
        Kind        = 'transformer'
        Expert      = 'EA2027\EA2027_N05_OnnxTransformer'
        Model       = 'EA2027_N05.onnx'
        DataHeader  = 'OnnxModelDataN05.mqh'
        DataSymbol  = 'gOnnxModelBytesN05'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N05_MQH__'
        TrainScript = 'scripts\onnx_train_n05.py'
        Meta        = 'config\onnx_n05.json'
        Outputs     = 1
    },
    @{
        Slot        = 6
        Code        = 'N06'
        Serial      = 'EA2027-N06'
        Title       = 'Wide-feature gated regressor (32 features) + H4 gate'
        Kind        = 'wide-feature'
        Expert      = 'EA2027\EA2027_N06_OnnxWideFeatures'
        Model       = 'EA2027_N06.onnx'
        DataHeader  = 'OnnxModelDataN06.mqh'
        DataSymbol  = 'gOnnxModelBytesN06'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N06_MQH__'
        TrainScript = 'scripts\onnx_train_n06.py'
        Meta        = 'config\onnx_n06.json'
        Outputs     = 1
    },
    @{
        Slot        = 7
        Code        = 'N07'
        Serial      = 'EA2027-N07'
        Title       = 'ONNX directional + staged breakeven (high win-rate)'
        Kind        = 'directional-be'
        Expert      = 'EA2027\EA2027_N07_OnnxBreakeven'
        Model       = 'EA2027_N07.onnx'
        DataHeader  = 'OnnxModelDataN07.mqh'
        DataSymbol  = 'gOnnxModelBytesN07'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N07_MQH__'
        TrainScript = 'scripts\onnx_train_n07.py'
        Meta        = 'config\onnx_n07.json'
        Outputs     = 1
    },
    @{
        Slot        = 8
        Code        = 'N08'
        Serial      = 'EA2027-N08'
        Title       = 'Mixture-of-Experts + uncertainty gate + staged breakeven'
        Kind        = 'moe-uncertainty'
        Expert      = 'EA2027\EA2027_N08_OnnxMoE'
        Model       = 'EA2027_N08.onnx'
        DataHeader  = 'OnnxModelDataN08.mqh'
        DataSymbol  = 'gOnnxModelBytesN08'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N08_MQH__'
        TrainScript = 'scripts\onnx_train_n08.py'
        Meta        = 'config\onnx_n08.json'
        Outputs     = 5
    },
    @{
        Slot        = 9
        Code        = 'N09'
        Serial      = 'EA2027-N09'
        Title       = 'Quantile regression + distribution-guided adaptive risk'
        Kind        = 'quantile-adaptive'
        Expert      = 'EA2027\EA2027_N09_OnnxQuantile'
        Model       = 'EA2027_N09.onnx'
        DataHeader  = 'OnnxModelDataN09.mqh'
        DataSymbol  = 'gOnnxModelBytesN09'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N09_MQH__'
        TrainScript = 'scripts\onnx_train_n09.py'
        Meta        = 'config\onnx_n09.json'
        Outputs     = 5
    },
    @{
        Slot        = 10
        Code        = 'N10'
        Serial      = 'EA2027-N10'
        Title       = 'Multi-task direction + volatility, trailing-profit engine'
        Kind        = 'multitask-trailing'
        Expert      = 'EA2027\EA2027_N10_OnnxMultiTask'
        Model       = 'EA2027_N10.onnx'
        DataHeader  = 'OnnxModelDataN10.mqh'
        DataSymbol  = 'gOnnxModelBytesN10'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N10_MQH__'
        TrainScript = 'scripts\onnx_train_n10.py'
        Meta        = 'config\onnx_n10.json'
        Outputs     = 2
    },
    @{
        Slot        = 11
        Code        = 'N11'
        Serial      = 'EA2027-N11'
        Title       = 'Temporal convolution network + staged trailing, 300% target'
        Kind        = 'tcn-trailing'
        Expert      = 'EA2027\EA2027_N11_OnnxTCN'
        Model       = 'EA2027_N11.onnx'
        DataHeader  = 'OnnxModelDataN11.mqh'
        DataSymbol  = 'gOnnxModelBytesN11'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N11_MQH__'
        TrainScript = 'scripts\onnx_train_n11.py'
        Meta        = 'config\onnx_n11.json'
        Outputs     = 2
    },
    @{
        Slot        = 12
        Code        = 'N12'
        Serial      = 'EA2027-N12'
        Title       = 'State-space model (S4D) long sequence + staged trailing, 400% target'
        Kind        = 'ssm-sequential'
        Expert      = 'EA2027\EA2027_N12_OnnxSSM'
        Model       = 'EA2027_N12.onnx'
        DataHeader  = 'OnnxModelDataN12.mqh'
        DataSymbol  = 'gOnnxModelBytesN12'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N12_MQH__'
        TrainScript = 'scripts\onnx_train_n12.py'
        Meta        = 'config\onnx_n12.json'
        Outputs     = 2
    },
    @{
        Slot        = 13
        Code        = 'N13'
        Serial      = 'EA2027-N13'
        Title       = 'Fourier KAN (learnable activation) + trailing, 500% target'
        Kind        = 'fourier-kan'
        Expert      = 'EA2027\EA2027_N13_OnnxKAN'
        Model       = 'EA2027_N13.onnx'
        DataHeader  = 'OnnxModelDataN13.mqh'
        DataSymbol  = 'gOnnxModelBytesN13'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N13_MQH__'
        TrainScript = 'scripts\onnx_train_n13.py'
        Meta        = 'config\onnx_n13.json'
        Outputs     = 2
    },
    @{
        Slot        = 14
        Code        = 'N14'
        Serial      = 'EA2027-N14'
        Title       = 'SENet channel-attention residual net + trailing, 600% target'
        Kind        = 'senet-attention'
        Expert      = 'EA2027\EA2027_N14_OnnxSENet'
        Model       = 'EA2027_N14.onnx'
        DataHeader  = 'OnnxModelDataN14.mqh'
        DataSymbol  = 'gOnnxModelBytesN14'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N14_MQH__'
        TrainScript = 'scripts\onnx_train_n14.py'
        Meta        = 'config\onnx_n14.json'
        Outputs     = 2
    },
    @{
        Slot        = 15
        Code        = 'N15'
        Serial      = 'EA2027-N15'
        Title       = 'Modern Hopfield associative memory + stability-first engine, 700% target'
        Kind        = 'hopfield-stability'
        Expert      = 'EA2027\EA2027_N15_OnnxHopfield'
        Model       = 'EA2027_N15.onnx'
        DataHeader  = 'OnnxModelDataN15.mqh'
        DataSymbol  = 'gOnnxModelBytesN15'
        Guard       = '__EA2027_ONNX_MODEL_DATA_N15_MQH__'
        TrainScript = 'scripts\onnx_train_n15.py'
        Meta        = 'config\onnx_n15.json'
        Outputs     = 2
    }
)

function Get-OnnxModel {
    param([string]$Code, [int]$Slot = 0)
    if ($Code) {
        return $OnnxModels | Where-Object { $_.Code -ieq $Code } | Select-Object -First 1
    }
    if ($Slot -gt 0) {
        return $OnnxModels | Where-Object { $_.Slot -eq $Slot } | Select-Object -First 1
    }
    return $null
}
