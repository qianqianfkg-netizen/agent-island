> 顶层工作区规范见 [../../RULES.md](../../RULES.md)，跨项目总看板见 [../../TODO.md](../../TODO.md)。

# AGENTS.md — Agent Island 开发规范

macOS 14+ 原生菜单栏 AI Agent 状态监控岛（纯 Swift + AppKit/SwiftUI，零第三方依赖，Unix Socket 事件驱动）。动态进度见 [PROGRESS.md](PROGRESS.md)，安装用法见 [README.md](README.md)，验证与限制见 [docs/validation.md](docs/validation.md)。

## 不可协商红线

1. **零依赖与零轮询**：仅使用 Swift 标准库 + 系统框架，不引入第三方包与后台定时轮询；不采集提示词或对话正文，不联网、无遥测。
2. **被动观测原则**：禁止探针等待回执，禁止未经用户确认自动改写宿主 Agent 配置文件；Antigravity 无原生审批 Hook，严禁按超时猜测“疑似等待审批”。
3. **路径与兼容边界**：为兼容上游路径约定，二进制名保持 `NotchIsland`、状态目录保持 `~/.notch-island/`；禁止覆盖用户备份。
4. **模块自然隔离**：`Sources/Shared/`（公共协议/模型）← `Sources/Hook/` 与 `Sources/App/`，不反向依赖；DSH 插件位于 `integrations/dsh-agent-island/`。
5. **测试边界**：本机 CLT 无 XCTest，测试使用 Swift 断言 + Python/Node 隔离脚本，所有测试必须使用临时 `HOME` 与隔离 Socket，绝不污染真实 `~/.notch-island/`。

## 修改后必验

```sh
SWIFTPM_FLAGS=--disable-sandbox ./check.sh
```

> 属于 `lightweight` 档工具项目，豁免多层架构外部 Lint；单文件仍保持简洁，避免无故膨胀。
