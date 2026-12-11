import Darwin
import Foundation
import SQLite3

enum CodexSessions {
    static func load(home: URL = codexHome, scope: AgentRepositoryScope,
                     readRollout: (URL) throws -> Data = readTail) throws -> [AgentSession] {
        let locks = home.appending(path: "thread-writer-locks")
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(home.appending(path: "state_5.sqlite").path, &database,
                              SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadUnknown)
        }

        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        // Older databases do not expose a display name. Avoid using the initial prompt as a title.
        let query = "SELECT cwd, rollout_path, %TITLE% FROM threads WHERE id = ? AND archived = 0 AND source NOT LIKE '%subagent%'"
        if sqlite3_prepare_v2(database, query.replacingOccurrences(of: "%TITLE%", with: "COALESCE(name, '')"),
                              -1, &statement, nil) != SQLITE_OK {
            sqlite3_finalize(statement)
            guard sqlite3_prepare_v2(database, query.replacingOccurrences(of: "%TITLE%", with: "''"),
                                     -1, &statement, nil) == SQLITE_OK else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }

        let files = try FileManager.default.contentsOfDirectory(at: locks, includingPropertiesForKeys: nil)
        var matches: [URL: Bool] = [:]
        return try files.compactMap { file in
            try Task.checkCancellation()
            let id = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "lock", UUID(uuidString: id) != nil, writerIsPresent(file) else { return nil }
            return id.withCString { identifier in
                defer {
                    sqlite3_reset(statement)
                    sqlite3_clear_bindings(statement)
                }
                guard sqlite3_bind_text(statement, 1, identifier, -1, nil) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_ROW,
                      let cwd = sqlite3_column_text(statement, 0),
                      let path = sqlite3_column_text(statement, 1),
                      let name = sqlite3_column_text(statement, 2)
                else { return nil }
                let (directory, rollout, title) = (String(cString: cwd), String(cString: path), String(cString: name))
                guard rollout.hasPrefix("/"),
                      let session = AgentSession(id: id, provider: .codex, name: title, cwd: directory),
                      scope.contains(session.directory, cache: &matches),
                      let tail = try? readRollout(URL(filePath: rollout)), hasRunningTurn(in: tail) else { return nil }
                return session
            }
        }
    }

    private static var codexHome: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let path = ProcessInfo.processInfo.environment["CODEX_HOME"], path.hasPrefix("/") {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        return home.appending(path: ".codex")
    }

    private static func writerIsPresent(_ file: URL) -> Bool {
        // Codex can leave a lock file behind after exit. Only the held lock counts.
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        return flock(descriptor, LOCK_EX | LOCK_NB) == -1 && errno == EWOULDBLOCK
    }

    private static func readTail(_ file: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        let limit: UInt64 = 4 * 1024 * 1024
        if size > limit { try handle.seek(toOffset: size - limit) } else { try handle.seek(toOffset: 0) }
        return try handle.read(upToCount: Int(limit)) ?? Data()
    }

    static func hasRunningTurn(in data: Data) -> Bool {
        let markers = ["task_started", "task_complete", "turn_aborted"].map { Data($0.utf8) }
        for line in data.split(separator: 0x0A).reversed() {
            guard markers.contains(where: { line.range(of: $0) != nil }),
                  let event = try? JSONDecoder().decode(TurnEvent.self, from: line),
                  event.type == "event_msg" else { continue }
            switch event.payload.type {
            case "task_started": return true
            case "task_complete", "turn_aborted": return false
            default: continue
            }
        }
        return false
    }

    private struct TurnEvent: Decodable {
        struct Payload: Decodable { let type: String }
        let type: String
        let payload: Payload
    }
}
