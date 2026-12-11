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

    public static func load(for directory: URL) async throws -> Self {
        let scope = try AgentRepositoryScope(Repository.open(directory))
        try Task.checkCancellation()
        async let codex = try? CodexSessions.load(scope: scope)
        async let claude = try? ClaudeSessions.load()
        var matches: [URL: Bool] = [:]
        let localClaude = await claude?.filter { scope.contains($0.directory, cache: &matches) }
        return await combine(codex: codex, claude: localClaude)
    }

    static func combine(codex: [AgentSession]?, claude: [AgentSession]?) -> Self {
        var seen: Set<String> = []
        let sessions = ((codex ?? []) + (claude ?? [])).filter { seen.insert($0.id).inserted }
        return Self(sessions: sessions.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }, unavailable: [.codex, .claude].filter { $0 == .codex ? codex == nil : claude == nil })
    }
}

struct AgentRepositoryScope: Sendable {
    private let commonDirectory: String
    private let roots: [String]

    init(_ repository: Repository) throws {
        commonDirectory = try repository.gitCommonDirectory()
        roots = try repository.worktreeEntries().map { $0.path.resolvingSymlinksInPath().path }
    }

    func contains(_ directory: URL, cache: inout [URL: Bool]) -> Bool {
        let directory = directory.resolvingSymlinksInPath()
        if let match = cache[directory] { return match }
        let path = directory.path
        // The common directory check excludes nested repositories and submodules.
        let belongs = roots.contains { path == $0 || path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
            && (try? Repository.open(directory).gitCommonDirectory()) == commonDirectory
        cache[directory] = belongs
        return belongs
    }
}
