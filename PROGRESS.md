# PROGRESS.md — Agent Island
更新: 2026-12-13 | 代码基线: ee6eadb | 工作树: clean | 活跃任务: 探针接入
## 一、当前基线
macOS 14+，SwiftPM，无第三方依赖。原版 6217ed2 的同步审批和轮询已移除。
## 二、生效中决策与已知坑点
CLT 无 XCTest 和 SwiftUI State 宏，测试使用 Swift 断言。禁止探针等待回执和自动修改配置。
## 三、下一步入口
实现原生 Hook 和 DSH 插件，验证断线延迟。
## 四、近期里程碑
- 493600e 单向套接字和状态机。
- ee6eadb 主屏胶囊、悬停探活与静默归档。
## 五、最近实测基线
2026-12-13：swift build、./check.sh、隔离 nc -U 多行流转通过。
面板测试归零隐藏、假 PID 清理通过，发布版归零物理占用 21.4 MB、RSS 91.7 MB。
