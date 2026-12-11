import AppKit
import GitBarCore
import Observation

@Observable
@MainActor
final class BrowserModel {
    enum Sidebar {
        case commit(Commit)
        case workingTree
        case stashes
        case pullRequests
        case agents
        case worktrees
    }

    enum AgentActivity {
        case loading
        case loaded(AgentSessionList)
        case unavailable
    }

    private(set) var repository: URL?
    private(set) var repositories: [URL]
    private(set) var snapshot: RepositorySnapshot?
    private(set) var busy = false
    private(set) var checkingOut: String?
    private(set) var remoteActivity: String?
    private(set) var remoteNotice: String?
    private(set) var cloning: String?
    var showingGitHubPicker = false
    private(set) var sidebar: Sidebar?
    private(set) var agentActivity: AgentActivity = .loading
    private var popoverVisible = false

    var monitoredAgentRepository: URL? {
        guard popoverVisible, !showingGitHubPicker, case .agents = sidebar else { return nil }
        return repository
    }

    var selectedCommit: Commit? {
        if case let .commit(commit) = sidebar { return commit }
        return nil
    }
    private(set) var selectedDetails: CommitDetails?
    private(set) var selectedGitHubAvatar: URL?
    private(set) var detailsError: String?
    private(set) var workingTreeError: String?
    private(set) var workingTreeNotice: String?
    private(set) var stashes: [GitStash] = []
    var commitTitle = ""
    var commitDescription = ""
    var error: String?
    private let preference: RepositoryPreference
    private let gitHubAvatars = GitHubAvatarClient()
    private var detailsTask: Task<Void, Never>?

    init(preference: RepositoryPreference = RepositoryPreference()) {
        self.preference = preference
        let saved = preference.repositories()
        repositories = saved
        repository = saved.first
    }

    func refresh() {
        guard let repository, !busy, !showingGitHubPicker else { return }
        load(repository, save: false)
    }

    func selectRepository(_ folder: URL) {
        if folder == repository {
            showingGitHubPicker = false
            return
        }
        load(folder, save: true)
    }

    func chooseRepository() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose a folder in a Git repository."
        panel.prompt = "Open Repository"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = repository
        NSApp.activate()
        panel.begin { [weak self] result in
            guard result == .OK, let folder = panel.url else { return }
            self?.load(folder, save: true)
        }
    }

    func openGitHubPicker() {
        closeSidebar()
        error = nil
        showingGitHubPicker = true
    }

    func chooseCloneDestination(for source: GitHubRepository) {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose a folder for the \(source.name) checkout."
        panel.prompt = "Clone Here"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = repository?.deletingLastPathComponent()
        NSApp.activate()
        panel.begin { [weak self] result in
            guard result == .OK, let destination = panel.url else { return }
            self?.load(destination, save: true, cloning: source)
        }
    }

    func checkout(_ name: String) {
        guard name != snapshot?.currentBranch else { return }
        performCheckout(label: name) { try $0.switchBranch(to: name) }
    }

    func checkoutCommit(_ commit: Commit) {
        performCheckout(label: commit.shortID) { try $0.checkoutCommit(commit.id) }
    }

    func promptForBranch(at commit: Commit) {
        guard !busy, repository != nil else { return }
        let dialog = NSAlert()
        dialog.messageText = "New branch at \(commit.shortID)"
        dialog.informativeText = "Create and switch to a branch at this commit."
        dialog.addButton(withTitle: "Create Branch")
        dialog.addButton(withTitle: "Cancel")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 270, height: 24))
        input.placeholderString = "Branch name"
        dialog.accessoryView = input
        dialog.window.initialFirstResponder = input
        NSApp.activate()
        guard dialog.runModal() == .alertFirstButtonReturn else { return }
        let name = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        performCheckout(label: name) { try $0.createBranch(name, at: commit.id) }
    }

    func inspectCommit(_ commit: Commit) {
        guard let repository, selectedCommit?.id != commit.id else { return }
        closeSidebar()
        sidebar = .commit(commit)
        let avatars = gitHubAvatars
        detailsTask = Task { [weak self] in
            do {
                let (repo, details) = try await Task.detached(priority: .userInitiated) {
                    let repo = try Repository.open(repository)
                    return (repo, try repo.commitDetails(commit.id))
                }.value
                guard !Task.isCancelled else { return }
                self?.selectedDetails = details
                guard let commit = await Task.detached(priority: .utility, operation: {
                    try? repo.githubCommit(commit.id)
                }).value, !Task.isCancelled else { return }
                let avatar = await avatars.avatar(for: commit)
                guard !Task.isCancelled else { return }
                self?.selectedGitHubAvatar = avatar
            } catch {
                guard !Task.isCancelled else { return }
                self?.detailsError = error.localizedDescription
            }
        }
    }

    func inspectWorkingTree() {
        if case .workingTree = sidebar { return }
        guard (snapshot?.changedFileCount ?? 0) > 0 else { return }
        closeSidebar()
        sidebar = .workingTree
    }

    func fetch() {
        runRemoteAction("Fetching…", completed: "Fetch complete") { try $0.fetch() }
    }

    func push(publish: Bool) {
        guard let branch = snapshot?.currentBranch else { return }
        runRemoteAction(publish ? "Publishing…" : "Pushing…", completed: publish ? "Branch published" : "Push complete") {
            try $0.push(branch: branch, publish: publish)
        }
    }

    func pull() {
        guard let branch = snapshot?.currentBranch else { return }
        runRemoteAction("Pulling…", completed: "Pull complete") { try $0.pull(branch: branch) }
    }

    private func runRemoteAction(
        _ activity: String, completed: String, operation: @escaping @Sendable (Repository) throws -> Void
    ) {
        guard let repository, !busy else { return }
        busy = true
        error = nil
        remoteNotice = nil
        remoteActivity = activity
        Task {
            defer {
                remoteActivity = nil
                busy = false
            }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try operation(Repository.open(repository))
                }.value
                remoteNotice = completed
            } catch {
                self.error = error.localizedDescription
            }
            do {
                snapshot = try await Task.detached(priority: .userInitiated) {
                    try Repository.open(repository).snapshot()
                }.value
            } catch {
                self.error = self.error ?? "Couldn’t refresh the graph. \(error.localizedDescription)"
            }
        }
    }

    func showDiff(for file: CommitFile, in commit: Commit) {
        guard let repository else { return }
        DiffWindowController.shared.show(path: file.path, context: commit.shortID, in: repository) {
            try $0.diff(for: file, in: commit.id)
        }
    }

    func showDiff(for file: WorkingTreeFile) {
        guard let repository, !busy else { return }
        DiffWindowController.shared.show(path: file.path, context: "Working tree", in: repository) {
            try $0.diff(for: file)
        }
    }

    func closeSidebar() {
        detailsTask?.cancel()
        detailsTask = nil
        sidebar = nil
        selectedDetails = nil
        selectedGitHubAvatar = nil
        detailsError = nil
        agentActivity = .loading
        stashes = []
    }

    func stage(_ files: [WorkingTreeFile]) {
        performWorkingTreeChange { try $0.stage(files) }
    }

    func unstage(_ files: [WorkingTreeFile]) {
        performWorkingTreeChange { try $0.unstage(files) }
    }

    func stageAll() {
        performWorkingTreeChange { try $0.stageAll() }
    }

    func stashChanges() {
        guard (snapshot?.changedFileCount ?? 0) > 0 else { return }
        performWorkingTreeChange(notice: "Changes stashed") { try $0.stashChanges() }
    }

    func inspectWorktrees() {
        guard repository != nil, !busy else { return }
        closeSidebar()
        sidebar = .worktrees
    }

    func setPopoverVisible(_ visible: Bool) {
        popoverVisible = visible
        if !visible { closeSidebar() }
    }

    func monitorAgents(in directory: URL) async {
        while !Task.isCancelled, monitoredAgentRepository == directory {
            let list = try? await AgentSessionList.load(for: directory)
            guard !Task.isCancelled, monitoredAgentRepository == directory else { return }
            agentActivity = list.map(AgentActivity.loaded) ?? .unavailable
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
        }
    }

    func inspectAgents() {
        guard repository != nil, !busy else { return }
        closeSidebar()
        sidebar = .agents
    }

    func inspectPullRequests() {
        guard repository != nil, !busy else { return }
        closeSidebar()
        sidebar = .pullRequests
    }

    func inspectStashes() {
        guard let repository, !busy else { return }
        closeSidebar()
        sidebar = .stashes
        workingTreeError = nil
        workingTreeNotice = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try Repository.open(repository).stashes()
                }.value
                if case .stashes = sidebar { stashes = result }
            } catch {
                if case .stashes = sidebar { workingTreeError = error.localizedDescription }
            }
        }
    }

    func applyStash(_ stash: GitStash) {
        performWorkingTreeChange(notice: "Stash applied") { try $0.applyStash(stash) }
    }

    func popStash(_ stash: GitStash) {
        performWorkingTreeChange(notice: "Stash restored and removed") { try $0.popStash(stash) }
    }

    func commitChanges() {
        guard snapshot?.workingTree.contains(where: \.isStaged) == true else { return }
        let title = commitTitle
        let description = commitDescription
        performWorkingTreeChange(notice: "Commit created", committing: true) {
            try $0.commit(title: title, description: description)
        }
    }

    private func performWorkingTreeChange(
        notice: String? = nil,
        committing: Bool = false,
        _ operation: @escaping @Sendable (Repository) throws -> Void
    ) {
        guard let repository, !busy else { return }
        busy = true
        workingTreeError = nil
        workingTreeNotice = nil
        Task {
            defer { busy = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try operation(Repository.open(repository))
                }.value
                if committing {
                    commitTitle = ""
                    commitDescription = ""
                }
                workingTreeNotice = notice
            } catch {
                workingTreeError = error.localizedDescription
            }
            do {
                snapshot = try await Task.detached(priority: .userInitiated) {
                    try Repository.open(repository).snapshot()
                }.value
            } catch {
                workingTreeError = workingTreeError ?? "Couldn’t refresh changes. \(error.localizedDescription)"
            }
            if case .stashes = sidebar {
                do {
                    let result = try await Task.detached(priority: .userInitiated) {
                        try Repository.open(repository).stashes()
                    }.value
                    if case .stashes = sidebar { stashes = result }
                } catch {
                    if case .stashes = sidebar {
                        stashes = []
                        workingTreeError = workingTreeError ?? "Couldn’t refresh stashes. \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private func performCheckout(label: String, operation: @escaping @Sendable (Repository) throws -> Void) {
        guard let repository, !busy else { return }
        busy = true
        checkingOut = label
        remoteNotice = nil
        error = nil
        Task {
            defer {
                busy = false
                checkingOut = nil
            }
            do {
                let repo = try await Task.detached(priority: .userInitiated) {
                    let repo = try Repository.open(repository)
                    try operation(repo)
                    return repo
                }.value
                do {
                    snapshot = try await Task.detached(priority: .userInitiated) { try repo.snapshot() }.value
                } catch {
                    snapshot = nil
                    self.error = "Checked out \(label), but the graph couldn’t reload. \(error.localizedDescription)"
                }
            } catch {
                self.error = error.localizedDescription
                // Git hooks and another terminal can change the repository while the popover is open.
                if let refreshed = try? await Task.detached(priority: .userInitiated, operation: {
                    try Repository.open(repository).snapshot()
                }).value {
                    snapshot = refreshed
                }
            }
        }
    }

    private func load(_ folder: URL, save: Bool, cloning source: GitHubRepository? = nil) {
        guard !busy else { return }
        busy = true
        error = nil
        cloning = source?.fullName
        if save { remoteNotice = nil }
        Task {
            defer {
                busy = false
                cloning = nil
            }
            do {
                let (repo, result) = try await Task.detached(priority: .userInitiated) {
                    let location = if let source { try GitHubClone.clone(source, into: folder) } else { folder }
                    let repo = try Repository.open(location)
                    return (repo, try repo.snapshot())
                }.value
                if self.repository != repo.root {
                    closeSidebar()
                    commitTitle = ""
                    commitDescription = ""
                    workingTreeError = nil
                    workingTreeNotice = nil
                }
                self.repository = repo.root
                snapshot = result
                if save {
                    showingGitHubPicker = false
                    repositories = [repo.root] + repositories.filter { $0 != repo.root }
                    do {
                        try preference.save(repo.root)
                    } catch {
                        self.error = "Opened the repository. Its location couldn’t be saved."
                    }
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
