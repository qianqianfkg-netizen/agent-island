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
| 豆包工作 | 个人插件（`com.doubao/hooks/hooks.json`，导出 ZIP 后在豆包工作客户端上传启用） | 官方 Hooks 规范核对；本机未安装真实客户端，隔离测试通过 |
| WorkBuddy | 本地插件市场（`.codebuddy-plugin/plugin.json` + `hooks/hooks.json`，在 WorkBuddy 插件管理中安装启用） | 官方插件 Hook 规范核对（桌面端 5.3.5+）；本机未安装真实客户端，隔离测试通过 |

## 安装与接入

普通用户直接使用维护者打出的 ZIP：解压后双击 `安装助手.command`（复制到 `~/Applications`、尝试首次打开并直接打开“系统设置 → 隐私与安全性”），或手动拖入“应用程序”后双击 `打开隐私与安全性.command`/`.webloc` 处理未公证拦截。已正常运行的每次启动不会强制打开系统设置；详细步骤见 [安装说明](docs/installation.md)。

从源码安装需要 Command Line Tools（Swift 5.9+），不需要 npm。普通用户执行，不要 sudo：

```sh
git clone https://github.com/qianqianfkg-netizen/agent-island.git && cd agent-island
./install.sh                         # 编译、安装、启动；不改 Agent 配置，不设登录项
./install.sh install --login antigravity dsh
./install.sh connect claude codex cursor gemini copilot opencode pi
./install.sh connect antigravity
./install.sh connect dsh             # 校验稳定位置/插件完整性，备份 desktop 配置并打印本地插件目录与确认步骤
./install.sh connect doubao          # 校验并导出豆包工作个人插件 ZIP/目录（需在豆包工作客户端上传启用）
./install.sh connect workbuddy       # 校验并导出 WorkBuddy 本地插件市场目录/ZIP（需在 WorkBuddy 插件管理安装）
```

### 豆包工作与 WorkBuddy（插件式手动接入）

两者都只使用官方插件 Hook 接口，由 Agent Island 校验随包插件、预览配置、备份旧导出包并生成导出目录/ZIP；**不直接改写宿主配置、不登录或上传账号、不自动安装插件**，导出成功不代表已接入，仍需在宿主插件管理中确认。

- **豆包工作**：仅支持独立桌面客户端 `DoubaoWork.app`（不包含豆包聊天客户端、豆包 CLI、飞书入口）。菜单「管理 Agent → 豆包工作 → 准备豆包工作插件…」或 `./install.sh connect doubao` 导出 `doubao-agent-island.zip`；在豆包工作「插件·技能·伙伴 → 插件 → 添加/上传插件」上传个人 ZIP 并启用。Hooks 仅支持个人插件，事件为 `UserPromptSubmit/PreToolUse/PostToolUse/Stop`，没有会话开始/结束、审批或独立错误事件。
- **WorkBuddy**：面向腾讯 WorkBuddy 桌面端（`WorkBuddy.app`，5.3.5+ 官方更新日志起支持扩展插件 Hook；不包含 WorkBuddy AI 国际版或 WorkBuddy Code IDE 插件）。菜单「管理 Agent → WorkBuddy → 准备 WorkBuddy 插件…」或 `./install.sh connect workbuddy` 导出本地插件市场目录与 ZIP；在 WorkBuddy 插件页面添加本地插件市场后安装启用 `agent-island`，或按提示由你自行执行 WorkBuddy Code CLI 的 `/plugin marketplace add <目录>` 与 `/plugin install agent-island@agent-island-local`。
- 详细接口来源、能力差异与未验证项见 [验证与限制](docs/validation.md) 及 `integrations/*-agent-island/README.md`。

DSH 在菜单“管理 Agent → DSH → 安装/更新 DSH 插件…”确认后，可直接在 Finder 显示并选中随包插件目录、复制完整路径，再在 DSH 桌面插件管理器选择本地插件目录确认；已有插件会提示更新步骤，未安装 DSH 不会创建配置或误报成功。旧版 Notch Island 与本应用共用 Socket 路径，请先卸载原版。为兼容上游路径约定，二进制名仍为 `NotchIsland`，状态目录仍为 `~/.notch-island/`。

菜单或 `./install.sh disconnect <agent>` 可断开；`./install.sh uninstall` 恢复配置并移除应用，保留备份。接入前先读 [验证与限制](docs/validation.md)。

## 后台 Pi（RPC）
Codex 或 AGY 通过 MCP 派发的 Pi 任务会显示“后台”标识。正常完成后默认静音，5 秒后自动归档。点击卡片不会切换窗口，出错和待处理仍会提醒。
在菜单“后台任务完成后归档”中可选立即、5 秒、15 秒、30 秒、1 分钟或永不。新一轮活动会取消旧倒计时。此设置适用于所有 Pi RPC 会话，手动打开的交互会话不受影响。

## 验证

```sh
./check.sh                  # Swift 断言 + 原生 Hook/DSH 插件隔离测试
sh Tests/install.sh         # 临时 HOME 安装、升级、还原
/usr/bin/python3 Tests/measure.py  # 先 build，短暂展示测试面板测内存
```

架构与实测基线见 [docs/validation.md](docs/validation.md)，DSH 插件见 [插件说明](integrations/dsh-agent-island/README.md)。MIT 许可见 [LICENSE](LICENSE)。
