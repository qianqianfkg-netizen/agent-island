# PROGRESS.md — Agent Island 当前状态快照

> 动态台账，非追加日志。长期规则见 [AGENTS.md](AGENTS.md)，全局规范见 [../../RULES.md](../../RULES.md)。
> 更新: 2026-12-27 | 代码基线: b9223f3 | 工作树: clean | 活跃任务: 无

## 一、当前基线
- macOS 14+ 原生菜单栏状态岛，SwiftPM 零依赖、Unix Socket 事件驱动，无轮询/联网/遥测；二进制名 `NotchIsland`、状态目录 `~/.notch-island/` 不变。
- 支持 9 种 Agent；Pi 全局扩展被动订阅生命周期/工具事件，空会话不上报，子智能体折叠到父会话，RPC 后台完成默认静音并按设置单次归档。
- 六类原生探针不透传提示词/正文/`title/_title/summary`，仅保留 Antigravity/Pi 显式会话名、固定状态白名单与安全摘要。
- 已移除原版同步审批、超时猜审批与轮询；Codex `PermissionRequest` 不判待审批，仅 `request_user_input` 阻塞问卷提醒。
- 应用与 Pi 扩展升级均由 `./install.sh` 显式执行，本机升级待验收。

## 二、生效中决策与已知坑点
- 被动观测：探针不等待回执、不自动改写宿主配置；Antigravity 无审批 Hook，禁止按超时猜测。
- Codex 接入需在 CLI `/hooks` 或桌面端 设置 > Hooks 允许，不写 `config.toml`，信任后重启；Copilot 用小写事件名，`userPromptSubmitted` 开新一轮。
- 旧版/手改 Pi 扩展不自动覆盖，按第三节显式升级/恢复；失败项不改写配置、已有备份不覆盖。
- 路径/脚本边界：`Registry.read` 用 `realpath` 规范化最长存在前缀，统一 `/private/var`、`/var` 别名并拒绝外部链接；`install.sh` 变量紧邻中文用 `${var}`；`Tests/measure.py` 深 `TMPDIR` 按 `<104` 字节缩短隔离 HOME。
- 未解限制：Codex 人工审批不提醒；Antigravity 按目录时间可能漏深层日志；macOS 14 强制激活无效需前台校验/NSWorkspace 回退；CLT 无 XCTest，用 Swift 断言+Python/Node。

## 三、下一步入口
1. A 在真实仓保存本地提交；升级用 `SWIFTPM_FLAGS=--disable-sandbox ./install.sh install`（不带 `--login`/其他 Agent，不改登录项、不碰其他接入）。
2. 托管旧 Pi：`./install.sh disconnect pi && ./install.sh connect pi`；手改或无收据先备份到新路径并移走（有旧收据先 `disconnect pi` 清理）再 `connect pi`；不覆盖已有备份。失败项不改写配置；回滚用旧版重装，不用 `uninstall`，仅操作应用与 Pi。
3. 验证：`codesign --verify --deep --strict`、`cmp` 包内 Pi 扩展；实机确认 MCP 静音归档、手动 Pi 未读、DSH 重载、agy 无误报审批且子智能体不提前关父卡片。

## 四、近期里程碑
| 日期 | 提交 | 内容 |
| 2026-12-27 | b9223f3 | 同步后台 Pi 使用说明与隔离验收结果。 |
| 2026-12-27 | d93b59e | 识别 Pi RPC 后台会话，正常完成默认静音并单次归档。 |
| 2026-12-23 | 1adce8e | 修复 Codex 审批误报，新增并刷新对话标题。 |
| 2026-12-20 | 12759f8 | 修复 Codex 补录、中断结束与嵌套宿主归属，提示 `/hooks` 信任。 |

## 五、最近实测基线
| 检查项 | 日期 | 范围 | 命令 | 结果 |
| 全量隔离检查 | 2026-12-27 | 全量 | `SWIFTPM_FLAGS=--disable-sandbox ./check.sh` | 通过：Swift 断言、Hook/DSH/Pi 脚本、临时 HOME `Tests/install.sh`（暂存安装/升级、托管旧 Pi 升级、手改/无收据恢复、批量失败、备份保留、卸载还原）、`Tests/measure.py`；DEBUG 0.018%，发布版 0.080 ms/4s（0.002%），RSS 47.42/phys 16.38 MB |
| 深路径回归 | 2026-12-27 | 局部 | 同上（TMPDIR 长度 70） | 通过；覆盖 UTF-8 批量失败、`/private/var`/`/var` 路径规范化 |
| 未实机 | 2026-12-27 | - | - | 未验证真实桌面 Agent、真实 Pi 宿主升级、菜单交互/提示音、真实审批与跨屏回跳 |
