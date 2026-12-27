# Agent Island · WorkBuddy 插件（本地市场）

被动状态上报插件，使用 WorkBuddy 官方插件 Hook 接口（`.codebuddy-plugin/plugin.json` + `hooks/hooks.json`）。

## 支持范围

- 宿主：腾讯 WorkBuddy 桌面端（`WorkBuddy.app`，中国版 bundle ID `com.tencent.workbuddy.mac`，旧版 `com.workbuddy.workbuddy`）。不包含 WorkBuddy AI 国际版、WorkBuddy Code IDE 插件或其他同厂产品。
- 官方接口：WorkBuddy 更新日志 5.3.5（2026-07-25）「WorkBuddy 扩展插件 Hook」；WorkBuddy 插件系统将 Hook 列为插件类型；WorkBuddy 插件 API 参考规定插件根 `hooks/hooks.json`、`.codebuddy-plugin/plugin.json`、`${CODEBUDDY_PLUGIN_ROOT}`。本地插件市场使用 `.codebuddy-plugin/marketplace.json`（WorkBuddy Code CLI 官方插件市场文档支持本地目录）。
- 事件：`SessionStart`、`SessionEnd`、`UserPromptSubmit`、`PreToolUse`、`PostToolUse`、`PostToolUseFailure`、`PermissionRequest`、`Notification`、`Stop`、`StopFailure`。
- 能力差异：`PermissionRequest` 与 `Notification(permission_prompt/elicitation_dialog)` 映射为待处理；`Notification` 的 `idle_prompt` 等其他类型忽略；`StopFailure`/`PostToolUseFailure` 映射为错误/工具失败。桌面端真实审批事件与版本差异尚未实机验证。

## 隐私与被动性

- 只读取 `session_id`、`cwd`、`hook_event_name`、`tool_name`、`tool_use_id`、安全工具参数（文件名/已知可执行名）与工具错误标记。
- 不读取或上报 `prompt`、`tool_input` 完整内容、`tool_response` 正文、`transcript_path`、`message`、`last_assistant_message` 或任何对话正文。
- 始终退出码 0，stdout 保持为空，不返回阻断/放行决策；探针不存在或未运行时直接退出。

## 安装与卸载

1. 在 Agent Island 菜单「管理 Agent → WorkBuddy → 准备 WorkBuddy 插件…」确认后导出本地市场目录与 ZIP（不改写 WorkBuddy 配置）。
2. 方式一：WorkBuddy 桌面端插件页面 → `+` → 添加插件市场，选择导出的 `workbuddy-agent-island` 目录；在插件列表安装并启用 `agent-island`。若界面只接受地址，使用方式二。
3. 方式二（官方本地路径市场）：在 WorkBuddy Code CLI v1.16.0+ / 内置 `codebuddy` 中由你自行执行：
   `/plugin marketplace add "<导出的市场目录>"`
   `/plugin install agent-island@agent-island-local`
   然后 `/reload-plugins` 或重启宿主。
4. 卸载：在 WorkBuddy 插件管理中停用/卸载 `agent-island`；也可执行 `/plugin uninstall agent-island@agent-island-local`。Agent Island 不改写 WorkBuddy 配置。

## 已验证与未验证

- 已用临时 HOME、隔离 Unix Socket 和脱敏合成事件验证 Hook 脚本、事件映射、敏感字段过滤与导出/备份。
- 本机未安装真实 WorkBuddy 桌面端；桌面端 5.3.5+ 真实插件市场本地目录安装、事件顺序与审批映射尚未实机验证。WorkBuddy Code CLI 官方文档要求 Hooks v1.16.0+。
