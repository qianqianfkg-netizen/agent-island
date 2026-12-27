import Foundation
import Shared

// Never wait for a decision or write to stdout. Drop partial, oversized or stalled input.
func payload() -> [String: Any]? {
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 16384)
    let deadline = DispatchTime.now() + .milliseconds(150)
    while data.count <= 1_048_576, waitForFD(STDIN_FILENO, POLLIN, until: deadline) {
        let n = read(STDIN_FILENO, &buffer, buffer.count)
        if n < 0 && errno == EINTR { continue }
        if n == 0 { return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] }
        guard n > 0 else { return nil }
        data.append(contentsOf: buffer.prefix(n))
    }
    return nil
}

func option(_ key: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
    return args[i + 1]
}

func text(_ items: Any?...) -> String? {
    for case let s as String in items where !s.isEmpty { return s }
    return nil
}

func normalize(_ raw: [String: Any], started: Int64) -> Event? {
    guard let name = text(option("--event"), raw["hookEventName"], raw["hook_event_name"], raw["event"]),
          let ownID = text(raw["conversationId"], raw["conversation_id"], raw["session_id"], raw["sessionId"], raw["thread_id"]), ownID.utf8.count <= 480 else { return nil }
    let fallback = raw["conversationId"] != nil ? "antigravity" : raw["conversation_id"] != nil ? "cursor" : "claude"
    guard let agent = Agent(rawValue: text(option("--agent"), raw["agent"]) ?? fallback),
          !(agent == .claude && raw["cursor_version"] != nil) else { return nil }
    // Any harness can emit one hook payload per subagent, carrying its own id plus a
    // parent/root id. A subagent is part of the parent turn, not a separate task.
    // Prefer the root, then the immediate parent; skip empty, oversized or self-referential
    // values so one malformed field cannot defeat the fallback. An explicit depth/origin
    // marker that says "root" also disables folding.
    var markedRoot = false
    if let depth = raw["nestingDepth"] as? Int, depth <= 0 { markedRoot = true }
    if let depth = raw["nesting_depth"] as? Int, depth <= 0 { markedRoot = true }
    for key in ["isSubagent", "subagent"] {
        if let flag = raw[key] as? Bool, !flag { markedRoot = true }
    }
    if let origin = text(raw["origin"], raw["sessionOrigin"]), origin.lowercased() != "subagent" { markedRoot = true }
    var parentID: String?
    if !markedRoot {
        for value in [raw["rootConversationId"], raw["root_conversation_id"],
                      raw["rootSessionId"], raw["root_session_id"],
                      raw["parentConversationId"], raw["parent_conversation_id"],
                      raw["parentSessionId"], raw["parent_session_id"]] {
            if let candidate = text(value), !candidate.isEmpty, candidate.utf8.count <= 480, candidate != ownID {
                parentID = candidate
                break
            }
        }
    }
    let id = parentID ?? ownID
    let call = raw["toolCall"] as? [String: Any]
    func object(_ value: Any?) -> [String: Any]? {
        if let object = value as? [String: Any] { return object }
        guard let string = value as? String, let data = string.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
    let args = object(call?["args"]) ?? object(raw["tool_input"]) ?? object(raw["toolInput"]) ?? object(raw["toolArgs"])
    let tool = text(call?["name"], raw["tool_name"], raw["toolName"], raw["tool"])
    let toolError = object(raw["tool_result"])?["error"] ?? object(raw["tool_response"])?["error"]
    // Antigravity's Stop payload always carries `error`; an empty string means success.
    func nonemptyError(_ value: Any?) -> Bool {
        if let text = value as? String { return !text.isEmpty }
        return value != nil && !(value is NSNull)
    }
    let hasError = nonemptyError(raw["error"]) || nonemptyError(toolError)
    let isToolError = (raw["isError"] as? Bool == true) || (raw["is_error"] as? Bool == true)
    let nameLower = name.lowercased()
    // Codex's PermissionRequest hook runs before approval routing: the same payload
    // covers human prompts, auto-review ("Approve for me") and hook-allowed requests,
    // and carries no reviewer field. It is not proof that a person must act, so it is
    // ordinary activity, never a wait. Codex's blocking questionnaire is a real wait:
    // PreToolUse with tool_name request_user_input (the _async variant is not blocking).
    let codexUserWait = agent == .codex && tool == "request_user_input"
    let kind: Event.Kind
    switch nameLower {
    case "sessionstart": kind = .session_start
    case "sessionend": kind = .session_end
    case "userpromptsubmit", "userpromptsubmitted", "usersubmittedprompt", "beforesubmitprompt", "beforeagent", "preinvocation", "postinvocation": kind = .working
    case "pretooluse", "beforetool": kind = tool == "AskUserQuestion" || codexUserWait ? .pending : .tool_start
    case "posttooluse", "aftertool", "posttoolusefailure": kind = .tool_end
    case "permissionrequest": kind = agent == .codex ? .working : .pending
    case "notification":
        guard let type = text(raw["notification_type"], raw["notificationType"]), ["permission_prompt", "ToolPermission", "elicitation_dialog"].contains(type) else { return nil }
        kind = .pending
    case "stopfailure", "erroroccurred": kind = .error
    case "interrupt": kind = .session_end
    case "stop", "afteragent", "agentstop":
        if hasError || raw["terminationReason"] as? String == "ERROR" ||
           (raw["status"] as? String)?.lowercased() == "error" { kind = .error }
        else if raw["terminationReason"] as? String == "USER_CANCELED" { kind = .session_end }
        else { kind = raw["fullyIdle"] as? Bool == false ? .working : .done }
    default:
        guard let mapped = Event.Kind(rawValue: name) else { return nil }
        kind = mapped
    }
    // A child's normal completion or exit must not finish or archive the parent card;
    // its errors and activity still roll up to the parent session.
    if parentID != nil, kind == .done || kind == .session_end { return nil }
    var e = Event(agent: agent, id: id, event: kind)
    e.ts = started
    e.session_id = e.key
    let workspace = (raw["workspacePaths"] as? [String])?.first { !$0.isEmpty }
    e.workspace = text(agent == .antigravity ? workspace : nil, raw["cwd"], workspace, (raw["workspace_roots"] as? [String])?.first, raw["workspace"]) ?? ""
    e.tool = short(tool)
    e.call_id = text(call?["id"], raw["tool_use_id"], raw["call_id"])
    // Only a root Pi event carries the extension's explicit ctx.mode === "rpc" flag.
    // Absent/false clears the mode for that session id; folded children leave it nil
    // so they can never change the parent card's mode.
    if agent == .pi, parentID == nil { e.background = raw["background"] as? Bool == true }
    // Free-text payload fields (title/_title/summary) may contain prompts, tool results or
    // command arguments. Only accept an explicit session name from a trusted host field
    // (Antigravity conversationTitle, Pi's getSessionName) or a fixed status whitelist.
    let explicitTitle: String?
    switch agent {
    case .antigravity: explicitTitle = text(raw["conversationTitle"])
    case .pi: explicitTitle = text(raw["title"])
    default: explicitTitle = nil
    }
    e.title = parentID != nil ? nil : short(explicitTitle)
    let path = text(args?["Path"], args?["file_path"], args?["path"])
    let command = text(args?["CommandLine"], args?["command"], args?["cmd"])?.split(whereSeparator: \.isWhitespace).first.map(String.init)
    // Only known executable names: even the first token may be a secret assignment.
    let safe = ["git", "make", "swift", "xcodebuild", "npm", "pnpm", "cargo", "go", "pytest", "node", "python3"]
    let executable = command.flatMap { safe.contains($0) ? $0 : nil }
    let fixedStatuses: Set<String> = [
        "等待确认", "等待用户输入", "等待回答问题", "等待审批", "思考中",
        "工具执行失败", "执行出错，请在原应用查看", "执行出错，请在 Harness 查看"
    ]
    let fixedSummary = text(raw["summary"]).flatMap { fixedStatuses.contains($0) ? $0 : nil }
    let toolName = text(args?["ToolName"]).flatMap { value -> String? in
        let allowed = value.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "_.:-/".unicodeScalars.contains($0) }
        return allowed && value.utf8.count <= 80 ? value : nil
    }
    if kind == .error { e.summary = "执行出错，请在原应用查看" }
    else if kind == .tool_end && (hasError || isToolError || nameLower == "posttoolusefailure") { e.summary = "工具执行失败" }
    else { e.summary = short(text(fixedSummary, path.map { ($0 as NSString).lastPathComponent }, executable, toolName)) }
    let origin = option("--parent").flatMap(Int32.init) ?? getppid()
    let parent = terminalInfo(from: origin)
    e.pid = (raw["pid"] as? Int32) ?? parent.pid ?? origin
    let env = ProcessInfo.processInfo.environment
    e.host_app = text(raw["host_app"], parent.host, env["__CFBundleIdentifier"], env["TERM_PROGRAM"])
    if agent == .antigravity, e.host_app == nil {
        let transcript = text(raw["transcriptPath"]) ?? ""
        if transcript.contains("antigravity-ide/") { e.host_app = "com.google.antigravity-ide" }
        else if !transcript.contains("antigravity-cli/") { e.host_app = "com.google.antigravity" }
    }
    if let pane = env["TMUX_PANE"], let server = env["TMUX"]?.split(separator: ",").first { e.terminal_target = "tmux:\(pane):\(server)" }
    else if let pane = env["WEZTERM_PANE"] { e.terminal_target = "wezterm:\(pane):" + (env["WEZTERM_UNIX_SOCKET"] ?? "") }
    else { e.terminal_target = text(raw["terminal_target"], env["ITERM_SESSION_ID"], env["TERM_SESSION_ID"]) }
    return e
}

signal(SIGPIPE, SIG_IGN)
let fd = socket(AF_UNIX, SOCK_STREAM, 0)
guard fd >= 0, var address = unixAddress(socketPath), fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { exit(0) }
if withSockaddr(&address, { connect(fd, $0, $1) }) != 0 {
    var error: Int32 = 0
    var length = socklen_t(MemoryLayout.size(ofValue: error))
    guard errno == EINPROGRESS, waitForFD(fd, POLLOUT, until: .now() + .milliseconds(50)),
          getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0, error == 0 else { exit(0) }
}
// A slow stdin must not timestamp an earlier tool result after a concurrent Stop.
let started = Int64(Date().timeIntervalSince1970 * 1000)
if let raw = payload(), let event = normalize(raw, started: started), var data = try? JSONEncoder().encode(event), data.count <= 16384 {
    data.append(10)
    writeAll(fd, data)
}
