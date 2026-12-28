# Agent Island · WorkBuddy 独立插件包（v1.1.0）

本 ZIP 是单独下载的 WorkBuddy 本地插件市场包（不再随主应用分发），版本 `1.1.0`。ZIP 根保留隐藏清单 `.codebuddy-plugin/marketplace.json` 与 `plugins/agent-island/.codebuddy-plugin/plugin.json`、`plugins/agent-island/hooks/hooks.json`、可执行脚本 `plugins/agent-island/hooks/agent-island.sh`。

## 使用前准备

1. 把 `Agent Island.app` 放到 `/Applications` 或 `~/Applications` 并从那里打开。
2. 安装共享原生探针：菜单栏打开 Agent Island → “管理 Agent → 安装/修复原生探针…”并确认（也可从“管理 Agent → WorkBuddy → 安装/修复原生探针…”进入；或接入任一普通 Agent 时按提示安装）。即使只使用 WorkBuddy，也可用该入口安装；Hook 脚本依赖 `~/.notch-island/bin/notch-island-hook`。断开普通 Agent 不会自动删除探针；如需清理请使用“管理 Agent → 移除原生探针…”显式移除。
3. 保持 Agent Island 运行。

## 安装步骤（需你在 WorkBuddy 中确认/授权）

1. 解压 `workbuddy-agent-island.zip` 到长期保留的目录；注意 Finder 可能隐藏点开头目录，请确认 `.codebuddy-plugin/marketplace.json` 仍在。
2. 方式一：WorkBuddy 桌面端（5.3.5+ 官方更新日志起支持扩展插件 Hook）插件页面 → `+` → 添加插件市场，选择解压后的目录（包含 `.codebuddy-plugin` 与 `plugins/agent-island`），然后在插件列表中安装并启用 `agent-island`。
3. 方式二（WorkBuddy Code CLI v1.16.0+ / 内置 `codebuddy`，由你自行执行）：
   `/plugin marketplace add "<解压后的目录>"`
   `/plugin install agent-island@agent-island-local`
   然后 `/reload-plugins` 或重启宿主。
4. 卸载：在 WorkBuddy 插件管理中停用/卸载 `agent-island`，或执行 `/plugin uninstall agent-island@agent-island-local`。Agent Island 主应用不检测宿主版本、不导出/清理插件目录、旧导出目录或用户备份。

## 隐私与边界

- 事件：`SessionStart`、`SessionEnd`、`UserPromptSubmit`、`PreToolUse`、`PostToolUse`、`PostToolUseFailure`、`PermissionRequest`、`Notification`、`Stop`、`StopFailure`。
- 仅读取会话 ID、工作区、工具名/调用 ID、安全工具参数与错误标记；不读取提示词、完整工具参数/结果、转录文件、消息或助手回复。stdout 为空，不返回放行/阻断决策。
- 本机未安装真实 WorkBuddy 桌面端：桌面端本地市场安装、真实 Hook 加载与 `PermissionRequest`/`Notification` 审批映射尚未实机验证；请先用非敏感工程核对。
