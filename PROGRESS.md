# PROGRESS.md — Agent Island 当前状态快照

> 动态台账，非追加日志。长期规则见 [AGENTS.md](AGENTS.md)，全局规范见 [../../RULES.md](../../RULES.md)。
> 更新: 2026-12-27 | 代码基线: f4641ec | 活跃任务: 无

## 一、当前基线
- macOS 14+ 原生菜单栏状态岛，SwiftPM 零依赖、Unix Socket 事件驱动，无轮询/联网/遥测；二进制名 `NotchIsland`、状态目录 `~/.notch-island/` 不变。
- 支持 9 种 Agent；Pi 扩展被动订阅事件，空会话不上报，子智能体折叠，RPC 后台完成默认静音归档；原生探针不透传提示词/正文/`title/_title/summary`。
- 普通用户路径：`sh ./package.sh` 构建本机架构并 ad-hoc 签名，产出 `build/Agent-Island-<版本>-<架构>.zip` 与 `.sha256`；解压拖入 `/Applications` 或 `~/Applications`，菜单确认接入后按需创建 `~/.notch-island/bin/notch-island-hook` 链接，无需终端/开发工具/管理员权限/仓库。
- 源码安装 `~/Applications` 与旧版兼容；`install.sh` 接受其他稳定目录的有效托管探针链接并重定向，未知链接仍拒绝。
- 中文安装/升级/移除/限制见 `docs/installation.md`，ZIP 附 `INSTALL.md`。

## 二、生效中决策与已知坑点
- 被动观测：探针不等待回执、不自动改写宿主配置；Antigravity 无审批 Hook；Codex 接入后仍需 `/hooks` 或桌面端 `设置 > Hooks` 信任。
- 探针仅在确认接入后创建，应用必须在稳定目录；Downloads、解压目录、临时路径或 App Translocation 会提示移动应用，不留失效探针。未知文件、目录、外部链接、损坏/临时链接不覆盖并提示。
- 同位置换包依赖探针指向同位置 helper；配置、收据与备份保留。断开最后一个接入后只清理自有探针链接，不删未知文件/备份。
- 旧版/手改 Pi 不自动覆盖：菜单“移除旧版扩展…”再“一键接入…”，手改或无收据提示先备份并移走；CLI 保留 `disconnect pi`/`connect pi` 说明。
- 仅 ad-hoc 临时签名，不宣称开发者签名或公证；不绕过 Gatekeeper、不设登录项、不自动更新或联网。
- 路径边界：`Registry.read` 规范化最长存在前缀并拒绝外部链接；`install.sh` 变量紧邻中文用 `${var}`；深 `TMPDIR` 缩短隔离 HOME。

## 三、下一步入口
1. 实机验收：真实 Finder 解压/拖拽/替换、Gatekeeper 与“仍要打开”、真实菜单点击/弹窗、Codex 信任与 Pi 宿主升级、其余桌面 Agent。
2. 兼容确认：`/Applications` 与 `~/Applications`、源码与打包应用并存探针、旧版 Pi 收据与备份。
3. 回滚：失败项不改配置，探针或宿主写入失败会回滚新建探针；用旧版重装，不覆盖已有备份。

## 四、近期里程碑
| 日期 | 提交 | 内容 |
| --- | --- | --- |
| 2026-12-27 | 本快照 | 普通用户 ZIP/说明、菜单首次接入装探针、位置与冲突保护、断开清理及隔离测试。 |
| 2026-12-27 | 89efea8 | 限制补录和敏感字段，修复 Copilot 和 Pi 升级提示。 |

## 五、最近实测基线
| 检查项 | 日期 | 范围 | 命令 | 结果 |
| --- | --- | --- | --- | --- |
| 隔离门禁 | 2026-12-27 | 全量 | `SWIFTPM_FLAGS=--disable-sandbox ./check.sh` | 通过：Swift 断言、Hook/DSH/Pi、`Tests/install.sh`、`Tests/package.sh`（ZIP 签名/架构/资源/独立运行/同位置更新/重复打包同 SHA）、性能；发布版 4s CPU 0.057 ms（0.001%），RSS 47.59 MB，phys 16.56 MB |
| 打包验证 | 2026-12-27 | arm64 | `sh ./package.sh` | `build/Agent-Island-1.0.0-arm64.zip`，ad-hoc 签名、探针/集成/许可/说明齐全，连续两次 SHA-256 一致 |
| 未实机验证 | 2026-12-27 | - | - | Finder/Gatekeeper/公证、真实菜单与弹窗、真实桌面 Agent 与 Pi 宿主升级 |
