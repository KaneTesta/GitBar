import Foundation
import Testing
@testable import GitBarCore

@Test func githubRemoteParserAcceptsCanonicalRemotesWithoutForwardingCredentials() throws {
    let ssh = try #require(GitHubRepository(remoteURL: "git@github.com:ExampleOrg/a-repo.git"))
    #expect(ssh.owner == "ExampleOrg")
    #expect(ssh.name == "a-repo")
    #expect(GitHubRepository(remoteURL: "https://demo@github.com/ExampleOrg/a-repo.git") == ssh)
    #expect(GitHubRepository(remoteURL: "ssh://git@github.com/ExampleOrg/a-repo.git") == ssh)
    #expect(GitHubRepository(remoteURL: "https://github.com.example.invalid/ExampleOrg/a-repo.git") == nil)
    #expect(GitHubRepository(remoteURL: "https://github.com/ExampleOrg/%2e%2e") == nil)
    #expect(GitHubRepository(remoteURL: "https://github.com/ExampleOrg/a-repo/extra") == nil)
    #expect(GitHubRepository(remoteURL: "http://github.com/ExampleOrg/a-repo") == nil)
}

@Test func githubUsesLinkedAuthorAndValidatesAvatarHost() throws {
    let linked = Data(#"{"author":{"login":"octocat","avatar_url":"https://avatars.githubusercontent.com/u/583231?v=4"},"commit":{"author":{"email":"example@example.invalid"}}}"#.utf8)
    let avatar = try #require(GitHubAvatarClient.avatarURL(from: linked))
    #expect(avatar.host == "avatars.githubusercontent.com")
    #expect(avatar.path == "/u/583231")
    #expect(avatar.query == "v=4&s=80")
    #expect(GitHubAvatarClient.avatarURL(from: Data(#"{"author":null,"committer":{"avatar_url":"https://avatars.githubusercontent.com/u/1"}}"#.utf8)) == nil)
    #expect(GitHubAvatarClient.avatarURL(from: Data(#"{"author":{"avatar_url":"https://unrelated.invalid/avatar"}}"#.utf8)) == nil)
    #expect(GitHubAvatarClient.avatarURL(from: Data(#"{"author":{"avatar_url":"http://avatars.githubusercontent.com/u/1"}}"#.utf8)) == nil)
}
