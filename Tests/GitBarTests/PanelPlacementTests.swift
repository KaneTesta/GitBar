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
