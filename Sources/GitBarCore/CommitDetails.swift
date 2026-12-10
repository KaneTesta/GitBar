import Foundation

public struct CommitAuthor: Sendable {
    public let name: String
    public let githubAvatarURL: URL?

    public var initials: String {
        String(name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)).uppercased()
    }

    init(name: String, email: String) {
        self.name = name
        // Only the numeric ID from GitHub's public noreply form is sent to GitHub.
        let parts = email.split(separator: "@")
        if parts.count == 2, parts[1].lowercased() == "users.noreply.github.com" {
            let login = parts[0].split(separator: "+", maxSplits: 1)
            if login.count == 2, let id = UInt64(login[0]), id > 0 {
                githubAvatarURL = URL(string: "https://avatars.githubusercontent.com/u/\(id)?s=80")
                return
            }
        }
        githubAvatarURL = nil
    }
}

public struct CommitFile: Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case added, modified, deleted, renamed, copied, other

        init(code: Character?) {
            switch code {
            case "A": self = .added
            case "M", "T": self = .modified
            case "D": self = .deleted
            case "R": self = .renamed
            case "C": self = .copied
            default: self = .other
            }
        }
    }

    public let kind: Kind
    public let path: String
    public let previousPath: String?
    public var id: String { path }
}

public struct CommitDetails: Sendable {
    public let subject: String
    public let body: String
    public let author: CommitAuthor
    public let authoredAt: Date?
    public let parents: [String]
    public let changedFiles: [CommitFile]

    init(output: String) throws {
        let fields = output.split(separator: "\0", maxSplits: 6, omittingEmptySubsequences: false)
        guard fields.count == 7 else { throw GitFailure(message: "Git returned incomplete commit details.") }
        subject = String(fields[0])
        body = fields[1].trimmingCharacters(in: .newlines)
        author = CommitAuthor(name: String(fields[2]), email: String(fields[3]))
        authoredAt = ISO8601DateFormatter().date(from: String(fields[4]))
        parents = fields[5].split(separator: " ").map(String.init)

        // Git's name-status stream separates status, source, and destination with NUL bytes.
        // `show --format=format:…` inserts a newline between the header and first status.
        let listing = fields[6].first == "\n" ? fields[6].dropFirst() : fields[6]
        var entries = listing.split(separator: "\0").makeIterator()
        var files: [CommitFile] = []
        while let status = entries.next(), let firstPath = entries.next() {
            let kind = CommitFile.Kind(code: status.first)
            if kind == .renamed || kind == .copied {
                guard let destination = entries.next() else { break }
                files.append(CommitFile(kind: kind, path: String(destination), previousPath: String(firstPath)))
            } else {
                files.append(CommitFile(kind: kind, path: String(firstPath), previousPath: nil))
            }
        }
        changedFiles = files
    }
}
