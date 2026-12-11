import AppKit
import GitBarCore
import SwiftUI

@MainActor
final class DiffWindowController {
    static let shared = DiffWindowController()

    private let panel = DiffPanel(
        contentRect: CGRect(x: 0, y: 0, width: 670, height: 445),
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: true
    )

    private init() {
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.minSize = NSSize(width: 370, height: 240)
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    }

    func show(path: String, context: String, in root: URL, load: @escaping @Sendable (Repository) throws -> [FileDiff]) {
        panel.title = "Diff — \(path)"
        panel.contentView = NSHostingView(rootView: DiffPreview(path: path, context: context) {
            try load(Repository.open(root))
        })
        if !panel.isVisible, let display = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
            let visible = display.visibleFrame
            let width = min(panel.frame.width, visible.width - 36)
            let height = min(panel.frame.height, visible.height - 36)
            panel.setFrame(NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2,
                                  width: width, height: height), display: false)
        }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }
}

private final class DiffPanel: NSPanel {
    override func close() {
        super.close()
        contentView = nil
    }

    override func cancelOperation(_ sender: Any?) { close() }
}

private struct DiffPreview: View {
    let path: String
    let context: String
    let load: @Sendable () throws -> [FileDiff]
    @State private var sections: [FileDiff] = []
    @State private var selected = 0
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text")
                    .foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 2) {
                    Text(path).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(context).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if sections.count > 1 {
                    Picker("Changes", selection: $selected) {
                        ForEach(sections.indices, id: \.self) { index in
                            Text(sections[index].title).tag(index)
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .labelsHidden()
                }
            }
            .padding(10)
            .glassEffect(.regular, in: .rect(cornerRadius: 12))
            .padding(.top, 24)

            Group {
                if loading {
                    ProgressView("Loading diff…").controlSize(.small)
                } else if let error {
                    ContentUnavailableView("Couldn’t load diff", systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                } else if sections.indices.contains(selected), !sections[selected].patch.isEmpty {
                    PatchText(patch: sections[selected].patch).id(selected)
                } else {
                    ContentUnavailableView("No diff to display", systemImage: "doc.text")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.primary.opacity(0.045), in: .rect(cornerRadius: 12))
            .clipShape(.rect(cornerRadius: 12))
        }
        .padding(14)
        .background(.regularMaterial)
        .task {
            do {
                let result = try await Task.detached(priority: .userInitiated, operation: load).value
                guard !Task.isCancelled else { return }
                sections = result
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            loading = false
        }
    }
}

private struct PatchText: NSViewRepresentable {
    let patch: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        guard let text = scroll.documentView as? NSTextView else { return scroll }
        text.drawsBackground = false
        text.isEditable = false
        text.textContainerInset = NSSize(width: 13, height: 12)
        let output = NSMutableAttributedString()
        let font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        let preview = patch.prefix(160_000)
        for line in preview.split(separator: "\n", omittingEmptySubsequences: false) {
            let color: NSColor = if line.hasPrefix("@@") { .systemTeal }
            else if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("diff ") { .secondaryLabelColor }
            else if line.hasPrefix("+") { .systemGreen }
            else if line.hasPrefix("-") { .systemRed }
            else { .labelColor }
            output.append(NSAttributedString(string: line + "\n", attributes: [.font: font, .foregroundColor: color]))
        }
        if preview.endIndex != patch.endIndex {
            output.append(NSAttributedString(string: "\nPreview truncated.", attributes: [.font: font]))
        }
        text.textStorage?.setAttributedString(output)
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {}
}
