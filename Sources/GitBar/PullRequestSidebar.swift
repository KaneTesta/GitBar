import GitBarCore
import SwiftUI

struct PullRequestSidebar: View {
    let repository: URL
    let branch: String?
    let close: () -> Void
    @State private var showMerged = false
    @State private var result: PullRequestList?
    @State private var error: String?
    @State private var refreshID = 0

    private struct Request: Equatable {
        let branch: String?
        let showMerged: Bool
        let refreshID: Int
    }

    var body: some View {
        let request = Request(branch: branch, showMerged: showMerged, refreshID: refreshID)
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader(close: close) {
                HStack(spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        Text("Pull Requests").fixedSize()
                        Text("PRs").fixedSize()
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityLabel("Pull Requests")
                    Spacer(minLength: 8)
                    Toggle(isOn: $showMerged) {
                        Text("Show merged")
                            .font(.system(size: 11))
                            .lineLimit(1)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .fixedSize(horizontal: true, vertical: false)
                    Button { refreshID += 1 } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 8)
                    .help("Refresh pull requests and checks")
                    .accessibilityLabel("Refresh pull requests and checks")
                }
            }
            Divider().opacity(0.55)
            if let result {
                let items = showMerged ? result.items : result.items.filter { $0.state == "OPEN" }
                if items.isEmpty {
                    Text(showMerged ? "No open or merged pull requests" : "No open pull requests")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(PullRequestGroup.group(items)) { group in
                                if group.rows.count > 1 {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Label("Stack · \(group.rows.count) PRs", systemImage: "square.stack")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                        ForEach(group.rows) { item in
                                            row(item, in: result)
                                        }
                                    }
                                    .padding(7)
                                    .background(.primary.opacity(0.035), in: .rect(cornerRadius: 9))
                                } else if let item = group.rows.first {
                                    row(item, in: result)
                                }
                            }
                        }
                        .padding(10)
                    }
                }
                Divider().opacity(0.55)
                HStack {
                    Link(destination: result.browserURL) {
                        Label("Open PRs in GitHub", systemImage: "arrow.up.right")
                            .font(.system(size: 11, weight: .medium))
                    }
                    Spacer()
                    Text("Checked \(result.fetchedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .help(result.fetchedAt.formatted(date: .abbreviated, time: .shortened))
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
        .task(id: request) {
            result = nil
            error = nil
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try Repository.open(repository).pullRequests(for: request.branch, showMerged: request.showMerged)
                }.value
                if !Task.isCancelled { result = loaded }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    private func row(_ item: PullRequestGroup.Row, in list: PullRequestList) -> some View {
        let pull = item.pull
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
                    if let parent = item.parentNumber {
                        Text("Based on #\(parent)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    PullRequestChecks(pull: pull)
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

private struct PullRequestChecks: View {
    let pull: PullRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(status.title, systemImage: status.icon)
                .foregroundStyle(status.color)
            if pull.state == "OPEN" {
                if pull.hasMergeConflicts {
                    Label("Merge conflicts", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.orange)
                }
                if pull.changesRequested {
                    Label("Changes requested", systemImage: "text.bubble")
                        .foregroundStyle(Color.orange)
                } else if pull.reviewRequired {
                    Label("Review required", systemImage: "text.bubble")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(.system(size: 10, weight: .medium))
    }

    private var status: (title: String, icon: String, color: Color) {
        switch pull.checkStatus {
        case .passed: ("Checks passed", "checkmark.circle", .green)
        case .failed: ("Checks failed", "xmark.circle", .red)
        case .pending: ("Checks pending", "clock", .orange)
        case .none: ("No checks reported", "minus.circle", .secondary)
        case .unknown: ("Check status unavailable", "questionmark.circle", .secondary)
        case .skipped: ("Checks skipped or neutral", "forward.circle", .secondary)
        case .cancelled: ("Checks cancelled or stale", "slash.circle", .orange)
        }
    }
}
