# Agent Island

> 你的 AI 编程 Agent 正在等审批，而你切到了另一个窗口。

macOS 14+ 原生灵动岛状态监控：主屏顶部三个数字汇总**运行中 / 待处理或出错 / 已完成未读**，悬停展开逐条会话，点击卡片切回宿主。纯 Swift + AppKit/SwiftUI，零依赖、无轮询；Unix Socket 事件驱动，空闲销毁面板。无联网、无遥测，不采集提示词或对话正文。

![Agent Island 展开态](docs/assets/hero.png)

## 界面预览

| 收起态（3 个数字） | 展开态（多款 Agent 同屏） |
| :---: | :---: |
| ![收起态](docs/assets/compact.png) | ![展开态](docs/assets/detail.png) |

截图由仓库自带离线调试模式真实渲染；`hero.png` 为渲染图叠加深色背景，非手工 P 图。

## 支持的 Agent

| Agent | 配置入口 | 实测状态 |
| :--- | :--- | :--- |
| Antigravity | `~/.gemini/config/hooks.json` | 已实机验证 |
| DeepSeek Harness (`dsh`) | 本地插件 `dsh-agent-island` | 已实机验证 |
| Claude Code | `~/.claude/settings.json` | 隔离测试通过 |
| Codex | `~/.codex/hooks.json` | 隔离测试通过；接入后需在 Codex CLI 执行 `/hooks`，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks 允许（`connect` 会提示） |
| Cursor | `~/.cursor/hooks.json` | 隔离测试通过；暂不支持原生审批 Hook |
| Gemini CLI | `~/.gemini/settings.json` | 隔离测试通过 |
| GitHub Copilot CLI | `~/.copilot/hooks/agent-island.json` | 实验性；字段随 CLI 版本变化 |
| OpenCode | `~/.config/opencode/plugins/agent-island.js` | 隔离测试通过 |
| Pi | `~/.pi/agent/extensions/agent-island.js` | 隔离测试通过 |

## 安装与接入

需要 Command Line Tools（Swift 5.9+），不需要 npm。普通用户执行，不要 sudo：

```sh
git clone https://github.com/qianqianfkg-netizen/agent-island.git && cd agent-island
./install.sh                         # 编译、安装、启动；不改 Agent 配置，不设登录项
./install.sh install --login antigravity dsh
./install.sh connect claude codex cursor gemini copilot opencode pi
./install.sh connect antigravity
./install.sh connect dsh             # 备份 desktop 配置，打印本地插件目录
```

DSH 需在插件管理器添加打印出的本地目录（或仓库 `integrations/dsh-agent-island/`）并启用。旧版 Notch Island 与本应用共用 Socket 路径，请先卸载原版。为兼容上游路径约定，二进制名仍为 `NotchIsland`，状态目录仍为 `~/.notch-island/`。

菜单或 `./install.sh disconnect <agent>` 可断开；`./install.sh uninstall` 恢复配置并移除应用，保留备份。接入前先读 [验证与限制](docs/validation.md)。

## 后台 Pi（RPC）

Codex/AGY 的 MCP 执行与审查由 Pi RPC 模式运行，不创建独立可读窗口。Pi 扩展仅当 `ctx.mode === "rpc"` 时给事件加可选 `background` 标记（已贯通扩展、探针与 App）；不根据窗口、命令行或会话内容猜测。后台 Pi 卡片显示轻量“后台”标识，维持运行中/待处理/已完成三个计数，子智能体会话折叠到父卡片，不能影响交互父卡归档。点击后台卡片不会尝试回跳，正常完成提示音默认静音。

菜单新增“后台任务完成后归档”，持久化可选：立即、5 秒（默认）、15 秒、30 秒、1 分钟、永不。仅后台 Pi 正常完成套用该归档；出错与待处理不套用短倒计时，仍保留提醒与手动关闭；新活动会取消旧倒计时，重复完成不续期，Pi 退出不会让正常完成永久残留。同一 session id 由 RPC 切回普通交互或未知模式后立即清除后台标记与短倒计时，不再沿用后台自动归档；折叠子会话事件不改变父会话模式。点击后台卡片只归档已读，不执行 tmux/WezTerm 跳转。普通 Pi、未知模式与其他 Agent 行为不变。

## 验证

```sh
./check.sh                  # Swift 断言 + 原生 Hook/DSH 插件隔离测试
sh Tests/install.sh         # 临时 HOME 安装、升级、还原
/usr/bin/python3 Tests/measure.py  # 先 build，短暂展示测试面板测内存
```

架构与实测基线见 [docs/validation.md](docs/validation.md)，DSH 插件见 [插件说明](integrations/dsh-agent-island/README.md)。MIT 许可见 [LICENSE](LICENSE)。
