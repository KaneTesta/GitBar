import AppKit
import GitBarCore
import SwiftUI

struct PopoverView: View {
    let model: BrowserModel
    var compactWidth = PanelPlacement.defaultCompactWidth
    @State private var showingBranches = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let monitoredRepository = model.monitoredAgentRepository
        mainColumn
            .task(id: monitoredRepository) {
                if let monitoredRepository { await model.monitorAgents(in: monitoredRepository) }
            }
            .onChange(of: model.repository) {
                showingBranches = false
                query = ""
            }
    }

    private var mainColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let error = model.error {
                errorBanner(error)
            }
            if model.showingGitHubPicker {
                GitHubPickerView(model: model)
            } else if let snapshot = model.snapshot {
                if showingBranches {
                    branchList(snapshot)
                } else {
                    graphHeading(snapshot)
                    if snapshot.rows.isEmpty && snapshot.changedFileCount == 0 {
                        emptyState("No commits yet", detail: nil, symbol: "circle.dashed")
                    } else {
                        CommitGraphView(
                            snapshot: snapshot, busy: model.busy, checkout: model.checkout,
                            checkoutCommit: model.checkoutCommit, inspectCommit: model.inspectCommit,
                            newBranch: model.promptForBranch,
                            selectedCommitID: model.selectedCommit?.id, showBranches: openBranches,
                            inspectWorkingTree: model.inspectWorkingTree
                        )
                    }
                }
            } else if model.busy {
                ProgressView("Loading repository…")
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                emptyState("Open a Git repository", detail: "Open a local folder or clone a GitHub repository.", symbol: "folder")
            }
        }
        .padding(12)
        .frame(width: compactWidth)
    }

    private var header: some View {
        let agentCounts = model.agentActivity.counts
        return HStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 3) {
                repositoryMenu
                    .help(model.repository?.path ?? "GitBar")
                if let snapshot = model.snapshot {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(snapshot.currentBranch == nil ? Color.secondary : .teal)
                            .frame(width: 5, height: 5)
                            .accessibilityHidden(true)
                        Text(snapshot.currentBranch ?? "Detached HEAD")
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(snapshot.currentBranch ?? "Detached HEAD")
                            .accessibilityLabel("Current branch: \(snapshot.currentBranch ?? "Detached HEAD")")
                            .accessibilityIdentifier("current-branch")
                        if let upstream = snapshot.upstream {
                            Text("↑\(upstream.ahead) ↓\(upstream.behind)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                                .help("Compared with \(upstream.name) as of the last fetch")
                                .accessibilityLabel("\(upstream.ahead) ahead, \(upstream.behind) behind \(upstream.name)")
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            if let name = model.checkingOut {
                ProgressView()
                    .controlSize(.mini)
                    .help("Checking out \(name)")
                    .accessibilityLabel("Checking out \(name)")
            } else if model.error == nil {
                remoteFeedback
            }
            GlassEffectContainer(spacing: 7) {
                HStack(spacing: 7) {
                    if !model.showingGitHubPicker, !agentCounts.isEmpty {
                        AgentActivityButton(counts: agentCounts, open: model.inspectAgents)
                            .disabled(model.busy)
                    }
                    Menu {
                        Button("Refresh", systemImage: "arrow.clockwise", action: model.refresh)
                            .disabled(model.busy || model.repository == nil || model.showingGitHubPicker)
                        Button("Fetch", systemImage: "arrow.clockwise.circle", action: model.fetch)
                            .disabled(model.busy || model.snapshot?.fetchRemote == nil || model.showingGitHubPicker)
                        if let snapshot = model.snapshot, snapshot.currentBranch != nil, !model.showingGitHubPicker {
                            if let upstream = snapshot.remoteUpstream {
                                Button("Pull from \(upstream)", systemImage: "arrow.down", action: model.pull)
                                    .disabled(model.busy)
                                Button("Push to \(upstream)", systemImage: "arrow.up") { model.push(publish: false) }
                                    .disabled(model.busy)
                            } else if !snapshot.hasUpstream && snapshot.hasOrigin {
                                Button("Publish Branch to origin", systemImage: "arrow.up.circle") { model.push(publish: true) }
                                    .disabled(model.busy || snapshot.rows.isEmpty)
                            }
                        }
                        Divider()
                        Button("Worktrees", systemImage: "point.3.connected.trianglepath.dotted", action: model.inspectWorktrees)
                            .disabled(model.busy || model.repository == nil || model.showingGitHubPicker)
                        Button("Pull Requests", systemImage: "arrow.triangle.branch", action: model.inspectPullRequests)
                            .disabled(model.busy || model.repository == nil || model.showingGitHubPicker)
                        Button("Agents", systemImage: "bolt.horizontal.circle", action: model.inspectAgents)
                            .disabled(model.busy || model.repository == nil || model.showingGitHubPicker)
                        Button("Stashes", systemImage: "tray.2", action: model.inspectStashes)
                            .disabled(model.busy || model.repository == nil || model.showingGitHubPicker)
                        Divider()
                        Button("Quit GitBar", systemImage: "power") { NSApp.terminate(nil) }
                            .disabled(model.busy)
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 17, height: 16)
                    }
                    .menuIndicator(.hidden)
                    .buttonStyle(.glass)
                    .controlSize(.regular)
                    .help("More actions")
                    .accessibilityLabel("More actions")
                }
            }
        }
        .padding(.horizontal, 5)
        .padding(.top, 3)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var remoteFeedback: some View {
        if let activity = model.remoteActivity {
            headerFeedback(activity) {
                ProgressView().controlSize(.mini)
            }
        } else if let notice = model.remoteNotice {
            headerFeedback(notice) {
                Image(systemName: "checkmark.circle")
            }
            .foregroundStyle(.teal)
        }
    }

    private func headerFeedback<Icon: View>(_ message: String, @ViewBuilder icon: () -> Icon) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                icon()
                Text(message).lineLimit(1)
            }
            .fixedSize()
            icon()
        }
        .font(.system(size: 11, weight: .medium))
        .frame(maxWidth: max(16, min(120, compactWidth - 275)), alignment: .trailing)
        .layoutPriority(1)
        .help(message)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
    }

    private var repositoryMenu: some View {
        Menu {
            ForEach(model.repositories, id: \.path) { repository in
                let duplicates = model.repositories.filter { $0.lastPathComponent == repository.lastPathComponent }
                Button {
                    model.selectRepository(repository)
                } label: {
                    Label(
                        duplicates.count > 1 ? repository.path : repository.lastPathComponent,
                        systemImage: repository == model.repository ? "checkmark" : "folder"
                    )
                }
                .help(repository.path)
            }
            if !model.repositories.isEmpty { Divider() }
            Button("Open Local Folder…", systemImage: "folder.badge.plus", action: model.chooseRepository)
            Button("Clone from GitHub…", systemImage: "arrow.down.to.line", action: model.openGitHubPicker)
        } label: {
            Text(model.repository?.lastPathComponent ?? "Choose Repository")
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
        }
        .menuIndicator(.visible)
        .buttonStyle(.glass)
        .controlSize(.small)
        .disabled(model.busy)
        .accessibilityLabel("Repository: \(model.repository?.lastPathComponent ?? "Choose Repository")")
    }

    private func graphHeading(_ snapshot: RepositorySnapshot) -> some View {
        HStack {
            Text("Commit graph")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: openBranches) {
                Label("Branches", systemImage: "line.3.horizontal.decrease")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .disabled(snapshot.branches.isEmpty || model.busy)
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }

    private func branchList(_ snapshot: RepositorySnapshot) -> some View {
        let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let choices = snapshot.branches.filter { filter.isEmpty || $0.name.localizedStandardContains(filter) }
        return VStack(spacing: 8) {
            HStack(spacing: 7) {
                Button {
                    showingBranches = false
                    query = ""
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.glass)
                .help("Back to graph")
                .accessibilityLabel("Back to graph")

                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a local branch", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit {
                            if choices.count == 1, let name = choices.first?.name, name != snapshot.currentBranch {
                                checkoutFromList(name)
                            }
                        }
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 31)
                .background(.primary.opacity(0.045), in: Capsule())
            }

            if choices.isEmpty {
                ContentUnavailableView.search(text: filter)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(choices) { branch in
                            BranchChoice(branch: branch, isCurrent: branch.name == snapshot.currentBranch) {
                                checkoutFromList(branch.name)
                            }
                        }
                    }
                    .padding(.horizontal, 1)
                }
                .scrollIndicators(.hidden)
                .disabled(model.busy)
            }
        }
        .frame(height: 310, alignment: .top)
        .onAppear { searchFocused = true }
    }

    private func openBranches() {
        query = ""
        showingBranches = true
    }

    private func checkoutFromList(_ name: String) {
        showingBranches = false
        query = ""
        model.checkout(name)
    }

    private func emptyState(_ title: String, detail: String?, symbol: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.teal)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .semibold))
            if let detail {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 150)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                Text(message)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ScrollView {
                    Text(message)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxHeight: 77, alignment: .top)
            Button {
                model.error = nil
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dismiss error")
            .accessibilityLabel("Dismiss error")
        }
        .font(.system(size: 11))
        .padding(9)
        .background(.orange.opacity(0.09), in: .rect(cornerRadius: 10))
        .padding(.bottom, 9)
    }
}

private struct BranchChoice: View {
    let branch: Branch
    let isCurrent: Bool
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: isCurrent ? "checkmark.circle.fill" : "arrow.triangle.branch")
                    .foregroundStyle(isCurrent ? .teal : Color.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(branch.name)
                    .font(.system(size: 12, weight: isCurrent ? .semibold : .regular, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if !isCurrent {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background((isCurrent ? Color.teal : Color.primary).opacity(isCurrent || (isEnabled && hovered) ? 0.09 : 0),
                        in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isCurrent)
        .pointerStyle(isEnabled && !isCurrent ? .link : .default)
        .onHover { hovered = $0 }
        .help(isCurrent ? "\(branch.name) (current branch)" : "Check out \(branch.name)")
        .accessibilityLabel(isCurrent ? "\(branch.name), current branch" : "Check out \(branch.name)")
    }
}
