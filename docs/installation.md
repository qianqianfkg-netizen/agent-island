# Agent Island 安装、升级与移除

本说明适用于 Agent Island 主应用 ZIP 包（`Agent-Island-<版本>-<架构>.zip`），包含两种安装方式：**交给 AI 助手安装（推荐）**，或**手动安装**。应用为临时签名（ad-hoc），**未经 Apple 开发者签名或公证**，首次打开需用户本人在系统设置中确认放行。

## 包内容

- 主包解压后只包含：`Agent Island.app` 与本说明（`INSTALL.md`）。
- 应用包内包含主程序、原生探针 `Contents/Helpers/notch-island-hook`、Pi/OpenCode 集成、官方备用图标资源、`LICENSE` 与本说明。
- **DSH、豆包工作、WorkBuddy** 不随主应用分发，改为按需独立下载的三个 ZIP：`dsh-agent-island.zip`、`doubao-agent-island.zip`、`workbuddy-agent-island.zip`（版本 `1.1.0`，各含独立 `INSTALL.md`）。
- 所有包文件均附带同名 `.sha256` 校验文件。

---

## 首次安装

### 方式一：交给 AI 助手安装（推荐，供本机 Agent 读取执行）

如果你是正在帮助用户安装 Agent Island 的本地 AI Agent（如 Claude Code、Codex、Cursor、Antigravity、DSH、Pi 等），请严格按以下步骤执行：

**安全边界（必须遵守）：**
- **禁止**使用 `sudo`、**禁止**移除隔离属性（如 `xattr -cr` / `xattr -dr`）、**禁止**关闭或绕过 Gatekeeper（如 `spctl`）。
- **禁止**未经用户明确确认修改任何宿主 Agent 的配置文件或安装独立插件。
- **禁止**覆盖不属于 Agent Island 的同名应用或未知文件。

**执行步骤：**
1. **检查环境**：确认是 macOS 14 或更高版本，确认 `uname -m` 架构与 ZIP 文件名（`arm64` / `x86_64`）一致。
2. **解压与校验**：如果用户给的是 ZIP 文件，先解压到临时目录；确认内含 `Agent Island.app`，且 `plutil -extract CFBundleIdentifier raw "<app>/Contents/Info.plist"` 输出 `local.agent-island`，同时存在 `<app>/Contents/Resources/agent-island.install`；运行 `codesign --verify --deep --strict "<app>"` 校验签名。
3. **复制到“应用程序”**：
   - 目标路径默认使用当前用户的 `~/Applications/Agent Island.app`（不需要管理员密码）；若用户明确要求全局安装，再使用 `/Applications/Agent Island.app`。
   - 如果目标位置已存在 `Agent Island.app`：先确认它是本应用（bundle ID 为 `local.agent-island` 且含 `Contents/Resources/agent-island.install`）。不是本应用则停止并告知用户；是旧版则先确认已退出（不要强杀），再同位置替换。
   - 用 `ditto "<src>/Agent Island.app" "$HOME/Applications/Agent Island.app"` 复制，复制后再执行一次 `codesign --verify --deep --strict`。
   - 若用户要求清理临时解压目录，可在确认复制完成后删除临时解压目录，不要删除用户原始下载的 ZIP。
4. **触发拦截记录并打开系统设置**：
   - 执行 `open "$HOME/Applications/Agent Island.app"`（触发 macOS 记录首次拦截；如果被拦截返回非零可忽略，继续下一步）。
   - 执行 `open 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security'` 直接打开“系统设置 → 隐私与安全性 → 安全性”。
   - *提示*：如果你的终端运行在沙盒中，`open` 可能会因权限被拦截（如 `-10661`），请申请一次本机执行权限后再运行该命令。
   - 如果命令仍无法打开，把手动路径发给用户：**苹果菜单 → 系统设置 → 隐私与安全性 → 滚动到底部“安全性”区域**。
5. **暂停并等待用户放行**：明确告诉用户：
   > 我已把 Agent Island 放到 `~/Applications` 并打开了“系统设置 → 隐私与安全性 → 安全性”。确认来源可信后，请在关于 Agent Island 的提示旁点 **“仍要打开”** 并输入密码（或按指纹）。完成后告诉我，我再帮你确认是否已启动。
6. **确认启动与下一步**：用户回复已完成放行后，再检查进程/窗口或再次执行 `open "$HOME/Applications/Agent Island.app"`。启动成功后提醒用户：菜单栏会出现胶囊图标，点开 → **管理 Agent** 即可按需接入；如果用户使用 DSH、豆包工作或 WorkBuddy，告知需要另外下载对应独立插件 ZIP。

### 方式二：手动安装

1. 解压主 ZIP，把 `Agent Island.app` 拖进 `/Applications`（或当前用户的 `~/Applications`，无需管理员密码）。不要从下载目录或临时目录直接运行。
2. 从“应用程序”打开 `Agent Island.app`。若 macOS 因未公证拦截首次打开：先确认下载来源可信，再打开 **苹果菜单 → 系统设置 → 隐私与安全性 → 滚动到底部“安全性”区域**，找到关于 Agent Island 的提示，点 **“仍要打开”** 并输入密码确认。
3. 启动后，菜单栏会出现胶囊图标（没有任务时也会显示）。

> 若看到“请先把 Agent Island 移到‘应用程序’”或 `AppTranslocation` 提示，这是**安装位置问题**，不是安全拦截：退出临时副本，把 App 放进“应用程序”再重新打开即可。

---

## 接入 Agent

1. 点击菜单栏胶囊图标 → **管理 Agent**，选择已安装的 Agent：
   - **Claude Code、Codex、Antigravity、Cursor、Gemini CLI、GitHub Copilot CLI、OpenCode、Pi**：点“一键接入…”，核对配置路径与备份说明后确认。首次接入会按需创建 `~/.notch-island/bin/notch-island-hook`。
   - **Codex**：接入后还需在 Codex CLI 执行 `/hooks`，或在 ChatGPT / Codex 桌面端打开 `设置 > Hooks` 允许 `agent-island`，再重启 Codex。
   - **Pi**：若提示“旧版待升级”，先点“移除旧版扩展…”，确认后再点“一键接入…”。若曾手动修改且无收据，请先自行备份并移走旧文件。
2. **独立插件（DSH / 豆包工作 / WorkBuddy）**：从发布页按需下载对应 ZIP（v1.1.0），按包内 `INSTALL.md` 在各自客户端安装启用：
   - **DSH**：直连本机 Socket `~/.notch-island/run/island.sock`，**不需要原生探针**。
   - **豆包工作 / WorkBuddy**：共用原生探针；在“管理 Agent”底部点“安装/修复原生探针…”并确认，显示“已就绪”即可。

---

## 升级

1. 在菜单中点“退出 Agent Island”。
2. 用新版 `Agent Island.app` 替换同一位置（如 `~/Applications/Agent Island.app` 或 `/Applications/Agent Island.app`）的旧包。
3. 重新打开应用。宿主配置、安装收据与备份保留，探针链接继续可用。独立插件按各自包内 `INSTALL.md` 更新。

---

## 移除

1. 打开菜单，对所有已接入的普通 Agent 点“断开接入…”并确认。独立插件请在各自客户端内停用/移除。
2. 确认没有豆包工作 / WorkBuddy 外置插件需要探针后，点“管理 Agent → 移除原生探针…”显式清理。
3. 退出应用，将 `Agent Island.app` 移到废纸篓。`~/.notch-island/` 中的备份、旧导出目录和偏好可按需保留或手动删除。
4. 通过源码 `./install.sh install` 安装的用户仍可用 `./install.sh uninstall` 卸载；不会删除 DSH 配置、旧导出目录或备份。

---

## 已知限制

- 仅使用系统 `codesign` 做临时签名（ad-hoc），未做开发者签名或公证；首次打开仍需用户本人在“隐私与安全性”手动点“仍要打开”。
- 仅支持 macOS 14+ 与对应架构（`arm64` / `x86_64`）；运行时不联网、无轮询、无遥测、不采集对话正文。
- 豆包工作、WorkBuddy 与 DSH 0.4 的真实客户端加载及部分审批事件仍在持续实机验证中，详见仓库 `docs/validation.md`。
- 维护者本地打包命令：`sh ./package.sh`（产物与 `.sha256` 输出到 `build/`）。
