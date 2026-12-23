# Agent Island：架构和验收记录

## 数据流与边界

- 基于 [notch-island 6217ed2](https://github.com/MANISH007700/notch-island/tree/6217ed2)，保留 AppKit 非激活 Panel、SwiftUI、进程祖先识别、WezTerm/tmux 定位方案、图标与 MIT 声明。去掉额度采集、状态栏命令改写、审批回传、快捷键、全局鼠标监听、定期进程/日志扫描与动画循环。上游无 SwiftPM 清单，原版 `@State` 在本机 CLT 缺少 SwiftUIMacros，因此使用按事件更新的视图快照。
- SwiftPM 构建 `NotchIsland` 和 `notch-island-hook`；应用包随附两个 JS 集成。不依赖第三方服务。监听 `~/.notch-island/run/island.sock`（0600），附带实例锁。DispatchSource 非阻塞收取，单行 16 KiB，最多 128 条并发连接，短连接 1 秒到期。无服务端写回、落盘重放或失败重试。请勿向不可信进程共享当前用户权限。
- 单行 NDJSON v1：`agent` + `session_id` 去重，`event` 必需；`workspace/title/tool/summary/pid/host_app/terminal_target/ts` 按可得信息提供。`ts` 为毫秒；扩展 `call_id` 关联并行工具。拒绝未知版本和空 ID。仅用工具名称、文件名或少量安全命令名，不传完整命令、提示词、回答、工具结果、原始报错。目录、工具名、文件名仍可能包含敏感信息。状态仅驻内存。
- `session_start/working/tool_start/tool_end` → 运行；`pending/error/done` → 待确认、报错、完成未读。`session_end` 只保留未读。后台完成、进入待处理或出错才触发预览；切回宿主清掉该应用全部完成条目，不清错误；带 `background` 的 Pi 卡片不受前台清理与静默影响。未知宿主无法静默，前台识别精度为应用而非标签页。普通终端只激活应用；WezTerm/tmux 根据继承的分屏标识尝试定位。
- 后台 Pi（RPC）仅在 `ctx.mode === "rpc"` 标记（不读取 `hasUI`、命令行、环境或会话内容），探针仅对 Pi 且非折叠子会话传递该字段：根事件携带显式 true/false，折叠子事件不携带。卡片显示轻量“后台”标识并保留三个计数；点击在运行 tmux/WezTerm 跳转前即归档已读并返回，不尝试回跳。后台正常完成默认静音，按菜单持久化“后台任务完成后归档”（立即/5 秒默认/15 秒/30 秒/1 分钟/永不）单次定时归档；任何新活动取消旧倒计时，重复完成不续期，退出保留既定截止并不致永久残留。错误、待处理不套用短倒计时；按 `session_end` 的中止不视为正常完成。同一 session id 切回普通交互或未知模式后清除后台标记与短倒计时（不再沿用后台自动归档），折叠子会话不改变父会话模式。普通 Pi、未知模式及其他 Agent 不变。
- 主屏固定 `NSScreen.screens.first`；有刘海时两侧留空。仅展开时显示动态时长。静默归档对运行或待处理使用最近截止点的单次任务，默认 30 分钟。悬停才对运行和待处理条目做 `kill(pid,0)`，未读保留。Antigravity 没有审批 Hook，不再用 tool_start 超时猜测“疑似等待审批”：长耗时命令只保持运行态。`ask_question` 与显式 `.pending` 事件（如 Claude 的 PermissionRequest、DSH 审批）才是真实待处理信号；有 `call_id` 时按调用 ID 区分并行问题，无 ID 时按工具名关联、同名并发无法精确区分；`PostInvocation` 只结束本次调用，`Stop` 才判定完成。
- Antigravity 行出现或收到事件更新时，后台按会话 ID 只读查询 `~/.gemini/{antigravity,antigravity-ide}/conversation_summaries.db` 的 `workspace_uris` 和 `title`。首个本地工作区目录名作项目名，不是自定义项目别名；第二行优先显示聊天标题，审批、错误和工具失败优先提示。悬停提示保留工具信息。标题可能包含敏感信息，会出现在展开面板和自动预览中；不查正文或预览字段。索引缺失或版本不兼容时使用事件字段，不猜测最近会话，不轮询。
- Codex 行展开时按会话 ID 在后台只读查询 `~/.codex/state_<n>.sqlite` 的 `threads.name`（只取最高数字版本；WAL 需配套 `-shm`，否则用 immutable 快照；只规范化 HOME 再拼路径，避免 `realpath` 解开库文件链接使 SQLite NOFOLLOW 失效）。`threads.title` 可能就是首条提示词，绝不读取。第一行固定为事件 `cwd` 的工作区目录名（不受 Hook 标题影响），第二行是确认的会话名，悬停显示会话名与工具/活动，待处理和出错仍优先。行再次展开或收到新事件时都按 ID 重读：改名刷新为新名，名称清空时移除旧名且不回退旧版本库；索引缺失、DB 异常或注入式 ID 仍回退原工具/状态，不猜最近会话、不读提示词/首条消息/预览、不轮询。晚到或已被新事件取代的查询结果按行版本丢弃。
- 点击优先匹配宿主别名，失败后匹配 Agent 的 bundle ID。macOS 14 起 `activateIgnoringOtherApps` 已弃用且无效；激活请求被拒绝或 200 ms 后仍未切换且用户没切到其他应用时，尝试 `NSWorkspace.openApplication`。回调仅归档点击时的同一条未读，不能清除新一轮。tmux/WezTerm 不继承输出管道。
- 启动/首次切入后 3 秒防抖，在主线程取活跃应用 PID，后台扫描。Claude 会话文件、Antigravity 桌面与 IDE 各自 brain 子目录先按修改时间过滤，再各取最新 128 项。Claude 需 busy/running 和活 PID；Antigravity 在扫描前和回填时核对宿主及 PID，补录绑定该 PID。Codex 仅今天/昨天目录，读取有界头尾（最多 128 KiB）以覆盖起始 `session_meta`/`task_started` 与末尾终态；Antigravity 只看日志末尾 64 KiB。目录时间未随深层日志更新、缺少标记或长期静默仍可能漏记。

## 探针与配置

- [Antigravity 官方规范](https://antigravity.google/docs/hooks.md)：全局 `~/.gemini/config/hooks.json` 顶层新增 `agent-island`；`SessionStart/PreInvocation/PostInvocation/PreToolUse/PostToolUse/Stop`。实际字段是 `conversationId/workspacePaths/hookEventName/toolCall`，不是 Claude 的 snake_case。命令使用 shell 内建快速检查、异步子进程和显式 stdin 转交，关闭输出管道；原生 Hook 先连接再读 stdin，非阻塞写，不能发送时丢弃。宿主启动 shell 及其输入/输出契约不受本应用控制；未在真实宿主证明空 stdout 的兼容性，特别是 PreToolUse。绝不返回 allow/deny。
- 原生探针先连 Socket；不存在或拒连即退出，异步建连和写入各限 50 ms，stdin 总预算 150 ms、上限 1 MiB。`PostToolUse`、`AfterTool`、`PostToolUseFailure` 的工具错误只记 `tool_end`；`StopFailure`、`errorOccurred` 和明确失败的停止事件才记整轮错误。Antigravity 的 Stop payload 恒带 `error`，空串代表成功，仅非空字符串或对象判错。Antigravity 优先保留已知宿主，缺失时按路径区分 IDE/桌面，CLI 不猜桌面。
- 原生时间戳在读 stdin 前采集，最近 512 条归档保留时间戳；迟到的旧事件不能复活卡片，同毫秒 `tool_end` 也不覆盖终态。独立进程的启动顺序仍可能受系统调度影响。
- DSH：参照 [ai-terminal-pet](https://github.com/jjjjjjjjnnjnn/ai-terminal-pet/tree/main/packages/dsh-ai-terminal-pet) 的 `insert` 与 `apply(ctx)`。读取 `sessionTitle.get` 快照与 `session/title`，只用生成或手动设置的标题，跳过首条消息截断。第一行保留目录名，第二行显示标题，审批时加“等待审批”前缀；标题可能在自动预览时可见。`session/created` 只初始化状态，不向 Island 上报；首次 turn/step 或真实活动才发 `session_start`，空会话 dispose 不产生任务。
- `approval/asked` 和 `approval/decided` 按会话、请求 ID 配对，不进入审批决策链；`user-questions/request` 前置观察并原样返回 `next()`。到下一轮事件循环仍未结束才提示，避免自动拒绝误响。并发工具结果不清等待；最后一项结束才恢复运行。重启前已错过的请求不会回放。验收：同一项目开启两个命名会话，让一个等待审批、另一个继续运行，核对计数为 `[1,1,0]`，再在 DSH 处理审批并核对恢复。
- DSH 传输：单调毫秒时间戳，UTF-8 含换行最多 8192 字节；内存最多等待 64 条，超限丢最旧，逐条异步发送，Socket `unref`，400 ms 空闲超时并非硬实时。`tool/result` 失败不影响后续完成；`agent/error` 保留失败标记至下一轮或会话结束，`turn/end` 的 error、max-tokens、blocked 也报错。仅 Electron 或桌面 bundle ID 判为桌面，profile 名不作依据。接入仍由插件管理器确认。
- Codex 的 `PermissionRequest` Hook 在审批路由之前触发（官方 Hooks 文档：`PermissionRequest` runs when Codex is about to ask for approval；`hooks/src/events/permission_request.rs` 明确 runs before guardian or user approval UI），同一 payload 覆盖人工审批、auto-review（“Approve for me”）与 Hook 放行，字段只有 `permission_mode/tool_name/tool_input/turn_id` 等，没有 reviewer、`requires_user_input` 或审批结束事件（openai/codex#28833、#23465、#62039 仍开放）。因此它只记运行态，不判为待审批；`permission_mode=bypassPermissions`（never 策略）同样不问人。Codex 可确认的阻塞信号是 `PreToolUse` + `tool_name=request_user_input`（阻塞问卷）；`request_user_input_async` 不阻塞，仍记运行。非 Codex 的 `PermissionRequest`/`AskUserQuestion` 与 DSH/Claude/Pi 待处理映射不变。仍不可区分：Hook 层无法知道人工审批是否真的显示在终端，故 Codex 人工审批不再提示；App Server 的 `waitingOnApproval`/`waitingOnUserInput` 不是命令 Hook 字段，TUI `notifications=["approval-requested"]` 需改宿主配置（红线禁止），不按超时或会话正文猜测。
- Codex 接入写入 `~/.codex/hooks.json` 后，Codex 默认不运行未信任 Hook：CLI `connect` 与菜单提示会提醒在 Codex CLI 执行 `/hooks`，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks 允许，不自动改写 `config.toml` 的信任状态。`Interrupt` 事件映射为结束，嵌套在 ChatGPT.app 内的 Codex CLI 由进程链继续向上识别宿主。2026-12-20 隔离实测 Codex 0.179 接受全部 8 个事件（含 `Interrupt`），`hooks/list` 无警告或解析错误；真实 Hook 输入字段为 `session_id`/`cwd`/`hook_event_name`/`tool_name`/`tool_input`/`tool_use_id`/`tool_response`，与探针映射一致。ChatGPT 桌面端的 ChatGPT 云端项目会话不会触发本地 `hooks.json`，只有本地 Codex 会话会走这些 Hook。
- [Copilot 官方事件表及输入示例](https://docs.github.com/en/copilot/reference/hooks-reference#notification-hook) 区分配置键 `notification` 和输入 `hook_event_name: "Notification"`，因此注册保持小写；两种入口均有断言。
- Claude、Codex、Gemini CLI、Cursor、[Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) 使用对应 JSON 格式；OpenCode 与 Pi 在各自的 JS 运行时异步启动 Swift CLI。Pi 扩展写入 `~/.pi/agent/extensions/agent-island.js`，被动订阅 `agent_start/tool_execution_start/tool_execution_end/agent_settled/ui_prompt_start/ui_prompt_end/session_shutdown`，空会话启动不上报，`ui_prompt_*` 只表示扩展阻塞对话框而非审批；子智能体经 `PI_SUBAGENT_PARENT_SESSION` 折叠到父卡片，退出时等待最后一条 `session_end` 送达。使用默认用户目录和 desktop profile，不读取自定义配置覆盖。接入按 Agent 独立执行，失败不回滚先前成功项；可单独断开。拒绝不兼容 JSON、同名冲突或不安全目标。收据保存在 `~/.notch-island/install`。恢复备份使用内容哈希，后续改动优先保留。备份和用户偏好不会被自动抹掉。

## 2026-12-13 P1/P2 隔离回归

临时源码副本、独立 HOME、Swift 缓存和 Unix Socket，未运行真实桌面 Agent。以下均为模拟事件，不代表厂商实际发出所有事件；`PostToolUseFailure` 和 `errorOccurred` 验证的是输入映射，没有扩大默认注册范围。

1. `./check.sh`：Swift 断言覆盖宿主别名优先、bundle 兜底、旧回调不误归档、并行审批文案、Socket 写满后恢复及超时。Claude 与桌面 brain 各放入 130 个过期和 130 个次新条目，仍找到最新活跃项；空宿主及失效 PID 不补录，IDE 与桌面分开匹配。
2. 原生探针：64 KiB `write_file` 分片间隔 25 ms，中间另起进程先送 `Stop`，后到的 `tool_end` 仍带较早时间戳。超过 1 MiB 或 stdin 停滞时丢弃；缺失和残留 Socket 均在 stdin 保持打开时退出。未强制注入内核 `EINTR`、`EINPROGRESS`。
3. DSH：真实 Unix Socket 验证同毫秒工具失败 → 正常完成、整轮失败与清理、CLI 的 desktop profile、中文 8192/8193 字节边界及 70 条突发保留最新 64 条；可控连接验证超时推进和卸载清理。
4. `sh Tests/install.sh` → `./install.sh build`：暂存安装、升级、接入、断开、卸载恢复和发布包签名校验。未启用登录项、安装真实插件、替换用户应用或测试真实回跳、跨屏与提示音。

最终三条命令按序通过。macOS 27.2.1 arm64、Swift 6.4.2 CLT、Node 24.21.0：Hook 本次首调 74.380 ms；失联 100 次 P50/P95/最大 3.904/5.656/5.898 ms（23 次超过 5 ms），连接 50 次 4.369/6.075/6.375 ms（18 次超过 5 ms）。计时含进程创建，不满足逐次 5 ms 硬上限。DSH 失联同步回调约 0.007 ms，不含异步投递。本轮未复测内存或空闲 CPU。

## Codex 待审批误报隔离回归

- 修复前：独立 socket 送入真实字段序列 `SessionStart` → `UserPromptSubmit` → `PreToolUse(Bash)` → `PermissionRequest(Bash, permission_mode=default)` → `PostToolUse` → `Stop`，探针在 `PermissionRequest` 上报 `pending`，浮岛短暂显示待处理，随后才由 `PostToolUse` 清回运行；`bypassPermissions` 与自动放行同样误报。
- 修复后：同一序列全程 `working/running`，无 pending 残留；`PreToolUse(request_user_input)` 仍上报 `pending`，`PostToolUse` 回运行、`Stop` 完成、`Interrupt` 归档；Claude `AskUserQuestion`、`permissionRequest` 与显式 `.pending` 不变。Swift Store 断言覆盖待审批提醒、后续执行/结束/中断清理与非 Codex 不受影响。

## 同日上一轮基线（非本轮重测）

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

悬停回归需走真实鼠标事件，`Tests/panel.py` 的信号切换会绕过跟踪区。有运行中会话、无通知预览时，将指针移入胶囊中央或下缘，停留 2 秒：应只展开一次。移到会话行应保持展开，移出面板应收起；再快速移入移出，最终应保持收起。

## 后台 Pi（RPC）隔离回归

- Pi 扩展：仅在 `ctx.mode === "rpc"` 时附带 `background: true`；`hasUI: true`、缺少 mode、未知 mode、普通交互 ctx 及折叠子会话不附带。RPC 正常 settle 为 `done`+`background`；`aborted: true` 的 RPC 回合映射为 `session_end`，不冒充正常完成；普通交互模式行为保持原样。
- 探针：`--agent pi` 的 `background: true` 透传为事件字段；缺失/false、其他 Agent 的 background 声明、以及带 `root_session_id`/父会话的折叠子事件均不产生后台卡片。
- App Store：带后台标记的 Pi 正常完成在宿主前台仍保留并进入已完成计数；默认 5 秒单次定时后自动归档，重复完成不续期，新活动取消旧定时，5 秒前的 `session_end`（退出/中止）保留既定截止后仍自动归档；立即为 0 秒立即归档，永不保留；错误与待处理无短倒计时且保留提醒（错误/待处理不静音）；同 ID 由 RPC 切到普通交互/未知模式（含 `session_end` 携带显式模式）清除后台标记与短倒计时，折叠子事件不改变父会话模式；普通 Pi/其他 Agent 无后台标识、无自动归档、仍按原先前台完成归档；真实主队列定时器（缩短为 0.15 秒测试）验证到点归档与新活动取消。
- 未实机验证：未在真实 Codex/AGY MCP 宿主中拉起 Pi RPC 子进程，未观察真实卡片徽标/菜单点击/提示音，未验证真实客户端退出时序。以上均为隔离临时 HOME/Socket 断言结果。
