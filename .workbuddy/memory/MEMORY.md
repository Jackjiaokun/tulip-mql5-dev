# EA2027 项目长期约定

- 工作区根目录：`D:\2027ea`；EA 源码统一放 `src\Experts\EA2027\`，公共库放 `src\Include\EA2027\`，引入方式 `#include <EA2027/EAFramework.mqh>`。
- 终端切换只改 `config\env.ps1` 的 `$ActiveTerminal`；可用代号：exness / buddy / opencode / rose / prism。
- 编译与回测通过 `scripts\compile.ps1`、`scripts\backtest.ps1` 完成；不要直接改券商终端自带 MQL5 文件。
- PowerShell 5.1 环境：运行脚本需临时 `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force`；脚本文件保持 ASCII 内容以避免编码问题。
- MetaEditor 命令行注意：`/s` 只做语法检查；`/log` 日志中的 `result: 0 errors` 才是编译成功判据。
- 新增策略后必须在 `config\strategies.ps1` 登记标准回测参数；统一通过 `scripts\run.ps1 -Command ...` 调用 check/compile/backtest/all/report/lint/gpu。回测汇总固定输出到 `reports\summary.csv`（已加入 .gitignore 白名单）。
- 若要求"不生成 HTML 报告"，用 `scripts\backtest.ps1 -NoReport`：指标打印到控制台、临时 HTML 用后即删；并在 strategies.ps1 给该策略加 `NoReport=$true`，批量工具会自动跳过它（不进 summary.csv）。
- 黄金双向 EA 的要点：做空本身是负期望，必须让做空严格顺 H4 大势（H4 EMA200 明确下行且价格在其下方），否则双向会大幅拉低 PF；只做多反而 PF 最高。
- GPU 优化脚本（gpu_optimize_g0x.py）用 mt5.initialize 拉取历史后会残留一个 EXNESS 终端进程，占用配置导致下次回测"report file not found"；跑完 GPU 脚本须 Stop-Process 关掉该 EXNESS 终端（保留其它终端）。
- CUDA GPU 脚本：G08 为一维扫描，G15（gpu_optimize_g15.py）为 144 组合向量化回测引擎，G16（gpu_optimize_g16.py）为 4D 张量 `[nSL,nTP,CHUNK,H]` 全算力引擎（468 组合 + CPU numpy walk-forward 36 候选×6 折），输出 config/g16_params.csv。GPU 代理指标与 MT5 真实回测有差异，仅用于选参，最终绩效以 MT5 回测为准。
- Windows 后台 Bash 里 Python `multiprocessing` spawn 子进程 + 输出管道（tail）会死锁（CPU 时间不增长、卡几十分钟）；CPU 并行阶段改用 numpy 向量化在主进程串行跑，GPU 张量才是算力主力。barrier 代理模型在大 TP(6+ATR)/长 horizon 下几乎必触 TP→虚假 100% 胜率，须扣点差成本、按 TP 分层取候选、用 CPU walk-forward 而非 GPU total 排序。
- 自定义指标放 `src\Indicators\EA2027\`，编号 `EA2027-Ixx`（文件名用下划线 `EA2027_Ixx_`），注册表 `config/indicators.ps1`；工具链 `run.ps1 -Command new-indicator/compile-indicator/lint-indicator`，`lint.ps1 -All` 同时检查 EA 与指标。
- MQL5 没有 `ColorSet()` / `MathIsNaN()`：逐 bar 动态着色用 `INDICATOR_COLOR_INDEX` buffer（紧跟对应 DATA buffer），有效性判断用 `MathIsValidNumber()`，并显式写 `#property indicator_chart_window` 消除 warning 87。`CopyBuffer(...,0,0,...)` 物理内存最老在前，接收数组设 `ArraySetAsSeries(false)` 即时间正序。
- PowerShell 调子脚本传参用 hashtable splat（`@{Name=...}`），不要用 `$args` 数组 splat；数组中的 '-Name' 会被当成位置参数。
- MQL5 自定义指标内没有预定义 `Close[]`，面板需要缓存 OnCalculate 的 close 参数；`TimeToString` 只有 `TIME_DATE/TIME_MINUTES/TIME_SECONDS`，没有 `TIME_HOUR/TIME_TIME`。
- 指标要用 CUDA：走"离线 GPU 寻优（scripts/gpu_optimize_i03.py）→ 写 config/i03_params.csv + src/Include/EA2027/I03Params.mqh → 指标 `#include` 编译固化"，指标运行时不读文件；重跑 GPU 脚本后必须重新编译指标。sync.ps1 已同步 i03_params.csv 到终端/Common/Files/回测代理。
