# PROGRESS.md — Agent Island
更新: 2026-12-20 | 代码基线: b168872 | 工作树: clean | 活跃任务: 无
## 一、当前基线
macOS 14+，SwiftPM，无第三方依赖。原版 6217ed2 的同步审批和轮询已移除，本地 `~/Applications/Agent Island.app` 已重装并运行最新构建。
九种 Agent 内嵌矢量标识；展开时按 agy 会话 ID 只读查工作区目录名和聊天标题，不取正文。
新增 Pi 接入：`~/.pi/agent/extensions/agent-island.js` 被动订阅生命周期与工具事件，启动空会话不上报，扩展阻塞对话框记为待处理，子智能体折叠到父会话。
DSH 读取手动或生成的会话标题，跳过首条消息截断；按会话与请求编号追踪审批。全部 harness 同一轮重复终态不再刷新卡片；原生 hook 与 DSH 子智能体 Session 均归并到根父卡片。Recovery 已识别 Antigravity `PLANNER_RESPONSE` 终态。
## 二、生效中决策与已知坑点
Antigravity 无审批 Hook；已移除 tool_start 超时猜测“疑似等待审批”，仅真实 .pending/ask_question 触发待处理。
CLT 无 XCTest 和 SwiftUI State 宏，测试使用 Swift 断言。禁止探针等待回执和自动修改配置。
macOS 14 起忽略强制激活标志，回跳需验证前台并可回退到 NSWorkspace。Antigravity 按目录时间筛选，深层日志单独更新时可能漏记。
Codex 存量补录有界读取 rollout 头尾并按 `session_meta`/`turn_context` cwd 匹配存活进程。Codex 接入需在 Codex CLI 执行 `/hooks`，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks 允许探针（connect 与菜单提示，不自动写 `config.toml`）；桌面端新增信任后需重启生效。`Interrupt` 映射为结束，嵌套在 ChatGPT.app 的 Codex CLI 继续向上识别宿主。Codex 0.179 隔离实测接受全部 8 个事件（含 `Interrupt`），真实 Hook 字段与探针映射一致；ChatGPT 桌面端中的 ChatGPT 对话通道（`chatgpt` 源）不触发本地 `hooks.json`，仅本地 Codex 引擎会话触发。agy 的应用前台别名是 `Antigravity`/`antigravity`，focus 归档可命中。
Copilot PascalCase 是官方别名；当前注册原生 camelCase 事件名并补齐权限与错误事件。
## 三、下一步入口
若使用 DSH 桌面端，在插件管理器重载新版 `dsh-agent-island`；真实 agy 会话复核无误报审批、子智能体不提前关闭父卡片且重启不误补录。DSH 双会话运行/待审批仍待外部实机确认。
## 四、近期里程碑
- b168872 修正 Codex 信任入口提示：同时说明 Codex CLI `/hooks` 与 ChatGPT/Codex 桌面端 设置 > Hooks，补充隔离验证。
- 12759f8 修复 Codex 接入：补录有界头尾扫描与 `session_meta` cwd 锚定、注册 `Interrupt` 中断结束、纠正嵌套应用 CLI 宿主归属并提示 `/hooks` 信任。
- 新增 Pi Agent 支持：全局扩展 + 原生探针事件映射、接入/断开与图标。
- 3acb978 全 harness 子智能体归并父卡片、重复终态去重并移除 agy 4 秒猜测审批。
- ede58ad 签名包、显式登录项、可逆安装及跨探针验证。
## 五、最近实测基线
2026-12-18：新增 Pi Agent 扩展与探针映射；`SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 与 `sh Tests/install.sh` 全绿（含 `Tests/pi.mjs` 隔离回归）。
2026-12-20：修复 Codex 补录、中断映射与宿主归属（12759f8），修正桌面端信任入口提示（b168872），隔离 `codex app-server` 实测 `thread/start` 与 `turn/start` 可正常送达 Hook；`SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 与 `sh Tests/install.sh` 全绿，本机重装并接入 Codex 后用户确认可用。
