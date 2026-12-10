import Foundation

public struct PullRequest: Decodable, Identifiable, Sendable {
    public let number: Int
    public let title: String
    public let state: String
    public let isDraft: Bool
    public let headRefName: String
    public let baseRefName: String
    private let headRepositoryOwner: Owner?

    private struct Owner: Decodable, Sendable {
        let login: String
    }

    public var id: Int { number }

    public func isFrom(branch: String?, owner: String) -> Bool {
        headRefName == branch && headRepositoryOwner?.login.caseInsensitiveCompare(owner) == .orderedSame
    }
}

public struct PullRequestList: Sendable {
    public let repository: GitHubRepository
    public let items: [PullRequest]

    public var browserURL: URL {
        URL(string: "https://github.com/\(repository.fullName)/pulls")!
    }

    public func browserURL(for pull: PullRequest) -> URL {
        URL(string: "https://github.com/\(repository.fullName)/pull/\(pull.number)")!
    }

    static func load(repository: GitHubRepository, branch: String?, showMerged: Bool) throws -> PullRequestList {
        guard let gh = GitHubCLI.executable else {
            throw GitFailure(message: "Install GitHub CLI and run gh auth login to view pull requests.")
        }

        return try load(repository: repository, branch: branch, showMerged: showMerged) { state, filters in
            try list(gh: gh, repository: repository, state: state, filters: filters)
        }
    }

    static func load(
        repository: GitHubRepository, branch: String?, showMerged: Bool = false,
        list: (String, [String]) throws -> [PullRequest]
    ) throws -> PullRequestList {
        var seen: Set<Int> = []
        let states = showMerged ? ["open", "merged"] : ["open"]
        let items = try states.flatMap { state in
            let recent = try list(state, ["--limit", "30"])
            let current: [PullRequest]
            if let branch {
                current = try list(state, ["--limit", "15", "--head=\(branch)"])
                    .filter { $0.isFrom(branch: branch, owner: repository.owner) }
            } else {
                current = []
            }
            return (current + recent).filter { seen.insert($0.number).inserted }
        }
        return PullRequestList(repository: repository, items: items)
    }

    private static func list(
        gh: String, repository: GitHubRepository, state: String, filters: [String]
    ) throws -> [PullRequest] {
        let process = Process()
        let stdout = Pipe()
        process.executableURL = URL(filePath: gh)
        process.arguments = [
            "pr", "list", "--repo", "github.com/\(repository.fullName)", "--state", state,
            "--json", "number,title,state,isDraft,headRefName,baseRefName,headRepositoryOwner"
        ] + filters
        process.environment = GitHubCLI.environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(12), execute: timeout)
        defer { timeout.cancel() }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let result = try? JSONDecoder().decode([PullRequest].self, from: data) else {
            throw GitFailure(message: "Couldn’t load pull requests. Check your connection, then run gh auth status to verify your GitHub access.")
        }
        return result
    }
}
