import GitBarCore
import SwiftUI

struct WorktreeSidebar: View {
    let repository: URL
    let close: () -> Void
    @State private var worktrees: [Worktree]?
    @State private var expanded: Worktree.ID?
    @State private var error: String?
    @State private var refreshID = 0
    @State private var cleanupSelection: [Worktree] = []
    @State private var isRemoving = false
    @State private var cleanupResult: WorktreeCleanupResult?
    @State private var cleanupError: String?

    private var removable: [Worktree] {
        worktrees?.filter { $0.removalBlocker == nil } ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader(close: close) {
                Text("Worktrees").font(.system(size: 12, weight: .semibold))
                Spacer()
                Button {
                    cleanupResult = nil
                    cleanupError = nil
                    refreshID += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .disabled(isRemoving || !cleanupSelection.isEmpty)
                .help("Refresh worktrees")
                .accessibilityLabel("Refresh worktrees")
            }
            Divider().opacity(0.55)
            if let worktrees, !worktrees.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(worktrees) { worktree in
                            card(worktree)
                        }
                    }
                    .padding(10)
                }
                .disabled(isRemoving || !cleanupSelection.isEmpty)
            } else if worktrees != nil {
                ContentUnavailableView("No worktrees", systemImage: "folder")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                ContentUnavailableView("Worktrees unavailable", systemImage: "exclamationmark.circle",
                                       description: Text(error))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("Loading worktrees…").controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if worktrees != nil || isRemoving {
                Divider().opacity(0.55)
                cleanupControls
            }
        }
        .background(.primary.opacity(0.035), in: .rect(cornerRadius: 15))
        .clipShape(.rect(cornerRadius: 15))
        .task(id: refreshID) {
            worktrees = nil
            error = nil
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try Repository.open(repository).worktrees()
                }.value
                guard !Task.isCancelled else { return }
                worktrees = loaded
                if !loaded.contains(where: { $0.id == expanded }) { expanded = nil }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private var cleanupControls: some View {
        WorktreeCleanupControls(
            availableCount: removable.count, selection: cleanupSelection, isRemoving: isRemoving,
            result: cleanupResult, error: cleanupError,
            selectAll: { cleanupSelection = removable }, cancel: { cleanupSelection = [] },
            remove: removeSelected
        )
    }

    private func removeSelected() {
        guard !isRemoving, !cleanupSelection.isEmpty else { return }
        let selected = cleanupSelection
        cleanupSelection = []
        cleanupResult = nil
        cleanupError = nil
        isRemoving = true
        Task {
            defer {
                isRemoving = false
                refreshID += 1
            }
            do {
                cleanupResult = try await Task.detached(priority: .userInitiated) {
                    try Repository.open(repository).removeWorktrees(selected)
                }.value
            } catch {
                cleanupError = error.localizedDescription
            }
        }
    }

    private func card(_ worktree: Worktree) -> some View {
        DisclosureGroup(isExpanded: Binding(
            get: { expanded == worktree.id },
            set: { expanded = $0 ? worktree.id : nil }
        )) {
            VStack(alignment: .leading, spacing: 5) {
                Text(worktree.path.path)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if let error = worktree.error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else if let files = worktree.files {
                    ForEach(files) { file in
                        fileRow(file, in: worktree)
                    }
                    if let blocker = worktree.removalBlocker {
                        Text(blocker).font(.system(size: 10)).foregroundStyle(.secondary)
                    } else {
                        Button("Remove…", systemImage: "trash") {
                            cleanupSelection = [worktree]
                        }
                        .controlSize(.small)
                        .accessibilityLabel("Remove worktree \(worktree.name)")
                    }
                }
            }
            .padding(.top, 5)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(worktree.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(worktree.name)
                Text([worktree.isCurrent ? "Current checkout" : nil, summary(worktree),
                      worktree.isLocked ? "Locked" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                if let upstream = worktree.upstream {
                    Text("↑\(upstream.ahead) ↓\(upstream.behind) \(upstream.name)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help("Compared with \(upstream.name) as of the last fetch")
                        .accessibilityLabel("\(upstream.ahead) ahead, \(upstream.behind) behind \(upstream.name)")
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((worktree.isCurrent ? Color.teal : .primary).opacity(worktree.isCurrent ? 0.13 : 0.045),
                    in: .rect(cornerRadius: 8))
    }

    private func summary(_ worktree: Worktree) -> String {
        guard let count = worktree.files?.count else { return "Unavailable" }
        switch count {
        case 0: return "No changes"
        case 1: return "1 changed file"
        default: return "\(count) changed files"
        }
    }

    private func fileRow(_ file: WorkingTreeFile, in worktree: Worktree) -> some View {
        Button {
            DiffWindowController.shared.show(path: file.path, context: worktree.name, in: repository) {
                try $0.worktreeDiff(for: file, in: worktree)
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "doc.text.magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(file.path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .padding(.vertical, 3)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("View changes to \(file.path)")
        .accessibilityLabel("View changes to \(file.path)")
    }
}
