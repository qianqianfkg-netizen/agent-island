# PROGRESS.md — Agent Island 当前状态快照

> 动态台账，非追加日志。长期规则见 [AGENTS.md](AGENTS.md)，全局规范见 [../../RULES.md](../../RULES.md)。
> 更新: 2026-12-27 | 代码基线: 89efea8 | 工作树: clean | 活跃任务: 无

## 一、当前基线
- macOS 14+ 原生菜单栏状态岛，SwiftPM 零依赖、Unix Socket 事件驱动，无轮询/联网/遥测；二进制名 `NotchIsland`、状态目录 `~/.notch-island/` 不变。
- 支持 9 种 Agent；Pi 全局扩展被动订阅生命周期/工具事件，空会话不上报，子智能体折叠到父会话，RPC 后台完成默认静音并单次归档。
- 六类原生探针不透传提示词/正文/`title/_title/summary`，仅保留 Antigravity/Pi 显式会话名、固定状态白名单与安全摘要。
- 已移除原版同步审批、超时猜审批与轮询；Codex `PermissionRequest` 不判待审批，仅 `request_user_input` 阻塞问卷提醒。
- 应用与 Pi 扩展升级均由 `./install.sh` 显式执行；实机安装已完成，宿主加载与 UI/声音待验收。

## 二、生效中决策与已知坑点
- 被动观测：探针不等待回执、不自动改写宿主配置；Antigravity 无审批 Hook，禁止按超时猜测。
- Codex 接入需在 CLI `/hooks` 或桌面端 设置 > Hooks 允许，不写 `config.toml`，信任后重启；Copilot 用小写事件名，`userPromptSubmitted` 开新一轮。
- 旧版/手改 Pi 扩展不自动覆盖，按第三节显式升级/恢复；失败项不改写配置、已有备份不覆盖。
- 路径/脚本边界：`Registry.read` 用 `realpath` 规范化最长存在前缀，统一 `/private/var`、`/var` 别名并拒绝外部链接；`install.sh` 变量紧邻中文用 `${var}`；`Tests/measure.py` 深 `TMPDIR` 按 `<104` 字节缩短隔离 HOME。
- 未解限制：Codex 人工审批不提醒；Antigravity 按目录时间可能漏深层日志；macOS 14 强制激活无效需前台校验/NSWorkspace 回退；CLT 无 XCTest，用 Swift 断言+Python/Node。

## 三、下一步入口
1. 剩余实机验收：Pi 宿主实际加载扩展并上报事件；卡片/菜单交互、提示音、跨屏回跳；MCP 静音归档、手动 Pi 未读、DSH 重载、agy 无误报审批且子智能体不提前关父卡片。
2. 回滚边界：失败项不改写配置；回滚用旧版重装，不用 `uninstall`，仅操作应用与 Pi，不覆盖已有备份。

## 四、近期里程碑
| 日期 | 提交 | 内容 |
| 2026-12-27 | 89efea8 | 当前业务基线。 |
| 2026-12-27 | b9223f3 | 同步后台 Pi 说明与隔离验收。 |
| 2026-12-27 | d93b59e | 识别 Pi RPC 后台会话，正常完成默认静音并单次归档。 |
| 2026-12-23 | 1adce8e | 修复 Codex 审批误报，新增并刷新对话标题。 |
| 2026-12-20 | 12759f8 | 修复 Codex 补录、中断结束与嵌套宿主归属，提示 `/hooks` 信任。 |

## 五、最近实测基线
| 检查项 | 日期 | 范围 | 命令 | 结果 |
| 隔离门禁 | 2026-12-27 | 全量 | `SWIFTPM_FLAGS=--disable-sandbox ./check.sh` | 通过：Swift 断言、Hook/DSH/Pi 脚本、临时 HOME `Tests/install.sh`（安装/升级、托管旧 Pi 迁移、手改/无收据恢复、批量失败、备份保留、卸载还原）、UTF-8 与性能；发布版 4s CPU 0.067 ms（0.002%），RSS 47.75 MB，phys 16.80 MB |
| 实机安装验收 | 2026-12-27 | 正式安装 | `./install.sh install`（无登录项/其他 Agent）；托管旧 Pi 先 `disconnect pi` 再 `connect pi` | 通过：旧应用/Pi 扩展/收据备份到独立新目录；应用重启并监听 0600 Socket；签名、plist、主程序及探针与构建包一致；Pi 与仓库一致；3 份收据匹配；Codex/Antigravity 配置与收据未变 |
| 未实机验证 | 2026-12-27 | - | - | Pi 宿主加载扩展、卡片/菜单交互、提示音、跨屏回跳、真实审批与其余桌面 Agent 场景 |
