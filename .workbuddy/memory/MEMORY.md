# EA2027 项目长期约定

- 工作区根目录：`D:\2027ea`；EA 源码统一放 `src\Experts\EA2027\`，公共库放 `src\Include\EA2027\`，引入方式 `#include <EA2027/EAFramework.mqh>`。
- 终端切换只改 `config\env.ps1` 的 `$ActiveTerminal`；可用代号：exness / buddy / opencode / rose / prism。
- 编译与回测通过 `scripts\compile.ps1`、`scripts\backtest.ps1` 完成；不要直接改券商终端自带 MQL5 文件。
- PowerShell 5.1 环境：运行脚本需临时 `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force`；脚本文件保持 ASCII 内容以避免编码问题。
- MetaEditor 命令行注意：`/s` 只做语法检查；`/log` 日志中的 `result: 0 errors` 才是编译成功判据。
- 新增策略后必须在 `config\strategies.ps1` 登记标准回测参数；统一通过 `scripts\run.ps1 -Command ...` 调用 check/compile/backtest/all/report/lint/gpu。回测汇总固定输出到 `reports\summary.csv`（已加入 .gitignore 白名单）。
