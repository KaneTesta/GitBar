import GitBarCore
import SwiftUI

struct PullRequestSidebar: View {
    let repository: URL
    let branch: String?
    let close: () -> Void
    @State private var result: PullRequestList?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader(close: close) {
                Text("Pull Requests").font(.system(size: 12, weight: .semibold))
            }
            Divider().opacity(0.55)
            if let result {
                if result.items.isEmpty {
                    Text("No pull requests").font(.system(size: 12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(result.items) { pull in
                                row(pull, in: result)
                            }
                        }
                        .padding(10)
                    }
                }
                Divider().opacity(0.55)
                Link(destination: result.browserURL) {
                    Label("Open PRs in GitHub", systemImage: "arrow.up.right")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(12)
            } else if let error {
                ContentUnavailableView("Pull requests unavailable", systemImage: "exclamationmark.circle",
                                       description: Text(error))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("Loading pull requests…").controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(.primary.opacity(0.035), in: .rect(cornerRadius: 15))
        .clipShape(.rect(cornerRadius: 15))
        .task(id: branch) {
            result = nil
            error = nil
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try Repository.open(repository).pullRequests(for: branch)
                }.value
                if !Task.isCancelled { result = loaded }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func row(_ pull: PullRequest, in list: PullRequestList) -> some View {
        let current = pull.isFrom(branch: branch, owner: list.repository.owner)
        let status = pull.isDraft && pull.state == "OPEN" ? "Draft" : pull.state.capitalized
        return Link(destination: list.browserURL(for: pull)) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(pull.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(2)
                    Text("#\(pull.number) · \(status)\(current ? " · Current branch" : "")")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((current ? Color.teal : Color.primary).opacity(current ? 0.13 : 0.045),
                        in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Open pull request #\(pull.number) in GitHub")
    }
}
