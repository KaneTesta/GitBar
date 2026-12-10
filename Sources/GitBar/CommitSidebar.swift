import GitBarCore
import SwiftUI

struct CommitSidebar: View {
    let commit: Commit
    let details: CommitDetails?
    let gitHubAvatar: URL?
    let error: String?
    let showDiff: (CommitFile) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader(close: close) {
                Text("Commit")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(commit.shortID)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .textSelection(.enabled)
            }
            Divider().opacity(0.55)
            if let details {
                ScrollView {
                    CommitSidebarContent(details: details, gitHubAvatar: gitHubAvatar, showDiff: showDiff)
                        .padding(12)
                }
                .id(commit.id)
            } else if let error {
                ContentUnavailableView {
                    Label("Couldn’t load commit", systemImage: "exclamationmark.circle")
                } description: {
                    Text(error)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("Loading commit…")
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(.primary.opacity(0.035), in: .rect(cornerRadius: 15))
        .clipShape(.rect(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(.primary.opacity(0.075), lineWidth: 0.7)
                .allowsHitTesting(false)
        }
        .accessibilityIdentifier("commit-sidebar")
    }
}

struct SidebarHeader<Title: View>: View {
    let close: () -> Void
    @ViewBuilder let title: () -> Title

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8, content: title)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 15, height: 15)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help("Close sidebar")
            .accessibilityLabel("Close sidebar")
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
    }
}

struct CommitSidebarContent: View {
    let details: CommitDetails
    var gitHubAvatar: URL?
    var showDiff: (CommitFile) -> Void

    private var changes: [(CommitFile.Kind, Int)] {
        let totals = Dictionary(grouping: details.changedFiles, by: \.kind)
        return CommitFile.Kind.allCases.compactMap { kind in totals[kind].map { (kind, $0.count) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            message
            author
            Divider().opacity(0.55)
            files
        }
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(details.subject.isEmpty ? "Untitled commit" : details.subject)
                .font(.system(size: 14, weight: .semibold))
            if !details.body.isEmpty {
                Text(details.body)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .padding(10)
        .background(.primary.opacity(0.045), in: .rect(cornerRadius: 9))
    }

    private var author: some View {
        HStack(spacing: 9) {
            AuthorIcon(author: details.author, avatarURL: gitHubAvatar ?? details.author.githubAvatarURL)
            VStack(alignment: .leading, spacing: 3) {
                Text(details.author.name.isEmpty ? "Unknown author" : details.author.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                if let date = details.authoredAt {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if let parent = details.parents.first {
                let parentLabel = details.parents.count == 1 ? "Parent" : "First parent"
                VStack(alignment: .trailing, spacing: 3) {
                    Text(parentLabel)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    Text(parent.prefix(7))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                }
                .help(details.parents.joined(separator: "\n"))
            }
        }
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text("Changed files")
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(details.changedFiles.count, format: .number)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            if details.changedFiles.isEmpty {
                Text("No files changed")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) {
                        ForEach(changes, id: \.0) { kind, count in
                            Text("\(count) \(kind.rawValue)")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(kind.tint)
                                .fixedSize()
                        }
                    }
                    EmptyView()
                }
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(details.changedFiles) { file in
                        Button { showDiff(file) } label: {
                            Label {
                                Text(file.path.replacingOccurrences(of: "\n", with: "⏎"))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .font(.system(size: 11))
                            } icon: {
                                Image(systemName: file.kind.symbol)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(file.kind.tint)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 3)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .help(file.previousPath.map { "\($0) → \(file.path)" } ?? file.path)
                        .accessibilityLabel("\(file.kind.rawValue) \(file.path)")
                    }
                }
            }
        }
    }
}

private struct AuthorIcon: View {
    let author: CommitAuthor
    let avatarURL: URL?

    @State private var loadedAvatar: (url: URL, image: NSImage)?

    var body: some View {
        Group {
            if let loadedAvatar, loadedAvatar.url == avatarURL {
                Image(nsImage: loadedAvatar.image).resizable().scaledToFill()
            } else {
                initials
            }
        }
        .task(id: avatarURL) {
            guard let avatarURL, loadedAvatar?.url != avatarURL,
                  let data = await AvatarImageCache.shared.data(for: avatarURL), !Task.isCancelled,
                  let image = NSImage(data: data) else { return }
            loadedAvatar = (avatarURL, image)
        }
        .frame(width: 36, height: 36)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }

    private var initials: some View {
        ZStack {
            Color.teal.opacity(0.16)
            if author.initials.isEmpty {
                Image(systemName: "person.fill")
                    .font(.system(size: 14))
            } else {
                Text(author.initials)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
            }
        }
        .foregroundStyle(.teal)
    }
}

extension CommitFile.Kind {
    var symbol: String {
        switch self {
        case .added: "plus"
        case .modified: "pencil"
        case .deleted: "minus"
        case .renamed: "arrow.right"
        case .copied: "document.on.document"
        case .other: "circle"
        }
    }

    var tint: Color {
        switch self {
        case .added: .green
        case .modified: .orange
        case .deleted: .red
        case .renamed, .copied: .teal
        case .other: .secondary
        }
    }
}
