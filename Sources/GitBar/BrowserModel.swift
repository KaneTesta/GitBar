import AppKit
import GitBarCore
import Observation

@Observable
@MainActor
final class BrowserModel {
    private(set) var repository: URL?
    private(set) var snapshot: RepositorySnapshot?
    private(set) var busy = false
    private(set) var checkingOut: String?
    private(set) var selectedCommit: Commit?
    private(set) var selectedDetails: CommitDetails?
    private(set) var detailsError: String?
    var error: String?
    private let preference: RepositoryPreference
    private var detailsTask: Task<Void, Never>?

    init(preference: RepositoryPreference = RepositoryPreference()) {
        self.preference = preference
        repository = preference.load()
    }

    func refresh() {
        guard let repository, !busy else { return }
        load(repository, save: false)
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

    func checkout(_ name: String) {
        guard name != snapshot?.currentBranch else { return }
        performCheckout(label: name) { try $0.switchBranch(to: name) }
    }

    func checkoutCommit(_ commit: Commit) {
        performCheckout(label: commit.shortID) { try $0.checkoutCommit(commit.id) }
    }

    func inspectCommit(_ commit: Commit) {
        guard let repository, selectedCommit?.id != commit.id else { return }
        closeCommitDetails()
        selectedCommit = commit
        detailsTask = Task { [weak self] in
            do {
                let details = try await Task.detached(priority: .userInitiated) {
                    try Repository.open(repository).commitDetails(commit.id)
                }.value
                guard !Task.isCancelled else { return }
                self?.selectedDetails = details
            } catch {
                guard !Task.isCancelled else { return }
                self?.detailsError = error.localizedDescription
            }
        }
    }

    func closeCommitDetails() {
        detailsTask?.cancel()
        detailsTask = nil
        selectedCommit = nil
        selectedDetails = nil
        detailsError = nil
    }

    private func performCheckout(label: String, operation: @escaping @Sendable (Repository) throws -> Void) {
        guard let repository, !busy else { return }
        busy = true
        checkingOut = label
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

    private func load(_ folder: URL, save: Bool) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                let (repo, result) = try await Task.detached(priority: .userInitiated) {
                    let repo = try Repository.open(folder)
                    return (repo, try repo.snapshot())
                }.value
                if self.repository != repo.root { closeCommitDetails() }
                self.repository = repo.root
                snapshot = result
                if save {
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
