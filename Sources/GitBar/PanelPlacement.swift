import CoreGraphics

struct PanelPlacement {
    static let defaultCompactWidth: CGFloat = 426
    static let defaultSidebarWidth: CGFloat = 330

    let compactWidth: CGFloat
    let expandedWidth: CGFloat
    let left: CGFloat
    let top: CGFloat
    let maximumHeight: CGFloat

    init(statusItem: CGRect?, visibleFrame: CGRect) {
        let margin: CGFloat = 10
        let availableWidth = max(1, visibleFrame.width - 2 * margin)
        expandedWidth = min(Self.defaultCompactWidth + Self.defaultSidebarWidth, availableWidth)
        compactWidth = min(Self.defaultCompactWidth, expandedWidth, max(320, expandedWidth - 210))

        // Reserve room at open time so showing the sidebar does not move the graph.
        let anchor = statusItem.flatMap { frame -> CGRect? in
            let nearMenuBar = abs(frame.minY - visibleFrame.maxY) <= 48
            let onDisplay = (visibleFrame.minX...visibleFrame.maxX).contains(frame.midX)
            return nearMenuBar && onDisplay && !frame.isEmpty ? frame : nil
        }
        let desiredLeft = (anchor?.midX ?? visibleFrame.midX) - compactWidth / 2
        left = min(max(desiredLeft, visibleFrame.minX + margin), visibleFrame.maxX - margin - expandedWidth)
        top = min((anchor?.minY ?? visibleFrame.maxY) - 5, visibleFrame.maxY - margin)
        maximumHeight = max(1, top - visibleFrame.minY - margin)
    }

    func frame(for content: CGSize) -> CGRect {
        let width = min(content.width.rounded(.up), expandedWidth)
        let height = min(content.height.rounded(.up), maximumHeight)
        return CGRect(x: left, y: top - height, width: width, height: height)
    }

    func isTooNarrow(_ width: CGFloat) -> Bool {
        // Ignore subpixel rounding when AppKit places the window on a display.
        width < compactWidth - 0.5
    }

    func sidebarReveal(fromWidth: CGFloat, to target: CGRect) -> SidebarReveal {
        SidebarReveal(fromWidth: min(max(compactWidth, fromWidth), expandedWidth), to: target)
    }
}

struct SidebarReveal {
    let fromWidth: CGFloat
    let to: CGRect

    func frame(at fraction: CGFloat) -> CGRect {
        guard fraction > 0 else {
            return CGRect(x: to.minX, y: to.minY, width: fromWidth, height: to.height)
        }
        guard fraction < 1 else { return to }

        // Solve the time axis of cubic-bezier(0.22, 0.72, 0.22, 1) before sampling its progress axis.
        var lower: CGFloat = 0
        var upper: CGFloat = 1
        for _ in 0..<16 {
            let t = (lower + upper) / 2
            if Self.coordinate(t, 0.22, 0.22) < fraction {
                lower = t
            } else {
                upper = t
            }
        }

        let progress = Self.coordinate((lower + upper) / 2, 0.72, 1)
        return CGRect(x: to.minX, y: to.minY, width: fromWidth + (to.width - fromWidth) * progress, height: to.height)
    }

    private static func coordinate(_ t: CGFloat, _ first: CGFloat, _ second: CGFloat) -> CGFloat {
        let remaining = 1 - t
        return 3 * remaining * remaining * t * first + 3 * remaining * t * t * second + t * t * t
    }
}
