import GitBarCore
import SwiftUI

struct StashSidebar: View {
    let model: BrowserModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader(close: model.closeSidebar) {
                Text("Stashes")
                    .font(.system(size: 12, weight: .semibold))
            }
            Divider().opacity(0.55)

            if model.stashes.isEmpty {
                if model.busy {
                    ProgressView("Loading stashes…")
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.workingTreeError == nil {
                    Text("No saved stashes")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(model.stashes) { stash in
                            stashRow(stash)
                        }
                    }
                    .padding(10)
                }
            }

            if let error = model.workingTreeError {
                ScrollView {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(minHeight: 45, maxHeight: 95)
                .padding(12)
            } else if let notice = model.workingTreeNotice {
                Label(notice, systemImage: "checkmark.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.teal)
                    .padding(12)
            }
        }
        .background(.primary.opacity(0.035), in: .rect(cornerRadius: 15))
        .clipShape(.rect(cornerRadius: 15))
        .accessibilityIdentifier("stash-sidebar")
    }

    private func stashRow(_ stash: GitStash) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(stash.message)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(2)
                Text(stash.reference)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Apply") { model.applyStash(stash) }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(model.busy)
                .help("Restore the staged and unstaged changes and keep this stash")
                .accessibilityLabel("Apply \(stash.reference)")
            Button("Pop") { model.popStash(stash) }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(model.busy)
                .help("Restore the changes and remove this stash if successful")
                .accessibilityLabel("Pop \(stash.reference)")
        }
        .padding(8)
        .background(.primary.opacity(0.045), in: .rect(cornerRadius: 8))
    }
}
