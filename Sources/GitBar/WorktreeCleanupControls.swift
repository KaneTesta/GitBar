import GitBarCore
import SwiftUI

struct WorktreeCleanupControls: View {
    let availableCount: Int
    let selection: [Worktree]
    let isRemoving: Bool
    let result: WorktreeCleanupResult?
    let error: String?
    let selectAll: () -> Void
    let cancel: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if isRemoving {
                ProgressView("Removing worktrees…").controlSize(.small)
            } else if let first = selection.first {
                let count = selection.count
                Text(count == 1 ? "Remove \(first.name)?" : "Remove \(count) worktrees?")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(2)
                Text("This deletes the checkout folders. Branches are kept. Close any sessions still using these folders first.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel", action: cancel)
                        .keyboardShortcut(.cancelAction)
                    Button("Remove", role: .destructive, action: remove)
                }
                .controlSize(.small)
            } else {
                if let result {
                    Text(resultSummary(result))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    if !result.failures.isEmpty {
                        ScrollView {
                            Text(result.failures.joined(separator: "\n"))
                                .font(.system(size: 11))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 72)
                    }
                } else if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.system(size: 11))
                        .textSelection(.enabled)
                }
                HStack {
                    Text(availableCount == 0 ? "Nothing to clean up" : "\(availableCount) eligible")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clean Up All…", systemImage: "trash", action: selectAll)
                        .controlSize(.small)
                        .disabled(availableCount == 0)
                        .help("Remove all eligible linked worktrees in this repository")
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resultSummary(_ result: WorktreeCleanupResult) -> String {
        let removed = result.removedCount
        let summary = removed == 1 ? "Removed 1 worktree." : "Removed \(removed) worktrees."
        return result.failures.isEmpty ? summary : "\(summary) Skipped \(result.failures.count)."
    }
}
