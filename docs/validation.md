# Agent Island：架构和验收记录

## 数据流与边界

- 基于 [notch-island 6217ed2](https://github.com/MANISH007700/notch-island/tree/6217ed2)，保留 AppKit 非激活 Panel、SwiftUI、进程祖先识别、WezTerm/tmux 定位方案、图标与 MIT 声明。去掉额度采集、状态栏命令改写、审批回传、快捷键、全局鼠标监听、定期进程/日志扫描与动画循环。上游无 SwiftPM 清单，原版 `@State` 在本机 CLT 缺少 SwiftUIMacros，因此使用按事件更新的视图快照。
- SwiftPM 构建 `NotchIsland` 和 `notch-island-hook`；应用包随附两个 JS 集成。不依赖第三方服务。监听 `~/.notch-island/run/island.sock`（0600），附带实例锁。DispatchSource 非阻塞收取，单行 16 KiB，最多 128 条并发连接，短连接 1 秒到期。无服务端写回。监控是尽力投递，不排队重放。请勿向不可信进程共享当前用户权限。
- 单行 NDJSON v1：`agent` + `session_id` 去重，`event` 必需；`workspace/title/tool/summary/pid/host_app/terminal_target/ts` 按可得信息提供。`ts` 为毫秒；扩展 `call_id` 关联并行工具。拒绝未知版本和空 ID。仅用工具名称、文件名或少量安全命令名，不传完整命令、提示词、回答、工具结果、原始报错。目录、工具名、文件名仍可能包含敏感信息。状态仅驻内存。
- `session_start/working/tool_start/tool_end` → 运行；`pending/error/done` → 待确认、报错、完成未读。`session_end` 只保留未读。后台完成、进入待处理或出错才触发预览；切回宿主清掉该应用全部完成条目，不清错误。未知宿主无法静默，前台识别精度为应用而非标签页。普通终端只激活应用；WezTerm/tmux 根据继承的分屏标识尝试定位。
- 主屏固定 `NSScreen.screens.first`；有刘海时两侧留空。仅展开时显示动态时长。静默归档对运行或待处理使用最近截止点的单次任务，默认 30 分钟。悬停才对运行和待处理条目做 `kill(pid,0)`，未读保留。五类受控工具按调用 ID 推断，默认 4 秒，读写慢时可能误报；没有 ID 时降级按工具名关联，同名并发无法精确区分。`ask_question` 立即待回答，`PostInvocation` 只结束本次调用，`Stop` 才判定完成。
- 工作区通知负责发现、焦点和启动/首次切入后 3 秒防抖的有限扫描。Claude 需近期 busy/running 元数据和活 PID；Codex 仅今天/昨天目录；Antigravity 仅 brain 下的 transcript。后两者按最近 64 KiB 的已知活动标记保守推断，非完整历史索引。目录限量、版本差异、缺少活动标记、无事件或长期静默均可能漏记或误记。

## 探针与配置

- [Antigravity 官方规范](https://antigravity.google/docs/hooks.md)：全局 `~/.gemini/config/hooks.json` 顶层新增 `agent-island`；`SessionStart/PreInvocation/PostInvocation/PreToolUse/PostToolUse/Stop`。实际字段是 `conversationId/workspacePaths/hookEventName/toolCall`，不是 Claude 的 snake_case。命令使用 shell 内建快速检查、异步子进程和显式 stdin 转交，关闭输出管道；原生 Hook 先连接再读 stdin，非阻塞写，不能发送时丢弃。宿主启动 shell 及其输入/输出契约不受本应用控制；未在真实宿主证明空 stdout 的兼容性，特别是 PreToolUse。绝不返回 allow/deny。
- DSH：参照 [ai-terminal-pet](https://github.com/jjjjjjjjnnjnn/ai-terminal-pet/tree/main/packages/dsh-ai-terminal-pet) 的 `insert` 与 `apply(ctx)`，按本机 0.3.0-rc.1 的事件契约实现。`session/event` 观察 turn/step/tool，`session/created` 与 `session/disposed` 处理会话，另观察 `agent/error`、`agent/inbox/claimed`。两个 waterfall 监听器将 `next()` 结果原样返回。JS 仅使用内置模块，微任务发起连接，不等待响应；4 ms 超时为事件循环尽力执行，不是硬实时。Desktop 不直接管理 profile，接入时先备份再交插件管理器；依赖记录表示已接入，不证明插件已启用。
- Claude、Codex、Gemini CLI、Cursor、[Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) 使用对应 JSON 格式；OpenCode 在自己的 JS 运行时异步启动 Swift CLI。使用默认用户目录和 desktop profile，不读取自定义配置覆盖。接入按 Agent 独立执行，失败不回滚先前成功项；可单独断开。拒绝不兼容 JSON、同名冲突或不安全目标。收据保存在 `~/.notch-island/install`。恢复备份使用内容哈希，后续改动优先保留。备份和用户偏好不会被自动抹掉。

## 2026-12-13 验收

环境：macOS 27.2.1 arm64、Swift 6.4.2 CLT、Node 24.21.0。默认 `swift build` 成功。CLT 缺少 XCTest，使用 `./check.sh` 的独立 Swift 断言，不依赖 Xcode。所有宿主输入均为测试事件，未接入用户真实 Agent。计时是本机样本，不是延迟承诺。

| 检查 | 结果 |
|---|---|
| `nc -U`，多行和坏行 | 运行 → 待处理 → 完成 → 结束保留未读 |
| `./check.sh` | 状态/排序、异步推断与取消、超时、失效 PID、焦点、补录、配置恢复、敏感参数过滤、七类原生输入及 DSH 模拟事件通过 |
| `sh Tests/install.sh` | 临时 HOME 安装、原地升级、七种接入、卸载及逐字节恢复通过；`codesign --verify --deep --strict` 与 `plutil -lint` 通过 |
| `Tests/panel.py` 调试版 | 1920×1080 主屏居中，收起 138×26，三行展开 432×210；模拟悬停和前台信号后，假 PID 被清除、归零时面板不存在；ps 空闲采样 0.0% |
| `Tests/measure.py` 签名发布版 | 实际生成的 shell 命令 + 包内 DSH 插件模拟并发，读数 `[1,1,0]`，归零后 `[0,0,0]`；时长 12 秒，最后 4 秒进程 CPU 增量 0.894 ms，即 0.022%（一位小数 0.0%） |
| 物理占用 / RSS | `proc_pid_rusage`，十进制 MB。冷启 13.26 / 75.55；展开 23.15 / 96.19；归零 22.63 / 95.62。物理占用低于 45 MB，包含共享映射的常驻集高于 45 MB。非活动监视器截图 |
| 直接拉起 Hook，含进程开销 | 失联 100 次 P50/P95/最大 3.450/5.471/8.121 ms，7 次超过 5 ms。连接成功 50 次 3.841/4.676/4.768 ms。新构建首次启动 325 ms；安装时预热 |
| 无 Socket 的 shell 命令与 JS | shell 100 次 P50/P95/最大 3.045/5.156/7.944 ms；DSH 断线回调约 0.010 ms，非异步结束耗时 |

**未达标 / 需实机确认**：5 ms 单次硬上限、45 MB RSS 均未达到；无宿主级硬实时保证。未开启真实登录项、修改真实 Agent 配置、测试物理刘海或跨屏切换、真实审批或真实分屏回跳。DSH 安装需管理器确认，不能声称全自动。请先用非敏感工程核对各版本 Hook 行为；如有不兼容，立即断开相应接入。

调试复现（需已解锁的图形桌面，会短暂显示测试面板，不发送系统键鼠输入）：

```sh
swift build
/usr/bin/python3 Tests/panel.py "$(swift build --show-bin-path)/NotchIsland"
./install.sh build
/usr/bin/python3 Tests/measure.py
```
