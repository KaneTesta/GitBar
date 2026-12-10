import Foundation
import Testing
@testable import GitBarCore

@Test func cloneAcceptsGitHubNamesAndCanonicalURLs() throws {
    let shorthand = try #require(GitHubRepository(cloneInput: "  ExampleOrg/demo  "))
    #expect(shorthand.fullName == "ExampleOrg/demo")
    #expect(GitHubRepository(cloneInput: "https://github.com/ExampleOrg/demo.git") == shorthand)
    #expect(GitHubRepository(cloneInput: "ssh://git@github.com/ExampleOrg/demo.git") == nil)
    #expect(GitHubRepository(cloneInput: "https://github.com.example.com/ExampleOrg/demo") == nil)
    #expect(GitHubRepository(cloneInput: "https://user@github.com/ExampleOrg/demo") == nil)
    #expect(GitHubRepository(cloneInput: "ExampleOrg/..") == nil)
    #expect(GitHubRepository(cloneInput: "ExampleOrg/demo/extra") == nil)
}

@Test func cloneLeavesAnExistingDestinationIntact() throws {
    let parent = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let target = parent.appending(path: "demo")
    defer { try? FileManager.default.removeItem(at: parent) }
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    let marker = target.appending(path: "keep.txt")
    try Data("keep".utf8).write(to: marker)
    let repository = try #require(GitHubRepository(cloneInput: "ExampleOrg/demo"))
    #expect(throws: GitHubCloneError.destinationExists) {
        try GitHubClone.clone(repository, into: parent)
    }
    let contents = try Data(contentsOf: marker)
    #expect(contents == Data("keep".utf8))
}
