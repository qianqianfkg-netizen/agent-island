import Foundation
import SQLite3
import Shared

struct AntigravityInfo: Equatable {
    let project: String?
    let title: String?

    static func folder(for host: String?) -> String {
        switch host?.lowercased() {
        case "com.google.antigravity-ide", "antigravity ide", "antigravity-ide": "antigravity-ide"
        default: "antigravity"
        }
    }

    // The index is optional and private to the host. Never infer a match from recency.
    static func lookup(_ session: Session, root: String) -> Self? {
        guard session.agent == .antigravity else { return nil }
        let id = String(session.id.dropFirst("antigravity:".count))
        guard !id.isEmpty, !id.contains("\0") else { return nil }
        // Canonicalize HOME only: SQLite NOFOLLOW also rejects parent links such as /tmp.
        guard let base = realpath(root, nil) else { return nil }
        defer { free(base) }
        let path = String(cString: base) + "/.gemini/" + folder(for: session.host) + "/conversation_summaries.db"
        // A read-only SQLite connection can still create WAL sidecars. Use an immutable
        // snapshot only for a checkpointed file; a live WAL must participate in reads.
        let fm = FileManager.default
        let live = fm.fileExists(atPath: path + "-wal")
        guard live == fm.fileExists(atPath: path + "-shm"), !fm.fileExists(atPath: path + "-journal") else { return nil }
        let uri = URL(fileURLWithPath: path).absoluteString + (live ? "" : "?immutable=1")
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW | SQLITE_OPEN_URI
        guard sqlite3_open_v2(uri, &db, flags, nil) == SQLITE_OK else { return nil }
        let sql = "SELECT workspace_uris, title FROM conversation_summaries WHERE conversation_id = ? LIMIT 1"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK,
              sqlite3_bind_text(statement, 1, id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else { return nil }
        func column(_ index: Int32) -> Data? {
            guard let text = sqlite3_column_text(statement, index) else { return nil }
            let size = Int(sqlite3_column_bytes(statement, index))
            return size <= 16384 ? Data(bytes: text, count: size) : nil
        }
        let uris = column(0).flatMap { try? JSONDecoder().decode([String].self, from: $0) }
        let project = uris?.lazy.compactMap { value -> String? in
            guard let url = URL(string: value), url.isFileURL, !url.lastPathComponent.isEmpty, url.path != "/" else { return nil }
            return short(url.lastPathComponent)
        }.first
        let name = column(1).flatMap { String(data: $0, encoding: .utf8) }
        let title = short(name?.trimmingCharacters(in: .whitespacesAndNewlines))
        return Self(project: project, title: title)
    }
}
