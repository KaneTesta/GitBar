import GitBarCore
import SwiftUI

struct GitHubPickerView: View {
    let model: BrowserModel
    @State private var repositories: [GitHubClone.Entry] = []
    @State private var query = ""
    @State private var listError: String?
    @State private var loading = true
    @FocusState private var searchFocused: Bool

    private var input: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    model.showingGitHubPicker = false
                    model.error = nil
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Back to graph")
                Text("Clone from GitHub")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search or paste a GitHub URL", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.primary.opacity(0.06), in: Capsule())
            .disabled(model.cloning != nil)

            if let name = model.cloning {
                ProgressView("Cloning \(name)…")
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                repositoryList
            }
        }
        .frame(height: 290, alignment: .top)
        .task {
            searchFocused = true
            do {
                repositories = try await Task.detached(priority: .userInitiated) {
                    try GitHubClone.listRepositories()
                }.value
            } catch {
                listError = error.localizedDescription
            }
            loading = false
        }
    }

    private var repositoryList: some View {
        let matching = repositories.filter { input.isEmpty || $0.id.localizedStandardContains(input) }
        let typed = GitHubRepository(cloneInput: input)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
                if let typed, !matching.contains(where: { $0.id.caseInsensitiveCompare(typed.fullName) == .orderedSame }) {
                    cloneRow(typed, symbol: "link")
                }
                if let listError {
                    Text(listError)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(8)
                } else if loading {
                    ProgressView("Loading repositories…")
                        .controlSize(.small)
                        .padding(8)
                } else if matching.isEmpty && typed == nil {
                    Text(input.isEmpty ? "No repositories found. You can paste a GitHub URL above." : "No matching repositories.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(8)
                }
                ForEach(matching) { entry in
                    cloneRow(entry.repository, symbol: entry.isPrivate ? "lock" : "book.closed")
                }
            }
        }
        .scrollIndicators(.automatic)
    }

    private func cloneRow(_ repository: GitHubRepository, symbol: String) -> some View {
        Button {
            model.chooseCloneDestination(for: repository)
        } label: {
            Label(repository.fullName, systemImage: symbol)
                .lineLimit(1)
                .truncationMode(.middle)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 5)
                .padding(.horizontal, 6)
        }
        .buttonStyle(.borderless)
        .help("Choose a location to clone \(repository.fullName)")
    }
}
