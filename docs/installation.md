# Agent Island 安装、升级与移除（供 AI 助手读取执行）

本文档专供本地 AI Agent（如 Claude Code、Codex、Cursor、Antigravity、DSH、豆包工作、Pi 等）读取执行，用于在 macOS 14+ 上安装临时签名（ad-hoc）、未经 Apple 公证的主应用包 `Agent-Island-<版本>-<架构>.zip`。面向用户的自助安装说明见仓库 `README.md`。

## 包内容

- 主包解压后只包含：`Agent Island.app` 与本说明（`INSTALL.md`）。
- 应用包内包含主程序、原生探针 `Contents/Helpers/notch-island-hook`、Pi/OpenCode 集成、官方备用图标资源、`LICENSE` 与本说明。
- **DSH、豆包工作、WorkBuddy** 不随主应用分发，改为按需独立下载的三个 ZIP：`dsh-agent-island.zip`、`doubao-agent-island.zip`、`workbuddy-agent-island.zip`（版本 `1.1.0`，各含独立 `INSTALL.md`）。
- 所有包文件均附带同名 `.sha256` 校验文件。

---

## 首次安装

### 安全边界（必须遵守）
- **禁止**使用 `sudo`；**禁止**用 `spctl` 关闭或绕过 Gatekeeper；**禁止**未经用户明确确认修改宿主 Agent 配置或安装独立插件；**禁止**覆盖非本应用的未知文件。
- 清除隔离属性（`xattr -dr com.apple.quarantine`）仅在**向用户说明原因并取得明确同意后**执行，不得擅自执行。

### 执行步骤
1. **检查环境**：确认是 macOS 14 或更高版本，确认 `uname -m` 架构与包名（`arm64` / `x86_64`）一致。
2. **解压并校验**：解压 ZIP 到临时目录；确认含 `Agent Island.app`；`plutil -extract CFBundleIdentifier raw "<app>/Contents/Info.plist"` 输出 `local.agent-island`；存在 `<app>/Contents/Resources/agent-island.install`；`codesign --verify --deep --strict "<app>"` 通过。
3. **安装位置（唯一规则）**：
   - 固定安装到 `/Applications/Agent Island.app`；仅当 `/Applications` 不可写或用户明确指定时，才用 `~/Applications/Agent Island.app`。下文用 `<APP>` 指代这个最终路径，**路径含空格，所有命令都要加引号**。
   - 若目标已存在：先校验 `CFBundleIdentifier` 为 `local.agent-island` 且含 `Contents/Resources/agent-island.install` 再替换（先确认旧进程已退出，不要强杀无关进程）；不是本应用则停止并告知用户。
   - 执行 `ditto "<解压目录>/Agent Island.app" "<APP>"`，复制后再跑一次 `codesign --verify --deep --strict "<APP>"`。
   - 复制完成后可按用户意愿清理临时解压目录，不要删除用户原始下载的 ZIP。
4. **启动并判断真实状态（不要假设一定会弹出拦截）**：
   - 执行 `open "<APP>"`（注：若终端运行在沙盒中 `open` 报权限错误如 `-10661`，先申请本机执行权限后再运行），等待 3 秒。
   - 执行 `ps -axo command | grep '[N]otchIsland'` 检查进程的真实路径：
     - **路径为 `<APP>/Contents/MacOS/NotchIsland` 且不含 `AppTranslocation`** → 成功，跳到第 6 步；
     - **路径含 `AppTranslocation`** → 未放行，进入第 5 步；
     - **没有进程** → 执行 `open 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security'` 打开“系统设置 → 隐私与安全性 → 安全性”（若无法自动打开，把手动路径发给用户：**苹果菜单 → 系统设置 → 隐私与安全性 → 滚动到底部“安全性”区域**），进入第 5 步。
5. **处理 AppTranslocation 与隔离属性**：
   - 成因：ZIP 下载文件带 `com.apple.quarantine` 隔离属性；未获 Gatekeeper 放行的带属性应用（尤其经由终端 `ditto` / `cp` 复制、未经过访达拖拽时）会被 macOS 从随机临时只读路径运行。**这由隔离属性触发，与放在哪个目录无关；仅用命令行把 App 移到 `/Applications` 不能消除它。**
   - 先用 `xattr -p com.apple.quarantine "<APP>"` 确认属性是否存在（**唯一可靠的已清除验证标准是返回 `No such xattr`**）。
   - **情况 A：系统设置里有“仍要打开”条目** → 请用户确认来源可信后点击并输入密码（或按指纹），回到第 4 步重测。
   - **情况 B：系统设置里没有条目，或点完后仍从 `AppTranslocation` 运行** → 向用户说明：
     > 应用已装在 `<APP>`，但系统因下载隔离属性仍让它从临时路径运行，确认来源可信并同意清除 `com.apple.quarantine` 隔离属性吗？

     用户明确同意后依次执行：
     - `pkill -x NotchIsland || true`
     - `xattr -dr com.apple.quarantine "<APP>"`
     - `xattr -p com.apple.quarantine "<APP>"`（确认返回 `No such xattr`）
     - `open "<APP>"`
     - 回到第 4 步重测。
   - 若界面出现临时隔离 / 移动应用弹窗：**先按第 4 步检查真实进程路径**，不要直接让用户移动 App。

### 完成标准（三条全部满足才算成功）
1. 进程路径指向 `<APP>/Contents/MacOS/NotchIsland`，不含 `AppTranslocation`；
2. 无临时隔离或安装位置警告弹窗；
3. 菜单栏出现胶囊图标。

满足后提醒用户：点击胶囊图标 → **管理 Agent** 按需接入；若使用 DSH、豆包工作或 WorkBuddy，需另外下载对应独立插件 ZIP。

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
2. 用新版 `Agent Island.app` 替换同一位置（默认 `/Applications/Agent Island.app`）的旧包。
3. 重新打开应用。宿主配置、安装收据与备份保留，探针链接继续可用。独立插件按各自包内 `INSTALL.md` 更新。

---

## 移除

1. 打开菜单，对所有已接入的普通 Agent 点“断开接入…”并确认。独立插件请在各自客户端内停用/移除。
2. 确认没有豆包工作 / WorkBuddy 外置插件需要探针后，点“管理 Agent → 移除原生探针…”显式清理。
3. 退出应用，将 `Agent Island.app` 移到废纸篓。`~/.notch-island/` 中的备份、旧导出目录和偏好可按需保留或手动删除。
4. 通过源码 `./install.sh install` 安装的用户仍可用 `./install.sh uninstall` 卸载；不会删除 DSH 配置、旧导出目录或备份。

---

## 已知限制

- 仅使用系统 `codesign` 做临时签名（ad-hoc），未做开发者签名或公证；首次打开仍需用户手动放行，或在确认来源可信并同意后清除 `com.apple.quarantine` 隔离属性。
- 仅支持 macOS 14+ 与对应架构（`arm64` / `x86_64`）；运行时不联网、无轮询、无遥测、不采集对话正文。
- 豆包工作、WorkBuddy 与 DSH 0.4 的真实客户端加载及部分审批事件仍在持续实机验证中，详见仓库 `docs/validation.md`。
- 维护者本地打包命令：`sh ./package.sh`（产物与 `.sha256` 输出到 `build/`）。
