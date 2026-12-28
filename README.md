<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="assets/readme/hero.png">
    <img src="assets/readme/hero.gif" width="100%" alt="Agent Island 悬停演示：DeepSeek Harness 等待审批，Codex 正在运行测试，Claude Code 已完成">
  </picture>
</p>

<p align="center">
  <strong>Agent Island · Mac 上的 AI 任务状态岛</strong><br>
  在屏幕顶部看进度，悬停看详情，点击切回应用。
</p>

<p align="center">
  <a href="#快速开始">快速开始</a> ·
  <a href="#接入指南">接入指南</a> ·
  <a href="#独立插件">独立插件</a> ·
  <a href="assets/readme/hero.png">静态预览</a>
</p>

上图的[三条模拟任务](assets/readme/source/open.png)里，Codex 在跑测试，Claude Code 已经完成，DeepSeek Harness 在等你审批。点击排在最前面的待处理任务，就能切回原应用。

## 快速开始

需要 **macOS 14 或更高版本**。如果装过旧版 Notch Island，请先卸载，两者共用本地通信路径。

### 1. 安装应用

在[发布页](https://github.com/qianqianfkg-netizen/agent-island/releases)下载以 `Agent-Island-` 开头的主应用 ZIP。Apple 芯片选 `arm64.zip`，Intel 芯片选 `x86_64.zip`。如果没有适合你的安装包，展开下方的「从源码安装」。

**使用 WorkBuddy、豆包工作或 DeepSeek Harness（DSH）时，还要单独下载对应的[插件 ZIP](#独立插件)。** 其他 8 款 Agent 只需主应用。

#### 把安装包发给 AI 助手（推荐）

把**主应用 ZIP** 拖进能操作这台 Mac 的 AI 助手对话框，粘贴下面这段话，一起发送。**不用解压，也不用填路径。**

<p align="center">
  <img src="assets/readme/send-zip.svg" width="100%" alt="发送示意：把主应用 ZIP 拖到 AI 助手的输入框，附上下面的安装提示词一起发送">
</p>

```text
请用我发来的 ZIP 安装 Agent Island。
解压后按 INSTALL.md 校验、安装并启动。
请确认应用从安装目录运行。
若系统拦截，请引导我在设置里放行。
清除隔离属性或修改 Agent 配置前，
请先说明原因，等我确认。
```

安装包仅做了临时签名，未经 Apple 公证。首次打开若被系统拦截，请先确认下载来源可信，再按提示操作。

<details>
<summary><strong>手动安装</strong>（用访达安装，或处理系统拦截）</summary>

1. 解压主应用 ZIP，**用访达（Finder）**把 `Agent Island.app` 拖进 `/Applications`（若无写权限再拖进 `~/Applications`）。
2. 从“应用程序”打开 `Agent Island.app`。若 macOS 提示未公证被拦截，确认下载来源可信后，打开 **苹果菜单 → 系统设置 → 隐私与安全性 → 滚动到底部“安全性”区域**，找到 Agent Island 并点 **「仍要打开」** 输入密码确认。
3. 若已放进 `/Applications` 仍弹出临时隔离（`AppTranslocation`）提示，说明下载隔离属性 `com.apple.quarantine` 未清除；确认来源可信后，可在终端运行 `xattr -dr com.apple.quarantine "/Applications/Agent Island.app"`，用 `xattr -p com.apple.quarantine "/Applications/Agent Island.app"` 确认返回 `No such xattr` 后重新打开。

</details>

<details>
<summary><strong>从源码安装</strong>（需要 Xcode Command Line Tools 和 Swift 5.9+）</summary>

用普通账户在终端运行，无需 `sudo`。

```sh
git clone https://github.com/qianqianfkg-netizen/agent-island.git
cd agent-island
./install.sh
```

脚本会编译、安装并启动应用。默认不修改任何 Agent 配置，也不开启登录时启动。

如果还需要独立插件，可以在仓库根目录运行 `sh ./package.sh`，从 `build/` 目录取出需要的插件 ZIP，再按下方说明安装。

</details>

### 2. 接入一个 Agent

点击菜单栏的**胶囊图标 → 管理 Agent**，选择你正在使用的 Agent。下图以 Codex 为例。

<p align="center">
  <img src="assets/readme/connect.svg" width="100%" alt="菜单示意：点击胶囊图标，依次选择管理 Agent、Codex、一键接入…">
</p>

- 看到「一键接入…」时，点击并核对配置路径和备份说明后确认。**Codex** 还需[允许 Hooks](#一键接入)。
- 看到「独立插件」时，点「查看独立插件安装说明…」，按[对应步骤](#独立插件)在该 Agent 的客户端里安装并启用插件。

### 3. 试一个任务

重新打开刚接入的 Agent，发起一个任务，然后切到别的应用。留意主屏顶部蓝色 ▶ 旁的数字。任务完成后，绿色 ✓ 旁的数字会增加。没有任务时，状态岛会隐藏，菜单栏的胶囊图标仍在。

## 接入指南

Agent Island 支持 11 款 Agent，其中 8 款可从菜单直接接入，3 款通过独立插件接入。

### 一键接入

**Claude Code、Codex、Antigravity、Cursor、Gemini CLI、GitHub Copilot CLI、OpenCode、Pi** 都可以在「管理 Agent」里接入。

- **Codex** 接入后，在 Codex CLI 执行 `/hooks`，或在 ChatGPT / Codex 桌面端的「设置 → Hooks」允许 `agent-island`，再重启 Codex。仅支持本地会话，能提醒需要回答才能继续的提问，**不提醒人工审批**。
- **Claude Code** 可以提醒权限请求。**Antigravity** 能提醒明确的提问，但和 **Cursor** 一样，没有原生审批提醒。长时间运行不会被当成等待审批。
- **GitHub Copilot CLI** 为实验性支持，事件字段可能随版本变化。**Pi** 如果显示「旧版待升级」，按提示移除旧版扩展后再接入。

### 独立插件

主应用不再内置或导出这三个插件。从[发布页](https://github.com/qianqianfkg-netizen/agent-island/releases)按需下载对应 ZIP，保持 Agent Island 运行，在各自客户端完成安装和授权。

**WorkBuddy 和豆包工作**共用一个传递任务状态的原生探针。在「管理 Agent」底部查看「原生探针」，若未安装，点「安装/修复原生探针…」并确认。显示「已就绪」即可。**DSH 无需探针。**

| 安装说明 | 下载后怎么装 |
| --- | --- |
| [WorkBuddy](docs/workbuddy-agent-island.INSTALL.md) | 将 `workbuddy-agent-island.zip` 解压到长期保留的位置。在桌面端 5.3.5+ 的「插件 → + → 添加插件市场」选择解压后的根目录，保留隐藏的 `.codebuddy-plugin` 文件夹，再安装并启用 `agent-island`。 |
| [豆包工作](docs/doubao-agent-island.INSTALL.md) | 在独立桌面客户端打开「插件·技能·伙伴 → 插件 → 添加/上传插件」，选择 `doubao-agent-island.zip` 作为个人插件上传，授权并启用。 |
| [DSH](docs/dsh-agent-island.INSTALL.md) | 将 `dsh-agent-island.zip` 解压到长期保留的位置。在 DSH 0.3.x 或 0.4.x 的插件管理器中选择「添加插件 → 本地目录」，选中完整目录，确认后重启 DSH。 |

DSH 插件直接连接本机应用，支持审批提醒。豆包工作没有审批或独立错误事件。三个独立包已通过隔离测试，客户端实际加载和 WorkBuddy 审批提醒仍待实机验证。详见[验证记录](docs/validation.md)。

## 日常使用

状态岛上的三个数字，从左到右分别是**运行中、待处理或出错、已完成未读**的任务数。把鼠标移到岛上，就能看到[具体是哪些任务](docs/assets/detail.png)。

<p align="center">
  <img src="assets/readme/counts.svg" width="100%" alt="状态岛读数示例：4 个任务运行中，1 个待处理，3 个已完成未读">
</p>

- **找出需要处理的任务。** 待处理和出错的会话排在前面。有错误时，中间的黄色暂停符号会变成红色感叹号。任务完成或出错后，计时停止，保留本轮耗时。
- **切回工作现场。** 点击卡片通常会激活对应应用。普通终端只能切回应用，WezTerm 和 tmux 会尝试定位到原分屏。点行尾的 × 只会移除卡片，任务继续执行。
- **选择想听到的提醒。** 在菜单栏分别开关待处理、出错和完成提示音，也可以选择「全部静音」。
- **减少后台任务打扰。** Pi 的后台 RPC 任务正常完成后默认静音，5 秒后归档。点击这类卡片不会切换窗口。归档时间可在「后台任务完成后归档」里调整，出错和待处理仍会提醒。

## 隐私与数据

Agent Island 使用 Swift、AppKit 和 SwiftUI 开发，零第三方依赖。状态通过本机 Unix Socket 传递，无需定时轮询。应用不联网、无遥测，不采集提示词或对话正文。

**共享屏幕时请留意预览。** 展开的列表和自动预览可能显示项目目录名、会话标题、工具名或文件名。任务状态只保存在内存中。

应用只在你确认后修改对应的 Agent 配置，并保留已有备份。DSH、豆包工作和 WorkBuddy 的插件由你在各自应用里管理。

<details>
<summary><strong>如何升级、断开或卸载？</strong></summary>

- **升级**时先退出，用新版 App 替换同一位置的旧版，再重新打开。若之前用的是旧版导出的 1.0.0 插件，请下载对应的 1.1.0 独立包，按包内 `INSTALL.md` 在客户端更新。主应用不会自动更新插件。
- **断开**时在「管理 Agent」里点「断开接入…」。独立插件请在各自客户端里停用或移除。断开最后一个 Agent 后，共享探针仍会保留。
- **卸载**前先断开接入并停用插件。确认没有 Agent 需要探针后，点「管理 Agent → 移除原生探针…」，再退出并移除 App。源码安装可用 `./install.sh uninstall`。旧插件导出目录和备份会保留。

</details>

[安装、升级与移除](docs/installation.md) · [数据边界与验证记录](docs/validation.md) · [独立插件](#独立插件)

基于 [Notch Island](https://github.com/MANISH007700/notch-island) 开发，沿用 `NotchIsland` 可执行文件名和 `~/.notch-island/` 状态目录。采用 [MIT 许可证](LICENSE)。
