import AppKit
import GitBarCore
import SwiftUI

struct WorkingTreeSidebar: View {
    @Bindable var model: BrowserModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var selection: Set<WorkingTreeFile.ID> = []

    private var files: [WorkingTreeFile] { model.snapshot?.workingTree ?? [] }
    private var selectedFiles: [WorkingTreeFile] { files.filter { selection.contains($0.id) } }
    private var stagedCount: Int { files.count(where: \.isStaged) }
    private var canCommit: Bool {
        stagedCount > 0 && !model.commitTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.busy
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarHeader(close: model.closeSidebar) {
                Text("Uncommitted changes")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            Divider().opacity(0.55)
            staging
            Divider().opacity(0.55)
            composer
        }
        .background(.primary.opacity(0.035), in: .rect(cornerRadius: 15))
        .clipShape(.rect(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(.primary.opacity(0.075), lineWidth: 0.7)
                .allowsHitTesting(false)
        }
        .onChange(of: files.map(\.id)) { _, ids in selection.formIntersection(ids) }
        .accessibilityIdentifier("working-tree-sidebar")
    }

    private var staging: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text(selection.isEmpty ? "\(stagedCount) of \(files.count) staged" : "\(selectedFiles.count) selected")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if !selectedFiles.isEmpty {
                    IndexButton(symbol: "plus", title: "Stage selected files",
                                disabled: model.busy || !selectedFiles.contains(where: \.canStage)) {
                        model.stage(selectedFiles)
                    }
                    IndexButton(symbol: "minus", title: "Unstage selected files",
                                disabled: model.busy || !selectedFiles.contains(where: \.isStaged)) {
                        model.unstage(selectedFiles)
                    }
                }
                Button("Stage All", action: model.stageAll)
                    .buttonStyle(.glass)
                    .controlSize(.mini)
                    .disabled(model.busy || !files.contains(where: \.canStage))
                    .accessibilityIdentifier("stage-all")
                Button("Stash", action: model.stashChanges)
                    .buttonStyle(.glass)
                    .controlSize(.mini)
                    .disabled(model.busy || files.isEmpty)
                    .help("Stash staged, unstaged, and untracked files")
                    .accessibilityIdentifier("stash-changes")
            }
            if files.isEmpty {
                Text("Working tree is clean")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(files) { file in
                            WorkingTreeRow(
                                file: file, selected: selection.contains(file.id), busy: model.busy,
                                select: {
                                    select(file.id)
                                    if NSApp.currentEvent?.modifierFlags.contains(.command) != true {
                                        model.showDiff(for: file)
                                    }
                                }, stage: { model.stage([file]) },
                                unstage: { model.unstage([file]) }
                            )
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func select(_ id: WorkingTreeFile.ID) {
        if NSApp.currentEvent?.modifierFlags.contains(.command) == true {
            if !selection.insert(id).inserted { selection.remove(id) }
        } else {
            selection = [id]
        }
    }

    private var inputBackground: Color { .black.opacity(colorScheme == .dark ? 0.22 : 0.10) }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Commit title", text: $model.commitTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .padding(8)
                .background(inputBackground, in: .rect(cornerRadius: 8))
                .disabled(model.busy)
                .accessibilityIdentifier("commit-title")

            TextEditor(text: $model.commitDescription)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 4)
                .padding(.vertical, 5)
                .frame(height: 57)
                .background(inputBackground, in: .rect(cornerRadius: 8))
                .overlay(alignment: .topLeading) {
                    if model.commitDescription.isEmpty {
                        Text("Description (optional)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 9)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .disabled(model.busy)
                .accessibilityLabel("Commit description (optional)")
                .accessibilityIdentifier("commit-description")

            if let error = model.workingTreeError {
                ScrollView {
                    Text(error)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(height: 34)
                .accessibilityIdentifier("working-tree-error")
            }
            HStack(spacing: 7) {
                if model.busy {
                    ProgressView()
                        .controlSize(.mini)
                } else if let notice = model.workingTreeNotice {
                    Label(notice, systemImage: "checkmark.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.teal)
                }
                Spacer(minLength: 4)
                Button("Commit", systemImage: "checkmark", action: model.commitChanges)
                    .buttonStyle(.glassProminent)
                    .controlSize(.regular)
                    .tint(.teal)
                    .disabled(!canCommit)
                    .help("Commit staged files")
                    .accessibilityIdentifier("commit-staged-files")
            }
        }
        .padding(12)
    }
}

private struct WorkingTreeRow: View {
    let file: WorkingTreeFile
    let selected: Bool
    let busy: Bool
    let select: () -> Void
    let stage: () -> Void
    let unstage: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Button(action: select) {
                HStack(spacing: 7) {
                    Image(systemName: file.isConflicted ? "exclamationmark.triangle" : file.kind.symbol)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(file.isConflicted ? .orange : file.kind.tint)
                        .frame(width: 12)
                        .accessibilityHidden(true)
                    Text(file.path.replacingOccurrences(of: "\n", with: "⏎"))
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 25)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help("\(file.previousPath.map { "\($0) → \(file.path)" } ?? file.path)\nClick to view diff. ⌘-click to select multiple files.")

            if file.canStage {
                IndexButton(symbol: "plus", title: "Stage \(file.path)", disabled: busy, action: stage)
            }
            if file.isStaged {
                IndexButton(symbol: "minus", title: "Unstage \(file.path)", disabled: busy, action: unstage)
            }
        }
        .padding(.horizontal, 4)
        .background(selected ? .teal.opacity(0.13) : .clear, in: .rect(cornerRadius: 7))
    }
}

private struct IndexButton: View {
    let symbol: String
    let title: String
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 12, height: 12)
        }
        .buttonStyle(.glass)
        .controlSize(.mini)
        .disabled(disabled)
        .help(title)
        .accessibilityLabel(title)
    }
}
