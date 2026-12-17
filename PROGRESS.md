# PROGRESS.md — Agent Island
更新: 2026-12-15 | 代码基线: 3a1785e | 工作树: dirty(子智能体归并/重复终态/agy 误报审批修复待提交) | 活跃任务: 三项完成待审
## 一、当前基线
macOS 14+，SwiftPM，无第三方依赖。原版 6217ed2 的同步审批和轮询已移除。
八种 Agent 内嵌矢量标识；展开时按 agy 会话 ID 只读查工作区目录名和聊天标题，不取正文。自定义项目别名不在此索引字段中。
DSH 读取手动或生成的会话标题，跳过首条消息截断；按会话与请求编号追踪审批，提问结束后清除相应等待状态。全部 harness 同一轮的重复终态（Stop/错误/turn/end）不再刷新卡片；点击清除按 turn generation 识别，不受迟到重复事件干扰。原生 hook 对带 parent/root id 且未显式标为根会话的事件归并到父会话；DSH 子智能体 Session 按 parentSession/origin 归并到根父卡片，均不单独占用 Island 卡片（安装后实机待验证）。
## 二、生效中决策与已知坑点
Antigravity 无审批 Hook；已移除 tool_start 超时猜测“疑似等待审批”，长耗时工具保持运行态，仅真实 .pending/ask_question 触发待处理。用户确认按此方案修复。
CLT 无 XCTest 和 SwiftUI State 宏，测试使用 Swift 断言。禁止探针等待回执和自动修改配置。
macOS 14 起忽略强制激活标志，回跳需验证前台并可回退到 NSWorkspace。Antigravity 按目录时间筛选，深层日志单独更新时可能漏记。
Codex 存量补录按 rollout cwd 匹配本机存活进程；proc_pidinfo 读不到外部进程 cwd 时宁可不补录。agy 的应用前台别名是 `Antigravity`/`antigravity`，hook 在 `--parent` 指向宿主进程时上报该别名，focus 归档可命中。
Copilot PascalCase 是官方别名；当前注册原生 camelCase 事件名并补齐权限与错误事件。
## 三、下一步入口
提交全部 harness 的子智能体归并与重复终态去重改动；安装并重启 Island、重载 DSH 插件后，用户在 agy 与 DSH 用真实完成会话实测点击消除，并确认多子智能体（含嵌套）只计一条、新一轮任务能重新显示。DSH 双会话运行/待审批与 Codex 重启补录仍待外部实机确认。
## 四、近期里程碑
- ede58ad 签名包、显式登录项、可逆安装及跨探针验证。
- 967836b 工具失败不再污染整轮，DSH 有界串发，原生输入与写入限时；修复回跳、宿主归属、补录与并行审批文案。
- 1841960 按指针屏幕坐标核验进出事件，避免面板缩放误触收起。
- a0c7d73 补齐八种品牌标识，隔离 agy 桌面与 IDE 标题缓存，审批及错误提示优先。
- 2af484b DSH 分行显示项目和任务标题，避免并行工具覆盖审批、即时拒绝误提醒。
## 五、最近实测基线
2026-12-14：SWIFTPM_FLAGS=--disable-sandbox ./check.sh 通过（Store、Hook 子智能体归并、Recovery 过滤与 DSH）；重复终态修复经独立只读 Code Review PASS；子智能体归并待安装后实机确认。
2026-12-15：SWIFTPM_FLAGS=--disable-sandbox ./check.sh 通过（全 harness 重复终态去重、Hook 父 id 泛化、DSH 子智能体/嵌套 Session 归并测试）；隔离测试复现 DSH 子智能体独立卡片与终态后活动刷新，修复后断言通过。独立只读审阅发现 3 项已修：嵌套子智能体归并到根、Hook 自引用/根标记防误并、迟到旧终态不覆盖新终态；仍未安装或实机确认。
2026-12-15：隔离 Swift 测试先复现 agy 慢工具被标“疑似等待审批”（失败），移除超时猜测后 `./check.sh` 全绿；真实 agy 日志存在 89–184 秒正常完成工具，证实 4 秒超时必然误报。
