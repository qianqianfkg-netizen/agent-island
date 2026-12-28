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
- 启动/首次切入后 3 秒防抖，在主线程取活跃应用 PID，后台扫描。仅对已接入且未被忽略的 Claude、Codex、Antigravity 读取历史；未接入、已忽略或扫描期间断开/忽略的宿主不读历史，也不回填过期异步结果（主线程应用前重新核对资格与 Antigravity 宿主 PID）。Claude 会话文件、Antigravity 桌面与 IDE 各自 brain 子目录先按修改时间过滤，再各取最新 128 项。Claude 需 busy/running 和活 PID；Antigravity 在扫描前和回填时核对宿主及 PID，补录绑定该 PID。Codex 仅今天/昨天目录，读取有界头尾（最多 128 KiB）以覆盖起始 `session_meta`/`task_started` 与末尾终态，并要求同目录存活进程的可执行文件名为可信的 `codex`，同目录 sleep 等无关进程不再误报；Antigravity 只看日志末尾 64 KiB。目录时间未随深层日志更新、缺少标记或长期静默仍可能漏记。

## 探针与配置

- [Antigravity 官方规范](https://antigravity.google/docs/hooks.md)：全局 `~/.gemini/config/hooks.json` 顶层新增 `agent-island`；`SessionStart/PreInvocation/PostInvocation/PreToolUse/PostToolUse/Stop`。实际字段是 `conversationId/workspacePaths/hookEventName/toolCall`，不是 Claude 的 snake_case。命令使用 shell 内建快速检查、异步子进程和显式 stdin 转交，关闭输出管道；原生 Hook 先连接再读 stdin，非阻塞写，不能发送时丢弃。宿主启动 shell 及其输入/输出契约不受本应用控制；未在真实宿主证明空 stdout 的兼容性，特别是 PreToolUse。绝不返回 allow/deny。
- 原生探针先连 Socket；不存在或拒连即退出，异步建连和写入各限 50 ms，stdin 总预算 150 ms、上限 1 MiB。六类原生探针不再透传 `title/_title/summary` 自由文本：标题只接受 Antigravity 显式 `conversationTitle` 与 Pi 显式会话名（`getSessionName`），摘要只接受固定状态白名单或路径末段/安全命令名/受约束工具名；提示词、结果、命令参数不进入事件。Pi/DSH 固定文案（如“等待确认”“等待审批”“思考中”“工具执行失败”）保留。`PostToolUse`、`AfterTool`、`PostToolUseFailure` 的工具错误只记 `tool_end`；`StopFailure`、`errorOccurred` 和明确失败的停止事件才记整轮错误。Antigravity 的 Stop payload 恒带 `error`，空串代表成功，仅非空字符串或对象判错。Antigravity 优先保留已知宿主，缺失时按路径区分 IDE/桌面，CLI 不猜桌面。
- 原生时间戳在读 stdin 前采集，最近 512 条归档保留时间戳；迟到的旧事件不能复活卡片，同毫秒 `tool_end` 也不覆盖终态。独立进程的启动顺序仍可能受系统调度影响。
- DSH：参照 [ai-terminal-pet](https://github.com/jjjjjjjjnnjnn/ai-terminal-pet/tree/main/packages/dsh-ai-terminal-pet) 的 `insert` 与 `apply(ctx)`。读取 `sessionTitle.get` 快照与 `session/title`，只用生成或手动设置的标题，跳过首条消息截断。第一行保留目录名，第二行显示标题，审批时加“等待审批”前缀；标题可能在自动预览时可见。`session/created` 只初始化状态，不向 Island 上报；首次 turn/step 或真实活动才发 `session_start`，空会话 dispose 不发出 `session_end`、不产生任务。
- `approval/asked` 和 `approval/decided` 按会话、请求 ID 配对，不进入审批决策链；`user-questions/request` 前置观察并原样返回 `next()`。到下一轮事件循环仍未结束才提示，避免自动拒绝误响。并发工具结果不清等待；最后一项结束才恢复运行。重启前已错过的请求不会回放。验收：同一项目开启两个命名会话，让一个等待审批、另一个继续运行，核对计数为 `[1,1,0]`，再在 DSH 处理审批并核对恢复。
- DSH 传输：单调毫秒时间戳，UTF-8 含换行最多 8192 字节；内存最多等待 64 条，超限丢最旧，逐条异步发送，Socket `unref`，400 ms 空闲超时并非硬实时。`tool/result` 失败不影响后续完成；`agent/error` 保留失败标记至下一轮或会话结束，`turn/end` 的 error、max-tokens、blocked 也报错。仅 Electron 或桌面 bundle ID 判为桌面，profile 名不作依据。接入仍由插件管理器确认。
- Codex 的 `PermissionRequest` Hook 在审批路由之前触发（官方 Hooks 文档：`PermissionRequest` runs when Codex is about to ask for approval；`hooks/src/events/permission_request.rs` 明确 runs before guardian or user approval UI），同一 payload 覆盖人工审批、auto-review（“Approve for me”）与 Hook 放行，字段只有 `permission_mode/tool_name/tool_input/turn_id` 等，没有 reviewer、`requires_user_input` 或审批结束事件（openai/codex#28833、#23465、#62039 仍开放）。因此它只记运行态，不判为待审批；`permission_mode=bypassPermissions`（never 策略）同样不问人。Codex 可确认的阻塞信号是 `PreToolUse` + `tool_name=request_user_input`（阻塞问卷）；`request_user_input_async` 不阻塞，仍记运行。非 Codex 的 `PermissionRequest`/`AskUserQuestion` 与 DSH/Claude/Pi 待处理映射不变。仍不可区分：Hook 层无法知道人工审批是否真的显示在终端，故 Codex 人工审批不再提示；App Server 的 `waitingOnApproval`/`waitingOnUserInput` 不是命令 Hook 字段，TUI `notifications=["approval-requested"]` 需改宿主配置（红线禁止），不按超时或会话正文猜测。
- Codex 接入写入 `~/.codex/hooks.json` 后，Codex 默认不运行未信任 Hook：CLI `connect` 与菜单提示会提醒在 Codex CLI 执行 `/hooks`，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks 允许，不自动改写 `config.toml` 的信任状态。`Interrupt` 事件映射为结束，嵌套在 ChatGPT.app 内的 Codex CLI 由进程链继续向上识别宿主。2026-12-20 隔离实测 Codex 0.179 接受全部 8 个事件（含 `Interrupt`），`hooks/list` 无警告或解析错误；真实 Hook 输入字段为 `session_id`/`cwd`/`hook_event_name`/`tool_name`/`tool_input`/`tool_use_id`/`tool_response`，与探针映射一致。ChatGPT 桌面端的 ChatGPT 云端项目会话不会触发本地 `hooks.json`，只有本地 Codex 会话会走这些 Hook。
- [Copilot 官方事件表及输入示例](https://docs.github.com/en/copilot/reference/hooks-reference#notification-hook) 区分配置键 `notification` 和输入 `hook_event_name: "Notification"`，因此注册保持小写；两种入口均有断言。`userPromptSubmitted` 注册名与接收端小写匹配一致，映射为 `working`，在上一轮停止后重新提交会开启新一轮。
- Claude、Codex、Gemini CLI、Cursor、[Copilot CLI](https://docs.github.com/en/copilot/reference/hooks-reference) 使用对应 JSON 格式；OpenCode 与 Pi 在各自的 JS 运行时异步启动 Swift CLI。Pi 扩展写入 `~/.pi/agent/extensions/agent-island.js`，被动订阅 `agent_start/tool_execution_start/tool_execution_end/agent_settled/ui_prompt_start/ui_prompt_end/session_shutdown`，空会话启动不上报，`ui_prompt_*` 只表示扩展阻塞对话框而非审批；子智能体经 `PI_SUBAGENT_PARENT_SESSION` 折叠到父卡片，退出时等待最后一条 `session_end` 送达。使用默认用户目录和 desktop profile，不读取自定义配置覆盖。接入按 Agent 独立执行，失败不回滚先前成功项；可单独断开。拒绝不兼容 JSON、同名冲突或不安全目标。收据保存在 `~/.notch-island/install`。恢复备份使用内容哈希，后续改动优先保留。备份和用户偏好不会被自动抹掉。旧版或已修改的 Pi 扩展不会被自动改写：托管旧版（收据哈希匹配）提示先 `disconnect pi` 再 `connect pi`；手改或无收据旧文件提示先自行备份到新路径、手动移走文件，如有旧收据先 `disconnect pi` 清理，再 `connect pi`，避免提示形成循环。批量接入继续处理其余 Agent，并汇总成功/跳过/失败与恢复步骤，失败项不改写配置。手动修改的 Pi 扩展拒绝删除/覆盖，备份不覆盖。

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

直接手动启动 `build/Agent Island.app` 会触发未安装位置引导（非 `/Applications`、`~/Applications`）；隔离脚本用 `ISLAND_TEST=1` 绕过该引导，手动调试也应加 `ISLAND_TEST=1`。

悬停回归需走真实鼠标事件，`Tests/panel.py` 的信号切换会绕过跟踪区。有运行中会话、无通知预览时，将指针移入胶囊中央或下缘，停留 2 秒：应只展开一次。移到会话行应保持展开，移出面板应收起；再快速移入移出，最终应保持收起。

## 后台 Pi（RPC）隔离回归

- Pi 扩展：仅在 `ctx.mode === "rpc"` 时附带 `background: true`；`hasUI: true`、缺少 mode、未知 mode、普通交互 ctx 及折叠子会话不附带。RPC 正常 settle 为 `done`+`background`；`aborted: true` 的 RPC 回合映射为 `session_end`，不冒充正常完成；普通交互模式行为保持原样。
- 探针：`--agent pi` 的 `background: true` 透传为事件字段；缺失/false、其他 Agent 的 background 声明、以及带 `root_session_id`/父会话的折叠子事件均不产生后台卡片。
- App Store：带后台标记的 Pi 正常完成在宿主前台仍保留并进入已完成计数；默认 5 秒单次定时后自动归档，重复完成不续期，新活动取消旧定时，5 秒前的 `session_end`（退出/中止）保留既定截止后仍自动归档；立即为 0 秒立即归档，永不保留；错误与待处理无短倒计时且保留提醒（错误/待处理不静音）；同 ID 由 RPC 切到普通交互/未知模式（含 `session_end` 携带显式模式）清除后台标记与短倒计时，折叠子事件不改变父会话模式；普通 Pi/其他 Agent 无后台标识、无自动归档、仍按原先前台完成归档；真实主队列定时器（缩短为 0.15 秒测试）验证到点归档与新活动取消。
- 未实机验证：未在真实 Codex/AGY MCP 宿主中拉起 Pi RPC 子进程，未观察真实卡片徽标/菜单点击/提示音，未验证真实客户端退出时序。以上均为隔离临时 HOME/Socket 断言结果。

## 发布前体检修复隔离回归（2026-12-27）

临时 HOME、隔离 Socket 与临时测试数据，未修改真实应用、配置或备份；以下为模拟事件和隔离脚本结果。

- 补录与误报：Swift 断言覆盖未接入/已忽略/已断开不读历史且不应用过期结果（含扫描后断开/忽略竞态与 Antigravity PID 变化）、同目录 `/bin/sleep` 不触发 Codex 补录、可信 `codex` 进程仍恢复真实活动 rollout；Claude 与 Antigravity 活跃补录保持通过。
- 原生探针文本收窄：六类原生 Agent 发送含 `SECRET` 的 `title/_title/summary` 均不透传，同时保留工具名、`call_id`、工作区、Antigravity `conversationTitle`、Pi 显式会话名与固定状态文案，以及路径末段/安全命令名摘要。Copilot `userPromptSubmitted` 在 `Stop` 后重新提交映射为 `working`，Store 断言新一轮可再次完成。
- DSH 空会话：`session/created` + `session/disposed` 不发出记录/不产生任务；`Tests/dsh.mjs` 与 `Tests/measure.py` 均有断言。
- 性能脚本：`Tests/measure.py` 区分 DEBUG 功能（独立 DEBUG 构建，`--measure` 读数、真实生成的 shell 处理器 + 包内 DSH 插件真实活动 `[1,1,0]` 与空会话 `[0,0,0]`）和发布版性能（签名 bundle 外部 `proc_pid_rusage` 采样，不等待 DEBUG 输出）；所有读取/等待有界并在 finally 终止子进程。最近一次实测 DEBUG 空闲 CPU 0.013%（前次 0.016%/0.154%），发布版 4 秒空闲 CPU 0.092 ms（0.002%），RSS 47.45 MB、phys 16.36 MB。
- Pi 升级与批量失败：旧版托管 Pi 扩展被拒绝覆盖并给出 disconnect/connect 提示；显式断开旧版后重连安装新版；批量接入 `cursor pi` 中途失败仍保留 cursor 成功项，输出成功/跳过/失败与恢复步骤并退出非零。已接入后手改的 Pi 扩展在 connect/disconnect 均保留原文件并提示先备份、手动移走、清理旧收据后重连；无收据旧 Pi 扩展在 connect 被拒绝、disconnect 跳过并给出同样可执行提示；按提示备份/移走后均可恢复接入，备份内容保持不变。既有用户备份也保持不变。
- 命令结果：`SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 通过，现已顺序执行 Swift 断言、原生 Hook/DSH/Pi 脚本、临时 HOME 的 `Tests/install.sh`（含暂存安装、托管旧 Pi 升级、手改/无收据旧 Pi 恢复、批量失败恢复、备份保留与卸载还原）以及 `Tests/measure.py`（DEBUG 功能与发布版性能采样）。受限沙箱阻止 SwiftPM 写缓存时，`check.sh`/`install.sh`/`measure.py` 会回退到等价 `swiftc` 编译同一源码；正常环境仍优先 `swift build`。未实机验证真实桌面 Agent、真实 Pi 宿主升级流程、菜单弹窗交互与真实卡片显示。

## 沙盒长路径与 UTF-8 批量失败修复（2026-12-27）

- 复现：调度器沙盒的临时 HOME 位于 `/private/var/folders/.../T/adp-verify-XXXXXXXX/...` 时，`Tests/install.sh` 的批量接入在 `Registry.read` 报“配置目录不在用户目录中”。Foundation 对已存在的 `/private/var` 路径会规范化为 `/var/...`，但对缺失子目录调用 `standardizedFileURL`/`resolvingSymlinksInPath` 会保留 `/private/var/...`，导致 `base` 与 `parent` 规范化结果不一致；同类别名还有 `/private/tmp` 与 `/tmp`，父目录缺失时同样触发。
- 修复：`Registry.canonicalPath` 只对最长存在前缀调用 POSIX `realpath`（统一 `/var`→`/private/var`、`/tmp`→`/private/tmp` 及符号链接），再拼接缺失路径分量；`Registry.read` 同时规范化根与父目录并继续校验父目录必须在根内，最终文件仍用 `lstat` 拒绝链接、非本人文件与超大配置。外部父目录符号链接、悬空链接与配置/收据路径越界仍拒绝。
- 同类修复：`install.sh` 恢复提示改为 `${mode}${failed}` 明确变量边界，避免 UTF-8 locale 下 `/bin/sh -u` 把紧邻的中文句号并入变量名；`Tests/install.sh` 增加 `en_US.UTF-8` 与 `zh_CN.UTF-8` 下 `/bin/sh -u` 批量部分失败断言（非零退出、输出可按 UTF-8 解码、成功/跳过/失败汇总、可执行恢复命令、旧配置与备份保留）。
- 长 Socket 路径：`Tests/measure.py` 的隔离 HOME 优先使用 `/tmp`，不可写时在 `TMPDIR` 下按 `<104` 字节预算动态缩短随机目录名；`check.sh` 的临时目录保持 `island-check` 前缀以兼容既有脚本断言。
- 命令结果：`SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 通过（包括 TMPDIR 长度 70 的深路径回归）。Swift 断言覆盖 `/private/var` 与 `/var` 拼写、缺失父目录、符号链接根、外部符号链接拒绝与最终文件链接拒绝；`Tests/install.sh` 覆盖 UTF-8 批量失败与暂存安装/手改/无收据 Pi/卸载恢复；性能脚本实测 DEBUG 空闲 CPU 0.015%，发布版 4 秒空闲 CPU 0.070 ms（0.002%），RSS 47.52 MB、phys 16.44 MB。未在真实 `/private/var` 沙盒内运行（当前执行环境不可写该系统目录，已用现有 `/private/var/folders` 路径规范化断言、符号链接别名与深路径 TMPDIR 替代验证）；未实机验证真实桌面 Agent 与菜单交互。

## 普通用户安装体验隔离回归（2026-12-27）

- 打包：`sh ./package.sh` 复用 `./install.sh build`，版本取自 `Info.plist`、架构取自 `uname -m`，产出 `build/Agent-Island-1.0.0-arm64.zip` 与 `.sha256`（文件名随版本/架构变化）。同一环境连续两次运行 SHA-256 相同；临时签名 `codesign --verify --deep --strict` 通过；ZIP 根含 `Agent Island.app` 与 `INSTALL.md`，应用内含主程序、可执行探针、Pi/OpenCode/DSH 集成、`LICENSE` 与 `installation.md`。未做开发者签名或公证。
- 隔离解压与独立运行：`Tests/package.sh` 在临时 HOME 解压 ZIP，校验签名、执行位、资源、架构与说明章节；用解压出的 App 在独立 HOME 执行 `--connect/--disconnect claude` 与 `pi`，验证不依赖仓库或开发工具；模拟退出后同位置替换 App，探针链接仍可执行且签名有效。
- 探针与首次接入：Swift 断言（临时 HOME + 模拟应用包）覆盖 Downloads/AppTranslocation 位置拒绝且不写宿主配置或探针、缺失探针仅在显式 `ensure`/`attach` 后创建、同位置更新 helper 后仍 ready、未知常规文件/外部链接/损坏或临时链接不覆盖、失败配置写入回滚新建探针、最后一个接入断开后只清理自有探针、外部 `~/.notch-island` 链接拒绝；`Tests/install.sh` 增加有效托管链接兼容重定向与未知链接拒绝。
- 源码安装兼容：`Tests/install.sh` 原有暂存安装、升级、Pi 旧版/手改/无收据、批量失败恢复与卸载还原继续通过。
- 命令：`SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 通过（Swift 断言、Hook/DSH/Pi 脚本、`Tests/install.sh`、`Tests/package.sh`、`Tests/measure.py`）。
- 未实测：真实 Finder 拖拽/替换、Gatekeeper 隔离属性与“仍要打开”流程、开发者签名/公证、真实菜单点击/弹窗、真实桌面 Agent 接入与 Pi 宿主升级；以上均为隔离临时 HOME、独立 Socket 与模拟应用包/事件。

## 发布前安装引导与 DSH 0.4.0-rc.1 兼容隔离回归（2026-12-27）

- 复现（用户截图/报告）：从下载 ZIP 直接启动 `Agent Island.app`，直到在菜单接入 Pi 才弹出“无法接入 Pi：请先处理原生探针，检测到 Agent Island 正从系统临时隔离位置（App Translocation）运行…”，此前没有安装引导，且首次打不开时应用内按钮不可用；DSH 升级到 `dsh-v0.4.0-rc.1` 后，随附 `dsh-agent-island` 的 `engines.dsh: ^0.3.0-rc.1` 被官方 `semver.satisfies(runtimeVersion, range, {includePrerelease:true})` 判为不满足（`0.4.0-rc.1` 不在 `^0.3.0-rc.1` 范围）。
- 安装位置引导：`Probe.installIssue` 区分 AppTranslocation 与下载/临时等未安装路径；GUI 普通启动（仅 `.app` 包且非 `ISLAND_TEST`/`--measure`）在启动常驻服务与接入前展示引导，可直接打开 `/Applications`、按需打开“隐私与安全性”并退出临时副本；说明 `~/Applications` 备选、从安装位置重开，以及位置错误与安全拦截的区别。CLI、开发二进制与既有测试流程保持原流程；不静默移动、覆盖、提权或绕过 Gatekeeper，保留探针保护与接入确认。菜单在错误位置仍保留“打开应用程序文件夹/打开隐私与安全性”兜底。
- 包外首次安装指引：新增离线 `docs/installation.html`，随 ZIP 根发布为 `INSTALL.html` 并内置到 `Contents/Resources/installation.html`；含固定系统链接 `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension`、失败手动路径（系统设置 → 隐私与安全性 → 安全性 → 仍要打开）、位置错误与安全拦截区分，以及 DSH 版本边界说明；无外部网络资源或脚本。`docs/installation.md`/`INSTALL.md` 同步说明。
- DSH 兼容：核对 `dsh-v0.4.0-rc.1` 官方源码确认 `plugin-compatibility.ts` 使用 `semver.satisfies(..., {includePrerelease:true})`；`session/event(session,event)`、`session/created(session)`、`session/disposed(session)`、`agent/inbox/claimed({agent,message,turn})`、`agent/error({agent,turn,step,error})`、`approval/asked({id,toolName,callId?,reason?})`、`approval/decided({id,outcome})`、`turn/end({turn,reason})`（含 `aborted`/`interrupted`/`forked`/`error`/`max-tokens`/`blocked`/`completed`）、`tool/call`、`tool/result`（`message.isError` 或 `error`）、`sessionTitle.get(session)`、`user-questions/request` 透传与 `ctx.on` 第三参 options 对象（`prepend`）仍兼容；未发现需要改写的运行时代码，插件清单 `engines.dsh` 更新为有界范围 `^0.3.0-rc.1 || ^0.4.0-rc.1`，保留 `0.3.0-rc.1`/`0.3.0-rc.5`，`0.2.2-rc.5` 与 `0.5.0-rc.1` 不通过，`dsh.bundle.patch`/`platforms` 保持有效。
- 回归覆盖：`Tests/dsh.mjs` 增加清单实际读取与版本边界矩阵（0.2.2-rc.5 拒绝，0.3.0-rc.1/rc.5 与 0.4.0-rc.1/0.4.0 接受，0.5.0-rc.1 拒绝）、`ctx.on` options 对象断言、0.4 事件/审批/提问透传与 `aborted` 回合结束回归；`Tests/main.swift` 增加位置问题分类、启动引导触发条件（仅 GUI 应用包）、隐私链接与手动路径断言；`Tests/package.sh` 校验 ZIP 根与包内实际 `INSTALL.html`/`installation.html` 内容、固定链接、手动路径、无脚本/外链及包内实际 DSH `package.json`；`Tests/install.sh` 校验安装后的 HTML 资源；`package.sh` 校验打包内容与临时签名。
- 独立审查补强：启动引导弹窗改用 macOS 14 `NSApp.activate()` 并设置浮动层/显式前置；旧探针链接指向 Downloads 等非稳定位置的 Agent Island 副本归为可操作 `.damaged` 提示；打包先写临时 ZIP 再替换，失败不留半成品或旧校验文件；`Tests/package.sh` 比对包内 DSH 源文件/清单，`Tests/dsh.mjs` 补齐 `0.3.0-rc.0`/`0.3.0`/`0.4.0-rc.0` 边界。
- 命令与限制：`SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 全量通过（Swift 断言、Hook/DSH/Pi、临时 HOME 安装、打包产物校验与性能）。未在真实 DSH 0.4.0-rc.1 宿主中加载插件实测（仅按官方源码接口与模拟事件验证）；未触发真实 GUI/安装/系统设置或修改宿主配置，未实测真实 Finder 拖拽/Gatekeeper 拦截/“仍要打开”流程；真实 DSH 0.4.0-rc.1 的运行时事件顺序、UI 审批和插件管理器安装仍需手工验收。

## ZIP 安装助手、隐私快捷方式与 DSH 插件安装引导隔离回归（2026-12-27）

- 复现需求：上一轮仅在 `INSTALL.html`/应用内位置引导提供隐私与安全性链接，首次被 Gatekeeper 拦截时 App 自身无法启动；DSH 菜单只备份并打开 Finder，缺少稳定路径/完整性校验、复制路径、未安装/已有插件/版本更新处理，`install.sh connect dsh` 的汇总可能把“只备份+定位”显示为成功。
- ZIP 独立入口：`docs/install-assistant.command` 随 ZIP 根发布为 `安装助手.command`，`docs/open-privacy-security.command`/`docs/open-privacy-security.webloc` 发布为 `打开隐私与安全性.command`/`.webloc`，均固定指向 `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension` 并附手动路径。安装助手只做普通用户目录 `~/Applications` 复制、签名校验、失败回滚、尝试首次打开与直接调起系统设置，不覆盖非本应用目标、不改安全设置、不自动确认；`.webloc` 作为原生快捷方式，`.command` 作为可靠兜底，不要求先放行未公证安装器。应用内位置引导与菜单仍区分 AppTranslocation/下载目录位置问题与 Gatekeeper 安全拦截，普通稳定启动不强制打开系统设置。
- DSH 安装/更新引导：新增 `Sources/App/DSHPlugin.swift`。`validateBundled` 用 `lstat`/canonical 路径校验随包目录与 7 个必需文件均为普通非空文件，校验清单 `name/version/engines.dsh/dsh.bundle.patch/platforms` 与 `index.js` 导出并计算 SHA-256 摘要；`stableBundled` 要求当前应用位于稳定 Applications 目录、包内 helper 完整且插件位于当前应用 `Contents/Resources` 内；`plan` 安全读取 `~/.dsh/profiles/desktop/package.json` 区分未安装/待安装/已有插件（可选读取 `node_modules/dsh-agent-island/package.json` 版本判断一致/需要更新/版本未知）；配置非法时在任何备份前拒绝。`Registry.backupDSH` 仅在确认后备份现有 `package.json`/`cordis.patch.yml`/`pnpm-lock.yaml`，不创建 DSH 配置、不覆盖不同内容的已有备份，并返回新建/复用/跳过明细。
- 界面与 CLI：菜单“管理 Agent → DSH → 安装/更新 DSH 插件…”在确认后弹出结果窗口，直接提供“在 Finder 中显示插件”（`activateFileViewerSelecting` 选中目录）、“复制插件路径”（`NSPasteboard`）、按已核实 bundle id `com.deepseek.dsh` 检测到桌面端时“打开 DSH”，并明确“添加插件 → 本地目录”、更新时先移除/更新再选目录、重启 DSH 的步骤；未安装 DSH 时显示未检测到、不创建配置；已有插件显示版本与更新步骤；所有文案明确“尚未在 DSH 中确认，不代表安装/更新完成”，不编造 DSH URL、不直接改写宿主配置。CLI `--connect/--disconnect dsh` 复用同一计划与备份；未安装/损坏/不稳定路径失败退出，待安装/已有插件输出包含“跳过”避免 `install.sh` 汇总误报“成功”。
- 回归覆盖：`Tests/main.swift` 新增 `testDSHPlugin` 覆盖完整性摘要、缺失文件、稳定/非稳定应用路径、未安装/待安装/已有版本一致与需更新/仅检测到 DSH 应用、非法配置拒绝且不备份、损坏插件不写备份、已有备份哨兵不被覆盖；`Tests/install.sh` 增加 `./install.sh connect dsh` 汇总为跳过、不出现“接入成功”、备份保留；`Tests/package.sh` 在临时 HOME 解压 ZIP 后校验新根文件与无绕过命令，用 stub `open` 隔离执行 `打开隐私与安全性.command`（成功与失败手动兜底）和 `安装助手.command`（复制到 `~/Applications`、签名、打开设置、拒绝覆盖无关目标），并验证发布包 DSH 路径的稳定路径拒绝、未安装、待安装、已有更新、损坏插件与备份保留；`package.sh` 同步校验新根文件、可执行位、固定链接、手动兜底与禁止绕过项；`docs/installation.md`/`installation.html`/`README.md`/`integrations/dsh-agent-island/README.md` 同步。
- 命令与证据：`SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 全量通过（Swift 断言、Hook/DSH/Pi、`Tests/install.sh`、`Tests/package.sh`、`Tests/measure.py`）；打包产物 `build/Agent-Island-1.0.0-arm64.zip` 连续两次 SHA-256 一致（本次 `6d44e383…`），发布版 4 秒空闲 CPU 0.069 ms（0.002%），RSS 37.31 MB，phys 16.31 MB。未打开真实 GUI、未触碰真实 `~/Applications`、真实 `~/.dsh`、真实应用或系统安全设置；测试使用临时 HOME、隔离 Socket、stub `open` 与临时副本。
- 未实测风险与人工复测：① 真实 Finder 双击 `.command`/`.webloc` 是否被 Gatekeeper/终端额外拦截、`open` 调起“隐私与安全性”的时序、AppTranslocation 与 Gatekeeper 提示差异；需在真实桌面手动确认来源可信后点“仍要打开”，并确认正常重启不会强制打开系统设置。② 真实 DSH 桌面插件管理器的本地目录添加/更新/重启重载流程及按钮打开的真实效果未实测；需在非敏感项目按界面步骤确认 DSH 插件生效，并核对未安装/已有插件/版本更新提示。③ 未验证 `安装助手.command` 在真实下载隔离属性下的首次双击行为；若终端受限，可改用 `打开隐私与安全性.command`/`.webloc` 或 `INSTALL.html` 固定链接并按手动路径处理。


## 豆包工作与 WorkBuddy 插件式接入（2026-12-27）

### 证据与真实产品边界

- **豆包工作**：官方帮助中心明确独立客户端为 `DoubaoWork.app`（另有豆包内工作入口和飞书入口，本接入不混用豆包聊天客户端、豆包 CLI、飞书或其他同厂产品）。官方 Hooks 文档（2026-12-22，https://open.doubao.com/document/plugin-docs-center/04-hooks/integration-and-development-spec ）与配置示例（https://open.doubao.com/document/plugin-docs-center/04-hooks/configuration-and-examples ）规定：Hooks 仅支持个人插件，不支持 ISV/商店插件；配置文件固定为插件根 `com.doubao/hooks/hooks.json`；事件仅 `UserPromptSubmit`、`PreToolUse`、`PostToolUse`、`Stop`；Handler 类型 `command`，在 PC 本地执行（`runtime_type=cloud` 任务也在本地执行），stdin 为 UTF-8 JSON，通用字段 `session_id/cwd/hook_event_name/model/permission_mode/runtime_type`，工具字段 `tool_name/tool_use_id/tool_input/tool_response/started_at/ended_at`；`Stop` 表示本轮任务即将结束，不表示会话关闭，本期不支持继续运行输出。个人插件通过豆包客户端上传个人 ZIP 或 `dbx upload` 保存到当前账号生效（官方「个人使用」2026-12-23，https://open.doubao.com/document/review-and-publish/personal-use ）。官方未在 Hooks 文档给出最低客户端版本；帮助中心仅对「AI 同事」标注 V2.39.7+，不能当作 Hooks 最低版本。社区只读元信息与卸载/兼容资料显示 macOS 独立客户端为 `DoubaoWork.app`、bundle ID `com.work.pc.doubao`，版本约 2.31–2.42；本机未安装，未做本地实测。
- **WorkBuddy**：官方更新日志 5.3.5（2026-07-25）写明「WorkBuddy 扩展插件 Hook」（https://www.workbuddy.cn/docs/workbuddy/Changelog ）；WorkBuddy 插件系统将 Hook 列为插件类型（https://www.workbuddy.cn/docs/workbuddy/Plugins ）；官方插件 API 参考（https://www.workbuddy.ai/docs/enterprise/222639535596003328 / https://www.tencentcloud.com/document/product/1316/84469 ）规定插件根 `.codebuddy-plugin/plugin.json`、`hooks/hooks.json`、`${CODEBUDDY_PLUGIN_ROOT}`，可用事件含 `SessionStart/SessionEnd/UserPromptSubmit/PreToolUse/PostToolUse/PostToolUseFailure/PermissionRequest/PermissionDenied/Notification/Stop/StopFailure` 等；本地插件市场清单 `.codebuddy-plugin/marketplace.json` 与本地目录市场由官方插件市场文档支持（https://cloud.tencent.com/document/product/1831/137031 ），WorkBuddy Code CLI 官方 Hooks 文档要求 v1.16.0+（https://cloud.tencent.com/document/product/1831/137030 ）。WorkBuddy 桌面端官方文档说明代码开发模式兼容用户级 `~/.codebuddy/` 配置；桌面端 5.12.3 的官方缺陷记录显示内置插件 hooks 从 `~/.workbuddy/plugins/cache/.../hooks/hooks.json` 加载（Tencent/workbuddy-bench#46）。社区资料对桌面用户级 `settings.json` hooks 路径存在版本冲突（旧版 `~/.workbuddy/settings.json`、5.7+ 国际版 `~/.workbuddy-ai/settings.json`；Tencent/teamai-cli#1273 记录 5.7.6 这些用户级文件未触发），因此本接入**不写入任何 `settings.json`**，只使用官方插件 Hook 与本地插件市场导出，由用户在宿主插件管理中确认。社区只读元信息显示中国版桌面应用为 `WorkBuddy.app`，bundle ID `com.tencent.workbuddy.mac`（5.11+）与旧版 `com.workbuddy.workbuddy`；国际版 WorkBuddy AI（`com.workbuddy.workbuddy-ai`、`~/.workbuddy-ai`）不在本次范围。本机未安装，未做本地实测。

### 实现与能力差异

- 新增 `Agent.doubao` / `Agent.workbuddy`、显示名与通用占位图标、bundle ID 发现/回跳别名、`installed` 基于稳定 `Applications` 中 `DoubaoWork.app`/`WorkBuddy.app` 检测；`connected` 恒为 false，不把导出或账号上传当作已接入。`Registry.change/attach/detach` 拒绝直接写这两类宿主配置，CLI 与菜单走独立插件流程。
- 新增 `PluginIntegration`：用 `lstat`/canonical 路径校验随包插件与本地插件市场必需文件、JSON 结构、事件集合、Handler 仅 `command` 且命令精确匹配、脚本含 `notch-island-hook --agent <agent>` 且不输出 stdout；计算 SHA-256 摘要；要求稳定 Applications 应用路径且插件位于当前 App 包内；用系统 `ditto` 生成 ZIP 并解包校验每个文件；替换旧导出前将旧目录/旧 ZIP 备份为 `.bak-agent-island`（已有备份不覆盖，失败回滚）；`disconnect` 仅清理自有当前导出并移除空导出目录、保留备份，拒绝符号链接的 `~/.notch-island`/`export` 祖先；不修改宿主配置、不登录账号、不联网、不轮询。菜单与 CLI 导出在用户确认后按需安装原生探针 `~/.notch-island/bin/notch-island-hook`（插件依赖该探针；冲突时不导出，导出失败回滚新建探针）；`hasAnyConnection` 计入仍存在的插件导出，断开最后一个常规 Agent 不会移除插件仍依赖的探针。
- 菜单「管理 Agent → 豆包工作/WorkBuddy → 准备…插件…」先显示配置预览（插件名/版本、事件、Hook 命令、脚本与隐私边界）和导出路径，确认后仅导出并显示结果窗口（Finder 显示、复制 ZIP/插件路径、按需打开宿主）；未安装宿主时提示但不导出。CLI `--connect` 输出「跳过自动安装（需在宿主插件管理中确认，当前不代表安装完成）」，`--disconnect` 输出「跳过自动移除」，`install.sh` 汇总计入跳过，不误报成功；`uninstall` 清理自有导出包。
- 豆包工作插件：`integrations/doubao-agent-island/`，`plugin.json` + `com.doubao/hooks/hooks.json` + `com.doubao/hooks/agent-island.sh`。事件映射：`UserPromptSubmit→working`、`PreToolUse→tool_start`、`PostToolUse→tool_end`（`tool_response`/`isError` 等错误标记时摘要「工具执行失败」）、`Stop→done`。能力差异：无 `session_start/session_end`、无审批/等待事件、无独立错误事件（`Stop` 不按失败猜测）；`prompt`、`tool_input` 正文、`tool_response` 正文、`last_assistant_message` 均不进入事件；探针仅传会话 ID、`cwd`、工具名/调用 ID 与安全摘要（文件名/已知可执行名）。
- WorkBuddy 插件：`integrations/workbuddy-agent-island/` 为本地插件市场（`.codebuddy-plugin/marketplace.json` + `plugins/agent-island/...`），插件内含 `.codebuddy-plugin/plugin.json`、`hooks/hooks.json`、`hooks/agent-island.sh`。事件映射：`SessionStart→session_start`、`SessionEnd→session_end`、`UserPromptSubmit→working`、`PreToolUse→tool_start`、`PostToolUse→tool_end`、`PostToolUseFailure→tool_end`+「工具执行失败」、`PermissionRequest→pending`、`Notification(permission_prompt/elicitation_dialog)→pending`（其他通知类型忽略）、`Stop→done`、`StopFailure→error`。`prompt`、`tool_input` 正文、`tool_response` 正文、`transcript_path`、`message`、`last_assistant_message` 均不进入事件；不返回放行/阻断决策。

### 隔离验证

- 临时 HOME、隔离 Unix Socket、脱敏合成事件；未安装或运行真实豆包工作/WorkBuddy，未读写真实 `~/.notch-island/`、宿主配置、账号或对话。
- Swift 断言：`PluginHost` 两款插件的必需文件/清单/事件/命令/脚本完整性摘要；缺失文件、篡改 Hook 命令、非稳定应用路径、损坏随包插件均拒绝且不产生导出/备份；宿主未安装时拒绝导出且不创建目录；模拟 `DoubaoWork.app`/`WorkBuddy.app` 后 `plan` 从 `fresh` 到 `existing`、再次导出检测旧导出被修改并生成 `.bak-agent-island` 备份、备份内容逐字节保留、`removeExport` 仅清理当前导出并保留备份；`Registry.connected` 恒 false、`change/attach` 拒绝直接写宿主配置；`Registry.installed` 识别模拟应用；新图标与 Agent 名称通过。
- `Tests/hook.py`：通过真实随包插件脚本调用原生探针，验证豆包工作 4 个事件与 WorkBuddy 10 个事件映射、工具失败/审批/错误/会话结束、`SECRET` 提示词/工具参数/工具结果/回复/转录字段均不出现在发送行、探针缺失时脚本静默退出 0；原有 9 类 Agent 兼容断言继续通过。
- `Tests/install.sh`：临时 HOME 中 `connect doubao/workbuddy` 在未装宿主时失败且不导出；模拟宿主后导出目录/ZIP、输出含「跳过」与「不代表安装完成」且无「接入成功」、批量汇总计入跳过、二次导出备份、`disconnect` 清理当前导出并保留备份。
- `Tests/package.sh`：发布 ZIP 内含两款集成且与源码逐字节一致；解压后独立 App 在临时 HOME 完成未安装失败、模拟宿主导出、ZIP 解包校验根 `plugin.json`/`marketplace.json`/hooks/脚本 `--agent` 标记、二次导出备份、`disconnect` 清理与备份保留、损坏随包插件/非稳定路径拒绝且不导出。
- 全量 `SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 通过；发布版 4 秒空闲 CPU 0.136 ms（0.003%），RSS 38.95 MB，phys 16.50 MB。

### 未验证项与待确认问题

1. 本机未安装真实豆包工作桌面端：未验证个人插件 ZIP 上传入口（官方帮助「插件·技能·伙伴 → 插件 → 添加」与社区「市场/管理 → 添加 → 上传插件」的界面差异）、Hooks 最低客户端版本、账号同步后本地 Hook 命令的实际执行与真实事件顺序；需在非敏感工程按导出结果步骤上传 ZIP 并观察。
2. 本机未安装真实 WorkBuddy 桌面端：未验证 5.3.5+ 桌面端插件页是否接受本地插件市场目录、桌面端与内置 `codebuddy` CLI 的插件根是否一致、普通工作模式与代码开发模式的 Hook 加载差异、`PermissionRequest`/`Notification` 真实审批触发；需在非敏感工程用本地市场安装 `agent-island` 并核对。
3. 未验证 Windows 下插件命令（当前脚本以 `sh` 调用，仅 macOS 优先；未声明 `commandWindows`）、真实菜单点击/结果窗口按钮、真实 Finder 显示与宿主打开动作。

## 轻量化外置插件、探针/恢复修复与官方图标隔离回归（2026-12-28）

> 本节之后，上一节及更早记录中“应用内导出/校验/清理 DSH、豆包工作、WorkBuddy 插件包和旧导出目录”的行为已由轻量方案取代：主应用不再分发或管理这三款外置插件。

### 范围与实现

- **主应用与 11 类事件**：`Agent` 继续接收全部 11 款事件，`Store` 行为不变（保留备份收据、手改 Pi 保护、终态冻结计时、登录与用户偏好）；8 款直接接入继续由主应用管理。DSH、豆包工作、WorkBuddy 改为三个按需独立下载 ZIP：`dsh-agent-island.zip`、`doubao-agent-island.zip`、`workbuddy-agent-island.zip`，插件版本升为 `1.1.0`（区别旧导出 `1.0.0`）。主应用 `install.sh build`/`package.sh` 不再把三者打入 `Contents/Resources/integrations`；删除 `DSHPlugin.swift`、`PluginIntegration.swift` 及 App/CLI 对三者的宿主检测/版本判断、插件导出校验、旧导出清理/备份、复杂弹窗。
- **轻量说明与探针**：菜单对三者只提供安装说明；DSH 说明直连本机 Socket、无需原生探针；豆包工作/WorkBuddy 使用共享原生探针。菜单“管理 Agent → 原生探针：状态”始终提供“安装/修复原生探针…”与“移除原生探针…”确认入口，即使未接入任何普通 Agent 也可用；不再根据旧导出目录推断探针需求；`Registry.detach` 断开不再调用 `removeIfOwned`，断开最后一个普通 Agent 不自动删除共享探针（仅显式移除时清理自有链接）。旧 CLI `--connect/--disconnect dsh|doubao|workbuddy` 只输出“跳过”外置步骤提示，不虚报成功，不导出、不改写/删除旧导出目录、未知文件、脱敏 DSH 配置或用户备份；`uninstall` 同样保留这些路径。
- **CLI 探针与 Pi 提示**：CLI `--connect` 改为复用 `Registry.attach`（先校验/按需安装探针，配置写入失败回滚新建探针），不再直接 `setup.change` 造成假成功；配置已接入但探针缺失时 CLI/菜单修复分支可达并只修复探针、不改宿主配置；Pi 手改或无收据提示明确“先备份并手动移走文件；如有旧收据先 `disconnect pi` 清理旧收据，再 `connect pi`”，install 安装提示与菜单/CLI 一致。
- **特定缺陷修复**：`integrations/dsh-agent-island/index.js` 标记 disposed 状态并清空等待，`approval/asked` 的 `setImmediate` 与 `user-questions/request` 延迟回调在 disposed 后不再复活会话（`Tests/dsh.mjs` 新增 race1/race2/race3 与 interrupted/session_end 后迟到 tool/result/step/approval 回归）；`Sources/Hook/main.swift` 移除不安全的任意 `tool_input.ToolName` 摘要透传（`Tests/hook.py` 对六类原生 Agent 注入 `SECRET_ToolName` 断言不透传）；`Desktop.requestSnapshot` 使用可取消 `SnapshotToken`，断开/忽略立即取消并在 `Recovery.snapshot` 各循环检查及时停止、主线程回填前复核 token 与实时资格；Codex 补录以 rollout 文件修改时间为界比较同目录 `codex` 进程启动时间，避免新进程误补旧任务；移除 `Store.approvalDelay`、`Recovery.log` 未用 `anchor`、`Registry.prepareDSH/backupDSH/dshDependency` 等死分支；Swift 测试按 Store/元数据/Registry/Recovery/Logo 拆分并去除重复 Antigravity 测试（Swift 源码 3701→2732 行、Swift 测试 1660→1281 行，删除外置插件旧测试后新增覆盖见下）。
- **官方彩色图标**：豆包工作、WorkBuddy 去除假 SVG，改为优先 `NSWorkspace` 按运行宿主 bundle ID、`urlForApplication(withBundleIdentifier:)` 与 `/Applications`、`~/Applications` 安装路径读取宿主官方 App 图标（`.isTemplate = false` 原色显示）；未安装时使用随包 `Resources/AgentIcons/doubao.png`（豆包工作官网 https://www.doubao.com/work 引用的官方 76×76 PNG `doubaowork_website_logo_76.png`，2026-12-28 获取）与 `workbuddy.svg`（WorkBuddy 官网 https://www.workbuddy.cn/ 引用的官方 `assets/logo.svg`，2026-12-28 获取）兜底，来源记录在 `Resources/AgentIcons/SOURCES.md`。实际 App 图标找到后才缓存，兜底图不占据实际图标缓存，宿主后启动/安装时下次查询会升级为真实 App 图标；全流程仅本地资源与 `NSWorkspace`，不联网。菜单行与 SwiftUI 列表均按原色渲染。
- **安装助手与打包**：`docs/install-assistant.command` 覆盖前要求 bundle ID + 安装标记 + 真实目录（不再仅凭 ID 覆盖未知同 ID 包）；旧应用移出到独立 `.agent-island-previous.*` 备份目录，EXIT/失败回滚不会删除仍保留的 `previous.app`。`package.sh` 先在临时目录生成并校验主包与三个独立插件 ZIP（根结构、隐藏 `.codebuddy-plugin` 清单、脚本执行位、DSH 0.3/0.4 范围与 1.1.0 版本、内置 `INSTALL.md`、过期 README 不带入、主包不含三款插件、签名/架构/说明）及全部 SHA-256，全部通过后才事务式替换 `build/` 原有 ZIP/校验和，失败保留旧哈希与旧包；预检输出路径冲突也早于任何替换失败。
- **测试边界与性能脚本**：`Tests/hook.py` 单独运行也强制在临时目录创建临时 `HOME` 与隔离 Socket（不碰真实 `~/.notch-island/`）；`check.sh`、`Tests/hook.py`、`Tests/measure.py` 将 HOME 与 Socket 路径分离，Socket 使用短文件名（必要时用 `/var` 别名缩短）以确保在深 `TMPDIR` 下仍低于 `sockaddr_un` 104 字节上限；`Tests/measure.py` 改为从打包 App 复制到临时 `~/Applications`（验证 CLI 稳定路径与探针），DSH 模块取仓库独立插件源，事件通过真实探针同步发送（不再遗留后台 shell 子进程），消除发布性能采样前活动未结束/事件重排竞态；`Tests/install.sh`、`Tests/package.sh` 覆盖探针修复、失败回滚保留旧包、旧导出/备份不误删、Pi 手改提示与配置恢复；隔离 staging 在源码/打包输入未变时复用已建 `build/Agent Island.app`（输入更新仍重建），避免门禁内多次重复编译导致隔离验证超时，不减少任何断言。

### 本次隔离实测（2026-12-28，macOS 27.2.1 arm64、Swift 6.4.2 CLT、Node 24.21.0）

- `SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 全量通过（临时 `HOME`/隔离 Socket；Swift 断言、真实探针 Hook、DSH 关闭竞态、Pi、临时 HOME 安装/回滚/旧导出保留、四 ZIP 打包/签名/隐藏清单/执行位/哈希、DEBUG 功能与发布版性能）。
  - 冷启全量约 53.7 秒。Hook 本次首调 111.010 ms；失联 100 次 P50/P95/最大 2.519/3.264/4.670 ms（0 次 >5 ms）；连接 50 次 3.623/3.827/6.708 ms（1 次 >5 ms）。DSH 失联同步回调约 0.018 ms。
  - DEBUG 空闲 CPU 0.018%；发布版 4 秒空闲 CPU 0.046 ms（0.001%），RSS 47.81 MB，phys 16.55 MB。
- 另以 `TMPDIR` 长度 80 字节（模拟隔离验证环境）复跑 `SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 全量通过（约 43.3 秒）：Hook 首调 95.334 ms；失联 P50/P95/最大 2.529/3.163/4.192 ms（0 次 >5 ms）；连接 2.976/3.093/3.136 ms（0 次 >5 ms）；DSH 回调约 0.015 ms；DEBUG 空闲 CPU 0.016%；发布版 4 秒空闲 CPU 0.038 ms（0.001%），RSS 47.66 MB，phys 16.47 MB。
- `sh ./package.sh` 产出并校验：`build/Agent-Island-1.0.0-arm64.zip`（`f4ff46cf…`）、`build/dsh-agent-island.zip`（`cf0b4401…`）、`build/workbuddy-agent-island.zip`（`7d80044c…`）、`build/doubao-agent-island.zip`（`3d20bb08…`），各带同名 `.sha256`；连续两次打包全部 SHA-256 一致，主包无三个外置插件；独立插件 ZIP 解包根结构/隐藏清单/脚本可执行/说明与版本 `1.1.0` 通过。`Tests/package.sh` 还验证安装助手拒绝同 ID 未知包、替换失败恢复旧应用、双失败时 `previous.app` 保留、CLI 探针修复/回滚、旧导出目录与备份不删除、同位置升级、打包路径冲突时旧 zip/哈希保持不变。
- Swift 断言覆盖：11 款 Store 接收/重复终态/冻结计时/后台 Pi 归档、Probe 位置与冲突保护/失败回滚/断开保留探针、外部插件拒写且旧导出哨兵不动、Recovery 取消及时停止与 Codex 进程启动时间边界、豆包/WorkBuddy 官方兜底图标可加载且非模板渲染。

### 未实测与限制（精确边界）

- 本机未安装真实豆包工作/WorkBuddy 桌面端：未实机验证真实宿主 App 图标读取路径与画面、豆包个人 ZIP 上传/授权界面、最低客户端版本与真实事件顺序、WorkBuddy 桌面端本地市场安装/真实审批与错误事件；目前仅验证 `NSWorkspace` 逻辑、内置官方静态图来源与脱敏合成事件。
- 未在真实 DSH 0.3/0.4 桌面端实机加载独立 `dsh-agent-island.zip`（仅按官方接口与模拟事件验证版本边界、事件/审批/提问/销毁竞态）；DSH 0.4 仍需手工验收。
- 未触发真实 Finder/Gatekeeper/“仍要打开”、真实安装助手双击、真实菜单点击/弹窗、真实宿主升级或真实桌面 Agent 接入；未做开发者签名或公证，未 push 或安装到真实用户环境。所有测试均使用临时 `HOME`、隔离 Socket、模拟应用包/事件与 stub `open`，未修改真实 `~/.notch-island/`、`~/.dsh`、用户配置或系统安全设置。

## 轻量化封包复核修复隔离回归（2026-12-28）

- **旧应用参数拦截**：`install.sh` 在调用任何新旧 App CLI 前拦截 `dsh/doubao/workbuddy` 的 `connect/disconnect`，输出跳过与 `INSTALL.md` 说明并计入混合汇总；`Tests/install.sh` 用模拟旧 CLI 断言只收到普通 Agent 参数、旧导出哨兵与 DSH 配置不变。
- **探针移除祖先保护**：`Probe.removeIfOwned` 复用 `directoryProblem()`，`~/.notch-island` 或 `bin` 为符号链接时拒绝沿链接删除备份内的自有探针链接；Swift 断言覆盖两种祖先软链与链接保留。
- **DSH 迟到子事件**：根 `session_end` 后迟到的子 `session/created`、`turn/start`、`tool/result` 不再清除 tombstone 或重启父任务，显式根 `turn/start` 仍可重开同一会话；`Tests/dsh.mjs` 增加对照断言，普通子会话折叠逻辑保持。
- **打包回滚与冲突隔离**：`package.sh` 在发布失败且旧产物恢复 `mv` 失败时保留非空 `backupdir` 并打印备份路径，仅移除空目录；`Tests/package.sh` 用 `mv` 故障注入断言旧包内容留在备份目录并可恢复。打包路径冲突测试的临时备份改放 `build/conflict-save.*` 并在 EXIT 复原，不再把真实发布 ZIP 移入自动删除的 HOME。
- **安装助手 TOCTOU/占用保护**：`docs/install-assistant.command` 在 `ditto` 后复核目标树指纹（含路径、inode/类型、权限位、大小、纳秒 mtime 与普通文件 SHA-256 内容、链接目标）；复制期间目标新出现、等长同 mtime 内容改写、权限位变化、变为软链、移入备份对象发生同类变化时安全终止且不覆盖；恢复时目标被占用不覆盖/嵌套移动/删除未知对象并保留报告备份。`Tests/package.sh` 覆盖目标新出现/软链/新增文件/权限变更/等长同 mtime 内容变更以及备份对象追加/权限/等长同 mtime 内容变更与恢复占用故障注入。
- **Socket 隔离与清理**：`check.sh` 改用独占短目录 `ic.XXXXXXXX`，按字节校验收敛到 `sockaddr_un` <104 字节（深 `TMPDIR` 80 字节与 `/private/var`→`/var` 别名候选），EXIT 仅清理自己创建的目录；移除未使用的 Hook Socket 路径，`Tests/hook.py` 维持独立临时 HOME/Socket，并清理可能残留的 `.lock`。
- **确定性 ZIP**：`package.sh` 改用系统 `/usr/bin/zip -X -y -q -@`，固定 `LC_ALL=C` 排序、`LC_ALL=en_US.UTF-8`/`TZ=UTC` 写包并保留隐藏目录、空目录、执行位与符号链接；不再产生随 atime/mtime 变化的 0x5855 extra 字段。连续两次打包四组 SHA-256 一致，`ditto -x -k` 解压后中文名、签名、执行位与内容逐字节校验全部通过（当前产物 `build/*.zip` 的 ZIP extra 列表均为空）。
- **测试路径与文档**：`Tests/RegistryTests.swift` 对 `/tmp`、`/private/tmp` 下的 Downloads 模拟 App 校验准确的“临时或已失效”损坏提示，其他路径仍校验“非稳定位置”，并新增 `attach` 拒绝且链接/配置不覆盖断言；`docs/installation.md` 调整为先在菜单断开/按需移除探针再退出，豆包工作与 WorkBuddy `INSTALL.md` 菜单层级对齐为“管理 Agent → 安装/修复原生探针…”/“管理 Agent → 移除原生探针…”；清除 `Tests/LogoTests.swift` 末尾多余空行。
- **命令证据**：`SWIFTPM_FLAGS=--disable-sandbox ./check.sh` 全量通过（含重复打包哈希一致、四 ZIP 解压校验、Swift 断言、Hook/DSH/Pi、临时 HOME 安装/回滚/占用/TOCTOU 回归与性能脚本）；另在 `TMPDIR` 为 80 字节深路径下复跑同一命令全量通过。所有测试使用隔离临时 HOME/Socket 与 stub，未触碰真实 HOME、宿主配置或系统设置。
