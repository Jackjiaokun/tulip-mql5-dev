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
- CUDA GPU 脚本：G08 为一维扫描，G15（gpu_optimize_g15.py）为 144 组合向量化回测引擎（txXAUUSD H1，torch CUDA），输出 config/g15_params.csv。GPU 代理指标与 MT5 真实回测有差异，仅用于选参，最终绩效以 MT5 回测为准。
- 自定义指标放 `src\Indicators\EA2027\`，编号 `EA2027-Ixx`；MQL5 没有 `ColorSet()`，逐 bar 动态着色用 `INDICATOR_COLOR_INDEX` buffer（紧跟对应 DATA buffer），并显式写 `#property indicator_chart_window` 以消除 warning 87。
