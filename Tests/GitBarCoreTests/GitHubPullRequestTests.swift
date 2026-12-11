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

@Test func pullRequestStacksFollowBaseBranchesInDependencyOrder() throws {
    let pulls = try decodePulls("""
        \(pull(4, head: "tip", base: "middle")),
        \(pull(2, head: "solo", base: "main")),
        \(pull(3, head: "middle", base: "foundation")),
        \(pull(1, head: "foundation", base: "main")),
        \(pull(5, head: "sibling", base: "foundation"))
        """)
    #expect(PullRequestGroup.group(pulls).map { $0.rows.map { $0.pull.number } } == [[1, 3, 4, 5], [2]])
    #expect(PullRequestGroup.group(pulls).first?.rows.map(\.parentNumber) == [nil, 1, 3, 1])
}

@Test func pullRequestStacksIgnoreForkHeadsAmbiguousParentsAndCycles() throws {
    let pulls = try decodePulls("""
        \(pull(1, head: "a", base: "b")),
        \(pull(2, head: "b", base: "a")),
        \(pull(3, head: "shared", base: "main", extra: ",\"isCrossRepository\":true")),
        \(pull(4, head: "child", base: "shared")),
        \(pull(5, head: "ambiguous", base: "main")),
        \(pull(6, head: "ambiguous", base: "release")),
        \(pull(7, head: "ambiguous-child", base: "ambiguous"))
        """)
    #expect(PullRequestGroup.group(pulls).map { $0.rows.map { $0.pull.number } } == [[1], [2], [3], [4], [5], [6], [7]])
}

@Test func pullRequestCheckSummaryDistinguishesFailuresPendingPassedAndMissing() throws {
    let pulls = try decodePulls("""
        \(pull(1, extra: #","statusCheckRollup":[{"status":"IN_PROGRESS"},{"status":"COMPLETED","conclusion":"FAILURE"}],"reviewDecision":"CHANGES_REQUESTED","mergeable":"CONFLICTING""#)),
        \(pull(2, extra: #","statusCheckRollup":[{"state":"SUCCESS"},{"status":"QUEUED"}],"mergeable":"UNKNOWN""#)),
        \(pull(3, extra: #","statusCheckRollup":[{"state":"SUCCESS"},{"status":"COMPLETED","conclusion":"SKIPPED"}]"#)),
        \(pull(4, extra: #","statusCheckRollup":[]"#)),
        \(pull(5)),
        \(pull(6, extra: #","statusCheckRollup":[{"status":"COMPLETED","conclusion":"NEUTRAL"}]"#)),
        \(pull(7, extra: #","statusCheckRollup":[{"status":"COMPLETED","conclusion":"SUCCESS"},{"status":"COMPLETED","conclusion":"CANCELLED"}]"#))
        """)
    #expect(pulls.map(\.checkStatus) == [.failed, .pending, .passed, .none, .unknown, .skipped, .cancelled])
    #expect(pulls[0].changesRequested && pulls[0].hasMergeConflicts)
    #expect(!pulls[1].hasMergeConflicts)
}

private func decodePulls(_ entries: String) throws -> [PullRequest] {
    try JSONDecoder().decode([PullRequest].self, from: Data("[\(entries)]".utf8))
}

private func pull(_ number: Int, head: String = "feature", base: String = "main", extra: String = "") -> String {
    let crossRepository = extra.contains("isCrossRepository") ? "" : ",\"isCrossRepository\":false"
    return """
        {"number":\(number),"title":"Change","state":"OPEN","isDraft":false,"headRefName":"\(head)","baseRefName":"\(base)"\(crossRepository)\(extra)}
        """
}
