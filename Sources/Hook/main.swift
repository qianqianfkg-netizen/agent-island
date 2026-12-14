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
          let id = text(raw["conversationId"], raw["conversation_id"], raw["session_id"], raw["sessionId"], raw["thread_id"]), id.utf8.count <= 480 else { return nil }
    let fallback = raw["conversationId"] != nil ? "antigravity" : raw["conversation_id"] != nil ? "cursor" : "claude"
    guard let agent = Agent(rawValue: text(option("--agent"), raw["agent"]) ?? fallback),
          !(agent == .claude && raw["cursor_version"] != nil) else { return nil }
    let call = raw["toolCall"] as? [String: Any]
    func object(_ value: Any?) -> [String: Any]? {
        if let object = value as? [String: Any] { return object }
        guard let string = value as? String, let data = string.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
    let args = object(call?["args"]) ?? object(raw["tool_input"]) ?? object(raw["toolInput"]) ?? object(raw["toolArgs"])
    let tool = text(call?["name"], raw["tool_name"], raw["toolName"], raw["tool"])
    let toolError = object(raw["tool_result"])?["error"]
    // Antigravity's Stop payload always carries `error`; an empty string means success.
    func nonemptyError(_ value: Any?) -> Bool {
        if let text = value as? String { return !text.isEmpty }
        return value != nil && !(value is NSNull)
    }
    let hasError = nonemptyError(raw["error"]) || nonemptyError(toolError)
    let nameLower = name.lowercased()
    let kind: Event.Kind
    switch nameLower {
    case "sessionstart": kind = .session_start
    case "sessionend": kind = .session_end
    case "userpromptsubmit", "usersubmittedprompt", "beforesubmitprompt", "beforeagent", "preinvocation", "postinvocation": kind = .working
    case "pretooluse", "beforetool": kind = tool == "AskUserQuestion" ? .pending : .tool_start
    case "posttooluse", "aftertool", "posttoolusefailure": kind = .tool_end
    case "permissionrequest": kind = .pending
    case "notification":
        guard let type = text(raw["notification_type"], raw["notificationType"]), ["permission_prompt", "ToolPermission", "elicitation_dialog"].contains(type) else { return nil }
        kind = .pending
    case "stopfailure", "erroroccurred": kind = .error
    case "stop", "afteragent", "agentstop":
        if hasError || raw["terminationReason"] as? String == "ERROR" ||
           (raw["status"] as? String)?.lowercased() == "error" { kind = .error }
        else if raw["terminationReason"] as? String == "USER_CANCELED" { kind = .session_end }
        else { kind = raw["fullyIdle"] as? Bool == false ? .working : .done }
    default:
        guard let mapped = Event.Kind(rawValue: name) else { return nil }
        kind = mapped
    }
    var e = Event(agent: agent, id: id, event: kind)
    e.ts = started
    e.session_id = e.key
    let workspace = (raw["workspacePaths"] as? [String])?.first { !$0.isEmpty }
    e.workspace = text(agent == .antigravity ? workspace : nil, raw["cwd"], workspace, (raw["workspace_roots"] as? [String])?.first, raw["workspace"]) ?? ""
    e.tool = short(tool)
    e.call_id = text(call?["id"], raw["tool_use_id"], raw["call_id"])
    e.title = short(text(agent == .antigravity ? raw["conversationTitle"] : nil, raw["title"], raw["_title"]))
    let path = text(args?["Path"], args?["file_path"], args?["path"])
    let command = text(args?["CommandLine"], args?["command"])?.split(whereSeparator: \.isWhitespace).first.map(String.init)
    // Only known executable names: even the first token may be a secret assignment.
    let safe = ["git", "make", "swift", "xcodebuild", "npm", "pnpm", "cargo", "go", "pytest", "node", "python3"]
    let executable = command.flatMap { safe.contains($0) ? $0 : nil }
    if kind == .error { e.summary = "执行出错，请在原应用查看" }
    else if kind == .tool_end && (hasError || nameLower == "posttoolusefailure") { e.summary = "工具执行失败" }
    else { e.summary = short(text(path.map { ($0 as NSString).lastPathComponent }, executable, args?["ToolName"])) }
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
