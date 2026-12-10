import Foundation
import Testing
@testable import GitBarCore

@Test func pullRequestsDefaultToOpenIncludingDrafts() throws {
    let result = try loadPullRequests()
    #expect(result.items.map(\.number) == [2, 1])
    #expect(result.items.first?.isDraft == true)
}

@Test func showingMergedKeepsOpenRequestsAndExcludesClosedRequests() throws {
    let result = try loadPullRequests(showMerged: true)
    #expect(result.items.map(\.number) == [2, 1, 3])
}

private func loadPullRequests(showMerged: Bool = false) throws -> PullRequestList {
    let repository = try #require(GitHubRepository(remoteURL: "https://github.com/example/demo"))
    let data = Data("""
        [
          {"number":1,"title":"Open","state":"OPEN","isDraft":false,"headRefName":"other","baseRefName":"main"},
          {"number":2,"title":"Draft","state":"OPEN","isDraft":true,"headRefName":"feature","baseRefName":"main","headRepositoryOwner":{"login":"example"}},
          {"number":3,"title":"Merged","state":"MERGED","isDraft":false,"headRefName":"old","baseRefName":"main"},
          {"number":4,"title":"Closed","state":"CLOSED","isDraft":false,"headRefName":"old","baseRefName":"main"}
        ]
        """.utf8)
    let pulls = try JSONDecoder().decode([PullRequest].self, from: data)
    let query: (String, [String]) throws -> [PullRequest] = { state, filters in
        pulls.filter { pull in
            (state == "all" || pull.state.lowercased() == state)
                && (!filters.contains("--head=feature") || pull.headRefName == "feature")
        }
    }
    if showMerged {
        return try PullRequestList.load(repository: repository, branch: "feature", showMerged: true, list: query)
    }
    return try PullRequestList.load(repository: repository, branch: "feature", list: query)
}
