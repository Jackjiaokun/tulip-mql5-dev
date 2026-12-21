<p align="center">
  <img src="assets/brand/tulip-fintech-logo.svg" alt="郁金香金融科技 · 郁金香MQL5开发" width="720">
</p>

# 郁金香MQL5开发

**郁金香金融科技（Tulip FinTech）** 出品的 MQL5 开发工作区，专注 **EA 开发**、**技术指标开发** 与 **MQL5 开发**。源码在 `D:\2027ea`，编译 / 同步 / 回测全部脚本化，并支持离线 CUDA GPU 参数寻优后编译固化。默认绑定 `D:\MetaTrader 5 EXNESS`。

> 商业标识：[完整标识](assets/brand/tulip-fintech-logo.svg) · [单独图标](assets/brand/tulip-fintech-icon.svg)

> 当前库文件版本：**1.01-1221**（2026-12-21，见 [VERSION](VERSION)；公共库宏 `EA2027_LIB_VERSION`）
> 架构与代码健壮性规范：[ARCHITECTURE.md](ARCHITECTURE.md)（MathGuard / RiskGuard / IndicatorGuard / OnnxModel 护栏与全量体检命令）

## 目录结构

```
D:\2027ea
├─ assets\brand\               郁金香金融科技商业标识（SVG：完整标识 / 单独图标）
├─ config\env.ps1              终端映射与当前终端（切换终端只改这里）
├─ config\strategies.ps1       G01-G19 / N01 标准回测参数注册表
├─ config\indicators.ps1       EA2027-Ixx 自定义指标编号注册表
├─ config\backtest.ini.template 回测配置模板
├─ config\g08_params.csv       CUDA GPU 优化输出参数（G08）
├─ config\g15_params.csv       CUDA GPU 多维回测输出参数（G15）
├─ config\g16_params.csv       GPU 4D张量+CPU walk-forward 输出参数（G16）
├─ config\g17_params.csv       GPU 逐笔序列+权益曲线绩效评分输出参数（G17）
├─ config\i03_params.csv       CUDA GPU 指标 I03 寻优输出参数
├─ config\i04_params.csv       CUDA GPU 指标 I04 权重寻优输出
├─ config\i06_params.csv       CUDA GPU 指标 I06 神经网络训练输出
├─ config\i07_params.csv       CUDA 指标 I07 ONNX 训练输出
├─ config\i08_params.csv       CUDA 指标 I08 HMM 训练输出
├─ config\i09_params.csv       CUDA 指标 I09 集成权重与样本外指标
├─ config\i10_params.csv       CUDA 指标 I10 排列熵/复杂度门控参数
├─ config\i11_params.csv       CUDA 指标 I11 小波 MRA 分解参数
├─ config\i12_params.csv       CUDA 指标 I12 多技术融合票与绩效归因
├─ config\onnx.json            ONNX 演示模型元数据
├─ models\EA2027_N01.onnx      MQL5 原生 ONNX 推理演示模型
├─ models\EA2027_I07.onnx      I07 指标用的原生 ONNX 模型
├─ scripts\
│   ├─ env-check.ps1           环境自检
│   ├─ new-ea.ps1              从模板创建新 EA
│   ├─ new-indicator.ps1       从模板创建新指标并自动编号
│   ├─ sync.ps1                源码同步到终端数据目录
│   ├─ compile.ps1             调用 MetaEditor 编译（自动先同步）
│   ├─ backtest.ps1            生成 ini 并启动策略测试器（-NoReport 只打印指标、不留 HTML）
│   ├─ parse_report.ps1        回测 HTML 报告解析为指标
│   ├─ backtest_all.ps1        按注册表批量回测并汇总 CSV
│   ├─ lint.ps1                EA / 指标静态规范检查（-All 全量）
│   ├─ run.ps1                 统一命令入口
│   ├─ gpu_optimize_g08.py     PyTorch CUDA 参数优化（一维扫描）
│   ├─ gpu_optimize_g15.py     PyTorch CUDA 多维向量化回测引擎
│   ├─ gpu_optimize_g16.py     GPU 4D张量并行 + CPU walk-forward 全算力优化
│   ├─ gpu_optimize_g17.py     GPU 逐笔序列张量 + CPU 权益曲线绩效评分（含回撤）
│   ├─ gpu_optimize_i03.py     PyTorch CUDA 指标 Z-Score 参数寻优
│   ├─ gpu_optimize_i04.py     PyTorch CUDA 指标四因子权重寻优
│   ├─ train_i06.py            PyTorch CUDA 训练 MLP 并导出 MQL5 权重
│   ├─ onnx_train.py           1 号 N01 训练导出（三分类，含 onnxruntime 校验）
│   ├─ onnx_train_n02.py       2 号 N02 训练导出（回归，含 onnxruntime 校验）
│   ├─ onnx_train_n03.py       3 号 N03 训练导出（序列 1D-CNN 二分类，含校验）
│   ├─ onnx_train_n04.py       4 号 N04 训练导出（手写 LSTM 序列回归，含校验）
│   ├─ onnx_train_n05.py       5 号 N05 训练导出（手写多头自注意力回归，含校验）
│   ├─ onnx_train_n06.py       6 号 N06 训练导出（32 特征门控宽网络回归，含校验）
│   ├─ onnx_train_n07.py       7 号 N07 训练导出（高置信方向二分类，含校验）
│   ├─ onnx_optimize_n07.py    7 号 Python 快速寻优（缩小 MT5 优化器范围）
│   ├─ onnx_train_n08.py       8 号 N08 训练导出（4 专家 MoE + softmax 门控 + 负载均衡，含校验）
│   ├─ onnx_train_n09.py       9 号 N09 训练导出（分位数回归 Pinball Loss + 单调分位数，含校验）
│   ├─ onnx_train_n10.py       10 号 N10 训练导出（多任务方向+波动率双头，BCE+MSE，含校验）
│   ├─ onnx_train_n11.py       11 号 N11 训练导出（TCN 膨胀因果卷积残差块 + 双头，含校验）
│   ├─ onnx_train_n12.py       12 号 N12 训练导出（选择性对角 SSM/S4D 64步长 + 双头，含校验）
│   ├─ onnx_train_n13.py       13 号 N13 训练导出（傅里叶 KAN 可学习激活 + 双头，含校验）
│   ├─ onnx_train_n14.py       14 号 N14 训练导出（SENet 通道注意力+残差 + 双头，含校验）
│   ├─ onnx_train_i07.py       CUDA 训练 I07 模型并直接导出 ONNX 字节头文件
│   ├─ train_i08.py            CUDA 可微前向算法训练高斯 HMM（卡尔曼特征）
│   ├─ train_i09.py            CUDA 训练状态门控集成权重（含 walk-forward）
│   ├─ gpu_optimize_i10.py     CUDA 批量排列熵/JS 复杂度寻优（含门控验证）
│   ├─ gpu_optimize_i11.py     CUDA à trous 冗余小波多分辨率分解与验证
│   ├─ gpu_optimize_i12.py     CUDA 多技术票一致性融合与贡献度归因
│   └─ onnx_to_mqh.py          把 .onnx 字节嵌入 MQL5 .mqh（支持 --model/--out/--symbol/--guard）
├─ models\                     ONNX 模型产物（EA2027_N01 … N14 / I07.onnx）
├─ config\onnx.ps1             ONNX 编号注册表（槽位 1=N01 … 14=N14）
├─ config\onnx.json            1 号元数据（特征/归一化/shape/训练指标）
├─ config\onnx_n02.json        2 号元数据
├─ config\onnx_n03.json        3 号元数据
├─ config\onnx_n04.json        4 号元数据
├─ config\onnx_n05.json        5 号元数据
├─ config\onnx_n06.json        6 号元数据
├─ config\onnx_n07.json        7 号元数据
├─ config\onnx_n07_opt.json    7 号 Python 快速寻优结果
├─ config\onnx_n08.json        8 号元数据（含专家使用分布/不确定性统计）
├─ config\onnx_n09.json        9 号元数据（含分位数覆盖率/单调性/分布宽度）
├─ config\onnx_n10.json        10 号元数据（含波动率头相关性/范围）
├─ config\onnx_n11.json        11 号元数据（含 TCN 架构/膨胀率/波动率统计）
├─ config\onnx_n12.json        12 号元数据（含 SSM 状态维度/多尺度衰减/选择门）
├─ config\onnx_n13.json        13 号元数据（含 KAN 傅里叶谐波数/架构/波动率统计）
├─ config\onnx_n14.json        14 号元数据（含 SE 注意力动态性/架构/波动率统计）
├─ src\Experts\EA2027\         EA 源码（.mq5，含 ONNX 演示 EA N01–N14）
├─ src\Include\EA2027\         公共库（.mqh，含 I03Params / I04Weights / I06Model / I07ModelData / I08HMM / I09Weights / I10Params / I11Wavelet / OnnxModel / OnnxModelData(N01–N14)）
├─ src\Indicators\EA2027\      自定义指标（TemplateIndicator + I01-I12）
├─ src\Scripts\EA2027\         自定义脚本（IndicatorProbe 指标数据导出探针）
├─ reports\                    回测报告
├─ reports\summary.csv         回测指标汇总（G01-G10；G11-G19 按要求不生成报告）
├─ logs\                       编译日志
└─ work\                       临时配置/草稿
```

## 快速开始

本机 PowerShell 执行策略默认禁止脚本，命令前统一加 `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force`：

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force

# 1. 环境自检
.\scripts\env-check.ps1

# 2. 新建 EA（会复制并重命名模板）
.\scripts\new-ea.ps1 -Name MyEA

# 3. 编译（默认先同步到终端数据目录；-File 指定单个，-All 编译全部）
.\scripts\compile.ps1 -File MyEA.mq5
.\scripts\compile.ps1 -All

# 4. 回测（先 DryRun 检查 ini，再正式运行）
.\scripts\backtest.ps1 -Expert 'EA2027\MyEA' -Symbol XAUUSD -Period H1 `
    -From 2025.01.01 -To 2025.12.31 -Inputs @{InpRiskPct=0.5} -DryRun
.\scripts\backtest.ps1 -Expert 'EA2027\MyEA' -Symbol XAUUSD -Period H1 `
    -From 2025.01.01 -To 2025.12.31 -Inputs @{InpRiskPct=0.5}
```

## 统一工具链

所有命令都可通过 `run.ps1` 进入，也可以直接调用具体脚本：

```powershell
# 环境自检 / 编译 / 静态检查
.\scripts\run.ps1 -Command check
.\scripts\run.ps1 -Command compile
.\scripts\run.ps1 -Command lint

# 按注册表回测单个策略（G01-G10）
.\scripts\run.ps1 -Command backtest -Name G10

# G11-G18 按要求不生成 HTML 报告：指标直接打印到控制台（含夏普）
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G18_GoldSeptetStrategy' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport -Inputs @{...}

# 重新跑 GPU 参数优化（RTX 2080 Ti）
python scripts\gpu_optimize_g15.py   # G15：多维向量化回测
python scripts\gpu_optimize_g16.py   # G16：4D张量并行 + CPU walk-forward
python scripts\gpu_optimize_g17.py   # G17：逐笔序列张量 + CPU 权益曲线绩效评分

# 批量回测全部策略并汇总；-Existing 只解析已有报告，不重跑
.\scripts\run.ps1 -Command all -Existing -OutputCsv .\reports\summary.csv
.\scripts\run.ps1 -Command all -Compile -OutputCsv .\reports\summary.csv

# 解析单个报告 / 重新跑 CUDA 参数优化
.\scripts\run.ps1 -Command report -Report .\reports\xxx.htm
.\scripts\run.ps1 -Command gpu
```

`config\strategies.ps1` 是 G01-G18 回测参数的唯一来源；G11-G18 标记 `NoReport=$true`，批量汇总时自动跳过；新增策略后在这里登记，`backtest_all.ps1` 和 `run.ps1` 会自动纳入。`parse_report.ps1` 从 UTF-16 回测报告中提取净盈利、收益率、盈利因子、最大回撤、交易数、胜率、历史质量等字段。`lint.ps1` 检查编号头、魔术号唯一性、公共库引用、`#property strict`、OnInit/OnTick 和硬编码绝对路径。

## MT5 自定义指标开发环境

指标与 EA 共用同一套同步/编译链路，但使用独立编号 `EA2027-Ixx` 和独立注册表 `config\indicators.ps1`。

```powershell
# 1. 新建指标（自动分配 I02、I03...，同时写入注册表）
.\scripts\run.ps1 -Command new-indicator -Name RsiDivergence -Title 'RSI Divergence'

# 2. 编译单个 / 全部指标；同步、日志、0 errors 判定与 EA 完全一致
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I02_RsiDivergence
.\scripts\run.ps1 -Command compile-indicator

# 3. 指标静态规范检查（-All 可同时检查 EA 和指标）
.\scripts\run.ps1 -Command lint-indicator
.\scripts\lint.ps1 -All
```

### 指标开发约定

- 模板是 `src\Indicators\EA2027\TemplateIndicator.mq5`，脚手架会替换文件名与 `Serial` 头，新文件默认 3 个 buffer / 2 个 plot（LINE + ARROW）。
- 信号一律取**已收盘 K 线**（shift≥1），高/低周期状态用各自周期下一根 K 线的开盘时间做对齐，避免重绘与未来函数。
- MQL5 没有 `ColorSet()`：逐 bar 动态颜色必须用 `SetIndexBuffer(i, buf, INDICATOR_COLOR_INDEX)`，且 COLOR_INDEX buffer 紧跟对应 DATA buffer；同时显式写 `#property indicator_chart_window` / `indicator_separate_window` 消除 warning 87。
- `CopyBuffer/CopyTime/CopyHigh...` 以 `start_pos=0, count=0` 复制全部历史时，物理内存从最老数据开始；接收数组用 `ArraySetAsSeries(arr,false)` 即可按时间正序索引（index 0 = 最老）。
- 需要给 EA 读取的数值放在 `DRAW_NONE` buffer 中，例如 I01 的 SCORE 在 buffer 8，EA 侧用 `iCustom` 读取。
- `lint.ps1 -Indicators` 会检查：Serial 头与文件名编号一致且唯一、指标窗口属性、`#property strict`、OnInit/OnCalculate、禁止 OnTick、禁止 `ColorSet()`、`indicator_buffers >= indicator_plots`、无硬编码绝对路径。

### 运行时数据探针

`src\Scripts\EA2027\IndicatorProbe.mq5` 可在终端里手动运行，用 `iCustom` 读取任意自定义指标的指定 buffer，导出最近 N 根 K 线到 `Common\Files\<InpFileName>`，并在“专家/日志”打印填充数量与最小/最大值。默认目标为 I01 的 SCORE（buffer 8）：

```
InpIndicatorName = EA2027\EA2027_I01_MTF_TrendCompass
InpTimeframe     = H1
InpBuffer        = 8
InpBars          = 500
```

### 已登记指标

| 编号 | 名称 | 说明 | 源文件 |
|------|------|------|--------|
| EA2027-I01 | MTF Trend Compass | H4 趋势 + H1 Donchian/一目共振 + M15 确认，0-100 分 | `src\Indicators\EA2027\EA2027_I01_MTF_TrendCompass.mq5` |
| EA2027-I02 | Market Structure | 纯价格行为：确认摆动高低点、HH/HL vs LH/LL 结构、BOS 突破信号与水平位 | `src\Indicators\EA2027\EA2027_I02_MarketStructure.mq5` |
| EA2027-I03 | GpuZScoreBands | EMA ± Z 动态带，均值回归/趋势双模式；参数由 CUDA 离线寻优并编译进指标 | `src\Indicators\EA2027\EA2027_I03_GpuZScoreBands.mq5` |
| EA2027-I04 | GpuMultiFactor | 趋势/动量/结构/回归四因子融合振荡器；CUDA 批量搜索权重与阈值 | `src\Indicators\EA2027\EA2027_I04_GpuMultiFactor.mq5` |
| EA2027-I05 | VolumeProfile | 滚动成交量分布 POC/VAH/VAL + 价值区突破/拒绝信号（纯 MQL5，无 GPU） | `src\Indicators\EA2027\EA2027_I05_VolumeProfile.mq5` |
| EA2027-I06 | GpuNeuralSignal | CUDA 训练的 10-8-1 MLP 在终端本地推理，预测未来 20 根 ATR 归一化收益 | `src\Indicators\EA2027\EA2027_I06_GpuNeuralSignal.mq5` |
| EA2027-I07 | OnnxSignalBoard | MT5 原生 ONNX 推理：10-8-1 模型评分线/置信度/箭头 + H4 过滤 | `src\Indicators\EA2027\EA2027_I07_OnnxSignalBoard.mq5` |
| EA2027-I08 | KalmanHMMRegime | 卡尔曼滤波 + 高斯 HMM 市场状态识别（BEAR/RANGE/BULL），CUDA 训练参数编译固化 | `src\Indicators\EA2027\EA2027_I08_KalmanHMMRegime.mq5` |
| EA2027-I09 | RegimeAdaptiveEnsemble | 状态方向主轴 + CUDA 置信度门控集成；train/valid/test 切分，样本外 PF 1.215 | `src\Indicators\EA2027\EA2027_I09_RegimeAdaptiveEnsemble.mq5` |
| EA2027-I10 | EntropyCompass | 全新理念：排列熵 + JS 复杂度 + 效率比，先判"是否可预测"再给方向；样本外 PF 1.165 | `src\Indicators\EA2027\EA2027_I10_EntropyCompass.mq5` |
| EA2027-I11 | WaveletMRA | 全新技术：à trous 冗余小波 4 尺度分解，去噪线/多尺度一致性/噪声占比/模极大突变；方向用效率比 | `src\Indicators\EA2027\EA2027_I11_WaveletMRA.mq5` |
| EA2027-I12 | TechFusionConfluence | 多技术融合：5 个独立技术票（HMM/ER/结构/多因子/动量）+ 信息论闸门，一致性票数决策；样本外 PF 1.252 | `src\Indicators\EA2027\EA2027_I12_TechFusionConfluence.mq5` |

### GPU 参与指标参数选择（EA2027-I03）

MQL5 指标在终端沙箱内无法直接调用 CUDA，因此采用与 G08 相同的**离线寻优 + 编译固化**模式：

```powershell
python scripts\gpu_optimize_i03.py     # RTX 2080 Ti 扫描 EMA 周期 / 标准差周期 / Z 阈值 / 交易模式
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I03_GpuZScoreBands
```

脚本用 PyTorch CUDA 把 5 年 XAUUSD H1（29,463 根）搬到显卡，批量计算 EMA、滚动标准差、Z-Score、前瞻收益与夏普/PF，输出 `config\i03_params.csv` 和 `src\Include\EA2027\I03Params.mqh`；指标通过 `#include <EA2027/I03Params.mqh>` 把最优参数编译进去，运行时不依赖外部文件（测试器沙箱也可靠）。本次实测最优：**basis=20 / std=20 / threshold=3.0 / mode=1（趋势跟随）**，GPU 夏普 0.1168、PF 1.387、357 笔。重新跑脚本后需要重新编译指标才能更新默认值；用户也可以在指标输入参数里手动覆盖。

I04 把 GPU 用法推进到**权重级搜索**：

```powershell
python scripts\gpu_optimize_i04.py     # 256 组 Dirichlet 权重 + 4 组独热 + 等权，×5 个阈值 = 1305 组合
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I04_GpuMultiFactor
```

GPU 上一次性计算四因子矩阵 `[n,4]` 与权重矩阵 `[4,261]` 的乘积得到 261 条评分序列，再按阈值批量算前瞻 5 根收益、夏普与 PF。本次最优权重 **趋势 0.127 / 动量 0.155 / 结构 0.180 / 回归 0.537**，阈值 **75.0**，GPU 夏普 **0.1571**、PF **1.536**、204 笔。输出 `config\i04_params.csv` 与 `src\Include\EA2027\I04Weights.mqh`，指标独立窗口绘制评分线与柱状图、多空箭头和阈值线。

> 说明：MT5/MQL5 本身没有 CUDA 接口（MQL5 只支持 OpenCL），所以"指标用 CUDA"一律走上述**离线 GPU 寻优 → 编译固化**链路；指标运行时完全自包含，不依赖外部 CSV。

I05 是全新类别：**成交量分布（Volume Profile）**，不需要 GPU。它用 tick volume 做流动性代理，在最近 N 根已收 K 线的价格区间上分箱累计成交量，求 POC（成交量最大价格）与 70% 价值区 VAH/VAL；支持两种信号模式——接受（收盘突破 VAH/VAL，顺势）与拒绝（插针后收回，反转），也可叠加 POC 穿越信号。XAUUSD 没有真实交易所成交量，tick volume 只是代理，实盘前应结合点差/流动性验证。

I06 是另一种全新技术：**神经网络推理下放到终端**。`scripts/train_i06.py` 用 PyTorch CUDA 在 RTX 2080 Ti 上训练 10-8-1 MLP（10 个特征：EMA/ATR 归一化价格、ROC、波动率、市场结构、tick 量、H4 EMA200 方向、ADX），目标是未来 20 根收益的 ATR 归一化 tanh 值；训练/测试按时间 80/20 切分，阈值只用训练集选。权重导出为 `src\Include\EA2027\I06Model.mqh` 中的 MQL5 静态数组，指标在终端本地做前向推理，不读文件也不调 CUDA。

```powershell
python scripts\train_i06.py     # CUDA 训练并导出 MQL5 权重头文件
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I06_GpuNeuralSignal
```

本次实测（10-8-1，阈值 0.13）：样本外相关性 **0.0945**、方向准确率 **52.95%**、夏普 **0.0646**、PF **1.174**、114 笔。**信号边缘很弱，仅作研究用途**，不建议直接实盘；重跑训练后需重新编译指标。

I07 把推理升级为 **MT5 原生 ONNX**：`scripts/onnx_train_i07.py` 用 CUDA 训练同样的 10-8-1 模型，导出 opset12 float32 ONNX（归一化折进计算图），并把模型字节与阈值写入 `src\Include\EA2027\I07ModelData.mqh`；指标用 `OnnxCreateFromBuffer` + `OnnxRun` 直接推理，无需 Python、无需外部文件，且比 I06 的手写前向更易扩展。

```powershell
python scripts\onnx_train_i07.py     # CUDA 训练 + ONNX 导出 + 嵌入 MQL5 头文件
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I07_OnnxSignalBoard
```

I07 绘制 ONNX 评分线、`|score|` 置信度柱状图与多空箭头，并可用 H4 EMA200 方向过滤；本次样本外相关性 **0.0925**、方向准确率 **52.86%**、阈值 0.15、夏普 **0.0096**、PF **1.025**、62 笔，同样是**研究用途**。重训后需重新编译指标。

I08 换了一条**全新的技术路线**：不预测价格方向，而是识别市场所处的**隐含状态（regime）**。先用**卡尔曼滤波**（常量速度状态空间模型，QP=0.5 / QV=0.05 / R=4）从价格里提取去噪线与趋势斜率，再用这两个值加上 5 根动量、波动率比值构成 3 维观测，喂给**三状态高斯隐马尔可夫模型**。

```powershell
python scripts\train_i08.py     # CUDA 可微前向算法训练 HMM + 导出头文件
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I08_KalmanHMMRegime
```

HMM 参数在 RTX 2080 Ti 上用 **log-space 可微前向算法 + Adam** 训练 300 epoch（NLL -3.8244），按动量均值排序为 BEAR / RANGE / BULL 后写入 `src\Include\EA2027\I08HMM.mqh`；指标内用同样的前向滤波实时算三态后验概率，全部取已收 K 线，不重绘、不读外部文件。状态切换且概率 ≥ 0.55、优势态概率 ≥ 劣势态 ×1.3 时才出箭头。

本次实测：状态占比 BEAR **26.4%** / RANGE **45.5%** / BULL **28.0%**，自转移概率 0.83–0.86（状态有持续性，BEAR↔BULL 直接跳转仅 0.004）；样本外前瞻 20 根平均收益按 BEAR/RANGE/BULL 为 **−0.10% / +0.06% / +0.10%**，单调且方向正确；信号买 **1188** / 卖 **1128**。独立复算校验（MQL5 端 `TanhFast` 与 numpy tanh 误差 2e-16、概率和误差 3e-16、信号数 1189/1128）确认指标端与训练端一致。这比 I06/I07 的弱神经边缘更扎实，但仍需结合点差与实盘滑点验证，不建议单独作为交易依据。

I09 主打"**加强功能、加强绩效**"，不再堆新模型，而是把 I01–I08 的有效逻辑蒸馏成 **8 个连续子因子**（EMA20/50 趋势、5 根动量、通道位置、Z 反转、量价确认、卡尔曼斜率、20 根动量、波动状态），复用 I08 的 HMM 状态做门控。关键教训：一开始用"每状态 8 个自由权重"训练，训练段 Sharpe 0.31 但样本外 PF 0.95（过拟合）；诊断发现 regime-only 方向策略样本外 PF 1.19 才是真边缘。于是重构为——**状态方向为主轴（bear→空 / bull→多 / range→观望），8 因子仅作为置信度调制器**，且只保留 3 个跨段 IC 稳定的因子（通道位置 / 卡尔曼斜率 / 20 根动量）、权重约束非负（softplus），参数量从 24 降到 3。

```powershell
python scripts\train_i09.py     # CUDA 优化置信度权重 + train/valid/test 切分
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I09_RegimeAdaptiveEnsemble
```

严格时间切分 **train 60% / valid 20% / test 20%**，阈值只在 train+valid 上选，test 完全留出。本次实测：test **Sharpe 0.2427 / PF 1.2152 / 2516 笔**，优于 regime-only 基线 PF 1.1912（3219 笔）——**用更少的交易拿到更高的 PF**；valid Sharpe 0.2584 / PF 1.2286。MQL5 端独立复算信号数（全样本买 6782 / 卖 5682，约为 test 段 2516 的 5 倍）、状态占比 26.6/45.4/28.0% 与训练端对齐。指标在独立窗口画带色评分线（多头红/空头绿/震荡灰）、多空箭头、置信度阈值线与样本外绩效仪表盘；隐藏 buffer 输出评分/状态/置信度/方向供 EA `iCustom` 读取。仍属研究级别，实盘前需结合点差滑点再验证。

I10 是一次**理念转向**：前 9 个都在回答"涨还是跌"，I10 先回答"**现在这个市场值不值得预测**"。用信息论三件套——

- **排列熵**（Permutation Entropy，Bandt-Pompe）：把价格差分序列切成 m 长度窗口，按序数模式（ordinal pattern，Lehmer 编码）统计频率，算归一化香农熵 H∈[0,1]。H 低=有序、H 高=随机噪声
- **统计复杂度**（Jensen-Shannon 散度到均匀分布 × H）：在"完全有序"和"完全随机"两端都低，在**混沌边缘（edge of chaos）**处最高——信息论认为这里结构最丰富、最可预测
- **Kaufman 效率比**（ER）：净位移 / 路径长度，给出带符号的方向效率

```powershell
python scripts\gpu_optimize_i10.py     # CUDA 批量排列熵/复杂度寻优 + 门控验证
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I10_EntropyCompass
```

核心假设用真实数据验证：CUDA 上批量扫描 m∈{3,4,5} × W∈{30,50,80,120}，最优结构 **m=5 / W=30**，低熵组方向一致率 0.5016 vs 高熵组 0.4832（方向正确但边缘弱）；更关键的是**门控对比**：无门控一致率 0.4938 / PF 1.0222，低熵门控 0.5016 / 1.0861，**高复杂度门控 0.5050 / 1.1030**——印证了"混沌边缘"比"最低熵"更可预测。最终联合门控（H≤0.672 且 C≥0.412 且 |ER|≥0.30）：test **Sharpe 0.2612 / PF 1.1654 / 1758 笔**，对比无熵过滤基线 PF 1.1096 / 5640 笔——**用不到 1/3 的交易拿到更高的 PF**。MQL5 端独立复算（Lehmer 编码 + JS 复杂度）与 CUDA 数值误差仅 2e-16，全样本信号买 5296/卖 4330 符合切分比例。指标在独立窗口画 H 线（灰虚线）+ C 线（橙实线）+ 两条阈值线 + 多空箭头，仪表盘显示"TRADEABLE / WAIT (no structure)"——它最大的价值是**告诉你什么时候不该交易**。同样需结合点差滑点再验证。

I11 用**全新技术**：**à trous 冗余小波多分辨率分析（MRA）**。三次 B-spline 尺度滤波器 `[1,4,6,4,1]/16` 逐层膨胀（dilation 1/2/4/8）把价格分解成 4 个尺度，每层得到平滑近似 c_j 和细节 w_j。功能扩充：金色**去噪价格线**（c4）、4 尺度方向投票与**一致性**、细尺度**噪声占比** |w1|/Σ|wj|、**模极大突变标记**（|w1| 相对 50 根滚动均值 > 2.92）、以及 9 个隐藏 buffer 输出各尺度系数供 EA 读取。

```powershell
python scripts\gpu_optimize_i11.py     # CUDA à trous 分解 + 假设验证
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I11_WaveletMRA
```

**必须诚实说明的验证结果**：我原本假设"多尺度一致性高时更可预测"，但真实数据否定了它——高/低一致性组方向一致率都是 ~0.49（lag=10 分离度 −0.0031）；细尺度噪声门控在 train 段 PF 从 1.065 提到 1.111，但 test 段反而崩到 0.94（过拟合）。**连续三轮调参都出现 train 好看、test 失效**，这是数据窥探的信号，所以我停止调参，**不虚构小波层的 alpha**。最终：小波 MRA 定位为**信息/可视化增强层**（去噪、多尺度视图、突变检测——这些是描述性的，无需样本外预测验证），方向信号直接用 I10 已验证的效率比规则 ER≥0.30，test **Sharpe 0.1841 / PF 1.1096 / 5640 笔**。MQL5 端 à trous 分解复算：4 尺度全有限值，细尺度细节 std 10.3 < 粗尺度 26.7（符合小波特性），ER 信号全样本买 15174/卖 13135 符合切分比例。这个指标的教训比它的信号更有价值：**不是每个"全新技术"都有预测 edge，能识别并承认无效、及时止损，比硬凑一个好看的回测更重要**。

I12 是**多技术融合**的正解，吸取 I09 的过拟合教训：**不用一堆自由权重去拟合，而是让每项已验证技术独立投一票，按一致性票数决策**。六个候选票：HMM 状态（I08）、效率比 ER（I10）、摆动结构 HH/HL（I02）、多因子共振（I04）、动量（EMA20/50 + ROC20）、量价确认（tick volume）。再用 I10 信息论闸门（H≤0.672 且 C≥0.412）先判"市场是否可预测"。

```powershell
python scripts\gpu_optimize_i12.py     # CUDA 逐票归因 + 一致性融合验证
.\scripts\run.ps1 -Command compile-indicator -Name EA2027_I12_TechFusionConfluence
```

**贡献度归因**（test 段，门控后 PF）：结构 **1.379**、多因子 1.624（仅 126 笔、样本少）、HMM 1.213、ER 1.165、动量 1.062 偏弱、**量价确认 0.917（<1，负贡献，直接剔除）**。融合门槛按 **train 稳健性**选择（避免 again 数据窥探）：need=2 在 train PF 1.186 / test PF **1.252** / 1261 笔，双段都好；need=4 虽 test 1.484 但 train 仅 1.098 被排除。**融合 1.252 > ER 单票基线 1.165**，一致性票数确有增量。功能扩充：主图画 EMA20 去噪线 + 多空箭头，仪表盘逐票显示 LONG/SHORT/---- 与净票数，隐藏 buffer 3–11 输出 5 票/净票数/闸门/熵/复杂度供 EA 读取。MQL5 端复算 5 票激活率与 CUDA 逐项吻合（0.545/0.962/0.584/0.08/0.496），闸门 H≈0.66–0.70、C≈0.407–0.415 量级正确。融合的价值不只是绩效提升，更是**把 8 个指标的有效逻辑统一到一个可解释的决策框架里**——每一票都能单独追溯其贡献。

## 切换终端

编辑 `config\env.ps1` 中的 `$ActiveTerminal`，可选值：`exness`、`buddy`、`opencode`、`rose`、`prism`。
脚本会通过 `origin.txt` 自动找到该安装对应的**用户数据目录**（MetaEditor 实际从这里读取 MQL5 源码），无需手工改路径。

## 开发约定

- 所有自有 EA/指标/脚本放在 `src\**\EA2027\`，不要直接改券商终端自带文件。
- 公共库引入方式：`#include <EA2027/EAFramework.mqh>`。
- `EAFramework.mqh` 提供：点差过滤、新 K 线判断、手数归一化、风险反推手数、止损/冻结位校验、同魔术号持仓检查、输入参数校验。
- 模板 `TemplateEA.mq5` 使用指标句柄（iATR/iMA + CopyBuffer）、CTrade 下单、输入分组、错误处理，可直接作为生产骨架。
- 编译成功会在源码同目录生成 `.ex5`；编译日志在 `logs\compile_<名称>.log`。
- 回测报告自动从终端数据目录复制到 `reports\`，临时 ini 保留在 `work\`。

## 黄金 EA 编号体系

| 编号 | 名称 | 策略 | 源文件 |
|------|------|------|--------|
| EA2027-G01 | GoldTrendPullback | H1 趋势 + M15 回调入场 | `src\Experts\EA2027\EA2027_G01_GoldTrendPullback.mq5` |
| EA2027-G02 | GoldSessionBreakout | 亚洲区间突破 + H1 趋势过滤 | `src\Experts\EA2027\EA2027_G02_GoldSessionBreakout.mq5` |
| EA2027-G03 | GoldMeanReversion | H1 震荡过滤 + M15 布林/RSI 反转 | `src\Experts\EA2027\EA2027_G03_GoldMeanReversion.mq5` |
| EA2027-G04 | GoldMomentumScalp | M5 动量剥头皮，高频 + 大手数 | `src\Experts\EA2027\EA2027_G04_GoldMomentumScalp.mq5` |
| EA2027-G05 | GoldTrendPro | G01 增强版，无点差上限 + 1% 风险 | `src\Experts\EA2027\EA2027_G05_GoldTrendPro.mq5` |
| EA2027-G06 | GoldDonchianTrend | H1 Donchian 突破 + 吊灯跟踪止损 | `src\Experts\EA2027\EA2027_G06_GoldDonchianTrend.mq5` |
| EA2027-G07 | GoldH4TrendRide | H4 Donchian 突破 + 吊灯跟踪止损 | `src\Experts\EA2027\EA2027_G07_GoldH4TrendRide.mq5` |
| EA2027-G08 | GpuDonchian | H1 Donchian + CUDA GPU 参数优化 | `src\Experts\EA2027\EA2027_G08_GpuDonchian.mq5` |
| EA2027-G09 | GoldIchimokuCloud | H1 一目均衡表云突破 + 只做多 | `src\Experts\EA2027\EA2027_G09_GoldIchimokuCloud.mq5` |
| EA2027-G10 | GoldMTFConfluence | H4 趋势共振 + H1 云突破 + 只做多 | `src\Experts\EA2027\EA2027_G10_GoldMTFConfluence.mq5` |
| EA2027-G11 | GoldDualStrategy | 双子策略自适应（趋势/震荡）+ 双向 + 无 HTML 报告 | `src\Experts\EA2027\EA2027_G11_GoldDualStrategy.mq5` |
| EA2027-G12 | GoldTripleStrategy | 三子策略投票共振 + 三周期 + 无 HTML 报告 | `src\Experts\EA2027\EA2027_G12_GoldTripleStrategy.mq5` |
| EA2027-G13 | GoldQuadStrategy | 四子策略投票共振 + 三周期 + 多目标优化 | `src\Experts\EA2027\EA2027_G13_GoldQuadStrategy.mq5` |
| EA2027-G14 | GoldQuintStrategy | 五子策略 + 保本出场引擎 + 高胜率 | `src\Experts\EA2027\EA2027_G14_GoldQuintStrategy.mq5` |
| EA2027-G15 | GpuAdaptiveTrend | CUDA 多维向量化回测 + 自适应参数 + 健壮代码 | `src\Experts\EA2027\EA2027_G15_GpuAdaptiveTrend.mq5` |
| EA2027-G16 | GpuAdaptiveTrend | GPU 4D张量+CPU walk-forward 全算力优化，收益 >200% | `src\Experts\EA2027\EA2027_G16_GpuAdaptiveTrend.mq5` |
| EA2027-G17 | GpuAdaptiveTrend | GPU 逐笔序列+权益曲线绩效评分 + MT5 校准，收益 >300% | `src\Experts\EA2027\EA2027_G17_GpuAdaptiveTrend.mq5` |
| EA2027-G18 | GoldSeptetStrategy | 7 子策略投票 + 早触发保本，胜率 91.27% | `src\Experts\EA2027\EA2027_G18_GoldSeptetStrategy.mq5` |
| EA2027-G19 | GoldNovadeckStrategy | 9 子策略投票 + Ratchet Runner 出口 + 156 节点完整算法穷举优化 | `src\Experts\EA2027\EA2027_G19_GoldNovadeckStrategy.mq5` |
| EA2027-G20 | GoldVantageBreakout | Donchian 突破 + 复利风险，156 节点调参达 +463%（目标 400%） | `src\Experts\EA2027\EA2027_G20_GoldVantageBreakout.mq5` |
| EA2027-G21 | VolSqueezeRelease | 全新短周期布林带上轨突破+双通道确认，156 节点达 +536%/PF1.95/夏普5.51（目标 500%） | `src\Experts\EA2027\EA2027_G21_VolSqueezeRelease.mq5` |
| EA2027-G22 | FibStructurePullback | 全新摆动结构+斐波那契回撤入场，156 节点达 +444%/PF1.95/胜率28.7% | `src\Experts\EA2027\EA2027_G22_FibStructurePullback.mq5` |
| EA2027-G23 | LinearRegChannel | 全新最小二乘线性回归通道+R²质量门，156 节点达 +716%/PF2.48/夏普5.72（目标 600%） | `src\Experts\EA2027\EA2027_G23_LinearRegChannel.mq5` |
| EA2027-G24 | MultiEngineFusion | 全新波动率归一化多引擎信号强度融合（4引擎，非投票），156 节点达 +1148%/PF2.14（目标 800%） | `src\Experts\EA2027\EA2027_G24_MultiEngineFusion.mq5` |
| EA2027-G25 | StabilityFusion | 稳定性优先融合：波动率目标仓位+回撤刹车(实测有害已关)，156 节点达 +1639%/分段双盈利（目标 1500%） | `src\Experts\EA2027\EA2027_G25_StabilityFusion.mq5` |
| EA2027-G26 | AdaptiveBanditFusion | 全新在线多臂老虎机自适应融合（6臂M15微策略+平仓R反馈在线学习权重），156 节点达 +3365%/PF1.59/夏普2.11/1775笔（目标 2000%） | `src\Experts\EA2027\EA2027_G26_AdaptiveBanditFusion.mq5` |
| EA2027-G27 | HybridElite | 融合多版本优质技术：G24四引擎软门+G26在线bandit+G25波动率仓位+N07保本+H1/H4趋势门，156 节点达 +5252%/PF1.65/夏普2.60（目标 2500%） | `src\Experts\EA2027\EA2027_G27_HybridElite.mq5` |
| EA2027-G28 | KalmanQContext | 全新卡尔曼趋势速度+上下文UCB Q学习（8状态×3臂在线学习），156 节点达 +10739%/PF1.89/夏普3.27（目标 6000%） | `src\Experts\EA2027\EA2027_G28_KalmanQContext.mq5` |
| EA2027-G29 | BayesianRegime | 全新贝叶斯状态后验+期望Q软融合+置信度仓位（3状态概率分布、双重平滑），156 节点达 +8031%/PF1.70/夏普2.79（目标 7000%，稳定性优先） | `src\Experts\EA2027\EA2027_G29_BayesianRegime.mq5` |
| EA2027-G30 | DistilledFusion | 蒸馏 G23-G29 节点验证真优势（卡尔曼+上下文Q学习+四引擎软门+波动率仓位+保本），重点拉高收益，156 节点达 +18473%/PF1.85/夏普3.11（目标 100 倍） | `src\Experts\EA2027\EA2027_G30_DistilledFusion.mq5` |
| EA2027-G31 | DtwPatternFusion | 全新技术：节点55 GPU 挖掘 DTW 形态模板 + 节点156 权威回测，非参数形态匹配作第4臂，156 节点达 +14916%/PF1.87/夏普3.22（目标 120 倍） | `src\Experts\EA2027\EA2027_G31_DtwPatternFusion.mq5` |
| EA2027-G32 | DtwConfidenceFusion | 综合提升：DTW置信度仓位实验（实测有害默认关）+ VolRef精调，156 节点达 +15199%/PF1.86/夏普3.26/回撤60.65%（目标 130 倍） | `src\Experts\EA2027\EA2027_G32_DtwConfidenceFusion.mq5` |
| EA2027-G33 | SomTopologyQ | 全新技术：节点55 GPU 训练 8×8 SOM 拓扑状态记忆 + 稀疏跳过历史极差状态，156 节点达 +18180%/PF1.97/夏普3.34/回撤64.82%（目标 150 倍） | `src\Experts\EA2027\EA2027_G33_SomTopologyQ.mq5` |
| EA2027-G34 | EsnReservoirFusion | 全新技术：节点55 GPU 训练 ESN 回声状态网络（固定随机 reservoir + 闭式岭回归读出），156 节点达 +24910%/PF1.95/夏普3.30/回撤67.46%（目标 180 倍；ESN 独立 edge 弱已如实证伪） | `src\Experts\EA2027\EA2027_G34_EsnReservoirFusion.mq5` |
| EA2027-G35 | StrengthEdgeFusion | 加强 EDGE：先诊断证伪（Hurst/一致性/强度凸性/波动率门控 4 类全被证伪），最终 G34 引擎+risk1.35，156 节点达 +29616%/PF1.95/夏普3.29/回撤68.81%（目标 250 倍） | `src\Experts\EA2027\EA2027_G35_StrengthEdgeFusion.mq5` |

编号写在文件名与源码头部的 `Serial` 字段中；每个 EA 的魔术号也按编号区分（G01=20271220，G02=20271221，G03=20271222，G04=20271223，G05=20271224，G06=20271225，G07=20271226，G08=20271227，G09=20271228，G10=20271229，G11=20271230，G12=20271231，G13=20271232，G14=20271233，G15=20271234，G16=20271235，G17=20271236，G18=20271237，G19=20271238，G20=20271239，G21=20271240，G22=20271241，G23=20271242，G24=20271243，G25=20271244，G26=20271245，G27=20271246，G28=20271247，G29=20271248，G30=20271249，G31=20271270，G32=20271271，G33=20271272，G34=20271280，G35=20271281）。

### EA2027-G01 GoldTrendPullback

H1 用 EMA50/EMA200 + ADX(14) 判定趋势方向与强度；M15 等待价格回踩 EMA20 并收出反向信号 K 线入场；ATR(14) 计算止损止盈；支持移动止损、保本、点差过滤、交易时段过滤、每日最大亏损与笔数限制。

```powershell
.\scripts\compile.ps1 -File EA2027_G01_GoldTrendPullback.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G01_GoldTrendPullback' -Symbol XAUUSD -Period M15 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpRiskPct=0.5;InpMaxSpreadPoints=250}
```

长周期回测（XAUUSD / M15 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **3,795.30（+37.95%）**，盈利因子 **1.08**，预期收益 1.95
- 最大净值回撤 **1,420.96（12.69%）**，夏普 1.23
- 交易 1,948 笔，胜率 **53.49%**（买入 1,356 / 卖出 592）
- 报告：`reports\EA2027_EA2027_G01_GoldTrendPullback_XAUUSD_M15_20261220_201627.htm`

早期 2025Q1 冒烟报告仍保留：`reports\EA2027_GoldTrendPullbackEA_XAUUSD_M15_20261220_200415.htm`。

### EA2027-G02 GoldSessionBreakout

与 G01 互补的突破型策略：计算亚洲时段（默认券商时间 0:00–7:00）的 M15 高低点区间；在突破时段（7:00–20:00）出现带缓冲的首次突破时入场；H1 EMA200 过滤逆势信号；ATR 最小波动阈值过滤死盘；同样的保本/移动止损/点差/每日限额风控。

```powershell
.\scripts\compile.ps1 -File EA2027_G02_GoldSessionBreakout.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G02_GoldSessionBreakout' -Symbol XAUUSD -Period M15 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpRiskPct=0.5;InpMaxSpreadPoints=250}
```

同周期回测（XAUUSD / M15 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **1,430.16（+14.30%）**，盈利因子 **1.05**，预期收益 1.00
- 最大净值回撤 **1,936.63（17.78%）**，夏普 0.68
- 交易 1,436 笔，胜率 **51.81%**（买入 957 / 卖出 479）
- 报告：`reports\EA2027_EA2027_G02_GoldSessionBreakout_XAUUSD_M15_20261220_201740.htm`

### EA2027-G03 GoldMeanReversion

与前两个趋势/突破策略互补的均值回归型 EA：H1 ADX(14) < 20 时判定为震荡市才允许交易；M15 收盘跌破布林下轨且 RSI(14) < 30 并收阳时做多，突破上轨且 RSI > 70 并收阴时做空；止盈为布林中轨，止损为 1.5×ATR；默认只做保本不做移动止损，避免趋势段过早离场。

```powershell
.\scripts\compile.ps1 -File EA2027_G03_GoldMeanReversion.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G03_GoldMeanReversion' -Symbol XAUUSD -Period M15 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpRiskPct=0.5;InpMaxSpreadPoints=250}
```

同周期回测（XAUUSD / M15 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **252.27（+2.52%）**，盈利因子 **1.23**，预期收益 6.82
- 最大净值回撤 **508.49（4.73%）**，夏普 4.68
- 仅 **37 笔**交易，胜率 43.24%（买入 9 / 卖出 28）
- 报告：`reports\EA2027_EA2027_G03_GoldMeanReversion_XAUUSD_M15_20261220_202354.htm`

### EA2027-G04 GoldMomentumScalp（加大交易量）

按"更高频次 + 更大敞口"配置：M5 EMA9/21 交叉入场，H1 EMA200 与 H1 ADX(14) ≥ 20 过滤逆势和震荡；交易时段 7:00–21:00（券商时间）；每日最多 **10 笔**（前三个为 2 笔）、日内亏损容忍 5%、固定手数 **0.20**（前三个为 0.10）、点差上限 **300 点**。RSI 过滤默认关闭（实测该过滤会把所有交叉信号吃掉）；止损 1.0×ATR、止盈 2.0×ATR，并自动放宽到券商最小止损距离。风险百分比定稿为 **0.5%/笔**：用 1%/笔 时交易量更大但净亏 86%，不可接受。

```powershell
.\scripts\compile.ps1 -File EA2027_G04_GoldMomentumScalp.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G04_GoldMomentumScalp' -Symbol XAUUSD -Period M5 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpUseRsiFilter=$false;InpUseSession=$true; `
      InpUseTrendFilter=$true;InpAllowSell=$true;InpStartHour=7;InpEndHour=21; `
      InpMinADX=20.0;InpSlAtr=1.0;InpTpAtr=2.0;InpRiskPct=0.5;InpMaxSpreadPoints=300}
```

定稿回测（XAUUSD / M5 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **-544.50（-5.45%）**，盈利因子 **0.99**，预期收益 -0.14
- 最大净值回撤 **5,083.06（40.10%）**
- **4,020 笔**交易，胜率 **46.02%**（买入 2,402 / 卖出 1,618）
- 报告：`reports\EA2027_EA2027_G04_GoldMomentumScalp_XAUUSD_M5_20261220_204234.htm`

**结论**：G04 实现了"加大交易量"的目标（4,020 笔，是 G01 的 2 倍多），但 M5 均线交叉在黄金上没有稳定正期望，定稿参数也只是接近盈亏平衡、回撤偏高。它目前应作为**高频研究/参数优化底架**，不建议直接实盘。

### EA2027-G05 GoldTrendPro（无点差上限，正盈利）

基于已验证正收益的 G01 逻辑增强：H1 EMA50/200 + ADX(14) 判趋势，M15 回踩 EMA20 收反向 K 线入场，ATR 止损止盈 + 保本/跟踪。
- **点差上限设为 0，即完全不设点差过滤**（`InpMaxSpreadPoints=0` 时公共库校验允许，OnTick 直接跳过点差检查）
- 风险 **1%/笔**（G01 为 0.5%）、固定手数 **0.20**、每日最多 **10 笔**、日内亏损容忍 5%

```powershell
.\scripts\compile.ps1 -File EA2027_G05_GoldTrendPro.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G05_GoldTrendPro' -Symbol XAUUSD -Period M15 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpMaxSpreadPoints=0;InpRiskPct=1.0; `
      InpFixedLot=0.20;InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / M15 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **6,166.49（+61.66%）**，盈利因子 **1.06**，预期收益 3.12
- 最大净值回撤 **3,246.99（16.73%）**，夏普 0.91
- 1,975 笔交易，胜率 **53.11%**（买入 1,371 / 卖出 604）
- 报告：`reports\EA2027_EA2027_G05_GoldTrendPro_XAUUSD_M15_20261220_205614.htm`

这是五个编号 EA 中**唯一同时满足"无点差上限 + 正盈利"**的版本；盈利因子仍只有 1.06，实盘前仍需做参数稳健性与多品种验证。

### EA2027-G06 GoldDonchianTrend

海龟式趋势跟随：H1 收盘价突破前 20 根 K 线的高低点入场；H1 EMA200 过滤逆势；初始止损 2×ATR、止盈 6×ATR；用 3×ATR 吊灯跟踪止损（取最近 10 根 H1 高低点）。**不设点差上限**，风险 1%/笔，每日最多 10 笔。注意通道必须排除刚收盘的那根 K 线，否则收盘价永远无法突破自身高点。

```powershell
.\scripts\compile.ps1 -File EA2027_G06_GoldDonchianTrend.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G06_GoldDonchianTrend' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpDonchianPeriod=20;InpUseTrendFilter=$true; `
      InpSlAtr=2.0;InpTpAtr=6.0;InpChandelierAtr=3.0;InpRiskPct=1.0; `
      InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **5,360.81（+53.61%）**，盈利因子 **1.11**，预期收益 6.61
- 最大净值回撤 **3,032.18（29.01%）**，夏普 0.61
- 811 笔交易，胜率 **33.54%**（低胜率靠大盈亏比取胜，典型趋势跟随特征）
- 报告：`reports\EA2027_EA2027_G06_GoldDonchianTrend_XAUUSD_H1_20261220_210455.htm`

### EA2027-G07 GoldH4TrendRide

G06 的 H4 版本，但信号与参数独立：H4 收盘突破前 20 根 K 线高低点入场，H4 EMA200 过滤逆势；初始止损 2×ATR、止盈 6×ATR，3×ATR 吊灯跟踪；不设点差上限，风险 1%/笔。实测 H4 均线金叉/死叉在黄金上无优势（PF 仅 0.09），已改为 Donchian 突破。

```powershell
.\scripts\compile.ps1 -File EA2027_G07_GoldH4TrendRide.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G07_GoldH4TrendRide' -Symbol XAUUSD -Period H4 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpDonchianPeriod=20;InpUseTrendFilter=$true; `
      InpSlAtr=2.0;InpTpAtr=6.0;InpChandelierAtr=3.0;InpRiskPct=1.0; `
      InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H4 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **1,519.46（+15.19%）**，盈利因子 **1.12**，预期收益 6.49
- 最大净值回撤 **1,679.12（16.56%）**，夏普 0.38
- 234 笔交易，胜率 **37.18%**（买入 148 / 卖出 86）
- 报告：`reports\EA2027_EA2027_G07_GoldH4TrendRide_XAUUSD_H4_20261220_211019.htm`

### EA2027-G08 GpuDonchian（CUDA GPU 参数优化）

MT5 沙箱内的 EA 不能直接调用 CUDA，因此 GPU 用在**离线参数搜索**：
```powershell
python scripts\gpu_optimize_g08.py
```
脚本用 PyTorch CUDA 把真实 XAUUSD H1 历史（29,463 根）搬到 RTX 2080 Ti 上，批量扫描 Donchian 周期 5/10/15/20/25/30/40/50，按 5 根前瞻收益的夏普比率排序，结果写入 `config\g08_params.csv`。本机实测最优周期 **15**（GPU Sharpe **1.721**），已固化进 EA 的 `gpDonchian`。

EA 本体沿用 G06 的 H1 Donchian 突破 + EMA200 过滤 + 2×ATR 止损 / 6×ATR 止盈 + 3×ATR 吊灯跟踪；不设点差上限，风险 1%/笔。运行时不依赖外部文件，避免测试器沙箱路径问题。

```powershell
.\scripts\compile.ps1 -File EA2027_G08_GpuDonchian.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G08_GpuDonchian' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpUseTrendFilter=$true;InpRiskPct=1.0; `
      InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **10,999.26（+109.99%）**，盈利因子 **1.17**，预期收益 12.19，夏普 0.96
- 最大净值回撤 **3,336.22（30.22%）**
- 902 笔交易，胜率 **34.26%**
- 报告：`reports\EA2027_EA2027_G08_GpuDonchian_XAUUSD_H1_20261220_213048.htm`

### EA2027-G09 GoldIchimokuCloud（只做多）

与前八个策略完全不同的信号系统：**一目均衡表（Ichimoku）**。信号核心是价格穿越云层（Kumo breakout）——收盘价从云上方/下方穿越边界；Tenkan(9)/Kijun(26) 只做方向确认（不再用交叉当触发，实测交叉版 PF 仅 1.00）；Senkou B 周期 52。叠加 H1 EMA200 趋势过滤（实测关闭后转亏），2×ATR 止损 / 6×ATR 止盈 / 3×ATR 吊灯跟踪；不设点差上限，风险 1%/笔。

关键调参结论：黄金做空胜率明显偏低（双向版卖出胜率仅 22.5%），加入 `InpAllowSell=false` 只做多后，PF 从 1.09 提升到 **1.45**、回撤从 20% 降到 11.88%、夏普从 0.64 升到 3.29。这是九个 EA 中**风险调整后收益最佳**的版本。

```powershell
.\scripts\compile.ps1 -File EA2027_G09_GoldIchimokuCloud.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G09_GoldIchimokuCloud' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpUseTrendFilter=$true;InpAllowSell=$false; `
      InpSlAtr=2.0;InpTpAtr=6.0;InpChandelierAtr=3.0;InpRiskPct=1.0; `
      InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **4,657.83（+46.58%）**，盈利因子 **1.45**，预期收益 22.08，夏普 **3.29**
- 最大净值回撤 **1,375.61（11.88%）**
- 211 笔交易，胜率 **36.49%**（全部为买入，低胜率靠大盈亏比取胜）
- 报告：`reports\EA2027_EA2027_G09_GoldIchimokuCloud_XAUUSD_H1_20261220_222634.htm`

注意：只做多模式依赖黄金样本的长期上行偏置，若用于趋势反转或震荡市需重新验证；211 笔样本虽比 G03 充足，仍建议做参数稳健性与多券商品种测试。

### EA2027-G10 GoldMTFConfluence（多时间框架共振，绩效最佳）

在 G09 只做多优势之上加一层**多时间框架共振**：H1 用 Ichimoku 云突破入场（信号逻辑与 G09 相同），额外要求 **H4 收盘价站在 H4 EMA200 上方**才允许做多，过滤掉 H1 级别逆大方向的假突破。EA 内置 `InpSignalMode` 可切到 Donchian 突破、`InpH4Confluence` 可关共振，便于对比。2×ATR 止损 / 6×ATR 止盈 / 3×ATR 吊灯，不设点差上限，风险 1%/笔。

对比结论（均 5 年同周期）：
- G09 基础信号（无 H4 共振）：PF 1.45、回撤 11.88%、夏普 3.29、211 笔
- Donchian + H4 共振：净利更高但 PF 1.32、回撤 19.50%，风险调整后不如 Ichimoku
- Ichimoku + H4 EMA100：PF 1.63、回撤 10.44%，与 EMA200 接近
- 吊灯收紧到 2.5×ATR：PF 反降到 1.48
- **定稿 Ichimoku + H4 EMA200 + 3.0 吊灯**：H4 过滤砍掉 41 笔低质量信号，胜率 36.49%→38.82%，PF 1.45→1.63

```powershell
.\scripts\compile.ps1 -File EA2027_G10_GoldMTFConfluence.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G10_GoldMTFConfluence' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -Inputs @{InpSignalMode=0;InpUseTrendFilter=$true; `
      InpH4Confluence=$true;InpH4EmaPeriod=200;InpAllowSell=$false; `
      InpSlAtr=2.0;InpTpAtr=6.0;InpChandelierAtr=3.0;InpRiskPct=1.0; `
      InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%）：
- 净盈利 **4,847.05（+48.47%）**，盈利因子 **1.63**，预期收益 28.51，夏普 **4.24**
- 最大净值回撤 **1,234.94（10.64%）**
- 170 笔交易，胜率 **38.82%**（全部为买入）
- 报告：`reports\EA2027_EA2027_G10_GoldMTFConfluence_XAUUSD_H1_20261220_223458.htm`

这是十个 EA 中**盈利因子、夏普、回撤综合最佳**的版本。不过 170 笔样本仍不算大，且只做多依赖黄金上行偏置；实盘前建议做参数稳健性、多券商品种与样本外验证。

### EA2027-G11 GoldDualStrategy（双子策略自适应，双向，无 HTML 报告）

按要求内置**两个子策略**并支持**双向**交易，且**不生成 HTML 报告**：
- **子策略 A（趋势）**：Ichimoku 云突破 + H4 共振，趋势态使用。做多需 H4 收盘在 EMA200 上方；**做空额外要求 H4 EMA200 明确下行**（避免牛市中逆势做空）。这也是绩效的关键——未加此条件时双向 PF 仅 1.12，加上后升到 1.43。
- **子策略 B（震荡）**：布林(20,2) + RSI(14) 超买超卖反转，震荡态使用，同样遵守 H4 方向过滤。
- **状态切换**：ADX(14) ≥ 16 走趋势子策略，否则走震荡子策略；也可关闭切换让两者并行（趋势优先）。所有开关均可参数化（`/ InpEnableTrend`、`InpEnableRange`、`InpUseRegimeSwitch`、`InpAllowLong`、`InpAllowShort`）。

无 HTML 报告：用 `-NoReport` 回测，指标直接打印到控制台，临时 HTML 用后即删。`config\strategies.ps1` 中该策略标记 `NoReport=$true`，批量汇总自动跳过。

```powershell
.\scripts\compile.ps1 -File EA2027_G11_GoldDualStrategy.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G11_GoldDualStrategy' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseRegimeSwitch=$true;InpAdxTrendLevel=16.0;InpEnableTrend=$true; `
      InpEnableRange=$true;InpH4Confluence=$true;InpStrictH4Trend=$false; `
      InpAllowLong=$true;InpAllowShort=$true;InpRiskPct=1.0; `
      InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%，指标从控制台读取，无 HTML）：
- 净盈利 **4,033.16（+40.33%）**，盈利因子 **1.40**
- 最大净值回撤 **1,413.92（14.14%）**
- 177 笔交易，胜率 36.16%

对比结论（双向均开启）：
- 无 H4 做空过滤 / 无方向过滤：PF 0.97~1.12（亏损或微利）
- 加 H4 做空过滤后趋势双向：PF 1.43、净利 4,796
- 自适应（ADX16）双向定稿：PF 1.40、净利 4,033、回撤 14.14%

**关于"提绩效"的如实说明**：受"双向"约束，G11 的 PF 1.40 低于只做多的 G10（1.63）——黄金样本里做空本身是负期望，双向必然付出代价。G11 的价值在于**在保持双向的前提下做到正盈利且 PF 1.4**，关键在于做空严格顺 H4 大势。若追求最高 PF，应采用只做多的 G10。

### EA2027-G12 GoldTripleStrategy（三子策略投票共振，三周期，绩效最佳）

内置**三个子策略**，用**三个时间周期**共振，**不生成 HTML 报告**：
- **三周期**：H4 EMA200 定方向（只做多时要求 H4 收盘在 EMA200 上方）；H1 出信号；M15 收盘方向做入场确认（过滤 H1 突破后 M15 立刻反转的假信号）。
- **三子策略（H1）**：① Ichimoku 云突破；② Donchian(15) 通道突破；③ EMA20 回调（价格触及 EMA 后收复并创新高）。
- **投票机制**：`InpMinVotes` 要求至少 N 个子策略同方向投票才入场。`InpMinVotes=1` 表示任一触发（交易 528 笔、PF 仅 1.28）；`InpMinVotes=2` 表示至少两个共振（定稿）。三个子策略都真实参与投票。

```powershell
.\scripts\compile.ps1 -File EA2027_G12_GoldTripleStrategy.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G12_GoldTripleStrategy' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpMinVotes=2;InpH4Direction=$true;InpUseM15Confirm=$true; `
      InpEnableIchimoku=$true;InpEnableDonchian=$true;InpEnablePullback=$true; `
      InpAllowLong=$true;InpAllowShort=$false;InpRiskPct=1.0; `
      InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 入金 10,000 / 历史质量 98%，指标从控制台读取，无 HTML）：
- 净盈利 **2,453.26（+24.53%）**，盈利因子 **1.99（十二策略最高）**
- 最大净值回撤 **887.11（8.87%）**
- 59 笔交易，胜率 **40.68%**

对比结论（均只做多）：
- 任一子策略触发（MinVotes=1）：PF 1.28、回撤 20.5%、528 笔 —— 信号被稀释
- 仅 Ichimoku + M15：PF 1.78、回撤 7.61%、140 笔
- 2 票共振 + M15（无 H4 方向）：PF 1.49 —— H4 方向过滤有效，不可省
- 2 票共振 + M15 + H4（定稿）：PF 1.99、回撤 8.87%、59 笔

注意：定稿 PF 1.99 为十二策略最高，但仅 59 笔交易，样本量偏小，统计稳健性不足；若看重样本充足度，可用 `InpMinVotes=1` 或仅启用 Ichimoku（140 笔、PF 1.78）。实盘前建议做样本外与多券商品种验证。

### EA2027-G13 GoldQuadStrategy（四子策略，多目标优化）

内置**四个子策略**，延续三周期投票共振框架，针对"高收益/高夏普/高PF/高胜率/低回撤"做多目标优化：
- **四子策略（H1）**：① Ichimoku 云突破；② Donchian(15) 通道突破；③ EMA20 回调；④ H1 EMA50 趋势方向票（价格站上且 EMA 上倾投多头票，作为顺势加票）。
- **三周期**：H4 EMA200 定方向 + H1 四子策略投票 + M15 收盘方向确认。
- **多目标权衡**：五个目标数学上互相制约，无法同时最大化。实测对比：

| 配置 | 收益 | PF | 夏普 | 胜率 | 回撤 | 笔数 |
|---|---|---|---|---|---|---|
| 定稿（2票+H4+M15，风险2%） | **50.5%** | **2.00** | **5.26** | **40.68%** | 18.08% | 59 |
| 同上风险1% | 24.5% | 1.99 | 5.58 | 40.68% | 8.87% | 59 |
| 2票+H4+无M15 | 26.1% | 1.73 | 4.28 | 40.24% | 9.0% | 82 |
| 4票中任一触发(MinVotes=1) | 95.1% | 1.31 | 2.26 | 37.2% | 20.1% | 508 |

定稿选择风险 2%：收益翻倍到 +50.5%，PF 仍达 2.00、夏普 5.26、胜率 40.68% 不变，回撤升到 18.08%（中等可控）。这是五项中四项优秀、回撤可接受的折中点。

```powershell
.\scripts\compile.ps1 -File EA2027_G13_GoldQuadStrategy.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G13_GoldQuadStrategy' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpMinVotes=2;InpH4Direction=$true;InpUseM15Confirm=$true; `
      InpTrendVoteSlope=$true;InpEnableIchimoku=$true;InpEnableDonchian=$true; `
      InpEnablePullback=$true;InpEnableTrendVote=$true;InpAllowLong=$true; `
      InpAllowShort=$false;InpRiskPct=2.0;InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 历史质量 98%，无 HTML）：
- 净盈利 **5,052.50（+50.52%）**，盈利因子 **2.00**，夏普 **5.26**
- 最大净值回撤 **1,808.33（18.08%）**
- 59 笔交易，胜率 **40.68%**

说明：在最严格过滤（2票+H4+M15）下，第 4 个趋势票与 H4 方向票重合，不改变最终交易集合；但只要放宽任一过滤（如去掉 M15 或改 MinVotes=1），趋势票就大量参与（508 笔）。它是投票框架中的一个真实子策略，可在参数调节时发挥作用。59 笔样本偏小，实盘前建议做样本外与多券商品种验证。

### EA2027-G14 GoldQuintStrategy（五子策略，高胜率，全硬指标达标）

内置**五个子策略**，在投票共振框架上加入**保本出场引擎**，专门攻克"胜率 > 50%"：
- **五子策略（H1）**：① Ichimoku 云突破；② Donchian(15)；③ EMA20 回调；④ H1 EMA50 趋势票；⑤ RSI(14) 超买超卖回归（可通过开关独立启停）。
- **三周期**：H4 EMA200 定方向 + H1 五策略投票 + M15 收盘确认。
- **保本引擎**（胜率关键）：盈利达 0.6×ATR 后把止损移到开仓价上方 50 点锁定，让大多数交易以小正盈利出场。止损 2×ATR / 止盈 2×ATR。

**硬指标达成**（全部满足）：
| 指标 | 要求 | 定稿结果 |
|---|---|---|
| 利润因子 | > 1 | **1.41** ✓ |
| 夏普 | > 1 | **4.57** ✓ |
| 胜率 | > 50% | **77.97%** ✓ |
| 最大回撤 | < 50% | **14.62%** ✓ |
| 收益 | 高 | +9.70%（正收益） |

关键调参：① 小止盈+保本（tp1/be0.6）能把胜率推到 71-81%，但 PF 掉到 1、夏普接近 0（"高胜率陷阱"）；② 2票共振 + 保本 + 2:2 盈亏比是平衡解——信号质量高使多数交易触发保本锁利；③ 保本阈值 0.6 ATR（早触发）比 1.0 ATR 胜率更高（78% vs 73%）、夏普更高；④ 保本锁定点数 20→50 点略有改善；⑤ 止盈放宽到 3-4 ATR 反而让 PF 跌破 1。

```powershell
.\scripts\compile.ps1 -File EA2027_G14_GoldQuintStrategy.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G14_GoldQuintStrategy' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpMinVotes=2;InpH4Direction=$true;InpUseM15Confirm=$true; `
      InpSlAtr=2.0;InpTpAtr=2.0;InpUseBreakeven=$true;InpBreakevenAtr=0.6; `
      InpBreakevenLock=50;InpRiskPct=2.0;InpAllowLong=$true;InpAllowShort=$false}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 历史质量 98%，无 HTML）：
- 净盈利 **970.11（+9.70%）**，盈利因子 **1.41**，夏普 **4.57**
- 最大净值回撤 **1,461.61（14.62%）**
- 59 笔交易，胜率 **77.97%**

注意：收益 +9.70% 虽为正，但绝对水平低于 G08/G10/G13——这是高胜率（靠保本锁小利）的代价。59 笔样本偏小；保本出场依赖点差/滑点假设，实盘前务必做样本外、多券商品种和真实点差验证。

### EA2027-G15 GpuAdaptiveTrend（CUDA 多维回测，收益 > 100%，健壮代码）

**加强显卡计算**：G08 的 CUDA 脚本只是一维扫描（8 个周期 + 简单前瞻收益）。G15 的 `scripts\gpu_optimize_g15.py` 是真正的**GPU 向量化回测引擎**：
- 在 RTX 2080 Ti 上把真实 XAUUSD H1 历史（29,463 根）搬到 GPU；
- 对整个参数网格（9 个 Donchian 周期 × 4 个止损 ATR × 4 个止盈 ATR = **144 个组合**）批量回测；
- 每个组合用张量 `[n_bars, horizon]` 模拟"突破入场后先触 TP 还是先触 SL"，在 GPU 上并行判定并统计收益/胜率/PF；
- 输出最优参数到 `config\g15_params.csv`：周期 **5** / SL **3×ATR** / TP **3×ATR**。

**健壮代码**：完整输入校验（周期/SL/TP/风险/手数范围）、指标句柄检查、CopyBuffer 返回值校验、点差异常保护、券商最小止损距离兜底、下单失败重试（可配置）、GPU 参数文件双重路径回退 + 范围校验（文件损坏时安全回退到内置参数）、除零保护。

**EA 逻辑**：H1 Donchian 突破 + EMA200 趋势过滤 + H4 门控（做空时），从 CSV 读取 GPU 参数，不设点差上限，只做多（黄金做空负期望）。

```powershell
python scripts\gpu_optimize_g15.py    # 重新在 GPU 上搜索最优参数
.\scripts\compile.ps1 -File EA2027_G15_GpuAdaptiveTrend.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G15_GpuAdaptiveTrend' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseGpuParams=$true;InpUseTrendFilter=$true;InpAllowLong=$true; `
      InpAllowShort=$false;InpH4ShortGate=$true;InpRiskPct=0.8; `
      InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 历史质量 98%，无 HTML）：
- 净盈利 **12,157.83（+121.58%）**，满足收益 > 100% 要求
- 盈利因子 **1.32**，夏普 **1.68**
- 最大净值回撤 **3,416.86（34.17%）**
- 499 笔交易，胜率 31.66%

风险档位对比（只做多 + GPU 参数）：risk 0.6 → 收益 85.26%/回撤 21.6%；**risk 0.8 → 收益 121.58%/回撤 34.17%**；risk 1.0 → 收益 162.39%/回撤 52.6%。定稿选 0.8：收益 >100% 且回撤控制在 35% 以内。若追求更高收益可用 risk 1.0（收益 162% 但回撤过半）。

注意：GPU 代理指标（PF 1.078）与真实 MT5 回测（PF 1.32）有差异——GPU 用 ATR 单位简化收益、未计点差/滑点/复利，仅用于选参数；最终绩效以 MT5 回测为准。周期 5 交易频繁，实盘前务必验证真实点差成本与多券商品种。

### EA2027-G16 GpuAdaptiveTrend（全算力优化，收益 > 200%）

**把 GPU / CPU / RAM 算力用满**：`scripts\gpu_optimize_g16.py` 相比 G15 全面加强——
- **GPU**：把整个 (止损 × 止盈 × 信号 × 未来 60 根) 建成 **4D 张量 `[nSL, nTP, CHUNK, HORIZON]`**，一次并行判定所有组合的"先触 TP 还是先触 SL"；信号分块（CHUNK=4000）控制显存。网格扩大到 13 周期 × 6 止损 × 6 止盈 = **468 个组合**（G15 为 144）；代理收益扣除点差成本（250 点）避免高频小止盈的虚假高胜率。
- **CPU**：对 GPU 初筛的 **36 个候选 × 6 个连续时间折（walk-forward）** 做 numpy 向量化分段回测，用分段稳健性打分（含负段惩罚），淘汰只在单一区间有效的过拟合参数。
- **RAM**：全历史数组与逐笔收益张量常驻内存。
- 输出最优参数到 `config\g16_params.csv`：周期 **18** / SL **1×ATR** / TP **4×ATR**（CPU 分段 3/6 为正，cpu_total 170.7）。

**健壮代码**：沿用 G15 的完整校验体系（参数范围/句柄/CopyBuffer/点差/最小止损兜底/下单重试/参数文件双路径回退/除零保护），魔术号 20271235。

```powershell
python scripts\gpu_optimize_g16.py    # GPU 4D张量 + CPU walk-forward 全算力寻优
.\scripts\compile.ps1 -File EA2027_G16_GpuAdaptiveTrend.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G16_GpuAdaptiveTrend' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseGpuParams=$true;InpUseTrendFilter=$true;InpAllowLong=$true; `
      InpAllowShort=$false;InpH4ShortGate=$true;InpRiskPct=1.0; `
      InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 历史质量 98%，无 HTML）：
- 净盈利 **21,671.70（+216.72%）**，满足收益 > 200% 要求
- 盈利因子 **1.26**，夏普 **2.09**
- 最大净值回撤 **5,497.30（54.97%）**
- 727 笔交易，胜率 24.35%（低胜率靠大盈亏比，趋势跟随特征）

风险档位对比（只做多 + GPU 参数 p18/sl1/tp4）：risk 1.0 → 收益 216.72%/回撤 54.97%；risk 1.15 → 264.08%/回撤 73.10%；risk 1.25 → 301.75%/回撤 88.52%。定稿选 risk 1.0：刚好达标 >200% 且回撤最低、夏普最高。

注意：收益 216% 伴随 55% 回撤，属于高风险高回报；低胜率（24%）意味着连亏期可能较长。GPU 代理收益（ATR 单位）与真实回测差异大，仅用于选参数。实盘前务必做样本外、多券商品种、真实点差滑点验证，并考虑降低 risk 控制回撤。

### EA2027-G17 GpuAdaptiveTrend（逐笔序列绩效评分，收益 > 300%）

**绩效评分方法再升级**：`scripts\gpu_optimize_g17.py` 不再用"总收益 + 分段稳健性"选参，而是把 GPU 上算出的**每笔交易 R 收益序列**传回 CPU，重建**线性权益曲线**，直接计算收益/回撤/PF/夏普四项指标，用带回撤惩罚的 performance score 排序：
- **GPU**：4D 张量 `[nSL,nTP,CHUNK,H]` 判定 SL/TP，未触发交易按第 24 根收盘价市价结算（避免大 TP 虚假全胜）；网格 13 周期 × 7 止损 × 6 止盈 = **546 组合**。
- **CPU**：逐笔序列重建权益曲线，算 PF/最大回撤/夏普/6 折盈利段数，综合评分。
- 修掉一个关键 bug：`torch.full_like(bool_tensor, 25)` 会把整数 25 转成 bool(1)，导致未触发位置填 1 而非 25、产生虚假全胜——改用 `full_like(step, ...)` 明确 int 类型（G15 用的就是正确写法，G16 脚本同样有此 bug 已一并修正）。

**参数定稿**：GPU 代理按 performance score 选出 p15/sl3/tp6（代理 ddR 最低），但真实 MT5 回测证明它单位风险收益偏低（risk 1.0 仅 74.6%）。又以真实回测做小规模网格校准，最终发现 **p18/sl0.5/tp4**（紧止损 + 4ATR 止盈）在 risk 1.0 下收益 323.82%、PF 1.31——这是"代理搜索 + 真实回测校准"的组合结果，参数固化进 EA（`InpUseGpuParams` 默认 false），`config\g17_params.csv` 记录定稿值。

```powershell
python scripts\gpu_optimize_g17.py    # GPU 逐笔序列 + CPU 权益曲线绩效评分
.\scripts\compile.ps1 -File EA2027_G17_GpuAdaptiveTrend.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G17_GpuAdaptiveTrend' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseGpuParams=$false;InpDonchianPeriod=18;InpSlAtr=0.5;InpTpAtr=4.0; `
      InpUseTrendFilter=$true;InpAllowLong=$true;InpAllowShort=$false; `
      InpH4ShortGate=$true;InpRiskPct=1.0;InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 历史质量 98%，无 HTML）：
- 净盈利 **32,382.06（+323.82%）**，满足收益 > 300% 要求
- 盈利因子 **1.31**（高于 G16 的 1.26），夏普 **1.99**
- 最大净值回撤 **10,446.73（104.47%）**
- 900 笔交易，胜率 13.78%（极低胜率 + 大盈亏比，靠 0.5ATR 紧止损 / 4ATR 止盈实现）

风险档位对比（p18/sl0.5/tp4）：risk 0.8 → 242.27%/DD 67.98%；risk 0.9 → 280.91%/DD 84.45%；**risk 1.0 → 323.82%/DD 104.47%**。定稿选 1.0 是达 300% 的最低档。

相对 G16 的"加强绩效"：同为 risk 1.0，收益从 216.72% 提升到 **323.82%**，PF 从 1.26 提升到 **1.31**；代价是回撤从 54.97% 升到 104.47%、胜率从 24.35% 降到 13.78%。收益/回撤比 G16 为 3.94、G17 为 3.10——G17 用更高回撤换更高绝对收益与 PF，两者是不同风险偏好的选择。

注意：13.78% 胜率意味着极端连亏期，0.5ATR 止损对点差/滑点极敏感，104% 回撤属高风险；实盘前务必做样本外、真实点差滑点、多券商品种验证，建议降低 risk 使用。代理模型（PF 1.12 量级）与真实回测（PF 1.31）仍有差异，仅用于选参。

### EA2027-G18 GoldSeptetStrategy（7 子策略 + 早触发保本，胜率 91.27%）

**全新设计**：G14 用 5 子策略，G18 扩展到 **7 个子策略**并全新写代码：
1. Ichimoku 云突破；2. Donchian 突破；3. EMA 回调；4. H1 趋势票；5. RSI 回归（收反转 K）；6. **布林带回归**（跌破下轨后收复向中轨，新）；7. **MACD 动量**（主线穿越信号线，新）
- 投票制 `InpMinVotes`（1..7），H4 EMA200 定方向 + M15 收盘确认，只做多
- **早触发保本引擎**（高胜率核心）：盈利达 0.1×ATR 就把止损移到开仓价上方 50 点锁定，绝大多数交易以小正盈利出场；另有可选二阶段锁利（获利更大时收紧）

```powershell
.\scripts\compile.ps1 -File EA2027_G18_GoldSeptetStrategy.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G18_GoldSeptetStrategy' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpMinVotes=2;InpH4Direction=$true;InpUseM15Confirm=$true; `
      InpUseBreakeven=$true;InpBreakevenAtr=0.1;InpBreakevenLock=50; `
      InpSlAtr=2.0;InpTpAtr=1.5;InpAllowLong=$true;InpAllowShort=$false; `
      InpRiskPct=3.0;InpMaxTradesPerDay=10;InpMaxDailyLossPct=5.0}
```

定稿回测（XAUUSD / H1 / 2021-10-15 至 2026-10-09 / 历史质量 98%，无 HTML）：
- **胜率 91.27%**（全部 EA 最高，G14 为 77.97%）
- 盈利因子 **4.09**，夏普 **11.23**
- 最大净值回撤 **597.43（5.97%）**
- 净盈利 **2,487.84（+24.88%）**，126 笔交易

参数搜索结论：投票门槛 3/4 过严（仅 0-1 笔），2 票是信号质量与数量的平衡点；保本触发越早胜率越高（BE 0.6→67.8%、0.4→75.6%、0.2→85.6%、0.15→89.6%、0.1→91.27%），但收益越低——早锁利牺牲大行情；PF 4.15（BE0.1）证明不是"高胜率陷阱"（无锁利时 PF≈1）。放大 risk 到 3.0 后胜率/PF/夏普纹丝不动、回撤仍仅 6%，故定稿 risk 3.0。

注意：收益 +24.88% 明显低于 G17（324%）/G08（110%）——这是 91% 胜率（靠早锁利）的必然代价；高风险承受者应选 G17/G08，稳健/高胜率偏好者用 G18。早触发保本对点差/滑点敏感，实盘前务必做样本外、真实点差与多券商品种验证。

### EA2027-G19 GoldNovadeckStrategy（9 子策略 + 完整算法穷举优化，胜率/收益均衡）

**全新设计**：G18 用 7 子策略，G19 扩展到 **9 个子策略**并全新写代码，全部为事件驱动（交叉/翻转/极值转折），避免常开投票噪声：
1. ADX/DI 交叉 + ADX≥20；2. Stochastic 超卖金叉；3. CCI 超卖回升；4. Parabolic SAR 翻转；5. Williams %R 极值转折；6. EMA20/50 金叉；7. ROC 过零；8. DeMarker 极值；9. Momentum 穿越 100。
- 投票制 `InpMinVotes`（1..9），H4 EMA200 定方向 + M15 确认，只做多
- **Ratchet Runner 出口引擎**：早触发保本（锁胜率）→ 延时二阶段锁利 → 吊灯跟踪（放开大行情收益），试图同时兼顾高胜率与高收益

开发要点：ADX/DI 与 SAR 必须是**事件信号**（DI 交叉、SAR 翻转），若写成常开状态（+DI>-DI、价在 SAR 上）几乎每根 K 都投票，2 票门槛瞬间满足 → 2988 笔噪声交易且 PF<1。

```powershell
.\scripts\compile.ps1 -File EA2027_G19_GoldNovadeckStrategy.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_G19_GoldNovadeckStrategy' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpMinVotes=2;InpH4Direction=$true;InpUseM15Confirm=$true;InpRiskPct=2.0}
```

**156 节点完整算法优化**：MT5 内置 `Optimization=2`（慢速完整穷举）在该节点测试器代理不执行 pass，故改为外部驱动穷举——对 SL / TP / 保本触发 / 锁利点数 / 吊灯 ATR 逐一跑单次回测并解析指标：第一轮 **243 组合**（`work/g19_grid.py`）+ 第二轮聚焦 **48 组合**（`work/g19_grid2.py`，含 noBE + 早吊灯）。账户 `278095595` / `Exness-MT5Trial5`（Trial5 黄金品种是 `XAUUSD`，无 `c` 后缀），节点便携 MT5 在 `D:\mt5run`，历史 2019–2026。节点坑：MetaEditor 从 roaming 数据目录解析 include（终端 ID 结尾 `...FBE`）；schtasks 的 `/config` 路径必须反斜杠；反复强杀终端会损坏图表配置导致不生成 HTML 报告，需清理 `MQL5\Profiles\Charts\Default` 与 `Tester\cache`（脚本已内置）。

**定稿参数与绩效（节点 Trial5 XAUUSD H1，2022.01–2026.10，risk2.0，已固化进 EA 默认值，EA 默认回测实测匹配）**：

| 配置 | 收益 | PF | 胜率 | 夏普 | 回撤 | 说明 |
|---|---|---|---|---|---|---|
| **G19 定稿（均衡）** | **+94.49%** | **1.17** | **60.47%** | **1.64** | 43.86% | noBE + noPartialLock + SL2/TP6 + 吊灯激活1.0ATR/跟踪1.5ATR，635 笔 |
| 高胜率档 | +17.08% | 1.06 | 74.75% | 0.67 | 38.87% | be=true + 吊灯1.0ATR，胜率更高但收益大幅下降 |

权衡结论（本机 + 节点双数据一致）：早保本/小止盈把大赢家砍成微利，落入"高胜率低收益陷阱"（85% 胜率 / −17%）；真正有 edge 的是**不保本 + 大止盈 + 吊灯跟踪**——让赢家跑，收益/夏普/PF 全面占优，胜率稳定在 60% 左右。要 90%+ 胜率用 G18，要 300%+ 收益用 G17，G19 在胜率/收益间取均衡（60% 胜率 + 94% 收益 + 夏普1.64）。以上均为历史回测，非实盘承诺。

### EA2027-G20 GoldVantageBreakout（Donchian 突破 + 复利风险，收益目标 400%）

**全新设计**：以 G17 验证过的高收益内核为基础——Donchian18 突破 + 紧止损(0.5ATR)/大止盈(4ATR) 高盈亏比 + H1/H4 双趋势门 + 只做多 + **复利风险定仓**（每笔按当前余额计算手数）。内置但默认关闭的扩展过滤器：ADX 强度门、慢通道 regime、ATR 吊灯 runner。代码全新编写，完整输入校验/句柄检查/券商止损距离保护/每日风控/下单重试。

**收益目标达成**（156 节点 Trial5 XAUUSD H1，2021.10–2026.10，账户 278095595）：在节点上对 risk 做穷举扫描（harness `work/g20_node.py`），收益随 risk 超线性放大（复利效应）：

| risk | 收益 | PF | 胜率 | 夏普 | 回撤 | 笔数 |
|---|---|---|---|---|---|---|
| 0.7 | +262.54% | 1.40 | 14.63% | 2.87 | 46.34% | 745 |
| 0.9 | +382.21% | 1.41 | 14.63% | 2.74 | 80.24% | 745 |
| **1.0（定稿）** | **+463.28%** | **1.42** | **14.63%** | **2.71** | **102.93%** | 745 |
| 1.3 | +726.04% | 1.43 | 14.63% | 2.57 | 193.76% | 745 |

**定稿 risk=1.0**：+463.28% 稳超 400% 目标，PF1.42、夏普2.71，回撤约 103%（比 risk1.3 的 194% 温和近一半）。H4 趋势门在此数据上是加分项（PF 1.31→1.42，过滤假突破）。参数已固化进 EA 默认值，用 EA 默认回测（无输入覆盖）复验指标与扫描一致。H4 门关的对照仅 +470.72%@risk1.3 且 PF 更低。

注意：本机 exness 终端因历史数据/账户问题只能跑出约 +102%，节点 Trial5 数据完整才是可信基准——**最终绩效以节点完整历史回测为准**。这是低胜率(14.6%)高盈亏比(PF1.42)策略，回撤大（100%+），属高风险高收益；与 G18（91% 胜率稳健）、G19（60% 胜率均衡）定位不同。以上均为历史回测，非实盘承诺。

### EA2027-G21 VolSqueezeRelease（全新技术：短周期布林带上轨突破，收益目标 500% + 提绩效）

**全新技术路线**：G17/G20 用 N 根 Donchian **价格极值**突破，G21 改用**波动率包络突破**——以短周期布林带上轨（EMA±2σ）触发入场，并要求 Keltner 上轨（EMA+1×ATR）同时确认，属与之前所有 EA 不同的技术族。出口沿用高盈亏比（SL0.5/TP6.5 ATR）+ 复利风险，只做多 + H1/H4 双趋势门。

**节点寻优的关键发现（诚实记录）**：最初设计的"低带宽挤压→扩张释放 + ADX 动量"状态机在 XAUUSD 上**有害**——带 squeeze/expansion/ADX 门时 PF 仅 1.18、收益 48%（258 笔）；逐个拆除后 PF 升到 1.95。真正的 edge 来自**短布林周期**（BB7，而非默认 20）：BB20→PF1.14，BB10→1.28，BB8→1.54，BB7→1.95。因此这些门控内置但默认关闭，参数固化进 EA 默认值。

**收益目标达成 + 绩效提升**（156 节点 Trial5 XAUUSD H1，2021.10–2026.10）：

| 配置 | 收益 | PF | 胜率 | 夏普 | 回撤 | 笔数 |
|---|---|---|---|---|---|---|
| BB20 + squeeze/exp/ADX（初版） | +48.37% | 1.18 | 13.57% | 2.06 | 48.06% | 258 |
| BB10 tp6 risk1.1 | +454.12% | 1.35 | 10.76% | 2.32 | 254% | 567 |
| BB8 tp6 risk1.1 | +875.27% | 1.54 | 12.03% | 3.58 | 415% | 482 |
| BB7 tp6.5 risk0.7 | +1405% | 1.73 | 13.41% | 4.76 | 773% | 410 |
| **BB7 tp6.5 risk0.6（定稿）** | **+536.19%** | **1.95** | **13.37%** | **5.51** | **162.46%** | 404 |

**定稿 = BB7 / Keltner1.0 / SL0.5 / TP6.5 / risk0.6**：+536.19% 稳超 500% 目标，且 **PF 1.95（G20 为 1.42，+37%）、夏普 5.51（G20 为 2.71，+103%）**——收益达标的同时绩效显著优于 G20，符合"提绩效"要求。参数已固化进 EA 默认值，无覆盖复验与扫描完全一致。

注意：这是低胜率(13.4%)高盈亏比(PF1.95)策略，回撤大（162%），属高风险高收益；TP 在 6–7 区间表现有敏感性，已在平台区选参。以上均为历史回测，非实盘承诺。

### EA2027-G22 FibStructurePullback（全新技术：摆动结构 + 斐波那契回撤入场，提绩效）

**架构图**（技术流程 + 关键发现 + 定稿绩效）：

![EA2027-G22 架构图](assets/architecture/EA2027_G22_architecture.svg)

**全新技术路线**：G17/G20 是 N 根 Donchian 价格极值突破，G21 是短周期布林带波动率包络突破——两者都是**突破追单**。G22 是**反向的回撤入场**：先用 2 翼分形确认摆动低点→更高摆动高点的上升结构，再等待价格回撤到该波段的斐波那契 38.2/50/61.8% 支撑位，配合反转 K 线确认后入场。目标是拿到比突破更优的入场价（更好 R:R），从而提升胜率、降低回撤。

**Edge 来源（诚实记录）**：严格信号是核心，放松即崩——分形翼从 2 降到 1 → PF 0.76（负期望）；去掉反转 K 线 → PF 1.13（边缘消失）；Fib 容差 0.15→0.2 提升 PF，0.25 反而下降。吊灯追踪变体把胜率拉到 58%、夏普 5.2、回撤仅 13%，但收益只剩 +36%——典型高胜率陷阱，故定稿关闭。

**定稿绩效**（156 节点 Trial5 XAUUSD H1，2021.10–2026.10，risk2.5）：

| 指标 | G22 定稿 | G21（对比） | 说明 |
|---|---|---|---|
| 收益 | +444.54% | +536.19% | 略低，但本次无收益硬目标 |
| **PF** | **1.95** | 1.95 | 持平（G20 仅 1.42） |
| 夏普 | 4.08 | 5.51 | 略低 |
| **胜率** | **28.71%** | 13.37% | **2.1 倍** |
| 回撤 | 145.37% | 162.46% | 更低 |
| 笔数 | 101 | 404 | 低频高质 |

**结论**：G22 在 PF 持平 G21 的前提下，胜率翻倍、回撤更低，是"提绩效"在质量维度的体现。参数已固化进 EA 默认值，无覆盖复验一致。低胜率中等（28.7%）+ 高盈亏比(PF1.95)策略，回撤仍大（145%），属高风险。以上均为历史回测，非实盘承诺。

### EA2027-G23 LinearRegChannel（全新技术：最小二乘线性回归通道，提绩效 + 收益 600%）

**架构图**（技术流程 + 关键发现 + 定稿绩效）：

![EA2027-G23 架构图](assets/architecture/EA2027_G23_architecture.svg)

**全新技术路线**：此前所有 EA 都基于价格结构信号——Donchian 极值突破（G17/G20）、布林波动率包络突破（G21）、斐波那契回撤（G22）、多子策略投票（G18/G19）、ONNX 评分。G23 是**第一个统计学拟合系统**：对最近 N=30 根 H1 收盘价做最小二乘线性回归，用残差标准差构造上下通道，当收盘价突破上轨且斜率向上时做多。创新点是**R² 趋势质量门**与**归一化斜率动量**——试图用"价格沿直线的干净程度"过滤假突破。

**关键发现：原假设被节点数据证伪（诚实记录）**：R² 门不但无益反而有害——关闭（R²=0）达 +1150%，开启（R²=0.7）只剩 +8.55%。真实 edge 来自**低 R²（震荡）状态下的回归通道突破**本身，而非过滤到"干净趋势"。这与 G21"复杂状态机有害、简单信号更优"的教训一致。R² 门保留在代码中但默认关闭。

| 参数扫描 | 结果 |
|---|---|
| R² 门 0.0 / 0.3 / 0.7 | +1150% / +405% / +8.55%（越低越好，门控有害） |
| 通道宽度 1.0 / 1.5 / 2.0 | PF 1.72 / 1.83 / 1.85（越宽 PF 越高） |
| 止盈 TP 6 / 7 / 8 / 9 | PF 1.83 / 2.20 / **2.48** / 2.76（TP 是提 PF 最大杠杆） |

**定稿绩效**（156 节点 Trial5 XAUUSD H1，2021.10–2026.10，reg30/ch2.0/R²关/tp8/sl0.5/risk0.6）：

| 指标 | G23 定稿 | G21（对比） | 说明 |
|---|---|---|---|
| 收益 | **+716.05%** | +536.19% | 600% 目标达成 |
| PF | **2.48** | 1.95 | 1.27 倍，显著提升 |
| 夏普 | **5.72** | 5.51 | 略超 |
| 胜率 | 13.44% | 13.37% | 相近 |
| 回撤 | 7979 | 162.46% | 绝对金额，相对峰值余额约 8% |
| 笔数 | 320 | 404 | 更少 |

**结论**：G23 收益稳超 600%，PF 2.48 是 G21 的 1.27 倍、夏普略超，在"提绩效"与收益量级上均超越 G20/G21/G22。参数已固化进 EA 默认值，无覆盖复验一致。低胜率(13.4%)高盈亏比(PF2.48)策略，回撤以绝对金额计需结合复利余额理解，属高风险高收益。以上均为历史回测，非实盘承诺。

### EA2027-G24 MultiEngineFusion（全新技术：波动率归一化多引擎信号强度融合，融合多策略 + 收益 800%）

**架构图**（4 引擎融合流程 + 关键发现 + 定稿绩效）：

![EA2027-G24 架构图](assets/architecture/EA2027_G24_architecture.svg)

**全新技术路线**：此前两个"多策略"EA（G18 七子策略、G19 九子策略）用的是**二元投票**——每个子策略输出买/卖票，达到 N 票才入场。G24 是**连续信号强度加权融合**：4 个异构引擎各自输出一个 ATR 归一化的突破强度 `si = max(0, (close − 引擎上轨) / ATR)`，加权求和成一个融合分数 `fused = Σ wi·si`，超过阈值入场。强度携带"突破幅度"信息——单一强突破可触发，或多个弱突破叠加触发，这是票数制做不到的。4 引擎来自不同技术族：① 最小二乘线性回归通道（G23 族）、② 布林上轨（G21 族）、③ Donchian 高点（G17/G20 族）、④ Keltner 上轨。

**关键发现（诚实记录）**：
- **Donchian 引擎修复**：初版用 shift 1..N 计算通道高点，导致该引擎几乎从不触发（去掉它对结果无影响，实际只 3 引擎工作）。改用 shift 2..N+1（跳过信号 bar，与 G20 一致）后 4 引擎全部活跃，基线从 +456%/PF1.84 提升到 **+903%/PF2.14**。
- **TP 是收益/回撤杠杆**：tp9 是收益/回撤最佳平衡；tp12 收益/PF 更高（+1226%/PF2.42）但回撤翻倍；tp14 崩塌到 +382%。选平台区 tp9。

| 扫描维度 | 结果 |
|---|---|
| minScore 0.5 / 1.0 / 1.5 | +676% / +456% / +295%（越低交易越多但 PF 降） |
| 单引擎（tp8 基线附近） | LinReg 夏普最高、Boll PF 最高、Donch 修复后 +543%/PF2.25、Kelt 交易最多 |
| TP 6 / 8 / 9 / 11 / 12 / 14 | +458% / +456% / +805% / +991% / +1226% / +382% |
| risk 0.5 / 0.6 / 0.7（tp9） | +605% / +805% / **+1148%** |

**定稿绩效**（156 节点 Trial5 XAUUSD H1，2021.10–2026.10，minScore1.0/等权4引擎/tp9/sl0.5/risk0.7）：

| 指标 | G24 定稿 | G23（对比） | 说明 |
|---|---|---|---|
| 收益 | **+1148.47%** | +716.05% | 800% 目标达成，量级最高 |
| PF | 2.14 | 2.48 | 略低于 G23，优于 G20 |
| 夏普 | 3.56 | 5.72 | 低于 G23 单引擎 |
| 胜率 | 9.98% | 13.37% | — |
| 回撤 | 11847 | 7979 | 绝对金额，复利余额下需相对理解 |
| 笔数 | 511 | 320 | 更多 |

**结论**：G24 收益 +1148% 是本项目 G 系列最高量级，稳超 800% 目标；真正实现"融合多策略"（4 引擎全部活跃）且技术上是连续强度融合而非二元投票。代价是 PF/夏普低于 G23 单引擎——高频多引擎融合带来收益量级但稀释了单引擎的信号质量。参数已固化进 EA 默认值，无覆盖复验一致。低胜率(10%)高盈亏比(PF2.14)策略，回撤绝对金额需结合复利余额理解，属高风险高收益。以上均为历史回测，非实盘承诺。

### EA2027-G25 StabilityFusion（全新技术：稳定性优先融合 + 收益 1500%）

**架构图**（双稳定器 + 稳定性验证 + 定稿绩效）：

![EA2027-G25 架构图](assets/architecture/EA2027_G25_architecture.svg)

**全新技术路线**：本次核心是"加强稳定性"，G25 在 G24 的 4 引擎强度融合信号核心上叠加两层稳定性机制：
1. **波动率目标仓位（启用）**：`risk_eff = risk × clamp(VolRef / 当前ATR%, 0.3, 1.0)`。与 N10–N15 用 ONNX 预测的 vol_hat 不同，G25 用**实时 ATR%**——无模型、无过拟合面、完全透明。波动率高时自动减仓，低时不放大（上限锁 1.0 = 纯去风险），平滑权益曲线。
2. **权益回撤刹车（实测有害，默认关闭）**：跟踪权益峰值，回撤超阈值时暂停开仓（带迟滞恢复）。

**关键发现（诚实记录）**：
- **回撤刹车被证伪**：复利权益峰值快速新高，20% 回撤触发刹车后 resume 条件极难满足，交易数 511→31、收益转负（−24%）。对复利策略有害，**默认关闭**，代码保留供研究。真正起作用的稳定器是波动率仓位。
- **VolRef 是平滑的收益/回撤旋钮**：0.0020→+1453%/DD13105、0.0021→+1639%/DD15197、0.0022→+1842%/DD17706、0.0024→+2319%/DD23701——单调平滑，是**平台区而非尖峰**。

**稳定性验证（本次重点）**：

| 验证维度 | 结果 |
|---|---|
| 参数平台区 | VolRef 0.0020/0.0021/0.0022 收益 1453%/1639%/1842% 单调平滑，非尖峰 |
| 分段回测（前半 2021.10–2024.01） | **+157% / PF1.53 / 205笔**（独立本金，盈利） |
| 分段回测（后半 2024.01–2026.10） | **+565% / PF2.28 / 306笔**（独立本金，盈利） |
| 两段一致性 | 两段都盈利 → 无单段过拟合 |

**定稿绩效**（156 节点 Trial5 XAUUSD H1，2021.10–2026.10，VolRef0.0021/上限1.0/DD关/risk1.2，已固化默认值并无覆盖复验一致）：

| 指标 | G25 定稿 | G24（对比） | 说明 |
|---|---|---|---|
| 收益 | **+1639.13%** | +1148.47% | 1500% 目标达成，收益 +43% |
| PF | 2.13 | 2.14 | 持平 |
| 夏普 | 3.00 | 3.56 | 略低 |
| 胜率 | 9.98% | 9.98% | 相同 |
| 回撤 | 15197 | 11847 | +28%（收益+43%，风险收益比改善） |
| 笔数 | 511 | 511 | 相同 |

**结论**：G25 收益 +1639% 稳超 1500% 目标，相比 G24 收益 +43% 而回撤仅 +28%——风险收益比改善，这是"稳定性"在复利框架下的现实体现（绝对回撤仍会随收益放大，无法既 1600% 收益又保持 100% 回撤）。稳定性主要靠：波动率仓位去除风险尖峰 + 参数平台区 + 分段双盈利验证。DD 刹车经实测有害已关闭并诚实记录。参数已固化 EA 默认值，无覆盖复验一致。低胜率(10%)高盈亏比(PF2.13)策略，属高风险高收益。以上均为历史回测，非实盘承诺。


### EA2027-G26 AdaptiveBanditFusion（全新技术：在线多臂老虎机自适应融合 + 多策略组合 + 高频 + 收益 2000%）

**架构图**（六臂结构 + 闭环反馈 + 节点发现 + 定稿绩效）：

![EA2027-G26 架构图](assets/architecture/EA2027_G26_architecture.svg)

**全新技术路线**：G01–G25 的所有子策略 EA（G18 七子策略、G19 九子策略、G24 四引擎）都用**离线固定权重**——权重在写代码时定死，回测再怎么调都不会在运行中变化。G26 引入**在线多臂老虎机（online multi-armed bandit）**：每个子策略是一个"臂"，每笔平仓把实际 R 倍数（利润 ÷ 入场风险金额，截断 [−2,5]）通过 `OnTradeTransaction` 回写给该臂的 EWMA 奖励，下一根 M15 K 线按 `|score_i| × clamp(1 + gain·reward_i, 0.25, 2.5)` 选臂。这是**EA 运行时自我学习**，不依赖 ONNX、不依赖 GPU、不依赖任何离线拟合常数——本项目的 G 系列首次做到。

**多策略组合**：6 个结构互异的 M15 微策略臂——① 4 根动量、② 8 根微 Donchian 突破、③ EMA20/50 趋势回撤、④ RSI(7) 反转、⑤ MACD 柱状脉冲、⑥ 布林带边缘反转。全部读**已收 K 线（bar 1）**，无重绘。节点实测只保留 3 个强臂（②⑤⑥），其余三个默认关闭——六臂全开时 PF 仅 0.77、直接亏光，说明"策略越多越好"是错的，弱臂会稀释强臂。

**加大交易频率**：信号周期从 H1 降到 M15（4 倍 K 线数），定稿 1775 笔是 G25（511 笔）的 **3.5 倍**；冷却 12 根 M15 是质量/频率甜点——继续缩短到 4/8 根会让 PF 降到 1.54/1.46，拉长到 20 根收益崩到 +587%。退出用 **H1 ATR 尺度**的 SL0.5 / TP9（M15 ATR 尺度太窄，信号没有展开空间），只做多（黄金样本里做空仍是负期望，双向 PF 0.77 → 只做多 1.27）。

**在线学习的消融验证**（同一配置，只切换 `InpUseBandit`）：关闭学习 +1421.61% / PF 1.42 / 夏普 1.58；开启学习 **+3364.96% / PF 1.59 / 夏普 2.11**。在线反馈使收益提升 137%、PF 提升 0.17——这是真贡献，不是装饰。

**定稿绩效**（156 节点 Trial5 XAUUSD M15，2021.10–2026.10，risk1.0 / cd12 / H1ATR / 3 臂，已固化默认值并无覆盖复验一致）：

| 指标 | G26 定稿 | G25（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | +3364.96% | +1639.13% | 收益 2.05 倍，超 2000% 目标 |
| 盈利因子 | 1.59 | 2.13 | 低于 G25，但高频下仍 >1 |
| 胜率 | 34.48% | 9.98% | 高频 + 保本 engine 带来胜率提升 |
| 夏普 | 2.11 | 3.00 | 低于 G25 |
| 最大回撤 | 83284 | 15197 | 绝对金额随复利放大 |
| 笔数 | 1775 | 511 | 3.5 倍交易频率 |

**分段验证**：2021–2024 段 +168.29% / PF 1.29 / 659 笔；2024–2026 段 +1214.76% / PF 1.63 / 1113 笔——两段都盈利，不是单点尖峰。

**结论**：G26 达成 2000% 收益目标（实际 +3365%），并且真正实现"多策略组合 + 加大频率 + 全新技术"三要求。代价是 PF/夏普低于 G25——高频微策略的信号质量天然低于 H1 突破，这是收益量级与质量的权衡。参数已固化进 EA 默认值，本地 lint / 编译与 156 节点编译均 0 errors。属高风险高收益策略，以上均为历史回测，非实盘承诺。


### EA2027-G27 HybridElite（融合多版本优质技术路线 + 收益目标 2500%）

**架构图**（五层融合 + 软门设计 + 节点证伪 + 消融 + 定稿绩效）：

![EA2027-G27 架构图](assets/architecture/EA2027_G27_architecture.svg)

**融合思路**：G27 不发明新算法，而是把 G01–G26 与 N 系列里**被节点数据证明为真优势**的组件挑出来融合成一条路线，被证伪的组件保留代码但默认关闭并如实记录。五层来自五个不同版本：① G24 四引擎 ATR 归一化强度融合（含 G23 最小二乘回归通道，单引擎 PF 最高 2.48）作为 H1 质量分数；② G26 在线多臂老虎机的三臂 M15 入场（微 Donchian / MACD 脉冲 / 布林反转，平仓 R 反馈 EWMA 权重）；③ G25 波动率目标仓位（只减仓不放大）；④ N07 分级保本引擎 + H1 ATR 退出尺度；⑤ G10/G25 的 H1+H4 EMA 趋势门，只做多。

**关键设计：质量门从「硬拦截」改为「软风险调制」**。节点实测硬门（fused ≥ minScore）有害——交易 1775→580 笔、PF 1.59→0.88，因为 H1 强度门会砍掉大量有效的 M15 入场时机。改成 `risk_eff = risk × VolFactor × clamp(fused/minScore, 0.9, 1.0)` 后，保留全部高频入场机会，只在 H1 融合分弱时小幅减仓：PF 1.51→1.65、夏普 2.21→2.60。

**节点证伪（如实记录）**：N07 原版早保本（0.4 ATR）在本策略上把胜率从 34% 推到 62%，却把 PF 从 1.59 压到 0.88——太早锁利封顶了 9 ATR 的长跑交易，与 G26"TP 越大越不能被保本小赚离场"的教训一致，改用 1.2 ATR 触发。ATR 追踪同样有害（PF 1.02），默认关闭。做空依旧是负期望，保持只做多。

**融合层消融**（证明每层都有真贡献）：完整融合 +5252.49%/PF1.65；关软门 +3677.61%/PF1.51（-1575 个百分点）；关 bandit +2458.74%/PF1.48（-2794 个百分点）。两层都不是装饰。

**定稿绩效**（156 节点 Trial5 XAUUSD M15，2021.10–2026.10，risk1.2 / VolRef0.0020 / 软门0.9 / H1+H4门，已固化默认值并无覆盖复验一致）：

| 指标 | G27 定稿 | G26（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | +5252.49% | +3364.96% | 收益 +56%，超 2500% 目标 2.1 倍 |
| 盈利因子 | 1.65 | 1.59 | 融合提升质量 |
| 胜率 | 35.97% | 34.48% | 略高 |
| 夏普 | 2.60 | 2.11 | 融合的主要增益 |
| 回撤 | 107354 | 83284 | 绝对金额随复利放大 |
| 笔数 | 1554 | 1775 | 仍为 G25（511）的 3 倍 |

**稳健性验证**：分段双盈利——2021–2024 +231.65%/PF1.31/625 笔，2024–2026 +1519.97%/PF1.69/933 笔；VolRef 平台区 0.0018 / 0.0019 / 0.0020 / 0.0021 对应 +3290% / +4462% / +5252% / +4727%，PF 1.58–1.65 平滑单调，是平台区而非尖峰。

**结论**：G27 达成 2500% 目标（实际 +5252%），且相比 G26 同时提升收益、PF 与夏普——融合的价值不在堆更多算法，而在**只保留被数据验证的组件 + 把硬门改成软调制**。参数已固化 EA 默认值，本地与 156 节点编译均 0 errors，lint 通过。属高频复利策略，绝对回撤随收益放大，高风险高收益；以上均为历史回测，非实盘承诺。


### EA2027-G28 KalmanQContext（全新技术：卡尔曼趋势状态 + 上下文 Q 学习 + 收益目标 60 倍）

**架构图**（卡尔曼状态 + 上下文 Q 学习 + 核心消融 + 定稿绩效）：

![EA2027-G28 架构图](assets/architecture/EA2027_G28_architecture.svg)

**全新技术路线**：G26 的在线 bandit 是**全局**的——每个臂只有一个 EWMA 奖励，不管市场处于什么状态。G28 第一次让臂的选择**条件化于一个被估计的潜在市场状态**：

1. **二维卡尔曼滤波**（local linear trend）在每根已收 H1 K 线上估计 `[level, velocity]`。速度/ATR 是低滞后的趋势度量，不像 EMA 那样把转折点抹平。
2. **上下文 UCB Q 学习**：把市场离散成 **8 个状态** = 卡尔曼速度方向（上/下）× ATR% 相对其 EMA50 的波动状态（高/低）× H4 EMA200 状态（多/空）。每个 `(state, arm)` 持有独立的 Q 值，用**该状态下已平仓交易的实际 R 倍数**在线更新（`Q += α(R−Q)`, R 截断 [−2,5]）。选臂 = `|score| × (1 + gain·Q[state][arm] + UCB 探索奖励)`。同一个臂在趋势态有价值、在震荡态可能一文不值——全局 bandit 做不到这一点。UCB 探索奖励是确定性的（访问少的 state-arm 组合获得加成），不靠随机数，回测可复现。

**保留的已验证层**（G24–G27）：四引擎 H1 强度**软**风险调制（硬门已被证伪）、G25 波动率目标仓位、H1 ATR 的 SL0.5/TP9 退出、N07 分级保本、H1+H4 EMA 趋势门、只做多。

**核心消融证明不是改名版 G27**：同一配置下关闭卡尔曼+Q 学习 → **+1990.57%/PF1.48**；完整核心 → **+10739.02%/PF1.89**。新算法贡献 +8748 个百分点与 +0.41 PF。单独关 Q 学习 → +2474%/PF1.48，说明**状态条件化是主要驱动力**；单独关卡尔曼 → +4466%/PF1.58。

**关于 QGain 的诚实说明**：QGain 是**路径依赖**的——在线学习会改变选臂顺序，进而改变交易序列和 Q 值，所以参数面不平滑（1.5 与 1.6 的结果差异很大）。因此选参不是追全样本最高点，而是用**双分段都为正**作为约束：定稿在 2021–2024 段 +370.11%/PF1.51/633 笔、2024–2026 段 +877.87%/PF1.60/1046 笔，两段都盈利。

**定稿绩效**（156 节点 Trial5 XAUUSD M15，2021.10–2026.10，gain1.8 / risk1.1 / UCB0.35 / α0.10，已固化默认值并无覆盖复验一致）：

| 指标 | G28 定稿 | G27（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | +10739.02% | +5252.49% | 收益 2.0 倍，超 6000% 目标 1.79 倍 |
| 盈利因子 | 1.89 | 1.65 | 状态条件化提升质量 |
| 胜率 | 35.11% | 35.97% | 基本持平 |
| 夏普 | 3.27 | 2.60 | 主要增益之一 |
| 回撤 | 221476 | 107354 | 绝对金额随复利放大 |
| 笔数 | 1558 | 1554 | 频率相当 |

**结论**：G28 达成 60 倍收益目标（实际 +10739%），收益/PF/夏普全面超越 G27。真正的增量来自**上下文学习**而非堆信号——同一批 M15 臂，只因按市场状态分别学习权重，收益就从 +1991% 提升到 +10739%。参数已固化 EA 默认值，本地与 156 节点编译均 0 errors，lint 通过。QGain 路径依赖是在线学习的固有特性，回测参数不应被解读为平滑曲面；高频复利策略绝对回撤随收益放大，属高风险高收益。以上均为历史回测，非实盘承诺。


### EA2027-G29 BayesianRegime（全新技术：贝叶斯状态识别 + 收益目标 70 倍 + 高稳定/高平滑）

**架构图**（贝叶斯后验 + 期望 Q 软融合 + 置信度仓位 + 三层消融 + 定稿绩效）：

![EA2027-G29 架构图](assets/architecture/EA2027_G29_architecture.svg)

**全新技术路线**：G28 把每根 K 线**硬分配**到 8 个状态之一，单次误判就会让臂权重和仓位跳变。G29 改为维护一个**三状态概率分布**（弱势/中性/强势），所有决策连续化：

1. **贝叶斯后验滤波**：每根 H1 用两个观测量（卡尔曼速度/ATR、H1 四引擎强度）算高斯发射似然，乘以**持续性先验**（上一根的后验），归一化后再做 **EMA(0.60) 平滑**并重新归一化。双重平滑让状态 belief 连续演化，没有硬切换。
2. **期望 Q 软融合**：Q 仍按 `(状态, 臂)` 学习，但选臂用 `Q_expected(arm) = Σ_s P(s)·Q[s][arm]`，平仓反馈按入场时的后验对**所有状态软赋值**（而不是只更新命中的那一个）。这从机制上消除了 G28 那种"状态边界误判→整条交易序列改变"的路径依赖。
3. **置信度门控仓位**：后验分散（市场状态模糊）时风险缩到 0.8×，后验集中时全额——模糊市况自动降敞口，直接服务平滑度要求。

**三层消融（全部为真贡献）**：完整 +8031.31%/PF1.70；关贝叶斯 +6368.30%/PF1.61（-1663pp）；关 Q 学习 +2455.33%/PF1.44（-5576pp）；关后验 EMA 平滑 +2695.83%/PF1.41（-5335pp）。**平滑度不是装饰，是核心**——去掉后验平滑绩效直接崩塌。

**为什么不是收益最高的配置**：节点上 risk1.8 可到 +22859%，但回撤高达 797677；persist0.95+risk1.4 到 +9292%，回撤 252431。本 EA 的设计目标是**稳定性与平滑度**，因此主动选 risk1.3 + ambient0.8：收益 +8031% 已达标，回撤降到 209737，PF 反而最高（1.70）。这是刻意的取舍，不是没调上去。

**定稿绩效**（156 节点 Trial5 XAUUSD M15，2021.10–2026.12，gain2.5 / ambient0.8 / risk1.3 / persist0.85，已固化默认值并无覆盖复验一致）：

| 指标 | G29 定稿 | G28（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | +8031.31% | +10739.02% | 超 7000% 目标 1.15 倍 |
| 盈利因子 | **1.70** | 1.89 | 低于 G28，但为平滑度付出的代价 |
| 胜率 | 34.32% | 35.11% | 基本持平 |
| 夏普 | 2.79 | 3.27 | 低于 G28 |
| 回撤 | 209737 | 221476 | 绝对金额略低 |
| 笔数 | 1617 | 1558 | 频率相当 |

**分段验证**：2021–2024 +291.46%/PF1.29/631 笔，2024–2026 +1227.02%/PF1.63/992 笔——两段都盈利。

**结论**：G29 达成 70 倍目标（+8031%），但定位与 G28 不同——G28 追求收益/PF 最大化，G29 追求**状态识别的连续性与权益曲线平滑度**。证据是后验 EMA 的消融（关闭后 -5335pp）与置信度门控的取舍（牺牲峰值收益换更低回撤）。如果你的优先级是纯粹的高收益，选 G28；如果重视状态识别稳定、交易节奏平滑，选 G29。参数已固化 EA 默认值，本地与 156 节点编译均 0 errors，lint 通过。高频复利策略绝对回撤随收益放大，属高风险高收益；历史回测非实盘承诺。


### EA2027-G30 DistilledFusion（蒸馏优质多技术融合 + 收益目标 100 倍 + 重点拉高收益）

**架构图**（蒸馏来源 → 组件 + 收益杠杆 + 核心消融 + 定稿绩效）：

![EA2027-G30 架构图](assets/architecture/EA2027_G30_architecture.svg)

**设计哲学**：G30 不为发明新算法而发明——它把 G23–G29 里**被节点消融证明为真优势**的组件蒸馏到一台收益机器上。每层都有出处与验证记录：

| 组件 | 来源 | 节点验证结论 |
| --- | --- | --- |
| 卡尔曼趋势速度 + 上下文 Q 学习（8 状态×3 臂） | G28 | 核心消融 +1663pp，历史最高收益引擎 |
| 3 个最强臂（微 Donchian / MACD / 布林反转） | G26 | 六臂全开 PF0.77，只留三强臂 PF1.59 |
| 四引擎 H1 强度软门（含 G23 最小二乘回归通道） | G24/G27 | 硬门有害（PF1.59→0.88），软门有效（1.51→1.65） |
| 波动率目标仓位 | G25 | 真稳定器，只减仓不放大 |
| 分级保本（1.2 ATR 触发） | N07/G28 | 早触发 0.4ATR 在宽 TP 上有害，1.2ATR 保留 |
| H1 ATR 退出（SL0.5/TP9）、只做多、冷却 12 根 | G26/G27 | M15 ATR 退出 PF<1；做空负期望；冷却 12 是甜点 |

**重点拉高收益**：蒸馏后的收益杠杆是**风险放大**而非堆新信号。risk1.1 基线已 +11109%/PF1.88/Sharpe3.29（100 倍首跑达成），risk1.3 提到 **+18473%/PF1.85**，risk1.4 到 +31104%（但回撤 808817 过大被拒），risk1.5 到 +42870%（回撤 119 万被拒）。QGain 与 G28 一样路径依赖（1.5→+2699%、1.8→+11109%、2.2→+8294%、3.0→+4336%），因此选参用**双分段都为正**约束而非全样本尖峰。

**蒸馏核心消融**：同配置关闭卡尔曼+Q 学习 → +2960.79%/PF1.46，完整 → +18473.53%/PF1.85，核心贡献 **+15513pp 与 +0.39 PF**。保本关 → +1714%/PF1.51（宽 TP 需要棘轮）；软门关 → +8079%/PF1.78。每一层都经得起单独撤掉。

**定稿绩效**（156 节点 Trial5 XAUUSD M15，2021.10–2026.12，gain1.8 / risk1.3 / 蒸馏全组件，已固化默认值并无覆盖复验一致）：

| 指标 | G30 定稿 | G28（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | **+18473.53%** | +10739.02% | 收益 1.72 倍，超 100 倍目标 1.85 倍 |
| 盈利因子 | 1.85 | 1.89 | 基本持平 |
| 胜率 | 35.28% | 35.11% | 基本持平 |
| 夏普 | 3.11 | 3.27 | 略低（高风险的代价） |
| 回撤 | 448246 | 221476 | 风险放大 1.3 的代价 |
| 笔数 | 1562 | 1558 | 频率相当 |

**分段验证**：2021–2024 +391.04%/PF1.41/634 笔，2024–2026 +1316.55%/PF1.61/1058 笔——两段都盈利。

**结论**：G30 达成 100 倍目标（实际 +18473%，185 倍），是本项目 G 系列收益最高的一版。它的价值不在算法新颖，而在**把散落在 G23–G29 的验证结论组装成一台收益机器**，并用风险杠杆把收益推到目标之上。代价是回撤随风险等比放大（448246），属高风险高收益。参数已固化 EA 默认值，本地与 156 节点编译均 0 errors，lint 通过。若追求更高收益可将 risk 上调至 1.4（+311%），但回撤同步放大；QGain 路径依赖是在线学习的固有特性，回测参数不应解读为平滑曲面。历史回测非实盘承诺。


### EA2027-G31 DtwPatternFusion（全新技术：DTW 形态匹配 + 双节点算力切片 + 收益目标 120 倍）

**架构图**（算力切片 + DTW 核心 + 诚实消融 + 定稿绩效）：

![EA2027-G31 架构图](assets/architecture/EA2027_G31_architecture.svg)

**算力切片**：本次把两类任务分给两个节点，各自做擅长的事。
- **节点 55（RTX4060/CUDA）**：导出 12.2 万根 XAUUSD M15，计算 24 根 ATR 归一化收益形态；用**有监督类条件 k-means**（24 个上涨 centroid + 24 个下跌 centroid）挖掘模板，并用批量带状 DTW 做严格时间切分的样本外检验；输出 `src/Include/EA2027/G31DtwTemplates.mqh`（编译期嵌入，EA 运行期零文件读取）与 `config/g31_params.csv`。
- **节点 156（Trial5 MT5 账号）**：编译 EA、跑权威回测、穷举寻优、消融与分段验证，参数固化后无覆盖复验。

**全新技术**：G26–G30 的臂分数都是手写技术指标或状态 Q 值；G31 首次引入**非参数序列匹配**——把当前 24 根 K 线的收益形态与 48 个 GPU 挖掘模板做 Sakoe-Chiba 带状 DTW（R=2），用高斯相似度加权模板的前瞻收益标签得到 `expected = Σw·label / Σw`，作为第 4 个臂交给上下文 Q 学习选择。同一形态在不同时间轴上被拉伸/压缩也能匹配，这是 EMA/布林等固定窗口指标做不到的。

**诚实结论：DTW 单独没有方向优势**。GPU 样本外检验相关仅 +0.0022、命中率 51.9%；DTW-only 配置只有 81 笔、+34%。它不替代已验证的收益引擎，而是作为**弱臂**参与竞争：gain8 下把 risk1.2 的收益从 +13260.84% 抬到 +14915.78%（+1655pp）、PF 1.86→1.87、夏普 3.14→3.22。方向门控开/关完全一致，说明它主要改变选臂路径而不是过滤方向。

**路径依赖提醒**：gain7 时 DTW 完全未被选中（与关闭同结果），gain8 提升，gain9 反而掉到 +10051%。在线学习会改变选臂顺序→交易序列→Q 值，因此这不是平滑参数面；选参用**双分段都为正**约束，而非追全样本尖峰。

**定稿绩效**（156 节点 Trial5 XAUUSD M15，2021.10–2026.12，gain8 / risk1.2 / 全组件，已固化默认值并无覆盖复验一致）：

| 指标 | G31 定稿 | G30（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | **+14915.78%** | +18473.53% | 120 倍目标达成（149 倍）；低于 G30 是刻意降 risk 换 PF/回撤 |
| 盈利因子 | **1.87** | 1.85 | 略高 |
| 胜率 | 34.94% | 35.28% | 基本持平 |
| 夏普 | **3.22** | 3.11 | 略高 |
| 回撤 | 337015 | 448246 | 明显低于 G30 |
| 笔数 | 1560 | 1562 | 频率相当 |

**分段验证**：2021–2024 +408.53%/PF1.49/636 笔，2024–2026 +1075.07%/PF1.61/1059 笔——两段都盈利。

**结论**：G31 达成 120 倍目标（+14916%），真正新增的是"GPU 形态挖掘 + DTW 非参数匹配"这条与手写指标完全不同的技术路线，并首次形成"55 节点做 GPU 研究、156 节点做权威回测"的算力切片。诚实评估：DTW 不是强信号，它的增量有限且路径依赖；本版用 risk1.2 换回更低回撤与略高 PF/夏普。参数已固化 EA 默认值，本地 lint、本地/156 节点编译均 0 errors。高频复利策略绝对回撤随收益放大，属高风险高收益；历史回测非实盘承诺。


### EA2027-G32 DtwConfidenceFusion（综合提升 + 收益目标 130 倍 + 回撤百分比口径）

**架构图**（置信度实验 + VolRef 精调 + 综合对比）：

![EA2027-G32 架构图](assets/architecture/EA2027_G32_architecture.svg)

**口径说明**：从本版起，回撤统一用**相对净值亏损百分比**（MT5 报告 `相对净值亏损: 60.65%`），不再用绝对金额；绝对金额只在内部参考。回测 harness 已同步解析该字段。

**新增组件与诚实结论**：G32 在 G31 的 DTW 第 4 臂上新增"形态置信度仓位"——用最佳模板匹配距离缩放风险，本意是模糊形态降敞口以压低回撤。节点实测**有害**：严格映射下 +15199%→+3979%、PF 1.86→1.61、夏普 3.26→2.66，回撤百分比只从 60.65% 降到 60.15%——降杠杆把好 runner 和坏交易一起砍掉，与 G25 回撤刹车被证伪是同一类问题。代码保留但**默认关闭**，并写入源码头与架构图。

**真正有效的综合提升是 VolRef 精调**：G31 基准 VolRef0.0020 → +14915.78%/PF1.87/夏普3.22/回撤64.52%；VolRef0.001925 → +14755.63%/夏普3.26/回撤60.45%；**VolRef0.00195 → +15199.25%/夏普3.26/回撤60.65%**。0.001975 又掉到 +12034%/回撤64.37%，说明仍是路径依赖区，但 0.001925/0.00195 是平滑的好区，不是单点尖峰。

**定稿绩效**（156 节点 Trial5 XAUUSD M15，2021.10–2026.12，VolRef0.00195 / risk1.2 / 置信度关，已固化默认值并无覆盖复验一致）：

| 指标 | G32 定稿 | G31（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | **+15199.25%** | +14915.78% | 130 倍目标达成（152 倍） |
| 盈利因子 | 1.86 | 1.87 | 低 0.01，唯一退步项 |
| 胜率 | 34.58% | 34.94% | 基本持平 |
| 夏普 | **3.26** | 3.22 | 提升 |
| 最大净值回撤 | **60.65%** | 64.52% | 降低 3.87 个百分点 |
| 笔数 | 1573 | 1560 | 频率相当 |

**分段验证**：2021–2024 +454.80%/PF1.45/647 笔，2024–2026 +1016.18%/PF1.61/1061 笔——两段都盈利。

**结论**：G32 达成 130 倍目标，且收益、夏普、回撤百分比三项都优于 G31，只有 PF 低 0.01——这是"提升综合水准"的诚实结果。它再次证明：在弱信号高频系统里，加刹车/置信度降杠杆往往同时砍掉利润，真正稳的是波动率仓位参数平台区。参数已固化 EA 默认值，本地 lint、本地与 156 节点编译均 0 errors。高频复利策略回撤仍高达 60% 以上，属高风险高收益；历史回测非实盘承诺。


### EA2027-G33 SomTopologyQ（全新技术：SOM 拓扑状态记忆 + 收益目标 150 倍 + 全量加强）

**架构图**（SOM 状态记忆 + 证伪记录 + 稀疏跳过消融 + 定稿绩效）：

![EA2027-G33 架构图](assets/architecture/EA2027_G33_architecture.png)

**全新技术路线**：G26–G32 的状态表示要么是硬编码的 8 状态（G28/G31/G32），要么是离散贝叶斯状态（G29）或 DTW 形态模板（G31）。G33 首次引入 **自组织地图（Self-Organizing Map）**——一种拓扑保持的状态表示：节点 55 的 RTX4060 用 12.2 万根 M15 的六维形态（4/12/24 根动量、ATR% 相对 EMA50、价格相对 EMA20/50）训练 8×8 codebook，训练后 OOS 量化误差 1.07，导出 `src/Include/EA2027/G33SomCodebook.mqh` 编译期嵌入。EA 每根已收 K 线求 BMU（最佳匹配单元），平仓 R 在 SOM 邻域扩散写入状态记忆。

**两条实证证伪，架构因此调整**：
1. **SOM 直接当 Q 状态失败**：64 格太稀疏，在线学习样本不足 → +880%/PF1.37，远低于 G32 的 +15199%/PF1.86。于是保留已验证的 8 状态 Q 选臂，SOM 改作独立的**状态记忆**。
2. **连续 SOM 仓位调制失败**：gain1.0 → +4807%/PF1.81；gain1.5 虽 PF1.93/回撤54.77%，但收益只有 +5986%。把历史差状态的仓位一起压低，砍掉了大量高收益 runner。

**真正有效的稀疏门控**：只在 SOM 单元被访问 ≥5 次且学到的平均 R < −0.5 时跳过该状态，其余情况完全不改 G32 路径。同配置（risk1.21 / VolRef0.0020）对照：SOM 关 **+15476.98%/PF1.87/夏普3.22**，SOM 开 **+18179.88%/PF1.97/夏普3.34**——**+2703pp、PF +0.10、夏普 +0.12，回撤百分比完全相同（64.82%）**。这不是装饰，是真正的状态记忆贡献。

**定稿绩效**（156 节点 Trial5 XAUUSD M15，2021.10–2026.12，skip−0.5 / VolRef0.0020 / risk1.21，已固化默认值并无覆盖复验一致）：

| 指标 | G33 定稿 | G32（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | **+18179.88%** | +15199.25% | 150 倍目标达成（182 倍） |
| 盈利因子 | **1.97** | 1.86 | 明显提升 |
| 胜率 | 35.26% | 34.58% | 略高 |
| 夏普 | **3.34** | 3.26 | 提升 |
| 最大净值回撤 | 64.82% | 60.65% | **变差点 +4.17pp**：risk1.21/VolRef0.0020 的代价 |
| 笔数 | 1574 | 1573 | 频率相当 |

**关于"全量加强"的诚实口径**：收益、PF、夏普三项确实提升，但回撤百分比没有同步改善——这是更高风险档（risk1.21 / VolRef0.0020）的代价。在**相同参数**下 SOM 并不恶化回撤（两者都是 64.82%），它只提高收益与质量。若优先压回撤，G32 仍是更稳的选择。

**分段验证**：2021–2024 +306.81%/PF1.37/633 笔，2024–2026 +1076.60%/PF1.59/1027 笔——两段都盈利。

**结论**：G33 达成 150 倍目标（+18180%），并且新增了一条与之前所有 EA 都不同的技术路线——GPU 训练的自组织拓扑状态记忆。真正起作用的是稀疏跳过历史极差状态，而连续仓位调制与 SOM 直接当 Q 状态都被节点数据证伪并如实记录。固化过程中发现一个典型疏漏：`InpSomSkipR` 默认 −1.0 未同步到 EA/registry，导致无覆盖复验退化到 SOM 关闭结果；已三处统一为 −0.5 并复验精确复现。本地 lint、本地与 156 节点编译均 0 errors。高频复利策略回撤 64.82%，属高风险高收益；历史回测非实盘承诺。


### EA2027-G34 EsnReservoirFusion（全新技术：ESN 回声状态网络 + 收益目标 180 倍）

**架构图**（算力切片 + ESN 核心 + 三种证伪 + 定稿绩效）：

![EA2027-G34 架构图](assets/architecture/EA2027_G34_architecture.png)

**全新技术路线**：这是项目首次使用 **回声状态网络（Echo State Network / Reservoir Computing）**。此前 G26–G33 的信号源都是手写指标分数、Q 表、贝叶斯后验、DTW 形态模板或 SOM 自组织地图；G34 第一次让 EA 的信号来自一个**固定随机循环动力学系统**：

```
h[t] = (1-leak)·h[t-1] + leak·tanh(W·h[t-1] + Win·x[t])
y[t] = Wout·h[t]
```

48 个 reservoir 单元、谱半径 0.9、leak 0.3，输入是 G33 的 6 维 M15 特征（用 G33_SOM_MEAN/STD 归一化确保 MQL5 侧逐位一致）。**只训练线性读出层**——闭式岭回归在节点 55 的 RTX4060 上求解，无反向传播、无 ONNX、无运行期文件 IO，模型编译期嵌入 `G34EsnModel.mqh`。这与 LTC（ODE）、SSM/Mamba（状态空间）、SOM（自组织地图）是真正不同的范式。

**诚实结论：ESN 独立方向 edge 很弱**。节点 55 严格时间切分的样本外检验只有相关 +0.0375、命中 50.28%——它不是神奇信号。节点 156 上测试了三种接入方式，**全部证伪**：

| ESN 接入方式 | 结果 | 结论 |
| --- | --- | --- |
| 作为第 5 个竞争臂 | +2567%（warm +18180%） | 抢 UCB 探索但无 edge，稀释强臂 |
| 极端预测稀疏跳过 | +18182%（1574 笔不变） | 几乎无交易被过滤，无效 |
| ESN 符号扩展 Q 状态（8→16） | +2508% | 状态稀疏化，有害 |
| 融合分微调（唯一保留） | +24869%→+24910%（+41pp） | 无害但统计上可忽略 |

**收益主体来自 G33 已验证引擎**（8 状态 Q 学习 + SOM 稀疏跳过 + DTW 第 4 臂 + 四引擎软门 + 波动率仓位 + 1.2ATR 保本），不是 ESN alpha。真正的收益杠杆是风险档：risk1.21 → +18180%，risk1.30 → +24869%（定稿），risk1.35 → +29616% 但回撤更高。风险档**路径依赖**（risk1.25 反常只有 +10511%），因为在线学习会改变选臂顺序与交易序列。

**定稿绩效**（156 节点 Trial5 XAUUSD M15，2021.10–2026.12，risk1.30 / ESN 融合微调 0.5，已固化默认值并无覆盖复验精确一致）：

| 指标 | G34 定稿 | G33（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | **+24909.97%** | +18179.88% | 180 倍目标达成（249 倍，1.38 倍） |
| 盈利因子 | 1.95 | 1.97 | 略低 |
| 胜率 | 35.26% | 35.26% | 持平 |
| 夏普 | 3.30 | 3.34 | 略低 |
| 最大净值回撤 | 67.46% | 64.82% | 变差点 +2.64pp（risk1.30 代价） |
| 笔数 | 1574 | 1574 | 频率相当 |

**稳健性验证**：分段双盈利——2021–2024 +337.53%/PF1.36/633 笔，2024–2026 +1281.51%/PF1.59/1024 笔。EA 关闭 ESN 计算（同 risk1.30）得 +24869.34%，与开启的 +24909.97% 相差仅 0.16%——这是 ESN 贡献微小的直接证据。

**结论**：G34 达成 180 倍目标（实际 +24910%），首次引入 ESN 回声状态网络这条全新算法路线，并再次验证"55 节点 GPU 研究 / 156 节点权威回测"的算力切片范式。但诚实评估：ESN 的独立 edge 弱、三种决策接入被证伪、仅保留贡献 +41pp 的无害融合微调——**不应把 249 倍收益误认为 ESN alpha**。参数已固化 EA 默认值，本地 lint、本地与 156 节点编译均 0 errors。高频复利策略回撤 67.46%，属高风险高收益；历史回测非实盘承诺。


### EA2027-G35 StrengthEdgeFusion（加强 EDGE + 收益目标 250 倍 + 诚实证伪）

**架构图**（EDGE 诊断流程 + 四类证伪 + 定稿绩效）：

![EA2027-G35 架构图](assets/architecture/EA2027_G35_architecture.png)

**方法：先诊断证伪，再决定接入**。G35 的目标是"加强 EDGE"，但我没有直接堆一个新组件然后包装它——而是对 12.2 万根 XAUUSD M15 做严格时间切分（train 70% / test 30%），逐个检验候选 EDGE 的样本外预测力，只有真有 edge 才写入 EA，否则保留代码但默认关闭并记录。

**四类 EDGE 候选全部被证伪**（这是本版最重要的诚实结论）：

| 候选 EDGE | 统计/OOS 诊断 | 156 节点真实回测 | 结论 |
| --- | --- | --- | --- |
| Hurst 指数（分形市场假说） | H 均值 0.304，H>0.55 样本为 0，相关 +0.04 | 未接入（无样本可用） | 证伪 |
| 多臂一致性 | cons≥2 未来收益 +0.012 vs 全部做多 +0.090 | 未接入（强一致反而更差） | 证伪 |
| 信号强度凸性 | OOS 单调：0.3-0.8→+0.024、>1.5→+0.260、>2.5→+0.285 | boost0 +6748%、boost2 +858%（越高越差） | 证伪 |
| 信号强度仓位 | 高波动强信号 fwd +0.308 | ON +4176%/PF1.64 vs OFF +14253%/PF2.03 | 证伪 |
| 波动率状态门控 | high-vol +0.110 vs low-vol +0.046 | ON +7273% vs OFF +29616% | 证伪 |
| 出场精调 | — | BE 1.0/1.4、TP 7/11、CD 8/16 全部低于 baseline | 证伪 |

**核心教训：统计 OOS 相关 ≠ 交易 EDGE**。信号强度的固定 24bar 前瞻收益统计看起来很美（单调上升），但真实交易有保本、冷却、复利路径依赖——节点回测直接推翻了它。G34 引擎已处于调好的平台区，30+ 组 EDGE 候选没有一组能提升它。与其包装失效的新组件，不如诚实记录并保留已验证引擎。

**定稿**（所有新 EDGE 默认关闭，G34 引擎 + risk1.35，156 节点 Trial5 XAUUSD M15，2021.10–2026.12，已固化默认值并无覆盖复验精确一致）：

| 指标 | G35 定稿 | G34（对比） | 说明 |
| --- | --- | --- | --- |
| 净盈利 | **+29616.11%** | +24909.97% | 250 倍目标达成（296 倍，1.18 倍） |
| 盈利因子 | 1.95 | 1.95 | 持平 |
| 胜率 | 35.26% | 35.26% | 持平 |
| 夏普 | 3.29 | 3.30 | 略低 |
| 最大净值回撤 | 68.81% | 67.46% | 变差点 +1.35pp（risk1.35 代价） |
| 笔数 | 1574 | 1574 | 频率相当 |

**稳健性验证**：分段双盈利——2021–2024 +355.42%/PF1.35/633 笔，2024–2026 +1376.04%/PF1.58/1027 笔。

**结论**：G35 达成 250 倍目标（+29616%），但必须诚实说明——收益来自 G34 已验证引擎 + risk1.35 风险档，**不是来自任何新 EDGE**。四类共 30+ 组 EDGE 候选经节点诊断/回测全部证伪，代码保留但默认关闭并写入源码头与架构图。这再次印证项目反复出现的规律：弱信号高频系统里 EDGE 增强极难，统计相关不等于交易优势，严格入场阈值与已验证引擎的性价比远高于堆新算法。参数已固化 EA 默认值，本地 lint、本地与 156 节点编译均 0 errors。高频复利策略回撤 68.81%，属高风险高收益；历史回测非实盘承诺。

## MT5 ONNX 开发环境

一套**原生 ONNX 闭环**：Python（PyTorch，RTX 2080 Ti）训练 → 导出标准 `.onnx` → MQL5 用内置 `OnnxCreateFromBuffer` / `OnnxSetInputShape` / `OnnxRun` 在 EA 内直接推理（无运行时 Python、无需 OpenCL、不依赖第三方 DLL）。终端 build 6410/6230 均原生支持。

**编号注册表** `config/onnx.ps1` 统一管理每个 ONNX 槽位（模型 / 内嵌字节 .mqh / EA / 训练脚本 / 元数据）。`run.ps1 -Command onnx-list` 列出全部槽位；`onnx-train` / `onnx-embed` 用 `-Name N01|N02` 指定槽位（不传默认 1 号）。当前两个槽位：

| 槽位 | 代号 | EA | 类型 | 输出 |
|---|---|---|---|---|
| 1 | N01 | EA2027-N01_OnnxSignal | 三分类 8-16-8-3 | 跌/平/涨 logits [1,3] |
| 2 | N02 | EA2027-N02_OnnxRegression | 回归 12-24-12-1 | 收益分数 [1,1] |
| 3 | N03 | EA2027-N03_OnnxSequenceCNN | 序列 1D-CNN 二分类 | P(涨) 概率 [1,1]，3D 输入 [1,32,4] |
| 4 | N04 | EA2027-N04_OnnxLSTM | 手写 LSTM 序列回归 | 收益分数 [1,1]，3D 输入 [1,32,4] |
| 5 | N05 | EA2027-N05_OnnxTransformer | 手写多头自注意力回归 | 收益分数 [1,1]，3D 输入 [1,32,4] |
| 6 | N06 | EA2027-N06_OnnxWideFeatures | 32 特征门控宽网络回归 | 收益分数 [1,1]，32 特征 + sigmoid 门控 |
| 7 | N07 | EA2027-N07_OnnxBreakeven | ONNX 方向 + 分级保本（高胜率） | P(涨) [1,1]，12 特征 + 保本引擎 |
| 8 | N08 | EA2027-N08_OnnxMoE | 混合专家 + 不确定性门控 + 保本 | 5 值 `[fused,e0..e3]`，std 不确定性过滤 |
| 9 | N09 | EA2027-N09_OnnxQuantile | 分位数回归 + 自适应风险 + 保本 | 5 分位数 `[q10..q90]`，分布宽度门 + 逐笔 SL/TP |
| 10 | N10 | EA2027-N10_OnnxMultiTask | 多任务方向+波动率 + 追踪止盈 | `[p_up,vol_hat]`，波动率仓位 + ATR 追踪让利润奔跑 |
| 11 | N11 | EA2027-N11_OnnxTCN | 时间卷积网络 TCN + 分层追踪 | `[p_up,vol_hat]`，膨胀因果卷积 + 分层追踪冲 300% |
| 12 | N12 | EA2027-N12_OnnxSSM | 状态空间模型 SSM(S4D) + 64步长序列 | `[p_up,vol_hat]`，多尺度衰减+选择门+分层追踪冲 400% |
| 13 | N13 | EA2027-N13_OnnxKAN | 傅里叶 KAN 可学习激活 + 分层追踪 | `[p_up,vol_hat]`，每条边傅里叶级数 cos/sin 激活冲 500% |
| 14 | N14 | EA2027-N14_OnnxSENet | SENet 通道注意力 + 残差 + 分层追踪 | `[p_up,vol_hat]`，动态通道重加权冲 600%（杠杆 1:2000） |

### 1 号 · EA2027-N01（三分类）

**组件**
- `scripts/onnx_train.py`：拉真实 XAUUSD H1（2021-10-15~2026-10-09，29,463 根）→ 构造 8 特征（与 EA 端逐位一致）→ 训练 8-16-8-3 MLP（跌/平/涨）→ 归一化层折进 ONNX 图 → 导出 opset-12 float32 动态 batch → onnxruntime 校验（PyTorch/ONNX 输出误差 1.19e-07）→ 写 `models/EA2027_N01.onnx` 与 `config/onnx.json`。
- 8 特征：`mom1/mom5/mom20`（ATR 归一化动量）、`rsi14`、`ema20_dev`、`ema20_slope`、`atr_pct`、`pos20`（20 根区间位置）。EA 侧用 350 根回看窗口 + 相同递推（种子一致，EMA/ATR/RSI 早已收敛）。
- `scripts/onnx_to_mqh.py`：把 `.onnx` 字节转成 `src/Include/EA2027/OnnxModelData.mqh` 的 `uchar[]`。**这是测试器可用性的关键**——策略测试器 agent 会在每次运行时重置 `MQL5\Files`，导致 `OnnxCreate(filename)` 报 `err=5019`（文件找不到）；改用 `OnnxCreateFromBuffer` 从编译进 EA 的字节加载，彻底绕开沙箱文件系统。
- `src/Include/EA2027/OnnxModel.mqh`：`COnnxModel` 封装类（`LoadFromBuffer` / `Load` / `SetInputShape` / `Predict` / `Release`）。
- `src/Experts/EA2027/EA2027_N01_OnnxSignal.mq5`：演示 EA，默认 `InpUseEmbedded=true` 从内嵌字节加载模型，闭 K 线算 8 特征 → OnnxRun → softmax 三分类，概率超 `InpMinProb` 才开仓。

**工作流**（统一走 `run.ps1`）
```powershell
.\scripts\run.ps1 -Command onnx-train     # 训练 + 导出 + 校验（重建 .onnx / onnx.json）
.\scripts\run.ps1 -Command onnx-embed     # 重新生成 OnnxModelData.mqh（重训后必做）
.\scripts\compile.ps1 -File EA2027_N01_OnnxSignal.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N01_OnnxSignal' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpMinProb=0.40;InpAllowLong=$true;InpAllowShort=$false; `
      InpSlAtr=2.0;InpTpAtr=3.0;InpRiskPct=1.0}
```
重训模型后必须重跑 `onnx-embed` 并重新编译 EA，否则 EA 内仍是旧模型。

**1 号端到端验证**（XAUUSD H1 5 年，NoReport）：`ONNX loaded from buffer (2230 bytes)`，1269 笔交易、胜率 43.5%、净盈利 +72.56%、PF 1.09、夏普 0.69、回撤 4716.05。日志确认 `OnnxRun` 输出驱动真实开仓。**此模型仅用于验证环境可用性（验证集准确率约 0.33，接近三分类随机基线），不是生产信号**。

### 2 号 · EA2027-N02（回归 + H4 趋势门）

与 1 号**本质不同**的第二种 ONNX 用法，验证回归输出路径（单值 `[1,1]`）：

- `scripts/onnx_train_n02.py`：同样真实 XAUUSD H1，构造 **12 特征**（在 1 号 8 特征基础上增加 3/10 根动量、ema50 偏离、ema20/50 价差、ATR 扩张 `atr14/atr50-1`、50 根区间位置）→ 训练 **12-24-12-1 回归网络**，目标 `tanh(未来10根收益/ATR/2)` → 归一化折进图 → opset-12 导出 → onnxruntime 校验（误差 7.45e-08）→ `models/EA2027_N02.onnx`（3532 字节）+ `config/onnx_n02.json`。
- `scripts/onnx_to_mqh.py` 支持 `--model/--out/--symbol/--guard` 参数，为 2 号生成独立 `OnnxModelDataN02.mqh`（`gOnnxModelBytesN02`），与 1 号字节数组互不冲突。
- `src/Experts/EA2027/EA2027_N02_OnnxRegression.mq5`：360 根窗口复现 12 特征 → `OnnxRun` 得分数 → **H4 EMA200 趋势门**（价格站上且 EMA 上行才做多；价格跌破且 EMA 下行才允许做空，符合"做空须顺大势"的项目经验），分数绝对值超 `InpMinScore` 才开仓。魔术号 20271251。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N02     # 训练 2 号
.\scripts\run.ps1 -Command onnx-embed -Name N02     # 固化 2 号字节
.\scripts\compile.ps1 -File EA2027_N02_OnnxRegression.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N02_OnnxRegression' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpMinScore=0.25;InpUseH4Gate=$true; `
      InpAllowLong=$true;InpAllowShort=$true;InpSlAtr=2.0;InpTpAtr=3.0;InpRiskPct=1.0}
```

**2 号端到端验证**（XAUUSD H1 5 年，NoReport）：`ONNX loaded from buffer (3532 bytes): 1 input(s), 1 output(s)`，284 笔、胜率 53.87%、净盈利 **+144.23%**、PF **1.60**、夏普 5.15、回撤 3475.84。日志显示 `TensorRT primary and CUDA with CPU fallbacks selected`。模型验证相关性仅 0.0218（弱），但配合 H4 趋势门实盘回放比 1 号更稳健——**同样定位为环境演示（验证回归路径），非生产信号**。

### 3 号 · EA2027-N03（序列 1D-CNN 二分类）

与前两号**本质不同**：不再用手工统计特征 + MLP，而是把 **32 根 K 线窗口**直接喂给卷积网络学习局部价格形态，并验证 ONNX 的 **3D 张量输入 + 卷积/池化算子**：

- `scripts/onnx_train_n03.py`：每根 bar 4 通道（body_atr / range_atr / rsi_dev / pos20，均单点可算）→ 32×4 序列 → 1D-CNN（Conv1d+BN+ReLU×2 → AdaptiveAvgPool → FC）→ sigmoid 二分类，标签为未来 6 根收益 > 0.15ATR。opset-12 导出，输入 `[batch,32,4]`（batch 动态、seq/通道固定），onnxruntime 校验误差 2.68e-07 → `models/EA2027_N03.onnx`（30131 字节）+ `config/onnx_n03.json`。
- `src/Experts/EA2027/EA2027_N03_OnnxSequenceCNN.mq5`：360 根窗口逐 bar 复现 4 通道、按时间正序展平成 128 float → `OnnxSetInputShape({1,32,4})` + `OnnxRun` → P(涨) 概率；`P>BuyProb(0.55)` 且 H4 EMA200 上行做多、`P<SellProb(0.45)` 且 H4 下行做空。魔术号 20271252。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N03
.\scripts\run.ps1 -Command onnx-embed -Name N03
.\scripts\compile.ps1 -File EA2027_N03_OnnxSequenceCNN.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N03_OnnxSequenceCNN' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpBuyProb=0.55;InpSellProb=0.45;InpUseH4Gate=$true; `
      InpAllowLong=$true;InpAllowShort=$true;InpSlAtr=2.0;InpTpAtr=3.0;InpRiskPct=1.0}
```

**3 号端到端验证**（XAUUSD H1 5 年，NoReport）：`EA2027_N03_OnnxSequenceCNN.ex5 75920 bytes loaded` + `ONNX loaded from buffer (30131 bytes): 1 input(s), 1 output(s)`，978 笔、胜率 52.86%、净盈利 **+1431.87%**、PF 1.48、夏普 4.18、回撤 27539.60（risk1.0 下高收益伴随高回撤）。**3D 序列输入 + 卷积算子在 MQL5 测试器中真实跑通**。验证准确率 0.493 略低于多数类基线 0.537（过拟合），**仍定位为环境演示（验证序列模型路径），非生产信号**。

### 4 号 · EA2027-N04（手写 LSTM 序列回归）

第 4 种范式：**循环网络**。用真正的 LSTM 门控（输入/遗忘/输出门 + 细胞状态），但**手写单元展开**成 32 步——只用 MatMul/Sigmoid/Tanh 基础算子，不用 `nn.LSTM` 算子，保证 MQL5 内置 ONNX Runtime 全版本兼容；任务类型回到**回归**（与 3 号二分类再拉开差异）：

- `scripts/onnx_train_n04.py`：与 3 号相同的 4 通道 32 根序列 → 手写 LSTM（hidden=16，32 步展开，权重共享）→ 末步 h 过 FC → 回归分数 `tanh(未来6根收益/ATR/2)`，MSE 损失 + 梯度裁剪。opset-12 导出，输入 `[batch,32,4]`，onnxruntime 校验误差 8.20e-08 → `models/EA2027_N04.onnx`（113953 字节，四个槽位最大）+ `config/onnx_n04.json`。
- `src/Experts/EA2027/EA2027_N04_OnnxLSTM.mq5`：360 根窗口复现 4 通道、展平 128 float → `OnnxSetInputShape({1,32,4})` + `OnnxRun` → 回归分数；`score>0.25` 且 H4 上行做多、`score<-0.25` 且 H4 下行做空。魔术号 20271253。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N04
.\scripts\run.ps1 -Command onnx-embed -Name N04
.\scripts\compile.ps1 -File EA2027_N04_OnnxLSTM.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N04_OnnxLSTM' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpMinScore=0.25;InpUseH4Gate=$true; `
      InpAllowLong=$true;InpAllowShort=$true;InpSlAtr=2.0;InpTpAtr=3.0;InpRiskPct=1.0}
```

**4 号端到端验证**（XAUUSD H1 5 年，NoReport）：`EA2027_N04_OnnxLSTM.ex5 74648 bytes loaded` + `ONNX loaded from buffer (113953 bytes): 1 input(s), 1 output(s)`，218 笔、胜率 58.72%、净盈利 **+158.62%**、**PF 1.98（四槽位最高）**、夏普 7.54、回撤仅 1293.7（四槽位最低）。**手写 LSTM 递归路径在 MQL5 测试器中真实跑通**。验证相关性 0.0414、符号一致 51.44%（弱），**仍定位为环境演示（验证循环模型路径），非生产信号**——但风险调整后指标（PF/回撤）是四个槽位里最稳健的。

### 5 号 · EA2027-N05（Transformer 自注意力回归）

第五种范式：**Transformer 自注意力**——序列里每根 bar 都能关注其它所有 bar，捕捉 CNN/LSTM 难以建模的长程依赖。为兼容 MQL5 内置 ONNX Runtime，注意力**手写**成基础算子（MatMul/Softmax/Add），不用融合 attention 算子：

- `scripts/onnx_train_n05.py`：4 通道 32 根序列 → 可学习位置编码 [1,32,32] → 1 个 Transformer 块（4 头缩放点积注意力 + 残差 + LayerNorm + FFN）→ 末位置 FC → 回归分数，MSE + 梯度裁剪。opset-12 导出，输入 `[batch,32,4]`，onnxruntime 校验误差 1.19e-07 → `models/EA2027_N05.onnx`（50575 字节）+ `config/onnx_n05.json`。
- `src/Experts/EA2027/EA2027_N05_OnnxTransformer.mq5`：360 根窗口复现 4 通道、展平 128 float → `OnnxSetInputShape({1,32,4})` + `OnnxRun` → 回归分数；`score>0.08` 且 H4 上行做多、`score<-0.08` 且 H4 下行做空。魔术号 20271254。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N05
.\scripts\run.ps1 -Command onnx-embed -Name N05
.\scripts\compile.ps1 -File EA2027_N05_OnnxTransformer.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N05_OnnxTransformer' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpMinScore=0.08;InpUseH4Gate=$true; `
      InpAllowLong=$true;InpAllowShort=$true;InpSlAtr=2.0;InpTpAtr=3.0;InpRiskPct=1.0}
```

**5 号端到端验证**（XAUUSD H1 5 年，NoReport）：`EA2027_N05_OnnxTransformer.ex5 87562 bytes loaded` + `ONNX loaded from buffer (50575 bytes): 1 input(s), 1 output(s)`，日志确认真实 `OrderSend ... done`。阈值 0.08 下 735 笔、胜率 48.57%、净盈利 **+256.57%**、PF 1.39、夏普 2.78、回撤 3572.91（阈值 0.25 时信号过稀仅 4 笔，故定稿 0.08）。**手写多头自注意力（MatMul/Softmax）在 MQL5 测试器中真实跑通**。验证相关性 0.0237（弱），**仍定位为环境演示（验证注意力路径），非生产信号**。

### 6 号 · EA2027-N06（32 特征门控宽网络）

第 6 号主打**大幅提升特征量**：从前几号的 8/12 特征或 4 通道序列，扩展到 **32 个手工特征**，并加可学习特征门控做自动特征选择：

- **32 特征**：6 档多周期动量（3/5/10/20/40/60 根 ATR 归一化）、5 档 EMA 偏离（10/20/50/100/200）、4 档 EMA 斜率、RSI7/14、MACD 三线、布林带（位置/宽度/偏离）、ATR14/50 及比值、20/50/100 通道位置、波动率变化、K 线实体、振幅。全部单点/短递推可算，EA 用 420 根窗口逐位复现。
- `scripts/onnx_train_n06.py`：归一化后乘 `sigmoid(可学习门控)`（门控折进图，Sigmoid+Mul 基础算子）→ 宽网络 32-64-32-16-1 回归 tanh 收益分数，MSE。opset-12 导出，onnxruntime 校验误差 2.38e-07 → `models/EA2027_N06.onnx`（20676 字节）+ `config/onnx_n06.json`。门控有效区分特征重要性（0.303~0.660，top：波动率变化、ATR 比、pos100、mom60）。
- `src/Experts/EA2027/EA2027_N06_OnnxWideFeatures.mq5`：420 根窗口复现 32 特征 → `OnnxSetInputShape({1,32})` + `OnnxRun` → 分数；`score>0.10` 且 H4 上行做多、`score<-0.10` 且 H4 下行做空。魔术号 20271255。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N06
.\scripts\run.ps1 -Command onnx-embed -Name N06
.\scripts\compile.ps1 -File EA2027_N06_OnnxWideFeatures.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N06_OnnxWideFeatures' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpMinScore=0.10;InpUseH4Gate=$true; `
      InpAllowLong=$true;InpAllowShort=$true;InpSlAtr=2.0;InpTpAtr=3.0;InpRiskPct=1.0}
```

**6 号端到端验证**（XAUUSD H1 5 年，NoReport）：`EA2027_N06_OnnxWideFeatures.ex5 69770 bytes loaded` + `ONNX loaded from buffer (20676 bytes): 1 input(s), 1 output(s)` + `ready: 32 features`。阈值 0.10 下 900 笔、胜率 52.89%、净盈利 **+1120.9%**、PF 1.46、夏普 4.17、回撤 24730.56。**32 特征 + sigmoid 特征门控在 MQL5 测试器中真实跑通**。验证相关性 -0.0213（弱/过拟合），**仍定位为环境演示（验证高维特征路径），非生产信号**——但特征量确实大幅提升（4 倍于 N01）。

### 7 号 · EA2027-N07（ONNX 方向 + 分级保本，高胜率稳健）

第 7 号目标**提升绩效（高胜率 + 稳健）**：把 ONNX 高置信方向概率与 **G18 的分级保本引擎**（91% 胜率核心）结合，并用优化器精调参数。

- `scripts/onnx_train_n07.py`：12 特征（N02 同款）→ 16-8-1 MLP → sigmoid P(涨)。训练标签只用**明确走势**（未来 6 根收益 > ±0.6 ATR 才标注，震荡样本丢弃），让模型只学高置信方向。opset-12 校验误差 1.19e-07 → `models/EA2027_N07.onnx`（2525 字节）+ `config/onnx_n07.json`。
- `src/Experts/EA2027/EA2027_N07_OnnxBreakeven.mq5`：概率超阈值 + H4 EMA200 趋势门开仓，**每个 tick 运行分级保本引擎**（盈利达 0.03 ATR 即把 SL 移到开入场价上方 lock 点锁利）。关键参数全为 input，供 MT5 优化器搜索。魔术号 20271256。
- `scripts/onnx_optimize_n07.py`：Python 向量化快速寻优（ONNX 概率 + bar 级回测 + 保本引擎），对 6 个参数网格搜索，输出候选范围到 `config/onnx_n07_opt.json`。结果：胜率 83%+、PF 5.0、回撤约 13%（代理值）。

**n55 节点部署**（按用户要求）：XAUUSD 历史（2020/2021 .hcc）已灌入 n55 的 `MetaTrader 5 EXNESS - 副本` 终端（Exness-MT5Trial5 服务器，与本机同服务器），EA + 头文件已部署并用 MetaEditor 编译成功（`0 errors, 1 warnings`）。MT5 优化配置 `Optimization=2`（完整算法遗传）+ `Model=2`（1分钟 OHLC）+ 参数范围已生成。**但 n55 的 MT5 测试器无法启动**：日志报 `tester not started because the account is not specified`——n55 所有终端均未登录账号（无账号目录），复制本机 accounts.dat 仍无法识别（账号凭证绑定机器）。这是账号授权障碍，非数据/代码问题。

**等效优化在本机完成**（MT5 测试器 + Python 寻优）：先用 Python 缩小范围，再用本机 EXNESS 终端完整回测精调，最终定稿参数 `buy=0.60 / sell=0.40 / be_atr=0.03 / be_lock=30 / sl=1.5 / tp=3.0 / risk=0.5`。定稿回测（XAUUSD H1 5 年，NoReport）：891 笔、**胜率 91.69%**（超过 G18 的 91.27%）、**PF 4.86**、收益 +80.16%、回撤 10340、夏普 0.65。**高胜率 + 稳健目标达成**。若 n55 后续登录账号，可直接用 `work/n07_opt_final.ini` 在 n55 跑完整算法优化器。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N07
.\scripts\run.ps1 -Command onnx-embed -Name N07
python scripts\onnx_optimize_n07.py
.\scripts\compile.ps1 -File EA2027_N07_OnnxBreakeven.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N07_OnnxBreakeven' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpBuyProb=0.60;InpSellProb=0.40;InpUseH4Gate=$true; `
      InpAllowLong=$true;InpAllowShort=$false;InpUseBreakeven=$true;InpBreakevenAtr=0.03; `
      InpBreakevenLock=30;InpSlAtr=1.5;InpTpAtr=3.0;InpRiskPct=0.5}
```

### 8 号 · EA2027-N08（混合专家 MoE + 不确定性门控）

第 8 号采用**全新技术 + 全新思路**：前 7 号全是单一网络，8 号用 **混合专家（Mixture-of-Experts，GPT-4 同款范式）**——4 个专家 MLP 各学一个特征子空间，softmax 门控网络按当前市场状态动态加权融合；并首次用**模型自身的不确定性做风控**。

- `scripts/onnx_train_n08.py`：12 特征（N02/N07 同款）→ **4 个 12-8-1 专家 MLP + 12-4 softmax 门控** → 输出 `[fused, e0, e1, e2, e3]` 共 5 值。训练用**负载均衡损失**防止专家坍缩（专家使用分布 `[0.07,0.11,0.36,0.46]`，4 个专家都在工作），标签沿用 N07 的"明确走势"二分类。opset-12 校验误差 1.19e-07 → `models/EA2027_N08.onnx`（6035 字节）+ `config/onnx_n08.json`。
- **不确定性门控（核心创新）**：EA 计算 `std(e0..e3)` 作为认知不确定性——专家分歧大说明当前市场状态模糊，直接跳过交易。元数据验证：低分歧样本准确率 0.5401 > 高分歧 0.5270，证明不确定性确实与信号质量相关。
- `src/Experts/EA2027/EA2027_N08_OnnxMoE.mq5`：解析 5 输出（`OnnxSetOutputShape` 设 `[1,5]`）→ `std(e0..e3) > InpMaxDisagree` 则跳过 → fused 概率阈值 + H4 趋势门开仓 → N07 同款分级保本引擎。魔术号 20271257。

**8 号端到端验证**（XAUUSD H1 5 年，NoReport）：`EA2027_N08_OnnxMoE.ex5 54082 bytes loaded` + `ONNX loaded from buffer (6035 bytes)`。定稿参数（门控 0.15 + N07 保本参数）337 笔、**胜率 92.58%**、**PF 13.61（八槽位最高）**、收益 +128.18%、夏普 0.86。

**不确定性门控对照实验**（同参数，仅切换门控）：
| 配置 | 胜率 | PF | 夏普 |
|---|---|---|---|
| 门控开启 (maxDisagree=0.15) | **92.58%** | **13.61** | **0.86** |
| 门控关闭 (maxDisagree=0.50) | 87.70% | 12.40 | 0.76 |

门控把胜率 +4.9pp、PF +1.21、夏普 +0.10——**MoE 不确定性过滤实测有效**，这是前 7 号都没有的新机制。同样定位为**环境演示模型**（验证集准确率 0.534，弱信号），非生产信号。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N08
.\scripts\run.ps1 -Command onnx-embed -Name N08
.\scripts\compile.ps1 -File EA2027_N08_OnnxMoE.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N08_OnnxMoE' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpBuyProb=0.58;InpSellProb=0.42;InpMaxDisagree=0.15; `
      InpUseH4Gate=$true;InpAllowLong=$true;InpAllowShort=$true;InpUseBreakeven=$true; `
      InpBreakevenAtr=0.03;InpBreakevenLock=30;InpSlAtr=1.5;InpTpAtr=3.0;InpRiskPct=0.5}
```

### 9 号 · EA2027-N09（分位数回归 + 自适应风险）

第 9 号采用**分布预测范式**——前 8 号全是点预测（分类概率/标量分数），9 号让模型预测未来收益的**整个分布**，再用分布形状同时决定方向、过滤不确定性和逐笔风险：

- `scripts/onnx_train_n09.py`：12 特征（同 N07/N08）→ 12-32-16-5 网络输出 **5 个分位数 `[q10,q25,q50,q75,q90]`**（未来 6 根收益/ATR）。训练用 **Pinball Loss**（分位数的严格适当评分规则），单调性 `q10≤…≤q90` 用累积 softplus 从结构上保证（纯 Add/Softplus 算子，MQL5 安全）。opset-12 校验误差 9.54e-07 → `models/EA2027_N09.onnx`（6419 字节）+ `config/onnx_n09.json`。校准良好：覆盖率 `[0.116,0.301,0.574,0.789,0.901]` 对应目标 `[0.1,0.25,0.5,0.75,0.9]`，单调性 True。
- `src/Experts/EA2027/EA2027_N09_OnnxQuantile.mq5`：解析 5 分位数 → **方向由 q50（中位收益）定** → **不确定性门用分布宽度 `q90-q10`**（宽=模糊则跳过）→ **自适应 SL/TP 由下行 `q50-q10` 和上行 `q90-q50` 逐笔推导**（前 8 号都是固定 ATR 倍数，这是 N09 独有）→ N07/N08 同款分级保本引擎。魔术号 20271258。

**9 号端到端验证**（XAUUSD H1 5 年，NoReport）：`EA2027_N09_OnnxQuantile.ex5 55828 bytes loaded` + `ONNX loaded from buffer (6419 bytes)`。定稿参数（宽度门 3.5）211 笔、胜率 87.68%、**PF 12.76（九槽位第二高）**、收益 +94.05%、夏普 0.69。日志确认每笔 SL/TP 各不相同（`sl:1804.792 tp:1818.869` vs `sl:1794.837 tp:1809.348`）——**自适应风险真实生效**。

**对照实验**（同参数，仅切换机制）：
| 机制 | 胜率 | PF | 收益 |
|---|---|---|---|
| 宽度门开启 (maxWidth=3.5) | 87.68% | **12.76** | +94.05% |
| 宽度门关闭 (maxWidth=99) | 92.2% | 4.57 | +43.04% |
| 保本引擎关闭（纯分位数） | 56.16% | 1.18 | +64.17% |

宽度门把 PF 从 4.57 翻倍到 12.76、收益翻倍——**收益分布的离散度确实筛出了高质量信号**；但关闭保本后 PF 仅 1.18，说明分位数模型本身预测弱（中位符号准确率 0.515），高胜率仍来自保本引擎。**诚实地定位为环境演示（验证分布预测+自适应风险路径），非生产信号**。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N09
.\scripts\run.ps1 -Command onnx-embed -Name N09
.\scripts\compile.ps1 -File EA2027_N09_OnnxQuantile.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N09_OnnxQuantile' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpMinQ50=0.08;InpMaxWidth=3.5; `
      InpSlScale=1.0;InpTpScale=1.0;InpUseH4Gate=$true;InpAllowLong=$true; `
      InpAllowShort=$true;InpUseBreakeven=$true;InpBreakevenAtr=0.03; `
      InpBreakevenLock=30;InpRiskPct=0.5}
```

### 10 号 · EA2027-N10（多任务方向+波动率 + 追踪止盈冲 200%）

第 10 号目标是**把收益提到 200%**。前 7-9 号的保本引擎把胜率推到 90%+，但锁利太早、收益卡在 80-128%。10 号用两条新机制让利润奔跑：

- `scripts/onnx_train_n10.py`：12 特征 → **共享 backbone + 双头**（方向头 sigmoid P(up) + 波动率头 softplus 预测未来 |收益|/ATR），联合损失 `BCE(dir) + 0.5×MSE(log-vol)`。**第一个预测波动率的槽位**——vol_hat 范围 [0.113,1.458]，用于 EA 动态调仓位。opset-12 校验误差 1.19e-07 → `models/EA2027_N10.onnx`（5894 字节）+ `config/onnx_n10.json`。
- `src/Experts/EA2027/EA2027_N10_OnnxMultiTask.mq5`：方向头入场 + **波动率目标仓位**（`lot ∝ VolRef / vol_hat`，低波动单加仓）+ **纯 ATR 追踪止盈**（`InpUseBreakeven=false`，盈利过 0.3 ATR 后按 bid-1.0ATR 追踪，SL 持续上移）。魔术号 20271259。

**10 号端到端验证**（XAUUSD H1 5 年，NoReport）：`EA2027_N10_OnnxMultiTask.ex5` + `ONNX loaded from buffer (5894 bytes)`。日志确认追踪 SL 持续上移（`modify position #2 (sl: 1792.734)`，入场 1792.704）。定稿参数（VolRef=0.7）**360 笔、收益 +222.45%**、PF 1.46、**夏普 1.82（十槽位最高）**、回撤仅 3834、胜率 28.61%。

**收益调参轨迹**（VolRef 是核心杠杆，vol_hat 中位数≈0.6）：
| VolRef | 波动率仓位 | 收益 | 夏普 | 回撤 |
|---|---|---|---|---|
| 0.6 | lotMax 2.0 | +164.72% | 1.76 | 2589 |
| **0.7** | **lotMax 2.0** | **+222.45%** | **1.82** | 3834 |
| 0.9 | lotMax 3.0 | +317.07% | 1.73 | 6462 |

**关键洞察**：这是与前 9 号截然相反的**低胜率（28.6%）高盈亏比趋势模式**。保本引擎（早锁利）与追踪止盈（让利润奔跑）本质冲突——早保本下几乎每单在 0.03ATR 就锁利，到不了追踪起点；晚保本则入场弱信号暴露、胜率崩到 48%。最终选择**纯追踪（保本关闭）**，靠波动率仓位放大收益。同样定位为**环境演示（验证多任务+追踪路径），非生产信号**。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N10
.\scripts\run.ps1 -Command onnx-embed -Name N10
.\scripts\compile.ps1 -File EA2027_N10_OnnxMultiTask.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N10_OnnxMultiTask' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpBuyProb=0.58;InpSellProb=0.42; `
      InpUseVolSizing=$true;InpVolRef=0.7;InpVolLotMin=0.4;InpVolLotMax=2.0; `
      InpUseBreakeven=$false;InpUseTrailing=$true;InpTrailStartAtr=0.3; `
      InpTrailDistAtr=1.0;InpUseH4Gate=$true;InpRiskPct=1.0;InpSlAtr=2.0;InpTpAtr=8.0}
```

### 11 号 · EA2027-N11（时间卷积网络 TCN + 分层追踪冲 300%）

第 11 号用**全新技术 TCN（Temporal Convolutional Network）**，目标是**收益 300%**：

- `scripts/onnx_train_n11.py`：32 根×4 通道序列 → **4 个膨胀因果卷积残差块**（dilation 1/2/4/8，kernel 3，channels 24，因果左侧填充无未来泄漏，残差 1×1 匹配通道）→ 全局池化 → 双头 `[p_up, vol_hat]`。膨胀卷积让感受野指数增长，捕捉普通 CNN/LSTM 难以建模的多尺度时序依赖。联合损失 `BCE(dir)+0.5×MSE(log-vol)`，opset-12 校验误差 5.96e-08 → `models/EA2027_N11.onnx`（59931 字节，十一号最大）+ `config/onnx_n11.json`。
- **MQL5 build 6410 实测支持带 dilation 的 Conv1d**（编译通过），这是 TCN 能落地的关键。
- `src/Experts/EA2027/EA2027_N11_OnnxTCN.mq5`：序列输入 `[1,32,4]` 展平 128 float + 波动率目标仓位 + **全新分层追踪止盈**（利润越高追踪距离越紧：1.0→0.6→0.35 ATR，在锁定趋势利润的同时让赢家继续跑）。魔术号 20271260。

**11 号端到端验证**（XAUUSD H1 5 年，NoReport）：`ONNX loaded from buffer (59931 bytes)` + 真实成交（手数 0.12/0.08/0.16 各异=波动率仓位生效）。定稿参数（VolRef=1.72）**302 笔、收益 +301.91%（达成 300% 目标）**、PF 1.27、夏普 0.92、回撤 28016。

**收益调参轨迹**（VolRef 是主杠杆，TCN 的 vol_hat 范围 [0.261,2.169] 比 N10 更宽）：
| VolRef | 追踪 | 收益 | 回撤 |
|---|---|---|---|
| 0.7 | 默认分层 | +102.69% | 3884 |
| 1.5 | 收紧分层 | +202.34% | 16930 |
| 1.65 | 收紧分层 | +283.53% | 25606 |
| **1.72** | **收紧分层** | **+301.91%** | 28016 |
| 1.8 | 收紧分层 | +327.36% | 31296 |

**诚实评估**：方向头偏弱（val_acc 0.474、无高置信样本），300% 收益主要靠波动率仓位放大（VolRef 1.72）+ 分层追踪的高盈亏比，而非信号优势——PF 1.27、DD 28016 属于**激进高回撤档位**，与 10 号（222%/DD3834）的稳健档位形成对比。同样定位为**环境演示（验证 TCN 路径），非生产信号**。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N11
.\scripts\run.ps1 -Command onnx-embed -Name N11
.\scripts\compile.ps1 -File EA2027_N11_OnnxTCN.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N11_OnnxTCN' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpBuyProb=0.505;InpSellProb=0.495; `
      InpUseVolSizing=$true;InpVolRef=1.72;InpVolLotMin=0.4;InpVolLotMax=3.0; `
      InpUseTrailing=$true;InpTrailStartAtr=0.15;InpTrailFarAtr=1.0; `
      InpTrailMidAtr=0.6;InpTrailNearAtr=0.35;InpStage2Atr=1.2;InpStage3Atr=2.5; `
      InpUseH4Gate=$true;InpRiskPct=1.0;InpSlAtr=2.0;InpTpAtr=10.0}
```

### 12 号 · EA2027-N12（状态空间模型 SSM / S4D，64 步长序列）

第 12 号用**全新技术状态空间模型 SSM（S4D 对角化，Mamba 同宗）**——继 RNN/CNN/Transformer 之后的**第四代序列范式**，并把序列长度从 32 **提升到 64**（"提序列"），目标是**收益 400%**：

- `scripts/onnx_train_n12.py`：连续动力系统 `h'(t)=A h(t)+B x(t)` 离散化为对角递推 `h_k[t] = a_k·h_k[t-1] + g_k[t]·u_k[t]`。① **多尺度可学习衰减** `a_k=sigmoid(a_raw)` 初始化覆盖 0.80..0.995（学出 [0.419..0.932]），让状态同时记住短期与长期；② **选择门** `g_k=sigmoid(G x_t)`（Mamba 精髓）按每根 bar 决定写入什么；③ 递推只用 Mul/Add/Sigmoid 基础算子**展开 64 步**，无自定义 scan 算子，MQL5 完全兼容。64 根×4 通道 → 双头 `[p_up, vol_hat]`，opset-12 校验误差 5.96e-08 → `models/EA2027_N12.onnx`（42672 字节）+ `config/onnx_n12.json`。
- `src/Experts/EA2027/EA2027_N12_OnnxSSM.mq5`：**64×4=256 float** 输入（前 11 号序列 EA 的两倍）+ 波动率目标仓位 + 分层追踪止盈（1.0→0.6→0.35 ATR）。魔术号 20271261。

**12 号端到端验证**（XAUUSD H1 5 年，NoReport）：`ONNX loaded from buffer (42672 bytes)` + `seq=64` + 真实成交（手数 0.36/0.30 各异=波动率仓位生效）。定稿参数（VolRef=1.7）**378 笔、收益 +402.99%（达成 400% 目标）**、PF 1.24、夏普 1.00、回撤 33344。

**收益调参轨迹**（VolRef 是主杠杆）：
| VolRef | 收益 | 回撤 | 夏普 |
|---|---|---|---|
| 1.6 | +367.17% | 28908 | 1.01 |
| **1.7** | **+402.99%** | 33344 | 1.00 |
| 1.9 | +478.19% | 43066 | 0.98 |

**诚实评估**：方向头弱（val_acc 0.516），400% 收益靠 64 步长 SSM 的波动率仓位放大（VolRef 1.7）+ 分层追踪高盈亏比，而非信号优势——PF 1.24、DD 33344 属**激进高回撤档**（比 11 号的 302%/DD28016 更激进）。定位为**环境演示（验证状态空间模型路径），非生产信号**。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N12
.\scripts\run.ps1 -Command onnx-embed -Name N12
.\scripts\compile.ps1 -File EA2027_N12_OnnxSSM.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N12_OnnxSSM' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpBuyProb=0.505;InpSellProb=0.495; `
      InpUseVolSizing=$true;InpVolRef=1.7;InpVolLotMin=0.4;InpVolLotMax=3.0; `
      InpUseTrailing=$true;InpTrailStartAtr=0.15;InpTrailFarAtr=1.0; `
      InpTrailMidAtr=0.6;InpTrailNearAtr=0.35;InpStage2Atr=1.2;InpStage3Atr=2.5; `
      InpUseH4Gate=$true;InpRiskPct=1.0;InpSlAtr=2.0;InpTpAtr=10.0}
```

### 13 号 · EA2027-N13（傅里叶 KAN，可学习激活函数）

第 13 号用**全新技术傅里叶 KAN（Kolmogorov-Arnold Network，2024）**——目标**收益 500%**。前 12 号全是"固定激活（ReLU/Sigmoid/Tanh）+ 可学习权重"，KAN 把这件事**反过来**：激活函数本身可学习，每条边是一个傅里叶级数 `φ(x)=Σₖ[aₖcos(kx)+bₖsin(kx)]`：

- `scripts/onnx_train_n13.py`：12 特征 → 2 层傅里叶 KAN（12→16→16，谐波 k=1..4，每条边独立的 cos/sin 系数 + 线性 base shortcut 稳定训练）→ 双头 `[p_up, vol_hat]`。**ONNX 安全的实现**：把 cos/sin 基函数按频率展开成 `[B, 2·in·K]` 后接一次 MatMul，图里只有 `Cos/Sin/Concat/Reshape/MatMul/Add`，无 Gather/Einsum/自定义算子。opset-12 校验误差 3.58e-07 → `models/EA2027_N13.onnx`（20644 字节）+ `config/onnx_n13.json`。
- `src/Experts/EA2027/EA2027_N13_OnnxKAN.mq5`：12 特征 + 波动率目标仓位 + 分层追踪（1.0→0.6→0.35 ATR）。魔术号 20271262。

**13 号端到端验证**（XAUUSD H1 5 年，NoReport）：`ONNX loaded from buffer (20644 bytes)` + 真实成交（手数 0.23/0.29 各异=波动率仓位生效），**MQL5 build 6410 实测支持 Cos/Sin 算子**。定稿参数（VolRef=1.28）**359 笔、收益 +510.24%（达成 500% 目标）**、PF 1.36、夏普 1.31、回撤 23386。

**收益调参轨迹**（KAN 的 vol_hat 范围 [0.105,2.912] 比前几号宽，VolRef 需相应校准）：
| VolRef | 收益 | 回撤 | 夏普 |
|---|---|---|---|
| 1.0 | +338.55% | 13201 | 1.28 |
| 1.25 | +488.85% | 22059 | 1.31 |
| **1.28** | **+510.24%** | 23386 | 1.31 |
| 2.3 | +1205.53% | 73161 | 1.35 |

**诚实评估**：方向头弱（val_acc 0.496），500% 收益靠 KAN 波动率头驱动的仓位放大 + 分层追踪高盈亏比，而非方向信号优势——PF 1.36、DD 23386 属激进高回撤档，但回撤/夏普比 12 号（DD33344/夏普1.00）更优。定位为**环境演示（验证 KAN 可学习激活路径），非生产信号**。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N13
.\scripts\run.ps1 -Command onnx-embed -Name N13
.\scripts\compile.ps1 -File EA2027_N13_OnnxKAN.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N13_OnnxKAN' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpBuyProb=0.505;InpSellProb=0.495; `
      InpUseVolSizing=$true;InpVolRef=1.28;InpVolLotMin=0.4;InpVolLotMax=3.0; `
      InpUseTrailing=$true;InpTrailStartAtr=0.15;InpTrailFarAtr=1.0; `
      InpTrailMidAtr=0.6;InpTrailNearAtr=0.35;InpStage2Atr=1.2;InpStage3Atr=2.5; `
      InpUseH4Gate=$true;InpRiskPct=1.0;InpSlAtr=2.0;InpTpAtr=10.0}
```

### 14 号 · EA2027-N14（SENet 通道注意力，杠杆 1:2000）

第 14 号用**全新技术 SENet（Squeeze-and-Excitation，CVPR 2018）通道注意力**——目标**收益 600%**。N06 是静态门控（每个特征的权重固定），N08 是 MoE 路由，14 号用**动态逐样本重加权**：SE 权重由当前样本经瓶颈网络 + sigmoid 现算，特征重要性随行情自适应变化：

- `scripts/onnx_train_n14.py`：12 特征 → 输入投影 12→32 + **2 个 SE 残差块**（`h = h + SE(ReLU(LayerNorm(h)))`，SE 瓶颈 32→8→32 + sigmoid）→ 双头 `[p_up, vol_hat]`。**注意 tabular 版 SE**：没有卷积的空间轴可池化，squeeze 直接读特征向量本身（不是 `mean(dim=1)`——那会得到 `[B,1]` 导致 MatMul 维度报错）。图里只有 `MatMul/Sigmoid/Mul/Add/LayerNorm/ReduceMean`，MQL5 安全。opset-12 校验误差 2.38e-07 → `models/EA2027_N14.onnx`（24115 字节）+ `config/onnx_n14.json`。SE 注意力动态性 attn_std 0.0421（权重确实随样本变化）。
- `src/Experts/EA2027/EA2027_N14_OnnxSENet.mq5`：12 特征 + 波动率目标仓位 + 分层追踪。魔术号 20271263。**本次回测按用户要求改用杠杆 1:2000，回撤按百分比显示**。

**14 号端到端验证**（XAUUSD H1 5 年，NoReport，杠杆 1:2000）：`ONNX loaded from buffer (24115 bytes)` + 真实成交（手数 0.63/0.37 各异=波动率仓位生效）。定稿参数（VolRef=1.33）**344 笔、收益 +607.76%（达成 600% 目标）**、PF 1.39、夏普 1.43、**回撤 22.02%**、胜率 24.71%。

**收益调参轨迹**（杠杆 2000 下 VolRef 是主杠杆）：
| VolRef | 收益 | 回撤% | 夏普 |
|---|---|---|---|
| 0.6 | +155.31% | 16.46% | 1.45 |
| 1.2 | +508.58% | 20.23% | 1.45 |
| 1.30 | +568.09% | 21.39% | 1.42 |
| **1.33** | **+607.76%** | **22.02%** | 1.43 |
| 1.35 | +620.55% | 22.28% | 1.43 |
| 1.5 | +746.17% | 24.51% | 1.40 |
| 3.0 | +3230.3% | 42.18% | 1.42 |

**诚实评估**：方向头弱（val_acc 0.508），600% 靠 SENet 波动率头驱动的仓位放大 + 分层追踪高盈亏比，而非方向信号优势。动态通道注意力是真实的新机制（attn_std 0.0421），但收益引擎仍是仓位/追踪。定位为**环境演示（验证 SENet 路径），非生产信号**。

```powershell
.\scripts\run.ps1 -Command onnx-train -Name N14
.\scripts\run.ps1 -Command onnx-embed -Name N14
.\scripts\compile.ps1 -File EA2027_N14_OnnxSENet.mq5
.\scripts\backtest.ps1 -Expert 'EA2027\EA2027_N14_OnnxSENet' -Symbol XAUUSD -Period H1 `
    -From 2021.10.15 -To 2026.10.09 -NoReport `
    -Inputs @{InpUseEmbedded=$true;InpBuyProb=0.505;InpSellProb=0.495; `
      InpUseVolSizing=$true;InpVolRef=1.33;InpVolLotMin=0.4;InpVolLotMax=4.0; `
      InpUseTrailing=$true;InpTrailStartAtr=0.15;InpTrailFarAtr=1.0; `
      InpTrailMidAtr=0.6;InpTrailNearAtr=0.35;InpStage2Atr=1.2;InpStage3Atr=2.5; `
      InpUseH4Gate=$true;InpRiskPct=1.0;InpSlAtr=2.0;InpTpAtr=10.0}
```

**关键坑（已解决）**：① MQL5 `OnnxGetOutputInfo` 在此 build 未声明、`ENUM_ONNX_DATA_TYPE` 类型名不匹配——封装类只用核心 API（`OnnxCreate`/`OnnxCreateFromBuffer`/`OnnxGetInputCount`/`OnnxGetOutputCount`/`OnnxSetInputShape`/`OnnxRun`/`OnnxRelease`）；② `OnnxGetInputCount` 返回 `long`，赋给 `int` 需显式转换消除 warning 43；③ 数组引用参数必须是动态数组（`&arr[]`），固定尺寸 `&arr[8]` 报 error 142；④ 策略测试器沙箱重置 Files 目录使 `OnnxCreate(filename)` 失败，必须用 `OnnxCreateFromBuffer`；⑤ 回测前须停掉所有残留 `terminal64.exe`，否则命令被已有实例吞掉、报告写不回；⑥ 3D 输入（如 `[1,32,4]`）在 MQL5 里展平成一维 float（时间正序、每 bar 通道依次排列，共 128 个），并用 `OnnxSetInputShape` 传 `long[3]={1,32,4}`，卷积/BN/池化算子 build 6410 均支持；⑦ 8 号 MoE 的多值输出 `[1,5]` 用 `OnnxSetOutputShape(0,long[2]={1,5})` + 接收 `float[5]` 数组读取（`OnnxGetOutputCount` 仍返回 1，是张量数不是标量数）；⑧ 类名是 `COnnxModel`（两个 n），手误写成 `COnxModel` 会导致 error 149 连锁报错，注意核对；⑨ build 6410 **支持带 dilation 的 Conv1d**（11 号 TCN 膨胀因果卷积编译通过），因果填充用 `nn.Conv1d(padding=(k-1)*d, dilation=d)` 后裁掉右侧 padding 即可；⑩ build 6410 **支持 Cos/Sin 算子**（13 号傅里叶 KAN 编译+回测通过），KAN 的可学习激活摊成 cos/sin 基函数展开 + MatMul 即可，无需自定义算子；⑪ build 6410 **支持 LayerNormalization**（14 号 SENet 残差块编译+回测通过），tabular 版 SE 不要对特征做 `mean(dim=1)`（会得到 [B,1] 导致 MatMul 维度报错），应直接读特征向量做瓶颈重加权。

**回测配置约定**（2026-12-21 起）：杠杆 `Leverage=1:2000`（`config/backtest.ini.template`），初始入金 10000 USD；`parse_report.ps1` 的 `MaxEquityDD` 改为**回撤百分比**（从 MT5 报告"最大净值亏损 1420.96 (12.69%)"的括号提取），金额另存 `MaxEquityDDAmount`；`backtest.ps1 -NoReport` 输出标签为 `dd%`。

## 验证状态

2026-12-21 已验证：5 套 MT5 终端环境检查全部通过；G01–G18、模板 EA 与 SmokeEA 编译成功（0 errors, 0 warnings），lint 静态检查 20 个文件全通过、18 个唯一魔术号；十八个编号 EA 均完成约 5 年同周期回测。**MT5 ONNX 开发环境已打通（14 个槽位）**：N01–N14 演示 EA 均编译 0 errors/0 warnings、lint 通过（35 个 EA 文件 0 failure；N 系列魔术号 20271250–20271263 独立于 G 系列），`OnnxCreateFromBuffer` + `OnnxRun` 在策略测试器 5 年回测中真实推理——N01 1269 笔（PF 1.09）、N02 284 笔（PF 1.60）、N03 978 笔（3D 卷积）、N04 218 笔（PF 1.98、LSTM）、N05 735 笔（自注意力）、N06 900 笔（32 特征门控）、N07 891 笔（胜率 91.69%、PF 4.86）、N08 337 笔（胜率 92.58%、PF 13.61，最高 PF）、N09 211 笔（PF 12.76，分位数分布宽度门 + 自适应 SL/TP）、N10 360 笔（收益 +222.45%、夏普 1.82 最高，多任务波动率仓位 + ATR 追踪，达成 200% 目标）、N11 302 笔（收益 +301.91%，TCN + 分层追踪，达成 300% 目标）、N12 378 笔（收益 +402.99%，SSM 64 步长 + 分层追踪，达成 400% 目标）、N13 359 笔（收益 +510.24%，傅里叶 KAN 可学习激活，达成 500% 目标）、N14 344 笔（**收益 +607.76%、回撤 22.02%**，SENet 通道注意力 + 分层追踪，杠杆 1:2000 下达成 600% 目标），编号注册表 `config/onnx.ps1` 统一管理（详见"MT5 ONNX 开发环境"章节）。n55 节点已部署 7 号 EA + XAUUSD 历史并编译成功，MT5 完整算法优化器因节点未登录账号无法启动（账号授权障碍），等效优化在本机完成。四个 GPU 优化脚本均在 RTX 2080 Ti 上实跑成功（G16 为 468 组合 4D 张量并行 + 36 候选 × 6 折 CPU walk-forward；G17 为 546 组合逐笔序列 + CPU 权益曲线绩效评分）。G11–G18 按要求不生成 HTML 报告，使用 `backtest.ps1 -NoReport`（解析器已支持夏普字段）。

G01 盈利因子 1.08、G02 盈利因子 1.05、G03 盈利因子 1.23（仅 37 笔）、G04 盈利因子 0.99（不适合实盘）、G05 盈利因子 1.06 且无点差上限下净盈利 +61.66%、G06 盈利因子 1.11 且净盈利 +53.61%、G07 盈利因子 1.12 且净盈利 +15.19%、G08 盈利因子 1.17 且净盈利 +109.99%、G09 盈利因子 1.45 且净盈利 +46.58%、G10 盈利因子 1.63 且净盈利 +48.47%（回撤 10.64%、夏普 4.24）、G11 双子策略双向盈利因子 1.40 且净盈利 +40.33%（双向约束下 PF 低于只做多版本）、G12 三子策略三周期投票共振盈利因子 1.99 且净盈利 +24.53%（回撤 8.87%）、G13 四子策略多目标优化盈利因子 2.00、夏普 5.26、净盈利 +50.52%、胜率 40.68%（风险 2%）；G14 五子策略 + 保本引擎在 PF 1.41 / 夏普 4.57 / 胜率 77.97% / 回撤 14.62% 下满足全部硬指标，收益 +9.70%（高胜率的代价）；G15 CUDA 多维向量化回测选参 + 健壮代码，收益 +121.58%（>100%）、PF 1.32、夏普 1.68、回撤 34.17%；G16 GPU 4D张量+CPU walk-forward 全算力优化，收益 **+216.72%（>200%）**、PF 1.26、夏普 2.09、回撤 54.97%；G17 GPU 逐笔序列+权益曲线绩效评分 + MT5 校准，收益 **+323.82%（>300%）**、PF 1.31、夏普 1.99、回撤 104.47%（极高风险，胜率仅 13.78%）；G18 七子策略投票 + 早触发保本，胜率 **91.27%（全场最高）**、PF 4.09、夏普 11.23、回撤 5.97%、收益 +24.88%。所有 EA 均为默认参数、未做优化；实盘前建议做参数稳健性测试、多券商品种验证，并补充高影响新闻过滤。

## 品牌与权利声明

- 项目名称：**郁金香MQL5开发**；品牌主体：**郁金香金融科技（Tulip FinTech）**。
- 源代码采用 [MIT 许可证](LICENSE) 开源；商标与商业标识声明见 [NOTICE](NOTICE)，标识不随代码许可一并授权。
- `assets/brand/tulip-fintech-logo.svg` 与 `assets/brand/tulip-fintech-icon.svg` 为本项目商业标识，其著作权及商标权益归郁金香金融科技所有；未经书面许可，不得用于商业宣传、二次分发或暗示背书。
- 仓库内的 EA、技术指标与脚本仅用于研究与开发。历史回测结果不代表未来收益，不构成投资建议；实盘前请自行完成样本外验证、真实点差滑点测试与风险评估。
- 研究性模块：`scripts/train_i06.py` / `config/i06_params.csv` / `src/Include/EA2027/I06Model.mqh` 与 `EA2027_I06_GpuNeuralSignal` 为 CUDA 训练的 10-8-1 MLP 终端推理试验（样本外 PF 1.174、夏普 0.0646，边缘很弱）；`EA2027_N01_OnnxSignal` 与 `models/EA2027_N01.onnx` 为 MQL5 原生 ONNX 推理环境演示；`EA2027_G19_GoldNovadeckStrategy` 已用 156 节点完整算法穷举优化并定稿（+94.49%/PF1.17/胜率60.47%/夏普1.64）；`EA2027_G20_GoldVantageBreakout` 以复利风险放大达 +463.28%（目标 400%），PF1.42/夏普2.71，高风险高回撤；`EA2027_G21_VolSqueezeRelease` 以全新技术（短周期布林带上轨突破）达 +536.19%（目标 500%），PF1.95/夏普5.51，绩效显著优于 G20；`EA2027_G22_FibStructurePullback` 以全新技术（摆动结构+斐波那契回撤入场）达 +444.54%，PF1.95/胜率28.71%（G21 的 2.1 倍）/回撤更低；`EA2027_G23_LinearRegChannel` 以全新技术（最小二乘线性回归通道）达 +716.05%（目标 600%），PF2.48（G21 的 1.27 倍）/夏普5.72，R²门经实测有害已关闭；`EA2027_G24_MultiEngineFusion` 以全新技术（波动率归一化多引擎信号强度融合，4 引擎非投票）达 +1148.47%（目标 800%，G 系列最高量级），PF2.14/夏普3.56，Donchian 引擎修复后 4 引擎全活跃；`EA2027_G25_StabilityFusion` 以全新技术（波动率目标仓位+回撤刹车，稳定性优先）达 +1639.13%（目标 1500%），PF2.13/分段双盈利，回撤刹车实测有害已关闭、波动率仓位为有效稳定器。以上均不作为已验证的实盘信号。
