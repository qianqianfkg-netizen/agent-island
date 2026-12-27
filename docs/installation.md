# Agent Island 安装、升级与移除

本说明适用于维护者从源码打出的本机架构 ZIP 包。普通用户只需解压、拖入应用文件夹并在菜单中确认，无需编译、开发工具、终端命令、管理员权限或仓库。应用为临时签名（ad-hoc），**未做开发者签名或公证**。

## 包内容

ZIP 解压后包含 `Agent Island.app`、本说明（`INSTALL.md`）、可离线打开的 `INSTALL.html` 安装指南（含直达“系统设置 → 隐私与安全性”的固定链接与手动路径），以及无需先打开 App 的独立入口：`安装助手.command`、`打开隐私与安全性.command` 和 `打开隐私与安全性.webloc`。应用包内包含主程序、原生探针 `Contents/Helpers/notch-island-hook`、Pi/OpenCode/DSH/豆包工作/WorkBuddy 集成、`LICENSE`、本说明与 `installation.html`。

## 首次安装

1. 解压 ZIP，不要直接从下载目录、解压目录或临时目录运行。
   - **推荐：**双击 `安装助手.command`。它把 `Agent Island.app` 复制到当前用户的 `~/Applications`（不覆盖非本应用的已有文件，不覆盖其他应用），校验签名后尝试首次打开，并**直接打开“系统设置 → 隐私与安全性”**，同时输出手动兜底路径。它是普通 shell 脚本，不需要先放行一个未公证安装器，也不会自动确认或修改安全设置。
   - 也可手动把 `Agent Island.app` 拖到 `/Applications`，或拖到当前用户的 `~/Applications`（后者不需要管理员权限）。
2. 若应用已在别处打开，请先退出，再从“应用程序”目录重新打开。系统若把应用放到临时隔离位置（AppTranslocation），这是安装位置问题，不是安全拦截；应用启动时会先给出引导并可直接打开“应用程序”文件夹，且不会启动常驻服务或创建指向临时位置的探针。已正常运行的普通启动不会每次强制打开系统设置。
3. 首次打开若被 macOS 拦截（应用为临时签名、未公证，App 可能无法启动）：**只有确认 ZIP 来源可信才继续**。直接双击 ZIP 根的 `打开隐私与安全性.command` 或 `打开隐私与安全性.webloc`，或双击 `INSTALL.html` 点击“打开系统设置 → 隐私与安全性”固定链接；若未打开，手动路径为：苹果菜单 → 系统设置 → 隐私与安全性 → 向下到“安全性”区域 → 找到关于 Agent Island 的拦截提示 → 点“仍要打开”。如果“安全性”区域没有按钮，先尝试打开一次 Agent Island（或运行安装助手），再回到“隐私与安全性”查看。安装助手/快捷方式只调用系统设置并打印手动路径，不会关闭 Gatekeeper、移除隔离属性、使用 `sudo` 或修改系统安全设置；来源不可信请删除应用。
4. 启动后菜单栏出现胶囊图标（没有任务时也会显示）。点击图标打开菜单；首次使用提示会指向“管理 Agent”。
5. 在“管理 Agent”中选择已安装的 Agent，点“一键接入…”，阅读配置路径与备份说明后点“确认”。取消或未确认不会修改宿主配置。
6. 首次接入时若探针不存在，应用会在确认后创建 `~/.notch-island/bin/notch-island-hook`，指向当前应用包内的 helper；不需要终端。接入前会备份原配置为 `.bak-agent-island`，已有备份不会被覆盖。

### 接入后的下一步

- **Codex**：接入后还需在 Codex CLI 执行 `/hooks`，或在 ChatGPT/Codex 桌面端打开 `设置 > Hooks`，允许 `agent-island` 的 Hook，然后重启 Codex；应用不会自动改写 `config.toml`。
- **Pi**：若菜单提示“旧版待升级”，先点“移除旧版扩展…”，确认后再点“一键接入…”安装新版。若 Pi 扩展被手动修改或没有安装收据，应用不会覆盖；请按提示先自行备份到新路径（不要覆盖已有备份）、手动移走该文件，再点“一键接入…”。已有备份会保留。
- **DSH**：在菜单“管理 Agent → DSH → 安装/更新 DSH 插件…”中确认后，应用会先校验应用稳定位置与随包插件完整性，仅备份现有 DSH 配置（`package.json`、`cordis.patch.yml`、`pnpm-lock.yaml`，已有备份不覆盖），然后显示结果窗口：可直接点“在 Finder 中显示插件”（选中目录）或“复制插件路径”，也可在已检测到 DSH 桌面端时直接打开 DSH。请按窗口步骤在 DSH 桌面插件管理器选择“添加插件 → 本地目录”，选中完整插件目录并确认，再重启 DSH。已有同名插件时会显示已有版本/随包版本与更新步骤，不会自动覆盖；未检测到 DSH 时不会创建配置，也不会只备份/显示路径后误报安装成功；应用不会直接写入或改写 DSH 配置。随附插件兼容 DSH 0.3.x 与 0.4.x（含 rc，已验证 0.3.0-rc.1、0.3.0-rc.5、0.4.0-rc.1）；不支持 0.2.2-rc.5，也不支持 0.5 及以上版本。真实 DSH 0.4.0-rc.1 尚未在本轮实机验证。
- **Antigravity**：全局 Hook 也作用于 CLI/IDE；探针不返回审批决策，严格校验输出的宿主可能报告 Hook 错误。
- **豆包工作**：在菜单“管理 Agent → 豆包工作 → 准备豆包工作插件…”确认后，应用只校验随包个人插件（`plugin.json` + `com.doubao/hooks/hooks.json`）、预览配置、备份旧导出包并导出插件目录与 ZIP；不会登录或上传账号，也不改写豆包工作配置。请打开独立豆包工作客户端（`DoubaoWork.app`）→ 插件·技能·伙伴 → 插件 → 添加/上传插件，选择导出的 `doubao-agent-island.zip`（Hooks 仅支持个人插件），上传后启用。导出不代表已接入；卸载请在豆包工作插件管理中停用/移除 `agent-island`。
- **WorkBuddy**：在菜单“管理 Agent → WorkBuddy → 准备 WorkBuddy 插件…”确认后，应用只校验随包本地插件市场（`.codebuddy-plugin/marketplace.json` + `plugins/agent-island/...`）、预览配置、备份旧导出包并导出目录与 ZIP；不会改写 WorkBuddy 配置。桌面端 5.3.5+ 支持扩展插件 Hook：在 WorkBuddy 插件页面添加本地插件市场并安装启用 `agent-island`，或按导出结果中的提示由你自行执行 WorkBuddy Code CLI（v1.16.0+）的 `/plugin marketplace add "<目录>"` 与 `/plugin install agent-island@agent-island-local`。导出不代表已接入；卸载请在 WorkBuddy 插件管理中停用/卸载 `agent-island`。

## 升级（同位置换包）

1. 在菜单中点“退出 Agent Island”。
2. 用新版 `Agent Island.app` 替换同一位置（例如 `/Applications/Agent Island.app`）的旧包；若 Finder 询问，选择替换。
3. 重新打开应用。宿主配置、安装收据与备份保留；探针链接仍指向同位置应用内的 helper，因此升级后继续可用。

不要同时保留多个位置的旧副本并混用；若移动了应用位置，探针可能失效，菜单会安全提示而不会覆盖未知文件或链接。

## 移除

1. 打开菜单，对所有已接入的 Agent 点“断开接入…”并确认。原配置会恢复或保留当前内容，备份保留；DSH 请在插件管理器中移除。若提示 Pi 旧版扩展，按上文先“移除旧版扩展…”再断开。
2. 退出应用。断开最后一个接入后，应用会清理指向当前应用的探针链接；不会删除未知文件、外部链接、用户配置或备份。
3. 将 `Agent Island.app` 移到废纸篓。`~/.notch-island/` 中的备份和偏好可按需保留或手动删除。
4. 通过源码 `./install.sh install` 安装的用户仍可用 `./install.sh uninstall` 还原配置并移除应用；旧版 `~/Applications` 安装路径与收据保持兼容。

## 探针损坏与同名冲突

- 探针必须是 `~/.notch-island/bin/notch-island-hook`，由应用在确认接入后创建为指向稳定位置应用内 helper 的链接。
- 若该路径已有未知常规文件、不可执行文件、目录或指向其他位置的链接，应用会提示路径并拒绝覆盖/劫持，也不会写入宿主配置。请先自行备份并移走该路径后重试。
- 若现有链接指向临时目录、解压目录或 App Translocation 中的失效应用，应用会提示将 `Agent Island.app` 移到“应用程序”文件夹并重新打开；不会留下指向临时应用的新探针。

## 已知限制

- 本包仅用系统 `codesign` 做临时签名（ad-hoc），未使用开发者证书、未公证；Finder/Gatekeeper 的真实拦截与“仍要打开”流程未在本轮实机验证，请按随包 `INSTALL.html`、`安装助手.command`、`打开隐私与安全性.command`/`.webloc` 与 macOS 正常安全提示处理，不要绕过系统安全检查。
- 位置错误与安全拦截要分开处理：提示 AppTranslocation/安装位置需调整时先把应用移到“应用程序”再重开；只有确认来源可信且遇到未公证拦截时，才在“隐私与安全性”手动点“仍要打开”。应用与 ZIP 助手不会自动确认、清除隔离属性、提权或覆盖已有应用。
- 仅支持 macOS 14+ 与构建机架构（ZIP 文件名已标注版本和 `arm64`/`x86_64`）；不含自动更新、联网或遥测。
- 真实菜单点击、Finder 拖拽、真实宿主接入与 Pi 宿主升级流程尚未在本轮实机验证；已用隔离 HOME 和独立 Socket 验证底层逻辑。
- 本机未安装真实豆包工作与 WorkBuddy 桌面端：豆包工作个人插件 ZIP 上传界面、最低支持版本与真实事件顺序，以及 WorkBuddy 桌面端本地插件市场安装、桌面 Hook 实际触发与审批事件均未实机验证；已按官方文档核对并用隔离合成事件验证 Hook 脚本与导出流程。豆包工作 Hooks 仅支持个人插件且无会话开始/结束、审批或独立错误事件；WorkBuddy 的 `PermissionRequest`/`Notification` 待处理映射仍需真实桌面端确认。
- DSH 接入/更新仍需在 DSH 桌面插件管理器确认，应用只备份配置并定位/复制随包插件目录，不会直接写入宿主配置或编造 DSH 入口；Codex 人工审批不提醒；Antigravity 无审批 Hook；更多边界见 `docs/validation.md`。

## 维护者本地打包

在仓库根目录执行（需要本机 Swift 工具链与系统 `codesign`/`ditto`，普通用户不需要）：

```sh
sh ./package.sh
```

产物位于已忽略的 `build/`：`build/Agent-Island-<版本>-<架构>.zip`（版本取自 `Info.plist`，架构取自 `uname -m`），并输出 SHA-256。脚本复用 `./install.sh build` 从源码构建、临时签名、校验签名与包内文件，再用 `ditto` 保留 `.app` 结构、执行位和签名打包。`./install.sh build` 仍生成 `build/Agent Island.app`。
