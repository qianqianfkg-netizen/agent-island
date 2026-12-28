# Agent Island · DSH 独立插件包（v1.1.0）

本 ZIP 是单独下载的 DSH 插件（不再随主应用分发），版本 `1.1.0`，区别旧导出 `1.0.0`。兼容 DSH 0.3.x 与 0.4.x（含 rc：已验证 0.3.0-rc.1、0.3.0-rc.5、0.4.0-rc.1；不支持 0.2.2-rc.5 与 0.5+；真实 DSH 0.4.0-rc.1 尚未实机验证）。

## 安装步骤（需你在 DSH 中确认/授权）

1. 把 `Agent Island.app` 放到稳定位置（`/Applications` 或 `~/Applications`）并从那里打开，让它创建本机 Socket `~/.notch-island/run/island.sock`。DSH 插件直接连接 Socket，**不需要** `~/.notch-island/bin/notch-island-hook` 原生探针。
2. 解压 `dsh-agent-island.zip` 到一个长期保留的目录；根目录应包含 `package.json`、`index.js`、`cordis.patch.yml`、`icon.svg`、`locale/`、`INSTALL.md`。
3. 在 DSH 桌面端打开插件管理器 → 选择“添加插件 → 本地目录”，选中解压后的完整目录并确认（由你完成宿主内授权/启用）。
4. 重启 DSH 使插件生效；如已有旧版 `dsh-agent-island`，先在 DSH 插件管理器中更新/移除旧本地目录再添加新目录。
5. 卸载：在 DSH 插件管理器中移除/停用 `dsh-agent-island`，再按需删除本插件目录；Agent Island 主应用不会自动改写或清理 DSH 配置、旧导出目录或用户备份。

## 隐私与边界

- 仅发送会话状态、项目目录、生成或手动设置的会话标题、工具名、简短固定状态与终端定位元数据到本机 Unix Socket。
- 不发送提示词、工具参数/结果、审批原因或回答正文；不联网、无遥测。
- 审批与提问仍在 DSH 中处理；子智能体归并到父会话；可选事件不重放。详细说明见主应用 `docs/validation.md` 或仓库文档。
