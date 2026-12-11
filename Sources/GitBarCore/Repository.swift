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

public struct UpstreamStatus: Sendable {
    public let name: String
    public let ahead: Int
    public let behind: Int
}

public struct RepositorySnapshot: Sendable {
    public let currentBranch: String?
    public let upstream: UpstreamStatus?
    public let fetchRemote: String?
    public let hasOrigin: Bool
    public let hasUpstream: Bool
    public let remoteUpstream: String?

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
        let current = try currentBranchName()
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
        let remotes = try remoteNames()
        let tracking = try current.flatMap { try upstream(for: $0) }
        let graph = CommitGraph(commits: commits, branches: branches, currentBranch: current)
        return RepositorySnapshot(
            currentBranch: current,
            upstream: try tracking.flatMap { try compare(to: $0) },
            fetchRemote: fetchRemote(tracking: tracking, remotes: remotes),
            hasOrigin: remotes.contains("origin"), hasUpstream: tracking != nil,
            remoteUpstream: tracking.flatMap { remotes.contains($0.remote) ? $0.shortName : nil },
            workingTree: try workingTreeChanges(),
            branches: branches, rows: graph.rows, laneCount: graph.width
        )
    }

    public func worktrees() throws -> [Worktree] {
        let entries = try worktreeEntries()
        let commonDirectory = try gitCommonDirectory()
        let currentPath = root.resolvingSymlinksInPath().path
        return entries.map { entry in
            let isCurrent = entry.path.resolvingSymlinksInPath().path == currentPath
            do {
                guard !entry.isPrunable else {
                    throw GitFailure(message: "This worktree directory is missing or unavailable.")
                }
                let checkout = try openWorktree(entry.path, commonDirectory: commonDirectory)
                let tracking = try entry.branch.flatMap { try checkout.upstream(for: $0) }
                let files = try checkout.workingTreeChanges()
                let blocker: String?
                do {
                    blocker = try cleanupBlocker(for: entry, among: entries, isCurrent: isCurrent,
                                                 files: files, checkout: checkout)
                } catch {
                    blocker = "Couldn’t verify that this worktree is safe to remove."
                }
                return Worktree(
                    path: entry.path, head: entry.head, branch: entry.branch, isCurrent: isCurrent,
                    isLocked: entry.isLocked, files: files,
                    upstream: tracking.flatMap { try? checkout.compare(to: $0) },
                    error: nil, removalBlocker: blocker
                )
            } catch {
                return Worktree(
                    path: entry.path, head: entry.head, branch: entry.branch, isCurrent: isCurrent,
                    isLocked: entry.isLocked, files: nil, upstream: nil, error: error.localizedDescription,
                    removalBlocker: "This checkout is unavailable."
                )
            }
        }
    }

    public func removeWorktrees(_ selected: [Worktree]) throws -> WorktreeCleanupResult {
        let entries = try worktreeEntries()
        let commonDirectory = try gitCommonDirectory()
        let currentPath = root.resolvingSymlinksInPath().path
        var removedCount = 0
        var failures: [String] = []
        var attempted: Set<URL> = []
        for worktree in selected where attempted.insert(worktree.id).inserted {
            do {
                guard let entry = entries.first(where: { $0.path == worktree.path }), !entry.isPrunable else {
                    throw GitFailure(message: "The checkout is no longer available.")
                }
                let checkout = try openWorktree(entry.path, commonDirectory: commonDirectory)
                let path = entry.path.resolvingSymlinksInPath().path
                let head = try Git.run(at: checkout.root, ["rev-parse", "--verify", "HEAD"]).removeTrailingNewline
                guard head == worktree.head, try checkout.currentBranchName() == worktree.branch else {
                    throw GitFailure(message: "The checked-out revision changed. Review it before removing.")
                }
                if let reason = try cleanupBlocker(for: entry, among: entries, isCurrent: path == currentPath,
                                                   files: checkout.workingTreeChanges(), checkout: checkout) {
                    throw GitFailure(message: reason)
                }
                _ = try Git.run(at: root, ["worktree", "remove", "--", entry.path.path])
                removedCount += 1
            } catch {
                failures.append("\(worktree.name) — \(error.localizedDescription)")
            }
        }
        return WorktreeCleanupResult(removedCount: removedCount, failures: failures)
    }

    private func worktreeEntries() throws -> [Worktree.Entry] {
        Worktree.Entry.parse(try Git.run(at: root, ["worktree", "list", "--porcelain", "-z"]))
    }

    private func cleanupBlocker(for entry: Worktree.Entry, among entries: [Worktree.Entry], isCurrent: Bool,
                                files: [WorkingTreeFile], checkout: Repository) throws -> String? {
        if entry.isPrimary { return "The primary checkout stays in place." }
        if isCurrent { return "This is the current checkout." }
        if entry.isLocked { return "This worktree is locked." }
        if !files.isEmpty { return "This worktree has local changes." }
        let path = entry.path.resolvingSymlinksInPath().path
        if entries.contains(where: { $0.path.resolvingSymlinksInPath().path.hasPrefix(path + "/") }) {
            return "Another worktree is inside this directory."
        }
        let metadata = try Git.run(at: checkout.root, ["rev-parse", "--absolute-git-dir"]).removeTrailingNewline
        let operationMarkers = ["rebase-merge", "rebase-apply", "MERGE_HEAD", "CHERRY_PICK_HEAD",
                                "REVERT_HEAD", "BISECT_START", "sequencer"]
        if operationMarkers.contains(where: { FileManager.default.fileExists(atPath: metadata + "/" + $0) }) {
            return "A Git operation is in progress."
        }
        // Git's normal worktree removal can delete ignored files such as local environment files.
        let ignored = try Git.runData(at: checkout.root,
                                      ["ls-files", "--others", "--ignored", "--exclude-standard", "--directory", "-z"])
        if !ignored.isEmpty { return "This worktree contains ignored files." }
        if entry.branch == nil {
            let refs = try Git.run(at: checkout.root,
                                   ["for-each-ref", "--count=1", "--format=%(refname)", "--contains=HEAD",
                                    "refs/heads", "refs/remotes", "refs/tags"])
            if refs.isEmpty { return "Create a branch or tag to keep this detached commit first." }
        }
        return nil
    }

    public func worktreeDiff(for file: WorkingTreeFile, in worktree: Worktree) throws -> [FileDiff] {
        let checkout = try openWorktree(worktree.path, commonDirectory: gitCommonDirectory())
        return try checkout.diff(for: file)
    }

    private func gitCommonDirectory() throws -> String {
        let path = try Git.run(at: root, ["rev-parse", "--path-format=absolute", "--git-common-dir"])
        return URL(filePath: path.removeTrailingNewline, directoryHint: .isDirectory).resolvingSymlinksInPath().path
    }

    private func openWorktree(_ path: URL, commonDirectory: String) throws -> Repository {
        let checkout = try Repository.open(path)
        guard checkout.root.resolvingSymlinksInPath().path == path.resolvingSymlinksInPath().path,
              try checkout.gitCommonDirectory() == commonDirectory else {
            throw GitFailure(message: "This checkout no longer belongs to the selected repository.")
        }
        return checkout
    }

    private struct TrackingBranch {
        let ref: String
        let shortName: String
        let remote: String
        let destination: String
    }

    private func remoteNames() throws -> [String] {
        try Git.run(at: root, ["remote"]).split(separator: "\n").map(String.init)
    }

    private func upstream(for branch: String) throws -> TrackingBranch? {
        let output = try Git.run(at: root, ["for-each-ref", "--format=%(upstream)%00%(upstream:short)%00%(upstream:remotename)%00%(upstream:remoteref)", "refs/heads/\(branch)"])
        let fields = output.removeTrailingNewline.split(separator: "\0", omittingEmptySubsequences: false)
        guard fields.count == 4, !fields[0].isEmpty else { return nil }
        return TrackingBranch(ref: String(fields[0]), shortName: String(fields[1]),
                              remote: String(fields[2]), destination: String(fields[3]))
    }

    private func compare(to tracking: TrackingBranch) throws -> UpstreamStatus? {
        let upstreamID = try Git.run(at: root, ["rev-parse", "--verify", "--quiet", tracking.ref], accepting: [0, 1])
        guard !upstreamID.isEmpty else { return nil }
        let counts = try Git.run(at: root, ["rev-list", "--left-right", "--count",
                                           "HEAD...\(upstreamID.removeTrailingNewline)", "--"])
            .split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        guard counts.count == 2 else { return nil }
        return UpstreamStatus(name: tracking.shortName, ahead: counts[0], behind: counts[1])
    }

    private func fetchRemote(tracking: TrackingBranch?, remotes: [String]) -> String? {
        if let tracking, remotes.contains(tracking.remote) { return tracking.remote }
        return remotes.contains("origin") ? "origin" : remotes.first
    }

    private func currentBranchName() throws -> String? {
        let ref = try Git.run(at: root, ["symbolic-ref", "--quiet", "HEAD"], accepting: [0, 1])
        return ref.isEmpty ? nil : String(ref.removeTrailingNewline.dropFirst("refs/heads/".count))
    }

    public func fetch() throws {
        let tracking = try currentBranchName().flatMap { try upstream(for: $0) }
        guard let remote = try fetchRemote(tracking: tracking, remotes: remoteNames()) else {
            throw GitFailure(message: "This repository has no remote to fetch from.")
        }
        _ = try Git.run(at: root, ["fetch", "--no-prune", "--no-recurse-submodules", "--", remote], network: true)
    }

    public func push(branch: String, publish: Bool = false) throws {
        guard try currentBranchName() == branch else {
            throw GitFailure(message: "The current branch changed. Refresh before pushing.")
        }
        let local = "refs/heads/\(branch)"
        let tracking = try upstream(for: branch)
        let remotes = try remoteNames()
        let command = ["push", "--no-follow-tags", "--recurse-submodules=no"]
        if publish {
            guard tracking == nil, remotes.contains("origin") else {
                throw GitFailure(message: "Publish is available for branches without an upstream when origin is configured.")
            }
            _ = try Git.run(at: root, command + ["--set-upstream", "--", "origin", "\(local):\(local)"], network: true)
        } else {
            guard let tracking, remotes.contains(tracking.remote), tracking.destination.hasPrefix("refs/heads/") else {
                throw GitFailure(message: "This branch has no configured remote branch to push to.")
            }
            _ = try Git.run(at: root, command + ["--", tracking.remote, "\(local):\(tracking.destination)"], network: true)
        }
    }

    public func pull(branch: String) throws {
        guard try currentBranchName() == branch else {
            throw GitFailure(message: "The current branch changed. Refresh before pulling.")
        }
        guard let tracking = try upstream(for: branch), try remoteNames().contains(tracking.remote),
              tracking.destination.hasPrefix("refs/heads/") else {
            throw GitFailure(message: "This branch has no configured remote branch to pull from.")
        }
        do {
            _ = try Git.run(at: root, ["pull", "--ff-only", "--no-rebase", "--no-autostash",
                                        "--no-recurse-submodules", "--", tracking.remote, tracking.destination],
                            network: true)
        } catch let error as GitFailure {
            if let comparison = try? compare(to: tracking), comparison.ahead > 0 && comparison.behind > 0 {
                throw GitFailure(message: "Your branch and its upstream have both changed. Resolve the divergence before pulling.")
            }
            throw error
        }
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

    public func createBranch(_ name: String, at id: String) throws {
        try Self.validateCommitID(id)
        guard !name.isEmpty, !name.hasPrefix("-"), !name.utf8.contains(0),
              try Git.run(at: root, ["check-ref-format", "--branch", name]).removeTrailingNewline == name else {
            throw GitFailure(message: "Enter a valid Git branch name.")
        }
        _ = try Git.run(at: root, ["switch", "--no-track", "--create", name, "--", id])
    }

    public func checkoutCommit(_ id: String) throws {
        try Self.validateCommitID(id)
        _ = try Git.run(at: root, ["switch", "--detach", "--", id])
    }

    public func pullRequests(for branch: String?, showMerged: Bool = false) throws -> PullRequestList {
        let names = try remoteNames()
        let ordered = names.filter { $0 == "origin" } + names.filter { $0 != "origin" }
        for remote in ordered {
            if let repository = try githubRepository(on: remote) {
                return try PullRequestList.load(repository: repository, branch: branch, showMerged: showMerged)
            }
        }
        throw GitFailure(message: "This repository has no GitHub remote.")
    }

    private func githubRepository(on remote: String) throws -> GitHubRepository? {
        let url = try Git.run(at: root, ["remote", "get-url", "--", remote]).removeTrailingNewline
        return GitHubRepository(remoteURL: url)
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
            if let repository = try githubRepository(on: remote) {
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
    static func run(at root: URL, _ arguments: [String], accepting: [Int32] = [0], network: Bool = false) throws -> String {
        try String(decoding: runData(at: root, arguments, accepting: accepting, network: network), as: UTF8.self)
    }

    static func runData(
        at root: URL, _ arguments: [String], accepting: [Int32] = [0], input: Data? = nil, network: Bool = false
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
        var gitOptions = ["--no-pager", "-C", root.path]
        if network {
            gitOptions += ["-c", "http.lowSpeedLimit=1", "-c", "http.lowSpeedTime=45"]
            if let gh = GitHubCLI.executable {
                let bin = URL(filePath: gh).deletingLastPathComponent().path
                environment["PATH"] = "\(bin):\(environment["PATH"] ?? "/usr/bin:/bin")"
                environment["GH_PROMPT_DISABLED"] = "1"
                environment.removeValue(forKey: "GH_DEBUG")
                gitOptions += ["-c", "credential.https://github.com.helper=!gh auth git-credential"]
            }
        }
        task.arguments = gitOptions + arguments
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
