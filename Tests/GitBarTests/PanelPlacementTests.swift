import CoreGraphics
import Testing
@testable import GitBar

@Test func openingSidebarKeepsLeftAndTopEdgesNearTheScreenBoundary() {
    let screen = CGRect(x: 0, y: 60, width: 1440, height: 810)
    let statusItem = CGRect(x: 1372, y: 870, width: 26, height: 24)
    let placement = PanelPlacement(statusItem: statusItem, visibleFrame: screen)
    let compact = placement.frame(for: CGSize(width: placement.compactWidth, height: 380))
    let expanded = placement.frame(for: CGSize(width: placement.expandedWidth, height: 380))

    #expect(compact.width == 426)
    #expect(expanded.width == 756)
    #expect(compact.minX == expanded.minX)
    #expect(compact.maxY == expanded.maxY)
    #expect(expanded.maxX < screen.maxX)
    #expect(screen.contains(expanded))
}

@Test func placementRespectsAnOffsetNarrowDisplay() {
    let screen = CGRect(x: -642, y: 30, width: 642, height: 420)
    let statusItem = CGRect(x: -40, y: 450, width: 26, height: 24)
    let placement = PanelPlacement(statusItem: statusItem, visibleFrame: screen)
    let compact = placement.frame(for: CGSize(width: placement.compactWidth, height: 380))
    let expanded = placement.frame(for: CGSize(width: placement.expandedWidth, height: 460))

    #expect(screen.contains(compact))
    #expect(screen.contains(expanded))
    #expect(compact.minX == expanded.minX)
    #expect(compact.maxY == expanded.maxY)
    #expect(placement.expandedWidth > placement.compactWidth)
}

@Test func sidebarRevealChangesOnlyWidthWithCubicEasing() {
    let target = CGRect(x: 500, y: 90, width: 756, height: 383)
    let reveal = SidebarReveal(fromWidth: 426, to: target)
    let origin = CGPoint(x: 500, y: 90)
    #expect(reveal.frame(at: 0).width == 426)
    #expect(reveal.frame(at: 0).origin == origin)
    #expect(reveal.frame(at: 0.25).width > 426 + (756 - 426) * 0.25)
    #expect(reveal.frame(at: 0.25).origin == origin)
    #expect(reveal.frame(at: 0.5).height == target.height)
    #expect(reveal.frame(at: 1) == target)

    let compact = CGRect(x: target.minX, y: target.minY, width: 426, height: target.height)
    let interrupted = SidebarReveal(fromWidth: reveal.frame(at: 0.25).width, to: compact)
    #expect(interrupted.frame(at: 0) == reveal.frame(at: 0.25))
    #expect(interrupted.frame(at: 0.5).width < interrupted.frame(at: 0).width)
    #expect(interrupted.frame(at: 1) == compact)
}

@Test func openingFromTheLauncherFallsBackWhenTheMenuBarItemIsOffscreen() {
    let screen = CGRect(x: 0, y: 48, width: 1440, height: 840)
    let hiddenItem = CGRect(x: 0, y: 48, width: 24, height: 24)
    let placement = PanelPlacement(statusItem: hiddenItem, visibleFrame: screen)
    let panel = placement.frame(for: CGSize(width: placement.compactWidth, height: 380))

    #expect(panel.height == 380)
    #expect(panel.midX == screen.midX)
    #expect(panel.maxY == screen.maxY - 10)
    #expect(screen.contains(panel))
}

@Test func panelRecoversFromClippedWidthAndRevealsFromAtLeastCompactWidth() {
    let placement = PanelPlacement(statusItem: nil, visibleFrame: CGRect(x: 0, y: 48, width: 1440, height: 840))
    let target = placement.frame(for: CGSize(width: placement.expandedWidth, height: 380))
    let clippedWidth: CGFloat = 95

    #expect(placement.isTooNarrow(clippedWidth))
    #expect(!placement.isTooNarrow(placement.compactWidth))
    #expect(!placement.isTooNarrow(placement.expandedWidth))
    #expect(placement.sidebarReveal(fromWidth: clippedWidth, to: target).frame(at: 0).width == placement.compactWidth)
    #expect(placement.sidebarReveal(fromWidth: clippedWidth, to: target).frame(at: 1) == target)
}

@Test func sidebarRevealStartsWithinTheCurrentDisplayWidth() {
    let placement = PanelPlacement(statusItem: nil, visibleFrame: CGRect(x: -500, y: 0, width: 500, height: 700))
    let compact = placement.frame(for: CGSize(width: placement.compactWidth, height: 380))
    let reveal = placement.sidebarReveal(fromWidth: 756, to: compact)
    #expect(reveal.frame(at: 0).width == placement.expandedWidth)
    #expect(reveal.frame(at: 1) == compact)
}
