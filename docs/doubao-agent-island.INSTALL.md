# Agent Island · 豆包工作独立插件包（v1.1.0）

本 ZIP 是单独下载的豆包工作个人插件（不再随主应用分发），版本 `1.1.0`。Hooks 仅支持个人插件，配置文件为插件根 `com.doubao/hooks/hooks.json`；事件为 `UserPromptSubmit`、`PreToolUse`、`PostToolUse`、`Stop`。

## 使用前准备

1. 把 `Agent Island.app` 放到 `/Applications` 或 `~/Applications` 并从那里打开。
2. 安装共享原生探针：在菜单栏打开 Agent Island → “管理 Agent → 安装/修复原生探针…”并确认（也可从“管理 Agent → 豆包工作 → 安装/修复原生探针…”进入；或接入任一普通 Agent 时按提示安装）。即使只使用豆包工作，也可用该入口安装；探针路径为 `~/.notch-island/bin/notch-island-hook`，本插件 Hook 脚本依赖它发送事件。断开普通 Agent 不会自动删除探针；如确认无插件/Agent 需要，可在“管理 Agent → 移除原生探针…”中显式移除。
3. 保持 Agent Island 运行。

## 安装步骤（需你本人在豆包工作客户端完成上传/授权）

1. 解压 `doubao-agent-island.zip`；根目录应包含 `plugin.json`、`com.doubao/hooks/hooks.json`、`com.doubao/hooks/agent-island.sh`、`INSTALL.md`。
2. 打开独立豆包工作桌面客户端（`DoubaoWork.app`）→ 插件·技能·伙伴 → 插件 → 添加/上传插件（个人 ZIP 导入），选择本 ZIP 或按客户端界面要求打包的插件目录。
3. 上传到你的个人账号并在客户端内授权/启用 `agent-island`；Agent Island 不会登录、上传账号或绕过宿主确认。
4. 新建一个工作任务验证状态；卸载时在豆包工作插件管理中停用/移除 `agent-island`。Agent Island 主应用不检测宿主版本、不导出/清理插件目录、旧导出目录或用户备份。

## 隐私与边界

- 仅读取会话 ID、工作区、工具名/调用 ID、安全工具参数（文件名/已知可执行名）与工具错误标记。
- 不读取或上报提示词、完整工具参数/结果、助手回复或转录文件；stdout 为空，不返回审批决策。
- 豆包工作 Hooks 无会话开始/结束、审批/等待或独立错误事件；`Stop` 只表示本轮结束。官方 Hooks 文档未给出最低客户端版本；真实客户端上传/事件顺序本机未实机验证。
