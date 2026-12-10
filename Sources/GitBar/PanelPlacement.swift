import CoreGraphics

struct PanelPlacement {
    static let defaultCompactWidth: CGFloat = 426
    static let defaultSidebarWidth: CGFloat = 330

    let compactWidth: CGFloat
    let expandedWidth: CGFloat
    let left: CGFloat
    let top: CGFloat
    let maximumHeight: CGFloat

    init(statusItem: CGRect, visibleFrame: CGRect) {
        let margin: CGFloat = 10
        let availableWidth = max(1, visibleFrame.width - 2 * margin)
        expandedWidth = min(Self.defaultCompactWidth + Self.defaultSidebarWidth, availableWidth)
        compactWidth = min(Self.defaultCompactWidth, expandedWidth, max(320, expandedWidth - 210))

        // Reserve room at open time so showing the sidebar does not move the graph.
        let desiredLeft = statusItem.midX - compactWidth / 2
        left = min(max(desiredLeft, visibleFrame.minX + margin), visibleFrame.maxX - margin - expandedWidth)
        top = min(statusItem.minY - 5, visibleFrame.maxY - margin)
        maximumHeight = max(1, top - visibleFrame.minY - margin)
    }

    func frame(for content: CGSize) -> CGRect {
        let width = min(content.width.rounded(.up), expandedWidth)
        let height = min(content.height.rounded(.up), maximumHeight)
        return CGRect(x: left, y: top - height, width: width, height: height)
    }
}
