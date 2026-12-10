import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class StatusPanelController: NSObject {
    private let model = BrowserModel()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = GitBarPanel(
        contentRect: CGRect(x: 0, y: 0, width: PanelPlacement.defaultCompactWidth, height: 380),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: true
    )
    private var host: NSHostingView<StatusPanelContent>?
    private var placement: PanelPlacement?
    private var targetFrame: CGRect?
    private var outsideClicks: Any?
    private var keyboardEvents: Any?

    override init() {
        super.init()
        statusItem.button?.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "GitBar")
        statusItem.button?.image?.isTemplate = true
        statusItem.button?.toolTip = "GitBar"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.setAccessibilityLabel("GitBar")
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            dismissPanel()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard let button = statusItem.button, let window = button.window,
              let screen = window.screen ?? NSScreen.main else { return }

        let buttonFrame = window.convertToScreen(button.convert(button.bounds, to: nil))
        let placement = PanelPlacement(statusItem: buttonFrame, visibleFrame: screen.visibleFrame)
        self.placement = placement

        let openingSize = CGSize(
            width: model.selectedCommit == nil ? placement.compactWidth : placement.expandedWidth,
            height: targetFrame?.height ?? (model.snapshot == nil ? 228 : 384)
        )
        let initialFrame = placement.frame(for: openingSize)
        targetFrame = initialFrame
        panel.setFrame(initialFrame, display: false)

        let content = StatusPanelContent(
            model: model, compactWidth: placement.compactWidth,
            sidebarWidth: placement.expandedWidth - placement.compactWidth
        ) { [weak self] size in
            self?.resize(to: size)
        }
        if let host {
            host.rootView = content
        } else {
            let host = NSHostingView(rootView: content)
            host.sizingOptions = []
            let bounds = CGRect(origin: .zero, size: initialFrame.size)
            let glass = NSGlassEffectView(frame: bounds)
            glass.cornerRadius = 20
            glass.style = .regular
            host.frame = bounds
            host.autoresizingMask = [.width, .height]
            glass.contentView = host
            panel.contentView = glass
            self.host = host
        }

        panel.makeKeyAndOrderFront(nil)
        statusItem.button?.state = .on
        monitorDismissal()
        model.refresh()
    }

    private func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0, let placement else { return }
        let frame = placement.frame(for: size)
        guard frame != targetFrame else { return }
        let widthChanged = frame.width != targetFrame?.width
        targetFrame = frame

        if panel.isVisible && widthChanged && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.32
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.72, 0.22, 1)
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
        }
    }

    private func monitorDismissal() {
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.dismissPanel()
        }
        keyboardEvents = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === panel, event.keyCode == 53 else { return event }
            if model.selectedCommit != nil {
                model.closeCommitDetails()
            } else {
                dismissPanel()
            }
            return nil
        }
    }

    private func dismissPanel() {
        panel.orderOut(nil)
        statusItem.button?.state = .off
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        if let keyboardEvents { NSEvent.removeMonitor(keyboardEvents) }
        outsideClicks = nil
        keyboardEvents = nil
    }
}

private final class GitBarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct StatusPanelContent: View {
    let model: BrowserModel
    let compactWidth: CGFloat
    let sidebarWidth: CGFloat
    let resize: (CGSize) -> Void

    var body: some View {
        PopoverView(model: model, compactWidth: compactWidth, sidebarWidth: sidebarWidth)
            .fixedSize(horizontal: true, vertical: true)
            .onGeometryChange(for: CGSize.self, of: \.size, action: resize)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
    }
}
