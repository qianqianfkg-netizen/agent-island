# Agent Island

基于 [notch-island](https://github.com/MANISH007700/notch-island/tree/6217ed2) 的 macOS 14+ 只读分支。主屏顶部三个数字依次为运行、待处理或错误、完成未读。悬停展开、点击回到宿主、× 关闭单条。无会话时面板销毁，菜单栏胶囊保留设置入口。没有额度、远程审批、常驻扫描或网络服务。

## 构建和安装

需要 Apple Command Line Tools（Swift 5.9+，本机验证 6.4.2），不需要 npm 依赖。普通用户执行，不要 sudo：

```sh
swift build                  # 开发版
./install.sh build           # 只生成 build/Agent Island.app，不安装
./install.sh                 # 安装至 ~/Applications 并启动，不写任何 Agent 配置
./install.sh install --login antigravity dsh  # 显式选择登录项、全局 Hook 和 DSH 接入准备
```

**接入前先看 [验证与限制](docs/validation.md)**。旧版 Notch Island 与本应用共用 Socket 和命令路径，请先用原版安装器断开并卸载，不要同时运行。

菜单栏 → 管理 Agent → 选择对应 Agent → 一键接入并确认。也可执行：

```sh
./install.sh connect antigravity
./install.sh connect dsh     # 备份 desktop 配置，打印本地插件目录
./install.sh connect claude codex cursor gemini copilot opencode
./install.sh disconnect antigravity
./install.sh disconnect dsh  # 备份后，在 DSH 插件管理器中移除
./install.sh uninstall       # 恢复自有接入、注销登录项、移除应用及探针；保留备份
```

- **DSH Desktop**：按提示在插件管理器添加打印出的本地目录（或选择仓库中的 [插件](integrations/dsh-agent-island/)），确认后检查 `dsh-agent-island` 已启用。卸载前先通过同一管理器移除该包。不要直接编辑 profile 或在其中执行 pnpm。
- **Antigravity**：全局配置也作用于 CLI 和 IDE。六个事件均不返回审批结果，若宿主要求有效决策 JSON 而报错，请断开，不要加自动授权。长任务可能误判为等待审批。
- 现有配置先备份 `.bak-agent-island`。原文件没有后续变化时逐字节恢复；有变化则先再次备份，仅移除自有命令。文件损坏或归属不明时拒绝覆盖。
- 登录项还可从菜单开启；若系统要求授权，到系统设置 → 通用 → 登录项与扩展确认。仅本地 ad-hoc 签名，未公证。

## 验证

```sh
./check.sh                   # Swift 断言 + Hook/插件隔离测试，需要 Node 及系统 Python 3
sh Tests/install.sh          # 临时 HOME 安装、升级、还原，不注册登录项
/usr/bin/python3 Tests/measure.py  # 先 build；短暂展示测试面板，测量签名版
```

[架构和性能报告](docs/validation.md) · [插件说明](integrations/dsh-agent-island/README.md) · [MIT](LICENSE)
