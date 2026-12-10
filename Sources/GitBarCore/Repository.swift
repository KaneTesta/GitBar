import Foundation

public struct GitFailure: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }
}

public struct Branch: Identifiable, Sendable {
    public let name: String
    public let tip: String
    public var id: String { name }
}

public struct Commit: Identifiable, Sendable {
    public let id: String
    public let parents: [String]
    public let shortID: String
    public let subject: String
    public let relativeDate: String
}

public struct GitStash: Identifiable, Sendable {
    let objectID: String
    public let reference: String
    public let message: String
    public var id: String { reference }
}

public struct FileDiff: Sendable {
    public let title: String
    public let patch: String
}

public struct RepositorySnapshot: Sendable {
    public let currentBranch: String?
    public let workingTree: [WorkingTreeFile]
    public var changedFileCount: Int { workingTree.count }
    public let branches: [Branch]
    public let rows: [GraphRow]
    public let laneCount: Int
}

public struct Repository: Sendable {
    public let root: URL

    public static func open(_ folder: URL) throws -> Repository {
        let root = try Git.run(at: folder, ["rev-parse", "--show-toplevel"])
        return Repository(root: URL(filePath: root.removeTrailingNewline, directoryHint: .isDirectory))
    }

    public func snapshot() throws -> RepositorySnapshot {
        let currentRef = try Git.run(at: root, ["symbolic-ref", "--quiet", "HEAD"], accepting: [0, 1])
        let current = currentRef.isEmpty ? nil : String(currentRef.removeTrailingNewline.dropFirst("refs/heads/".count))
        let branchOutput = try Git.run(at: root, [
            "for-each-ref", "--sort=refname", "--format=%(refname:strip=2)%00%(objectname)", "refs/heads"
        ])
        let branches = branchOutput.split(separator: "\n").compactMap { line -> Branch? in
            let fields = line.split(separator: "\0", omittingEmptySubsequences: false)
            guard fields.count == 2 else { return nil }
            return Branch(name: String(fields[0]), tip: String(fields[1]))
        }
        let head = try Git.run(at: root, ["rev-parse", "--quiet", "--verify", "HEAD"], accepting: [0, 1])
        var arguments = [
            "log", "--topo-order", "--branches", "--max-count=180", "--no-show-signature",
            "--no-notes", "--no-decorate", "--format=%H%x00%P%x00%h%x00%s%x00%ar"
        ]
        if !head.isEmpty { arguments.append("HEAD") }
        arguments.append("--")
        let log = try Git.run(at: root, arguments)
        let commits = log.split(separator: "\n").compactMap { line -> Commit? in
            let fields = line.split(separator: "\0", omittingEmptySubsequences: false)
            guard fields.count == 5 else { return nil }
            return Commit(
                id: String(fields[0]), parents: fields[1].split(separator: " ").map(String.init),
                shortID: String(fields[2]), subject: String(fields[3]), relativeDate: String(fields[4])
            )
        }
        let graph = CommitGraph(commits: commits, branches: branches, currentBranch: current)
        return RepositorySnapshot(
            currentBranch: current, workingTree: try workingTreeChanges(),
            branches: branches, rows: graph.rows, laneCount: graph.width
        )
    }

    private func workingTreeChanges() throws -> [WorkingTreeFile] {
        WorkingTreeFile.parse(try Git.runData(at: root, [
            "status", "--porcelain=v2", "-z", "--untracked-files=all", "--renames"
        ]))
    }

    public func stage(_ file: WorkingTreeFile) throws {
        try stage([file])
    }

    public func stage(_ files: [WorkingTreeFile]) throws {
        let pathspecs = files.filter(\.canStage).reduce(into: Data()) { $0.append($1.stagingPathspecs) }
        guard !pathspecs.isEmpty else { return }
        _ = try Git.runData(at: root, [
            "--literal-pathspecs", "add", "-A", "--pathspec-from-file=-", "--pathspec-file-nul"
        ], input: pathspecs)
    }

    public func unstage(_ files: [WorkingTreeFile]) throws {
        let pathspecs = files.filter(\.isStaged).reduce(into: Data()) { $0.append($1.unstagingPathspecs) }
        guard !pathspecs.isEmpty else { return }
        let head = try Git.run(at: root, ["rev-parse", "--quiet", "--verify", "HEAD"], accepting: [0, 1])
        let command = head.isEmpty
            ? ["rm", "--cached", "--force", "--ignore-unmatch"]
            : ["restore", "--staged"]
        _ = try Git.runData(at: root, ["--literal-pathspecs"] + command + [
            "--pathspec-from-file=-", "--pathspec-file-nul"
        ], input: pathspecs)
    }

    public func stageAll() throws {
        _ = try Git.run(at: root, ["add", "-A"])
    }

    public func stashChanges() throws {
        let message = try Git.run(at: root, ["stash", "push", "--include-untracked"])
        if message.hasPrefix("No local changes to save") {
            throw GitFailure(message: "No changes to stash.")
        }
    }

    public func stashes() throws -> [GitStash] {
        let output = try Git.run(at: root, ["stash", "list", "-z", "--format=%H%x00%gd%x00%gs"])
        var fields = output.split(separator: "\0", omittingEmptySubsequences: false).makeIterator()
        var entries: [GitStash] = []
        while let object = fields.next(), let reference = fields.next(), let message = fields.next() {
            entries.append(GitStash(objectID: String(object), reference: String(reference), message: String(message)))
        }
        return entries
    }

    public func applyStash(_ stash: GitStash) throws {
        try Self.validateCommitID(stash.objectID)
        _ = try Git.run(at: root, ["stash", "apply", "--index", stash.objectID])
    }

    public func popStash(_ stash: GitStash) throws {
        guard try stashes().filter({ $0.objectID == stash.objectID }).count == 1 else {
            throw GitFailure(message: "The selected stash is missing or appears more than once. Check the refreshed stash list.")
        }
        try applyStash(stash)

        // Stash indices can shift while Git restores the changes. Look up the same object again before dropping it.
        do {
            let matches = try stashes().filter { $0.objectID == stash.objectID }
            guard matches.count == 1, let current = matches.first else {
                throw GitFailure(message: "The stash list changed during restore.")
            }
            _ = try Git.run(at: root, ["stash", "drop", current.reference])
        } catch {
            throw GitFailure(message: "Changes restored, but GitBar couldn’t remove the stash. \(error.localizedDescription)")
        }
    }

    public func commit(title: String, description: String) throws {
        let subject = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !subject.isEmpty, subject.rangeOfCharacter(from: .newlines) == nil else {
            throw GitFailure(message: "Enter a single-line commit title.")
        }
        guard !subject.utf8.contains(0), !description.utf8.contains(0) else {
            throw GitFailure(message: "The commit message contains an invalid character.")
        }
        let body = description.trimmingCharacters(in: .newlines)
        let message = body.isEmpty ? subject + "\n" : subject + "\n\n" + body + "\n"
        _ = try Git.runData(at: root, ["commit", "--file=-"], input: Data(message.utf8))
    }

    public func switchBranch(to name: String) throws {
        if name.isEmpty || name.hasPrefix("-") || name.utf8.contains(0) {
            throw GitFailure(message: "Choose a local Git branch.")
        }
        _ = try Git.run(at: root, ["show-ref", "--verify", "--", "refs/heads/\(name)"])
        _ = try Git.run(at: root, ["switch", "--no-guess", "--", name])
    }

    public func checkoutCommit(_ id: String) throws {
        try Self.validateCommitID(id)
        _ = try Git.run(at: root, ["switch", "--detach", "--", id])
    }

    public func githubCommit(_ id: String) throws -> GitHubCommit? {
        try Self.validateCommitID(id)
        let refs = try Git.run(at: root, [
            "for-each-ref", "--contains", id, "--format=%(refname)", "refs/remotes"
        ]).split(separator: "\n")
        guard !refs.isEmpty else { return nil }

        let remotes = try Git.run(at: root, ["remote"]).split(separator: "\n").map(String.init)
            .sorted { $0.utf8.count > $1.utf8.count }
        // A remote's name can contain slashes, so assign each tracked ref to its longest matching name.
        let matching = Set(refs.compactMap { ref in
            remotes.first { ref.hasPrefix("refs/remotes/\($0)/") }
        })
        let ordered = matching.sorted {
            if $0 == "origin" { return $1 != "origin" }
            if $1 == "origin" { return false }
            return $0 < $1
        }
        for remote in ordered {
            let url = try Git.run(at: root, ["remote", "get-url", "--", remote]).removeTrailingNewline
            if let repository = GitHubRepository(remoteURL: url) {
                return GitHubCommit(repository: repository, sha: id)
            }
        }
        return nil
    }

    public func diff(for file: CommitFile, in commit: String) throws -> [FileDiff] {
        try Self.validateCommitID(commit)
        let paths = [file.previousPath, file.path].compactMap { $0 }
        let patch = try Git.run(at: root, ["--literal-pathspecs", "show", "--format=", "--patch",
            "--root", "--diff-merges=first-parent", "--find-renames", "--no-notes", "--no-show-signature"] + Self.diffOptions + [commit, "--"] + paths)
        return [FileDiff(title: "Commit", patch: patch)]
    }

    public func diff(for file: WorkingTreeFile) throws -> [FileDiff] {
        let options = Self.diffOptions
        if file.isUntracked {
            let patch = try Git.run(at: root, ["diff", "--no-index"] + options + ["--", "/dev/null", file.path],
                                    accepting: [0, 1])
            return [FileDiff(title: "Untracked", patch: patch)]
        }

        let paths = [file.previousPath, file.path].compactMap { $0 }
        let command = ["--literal-pathspecs", "diff", "--find-renames"] + options
        var diffs: [FileDiff] = []
        if file.isStaged {
            let patch = try Git.run(at: root, command + ["--cached", "--"] + paths)
            diffs.append(FileDiff(title: "Staged", patch: patch))
        }
        if file.canStage || file.isConflicted {
            let patch = try Git.run(at: root, command + ["--"] + paths)
            diffs.append(FileDiff(title: file.isConflicted ? "Conflicts" : "Unstaged", patch: patch))
        }
        return diffs
    }

    private static let diffOptions = ["--no-color", "--no-ext-diff", "--no-textconv", "--no-relative"]

    public func commitDetails(_ id: String) throws -> CommitDetails {
        try Self.validateCommitID(id)
        let output = try Git.run(at: root, [
            "show", "--format=format:%s%x00%b%x00%an%x00%ae%x00%aI%x00%P%x00",
            "--name-status", "-z", "--root", "--diff-merges=first-parent", "--find-renames",
            "--no-relative", "--no-color", "--no-notes", "--no-show-signature", "--no-ext-diff",
            "--no-textconv", id, "--"
        ])
        return try CommitDetails(output: output)
    }

    private static func validateCommitID(_ id: String) throws {
        guard [40, 64].contains(id.utf8.count),
              id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw GitFailure(message: "Choose a commit from the graph.")
        }
    }
}

/// Uses the same repository preference as the original Terminal app.
public struct RepositoryPreference: Sendable {
    public let file: URL

    public init(file: URL = URL.homeDirectory.appending(path: "Library/Application Support/Branchline/last-repo.json")) {
        self.file = file
    }

    public func load() -> URL? { repositories().first }

    public func repositories() -> [URL] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        let decoder = JSONDecoder()
        let paths = (try? decoder.decode([String].self, from: data))
            ?? (try? decoder.decode(String.self, from: data)).map { [$0] } ?? []
        return paths.compactMap { path in
            guard path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
            return URL(filePath: path, directoryHint: .isDirectory)
        }
    }

    public func save(_ root: URL) throws {
        let paths = [root.path] + repositories().map(\.path).filter { $0 != root.path }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(paths).write(to: file, options: .atomic)
    }
}

private enum Git {
    static func run(at root: URL, _ arguments: [String], accepting: [Int32] = [0]) throws -> String {
        try String(decoding: runData(at: root, arguments, accepting: accepting), as: UTF8.self)
    }

    static func runData(
        at root: URL, _ arguments: [String], accepting: [Int32] = [0], input: Data? = nil
    ) throws -> Data {
        let task = Process()
        let output = Pipe()
        // A file keeps stderr separate without blocking Git if it writes to both streams.
        let errorURL = FileManager.default.temporaryDirectory.appending(path: "gitbar-git-\(UUID())")
        try Data().write(to: errorURL)
        defer { try? FileManager.default.removeItem(at: errorURL) }
        let errorFile = try FileHandle(forUpdating: errorURL)
        defer { try? errorFile.close() }

        task.executableURL = URL(filePath: "/usr/bin/git")
        task.arguments = ["--no-pager", "-C", root.path] + arguments
        let inputURL = input.map { _ in FileManager.default.temporaryDirectory.appending(path: "gitbar-input-\(UUID())") }
        var inputFile: FileHandle?
        defer {
            try? inputFile?.close()
            if let inputURL { try? FileManager.default.removeItem(at: inputURL) }
        }
        if let input, let inputURL {
            try input.write(to: inputURL)
            inputFile = try FileHandle(forReadingFrom: inputURL)
        }
        task.standardInput = inputFile ?? FileHandle.nullDevice
        task.standardOutput = output
        task.standardError = errorFile
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["LC_ALL"] = "C"
        task.environment = environment
        try task.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()

        guard accepting.contains(task.terminationStatus), task.terminationReason == .exit else {
            try errorFile.seek(toOffset: 0)
            let errorData = try errorFile.readToEnd() ?? Data()
            let message = String(decoding: errorData.isEmpty ? data : errorData, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw GitFailure(message: message.isEmpty ? "Git exited with status \(task.terminationStatus)." : message)
        }
        return data
    }
}

private extension String {
    var removeTrailingNewline: String { hasSuffix("\n") ? String(dropLast()) : self }
}
