# Agent Island 安装、升级与移除

本说明适用于维护者从源码打出的本机架构 ZIP 包。普通用户只需解压、拖入应用文件夹并在菜单中确认，无需编译、开发工具、终端命令、管理员权限或仓库。应用为临时签名（ad-hoc），**未做开发者签名或公证**。

## 包内容

ZIP 解压后包含 `Agent Island.app` 和本说明。应用包内包含主程序、原生探针 `Contents/Helpers/notch-island-hook`、Pi/OpenCode/DSH 集成、`LICENSE` 与本说明。

## 首次安装

1. 解压 ZIP，将 `Agent Island.app` 拖到 `/Applications`，或拖到当前用户的 `~/Applications`（后者不需要管理员权限）。不要直接从下载目录、解压目录或临时目录运行。
2. 若应用已在别处打开，请先退出，再从“应用程序”目录重新打开。系统若把应用放到临时隔离位置（App Translocation），应用会提示正确安装位置，且不会创建指向临时位置的探针。
3. 启动后菜单栏出现胶囊图标（没有任务时也会显示）。点击图标打开菜单；首次使用提示会指向“管理 Agent”。
4. 在“管理 Agent”中选择已安装的 Agent，点“一键接入…”，阅读配置路径与备份说明后点“确认”。取消或未确认不会修改宿主配置。
5. 首次接入时若探针不存在，应用会在确认后创建 `~/.notch-island/bin/notch-island-hook`，指向当前应用包内的 helper；不需要终端。接入前会备份原配置为 `.bak-agent-island`，已有备份不会被覆盖。

### 接入后的下一步

- **Codex**：接入后还需在 Codex CLI 执行 `/hooks`，或在 ChatGPT/Codex 桌面端打开 `设置 > Hooks`，允许 `agent-island` 的 Hook，然后重启 Codex；应用不会自动改写 `config.toml`。
- **Pi**：若菜单提示“旧版待升级”，先点“移除旧版扩展…”，确认后再点“一键接入…”安装新版。若 Pi 扩展被手动修改或没有安装收据，应用不会覆盖；请按提示先自行备份到新路径（不要覆盖已有备份）、手动移走该文件，再点“一键接入…”。已有备份会保留。
- **DSH**：按提示备份并在 DSH 插件管理器中添加本地插件目录，或移除 `dsh-agent-island`；应用不会直接写入 DSH 配置。
- **Antigravity**：全局 Hook 也作用于 CLI/IDE；探针不返回审批决策，严格校验输出的宿主可能报告 Hook 错误。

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

- 本包仅用系统 `codesign` 做临时签名（ad-hoc），未使用开发者证书、未公证；Finder/Gatekeeper 的真实拦截与“仍要打开”流程未在本轮实机验证，请按 macOS 正常安全提示处理，不要绕过系统安全检查。
- 仅支持 macOS 14+ 与构建机架构（ZIP 文件名已标注版本和 `arm64`/`x86_64`）；不含自动更新、联网或遥测。
- 真实菜单点击、Finder 拖拽、真实宿主接入与 Pi 宿主升级流程尚未在本轮实机验证；已用隔离 HOME 和独立 Socket 验证底层逻辑。
- DSH 接入仍需在 DSH 插件管理器确认；Codex 人工审批不提醒；Antigravity 无审批 Hook；更多边界见 `docs/validation.md`。

## 维护者本地打包

在仓库根目录执行（需要本机 Swift 工具链与系统 `codesign`/`ditto`，普通用户不需要）：

```sh
sh ./package.sh
```

产物位于已忽略的 `build/`：`build/Agent-Island-<版本>-<架构>.zip`（版本取自 `Info.plist`，架构取自 `uname -m`），并输出 SHA-256。脚本复用 `./install.sh build` 从源码构建、临时签名、校验签名与包内文件，再用 `ditto` 保留 `.app` 结构、执行位和签名打包。`./install.sh build` 仍生成 `build/Agent Island.app`。
