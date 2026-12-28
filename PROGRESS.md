# PROGRESS.md — Agent Island 当前状态快照

> 动态台账，非追加日志。长期规则见 [AGENTS.md](AGENTS.md)，全局规范见 [../../RULES.md](../../RULES.md)。
> 更新: 2026-12-28 | 代码基线: c0c3084 | 工作树: dirty(README.md) | 活跃任务: 无

## 一、当前基线
- macOS 14+ 菜单栏工具，SwiftPM 零依赖，本机 Unix Socket 事件驱动。保留 NotchIsland 和 ~/.notch-island/ 路径，运行时无联网、轮询和遥测。
- 接收 11 款 Agent 事件，直接管理 Antigravity、Claude、Codex、Cursor、Gemini、Copilot、OpenCode 和 Pi。
- DSH、WorkBuddy、豆包工作各自独立下载 1.1.0 ZIP，按包内 INSTALL.md 操作。DSH 直连 Socket，另外两款使用共享探针。官方图标优先读取本机应用，离线资源见 [来源](Resources/AgentIcons/SOURCES.md)。
- 构建用 `sh install.sh build`，分发用 `SWIFTPM_FLAGS=--disable-sandbox sh ./package.sh`。主包保留安装助手、隐私与安全性入口及离线引导，详见 [安装指南](docs/installation.md)。

## 二、生效中决策与已知坑点
- 不采集对话正文，不等待事件回执，不猜测 Antigravity 审批。Codex 需要信任 Hook。手改 Pi 配置先保留备份。
- 断开单个 Agent 保留共享探针，菜单可显式修复或移除。不得清理旧导出目录、未知文件或用户备份。
- 切回前端自动消除已完成状态时，仅在宿主信息缺失或为辅助进程时走按 Agent 兜底，防止打开桌面端误清同款 Agent 的终端任务；点卡片延迟补拉窗口前检查当前前台，避免抢回用户已切换的焦点。
- 仅 ad-hoc 签名，未经 Apple 公证。首次打开需用户自行确认来源和系统授权。

## 三、下一步入口
- 重新构建安装后，实机验收豆包工作与 WorkBuddy 的前端自动消除已完成状态和点击卡片切回前台（含 macOS 14+ 真实窗口焦点切换与中途切应用保护）。
- 实机验收 Finder 解压升级、Gatekeeper 引导、菜单探针操作和三款外置插件加载、审批及图标。现有隔离测试使用模拟事件，见 [验证范围](docs/validation.md)。

## 四、近期里程碑
| 日期 | 提交 | 内容 |
| --- | --- | --- |
| 2026-12-28 | 本次提交 | 排查全部 11 款 Agent 的已完成状态消除与点卡片切回前台链路，修复豆包工作、WorkBuddy 及同类应用识别与激活缺陷。补齐终端与桌面任务隔离及延迟补拉防抢焦点保护，新增 Focus 专项回归测试。 |
| 2026-12-28 | c0c3084 | 拆分三个可选插件并补齐官方图标，修复恢复扫描取消、Codex 旧任务误补、工具参数泄漏、DSH 迟到事件、旧版 CLI 误删和探针软链问题。 |
| 2026-12-27 | 4a1e076 | 冻结完成及错误终态的本轮耗时。 |
| 2026-12-27 | ea7955e | 增加安装助手、隐私入口、DSH 0.4 兼容和两款桌面插件。 |

## 五、最近实测基线
| 检查项 | 日期 | 范围 | 命令 | 结果 |
| --- | --- | --- | --- | --- |
| 隔离门禁 | 2026-12-28 | 全量 | `SWIFTPM_FLAGS=--disable-sandbox ./check.sh` | Pi 最终隔离验证通过，耗时 68.79 秒。覆盖 11 款 Agent 焦点与状态消除回归、Hook、DSH、Pi、安装、四 ZIP 打包及性能，独立复核返工 1 次后通过。 |
| 打包回归 | 2026-12-28 | arm64 | `sh Tests/package.sh` | 四个 ZIP 连续两次哈希一致，主包不含三个外置插件。安装时检测权限和内容变化，恢复失败保留备份并报告路径。 |
