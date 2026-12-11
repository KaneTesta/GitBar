import Foundation

public struct Worktree: Identifiable, Sendable {
    public let path: URL
    public let head: String
    public let branch: String?
    public let isCurrent: Bool
    public let isLocked: Bool
    public let files: [WorkingTreeFile]?
    public let upstream: UpstreamStatus?
    public let error: String?
    public let removalBlocker: String?
    public var id: URL { path }
    public var name: String {
        branch ?? (head.isEmpty ? "Detached HEAD" : "Detached HEAD · \(head.prefix(8))")
    }

    struct Entry {
        let path: URL
        let head: String
        let branch: String?
        let isPrimary: Bool
        let isLocked: Bool
        let isPrunable: Bool

        static func parse(_ output: String) -> [Self] {
            output.components(separatedBy: "\0\0").enumerated().compactMap { index, record in
                let lines = record.split(separator: "\0")
                guard let first = lines.first, first.hasPrefix("worktree "),
                      !lines.contains("bare") else { return nil }
                return Self(
                    path: URL(filePath: String(first.dropFirst("worktree ".count)), directoryHint: .isDirectory),
                    head: lines.first { $0.hasPrefix("HEAD ") }.map { String($0.dropFirst("HEAD ".count)) } ?? "",
                    branch: lines.first { $0.hasPrefix("branch refs/heads/") }
                        .map { String($0.dropFirst("branch refs/heads/".count)) },
                    isPrimary: index == 0,
                    isLocked: lines.contains { $0 == "locked" || $0.hasPrefix("locked ") },
                    isPrunable: lines.contains { $0 == "prunable" || $0.hasPrefix("prunable ") }
                )
            }
        }
    }
}

public struct WorktreeCleanupResult: Sendable {
    public let removedCount: Int
    public let failures: [String]
}
