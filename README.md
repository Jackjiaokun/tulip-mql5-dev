# EA2027 开发环境

一套围绕本机已有 MetaTrader 5 搭建的 EA（Expert Advisor）开发工作区：**源码在 `D:\2027ea`，编译/同步/回测全部脚本化**。默认绑定 `D:\MetaTrader 5 EXNESS`。

## 目录结构

```
D:\2027ea
├─ config\env.ps1              终端映射与当前终端（切换终端只改这里）
├─ config\backtest.ini.template 回测配置模板
├─ scripts\
│   ├─ env-check.ps1           环境自检
│   ├─ new-ea.ps1              从模板创建新 EA
│   ├─ sync.ps1                源码同步到终端数据目录
│   ├─ compile.ps1             调用 MetaEditor 编译（自动先同步）
│   └─ backtest.ps1            生成 ini 并启动策略测试器
├─ src\Experts\EA2027\         EA 源码（.mq5）
├─ src\Include\EA2027\         公共库（.mqh）
├─ src\Indicators\EA2027\      自定义指标
├─ src\Scripts\EA2027\         自定义脚本
├─ reports\                    回测报告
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

## 黄金 EA：GoldTrendPullbackEA

策略逻辑：H1 用 EMA50/EMA200 + ADX(14) 判定趋势方向与强度；M15 等待价格回踩 EMA20 并收出反向信号 K 线入场；ATR(14) 计算止损止盈；支持移动止损、保本、点差过滤、交易时段过滤、每日最大亏损与每日最大笔数限制。

```powershell
# 编译
.\scripts\compile.ps1 -File GoldTrendPullbackEA.mq5

# 回测（先生成配置，再正式运行）
.\scripts\backtest.ps1 -Expert 'EA2027\GoldTrendPullbackEA' -Symbol XAUUSD -Period M15 `
    -From 2025.01.01 -To 2025.12.31 -Inputs @{InpRiskPct=0.5;InpMaxSpreadPoints=250} -DryRun
.\scripts\backtest.ps1 -Expert 'EA2027\GoldTrendPullbackEA' -Symbol XAUUSD -Period M15 `
    -From 2025.01.01 -To 2025.12.31 -Inputs @{InpRiskPct=0.5;InpMaxSpreadPoints=250}
```

适用品种：`XAUUSD` 及含 `XAU` / `GOLD` 的券商变体（由 `InpSymbolWhitelist` 控制）。默认交易时段 7:00–21:00（券商时间），可按需关闭。

## 验证状态

2026-12-20 已验证：5 套 MT5 终端环境检查全部通过；模板 EA、SmokeEA 与 GoldTrendPullbackEA 编译成功（0 errors, 0 warnings）。

GoldTrendPullbackEA 冒烟回测（XAUUSD / M15 / 2025-01-01 至 2025-03-31 / 初始入金 10,000 / 历史质量 98%）：
- 净盈利 **498.54**（+4.99%），盈利因子 **1.31**，预期收益 4.15
- 最大净值回撤 **453.33（4.26%）**，夏普比率 4.47
- 交易 120 笔，胜率 66.67%（买入 115 / 卖出 5）
- 报告：`reports\EA2027_GoldTrendPullbackEA_XAUUSD_M15_20261220_200415.htm`

该结果仅用于验证 EA 可运行，未做参数优化；样本内买入占比明显偏高，实盘前建议做更长周期与不同券商品种的稳健性测试。
