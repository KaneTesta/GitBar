import Foundation

public enum AgentProvider: String, CaseIterable, Sendable {
    case codex, claude

    public var name: String { self == .codex ? "Codex" : "Claude" }
}

public struct AgentSession: Identifiable, Sendable {
    public let id: String
    public let provider: AgentProvider
    public let name: String
    public let codexChatURL: URL?
    let directory: URL

    init?(id: String, provider: AgentProvider, name: String?, cwd: String) {
        guard !id.isEmpty, cwd.hasPrefix("/"), !cwd.utf8.contains(0) else { return nil }
        self.id = "\(provider.rawValue):\(id)"
        self.provider = provider
        self.codexChatURL = if provider == .codex, UUID(uuidString: id) != nil {
            URL(string: "codex://threads/\(id)")
        } else {
            nil
        }
        let title = name?.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces)
        self.name = title.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled \(provider.name) chat"
        self.directory = URL(filePath: cwd, directoryHint: .isDirectory)
    }

    static func claudeSessions(_ data: Data) throws -> [Self] {
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return rows.compactMap { row in
            guard let row = row as? [String: Any], let cwd = row["cwd"] as? String,
                  let id = (row["sessionId"] as? String) ?? (row["id"] as? String) else { return nil }
            let status = row["status"] as? String
            let state = row["state"] as? String
            guard status != "waiting", state == nil || state == "working",
                  status == "busy" || (status == nil && state == "working") else { return nil }
            return Self(id: id, provider: .claude, name: row["name"] as? String, cwd: cwd)
        }
    }
}

public struct AgentSessionList: Sendable {
    public let sessions: [AgentSession]
    public let unavailable: [AgentProvider]

    public var activeCounts: [AgentProvider: Int] {
        sessions.reduce(into: [:]) { counts, session in
            counts[session.provider, default: 0] += 1
        }
    }

    public static func load(for directory: URL) async throws -> Self {
        let repository = try Repository.open(directory)
        async let codex = try? CodexSessions.load()
        async let claude = try? ClaudeSessions.load()
        return try await combine(for: repository, codex: codex, claude: claude)
    }

    static func combine(for repository: Repository, codex: [AgentSession]?, claude: [AgentSession]?) throws -> Self {
        let commonDirectory = try repository.gitCommonDirectory()
        var matches: [URL: Bool] = [:]
        var seen: Set<String> = []
        let sessions = ((codex ?? []) + (claude ?? [])).filter { session in
            let directory = session.directory.resolvingSymlinksInPath()
            let belongs = matches[directory] ?? ((try? Repository.open(directory).gitCommonDirectory()) == commonDirectory)
            matches[directory] = belongs
            return belongs && seen.insert(session.id).inserted
        }
        return Self(sessions: sessions.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }, unavailable: [.codex, .claude].filter { $0 == .codex ? codex == nil : claude == nil })
    }
}
