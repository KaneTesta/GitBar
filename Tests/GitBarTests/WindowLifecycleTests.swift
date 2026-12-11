import AppKit
import Foundation
import GitBarCore
import Testing
@testable import GitBar

@MainActor
@Test func closingDiffWindowReleasesItsPreviewAndCanOpenAnother() throws {
    let app = NSApplication.shared
    let controller = DiffWindowController.shared
    let path = "gitbar-window-test-\(UUID().uuidString)"
    let repository = FileManager.default.temporaryDirectory

    controller.show(path: path, context: "test", in: repository) { _ in [] }
    let panel = try #require(app.windows.first { $0.title == "Diff — \(path)" })
    defer { panel.close() }
    let preview = try #require(panel.contentView)
    panel.performClose(nil)

    #expect(panel.contentView !== preview)
    controller.show(path: path, context: "test", in: repository) { _ in [] }
    #expect(panel.contentView != nil)
    #expect(panel.contentView !== preview)
}

@MainActor
@Test func dismissingPopoverClearsTheSelectedSidebar() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let preference = RepositoryPreference(file: directory.appending(path: "repos.json"))
    try preference.save(directory)

    let model = BrowserModel(preference: preference)
    model.setPopoverVisible(true)
    model.inspectPullRequests()
    #expect(model.sidebar != nil)

    model.setPopoverVisible(false)
    #expect(model.sidebar == nil)

    model.setPopoverVisible(true)
    model.inspectWorktrees()
    guard case .worktrees = model.sidebar else {
        Issue.record("Expected to open the Worktrees sidebar after reopening the popover")
        return
    }
}
