# 郁金香MQL5开发 · 架构与代码健壮性规范

> 品牌：郁金香金融科技（Tulip FinTech） · 库版本：`1.01-1221`

## 分层架构

```
┌─────────────────────────────────────────────────────────────┐
│  工具链层  scripts/*.ps1 + scripts/*.py                       │
│  env-check / sync / compile / backtest / lint / audit / run  │
├─────────────────────────────────────────────────────────────┤
│  策略层    src/Experts/EA2027/        EA2027-Gxx / Nxx      │
│  指标层    src/Indicators/EA2027/     EA2027-Ixx            │
│  脚本层    src/Scripts/EA2027/        探针 / 自检            │
├─────────────────────────────────────────────────────────────┤
│  护栏层    MathGuard / RiskGuard / IndicatorGuard           │
│  基线层    EAFramework / OnnxModel                          │
│  模型层    Ixx*.mqh 参数头 / OnnxModelData*.mqh 权重头       │
├─────────────────────────────────────────────────────────────┤
│  资产层    models/*.onnx · config/* · assets/brand/          │
└─────────────────────────────────────────────────────────────┘
```

**依赖方向始终向下**：策略/指标/脚本 → 护栏与基线 → 模型头；禁止反向依赖与跨层文件读取。

## 护栏库使用

| 头文件 | 作用 | 关键 API |
|---|---|---|
| `MathGuard.mqh` | 数值安全；`EAFramework` 已自动包含 | `EA_IsFinite` / `EA_Clamp` / `EA_SafeDiv` / `EA_TanhFast` / `EA_Sigmoid` / `EA_RoundStep` / `EA_FiniteFloatArray` |
| `EAFramework.mqh` | 交易与账户基线（全部既有签名保持不变） | `EA_SymbolReady` / `EA_SpreadOk` / `EA_NormalizeLot` / `EA_LotFromRisk` / `EA_ValidStops` / `EA_CountPositions` / `EA_DayStats` / `EA_EquityDrawdownPct` / `EA_RetcodeText` / `EA_Log` |
| `IndicatorGuard.mqh` | 指标句柄 RAII + 安全 CopyBuffer | `CIndicatorGuard::Track` / `Copy` / `CopyValue` / `ReleaseAll` |
| `RiskGuard.mqh` | 统一开仓前风控闸门 | `CEA_RiskGuard::Init` / `CanOpen` / `RecordLoss` / `RecordProfit` / `Status` |
| `OnnxModel.mqh` | ONNX 推理加固 | `COnnxModel::LoadFromBuffer` / `SetInputShape` / `Predict` / `Healthy` / `ResetFailures` |

新代码推荐骨架：

```mql5
#include <EA2027/EAFramework.mqh>
#include <EA2027/IndicatorGuard.mqh>
#include <EA2027/RiskGuard.mqh>

CIndicatorGuard g_ind("EA2027-XX");
CEA_RiskGuard   g_risk;

int OnInit()
{
   g_risk.Init("EA2027-XX", 5.0, 25.0, 1, 0, 0);
   int h = g_ind.Track(iMA(_Symbol, PERIOD_H1, 20, 0, MODE_EMA, PRICE_CLOSE), "EMA20");
   if(!g_ind.Valid(h)) return INIT_FAILED;
   return INIT_SUCCEEDED;
}
void OnDeinit(const int reason) { g_ind.ReleaseAll(); }
void OnTick()
{
   string reason;
   if(!g_risk.CanOpen(_Symbol, InpMagic, 0.01, reason)) return;
}
```

## 健壮性铁律（MQL5）

1. **数值**：没有 `MathIsNaN` / `MathTanH` / `ColorSet`；统一用 `MathIsValidNumber()`、`EA_TanhFast()`、`INDICATOR_COLOR_INDEX`。
2. **顺序**：`CopyBuffer` 物理内存最老在前；接收数组先 `ArraySetAsSeries(false)` 即时间正序。
3. **编译**：`static const int` 不能做数组维度；`input` 默认值不能引用常量（error 187）；MetaEditor `/s` 仅语法检查，成功判据是日志中 `result: 0 errors` 且生成 `.ex5`。
4. **ONNX**：策略测试器 agent 每次重置 `MQL5\Files`，`OnnxCreate(filename)` 不可靠，必须用 `OnnxCreateFromBuffer`；类名固定 `COnnxModel`；`OnnxGetInputCount` 返回 `long` 需强转；多值输出 `[1,N]` 用 `OnnxSetOutputShape`；MQL5 特征必须与 Python 训练逐位一致。
5. **沙箱**：EA 从 `FileOpen` 读 CSV 常得到空文件；参数一律固化进源码默认值或 `.mqh` 头文件，不依赖运行时读文件。
6. **风控**：回撤口径统一用相对净值亏损百分比；历史成交在测试器沙箱可能不可见，基于历史的检查必须优雅降级，不能把所有交易误拦。
7. **唯一性**：G 系列魔术号唯一；`TemplateEA.mq5` / `SmokeEA.mq5` 为脚手架例外。发现重复魔术号须修复（本次修正 `EA2027_N21_OnnxRFF` 由 `20271272` → `20271282`）。

## 工具链命令

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\scripts\run.ps1 -Command audit           # 架构体检（26 项检查）
.\scripts\run.ps1 -Command lint-all        # EA + 指标 + 公共库全量静态检查
.\scripts\run.ps1 -Command compile-all     # EA + 指标 + 脚本全量编译（0 error / warning 判据）
.\scripts\run.ps1 -Command compile-script -Name EA2027_GuardSelfTest
.\scripts\run.ps1 -Command check           # 终端环境自检
```

`compile.ps1` 编译前删除旧 `.ex5`，避免残留产物造成假成功；输出按文件统计警告数。
`lint.ps1` 区分 `FAIL`（阻塞）与 `WARN`（提示：缺 OnDeinit、直接 `OnnxCreate`、`FileOpen` 等）。
`audit.ps1` 检查目录完整性、品牌资产、版本宏一致性、include guard、禁用 API、魔术号唯一性、ONNX 注册表与工具链存在性。

## 验证基线（2026-12-22）

- `run.ps1 -Command audit`：26 项检查，0 失败。
- `run.ps1 -Command lint-all`：61 EA + 14 指标 + 42 公共库，0 失败。
- `compile.ps1 -Everything`：78 个源文件（EA + 指标 + 脚本），0 失败、0 警告。
- `EA2027_GuardSelfTest.mq5`：自检脚本，验证护栏库编译与运行时防御行为。
