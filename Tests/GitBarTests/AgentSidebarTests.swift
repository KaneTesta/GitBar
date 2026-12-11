import Foundation
import GitBarCore
import Testing
@testable import GitBar

@MainActor
@Test func agentsSidebarRequiresARepositoryAndClosesLikePullRequests() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let preference = RepositoryPreference(file: directory.appending(path: "repos.json"))

    let withoutRepository = BrowserModel(preference: preference)
    withoutRepository.inspectAgents()
    #expect(withoutRepository.sidebar == nil)

    try preference.save(directory)
    let model = BrowserModel(preference: preference)
    model.inspectPullRequests()
    model.inspectAgents()
    guard case .agents = model.sidebar else {
        Issue.record("Expected Agents to replace the Pull Requests sidebar")
        return
    }
    model.closeSidebar()
    #expect(model.sidebar == nil)
}

@MainActor
@Test func agentMonitoringRequiresTheVisibleAgentsSidebar() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let preference = RepositoryPreference(file: directory.appending(path: "repos.json"))
    try preference.save(directory)

    let model = BrowserModel(preference: preference)
    #expect(model.monitoredAgentRepository == nil)

    model.setPopoverVisible(true)
    #expect(model.monitoredAgentRepository == nil)

    model.inspectAgents()
    #expect(model.monitoredAgentRepository == model.repository)
    model.closeSidebar()
    #expect(model.monitoredAgentRepository == nil)

    model.inspectAgents()
    model.openGitHubPicker()
    #expect(model.monitoredAgentRepository == nil)

    model.showingGitHubPicker = false
    model.inspectAgents()
    #expect(model.monitoredAgentRepository == model.repository)
    model.setPopoverVisible(false)
    #expect(model.monitoredAgentRepository == nil)
}
