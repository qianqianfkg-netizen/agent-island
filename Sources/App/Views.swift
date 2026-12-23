import AppKit
import SwiftUI
import Shared

extension Agent {
    var logoStyle: AnyShapeStyle {
        switch self {
        case .antigravity:
            AnyShapeStyle(LinearGradient(colors: [.red, .yellow, .green, .blue, .blue],
                                         startPoint: UnitPoint(x: 0.64, y: 0), endPoint: UnitPoint(x: 0.4, y: 0.72)))
        case .dsh: AnyShapeStyle(Color(red: 0.34, green: 0.55, blue: 1))
        case .claude: AnyShapeStyle(Color(red: 0.92, green: 0.53, blue: 0.38))
        case .gemini: AnyShapeStyle(LinearGradient(colors: [.pink, .purple, .blue, .cyan], startPoint: .topTrailing, endPoint: .bottomLeading))
        case .codex, .cursor, .copilot, .opencode, .pi: AnyShapeStyle(Color.white.opacity(0.94))
        }
    }

    var name: String {
        switch self {
        case .dsh: "DeepSeek Harness"
        case .antigravity: "Antigravity"
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        case .cursor: "Cursor"
        case .copilot: "GitHub Copilot CLI"
        case .opencode: "OpenCode"
        case .pi: "Pi"
        }
    }
}

extension Status {
    var label: String {
        switch self { case .running: "运行中"; case .pending: "待处理"; case .error: "出错"; case .done: "已完成" }
    }
    var color: Color {
        switch self {
        case .running: Color(red: 0.35, green: 0.72, blue: 1)
        case .pending: Color(red: 1, green: 0.76, blue: 0.29)
        case .error: Color(red: 1, green: 0.42, blue: 0.41)
        case .done: Color(red: 0.34, green: 0.88, blue: 0.62)
        }
    }
    var symbol: String {
        switch self { case .running: "play.fill"; case .pending: "pause.fill"; case .error: "exclamationmark"; case .done: "checkmark" }
    }
}

struct IslandView: View {
    let rows: [Session]
    let counts: [Int]
    let notch: CGFloat
    let bar: CGFloat
    let expanded: Bool
    let updateInfo: (AntigravityInfo, Session) -> Void
    let updateCodexInfo: (CodexInfo?, Session) -> Void
    let select: (Session) -> Void
    let close: (Session) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                meter(.running, counts[0]).frame(width: notch > 0 ? 76 : 38)
                if notch > 0 { Color.clear.frame(width: notch) }
                meter(rows.contains { $0.status == .error } ? .error : .pending, counts[1])
                meter(.done, counts[2])
            }.frame(height: bar)
            if expanded {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            line(row).frame(height: 58)
                                .task(id: row.updated) {
                                    if row.agent == .antigravity {
                                        guard row.agyInfo?.project == nil || row.agyInfo?.title == nil else { return }
                                        let info = await Task.detached(priority: .utility) {
                                            AntigravityInfo.lookup(row, root: home)
                                        }.value
                                        if let info, !Task.isCancelled { updateInfo(info, row) }
                                    } else if row.agent == .codex {
                                        // Re-run on every appearance and every new event; a nil result
                                        // is delivered too so a cleared name removes the old title.
                                        let info = await Task.detached(priority: .utility) {
                                            CodexInfo.lookup(row, root: home)
                                        }.value
                                        if !Task.isCancelled { updateCodexInfo(info, row) }
                                    }
                                }
                        }
                    }.padding(.horizontal, 12)
                }.padding(.bottom, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white).background(.black)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: notch > 0 ? 0 : 14, bottomLeadingRadius: expanded ? 21 : 14,
                                          bottomTrailingRadius: expanded ? 21 : 14, topTrailingRadius: notch > 0 ? 0 : 14))
        .environment(\.colorScheme, .dark)
    }

    func meter(_ state: Status, _ n: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: state.symbol).font(.system(size: 9, weight: .heavy)).foregroundStyle(state.color)
            Text(String(n)).font(.system(size: 13, weight: .semibold).monospacedDigit())
        }.frame(width: 38).opacity(n == 0 ? 0.56 : 1)
            .accessibilityElement(children: .ignore).accessibilityLabel("\(state.label) \(n)")
    }

    func line(_ s: Session) -> some View {
        let project = s.project, detail = s.detail
        let hint = [s.chatTitle, s.activity, s.background ? "后台任务" : "切回 \(s.host ?? s.agent.name)"]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        return HStack(spacing: 4) {
            Button { select(s) } label: {
                HStack(spacing: 11) {
                    Group {
                        if let logo = agentLogo(s.agent.rawValue) { Image(nsImage: logo).renderingMode(s.agent == .pi ? .original : .template).resizable().scaledToFit() }
                        else { Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 18)) }
                    }.frame(width: 22, height: 22).foregroundStyle(s.agent.logoStyle).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text(project.isEmpty ? s.agent.name : project).font(.system(size: 13, weight: .semibold)).truncationMode(.middle)
                            if !project.isEmpty { Text(s.agent.name).font(.system(size: 11)).foregroundStyle(.white.opacity(0.69)).fixedSize() }
                            if let badge = s.backgroundBadge { Text(badge).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 5).padding(.vertical, 1).background(Color.white.opacity(0.14), in: Capsule()).fixedSize() }
                        }
                        Text(detail.isEmpty ? s.status.label : detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75)).truncationMode(.middle)
                    }.lineLimit(1)
                    Spacer(minLength: 2)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(s.status.label).foregroundStyle(s.status.color)
                        Text(s.since, style: .timer).monospacedDigit().fixedSize().frame(width: 68, alignment: .trailing).foregroundStyle(.white.opacity(0.67))
                    }.font(.system(size: 11, weight: .medium))
                }.padding(.leading, 8).frame(height: 54).contentShape(Rectangle())
            }.buttonStyle(.plain).help(hint)
            Button { close(s) } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).frame(width: 28, height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(.white.opacity(0.72)).help(s.unread ? "标为已读" : "关闭此条")
        }
    }
}
