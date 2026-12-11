import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class StatusPanelController: NSObject, NSWindowDelegate {
    private let model = BrowserModel()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = GitBarPanel(
        contentRect: CGRect(x: 0, y: 0, width: PanelPlacement.defaultCompactWidth, height: 380),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: true
    )
    private let canvas = PanelCanvas()
    private let sidebarViewport = NSClipView()
    private var graphHost: NSHostingView<GraphPanelContent>?
    private var sidebarHost: NSHostingView<SidebarPanelContent>?
    private var graphHeight: CGFloat = 228
    private var placement: PanelPlacement?
    private var targetFrame: CGRect?
    private var displayLink: CADisplayLink?
    private var reveal: SidebarReveal?
    private var revealStart: CFTimeInterval = 0
    private let revealDuration: CFTimeInterval = 0.32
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
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.setAccessibilityLabel("GitBar")

        let glass = NSGlassEffectView(frame: CGRect(origin: .zero, size: panel.frame.size))
        let cornerRadius: CGFloat = 20
        glass.cornerRadius = cornerRadius
        glass.style = .regular
        glass.wantsLayer = true
        glass.layer?.cornerRadius = cornerRadius
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        canvas.frame = glass.bounds
        canvas.autoresizingMask = [.width, .height]
        canvas.clipsToBounds = true
        sidebarViewport.drawsBackground = false
        glass.contentView = canvas
        panel.contentView = glass
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            dismissPanel()
        } else {
            showPanel()
        }
    }

    func showPanel() {
        if panel.isVisible {
            restorePanelWidthIfNeeded()
            panel.makeKeyAndOrderFront(nil)
            return
        }

        let placement: PanelPlacement
        if let button = statusItem.button, let window = button.window, let screen = window.screen {
            let buttonFrame = window.convertToScreen(button.convert(button.bounds, to: nil))
            placement = PanelPlacement(statusItem: buttonFrame, visibleFrame: screen.visibleFrame)
        } else if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            placement = PanelPlacement(statusItem: nil, visibleFrame: screen.visibleFrame)
        } else {
            return
        }
        self.placement = placement
        panel.minSize.width = placement.compactWidth

        let initialFrame = placement.frame(for: targetSize(in: placement))
        targetFrame = initialFrame
        setFrame(initialFrame)
        prepareHosts(for: placement)
        panel.makeKeyAndOrderFront(nil)
        statusItem.button?.state = .on
        monitorDismissal()
        model.setPopoverVisible(true)
        model.refresh()
    }

    private func prepareHosts(for placement: PanelPlacement) {
        let graph = GraphPanelContent(model: model, compactWidth: placement.compactWidth) { [weak self] height in
            self?.graphHeightDidChange(height)
        } selectionChanged: { [weak self] in
            self?.resize()
        }
        let sidebar = SidebarPanelContent(
            model: model, width: placement.expandedWidth - placement.compactWidth
        )
        if let graphHost, let sidebarHost {
            graphHost.rootView = graph
            sidebarHost.rootView = sidebar
        } else {
            let graphHost = NSHostingView(rootView: graph)
            let sidebarHost = NSHostingView(rootView: sidebar)
            graphHost.sizingOptions = []
            sidebarHost.sizingOptions = []
            canvas.addSubview(graphHost)
            sidebarViewport.documentView = sidebarHost
            canvas.addSubview(sidebarViewport)
            self.graphHost = graphHost
            self.sidebarHost = sidebarHost
        }
        layoutHosts(in: placement)
    }

    private func layoutHosts(in placement: PanelPlacement) {
        // These frames are independent of the window's animated width.
        graphHost?.frame = CGRect(
            x: 0, y: 0, width: placement.compactWidth, height: min(graphHeight, placement.maximumHeight)
        )
        sidebarHost?.frame = CGRect(
            x: 0, y: 0, width: placement.expandedWidth - placement.compactWidth,
            height: min(SidebarPanelContent.height, placement.maximumHeight)
        )
    }

    private func graphHeightDidChange(_ height: CGFloat) {
        guard height > 0, graphHeight != height, let placement else { return }
        graphHeight = height
        layoutHosts(in: placement)
        resize()
    }

    private func targetSize(in placement: PanelPlacement) -> CGSize {
        let sidebarOpen = model.sidebar != nil
        return CGSize(
            width: sidebarOpen ? placement.expandedWidth : placement.compactWidth,
            height: sidebarOpen ? max(graphHeight, SidebarPanelContent.height) : graphHeight
        )
    }

    private func resize() {
        guard let placement else { return }
        let target = placement.frame(for: targetSize(in: placement))
        guard target != targetFrame else {
            restorePanelWidthIfNeeded()
            return
        }
        targetFrame = target

        let width = panel.frame.width
        stopReveal()
        guard panel.isVisible, width != target.width, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            setFrame(target)
            return
        }

        let reveal = placement.sidebarReveal(fromWidth: width, to: target)
        self.reveal = reveal
        revealStart = CACurrentMediaTime()
        setFrame(reveal.frame(at: 0))
        let link = panel.displayLink(target: self, selector: #selector(advanceReveal(_:)))
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    func windowDidResize(_ notification: Notification) {
        guard panel.isVisible, let placement, placement.isTooNarrow(panel.frame.width) else { return }
        // AppKit sends the notification during resizing. Repair after that resize finishes.
        Task { @MainActor [weak self] in self?.restorePanelWidthIfNeeded() }
    }

    private func restorePanelWidthIfNeeded() {
        guard panel.isVisible, let placement, placement.isTooNarrow(panel.frame.width) else { return }
        stopReveal()
        let target = placement.frame(for: targetSize(in: placement))
        targetFrame = target
        setFrame(target)
    }

    @objc private func advanceReveal(_ link: CADisplayLink) {
        guard let reveal else { return }
        let fraction = (link.targetTimestamp - revealStart) / revealDuration
        setFrame(reveal.frame(at: fraction))
        if fraction >= 1 { stopReveal() }
    }

    private func stopReveal() {
        displayLink?.invalidate()
        displayLink = nil
        reveal = nil
    }

    private func setFrame(_ frame: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let placement {
            sidebarViewport.frame = CGRect(
                x: placement.compactWidth, y: 0, width: max(0, frame.width - placement.compactWidth),
                height: min(SidebarPanelContent.height, placement.maximumHeight)
            )
        }
        panel.setFrame(frame, display: true, animate: false)
        CATransaction.commit()
    }

    private func monitorDismissal() {
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.dismissPanel()
        }
        keyboardEvents = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === panel, event.keyCode == 53 else { return event }
            if model.sidebar != nil {
                model.closeSidebar()
            } else {
                dismissPanel()
            }
            return nil
        }
    }

    private func dismissPanel() {
        stopReveal()
        panel.orderOut(nil)
        model.setPopoverVisible(false)
        if case .agents = model.sidebar { model.closeSidebar() }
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

private final class PanelCanvas: NSView {
    override var isFlipped: Bool { true }
}

private struct GraphPanelContent: View {
    let model: BrowserModel
    let compactWidth: CGFloat
    let heightChanged: (CGFloat) -> Void
    let selectionChanged: () -> Void

    var body: some View {
        PopoverView(model: model, compactWidth: compactWidth)
            .fixedSize(horizontal: true, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: heightChanged)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onChange(of: model.sidebar != nil, selectionChanged)
    }
}

private struct SidebarPanelContent: View {
    static let height: CGFloat = 380
    let model: BrowserModel
    let width: CGFloat

    var body: some View {
        if width > 12, let sidebar = model.sidebar {
            content(sidebar)
                .frame(width: width - 12, height: Self.height - 24)
                .padding(.vertical, 12)
                .padding(.trailing, 12)
        }
    }

    @ViewBuilder
    private func content(_ sidebar: BrowserModel.Sidebar) -> some View {
        switch sidebar {
        case .commit(let commit):
            CommitSidebar(
                commit: commit, details: model.selectedDetails, gitHubAvatar: model.selectedGitHubAvatar,
                error: model.detailsError, showDiff: { model.showDiff(for: $0, in: commit) }, close: model.closeSidebar
            )
        case .workingTree:
            WorkingTreeSidebar(model: model)
        case .stashes:
            StashSidebar(model: model)
        case .worktrees:
            if let repository = model.repository {
                WorktreeSidebar(repository: repository, close: model.closeSidebar)
                    .id(repository)
            }
        case .agents:
            let repository = model.monitoredAgentRepository
            AgentSidebar(activity: model.agentActivity, close: model.closeSidebar)
                .task(id: repository) {
                    if let repository { await model.monitorAgents(in: repository) }
                }
        case .pullRequests:
            if let repository = model.repository {
                PullRequestSidebar(repository: repository, branch: model.snapshot?.currentBranch, close: model.closeSidebar)
                    .id(repository)
            }
        }
    }
}
