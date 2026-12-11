import Darwin
import Foundation
import SQLite3
import Testing
@testable import GitBarCore

@Test func claudeSessionsIncludeOnlyWorkingChatsAndIgnoreMalformedRows() throws {
    let rows = try AgentSession.claudeSessions(Data("""
      [
        {"sessionId":"c1","cwd":"/repo","name":"Ship feature","status":"busy"},
        {"sessionId":"c2","cwd":"/repo","status":"idle"},
        {"sessionId":"c3","cwd":"/repo","state":"working","status":"waiting"},
        {"id":"job","cwd":"/repo","state":"working"},
        {"id":"stopped","cwd":"/repo","state":"stopped","status":"busy"},
        {"cwd":"/repo","status":"busy"},
        {"id":"bad","cwd":42,"status":"busy"},
        25
      ]
      """.utf8))
    #expect(rows.map(\.name) == ["Ship feature", "Untitled Claude chat"])
    #expect(rows.map(\.id) == ["claude:c1", "claude:job"])
    #expect(throws: (any Error).self) { try AgentSession.claudeSessions(Data("{}".utf8)) }
}

@Test func codexReadsTurnLifecycleEventsInsteadOfRecentActivity() {
    let began = #"{"type":"event_msg","payload":{"type":"task_started","turn_id":"one"}}"#
    let completed = #"{"type":"event_msg","payload":{"type":"task_complete","turn_id":"one"}}"#
    let aborted = #"{"type":"event_msg","payload":{"type":"turn_aborted","turn_id":"one"}}"#
    let unrelated = #"{"type":"response_item","payload":{"type":"task_started"}}"#
    func running(_ lines: [String]) -> Bool {
        CodexSessions.hasRunningTurn(in: Data(lines.joined(separator: "\n").utf8))
    }
    #expect(running([began, "partial{", unrelated]))
    #expect(!running([began, completed, unrelated]))
    #expect(!running([began, aborted]))
    #expect(running([began, completed, began]))
    #expect(!running([unrelated]))
}

@Test func agentSessionsFollowLinkedWorktreesAndKeepAvailableProvider() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let primary = root.appending(path: "repo")
    let linked = root.appending(path: "linked")
    let unrelated = primary.appending(path: "nested-repo")
    try runGit(at: root, ["init", "-b", "main", primary.path])
    try runGit(at: primary, ["-c", "user.name=Test", "-c", "user.email=test@example.com",
                              "commit", "--allow-empty", "-m", "Base"])
    try runGit(at: primary, ["worktree", "add", "-b", "topic", linked.path])
    try runGit(at: primary, ["init", unrelated.path])

    let subdirectory = linked.appending(path: "src")
    try FileManager.default.createDirectory(at: subdirectory, withIntermediateDirectories: true)

    let active = try #require(AgentSession(id: "1", provider: .codex, name: "Active", cwd: subdirectory.path))
    let nested = try #require(AgentSession(id: "2", provider: .codex, name: "Nested", cwd: unrelated.path))
    let scope = try AgentRepositoryScope(Repository.open(primary))
    var matches: [URL: Bool] = [:]
    let local = [active, nested, active].filter { scope.contains($0.directory, cache: &matches) }
    let sessions = AgentSessionList.combine(codex: local, claude: nil)
    #expect(sessions.sessions.map(\.id) == [active.id])
    #expect(sessions.unavailable == [.claude])

    let linkedScope = try AgentRepositoryScope(Repository.open(linked))
    matches.removeAll()
    #expect(linkedScope.contains(primary, cache: &matches))
    #expect(!linkedScope.contains(unrelated, cache: &matches))
    #expect(AgentSessionList.combine(codex: [], claude: []).unavailable.isEmpty)
}

@Test func codexRequiresAnActualWriterAndUnfinishedTurn() throws {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let locks = home.appending(path: "thread-writer-locks")
    try FileManager.default.createDirectory(at: locks, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }

    let repository = home.appending(path: "repo")
    let unrelated = home.appending(path: "repo-other")
    try runGit(at: home, ["init", repository.path])
    try runGit(at: home, ["init", unrelated.path])
    let scope = try AgentRepositoryScope(Repository.open(repository))

    let id = UUID().uuidString.lowercased()
    let rollout = home.appending(path: "rollout.jsonl")
    let lock = locks.appending(path: "\(id).lock")
    try Data().write(to: lock)

    let database = home.appending(path: "state_5.sqlite")
    var connection: OpaquePointer?
    guard sqlite3_open(database.path, &connection) == SQLITE_OK else {
        sqlite3_close(connection)
        Issue.record("Could not create Codex test database")
        return
    }
    defer { sqlite3_close(connection) }
    let sql = """
        CREATE TABLE threads (id TEXT PRIMARY KEY, cwd TEXT, rollout_path TEXT, name TEXT,
                              title TEXT, archived INTEGER, source TEXT);
        INSERT INTO threads VALUES ('\(id)', '\(repository.path)', '\(rollout.path)', 'Feature work', 'First prompt', 0, 'vscode');
        """
    try #require(sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK)

    let start = #"{"type":"event_msg","payload":{"type":"task_started","turn_id":"one"}}"#
    let stop = #"{"type":"event_msg","payload":{"type":"task_complete","turn_id":"one"}}"#
    try start.write(to: rollout, atomically: true, encoding: .utf8)
    #expect(try CodexSessions.load(home: home, scope: scope).isEmpty)

    let descriptor = open(lock.path, O_RDWR)
    try #require(descriptor >= 0)
    defer { close(descriptor) }
    try #require(flock(descriptor, LOCK_EX | LOCK_NB) == 0)
    #expect(try CodexSessions.load(home: home, scope: scope).map(\.name) == ["Feature work"])

    let unrelatedID = UUID().uuidString.lowercased()
    let unrelatedRollout = home.appending(path: "unrelated.jsonl")
    let unrelatedLock = locks.appending(path: "\(unrelatedID).lock")
    try Data().write(to: unrelatedLock)
    let otherDescriptor = open(unrelatedLock.path, O_RDWR)
    try #require(otherDescriptor >= 0)
    defer { close(otherDescriptor) }
    try #require(flock(otherDescriptor, LOCK_EX | LOCK_NB) == 0)
    let insert = """
        INSERT INTO threads VALUES ('\(unrelatedID)', '\(unrelated.path)', '\(unrelatedRollout.path)',
                                   'Unrelated work', '', 0, 'vscode');
        """
    try #require(sqlite3_exec(connection, insert, nil, nil, nil) == SQLITE_OK)

    var reads: [URL] = []
    let sessions = try CodexSessions.load(home: home, scope: scope) { url in
        reads.append(url)
        return Data(start.utf8)
    }
    #expect(sessions.map(\.name) == ["Feature work"])
    #expect(reads == [rollout])

    try (start + "\n" + stop).write(to: rollout, atomically: true, encoding: .utf8)
    #expect(try CodexSessions.load(home: home, scope: scope).isEmpty)
}

private func runGit(at directory: URL, _ arguments: [String]) throws {
    let command = Process()
    command.executableURL = URL(filePath: "/usr/bin/git")
    command.currentDirectoryURL = directory
    command.arguments = arguments
    command.standardOutput = FileHandle.nullDevice
    try command.run()
    command.waitUntilExit()
    try #require(command.terminationStatus == 0)
}

@Test func onlyValidCodexThreadIDsHaveDesktopLinks() throws {
    let thread = "019fc100-eebe-7ec0-83a9-9d3b4acedd13"
    let codex = try #require(AgentSession(id: thread, provider: .codex, name: "Codex chat", cwd: "/repo"))
    let claude = try #require(AgentSession(id: thread, provider: .claude, name: "Claude chat", cwd: "/repo"))
    let invalid = try #require(AgentSession(id: "new?prompt=test", provider: .codex, name: "Invalid", cwd: "/repo"))

    #expect(codex.codexChatURL?.absoluteString == "codex://threads/\(thread)")
    #expect(claude.codexChatURL == nil)
    #expect(invalid.codexChatURL == nil)
}
