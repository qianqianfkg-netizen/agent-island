# Agent Island · 豆包工作个人插件

被动状态上报插件，遵循豆包开放平台 Hooks 规范（个人插件，`com.doubao/hooks/hooks.json`）。

## 支持范围

- 宿主：独立的豆包工作桌面客户端（`DoubaoWork.app`），不包含豆包聊天客户端、豆包 CLI、飞书内入口或其他同厂产品。
- 官方接口：豆包开放平台「Hooks 开发规范」（最后更新 2026-12-22）与「Hooks 配置与使用示例」；Hooks 仅支持个人插件，不支持 ISV/商店插件。
- 事件：`UserPromptSubmit`、`PreToolUse`、`PostToolUse`、`Stop`。
- 能力差异：豆包工作 Hooks 没有 `SessionStart`、`SessionEnd`、审批/等待事件或独立错误事件；`PostToolUse` 的 `tool_response` 含错误字段时记为工具失败，`Stop` 只表示本轮结束。`runtime_type=cloud` 的任务也会在 PC 本地执行 Hook 命令。

## 隐私与被动性

- 只读取 `session_id`、`cwd`、`hook_event_name`、`tool_name`、`tool_use_id`、安全工具参数（文件名/已知可执行名）与工具错误标记。
- 不读取或上报 `prompt`、`tool_input` 完整内容、`tool_response` 正文、`last_assistant_message`、`model` 或任何对话正文。
- 始终退出码 0，stdout 保持为空，不返回 `decision: block` 或任何审批决策；探针不存在或未运行时直接退出。

## 安装与卸载

1. 在 Agent Island 菜单「管理 Agent → 豆包工作 → 准备豆包工作插件…」确认后导出插件目录与 ZIP（不改写豆包工作配置）。
2. 打开豆包工作客户端 → 插件·技能·伙伴 → 插件 → 添加/上传插件，选择导出的 `doubao-agent-island.zip`（个人 ZIP 导入，仅自己可见）。
3. 上传后按界面提示启用插件；上传到个人账号由你在客户端自行确认，Agent Island 不会登录或上传。
4. 卸载：在豆包工作插件管理中停用/移除 `agent-island`；也可删除 Agent Island 导出的插件包。

## 已验证与未验证

- 已用临时 HOME、隔离 Unix Socket 和脱敏合成事件验证 Hook 脚本、事件映射与敏感字段过滤。
- 本机未安装真实豆包工作客户端；真实客户端版本、插件上传界面与真实任务事件顺序尚未实机验证。豆包工作帮助中心另说明 AI 同事需 V2.39.7+，但 Hooks 文档未给出最低客户端版本。
