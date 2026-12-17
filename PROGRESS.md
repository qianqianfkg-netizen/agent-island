# PROGRESS.md — Agent Island
更新: 2026-12-17 | 代码基线: 3acb978 | 工作树: clean | 活跃任务: 无
## 一、当前基线
macOS 14+，SwiftPM，无第三方依赖。原版 6217ed2 的同步审批和轮询已移除，本地 `~/Applications/Agent Island.app` 已重装并运行最新构建。
八种 Agent 内嵌矢量标识；展开时按 agy 会话 ID 只读查工作区目录名和聊天标题，不取正文。自定义项目别名不在此索引字段中。
DSH 读取手动或生成的会话标题，跳过首条消息截断；按会话与请求编号追踪审批。全部 harness 同一轮重复终态不再刷新卡片；原生 hook（root 优先、抑制子智能体正常终态与标题覆盖）与 DSH 子智能体 Session（抑制子会话 `done`/`session_end`）均归并到根父卡片。Recovery 已识别 Antigravity `PLANNER_RESPONSE` 终态，避免已结束会话误补录为运行中。
## 二、生效中决策与已知坑点
Antigravity 无审批 Hook；已移除 tool_start 超时猜测“疑似等待审批”，长耗时工具保持运行态，仅真实 .pending/ask_question 触发待处理。
CLT 无 XCTest 和 SwiftUI State 宏，测试使用 Swift 断言。禁止探针等待回执和自动修改配置。
macOS 14 起忽略强制激活标志，回跳需验证前台并可回退到 NSWorkspace。Antigravity 按目录时间筛选，深层日志单独更新时可能漏记。
Codex 存量补录按 rollout cwd 匹配本机存活进程；proc_pidinfo 读不到外部进程 cwd 时宁可不补录。agy 的应用前台别名是 `Antigravity`/`antigravity`，hook 在 `--parent` 指向宿主进程时上报该别名，focus 归档可命中。
Copilot PascalCase 是官方别名；当前注册原生 camelCase 事件名并补齐权限与错误事件。
## 三、下一步入口
若使用 DSH 桌面端，在插件管理器重载新版 `dsh-agent-island`；用户在真实 agy 会话中复核已无误报审批、嵌套子智能体不提前关闭父卡片且重启后不误补录已完成会话。DSH 双会话运行/待审批与 Codex 重启补录仍待外部实机确认。
## 四、近期里程碑
- 3acb978 全 harness 子智能体归并父卡片、重复终态去重并移除 agy 4 秒猜测审批。
- ede58ad 签名包、显式登录项、可逆安装及跨探针验证。
- 967836b 工具失败不再污染整轮，DSH 有界串发，原生输入与写入限时；修复回跳、宿主归属、补录与并行审批文案。
- 1841960 按指针屏幕坐标核验进出事件，避免面板缩放误触收起。
- a0c7d73 补齐八种品牌标识，隔离 agy 桌面与 IDE 标题缓存，审批及错误提示优先。
## 五、最近实测基线
2026-12-15：SWIFTPM_FLAGS=--disable-sandbox ./check.sh 全绿，隔离 Swift 测试复现并消除 4 秒超时猜测审批误报；当时尚未执行 `./install.sh install` 重装，运行中仍为旧包。
2026-12-17：修复 Hook root 优先折叠与子智能体终态/标题抑制、DSH 子会话 `session_end` 拦截、Recovery `PLANNER_RESPONSE` 终态识别；`SWIFTPM_FLAGS=--disable-sandbox ./check.sh`、`code_guard.py --scan`、`context_lint.py` 全部通过，独立只读 Code Review PASS；执行 `./install.sh install` 重装并验证运行中二进制已更新、不含旧版猜测审批字符串。
