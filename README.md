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
  <a href="assets/readme/hero.png">静态预览</a> ·
  <a href="docs/installation.md">安装说明</a>
</p>

三个数字从左到右表示 **运行中、待处理或出错、已完成未读**。比如上图的[三条模拟任务](assets/readme/source/open.png)中，Codex 在跑测试，DeepSeek Harness 在等你审批，Claude Code 已经完成。点开需要处理的那一行，回到原应用就能继续。

## 快速开始

需要 **macOS 14 或更高版本**。如果装过旧版 Notch Island，请先卸载，两者共用本地通信路径。

### 1. 安装应用

在 [发布页](https://github.com/qianqianfkg-netizen/agent-island/releases) 查找以 `Agent-Island-` 开头的 ZIP。Apple 芯片选 `arm64`，Intel 芯片选 `x86_64`。如果还没有适合你的安装包，展开下方的「从源码安装」。

解压后双击 **`安装助手.command`**。它会把 App 复制到你的“应用程序”文件夹，尝试启动并打开“隐私与安全性”。也可以手动把 `Agent Island.app` 拖进“应用程序”，再从那里打开。

> 安装包仅做了临时签名，未经 Apple 公证。若首次打开被拦截，请先确认下载来源可信，再按[安装说明](docs/installation.md)处理。解压后的 `INSTALL.html` 也可以离线查看。

<details>
<summary><strong>从源码安装</strong>（需要 Xcode Command Line Tools 和 Swift 5.9+）</summary>

用普通账户在终端运行，无需 `sudo`。

```sh
git clone https://github.com/qianqianfkg-netizen/agent-island.git
cd agent-island
./install.sh
```

脚本会编译、安装并启动应用。默认不修改任何 Agent 配置，也不开启登录时启动。

</details>

### 2. 接入一个 Agent

点击菜单栏的**胶囊图标 → 管理 Agent**，选择已安装的 Agent，点「一键接入…」，核对配置路径和备份说明后再确认。

如果用的是 **Codex、DeepSeek Harness、豆包工作或 WorkBuddy**，先按[接入指南](#接入指南)完成额外授权或插件安装。

### 3. 试一个任务

重新打开刚接入的 Agent，发起一个任务，然后切到别的应用。留意主屏顶部蓝色 ▶ 旁的数字。任务完成后，绿色 ✓ 旁的数字会增加。没有任务时，状态岛会隐藏，菜单栏的胶囊图标仍在。

## 接入指南

支持 11 款 Agent。其中 **Claude Code、Antigravity、Cursor、Gemini CLI、GitHub Copilot CLI、OpenCode、Pi** 都可以直接从「管理 Agent」接入。

- Claude Code 可以提醒权限请求。Antigravity 能提醒明确的提问，但和 Cursor 一样，没有原生审批提醒。长时间运行不会被当成等待审批。
- GitHub Copilot CLI 为实验性支持，事件字段可能随版本变化。Pi 如果显示「旧版待升级」，按提示移除旧版扩展后再接入。

### 需要额外确认的 4 款 Agent

| Agent | 还需要做什么 |
| --- | --- |
| Codex | 一键接入后，在 CLI 执行 `/hooks`，或在 ChatGPT / Codex 桌面端的「设置 → Hooks」允许 `agent-island`，再重启 Codex。 |
| DeepSeek Harness（DSH） | 选「安装/更新 DSH 插件…」，在 DSH 插件管理器中添加提示的本地目录，确认后重启。支持 0.3.x 和 0.4.x。 |
| 豆包工作 | 选「准备豆包工作插件…」，在独立桌面客户端上传导出的个人插件 ZIP 并启用。 |
| WorkBuddy | 选「准备 WorkBuddy 插件…」，在桌面端 5.3.5+ 添加导出的本地插件市场，安装并启用 `agent-island`。 |

DSH 支持审批提醒。Codex 只监控本地会话，能提醒必须回答才能继续的提问，**不提醒人工审批**。豆包工作没有审批或独立错误事件。

豆包工作和 WorkBuddy 已通过隔离测试，真实客户端接入仍待验证。导出插件后需要在对应客户端手动启用。详见[接入步骤](docs/installation.md)和[验证记录](docs/validation.md)。

## 日常使用

- **找出需要处理的任务。** 待处理和出错的会话排在前面。有错误时，中间的黄色暂停符号会变成红色感叹号。
- **切回工作现场。** 点击卡片通常会激活对应应用。普通终端只能切回应用，WezTerm 和 tmux 会尝试定位到原分屏。点行尾的 × 只会移除卡片，任务继续执行。
- **选择想听到的提醒。** 在菜单栏分别开关待处理、出错和完成提示音，也可以选择「全部静音」。
- **减少后台任务打扰。** Pi 的后台 RPC 任务正常完成后默认静音，5 秒后归档。点击这类卡片不会切换窗口。归档时间可在「后台任务完成后归档」里调整，出错和待处理仍会提醒。

## 隐私与数据

Agent Island 使用 Swift、AppKit 和 SwiftUI 开发，零第三方依赖。状态通过本机 Unix Socket 传递，无需定时轮询。应用不联网、无遥测，不采集提示词或对话正文。

**共享屏幕时请留意预览。** 展开的列表和自动预览可能显示项目目录名、会话标题、工具名或文件名。任务状态只保存在内存中。

应用只在你确认后修改对应的 Agent 配置，并保留已有备份。DSH、豆包工作和 WorkBuddy 的插件由你在各自应用里管理。

<details>
<summary><strong>如何升级、断开或卸载？</strong></summary>

- **升级**时先退出，用新版 App 替换同一位置的旧版，再重新打开。
- **断开**时在「管理 Agent」里点「断开接入…」。DSH、豆包工作和 WorkBuddy 的插件请在各自应用里移除。
- **卸载**前先断开接入，再退出并移除 App。源码安装可用 `./install.sh uninstall`。备份会保留。

</details>

[安装、升级与移除](docs/installation.md) · [数据边界与验证记录](docs/validation.md) · [DSH 插件说明](integrations/dsh-agent-island/README.md)

基于 [Notch Island](https://github.com/MANISH007700/notch-island) 开发，沿用 `NotchIsland` 可执行文件名和 `~/.notch-island/` 状态目录。采用 [MIT 许可证](LICENSE)。
