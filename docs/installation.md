# Agent Island 安装、升级与移除

本说明适用于维护者从源码打出的本机架构 ZIP 包。普通用户只需解压、拖入应用文件夹并在菜单中确认，无需编译、开发工具、终端命令、管理员权限或仓库。应用为临时签名（ad-hoc），**未做开发者签名或公证**。

## 包内容

- 主包 `Agent-Island-<版本>-<架构>.zip` 解压后包含 `Agent Island.app`、本说明（`INSTALL.md`）、可离线打开的 `INSTALL.html` 安装指南（含直达“系统设置 → 隐私与安全性”的固定链接与手动路径），以及无需先打开 App 的独立入口：`安装助手.command`、`打开隐私与安全性.command` 和 `打开隐私与安全性.webloc`。应用包内只包含主程序、原生探针 `Contents/Helpers/notch-island-hook`、Pi/OpenCode 集成、官方备用图标资源、`LICENSE`、本说明与 `installation.html`。
- DSH、豆包工作、WorkBuddy 不再随主应用分发，改为三个按需独立下载的 ZIP：`dsh-agent-island.zip`、`doubao-agent-island.zip`、`workbuddy-agent-island.zip`。每个包含独立 `INSTALL.md`，由你在对应宿主的插件管理中自行安装、确认/授权或上传；插件版本为 `1.1.0`（区别旧导出 `1.0.0`）。
- 包文件均有同名 `.sha256` 校验文件。主应用不检测这三款宿主版本、不导出/压缩/校验插件、不登录/上传账号，也**不会删除**旧导出目录、未知文件或用户备份。

## 首次安装

1. 解压主 ZIP，不要直接从下载目录、解压目录或临时目录运行。
   - **推荐：**双击 `安装助手.command`。它把 `Agent Island.app` 复制到当前用户的 `~/Applications`（只覆盖带本应用安装标记且同 bundle ID 的旧版本；不覆盖非本应用或同 ID 未知包），校验签名后尝试首次打开，并**直接打开“系统设置 → 隐私与安全性”**，同时输出手动兜底路径。它是普通 shell 脚本，不需要先放行一个未公证安装器，也不会自动确认或修改安全设置。
   - 也可手动把 `Agent Island.app` 拖到 `/Applications`，或拖到当前用户的 `~/Applications`（后者不需要管理员权限）。
2. 若应用已在别处打开，请先退出，再从“应用程序”目录重新打开。系统若把应用放到临时隔离位置（AppTranslocation），这是安装位置问题，不是安全拦截；应用启动时会先给出引导并可直接打开“应用程序”文件夹，且不会启动常驻服务或创建指向临时位置的探针。已正常运行的普通启动不会每次强制打开系统设置。
3. 首次打开若被 macOS 拦截（应用为临时签名、未公证，App 可能无法启动）：**只有确认 ZIP 来源可信才继续**。直接双击 ZIP 根的 `打开隐私与安全性.command` 或 `打开隐私与安全性.webloc`，或双击 `INSTALL.html` 点击“打开系统设置 → 隐私与安全性”固定链接；若未打开，手动路径为：苹果菜单 → 系统设置 → 隐私与安全性 → 向下到“安全性”区域 → 找到关于 Agent Island 的拦截提示 → 点“仍要打开”。如果“安全性”区域没有按钮，先尝试打开一次 Agent Island（或运行安装助手），再回到“隐私与安全性”查看。安装助手/快捷方式只调用系统设置并打印手动路径，不会关闭 Gatekeeper、移除隔离属性、使用 `sudo` 或修改系统安全设置；来源不可信请删除应用。
4. 启动后菜单栏出现胶囊图标（没有任务时也会显示）。点击图标打开菜单；首次使用提示会指向“管理 Agent”。
5. 在“管理 Agent”中选择已安装的普通 Agent，点“一键接入…”，阅读配置路径与备份说明后点“确认”。取消或未确认不会修改宿主配置。
6. 首次接入时若探针不存在，应用会在确认后创建 `~/.notch-island/bin/notch-island-hook`，指向当前应用包内的 helper；不需要终端。接入前会备份原配置为 `.bak-agent-island`，已有备份不会被覆盖。CLI `--connect` 也走同一探针校验与失败回滚路径：配置写入失败会回滚新建探针，不会出现配置未接入却假报成功；已接入但探针丢失时可用菜单“安装/修复原生探针…”或再次 `--connect` 修复（不改写宿主配置）。

### 独立插件（DSH / 豆包工作 / WorkBuddy）

- **原生探针入口**：菜单“管理 Agent → 原生探针：已就绪/未安装/异常”提供“安装/修复原生探针…”与“移除原生探针…”确认入口。即使只使用豆包工作/WorkBuddy 也可以单独安装探针；不再靠旧导出目录推断是否需要探针。断开最后一个普通 Agent 不会自动删除共享探针，避免误删仍被外置插件依赖的链接；只有你在菜单显式确认“移除原生探针…”时才移除指向当前应用的探针链接。
- **DSH**（`dsh-agent-island.zip`，v1.1.0，支持 DSH 0.3.x/0.4.x 含 rc，不支持 0.2.2-rc.5 与 0.5+；真实 DSH 0.4.0-rc.1 尚未实机验证）：DSH 插件直接连接本机 Socket `~/.notch-island/run/island.sock`，**不需要原生探针**。解压 ZIP 并长期保留目录，在 DSH 桌面插件管理器选择“添加插件 → 本地目录”，选中解压目录并确认/授权，再重启 DSH。应用不再提供 DSH 配置备份/版本检测/导出；不直接改写 DSH 配置。
- **豆包工作**（`doubao-agent-island.zip`，v1.1.0）：先确认 Agent Island 已放入“应用程序”并运行，再按需在菜单安装/修复原生探针。解压后按包内 `INSTALL.md`，在独立豆包工作客户端（`DoubaoWork.app`）→ 插件·技能·伙伴 → 插件 → 添加/上传插件 中上传个人 ZIP，并在客户端内完成授权/启用。Hooks 仅支持个人插件，上传个人账号由你本人在客户端确认；App 不登录、不上传账号。事件为 `UserPromptSubmit/PreToolUse/PostToolUse/Stop`。真实客户端最低版本、上传界面与真实事件顺序未实机验证。
- **WorkBuddy**（`workbuddy-agent-island.zip`，v1.1.0）：同样先在菜单按需安装/修复原生探针。解压后保留包含隐藏目录 `.codebuddy-plugin/marketplace.json` 与 `plugins/agent-island/...` 的根目录；在 WorkBuddy 桌面端（5.3.5+ 官方更新日志起支持扩展插件 Hook）插件页面添加本地插件市场并安装启用 `agent-island`，或按包内 `INSTALL.md` 由你自行执行 WorkBuddy Code CLI（v1.16.0+）的 `/plugin marketplace add "<目录>"`、`/plugin install agent-island@agent-island-local` 与 `/reload-plugins`。应用不改写 WorkBuddy 配置；真实桌面端审批/通知事件与本地市场安装尚未实机验证。
- **旧 CLI 参数**：`./install.sh connect|disconnect dsh|doubao|workbuddy` 或应用 `--connect/--disconnect` 仅输出友好外置步骤提示并标记“跳过”，不会导出、不会虚报接入/断开成功，也不会改写或清理旧导出目录、未知文件或备份。

### 接入后的下一步

- **Codex**：接入后还需在 Codex CLI 执行 `/hooks`，或在 ChatGPT/Codex 桌面端打开 `设置 > Hooks`，允许 `agent-island` 的 Hook，然后重启 Codex；应用不会自动改写 `config.toml`。
- **Pi**：若菜单提示“旧版待升级”，先点“移除旧版扩展…”，确认后再点“一键接入…”安装新版。若 Pi 扩展被手动修改或没有安装收据，应用不会覆盖；请按提示先自行备份到新路径（不要覆盖已有备份）、手动移走该文件；如存在旧安装收据，先执行 `./install.sh disconnect pi` 清理旧收据，再执行 `./install.sh connect pi`（或菜单“移除旧版扩展…”后“一键接入…”）。已有备份会保留。
- **Antigravity**：全局 Hook 也作用于 CLI/IDE；探针不返回审批决策，严格校验输出的宿主可能报告 Hook 错误。

### 图标来源与离线显示

- 豆包工作、WorkBuddy 在列表/后台任务等位置显示真正官方彩色图标：优先通过本机 `NSWorkspace` 根据运行宿主/对应 bundle ID 及安装路径（`/Applications`、`~/Applications`）读取宿主官方 App 图标，保持原色且不联网；缓存会在宿主后启动/安装后升级为实际 App 图标。
- 宿主未安装时使用随主包内置的官方静态图兜底（来源与抓取日期见 `Resources/AgentIcons/SOURCES.md`）：豆包工作官方入口 https://www.doubao.com/work 的官方 PNG 图标，WorkBuddy 官方入口 https://www.workbuddy.cn/ 引用的官方 SVG logo。产品运行时不联网，仅读取本地资源。

## 升级（同位置换包）

1. 在菜单中点“退出 Agent Island”。
2. 用新版 `Agent Island.app` 替换同一位置（例如 `/Applications/Agent Island.app`）的旧包；若 Finder 询问，选择替换。`安装助手.command` 在替换前先校验旧应用确为本应用（bundle ID 与安装标记），失败时尽量恢复原应用；若自动回滚也失败，会把原应用保留在 `~/Applications/.agent-island-previous.*/previous.app` 并打印路径，不会随清理删除。
3. 重新打开应用。宿主配置、安装收据与备份保留；探针链接仍指向同位置应用内的 helper，因此升级后继续可用。独立插件 ZIP 的升级按各包 `INSTALL.md` 在宿主插件管理中更新（DSH 0.3/0.4 支持版本 1.1.0）。

不要同时保留多个位置的旧副本并混用；若移动了应用位置，探针可能失效，菜单会安全提示而不会覆盖未知文件或链接。

## 移除

1. 打开菜单，对所有已接入的普通 Agent 点“断开接入…”并确认。原配置会恢复或保留当前内容，备份保留；共享原生探针不会自动删除。独立插件请在各自宿主插件管理中停用/移除 `agent-island`。
2. 仍在菜单中确认是否移除原生探针：如确认没有豆包工作/WorkBuddy 外置插件或后续 Agent 需要探针，点“管理 Agent → 移除原生探针…”显式清理指向当前应用的探针链接；不会删除未知文件、外部链接、用户配置、DSH 配置、旧导出目录或备份。
3. 完成以上菜单操作后再退出应用。
4. 将 `Agent Island.app` 移到废纸篓。`~/.notch-island/` 中的备份、旧导出目录和偏好可按需保留或手动删除。
5. 通过源码 `./install.sh install` 安装的用户仍可用 `./install.sh uninstall` 还原普通 Agent 配置并移除应用与自有探针链接；`uninstall` 不会删除 `~/.dsh` 配置、`~/.notch-island/export` 旧导出目录或备份。旧版 `~/Applications` 安装路径与收据保持兼容。

## 探针损坏与同名冲突

- 探针必须是 `~/.notch-island/bin/notch-island-hook`，由应用在确认接入或菜单确认“安装/修复原生探针…”后创建为指向稳定位置应用内 helper 的链接。
- 若该路径已有未知常规文件、不可执行文件、目录或指向其他位置的链接，应用会提示路径并拒绝覆盖/劫持，也不会写入宿主配置。请先自行备份并移走该路径后重试。
- 若现有链接指向临时目录、解压目录或 App Translocation 中的失效应用，应用会提示将 `Agent Island.app` 移到“应用程序”文件夹并重新打开；不会留下指向临时应用的新探针。
- 已接入但探针缺失时，菜单/CLI 的修复分支会重新安装探针且不改写宿主配置；若探针状态异常或冲突则拒绝并保留原路径。

## 已知限制

- 本包仅用系统 `codesign` 做临时签名（ad-hoc），未使用开发者证书、未公证；Finder/Gatekeeper 的真实拦截与“仍要打开”流程未在本轮实机验证，请按随包 `INSTALL.html`、`安装助手.command`、`打开隐私与安全性.command`/`.webloc` 与 macOS 正常安全提示处理，不要绕过系统安全检查。
- 位置错误与安全拦截要分开处理：提示 AppTranslocation/安装位置需调整时先把应用移到“应用程序”再重开；只有确认来源可信且遇到未公证拦截时，才在“隐私与安全性”手动点“仍要打开”。应用与 ZIP 助手不会自动确认、清除隔离属性、提权或覆盖已有应用。
- 仅支持 macOS 14+ 与构建机架构（ZIP 文件名已标注版本和 `arm64`/`x86_64`）；不含自动更新、联网或遥测。独立插件 ZIP 与主包同为临时本地包，不由应用自动下载/更新。
- 真实菜单点击、Finder 拖拽、真实宿主接入与 Pi 宿主升级流程尚未在本轮实机验证；已用隔离 HOME 和独立 Socket 验证底层逻辑。
- 本机未安装真实豆包工作与 WorkBuddy 桌面端：豆包工作个人插件 ZIP 上传界面、最低支持版本与真实事件顺序，以及 WorkBuddy 桌面端本地插件市场安装、桌面 Hook 实际触发与审批事件均未实机验证；已按官方文档核对并用隔离合成事件验证 Hook 脚本。真实宿主 App 图标读取路径已按 `NSWorkspace`/bundle ID/安装路径实现并断言备用官方静态图，但未在本机真实安装这两款宿主实测图标画面。豆包工作 Hooks 仅支持个人插件且无会话开始/结束、审批或独立错误事件；WorkBuddy 的 `PermissionRequest`/`Notification` 待处理映射仍需真实桌面端确认。
- DSH 接入/更新仍需在 DSH 桌面插件管理器确认，独立 ZIP 只提供本地插件文件与说明；真实 DSH 0.4.0-rc.1 插件加载/界面审批尚未实机验证。Codex 人工审批不提醒；Antigravity 无审批 Hook；更多边界见 `docs/validation.md`。

## 维护者本地打包

在仓库根目录执行（需要本机 Swift 工具链与系统 `codesign`/`ditto`，普通用户不需要）：

```sh
sh ./package.sh
```

产物位于已忽略的 `build/`：`build/Agent-Island-<版本>-<架构>.zip`（版本取自 `Info.plist`，架构取自 `uname -m`）、`build/dsh-agent-island.zip`、`build/workbuddy-agent-island.zip`、`build/doubao-agent-island.zip`，每个 ZIP 均输出同名 `.sha256`。脚本复用 `./install.sh build` 从源码构建、临时签名，先校验主包与三个独立插件的根结构、隐藏清单、执行权限与说明，再在临时目录生成并校验全部 ZIP/签名/校验和，全部通过后才事务式替换 `build/` 中旧产物；任一步失败不会留下“新包配旧哈希”。`./install.sh build` 仍生成 `build/Agent Island.app`（主包不再包含三个外置插件）。
